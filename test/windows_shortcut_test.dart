import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'package:rose_ext/rose_ext.dart';

import 'fake_host.dart';

Iterable<ShortcutContribution> _shortcuts(FakeRoseContext ctx) =>
    (ctx.slots.added[Slots.shortcuts.name] ?? const <Object>[])
        .cast<ShortcutContribution>();

SingleActivator _binding(FakeRoseContext ctx) {
  final entry = _shortcuts(ctx).single;
  expect(entry.id, 'media_station_key');
  expect(entry.commandId, 'media_station_toggle');
  return entry.defaultActivator!;
}

void main() {
  testWidgets(
    '聊天框有焦点时 Alt+K 从根命令上下文打开和关闭；长按不重复开关',
    (tester) async {
      final host = FakeRoseHost();
      final ctx = FakeRoseContext(host: host);
      MediaStationPlugin().activate(ctx);
      final activator = _binding(ctx);
      expect(activator.trigger, LogicalKeyboardKey.keyK);
      expect(activator.alt, isTrue);
      expect(activator.control || activator.shift || activator.meta, isFalse);
      final command = ctx.slots.added[Slots.paletteCommands.name]!
          .whereType<RoseCommand>()
          .singleWhere((item) => item.id == _shortcuts(ctx).single.commandId);

      final chat = TextEditingController(text: '正在编辑的消息');
      final focus = FocusNode();
      final navigator = GlobalKey<NavigatorState>();
      int dispatched = 0;
      int presented = 0;
      host.ui.present = (context, builder) async {
        presented++;
        expect(Navigator.maybeOf(context), same(navigator.currentState));
        await showDialog<void>(
            context: context, builder: (c) => Dialog(child: builder(c)));
      };
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        // 只在测试宿主中将 SDK 注册的快捷键映射到命令。
        builder: (context, child) => CallbackShortcuts(
          bindings: {
            activator: () {
              expect(Navigator.maybeOf(context), isNull);
              dispatched++;
              command.run(RoseCommandContext(context: context));
            },
          },
          child: child!,
        ),
        home: Scaffold(
          body: Column(children: [
            Builder(
                builder: (context) => ctx.slots.wrapped['chat.header.actions']!(
                      context,
                      const SizedBox(),
                      <String, Object?>{},
                    )),
            TextField(controller: chat, focusNode: focus, autofocus: true),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      final panel = find.byType(MediaStationDialog);

      // Use physical modifier down/up, including key repeats, not command.run()
      // from the test body. The same binding must reach the modal as well.
      const alt = LogicalKeyboardKey.altLeft;
      const k = LogicalKeyboardKey.keyK;
      await tester.sendKeyDownEvent(alt);
      await tester.sendKeyDownEvent(k);
      await tester.pumpAndSettle();
      expect(dispatched, 1);
      expect(panel, findsOneWidget);
      expect(presented, 1);
      for (int i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(k);
        await tester.pump(const Duration(milliseconds: 35));
      }
      await tester.sendKeyUpEvent(k);
      await tester.sendKeyUpEvent(alt);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(presented, 1);
      expect(chat.text, '正在编辑的消息');

      // The plugin uses DateTime.now(), independent of the test frame clock.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1100)));
      final before = dispatched;
      await tester.sendKeyDownEvent(alt);
      await tester.sendKeyEvent(k);
      await tester.sendKeyUpEvent(alt);
      await tester.pumpAndSettle();
      expect(dispatched, before + 1);
      expect(panel, findsNothing);
      expect(presented, 1);
      expect(chat.text, '正在编辑的消息');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      focus.dispose();
      chat.dispose();
      ctx.disposeAll();
      expect(_shortcuts(ctx), isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    '改键热更新且不重复，停用后重新载入自定义绑定并保留显式 Ctrl+K',
    (tester) async {
      FakeRoseContext activate(FakeRoseSettings settings) {
        final ctx = FakeRoseContext(host: FakeRoseHost(), settings: settings);
        MediaStationPlugin().activate(ctx);
        return ctx;
      }

      void expectCustom(FakeRoseContext ctx) {
        final key = _binding(ctx);
        expect(key.trigger, LogicalKeyboardKey.keyJ);
        expect(key.control && key.shift, isTrue);
        expect(key.alt || key.meta, isFalse);
      }

      void expectControlK(FakeRoseContext ctx) {
        final key = _binding(ctx);
        expect(key.trigger, LogicalKeyboardKey.keyK);
        expect(key.control, isTrue);
        expect(key.alt || key.shift || key.meta, isFalse);
      }

      final ctx = activate(FakeRoseSettings());
      final old = _binding(ctx);
      await ctx.settings.set('quickKey', ' Ctrl + Shift + J ');
      await tester.pump();
      expectCustom(ctx);
      expect(_binding(ctx), isNot(same(old)));
      await ctx.settings.set('quickEnabled', false);
      await tester.pump();
      expect(_shortcuts(ctx), isEmpty);
      await ctx.settings.set('quickKey', 'Ctrl+K');
      await tester.pump();
      expect(_shortcuts(ctx), isEmpty);
      await ctx.settings.set('quickEnabled', true);
      await tester.pump();
      expectControlK(ctx);
      final savedCtrl = ctx.settings.export();
      await ctx.settings.set('quickKey', ' Ctrl + Shift + J ');
      await tester.pump();
      expectCustom(ctx);
      final savedCustom = ctx.settings.export();
      ctx.disposeAll();
      expect(_shortcuts(ctx), isEmpty);
      await ctx.settings.set('quickKey', 'Alt+K');
      await tester.pump();
      expect(_shortcuts(ctx), isEmpty);

      final custom = activate(FakeRoseSettings(savedCustom));
      await tester.pump();
      expectCustom(custom);
      custom.disposeAll();
      expect(_shortcuts(custom), isEmpty);
      final ctrl = activate(FakeRoseSettings(savedCtrl));
      await tester.pump();
      expectControlK(ctrl);
      ctrl.disposeAll();
      expect(_shortcuts(ctrl), isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('已清除和无效的组合键不占用聊天按键，恢复 Alt+K 只注册一次', (tester) async {
    final ctx = FakeRoseContext(
        host: FakeRoseHost(),
        settings: FakeRoseSettings({'quickKey': 'Ctrl+K'}));
    MediaStationPlugin().activate(ctx);
    expect(_binding(ctx).control, isTrue);
    for (final value in [null, '', 'K', 'Key K', 'Ctrl+', 'Ctrl+Bogus+J']) {
      await ctx.settings.set('quickKey', value);
      await tester.pump();
      expect(_shortcuts(ctx), isEmpty, reason: 'setting $value');
    }
    for (final value in ['Alt+K', 'alt + k', 'Alt+Key K']) {
      await ctx.settings.set('quickKey', value);
      await tester.pump();
      expect(_binding(ctx).trigger, LogicalKeyboardKey.keyK);
      expect(_binding(ctx).alt, isTrue);
    }
    ctx.disposeAll();
  });
}
