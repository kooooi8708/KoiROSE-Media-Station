import 'package:flutter/widgets.dart';
import 'package:rose_ext/rose_ext.dart';

/// 根浮层可能与宿主的 Navigator 并列。借用已挂载的聊天区域请求宿主弹窗，
/// 不访问导航栈，不替换聊天控件。每次激活独立维护，卸载立即解除引用。
class PanelAnchors {
  final List<_PanelAnchorState> _pages = <_PanelAnchorState>[];

  void register(RoseContext ctx) {
    ctx.own(Disposable.from(() {
      _pages.clear();
    }));
    for (final area in const <String>[
      'chat.header.actions',
      'direct.header.actions',
      'composer.above',
      'room.playback.bar',
    ]) {
      ctx.own(ctx.slots.wrap(
          area,
          (BuildContext context, Widget child, Map<String, Object?> args) =>
              _PanelAnchor(anchors: this, child: child)));
    }
  }

  BuildContext? current() {
    for (int i = _pages.length - 1; i >= 0; i--) {
      final page = _pages[i];
      if (page.mounted && page.available) return page.context;
    }
    return null;
  }
}

class _PanelAnchor extends StatefulWidget {
  const _PanelAnchor({required this.anchors, required this.child});
  final PanelAnchors anchors;
  final Widget child;
  @override
  State<_PanelAnchor> createState() => _PanelAnchorState();
}

class _PanelAnchorState extends State<_PanelAnchor> {
  bool available = true;

  @override
  void initState() {
    super.initState();
    widget.anchors._pages.add(this);
  }

  @override
  void deactivate() {
    available = false;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    available = true;
  }

  @override
  void dispose() {
    widget.anchors._pages.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
