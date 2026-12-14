import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/model/media_item.dart';
import 'package:media_station/services/batch_service.dart';
import 'package:media_station/services/history_store.dart';
import 'package:media_station/services/playlist_controller.dart';
import 'package:media_station/services/request_service.dart';
import 'package:media_station/sources/bilibili/bilibili_api.dart';
import 'package:media_station/sources/bilibili/bilibili_source.dart';
import 'package:media_station/sources/netease/lyric_merge.dart';
import 'package:media_station/sources/netease/netease_api.dart';
import 'package:media_station/sources/netease/netease_source.dart';
import 'package:rose_ext/rose_ext.dart';

import 'fake_host.dart';

void main() {
  for (final shuffle in [false, true]) {
    test('整单提交按需补齐，跳过缺失和无版权项，退出详情后仍按快照完成 shuffle=$shuffle', () async {
      final host = FakeRoseHost();
      final gate = Completer<void>();
      host.media.onBeforeBatchItem = (index) async {
        if (index == 0) await gate.future;
      };
      host.media.batchDelayOverride = Duration.zero;
      final netease = NeteaseSource(
        api: NeteaseApi(net: host.net, crypto: host.crypto),
        lyricOptionProvider: () => LyricOption.off,
      );
      final bilibili = BilibiliSource(
        api: BilibiliApi(net: host.net, crypto: host.crypto),
      );
      final history = HistoryStore(storage: host.storage);
      final requests = RequestService(
          host: host,
          netease: netease,
          bilibili: bilibili,
          historyStore: history);
      final service = BatchService(
          host: host,
          netease: netease,
          bilibili: bilibili,
          requestService: requests,
          historyStore: history,
          random: Random(42));
      addTearDown(() {
        service.dispose();
        requests.dispose();
        history.dispose();
      });

      MediaItem song(String id) => MediaItem(
          source: 'netease',
          kind: 'song',
          mediaId: id,
          title: '曲目$id',
          durationSec: 210,
          noCopyright: id == '17');
      final ids = [for (var i = 1; i <= 31; i++) '$i'];
      final loads = <List<String>>[];
      final controller = PlaylistController(
        MediaCollectionDetail(
            item: const MediaItem(
                source: 'netease',
                kind: 'playlist',
                mediaId: '66',
                title: '歌单'),
            tracks: [for (var i = 1; i <= 10; i++) song('$i')],
            trackIds: ids),
        (missing) async {
          loads.add(missing);
          return [
            for (final id in missing.reversed)
              if (id != '24') song(id)
          ];
        },
      );
      controller.toggleBatch();
      controller.toggleAll();
      controller.toggle('8');
      controller.setShuffle(shuffle);
      expect(controller.selectedCount, 30);
      expect(await service.startPlaylist(controller), isTrue);
      expect(await service.startPlaylist(controller), isFalse);
      expect(loads, isEmpty);
      controller.toggleBatch();
      controller.dispose();
      gate.complete();
      await service.currentDone;
      await Future<void>.delayed(Duration.zero);
      expect(loads.every((page) => page.length <= 10), isTrue);
      expect(loads.expand((part) => part), unorderedEquals(ids.skip(10)));
      final selected = ids.where((id) => id != '8').toList();
      final ordered = shuffle
          ? BatchService.fisherYatesShuffle(selected, Random(42))
          : selected;
      expect(host.media.requested.map((r) => r.title), [
        for (final id in ordered)
          if (id != '17' && id != '24') '曲目$id',
      ]);
      expect(service.activeTask?.skipped, 2);
      expect(service.activeTask?.sent, 28);
    });
  }

  test('限制首屏数量的接口若截断 ID 则补全索引，收藏随机仍用原始详情接口', () async {
    final limits = <int>[];
    final host = FakeRoseHost(
        net: FakeNetHost((method, url, headers, body, timeout) async {
      final limit = int.parse(url.queryParameters['n']!);
      limits.add(limit);
      return NetResponse(
          status: 200,
          headers: const {},
          text: jsonEncode({
            'code': 200,
            'playlist': {
              'id': 88,
              'name': '完整歌单',
              'trackCount': 21,
              'trackIds': [
                for (int i = 1; i <= min(limit, 21); i++) {'id': i}
              ],
              'tracks': [
                for (int i = 1; i <= 6; i++) {'id': i, 'name': '曲目$i'}
              ],
            },
          }));
    }));
    final api = NeteaseApi(net: host.net, crypto: host.crypto);
    final detail = await api.pagedPlaylistDetail('88');
    expect(limits, [10, 21]);
    expect(detail.trackIds, hasLength(21));
    await api.playlistDetail('88');
    expect(limits.last, 100000);
  });
}
