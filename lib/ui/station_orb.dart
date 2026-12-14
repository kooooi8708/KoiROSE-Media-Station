import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import '../l10n.dart';

double _between(double value, double low, double high) {
  if (value < low) return low;
  if (value > high) return high;
  return value;
}

/// 插件会话只持有配置、图像和已提交的位置。拖动与动画不写设置。
class StationOrbController extends ChangeNotifier {
  StationOrbController(this.ctx) {
    _readSettings();
    try {
      final saved = ctx.host.storage.get(positionKey);
      if (saved is Map) {
        x = _fraction(saved['x'], 1.0);
        y = _fraction(saved['y'], 0.5);
        if (saved['edge'] == -1) edge = -1;
        if (saved['edge'] == 1) edge = 1;
      }
    } catch (_) {
      ctx.log('悬浮球位置不可读，使用默认位置');
    }
    _loadImage();
  }

  static const String positionKey = 'orb.position.v1';
  final RoseContext ctx;
  Uint8List? image;
  bool enabled = true;
  bool snap = true;
  bool shrink = true;
  bool animate = true;
  bool locked = false;
  double size = 48;
  double opacity = 0.9;
  double dockOpacity = 0.6;

  // x/y 是可移动范围的比例。edge 为 -1 左、0 自由、1 右。
  double x = 1;
  double y = 0.5;
  int edge = 0;
  int revision = 0;
  bool stopped = false;
  bool panelVisible = false;
  bool _queued = false;

  double _fraction(Object? v, double fallback) {
    if (v is num && v.isFinite) return _between(v.toDouble(), 0, 1);
    return fallback;
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await ctx.assets.image('cat.png').read();
      if (stopped) return;
      image = bytes;
      notifyListeners();
    } catch (_) {
      if (!stopped) ctx.log('黑猫图片未加载，使用音乐图标');
    }
  }

  Object? _get(String key) {
    try {
      return ctx.settings.get(key);
    } catch (_) {
      return null;
    }
  }

  double _number(String key, double fallback, double low, double high) {
    final raw = _get(key);
    if (raw is num && raw.isFinite) return _between(raw.toDouble(), low, high);
    return fallback;
  }

  void _readSettings() {
    enabled = _get('orbEnabled') != false;
    snap = _get('orbSnap') != false;
    shrink = _get('orbShrink') != false;
    animate = _get('orbAnimate') != false;
    locked = _get('orbLocked') == true;
    size = _number('orbSize', 48, 32, 80);
    opacity = _number('orbOpacity', 90, 20, 100) / 100;
    dockOpacity = _number('orbDockOpacity', 60, 20, 100) / 100;
  }

  void refresh() {
    if (stopped) return;
    _readSettings();
    revision++;
    notifyListeners();
  }

  // 面板在 initState/dispose 中报告状态，避免在宿主 build 期间重绘兄弟组件。
  void panelChanged(bool visible) {
    if (stopped) return;
    panelVisible = visible;
    if (_queued) return;
    _queued = true;
    Future<void>.microtask(() {
      _queued = false;
      if (!stopped) notifyListeners();
    });
  }

  Future<void> save(double nextX, double nextY, int side) async {
    if (stopped) return;
    x = nextX;
    y = nextY;
    edge = side;
    try {
      await ctx.host.storage
          .set(positionKey, <String, Object?>{'x': x, 'y': y, 'edge': edge});
    } catch (_) {
      if (!stopped) ctx.log('悬浮球位置未能写入扩展存储');
    }
  }

  Future<void> reset() async {
    if (stopped) return;
    final pending = save(1, 0.5, 0);
    revision++;
    notifyListeners();
    await pending;
  }

  @override
  void dispose() {
    stopped = true;
    image = null;
    super.dispose();
  }
}

class StationOrb extends StatelessWidget {
  const StationOrb({super.key, required this.controller, required this.onOpen});
  final StationOrbController controller;
  final Future<void> Function(BuildContext context) onOpen;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        if (controller.stopped ||
            !controller.enabled ||
            controller.panelVisible) {
          return const SizedBox.shrink();
        }
        return _OrbViewport(
          key: Key('orb_view_${controller.revision}'),
          controller: controller,
          onOpen: onOpen,
        );
      },
    );
  }
}

class _OrbViewport extends StatefulWidget {
  const _OrbViewport(
      {super.key, required this.controller, required this.onOpen});
  final StationOrbController controller;
  final Future<void> Function(BuildContext context) onOpen;

  @override
  State<_OrbViewport> createState() => _OrbViewportState();
}

class _OrbViewportState extends State<_OrbViewport> {
  double _keyboard = 0;
  bool _queued = false;
  double _target = 0;

  void _resize(double inset) {
    if (_target == inset) return;
    _target = inset;
    if (_queued) return;
    _queued = true;
    Future<void>.microtask(() {
      _queued = false;
      if (mounted && !widget.controller.stopped) {
        setState(() {
          _keyboard = _target;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints box) {
      final w = box.maxWidth;
      final h = box.maxHeight;
      if (!w.isFinite || !h.isFinite || w < 1 || h < 1) {
        return const SizedBox.shrink();
      }
      final available = h - _keyboard;
      // 资源和主题由父层解析，手指移动时复用图像组件。
      final bytes = widget.controller.image;
      final artwork = bytes == null
          ? const Icon(RoseIcons.musicNote, size: 20, color: Colors.black)
          : Image.memory(bytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: MediaStationL10n.t('点歌台'));
      final dark = RoseTheme.colorsOf(context).isDark;
      return Stack(children: <Widget>[
        // 沙箱未暴露 MediaQuery.viewInsetsOf。零宽度的独立 Scaffold
        // 只报告键盘避让后的可用高度，不占聊天触摸区域或宿主提示栏。
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 0,
          child: ScaffoldMessenger(
              child: Scaffold(
            primary: false,
            resizeToAvoidBottomInset: true,
            body: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints body) {
              _resize(h - body.maxHeight);
              return const SizedBox.shrink();
            }),
          )),
        ),
        if (available >= 32 && w >= 32)
          Positioned(
            left: 0,
            top: 0,
            width: w,
            height: available,
            child: _OrbMotion(
                controller: widget.controller,
                onOpen: widget.onOpen,
                artwork: artwork,
                dark: dark,
                width: w,
                height: available,
                landscapePhone: w > h && h < 550),
          ),
      ]);
    });
  }
}

class _OrbMotion extends StatefulWidget {
  const _OrbMotion(
      {required this.controller,
      required this.onOpen,
      required this.width,
      required this.height,
      required this.artwork,
      required this.dark,
      required this.landscapePhone});
  final StationOrbController controller;
  final Future<void> Function(BuildContext context) onOpen;
  final double width;
  final double height;
  final bool dark;
  final Widget artwork;
  final bool landscapePhone;

  @override
  State<_OrbMotion> createState() => _OrbMotionState();
}

class _OrbMotionState extends State<_OrbMotion> {
  StationOrbController get _model => widget.controller;
  late final Ticker _ticker;
  late double _x;
  late double _y;
  // 0 为自由状态，1 为吸附状态，过渡中按帧插值。
  late double _dock;
  double _fromDock = 0;
  double _fromX = 0;
  double _toDock = 0;
  double _toX = 0;
  double _flash = 0;
  bool _dragging = false;
  bool _tapping = false;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _ticker = Ticker(_tick);
    _restore();
  }

  void _restore() {
    _x = _model.x;
    _y = _model.y;
    _dock = _model.snap && _model.edge != 0 ? 1.0 : 0.0;
  }

  // SDK 没有 SafeArea，优先使用宿主约束，另为手机系统栏和横屏刘海留边。
  double get _size => _between(_model.size, 0,
      widget.width < widget.height ? widget.width : widget.height);
  double get _side => _between(
      widget.landscapePhone ? 48.0 : 8.0, 0, (widget.width - _size) / 2);
  double get _top => _between(52, 0, (widget.height - _size) / 2);
  double get _bottom => _top;
  double get _rangeX => widget.width - _side * 2 - _size;
  double get _rangeY => widget.height - _top - _bottom - _size;

  void _transition(double targetX, double targetDock) {
    _ticker.stop();
    _fromX = _x;
    _fromDock = _dock;
    _toX = targetX;
    _toDock = targetDock;
    if (_x != targetX || _dock != targetDock) _ticker.start();
  }

  void _tick(Duration elapsed) {
    if (_model.stopped) {
      _ticker.stop();
      return;
    }
    final t = _between(elapsed.inMilliseconds / (_tapping ? 138 : 240), 0, 1);
    if (t >= 1) _ticker.stop();
    if (_tapping) {
      setState(() {
        _flash = t < 0.4 ? t / 0.4 : (1 - t) / 0.6;
      });
      if (t >= 1) _tapping = false;
      return;
    }
    final eased = 1 - (1 - t) * (1 - t) * (1 - t);
    setState(() {
      if (!_dragging) _x = _fromX + (_toX - _fromX) * eased;
      _dock = _fromDock + (_toDock - _fromDock) * eased;
    });
  }

  Future<void> _open() async {
    if (_opening || _model.stopped || _model.panelVisible) return;
    _opening = true;
    try {
      await widget.onOpen(context);
    } finally {
      _opening = false;
    }
  }

  void _tap() {
    if (_dragging || _tapping || _opening || _model.stopped) return;
    // 动画只承担反馈，打开面板不依赖下一帧或动画完成。
    _open();
    if (_model.animate && mounted && !_model.stopped) {
      _ticker.stop();
      _tapping = true;
      _ticker.start();
    }
  }

  double _downX = 0;
  double _downY = 0;

  void _down(DragDownDetails details) {
    _downX = details.globalPosition.dx;
    _downY = details.globalPosition.dy;
  }

  void _start(DragStartDetails details) {
    if (_tapping || _opening || _model.locked) return;
    setState(() {
      _dragging = true;
      // 手势竞技场确认拖动时，补上越过触摸阈值前的位移。
      if (_rangeX > 0)
        _x =
            _between(_x + (details.globalPosition.dx - _downX) / _rangeX, 0, 1);
      if (_rangeY > 0)
        _y =
            _between(_y + (details.globalPosition.dy - _downY) / _rangeY, 0, 1);
    });
    _transition(_x, 0);
  }

  void _move(DragUpdateDetails details) {
    if (!_dragging) return;
    setState(() {
      if (_rangeX > 0) _x = _between(_x + details.delta.dx / _rangeX, 0, 1);
      if (_rangeY > 0) _y = _between(_y + details.delta.dy / _rangeY, 0, 1);
    });
  }

  void _end(DragEndDetails details) {
    if (!_dragging) return;
    setState(() {
      _dragging = false;
    });
    int edge = 0;
    if (_model.snap) {
      final gap = _rangeX * (_x < 0.5 ? _x : 1 - _x);
      if (gap + _side <= 24.0001 || gap <= 0.001) edge = _x < 0.5 ? -1 : 1;
    }
    final target = edge == 0 ? _x : (edge < 0 ? 0.0 : 1.0);
    _model.save(target, _y, edge);
    _transition(target, edge == 0 ? 0.0 : 1.0);
  }

  void _cancel() {
    if (!_dragging) return;
    _ticker.stop();
    setState(() {
      _dragging = false;
      _restore();
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = _size;
    final side =
        size * (1 - (_model.shrink ? 0.2 * _dock : 0.0)) * (1 - 0.12 * _flash);
    final opacity = _dragging
        ? 1.0
        : _model.opacity + (_model.dockOpacity - _model.opacity) * _dock;

    return Stack(children: <Widget>[
      Positioned(
        left: _side + _rangeX * _x + (size - side) * _x,
        top: _top + _rangeY * _y + (size - side) / 2,
        width: side,
        height: side,
        child: Opacity(
            opacity: opacity,
            child: Card(
              margin: EdgeInsets.zero,
              color: widget.dark
                  ? const Color(0xFFF3EDFF)
                  : const Color(0xFFFFFCFF),
              shadowColor: Colors.black54,
              surfaceTintColor: Colors.transparent,
              elevation: 3,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999)),
              clipBehavior: Clip.antiAlias,
              child: GestureDetector(
                key: const Key('station_orb'),
                behavior: HitTestBehavior.opaque,
                onPanDown: _down,
                onTap: _tap,
                onPanStart: _start,
                onPanUpdate: _move,
                onPanEnd: _end,
                onPanCancel: _cancel,
                child: Stack(children: <Widget>[
                  Positioned.fill(
                      child: Padding(
                    padding: EdgeInsets.all(side * 0.034),
                    child: widget.artwork,
                  )),
                  if (_flash > 0)
                    Positioned(
                        left: side * 0.035,
                        top: side * 0.24,
                        child: Opacity(
                            opacity: _flash,
                            child: Text('✦',
                                style: TextStyle(
                                    color: const Color(0xFF9860EF),
                                    height: 1,
                                    fontSize: side * 0.25)))),
                ]),
              ),
            )),
      ),
    ]);
  }
}
