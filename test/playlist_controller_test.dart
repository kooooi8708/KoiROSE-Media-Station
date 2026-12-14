import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/model/media_item.dart';
import 'package:media_station/services/playlist_controller.dart';

MediaItem _song(String id) => MediaItem(
      source: MediaSourceId.netease,
      kind: MediaItemKind.song,
      mediaId: id,
      title: '歌曲 $id',
      durationSec: 180,
      noCopyright: id == '3' || id == '57',
    );

MediaCollectionDetail _playlist() => MediaCollectionDetail(
      item: const MediaItem(
        source: MediaSourceId.netease,
        kind: MediaItemKind.playlist,
        mediaId: '55',
        title: '长歌单',
        trackCount: 683,
      ),
      tracks: [for (var i = 1; i <= 6; i++) _song('$i')],
      trackIds: [for (var i = 1; i <= 683; i++) '$i'],
    );

void main() {
  group('歌单分页控制器', () {
    test('683 首只补齐当前页，按歌单原序显示乱序响应，重访不再请求', () async {
      final calls = <List<String>>[];
      final detail = _playlist();
      final ctrl = PlaylistController(detail, (ids) async {
        calls.add(List<String>.of(ids));
        return ids.reversed.map(_song).toList();
      });
      addTearDown(ctrl.dispose);
      expect(calls, isEmpty);
      await ctrl.goTo(1);
      expect(ctrl.totalPages, 69);
      expect(ctrl.page, 1);
      expect(ctrl.visibleIds, detail.trackIds.sublist(0, 10));
      expect(calls.single, ['7', '8', '9', '10']);
      expect(ctrl.track('7')?.title, '歌曲 7');
      expect(ctrl.track('11'), isNull);

      await ctrl.goTo(6);
      expect(ctrl.page, 6);
      expect(ctrl.visibleIds, detail.trackIds.sublist(50, 60));
      expect(calls[1], detail.trackIds.sublist(50, 60));
      for (final id in ctrl.visibleIds) {
        expect(ctrl.track(id)?.title, '歌曲 $id');
      }
      await ctrl.goTo(69);
      expect(ctrl.visibleIds, ['681', '682', '683']);
      expect(calls[2], ['681', '682', '683']);
      await ctrl.goTo(1);
      await ctrl.goTo(6);
      expect(ctrl.visibleIds, detail.trackIds.sublist(50, 60));
      expect(calls, hasLength(3));
    });

    test('翻页等待及加载失败时保留原页，重试只请求目标页', () async {
      final gate = Completer<List<MediaItem>>();
      final calls = <List<String>>[];
      final ctrl = PlaylistController(_playlist(), (ids) async {
        calls.add(List<String>.of(ids));
        if (calls.length == 2) return gate.future;
        return ids.map(_song).toList();
      });
      addTearDown(ctrl.dispose);
      await ctrl.goTo(1);
      final before = List<String>.of(ctrl.visibleIds);
      final pending = ctrl.goTo(6);
      expect(ctrl.loading, isTrue);
      expect(ctrl.page, 1);
      expect(ctrl.visibleIds, before);
      gate.completeError(StateError('offline'));
      await pending;
      expect(ctrl.loading, isFalse);
      expect(ctrl.failedPage, 6);
      expect(ctrl.page, 1);
      expect(ctrl.visibleIds, before);
      await ctrl.goTo(6);
      expect(ctrl.failedPage, isNull);
      expect(ctrl.page, 6);
      expect(ctrl.loading, isFalse);
      expect(calls, hasLength(3));
      expect(calls[2], calls[1]);
    });

    test('跨页勾选按原序提交，全选包含未访问页且随详情排除无版权歌曲', () async {
      final detail = _playlist();
      var loads = 0;
      final ctrl = PlaylistController(detail, (ids) async {
        loads++;
        return ids.map(_song).toList();
      });
      addTearDown(ctrl.dispose);
      await ctrl.goTo(1);
      ctrl.toggleBatch();
      expect(ctrl.selectedCount, 0);
      ctrl.toggle('3');
      expect(ctrl.isSelected('3'), isFalse);
      ctrl.toggle('8');
      await ctrl.goTo(69);
      ctrl.toggle('683');
      await ctrl.goTo(1);
      ctrl.toggle('2');
      expect(ctrl.selection(), ['2', '8', '683']);
      expect(ctrl.selectedCount, 3);
      expect(ctrl.allSelected, isFalse);

      ctrl.toggleAll();
      expect(ctrl.allSelected, isTrue);
      expect(ctrl.selectedCount, 682);
      expect(ctrl.isSelected('501'), isTrue);
      expect(ctrl.isSelected('3'), isFalse);
      expect(loads, 2);
      await ctrl.goTo(6);
      expect(ctrl.isSelected('57'), isFalse);
      expect(ctrl.selectedCount, 681);
      expect(ctrl.allSelected, isTrue);
      ctrl.toggle('53');
      expect(ctrl.allSelected, isFalse);
      expect(ctrl.selectedCount, 680);
      expect(
          ctrl.selection(),
          detail.trackIds
              .where((id) => id != '3' && id != '53' && id != '57')
              .toList());
      expect(loads, 3);
      ctrl.toggleAll();
      expect(ctrl.allSelected, isTrue);
      ctrl.toggleAll();
      expect(ctrl.selectedCount, 0);
      expect(ctrl.selection(), isEmpty);
    });

    test('关闭歌单后才返回的详情不会通知已释放的控制器', () async {
      final gate = Completer<List<MediaItem>>();
      final ctrl = PlaylistController(_playlist(), (ids) => gate.future);
      var notifications = 0;
      ctrl.addListener(() => notifications++);
      final pending = ctrl.goTo(1);
      expect(ctrl.loading, isTrue);
      ctrl.dispose();
      final before = notifications;
      gate.complete(['7', '8', '9', '10'].map(_song).toList());
      await pending;
      expect(notifications, before);
    });
  });
}
