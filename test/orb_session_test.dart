import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/model/media_item.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'package:rose_ext/rose_ext.dart';

import 'fake_host.dart';

void main() {
  testWidgets('原入口和悬浮球共用面板，反复关闭重开保留搜索和收藏单曲第六页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    int searches = 0;
    final songs = [
      for (int i = 1; i <= 70; i++)
        {'id': i, 'name': 'song $i', 'duration': 120000}
    ];
    final host = FakeRoseHost(
      net: FakeNetHost((method, url, headers, body, timeout) async {
        if (url.path.contains('search')) searches++;
        return NetResponse(
          status: 200,
          headers: const {},
          text: jsonEncode({
            'code': 200,
            'songs': songs,
            'result': {'songCount': songs.length, 'songs': songs},
          }),
        );
      }),
    );
    final ctx = FakeRoseContext(host: host);
    MediaStationPlugin().activate(ctx);
    final overlays = ctx.slots.added[Slots.overlay.name]!;
    final overlay = overlays.single as OverlayContribution;
    int presentations = 0;

    Future<void> showPanel(BuildContext context, WidgetBuilder builder) async {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          insetPadding: const EdgeInsets.all(8),
          child: builder(context),
        ),
      );
    }

    host.ui.present = (context, builder) {
      presentations++;
      return showPanel(context, builder);
    };
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPanel(
                    context,
                    (c) => ctx.slots.replaced['media.request.dialog']!(c, {}),
                  ),
                  child: const Text('点播影音'),
                ),
              ),
            ),
            Builder(builder: overlay.builder),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final orb = find.byKey(const Key('station_orb'));
    final panel = find.byType(MediaStationDialog);
    MediaStationDialog current() => tester.widget<MediaStationDialog>(panel);
    ScrollController scroll() =>
        tester.widget<ListView>(find.byType(ListView)).controller!;

    Future<void> closePanel() async {
      Navigator.of(tester.element(panel)).pop();
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(orb, findsOneWidget);
    }

    Future<void> openWithOrb() async {
      final previous = presentations;
      await tester.tap(orb);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(presentations, previous + 1);
      expect(panel, findsOneWidget);
      expect(orb, findsNothing);
      expect(overlays, hasLength(1));
    }

    Future<void> goToSixthPage(double offset) async {
      for (int i = 0; i < 5; i++) {
        await tester.tap(find.byTooltip('下一页'));
        await tester.pumpAndSettle();
      }
      expect(find.text('第 6 / 7 页'), findsOneWidget);
      scroll().jumpTo(offset);
      await tester.pumpAndSettle();
      expect(scroll().offset, offset);
    }

    // 从客户端原有“点播影音”入口建立搜索会话。
    expect(orb, findsOneWidget);
    await tester.tap(find.text('点播影音'));
    await tester.pumpAndSettle();
    expect(orb, findsNothing);
    expect(panel, findsOneWidget);
    expect(presentations, 0);
    final original = current();
    await tester.enterText(find.byType(TextField), 'mix');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await goToSixthPage(100);
    await closePanel();

    await openWithOrb();
    expect(current().session, same(original.session));
    expect(current().requestService, same(original.requestService));
    expect(current().batchService, same(original.batchService));
    expect(current().favoritesStore, same(original.favoritesStore));
    expect(current().session.search.page, 6);
    expect(current().session.search.currentPageItems.first.title, 'song 51');
    expect(scroll().offset, 100);
    expect(searches, 1);
    for (int n = 1; n <= 65; n++) {
      original.favoritesStore.toggle(MediaItem(
        source: MediaSourceId.netease,
        kind: MediaItemKind.song,
        mediaId: '$n',
        title: '收藏曲目 $n',
      ));
    }
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '单曲'));
    await tester.pumpAndSettle();
    await goToSixthPage(80);
    for (int pass = 0; pass < 3; pass++) {
      await closePanel();
      await openWithOrb();
      expect(current().session, same(original.session));
      expect(find.text('第 6 / 7 页'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '单曲'))
            .selected,
        isTrue,
      );
      expect(scroll().offset, 80);
    }
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(current().session.search.page, 6);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'mix');
    expect(scroll().offset, 100);
    expect(searches, 1);
    await closePanel();
    await tester.pumpWidget(const SizedBox());
    ctx.disposeAll();
    expect(overlays, isEmpty);
  });
}
