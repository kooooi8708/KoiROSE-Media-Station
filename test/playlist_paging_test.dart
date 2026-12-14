import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/model/media_item.dart';
import 'package:media_station/ui/collection_page.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'package:media_station/ui/result_row.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart' show RoseCachedImage;

import 'fake_host.dart';

void main() {
  testWidgets('320dp 窄屏：683 首歌单按页加载、乱序归位、点播和第 6 页恢复', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final oldBuilder = RoseCachedImage.hostImageBuilder;
    addTearDown(() => RoseCachedImage.hostImageBuilder = oldBuilder);
    final art = <String>{};
    RoseCachedImage.hostImageBuilder = (context, url, width, height, fit) {
      art.add(url);
      return SizedBox(
        width: width,
        height: height,
        child: const ColoredBox(color: Color(0xff8e78b3)),
      );
    };
    const playlistTitle = '月夜漫游 · 我喜欢的音乐';
    String title(int id) => '第 $id 首 · 很长的曲目标题用于验证窄屏排版';
    String cover(int id) => 'https://p1.music.126.net/cover/$id.jpg';
    Map<String, Object> track(int id) => {
          'id': id,
          'name': title(id),
          'dt': 156000,
          'ar': [
            {'name': '测试歌手 $id'}
          ],
          'al': {'picUrl': cover(id)},
        };
    NetResponse ok(Map<String, Object> payload) => NetResponse(
          status: 200,
          headers: const {},
          text: jsonEncode({'code': 200, ...payload}),
        );
    int playlistLoads = 0;
    final batches = <List<int>>[];
    final releaseSixth = Completer<void>();
    final host = FakeRoseHost(
      net: FakeNetHost((method, url, headers, body, timeout) async {
        if (url.path.endsWith('/playlist/detail')) {
          playlistLoads++;
          return ok({
            'playlist': {
              'id': 841,
              'name': playlistTitle,
              'coverImgUrl': cover(841),
              'trackCount': 683,
              'trackIds': [
                for (int n = 1; n <= 683; n++) {'id': n}
              ],
              'tracks': [for (int n = 1; n <= 6; n++) track(n)],
            },
          });
        }
        if (url.path.endsWith('/song/detail')) {
          final ids =
              (jsonDecode(url.queryParameters['ids']!) as List).cast<int>();
          batches.add(ids);
          if (ids.contains(51)) await releaseSixth.future;
          // 网易云返回详情的顺序不保证和 trackIds 一致。
          return ok({
            'songs': [for (final id in ids.reversed) track(id)]
          });
        }
        return ok({});
      }),
    );
    final ctx = FakeRoseContext(host: host);
    MediaStationPlugin().activate(ctx);
    Widget panel() => MaterialApp(
          home: Scaffold(
            body: Builder(
                builder: (context) =>
                    ctx.slots.replaced['media.request.dialog']!(context, {})),
          ),
        );
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    final dialog =
        tester.widget<MediaStationDialog>(find.byType(MediaStationDialog));
    dialog.favoritesStore.toggle(MediaItem(
      source: MediaSourceId.netease,
      kind: MediaItemKind.playlist,
      mediaId: '841',
      title: playlistTitle,
      coverUrl: cover(841),
    ));
    await tap(find.text('收藏'));
    await tap(find.byTooltip('打开$playlistTitle'));
    expect(find.text('第 1 / 69 页'), findsOneWidget);
    expect(batches, [
      [7, 8, 9, 10]
    ]);
    expect(art, contains(cover(841)));
    final next = find.byTooltip('下一页');
    for (int page = 2; page <= 5; page++) {
      await tap(next);
      expect(find.text('第 $page / 69 页'), findsOneWidget);
      expect(batches.last, [for (int i = 1; i <= 10; i++) (page - 1) * 10 + i]);
    }
    await tester.tap(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('第 5 / 69 页'), findsOneWidget);
    expect(find.text(title(41)), findsOneWidget);
    releaseSixth.complete();
    await tester.pumpAndSettle();
    expect(find.text('第 6 / 69 页'), findsOneWidget);
    expect(batches, hasLength(6));
    expect(batches.last, [for (int n = 51; n <= 60; n++) n]);
    final list = find.byType(ListView);
    double offset() => tester.widget<ListView>(list).controller!.offset;
    final rows = tester.widgetList<MediaResultRow>(find.byType(MediaResultRow));
    final shown = rows.map((row) => int.parse(row.item.mediaId)).toList();
    expect(shown.length, greaterThanOrEqualTo(5));
    expect(shown, [for (int i = 0; i < shown.length; i++) 51 + i]);
    await tester.drag(list, const Offset(0, -110));
    await tester.pumpAndSettle();
    final before = offset();
    expect(before, greaterThan(0));
    expect(art, contains(cover(56)));
    expect(find.text(' · 2:36'), findsWidgets);
    expect(art, isNot(contains(cover(61))));
    final view = tester.widget<ListView>(list);
    await tap(find.byTooltip('点播${title(56)}'));
    expect(host.media.requested.single.title, title(56));
    expect(host.media.requested.single.coverUrl, cover(56));
    expect(tester.widget<ListView>(list), same(view));
    expect(offset(), before);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(panel());
    expect(find.byType(CollectionPage), findsOneWidget);
    expect(find.text('第 6 / 69 页'), findsOneWidget);
    expect(offset(), before);
    await tester.pumpAndSettle();
    await tap(find.byTooltip('上一页'));
    await tap(next);
    expect(find.text('第 6 / 69 页'), findsOneWidget);
    expect(offset(), before);
    await tap(find.text('批量点播'));
    await tap(find.text('全选'));
    expect(find.text('已选 683 首'), findsOneWidget);
    await tap(find.text('取消全选'));
    expect(find.text('已选 0 首'), findsOneWidget);
    expect(playlistLoads, 1);
    expect(batches, hasLength(6));
    expect(host.media.requested, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    ctx.disposeAll();
  });
}
