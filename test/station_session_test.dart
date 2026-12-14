import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'package:rose_ext/rose_ext.dart';
import 'fake_host.dart';

void main() {
  shortcutTests();
  for (final page in [4, 6]) {
    testWidgets('第 $page 页连续成功与失败，保留列表、搜索和滚动位置', (tester) async {
      int queries = 0;
      final songs = [
        for (int i = 1; i <= 70; i++)
          {'id': i, 'name': 'song $i', 'duration': 120000}
      ];
      final host = FakeRoseHost(
          net: FakeNetHost((method, url, headers, body, timeout) async {
        if (url.path.contains('search')) queries++;
        return NetResponse(
            status: 200,
            headers: const {},
            text: jsonEncode({
              'code': 200,
              'songs': songs,
              'result': {'songCount': 70, 'songs': songs}
            }));
      }));
      final ctx = FakeRoseContext(host: host);
      MediaStationPlugin().activate(ctx);
      final keys = ctx.slots.added['shortcuts']!;
      expect(keys.length, 1);
      await ctx.settings.set('quickEnabled', false);
      await tester.pump();
      expect(keys, isEmpty);
      await ctx.settings.set('quickEnabled', true);
      await tester.pump();
      expect(keys.length, 1);
      Widget panel() => MaterialApp(
          home: Scaffold(
              body: Builder(
                  builder: (context) => ctx
                      .slots.replaced['media.request.dialog']!(context, {}))));
      await tester.pumpWidget(panel());
      final dialog =
          tester.widget<MediaStationDialog>(find.byType(MediaStationDialog));
      final ctrl = dialog.session.search;
      await tester.enterText(find.byType(TextField), 'mix');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      for (int i = 0; i < page - 1; i++) {
        await ctrl.nextPage();
      }
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      final view = tester.widget<ListView>(list);
      view.controller!.jumpTo(100);
      await tester.pump();
      const req = MediaRequest(
          url: 'https://example.com/song.mp3',
          title: 'song',
          artist: 'a',
          coverUrl: '',
          durationSec: 120,
          platform: MediaPlatform.netease,
          announce: false);
      for (final i in [2, 3, 4]) {
        if (i == 4)
          host.media.onRequest = (r) async {
            throw StateError('offline');
          };
        final pending = dialog.requestService
            .requestItem(ctrl.currentPageItems[i], prebuiltRequest: req);
        await tester.pump();
        expect(await pending, i != 4);
        await tester.pump();
        expect(tester.widget<ListView>(list), same(view));
        expect(ctrl.page, page);
        expect(view.controller!.offset, 100);
      }
      for (int pass = 0; pass < 3; pass++) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(panel());
        expect(tester.widget<ListView>(list).controller!.offset, 100);
        expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            'mix');
        expect(ctrl.page, page);
        expect(
            ctrl.currentPageItems.first.title, 'song ${(page - 1) * 10 + 1}');
        await tester.pumpAndSettle();
        expect(tester.widget<ListView>(list).controller!.offset, 100);
        expect(queries, 1);
      }
      ctrl.prevPage();
      await tester.pump();
      expect(tester.widget<ListView>(list).controller!.offset, 0);
      await ctrl.nextPage();
      await tester.pump();
      expect(tester.widget<ListView>(list).controller!.offset, 100);
      expect(queries, 1);
      await ctrl.search('new');
      await tester.pumpAndSettle();
      expect(tester.widget<ListView>(list).controller!.offset, 0);
      expect(ctrl.page, 1);
      await tester.pumpWidget(const SizedBox());
      ctx.disposeAll();
      expect(keys, isEmpty);
    });
  }
}

void shortcutTests() {
  testWidgets('快捷命令打开、过滤重复、关闭', (tester) async {
    final host = FakeRoseHost();
    host.ui.present = (context, builder) => showDialog<void>(
        context: context, builder: (c) => Dialog(child: builder(c)));
    final ctx = FakeRoseContext(host: host);
    MediaStationPlugin().activate(ctx);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final c =
        RoseCommandContext(context: tester.element(find.byType(Scaffold)));
    final cmd = ctx.slots.added[Slots.paletteCommands.name]!
        .whereType<RoseCommand>()
        .singleWhere((v) => v.id == 'media_station_toggle');
    final opened = cmd.run(c);
    await tester.pumpAndSettle();
    expect(find.byType(MediaStationDialog), findsOneWidget);
    await cmd.run(c);
    await tester.pumpAndSettle();
    expect(find.byType(MediaStationDialog), findsOneWidget);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1100)));
    final closed = cmd.run(c);
    await tester.pumpAndSettle();
    expect(find.byType(MediaStationDialog), findsNothing);
    await closed;
    await opened;
    ctx.disposeAll();
  });
}
