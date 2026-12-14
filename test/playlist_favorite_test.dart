import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/model/media_item.dart';
import 'package:media_station/services/request_service.dart';
import 'package:media_station/ui/collection_page.dart';
import 'package:media_station/ui/favorites_tab.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'package:media_station/ui/result_row.dart';
import 'package:rose_ext/rose_ext.dart';
import 'fake_host.dart';

void main() {
  for (final width in [360.0, 900.0]) {
    testWidgets('歌单直接点播、单曲收藏、关闭重开和跨页批量选择 $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      int playlistRequests = 0;
      String title(int n) => '歌曲 $n 超长歌曲名称测试测试测试测试测试';
      final host = FakeRoseHost(
        net: FakeNetHost((method, url, headers, body, timeout) async {
          if (url.path.contains('playlist/detail')) {
            playlistRequests++;
            return NetResponse(
              status: 200,
              headers: const {},
              text: jsonEncode({
                'code': 200,
                'playlist': {
                  'id': 99,
                  'name': '测试歌单',
                  'trackCount': 30,
                  'tracks': [
                    for (int n = 1; n <= 30; n++)
                      {'id': n, 'name': title(n), 'dt': 156000},
                  ],
                },
              }),
            );
          }
          return NetResponse(
              status: 200, headers: const {}, text: '{"code":200}');
        }),
      );
      final ctx = FakeRoseContext(host: host);
      MediaStationPlugin().activate(ctx);
      Widget panel() => MaterialApp(
            home: Scaffold(
                body: Builder(
              builder: (context) =>
                  ctx.slots.replaced['media.request.dialog']!(context, {}),
            )),
          );
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(panel());
      await tester.pumpAndSettle();
      final dialog =
          tester.widget<MediaStationDialog>(find.byType(MediaStationDialog));
      final store = dialog.favoritesStore;
      const album = MediaItem(
        source: 'netease',
        kind: 'playlist',
        mediaId: '99',
        title: '测试歌单',
      );
      final song = MediaItem(
        source: 'netease',
        kind: 'song',
        mediaId: '16',
        title: title(16),
      );
      store.toggle(album);
      await tap(find.text('收藏'));
      await tap(find.byTooltip('打开测试歌单'));
      expect(find.byType(MediaResultRow), findsWidgets);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('批量点播'), findsOneWidget);
      await tap(find.byTooltip('下一页'));

      final list = find.byType(ListView);
      final scroll =
          find.descendant(of: list, matching: find.byType(Scrollable));
      ScrollPosition position() =>
          tester.state<ScrollableState>(scroll).position;
      position().jumpTo(128);
      await tester.pumpAndSettle();
      final star = find.byKey(Key('favorite_${song.key}'));
      final header = find.byKey(Key('favorite_${album.key}'));
      final request = find.byTooltip('点播${song.title}');
      final view = tester.widget<ListView>(list);
      final initialPosition = position();
      void unchanged() {
        expect(tester.widget<ListView>(list), same(view));
        expect(position(), same(initialPosition));
        expect(position().pixels, 128);
        expect(playlistRequests, 1);
      }

      IconData? icon() => tester
          .widget<Icon>(
            find.descendant(of: star, matching: find.byType(Icon)),
          )
          .icon;
      expect(icon(), RoseIcons.starBorder);
      await tap(star);
      expect(icon(), RoseIcons.star);
      expect(store.hasItem(song), isTrue);
      expect(store.hasItem(album), isTrue);
      expect(store.activeCount, 2);
      expect(host.media.requested, isEmpty);
      unchanged();
      await tap(header);
      expect(store.hasItem(album), isFalse);
      expect(store.hasItem(song), isTrue);
      unchanged();
      await tap(header);
      await tap(star);
      expect(store.activeCount, 1);
      expect(icon(), RoseIcons.starBorder);
      store.toggle(song);
      await tester.pumpAndSettle();
      expect(icon(), RoseIcons.star);
      unchanged();

      // Hold the actual media request open to inspect the in-flight frame.
      final gate = Completer<void>();
      host.media.onRequest = (_) => gate.future;
      await tester.tap(request);
      await tester.pump();
      expect(dialog.requestService.isBusy(song), isTrue);
      unchanged();
      gate.complete();
      await tester.pumpAndSettle();
      expect(host.media.requested.single.title, song.title);
      expect(store.hasItem(song), isTrue);
      unchanged();
      host.media.onRequest = (_) async => throw StateError('offline');
      await tap(request);
      expect(dialog.requestService.statusOf(song), RequestStatus.error);
      unchanged();
      await tester.pump(const Duration(seconds: 4));
      unchanged();
      host.media.onRequest = null;

      // Closing the whole panel preserves its active collection and page.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(panel());
      await tester.pumpAndSettle();
      expect(find.byType(CollectionPage), findsOneWidget);
      expect(find.text('测试歌单'), findsOneWidget);
      expect(request, findsOneWidget);
      expect(icon(), RoseIcons.star);
      expect(position().pixels, 128);
      expect(playlistRequests, 1);
      expect(find.byType(Checkbox), findsNothing);

      // Explicit navigation goes back to the favorites tab.
      await tap(find.byTooltip('返回搜索结果'));
      expect(find.byType(FavoritesTab), findsOneWidget);
      expect(find.text(song.title), findsOneWidget);
      expect(find.text(album.title), findsOneWidget);

      await tap(find.byTooltip('打开测试歌单'));
      await tap(find.text('批量点播'));
      final boxes = find.byType(Checkbox);
      expect(boxes, findsWidgets);
      bool checked() =>
          tester.widget<Checkbox>(boxes.hitTestable().first).value!;
      if (!checked()) await tap(find.text('全选'));
      expect(checked(), isTrue);
      await tap(find.text('取消全选'));
      expect(checked(), isFalse);
      await tap(boxes.hitTestable().first);
      expect(checked(), isTrue);
      await tap(find.byTooltip('下一页'));
      expect(checked(), isFalse);
      await tap(boxes.hitTestable().first);
      expect(checked(), isTrue);
      await tap(find.byTooltip('上一页'));
      expect(checked(), isTrue);
      await tap(find.text('全选'));
      await tap(find.byTooltip('下一页'));
      expect(tester.widgetList<Checkbox>(boxes).every((box) => box.value!),
          isTrue);
      await tap(find.text('取消全选'));
      await tap(find.byTooltip('上一页'));
      expect(tester.widgetList<Checkbox>(boxes).every((box) => !box.value!),
          isTrue);
      expect(store.hasItem(song), isTrue);
      expect(store.hasItem(album), isTrue);
      expect(host.media.requested, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      ctx.disposeAll();
    });
  }
}
