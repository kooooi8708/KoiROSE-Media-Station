import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import '../l10n.dart';
import '../model/favorite.dart';
import '../model/media_item.dart';
import '../services/favorites_store.dart';
import '../services/request_service.dart';
import 'result_row.dart';
import 'list_pager.dart';

/// 由插件会话持有。筛选和页码属于用户的浏览状态，不能跟随页签销毁。
class FavoriteViewState {
  String filter = FavoriteFilterGroup.all;
  int page = 1;
  final Map<String, double> offsets = <String, double>{};
}

/// 收藏页签（07-media-station.md §5.7，设计图“收藏与链接”）。
///
/// 按类型筛选（全部 / 单曲 / 歌单与专辑 / 视频），每页 10 条；
/// 单曲与视频直接点播，歌单与专辑进入内页。
class FavoritesTab extends StatefulWidget {
  const FavoritesTab({
    super.key,
    required this.view,
    required this.favoritesStore,
    required this.requestService,
    required this.onItemPrimaryTap,
  });

  final FavoriteViewState view;
  final FavoritesStore favoritesStore;
  final RequestService requestService;
  final void Function(MediaItem item) onItemPrimaryTap;

  @override
  State<FavoritesTab> createState() => _FavoritesTabState();
}

class _FavoritesTabState extends State<FavoritesTab> {
  static const int _pageSize = 10;

  String get _filterGroup => widget.view.filter;
  int get _page => widget.view.page;

  @override
  void initState() {
    super.initState();
    widget.favoritesStore.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    return ListenableBuilder(
      listenable: widget.favoritesStore,
      builder: (BuildContext context, Widget? _) {
        final totalActive = widget.favoritesStore.activeCount;
        final filtered = widget.favoritesStore.query(filterGroup: _filterGroup);
        final totalPages = filtered.isEmpty
            ? 1
            : ((filtered.length + _pageSize - 1) ~/ _pageSize);
        final safePage =
            _page > totalPages ? totalPages : (_page < 1 ? 1 : _page);
        final start = (safePage - 1) * _pageSize;
        final end = start + _pageSize > filtered.length
            ? filtered.length
            : start + _pageSize;
        final pageItems = start < filtered.length
            ? filtered.sublist(start, end)
            : const <Favorite>[];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: _buildFilterChips()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    MediaStationL10n.trf('{count} 项', <String, String>{
                      'count': '${filtered.length}',
                    }),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildBody(colors, totalActive, pageItems, safePage),
              ),
            ),
            if (filtered.isNotEmpty)
              ListPager(
                page: safePage,
                totalPages: totalPages,
                onChange: (int value) {
                  setState(() {
                    widget.view.page = value;
                  });
                },
              ),
          ],
        );
      },
    );
  }

  List<Widget> _buildFilterChips() {
    const specs = <List<String>>[
      <String>[FavoriteFilterGroup.all, '全部'],
      <String>[FavoriteFilterGroup.song, '单曲'],
      <String>[FavoriteFilterGroup.collection, '歌单与专辑'],
      <String>[FavoriteFilterGroup.video, '视频'],
    ];
    final out = <Widget>[];
    for (var i = 0; i < specs.length; i++) {
      final group = specs[i][0];
      final label = MediaStationL10n.t(specs[i][1]);
      if (i > 0) out.add(const SizedBox(width: 6));
      out.add(
        ChoiceChip(
          label: Text(label),
          selected: _filterGroup == group,
          onSelected: (bool selected) {
            if (!selected) return;
            setState(() {
              widget.view.filter = group;
              widget.view.page = 1;
            });
          },
        ),
      );
    }
    return out;
  }

  Widget _buildBody(
    RoseColors colors,
    int totalActive,
    List<Favorite> pageItems,
    int page,
  ) {
    if (totalActive == 0) {
      return RoseEmptyState(
        icon: RoseIcons.starBorder,
        title: MediaStationL10n.t('还没有收藏。在搜索结果上点星标，它们会出现在这里'),
      );
    }

    if (pageItems.isEmpty) {
      return RoseEmptyState(
        icon: RoseIcons.starBorder,
        title: MediaStationL10n.t('当前分类下还没有收藏'),
      );
    }

    final slot = '${_filterGroup}_$page';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: _FavoriteList(
          key: Key('favorites_${widget.favoritesStore.currentUid}_$slot'),
          view: widget.view,
          slot: slot,
          builder: (ScrollController scroll) => ListView.builder(
                controller: scroll,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                itemCount: pageItems.length,
                itemBuilder: (BuildContext context, int index) {
                  final fav = pageItems[index];
                  final item = fav.toMediaItem();
                  final service = widget.requestService;
                  String? previous;
                  Widget? cached;
                  return ListenableBuilder(
                    listenable: service,
                    builder: (BuildContext context, Widget? _) {
                      final status = service.statusOf(item);
                      if (previous == status && cached != null) return cached!;
                      previous = status;
                      cached = MediaResultRow(
                        item: item,
                        requestStatus: status,
                        showDivider: index > 0,
                        showKindBadge: true,
                        showFavoriteButton: true,
                        isFavorite: true,
                        onToggleFavorite: () {
                          widget.favoritesStore.remove(fav.key);
                        },
                        onPrimaryTap: () => widget.onItemPrimaryTap(item),
                      );
                      return cached!;
                    },
                  );
                },
              )),
    );
  }
}

// 只有筛选、账号或页码变化才替换滚动控制器，点播状态变化不会重建列表。
class _FavoriteList extends StatefulWidget {
  const _FavoriteList(
      {super.key,
      required this.view,
      required this.slot,
      required this.builder});
  final FavoriteViewState view;
  final String slot;
  final Widget Function(ScrollController scroll) builder;
  @override
  State<_FavoriteList> createState() => _FavoriteListState();
}

class _FavoriteListState extends State<_FavoriteList> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController(
      initialScrollOffset: widget.view.offsets[widget.slot] ?? 0.0,
      keepScrollOffset: false,
    );
    _scroll.addListener(_save);
  }

  void _save() {
    if (!_scroll.hasClients) return;
    final offset = _scroll.offset;
    widget.view.offsets[widget.slot] = offset < 0 ? 0.0 : offset;
  }

  @override
  Widget build(BuildContext context) => widget.builder(_scroll);

  @override
  void dispose() {
    _scroll.removeListener(_save);
    _scroll.dispose();
    super.dispose();
  }
}
