import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import '../l10n.dart';
import '../services/playback_favorites.dart';

/// 只包裹音乐面板的操作区，原生按钮的构造、权限和事件均由宿主处理。
class PlaybackFavoriteActions extends StatefulWidget {
  const PlaybackFavoriteActions({
    super.key,
    required this.playback,
    required this.child,
  });

  final PlaybackFavorites playback;
  final Widget child;

  @override
  State<PlaybackFavoriteActions> createState() =>
      _PlaybackFavoriteActionsState();
}

class _PlaybackFavoriteActionsState extends State<PlaybackFavoriteActions> {
  Size? _area;
  Size? _cell;
  bool _queued = false;

  // SDK 没有公开 Wrap.children。只在操作区布局结束后读取直接子项尺寸，
  // 不复制、替换宿主子树，不依赖语言、屏幕坐标或特定的屏幕分辨率。
  List<BuildContext> _children(BuildContext node) {
    final parts = <BuildContext>[];
    node.visitChildElements((Element element) {
      parts.add(element);
    });
    return parts;
  }

  bool _sameSize(Size? a, Size? b) =>
      a?.width == b?.width && a?.height == b?.height;

  // 兼容等宽换行布局及两行独立按钮。若第四格已有操作，绝不复用它。
  Size? _freeCell(BuildContext host, Size area) {
    var node = host;
    for (var depth = 0; depth < 6; depth++) {
      final parts = _children(node);
      if (parts.length == 1 && _sameSize(parts.first.size, area)) {
        node = parts.first;
        continue;
      }

      if (parts.length == 3 &&
          _sameSize(parts[0].size, parts[1].size) &&
          _sameSize(parts[1].size, parts[2].size)) {
        return _checkedCell(area, parts[2].size);
      }

      if (parts.length != 2 && parts.length != 3) return null;
      if (parts.length == 3 && (parts[1].size?.height ?? 25) > 24) return null;
      final upper = parts.first;
      final lower = parts.last;
      if (upper.widget is! Row || lower.widget is! Row) return null;
      final first = _children(upper);
      final second = _children(lower);
      if (first.length < 2 ||
          first.length > 3 ||
          second.isEmpty ||
          second.length > 3) return null;
      final cell = second.first.size;
      if (!_sameSize(first.first.size, cell) ||
          !_sameSize(first.last.size, cell)) {
        return null;
      }
      for (var i = 1; i < second.length; i++) {
        final size = second[i].size;
        if (size == null || (size.width > 24 && size.height > 0)) return null;
      }
      return _checkedCell(area, cell);
    }
    return null;
  }

  Size? _checkedCell(Size area, Size? cell) {
    if (cell == null || cell.width < 88 || cell.height < 32 || cell.height > 64)
      return null;
    final columnGap = area.width - 2 * cell.width;
    final rowGap = area.height - 2 * cell.height;
    if (columnGap < 0 || columnGap > 24 || rowGap < 0 || rowGap > 24) {
      return null;
    }
    return cell;
  }

  void _measure(BuildContext host) {
    if (_queued) return;
    _queued = true;
    Future<void>.microtask(() {
      _queued = false;
      if (!mounted || !host.mounted) return;
      Size? extent;
      Size? free;
      try {
        extent = host.size;
        if (extent != null && extent.height > 0) {
          free = _freeCell(host, extent);
        }
      } catch (_) {
        // 某些客户端只提供封装后的控件，此时单独留一行，避免遮挡。
        free = null;
      }
      if (_sameSize(_area, extent) && _sameSize(_cell, free)) return;
      setState(() {
        _area = extent;
        _cell = free;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints box) {
      final bounded = box.maxWidth.isFinite;
      return ListenableBuilder(
        listenable: widget.playback,
        child: Builder(builder: (BuildContext host) {
          _measure(host);
          return widget.child;
        }),
        builder: (BuildContext context, Widget? original) {
          final area = _area;
          final cell = _cell;
          final visible = widget.playback.hasAudio &&
              area != null &&
              (!bounded || area.width == box.maxWidth || area.width == 0);
          final remaining = box.maxHeight - (area?.height ?? 0);
          final width = bounded && box.maxWidth >= 208
              ? (box.maxWidth - RoseSpacing.sm) / 2
              : (bounded ? box.maxWidth : 156.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                bounded ? CrossAxisAlignment.stretch : CrossAxisAlignment.end,
            children: <Widget>[
              Stack(fit: StackFit.passthrough, children: <Widget>[
                // 原控件在上层，始终优先接收点击，收藏按钮仅占空白单元格。
                if (visible && cell != null)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    width: cell.width,
                    height: cell.height,
                    child: _FavoriteButton(playback: widget.playback),
                  ),
                original!,
              ]),
              if (visible && cell == null && remaining >= 40)
                Padding(
                  padding: EdgeInsets.only(
                      top: remaining >= 48 && area.height > 0
                          ? RoseSpacing.sm
                          : 0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: width,
                      height: 40,
                      child: _FavoriteButton(playback: widget.playback),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    });
  }
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.playback});
  final PlaybackFavorites playback;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    final store = playback.store;
    final song = playback.song;
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, Widget? _) {
        final ready = store.readyForCurrentUser;
        final saved = ready && song != null && store.hasItem(song);
        final color = !ready || song == null
            ? colors.outline
            : (saved ? colors.onPrimary : colors.primary);
        final label =
            saved ? MediaStationL10n.t('已收藏') : MediaStationL10n.t('收藏歌曲');
        return Tooltip(
          message: song == null
              ? MediaStationL10n.t('无法识别当前歌曲的网易云 ID，请在点歌台搜索后收藏')
              : (saved ? MediaStationL10n.t('取消收藏') : label),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: saved ? colors.primary : Colors.transparent,
              borderRadius: RoseRadii.control,
              border: Border.all(color: saved ? colors.primary : color),
            ),
            child: InkWell(
              key: const Key('station_playback_heart'),
              borderRadius: RoseRadii.control,
              onTap: ready ? () => playback.toggle(song) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child:
                        Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                      Icon(
                          saved ? RoseIcons.favorite : RoseIcons.favoriteBorder,
                          size: 17,
                          color: color),
                      const SizedBox(width: 6),
                      Text(label,
                          maxLines: 1,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: color)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
