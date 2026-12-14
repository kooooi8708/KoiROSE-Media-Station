import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'package:rose_ext/rose_ext.dart';

import 'fake_host.dart';

void main() {
  testWidgets('根浮层与 Navigator 并列时从聊天页打开面板，聊天页重建及禁用动画后仍可重开', (tester) async {
    final host = FakeRoseHost();
    final ctx = FakeRoseContext(host: host);
    MediaStationPlugin().activate(ctx);
    final entry =
        ctx.slots.added[Slots.overlay.name]!.single as OverlayContribution;
    final chatVisible = ValueNotifier<bool>(true);
    final navigator = GlobalKey<NavigatorState>();
    late BuildContext headerContext;
    int presented = 0;
    host.ui.present = (context, builder) async {
      // 不借用测试宿主的全局导航键，必须使用插件传入的有效上下文。
      expect(context.mounted, isTrue);
      expect(Navigator.maybeOf(context), same(navigator.currentState));
      presented++;
      await showDialog<void>(
        context: context,
        builder: (c) => Dialog(child: builder(c)),
      );
    };
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          child!,
          Builder(builder: entry.builder),
        ],
      ),
      home: Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: chatVisible,
          builder: (context, visible, _) {
            if (!visible) return const SizedBox.shrink();
            return Builder(builder: (context) {
              headerContext = context;
              return ctx.slots.wrapped['chat.header.actions']?.call(
                    context,
                    const SizedBox(),
                    <String, Object?>{},
                  ) ??
                  const SizedBox();
            });
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final orb = find.byKey(const Key('station_orb'));
    final panel = find.byType(MediaStationDialog);
    Future<void> openAndClose() async {
      expect(orb, findsOneWidget);
      expect(Navigator.maybeOf(tester.element(orb)), isNull);
      final before = presented;
      await tester.tap(orb);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(presented, before + 1);
      expect(panel, findsOneWidget);
      expect(orb, findsNothing);
      Navigator.of(tester.element(panel)).pop();
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(orb, findsOneWidget);
    }

    await openAndClose();
    await openAndClose();
    final firstHeader = headerContext;
    chatVisible.value = false;
    await tester.pumpAndSettle();
    expect(firstHeader.mounted, isFalse);
    chatVisible.value = true;
    await tester.pumpAndSettle();
    expect(headerContext.mounted, isTrue);
    expect(headerContext, isNot(same(firstHeader)));
    await ctx.settings.set('orbAnimate', false);
    await tester.pumpAndSettle();
    await openAndClose();
    expect(presented, 3);
    await tester.pumpWidget(const SizedBox.shrink());
    chatVisible.dispose();
    ctx.disposeAll();
  });

  testWidgets('宿主弹窗失败或没有构建时尝试 showPanel，关闭后释放打开锁', (tester) async {
    final host = FakeRoseHost();
    final ctx = FakeRoseContext(host: host);
    MediaStationPlugin().activate(ctx);
    final overlay = ctx.slots.added['overlay']!.single as OverlayContribution;
    int calls = 0;
    int fallback = 0;
    host.ui.present = (context, build) async {
      calls++;
      if (calls == 1) throw StateError('No Navigator');
      if (calls == 2) return;
      await showDialog<void>(
          context: context, builder: (c) => Dialog(child: build(c)));
    };
    host.ui.presentPanel = (context, build) async {
      fallback++;
      if (fallback == 1) return;
      await showDialog<void>(
          context: context, builder: (c) => Dialog(child: build(c)));
    };
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: Builder(builder: overlay.builder))));
    await tester.pumpAndSettle();
    final ball = find.byKey(const Key('station_orb'));
    final panel = find.byType(MediaStationDialog);
    await tester.tap(ball);
    expect(calls, 1);
    await tester.pumpAndSettle();
    expect(fallback, 1);
    expect(host.ui.toasts.single, contains('点播影音'));
    expect(ball, findsOneWidget);
    for (int i = 2; i <= 3; i++) {
      await tester.tap(ball);
      expect(calls, i);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(ball, findsNothing);
      Navigator.of(tester.element(panel)).pop();
      await tester.pumpAndSettle();
      expect(ball, findsOneWidget);
      expect(fallback, 2);
    }
    expect(host.ui.toasts, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    ctx.disposeAll();
    expect(ctx.slots.wrapped, isEmpty);
  });
}
