import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import '../l10n.dart';
import '../model/media_item.dart';
import '../services/batch_service.dart';
import '../services/favorites_store.dart';
import '../services/history_store.dart';
import '../services/request_service.dart';
import '../services/playlist_controller.dart';
import '../services/search_controller.dart';
import '../services/sync/sync_manager.dart';
import '../sources/bilibili/bilibili_source.dart';
import '../sources/bilibili/login.dart';
import '../sources/link_resolver.dart';
import '../sources/netease/netease_source.dart';
import 'bilibili_login_dialog.dart';
import 'collection_page.dart';
import 'favorites_tab.dart';
import 'link_tab.dart';
import 'search_tab.dart';

class StationSession {
  StationSession(this.search);
  final MediaSearchController search;
  int tab = 0;
  PlaylistController? playlist;
  String? playlistUid;
  bool inPlaylist = false;
  DateTime? playlistFetched;

  void checkPlaylistOwner(String uid) {
    if (playlistUid == uid) return;
    playlist?.dispose();
    playlist = null;
    playlistUid = uid;
    inPlaylist = false;
  }

  final Map<String, FavoriteViewState> _favoriteViews =
      <String, FavoriteViewState>{};

  FavoriteViewState favoritesFor(String uid) {
    final saved = _favoriteViews[uid];
    if (saved != null) return saved;
    final view = FavoriteViewState();
    _favoriteViews[uid] = view;
    return view;
  }

  void Function(bool visible)? onPanelChanged;
  BuildContext? active;
  bool canClose = false;
}

/// 点歌台主对话框内容区（由宿主 `showRoseAdaptiveModal` 承载外壳）。
///
/// 包含“搜索”“收藏”“链接”三个页签，以及歌单/专辑/多 P 原地内页。
class MediaStationDialog extends StatefulWidget {
  const MediaStationDialog({
    super.key,
    required this.ctx,
    required this.session,
    required this.ownModal,
    required this.netease,
    required this.bilibili,
    required this.linkResolver,
    required this.requestService,
    required this.batchService,
    required this.historyStore,
    required this.favoritesStore,
    this.biliAuth,
    this.syncManager,
  });

  final RoseContext ctx;
  final StationSession session;
  final bool ownModal;
  final NeteaseSource netease;
  final BilibiliSource bilibili;
  final LinkResolver linkResolver;
  final RequestService requestService;
  final BatchService batchService;
  final HistoryStore historyStore;
  final FavoritesStore favoritesStore;
  final BilibiliAuthStore? biliAuth;
  final SyncManager? syncManager;

  @override
  State<MediaStationDialog> createState() => _MediaStationDialogState();
}

class _MediaStationDialogState extends State<MediaStationDialog> {
  late final MediaSearchController _searchController;
  int get _tabIndex => widget.session.tab;
  set _tabIndex(int value) {
    widget.session.tab = value;
  }

  bool _deciding = false;
  String? _pendingLink;
  MediaCollectionDetail? _activeCollection;
  bool _openingCollection = false;

  @override
  void initState() {
    super.initState();
    _searchController = widget.session.search;
    widget.session.checkPlaylistOwner(widget.favoritesStore.currentUid);
    if (widget.session.inPlaylist) {
      _activeCollection = widget.session.playlist?.detail;
    }
    widget.session.active = context;
    widget.session.canClose = widget.ownModal;
    widget.session.onPanelChanged?.call(true);
    widget.favoritesStore.ensureLoaded();
    widget.syncManager?.onDialogOpened();
  }

  @override
  void dispose() {
    widget.syncManager?.onDialogClosed();
    if (widget.session.active == context) {
      widget.session.active = null;
      widget.session.onPanelChanged?.call(false);
      widget.session.canClose = false;
    }
    super.dispose();
  }

  Future<void> _handleItemPrimaryTap(MediaItem item) async {
    if (item.kind == MediaItemKind.playlist ||
        item.kind == MediaItemKind.album) {
      await _openCollectionFor(item);
      return;
    }

    if (item.source == MediaSourceId.bilibili &&
        item.kind == MediaItemKind.video &&
        item.pageNumber == null &&
        !item.isKetang) {
      if (_deciding) return;
      _deciding = true;
      try {
        final decision = await widget.bilibili.decide(item);
        if (!mounted) return;

        if (decision.shouldOpenCollection && decision.collection != null) {
          setState(() {
            _activeCollection = decision.collection;
          });
          return;
        }
        if (decision.directItem != null) {
          await widget.requestService.requestItem(decision.directItem!);
        }
      } catch (e) {
        if (!mounted) return;

        widget.ctx.host.ui.toast(e.toString());
      } finally {
        _deciding = false;
      }
      return;
    }

    try {
      await widget.requestService.requestItem(item);
    } catch (e) {
      if (!mounted) return;
      widget.ctx.host.ui.toast(e.toString());
    }
  }

  void _showDetail(MediaCollectionDetail detail) {
    final session = widget.session;
    session.checkPlaylistOwner(widget.favoritesStore.currentUid);
    if (detail.item.kind == MediaItemKind.playlist) {
      final old = session.playlist;
      final same = old != null && old.detail.item.key == detail.item.key;
      final source = widget.netease;
      final next = PlaylistController(
          detail, (List<String> ids) => source.loadTracksByIds(ids));
      if (same) next.offsets.addAll(old.offsets);
      final saved = same ? old.page : 1;
      next.page = saved > next.totalPages ? next.totalPages : saved;
      old?.dispose();
      session.playlist = next;
      session.playlistFetched = DateTime.now();
      session.inPlaylist = true;
      next.goTo(next.page);
    }
    setState(() {
      _openingCollection = false;
      _activeCollection = detail;
    });
  }

  Future<void> _openCollectionFor(MediaItem item) async {
    if (_openingCollection) return;
    final session = widget.session;
    session.checkPlaylistOwner(widget.favoritesStore.currentUid);
    final saved = session.playlist;
    final fetched = session.playlistFetched;
    // 主动返回再进入时短期复用详情。只关闭面板时直接在 initState 恢复，不限时。
    if (saved != null &&
        saved.detail.item.key == item.key &&
        fetched != null &&
        DateTime.now().difference(fetched).inMinutes < 5) {
      session.inPlaylist = true;
      setState(() {
        _activeCollection = saved.detail;
      });
      return;
    }
    setState(() {
      _openingCollection = true;
    });
    try {
      final detail = item.source == MediaSourceId.bilibili
          ? await widget.bilibili.drillDown(item)
          : item.kind == MediaItemKind.playlist
              ? await widget.netease.api.pagedPlaylistDetail(item.mediaId)
              : await widget.netease.drillDown(item);
      if (!mounted) return;
      _showDetail(detail);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _openingCollection = false;
      });
      widget.ctx.host.ui.toast(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MediaStationL10n.notifier,
      builder: (BuildContext context, Widget? _) {
        return SizedBox(
          height: 520,
          child: _openingCollection
              ? const Center(child: CircularProgressIndicator())
              : _activeCollection != null
                  ? CollectionPage(
                      key: const Key('media_station_collection'),
                      detail: _activeCollection!,
                      requestService: widget.requestService,
                      batchService: widget.batchService,
                      favoritesStore: widget.favoritesStore,
                      onToggleFavorite: _toggleFavorite,
                      onBack: () {
                        setState(() {
                          widget.session.inPlaylist = false;
                          _activeCollection = null;
                        });
                      },
                      playlist:
                          _activeCollection!.item.kind == MediaItemKind.playlist
                              ? widget.session.playlist
                              : null,
                    )
                  : Column(
                      key: const Key('media_station_tabs'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                          child: RoseTabBar(
                            selectedIndex: _tabIndex,
                            onChanged: (int index) {
                              setState(() {
                                _tabIndex = index;
                              });
                            },
                            items: <RoseTabItem>[
                              RoseTabItem(
                                label: MediaStationL10n.t('搜索'),
                                icon: RoseIcons.search,
                              ),
                              RoseTabItem(
                                label: MediaStationL10n.t('收藏'),
                                icon: RoseIcons.star,
                              ),
                              RoseTabItem(
                                label: MediaStationL10n.t('链接'),
                                icon: RoseIcons.link,
                              ),
                            ],
                          ),
                        ),
                        ListenableBuilder(
                          listenable: widget.batchService,
                          builder: (BuildContext context, Widget? _) {
                            if (!widget.batchService.isRunning ||
                                widget.batchService.activeTask == null) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                              child: BatchProgressBanner(
                                task: widget.batchService.activeTask!,
                                onStop: widget.batchService.cancel,
                              ),
                            );
                          },
                        ),
                        Expanded(
                          child: _tabIndex == 0
                              ? ListenableBuilder(
                                  listenable: widget.favoritesStore,
                                  builder: (BuildContext context, Widget? _) {
                                    final auth = widget.biliAuth;
                                    if (auth == null) {
                                      return _buildSearchTab(
                                          context, false, null);
                                    }
                                    return ListenableBuilder(
                                      listenable: auth,
                                      builder:
                                          (BuildContext context, Widget? _) {
                                        return _buildSearchTab(
                                          context,
                                          auth.isLoggedIn,
                                          () => _openBilibiliLogin(context),
                                        );
                                      },
                                    );
                                  },
                                )
                              : _tabIndex == 1
                                  ? FavoritesTab(
                                      key: const Key(
                                          'media_station_tab_favorites'),
                                      view: widget.session.favoritesFor(
                                          widget.favoritesStore.currentUid),
                                      favoritesStore: widget.favoritesStore,
                                      requestService: widget.requestService,
                                      onItemPrimaryTap: _handleItemPrimaryTap,
                                    )
                                  : LinkTab(
                                      key: const Key('media_station_tab_link'),
                                      resolver: widget.linkResolver,
                                      requestService: widget.requestService,
                                      historyStore: widget.historyStore,
                                      initialLink: _pendingLink,
                                      onOpenCollection: _showDetail,
                                    ),
                        ),
                      ],
                    ),
        );
      },
    );
  }

  Widget _buildSearchTab(
    BuildContext context,
    bool isBiliLoggedIn,
    void Function()? onTapBiliLogin,
  ) {
    return SearchTab(
      key: const Key('media_station_tab_search'),
      controller: _searchController,
      requestService: widget.requestService,
      isBilibiliLoggedIn: isBiliLoggedIn,
      onTapBilibiliLogin: onTapBiliLogin,
      showFavoriteButton: true,
      isFavoriteFn: (MediaItem item) => widget.favoritesStore.hasItem(item),
      onToggleFavorite: _toggleFavorite,
      onItemPrimaryTap: _handleItemPrimaryTap,
      onDetectLink: (String link) {
        setState(() {
          _pendingLink = link;
          _tabIndex = 2;
        });
      },
    );
  }

  Future<void> _openBilibiliLogin(BuildContext context) async {
    final auth = widget.biliAuth;
    if (auth == null) return;
    widget.session.canClose = false;
    try {
      await widget.ctx.host.ui.showModal<void>(
        context,
        title: MediaStationL10n.t('登录哔哩哔哩'),
        builder: (BuildContext _) =>
            BilibiliLoginDialog(authStore: auth, api: widget.bilibili.api),
      );
    } finally {
      if (mounted) widget.session.canClose = widget.ownModal;
    }
  }

  void _toggleFavorite(MediaItem item) {
    if (!item.isFavoritable) return;
    final added = widget.favoritesStore.toggle(item);
    widget.ctx.host.ui.toast(
      MediaStationL10n.trf(
        added ? '已收藏《{title}》' : '已取消收藏《{title}》',
        <String, String>{'title': item.title},
      ),
    );
  }
}
