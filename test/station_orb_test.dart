import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/ui/station_orb.dart';
import 'package:rose_ext/rose_ext.dart';

import 'fake_host.dart';

final ball = find.byKey(const Key('station_orb'));
const positionKey = StationOrbController.positionKey;

class Fixture {
  Fixture(this.tester, {FakeStorageHost? storage, FakeRoseSettings? settings}) {
    ctx = FakeRoseContext(
        host: FakeRoseHost(storage: storage), settings: settings);
    ctx.host.ui.present = (context, builder) async {
      opens++;
    };
    plugin.activate(ctx);
  }
  final WidgetTester tester;
  final plugin = MediaStationPlugin();
  late final FakeRoseContext ctx;
  final chat = ScrollController();
  int opens = 0;
  int messages = 0;
  int builds = 0;
  int writes = 0;
  List<Object> get slots => ctx.slots.added[Slots.overlay.name]!;
  Map get saved => ctx.host.storage.kv[positionKey] as Map;
  Rect get rect => tester.getRect(ball);
  double get opacity => tester
      .widget<Opacity>(
          find.ancestor(of: ball, matching: find.byType(Opacity)).first)
      .opacity;

  Future<void> show({Size size = const Size(390, 844)}) async {
    ctx.listen(ctx.host.storage.changes, (String key) {
      if (key == positionKey) writes++;
    });
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final overlay = slots.single as OverlayContribution;
    await tester.pumpWidget(MaterialApp(
        home: Stack(fit: StackFit.expand, children: [
      Builder(builder: (context) {
        builds++;
        return ListView.builder(
            controller: chat,
            itemCount: 80,
            itemBuilder: (context, i) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  messages++;
                },
                child: SizedBox(height: 64, child: Text('Message $i'))));
      }),
      Builder(builder: overlay.builder)
    ])));
    await tester.pumpAndSettle();
  }

  Future<void> drag(Offset delta) async {
    await tester.drag(ball, delta);
    await tester.pumpAndSettle();
  }

  Future<void> setting(String name, Object value) async {
    await ctx.settings.set(name, value);
    await tester.pumpAndSettle();
  }

  Future<void> reset() async {
    final cmd = ctx.slots.added[Slots.paletteCommands.name]!
        .whereType<RoseCommand>()
        .singleWhere((c) => c.id == 'reset_orb');
    await cmd.run(RoseCommandContext(context: tester.element(ball)));
    await tester.pumpAndSettle();
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    ctx.disposeAll();
    expect(slots, isEmpty);
    chat.dispose();
  }
}

void main() {
  test('清单权限和九项设置', () {
    final manifest = jsonDecode(File('manifest.json').readAsStringSync());
    expect(manifest['version'], MediaStationPlugin().manifest.version);
    expect(manifest['permissions'], contains('ui.decorate'));
    expect(manifest['contributes']['slots'], contains('overlay'));
    final prefs = {
      for (final entry in manifest['settings'])
        if (entry['section'] == '悬浮球设置') entry['key']: entry
    };
    expect(prefs.length, 9);
    expect(prefs['orbSize']['default'], 48);
    expect(prefs['orbOpacity']['default'], 90);
    expect(prefs['orbDockOpacity']['default'], 60);
    expect(prefs['orbReset']['command'], 'reset_orb');
  });
  testWidgets('显示一次，球外可点击及滚动，点击动画仅打开一次，拖动不重绘聊天', (tester) async {
    final f = Fixture(tester);
    f.plugin.activate(f.ctx);
    await f.show();
    expect(f.slots, hasLength(1));
    expect(ball, findsOneWidget);
    expect(f.rect.width, 48);
    expect(f.rect.right, 382);
    expect(f.opacity, 0.9);
    await tester.tapAt(const Offset(120, 130));
    await tester.tapAt(f.rect.topLeft + const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(f.messages, 2);
    await tester.dragFrom(const Offset(120, 640), const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(f.chat.offset, greaterThan(0));
    final builds = f.builds;
    final gesture = await tester.startGesture(f.rect.center);
    for (int i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(-20, -12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(f.opacity, 1);
    expect(f.writes, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(f.writes, 1);
    expect(f.saved['edge'], 0);
    expect(f.builds, builds);
    expect(f.opens, 0);
    expect(f.rect.left, closeTo(174, 0.1));
    await tester.tap(ball);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(f.rect.width, lessThan(48));
    await tester.tap(ball);
    await tester.pumpAndSettle();
    expect(f.opens, 1);
    expect(f.rect.width, 48);
    await f.close();
  });
  testWidgets('24dp 内左右吸附和脱离，触摸取消，重启恢复，重置位置', (tester) async {
    final f = Fixture(tester);
    await f.show();
    await f.drag(const Offset(-304, 90)); // 距左边 30
    expect(f.saved['edge'], 0);
    expect(f.rect.left, closeTo(30, 0.1));
    await f.drag(const Offset(-9, -55)); // 距左边 21
    expect(f.saved['edge'], -1);
    expect(f.rect.left, closeTo(8, 0.1));
    expect(f.rect.width, closeTo(38.4, 0.01));
    expect(f.opacity, closeTo(0.6, 0.001));
    await tester.tap(ball);
    await tester.pumpAndSettle();
    expect(f.opens, 1);
    await f.drag(const Offset(140, -60));
    expect(f.saved['edge'], 0);
    expect(f.rect.width, 48);
    await f.drag(const Offset(245, 80));
    expect(f.saved['edge'], 1);
    final old = f.rect;
    final gesture = await tester.startGesture(f.rect.center);
    await gesture.moveBy(const Offset(-2, -2));
    await tester.pump();
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(f.rect, old);
    expect(f.writes, 4);
    // Flutter 对已被识别的拖动发出 onPanEnd，即使最后收到系统取消。
    // 未识别时不提交，已识别时只提交一次且不能误打开面板。
    final interrupted = await tester.startGesture(f.rect.center);
    await interrupted.moveBy(const Offset(0, -60));
    await tester.pump();
    await interrupted.cancel();
    await tester.pumpAndSettle();
    expect(f.opens, 1);
    expect(f.writes, 5);
    expect(f.rect.top, closeTo(old.top - 60, 0.01));
    final committed = f.rect;
    final storage = f.ctx.host.storage;
    await f.close();
    final other = Fixture(tester, storage: storage);
    await other.show();
    expect(other.rect, committed);
    await other.reset();
    expect(other.saved['edge'], 0);
    expect(other.saved['y'], 0.5);
    expect(other.rect.right, 382);
    expect(other.rect.width, 48);
    await other.close();
  });
  testWidgets('设置即时更新，模拟宿主重启，禁用、锁定、调整尺寸和透明度', (tester) async {
    final f = Fixture(tester);
    await f.show();
    await f.setting('orbEnabled', false);
    expect(ball, findsNothing);
    await f.setting('orbEnabled', true);
    await f.setting('orbSize', 80);
    await f.setting('orbOpacity', 70);
    await f.setting('orbDockOpacity', 35);
    await f.setting('orbAnimate', false);
    await f.setting('orbLocked', true);
    final old = f.rect;
    await f.drag(const Offset(-110, 60));
    expect(f.rect, old);
    expect(f.opens, 0);
    expect(f.writes, 0);
    await tester.tap(ball);
    expect(f.opens, 1);
    await f.setting('orbLocked', false);
    await f.setting('orbShrink', false);
    await f.drag(const Offset(-390, 60));
    expect(f.rect.width, 80);
    expect(f.opacity, closeTo(0.35, 0.01));
    await f.setting('orbSnap', false);
    await f.drag(const Offset(400, -40));
    expect(f.saved['edge'], 0);
    expect(f.opacity, 0.7);
    final settings = FakeRoseSettings(f.ctx.settings.export());
    final storage = f.ctx.host.storage;
    await f.close();
    final other = Fixture(tester, settings: settings, storage: storage);
    await other.show();
    expect(other.rect.width, 80);
    expect(other.opacity, 0.7);
    await other.setting('orbSize', 32);
    expect(other.rect.width, 32);
    await other.close();
  });
  testWidgets('键盘、横竖屏和窄窗口变化不会覆盖记忆位置', (tester) async {
    final f = Fixture(tester);
    await f.show();
    await f.drag(const Offset(-100, 500));
    final before = f.rect;
    expect(before.bottom, lessThanOrEqualTo(800));
    tester.view.viewInsets =
        FakeViewPadding(bottom: 320 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(f.rect.bottom, lessThanOrEqualTo(524));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(f.rect, before);
    await tester.binding.setSurfaceSize(const Size(844, 390));
    await tester.pumpAndSettle();
    expect(f.rect.bottom, lessThanOrEqualTo(390));
    expect(f.rect.right, lessThanOrEqualTo(844));
    await tester.binding.setSurfaceSize(const Size(68, 60));
    await tester.pumpAndSettle();
    expect(f.rect.bottom, lessThanOrEqualTo(60));
    expect(f.rect.left, greaterThanOrEqualTo(0));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpAndSettle();
    expect(f.rect, before);
    expect(f.writes, 1);
    await f.close();
  });
  testWidgets('动画中卸载、再次激活不残留悬浮球', (tester) async {
    final f = Fixture(tester);
    await f.show();
    await tester.tap(ball);
    expect(f.opens, 1, reason: '必须在点击时发起弹窗，不等动画回调');
    await tester.pump();
    await f.close();
    await tester.pump(const Duration(milliseconds: 500));
    expect(f.opens, 1);
    final next = FakeRoseContext(host: f.ctx.host);
    f.plugin.activate(next);
    expect(next.slots.added[Slots.overlay.name], hasLength(1));
    next.disposeAll();
  });
}
