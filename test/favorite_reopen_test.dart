import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/model/media_item.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'fake_host.dart';

void main() {
  testWidgets('收藏单曲：实际点击翻至第六页，关闭再开', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final host = FakeRoseHost();
    final ctx = FakeRoseContext(host: host);
    MediaStationPlugin().activate(ctx);
    Widget panel() => MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) =>
                    ctx.slots.replaced['media.request.dialog']!(context, {}))));
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    final dialog =
        tester.widget<MediaStationDialog>(find.byType(MediaStationDialog));
    for (int i = 0; i < 65; i++) {
      dialog.favoritesStore.toggle(MediaItem(
          source: MediaSourceId.netease,
          kind: MediaItemKind.song,
          mediaId: '$i',
          title: 'song $i'));
    }
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '单曲'));
    await tester.pumpAndSettle();
    for (int i = 0; i < 5; i++) {
      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
    }
    expect(find.text('第 6 / 7 页'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -110));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
        of: find.byType(ListView), matching: find.byType(Scrollable));
    double offset() => tester.state<ScrollableState>(scroll).position.pixels;
    final old = offset();
    expect(old, greaterThan(0));
    for (int pass = 0; pass < 3; pass++) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(panel());
      expect(find.text('第 6 / 7 页'), findsOneWidget);
      expect(offset(), old);
      expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '单曲'))
              .selected,
          isTrue);
      await tester.pumpAndSettle();
      expect(offset(), old);
    }
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('第 6 / 7 页'), findsOneWidget);
    expect(offset(), old);
    await tester.tap(find.byTooltip('上一页'));
    await tester.pumpAndSettle();
    expect(find.text('第 5 / 7 页'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(panel());
    expect(find.text('第 5 / 7 页'), findsOneWidget);
    await tester.tap(find.byTooltip('下一页'));
    await tester.pumpAndSettle();
    expect(offset(), old);
    expect(dialog.session.favoritesFor('other').page, 1);
    await tester.pumpWidget(const SizedBox());
    ctx.disposeAll();
  });
}
