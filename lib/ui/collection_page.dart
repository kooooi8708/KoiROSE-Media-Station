import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import '../l10n.dart';
import '../model/media_item.dart';
import '../services/batch_service.dart';
import '../services/request_service.dart';
import '../services/playlist_controller.dart';
import 'result_row.dart';
import 'list_pager.dart';
import '../services/favorites_store.dart';

/// 歌单、专辑与多 P 视频共用的内页（07-media-station.md §5.3、§5.4，设计图“歌单内页与批量点播”）。
class CollectionPage extends StatefulWidget {
  const CollectionPage({
    super.key,
    required this.detail,
    required this.requestService,
    required this.batchService,
    required this.onBack,
    this.playlist,
    required this.favoritesStore,
    required this.onToggleFavorite,
  });

  final MediaCollectionDetail detail;
  final RequestService requestService;
  final BatchService batchService;
  final void Function() onBack;
  final PlaylistController? playlist;
  final FavoritesStore favoritesStore;
  final void Function(MediaItem item) onToggleFavorite;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  late List<MediaItem> _tracks;
  final Set<String> _selectedKeys = <String>{};
  bool _shuffle = false;

  @override
  void initState() {
    super.initState();
    _tracks =
        widget.playlist == null ? widget.detail.tracks : const <MediaItem>[];
    for (var i = 0; i < _tracks.length; i++) {
      final t = _tracks[i];
      if (!t.noCopyright) {
        _selectedKeys.add(RequestService.trackKeyFor(t));
      }
    }
  }

  List<MediaItem> get _playableTracks {
    final out = <MediaItem>[];
    for (var i = 0; i < _tracks.length; i++) {
      if (!_tracks[i].noCopyright) out.add(_tracks[i]);
    }
    return out;
  }

  List<MediaItem> get _selectedTracks {
    final out = <MediaItem>[];
    for (var i = 0; i < _tracks.length; i++) {
      final t = _tracks[i];
      if (!t.noCopyright &&
          _selectedKeys.contains(RequestService.trackKeyFor(t))) {
        out.add(t);
      }
    }
    return out;
  }

  bool get _allPlayableSelected {
    final playable = _playableTracks;
    if (playable.isEmpty) return false;
    return _selectedTracks.length == playable.length;
  }

  void _toggleTrack(MediaItem track) {
    if (track.noCopyright) return;
    final key = RequestService.trackKeyFor(track);
    setState(() {
      if (_selectedKeys.contains(key)) {
        _selectedKeys.remove(key);
      } else {
        _selectedKeys.add(key);
      }
    });
  }

  void _toggleSelectAll() {
    final playable = _playableTracks;
    setState(() {
      if (_allPlayableSelected) {
        _selectedKeys.clear();
      } else {
        for (var i = 0; i < playable.length; i++) {
          _selectedKeys.add(RequestService.trackKeyFor(playable[i]));
        }
      }
    });
  }

  void _startSelected() {
    final selected = _selectedTracks;
    if (selected.isEmpty) return;
    widget.batchService.startBatch(
      collectionKey: widget.detail.item.key,
      collectionTitle: widget.detail.item.title,
      selectedTracks: selected,
      allPlayableSelected: _allPlayableSelected,
      description: widget.detail.description,
      shuffle: _shuffle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    final item = widget.detail.item;
    final isVideo = item.kind == MediaItemKind.video;
    final kindText = isVideo
        ? MediaStationL10n.t('多 P 视频')
        : (item.kind == MediaItemKind.album
            ? MediaStationL10n.t('专辑')
            : MediaStationL10n.t('歌单'));
    final totalNum = item.trackCount ??
        widget.playlist?.length ??
        (widget.detail.trackIds.isNotEmpty
            ? widget.detail.trackIds.length
            : _tracks.length);
    final countText = isVideo
        ? MediaStationL10n.trf(
            '共 {count} P',
            <String, String>{'count': '$totalNum'},
          )
        : MediaStationL10n.trf(
            '{count} 首',
            <String, String>{'count': '$totalNum'},
          );
    final metaParts = <String>[kindText];
    if (item.author.isNotEmpty) metaParts.add(item.author);
    metaParts.add(countText);

    final selectedCount = _selectedTracks.length;
    final allSelected = _allPlayableSelected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            children: <Widget>[
              Tooltip(
                message: MediaStationL10n.t('返回搜索结果'),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: IconButton(
                      icon: Icon(
                        RoseIcons.arrowBack,
                        size: 18,
                        color: colors.onSurface,
                      ),
                      onPressed: widget.onBack,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: item.coverUrl.isNotEmpty
                      ? RoseCachedImage(
                          url: item.coverUrl,
                          width: 48,
                          height: 48,
                          borderRadius: BorderRadius.circular(10),
                        )
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                          ),
                          child: Center(
                            child: Icon(
                              isVideo
                                  ? RoseIcons.videocam
                                  : RoseIcons.musicNote,
                              size: 20,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.isFavoritable)
                _FavoriteStar(
                    item: item,
                    store: widget.favoritesStore,
                    onToggle: widget.onToggleFavorite,
                    header: true),
            ],
          ),
        ),
        if (widget.playlist != null)
          Expanded(
              child: _PlaylistBody(owner: widget, controller: widget.playlist!))
        else ...<Widget>[
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  itemCount: _tracks.length,
                  itemBuilder: (BuildContext context, int index) {
                    final track = _tracks[index];
                    final selected = !track.noCopyright &&
                        _selectedKeys
                            .contains(RequestService.trackKeyFor(track));
                    return _SelectableTrackRow(
                      track: track,
                      favorite: track.kind == MediaItemKind.song &&
                              track.isFavoritable
                          ? _FavoriteStar(
                              item: track,
                              store: widget.favoritesStore,
                              onToggle: widget.onToggleFavorite)
                          : null,
                      selected: selected,
                      showDivider: index > 0,
                      onToggle: () => _toggleTrack(track),
                    );
                  },
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: widget.batchService,
            builder: (BuildContext context, Widget? _) {
              if (widget.batchService.isRunning &&
                  widget.batchService.activeTask != null) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: BatchProgressBanner(
                    task: widget.batchService.activeTask!,
                    onStop: widget.batchService.cancel,
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        MediaStationL10n.trf(
                          '已选 {count} 首',
                          <String, String>{'count': '$selectedCount'},
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed:
                          _playableTracks.isEmpty ? null : _toggleSelectAll,
                      child: Text(
                        allSelected
                            ? MediaStationL10n.t('取消全选')
                            : MediaStationL10n.t('全选'),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _OrderToggle(
                      shuffle: _shuffle,
                      onChanged: (bool value) {
                        setState(() {
                          _shuffle = value;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: selectedCount == 0 ? null : _startSelected,
                      child: Text(MediaStationL10n.t('点播所选')),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

/// 歌单沿用收藏单曲的行和分页栏。歌单、单曲星标和点播状态各自监听。
class _PlaylistBody extends StatelessWidget {
  const _PlaylistBody({required this.owner, required this.controller});
  final CollectionPage owner;
  final PlaylistController controller;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    final c = controller;
    final service = owner.batchService;
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: c.length == 0
                      ? Center(child: Text(MediaStationL10n.t('歌单暂无歌曲')))
                      : _PlaylistList(
                          key: Key('playlist_${c.page}'),
                          owner: owner,
                          controller: c,
                          page: c.page,
                        ),
                ),
              ),
            ),
            if (c.failedPage != null && c.failedPage != c.page)
              TextButton(
                onPressed: () => c.goTo(c.failedPage!),
                child: Text(
                    '${MediaStationL10n.t('歌曲加载失败')} · ${MediaStationL10n.t('重试')}'),
              ),
            if (c.length > 0)
              ListPager(
                page: c.page,
                totalPages: c.totalPages,
                loading: c.loading,
                onChange: (int page) => c.goTo(page),
                action: TextButton(
                  onPressed: c.toggleBatch,
                  child: Text(c.batch
                      ? MediaStationL10n.t('退出批量')
                      : MediaStationL10n.t('批量点播')),
                ),
              ),
            ListenableBuilder(
              listenable: service,
              builder: (BuildContext context, Widget? _) {
                if (service.isRunning && service.activeTask != null) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: BatchProgressBanner(
                      task: service.activeTask!,
                      onStop: service.cancel,
                    ),
                  );
                }
                if (!c.batch) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                        Text(
                          MediaStationL10n.trf('已选 {count} 首',
                              <String, String>{'count': '${c.selectedCount}'}),
                          style: TextStyle(
                              fontSize: 12, color: colors.onSurfaceVariant),
                        ),
                        TextButton(
                          onPressed: c.playableCount == 0 ? null : c.toggleAll,
                          child: Text(c.allSelected
                              ? MediaStationL10n.t('取消全选')
                              : MediaStationL10n.t('全选')),
                        ),
                      ]),
                      Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                        _OrderToggle(
                            shuffle: c.shuffle, onChanged: c.setShuffle),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: c.selectedCount == 0
                              ? null
                              : () => service.startPlaylist(c),
                          child: Text(MediaStationL10n.t('点播所选')),
                        ),
                      ]),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _PlaylistList extends StatefulWidget {
  const _PlaylistList(
      {super.key,
      required this.owner,
      required this.controller,
      required this.page});
  final CollectionPage owner;
  final PlaylistController controller;
  final int page;
  @override
  State<_PlaylistList> createState() => _PlaylistListState();
}

class _PlaylistListState extends State<_PlaylistList> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController(
      initialScrollOffset: widget.controller.offsets[widget.page] ?? 0.0,
      keepScrollOffset: false,
    );
    _scroll.addListener(_save);
  }

  void _save() {
    if (!_scroll.hasClients) return;
    final offset = _scroll.offset;
    widget.controller.offsets[widget.page] = offset < 0 ? 0.0 : offset;
  }

  @override
  void dispose() {
    _scroll.removeListener(_save);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final ids = c.visibleIds;
    final owner = widget.owner;
    final service = owner.requestService;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      itemCount: ids.length,
      itemBuilder: (BuildContext context, int index) {
        final id = ids[index];
        final song = c.track(id);
        if (song == null) {
          return SizedBox(
            height: index > 0 ? 57 : 56,
            child: c.loading
                ? null
                : TextButton(
                    onPressed: () => c.goTo(c.page),
                    child: Text(
                        '${MediaStationL10n.t('歌曲不可用')} · ${MediaStationL10n.t('重试')}'),
                  ),
          );
        }
        String? previous;
        Widget? cached;
        return ListenableBuilder(
          listenable: service,
          builder: (BuildContext context, Widget? _) {
            final status = service.statusOf(song);
            if (previous == status && cached != null) return cached!;
            previous = status;
            cached = MediaResultRow(
              item: song,
              requestStatus: status,
              showDivider: index > 0,
              showKindBadge: !c.batch,
              unavailable: song.noCopyright,
              leading: c.batch
                  ? SizedBox(
                      width: 36,
                      child: Checkbox(
                        value: c.isSelected(id),
                        onChanged:
                            song.noCopyright ? null : (bool? _) => c.toggle(id),
                      ),
                    )
                  : null,
              favoriteAction: song.isFavoritable
                  ? _FavoriteStar(
                      item: song,
                      store: owner.favoritesStore,
                      onToggle: owner.onToggleFavorite)
                  : null,
              onPrimaryTap: () => service.requestItem(song),
            );
            return cached!;
          },
        );
      },
    );
  }
}

/// 批量任务进行中横幅（同时用于内页底部和对话框页签下方）。
class BatchProgressBanner extends StatelessWidget {
  const BatchProgressBanner({
    super.key,
    required this.task,
    required this.onStop,
  });

  final BatchTaskState task;
  final void Function() onStop;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    final double? progress = task.total > 0
        ? (task.phase == BatchPhase.preparing ? null : task.sent / task.total)
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    task.headlineText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${task.sent} / ${task.total}',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                TextButton(
                  onPressed: onStop,
                  child: Text(MediaStationL10n.t('停止')),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: LinearProgressIndicator(value: progress),
            ),
            const SizedBox(height: 6),
            Text(
              MediaStationL10n.t('可以关闭窗口，点播会在后台继续。'),
              style: TextStyle(
                fontSize: 12,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectableTrackRow extends StatelessWidget {
  const _SelectableTrackRow({
    required this.track,
    required this.favorite,
    required this.selected,
    required this.showDivider,
    required this.onToggle,
  });

  final MediaItem track;
  final Widget? favorite;
  final bool selected;
  final bool showDivider;
  final void Function() onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    final dur = formatDurationSec(track.durationSec);

    final Widget row = InkWell(
      onTap: track.noCopyright ? null : onToggle,
      child: SizedBox(
        height: 46,
        child: Row(
          children: <Widget>[
            Checkbox(
              value: selected,
              onChanged: track.noCopyright ? null : (bool? _) => onToggle(),
            ),
            Expanded(
              child: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: colors.onSurface),
              ),
            ),
            if (track.noCopyright) ...<Widget>[
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    MediaStationL10n.t('无版权'),
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
            if (dur.isNotEmpty) ...<Widget>[
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  dur,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (showDivider) Divider(height: 1, color: colors.outlineVariant),
        // 星标和勾选区是并列的点击目标，互不触发。
        Row(children: <Widget>[
          Expanded(
              child:
                  track.noCopyright ? Opacity(opacity: 0.5, child: row) : row),
          if (favorite != null)
            SizedBox(width: 44, height: 46, child: favorite),
        ]),
      ],
    );
  }
}

class _OrderToggle extends StatelessWidget {
  const _OrderToggle({
    required this.shuffle,
    required this.onChanged,
  });

  final bool shuffle;
  final void Function(bool shuffle) onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _OrderOption(
              label: MediaStationL10n.t('顺序'),
              selected: !shuffle,
              onTap: () => onChanged(false),
            ),
            _OrderOption(
              label: MediaStationL10n.t('乱序'),
              selected: shuffle,
              onTap: () => onChanged(true),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderOption extends StatelessWidget {
  const _OrderOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final void Function() onTap;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? colors.secondaryContainer : Colors.transparent,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected
                  ? colors.onSecondaryContainer
                  : colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

// 歌单和单曲使用相同的收藏键规则。监听范围仅限已挂载的星标。
class _FavoriteStar extends StatelessWidget {
  const _FavoriteStar(
      {required this.item,
      required this.store,
      required this.onToggle,
      this.header = false});
  final MediaItem item;
  final FavoritesStore store;
  final void Function(MediaItem item) onToggle;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    bool? previous;
    Widget? cached;
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, Widget? _) {
        final marked = store.hasItem(item);
        if (cached != null && previous == marked) return cached!;
        previous = marked;
        cached = Tooltip(
          message:
              marked ? MediaStationL10n.t('取消收藏') : MediaStationL10n.t('收藏'),
          child: IconButton(
            key: Key('favorite_${item.key}'),
            icon: Icon(marked ? RoseIcons.star : RoseIcons.starBorder,
                size: header ? 20 : 18,
                color: marked ? colors.primary : colors.onSurfaceVariant),
            onPressed: () => onToggle(item),
          ),
        );
        return cached!;
      },
    );
  }
}
