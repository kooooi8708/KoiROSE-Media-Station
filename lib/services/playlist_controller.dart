import 'package:flutter/foundation.dart';

import '../model/media_item.dart';

/// 歌单视图属于一次插件会话。只有索引常驻，缺少的歌曲按页查询。
class PlaylistController extends ChangeNotifier {
  PlaylistController(this.detail, this._load) {
    final seen = <String>{};
    for (final id in detail.trackIds) {
      if (id.isNotEmpty && seen.add(id)) _ids.add(id);
    }
    for (final song in detail.tracks) {
      if (song.mediaId.isEmpty) continue;
      if (seen.add(song.mediaId)) _ids.add(song.mediaId);
      _remember(song);
    }
  }

  static const int pageSize = 10;
  final MediaCollectionDetail detail;
  final Future<List<MediaItem>> Function(List<String>) _load;
  final List<String> _ids = <String>[];
  final Map<String, MediaItem> _tracks = <String, MediaItem>{};
  final Map<int, double> offsets = <int, double>{};
  final Set<String> _blocked = <String>{};
  final Set<String> _exceptions = <String>{};
  bool _selectAll = false;
  bool _disposed = false;
  bool batch = false;
  bool shuffle = false;
  int page = 1;
  bool loading = false;
  int? failedPage;

  int get length => _ids.length;
  int get totalPages => length == 0 ? 1 : (length + pageSize - 1) ~/ pageSize;
  List<String> get visibleIds => _pageIds(page);
  MediaItem? track(String id) => _tracks[id];

  List<String> _pageIds(int target) {
    final start = (target - 1) * pageSize;
    final stop = start + pageSize;
    return _ids.sublist(start, stop > length ? length : stop);
  }

  void _remember(MediaItem song) {
    _tracks[song.mediaId] = song;
    if (song.noCopyright) {
      _blocked.add(song.mediaId);
      _exceptions.remove(song.mediaId);
    }
  }

  // 提交新页前保留原来的数据和滚动控制器。接口乱序或缺项时不挪动后续歌曲。
  Future<void> goTo(int target) async {
    if (_disposed || loading || target < 1 || target > totalPages) return;
    final missing = <String>[];
    for (final id in _pageIds(target)) {
      if (!_tracks.containsKey(id)) missing.add(id);
    }
    failedPage = null;
    if (missing.isNotEmpty) {
      loading = true;
      notifyListeners();
      try {
        final songs = await _load(missing);
        if (_disposed) return;
        for (final song in songs) {
          if (missing.contains(song.mediaId)) _remember(song);
        }
      } catch (_) {
        if (_disposed) return;
        failedPage = target;
      }
      loading = false;
    }
    if (failedPage == null) page = target;
    notifyListeners();
  }

  void toggleBatch() {
    batch = !batch;
    _selectAll = false;
    _exceptions.clear();
    notifyListeners();
  }

  void setShuffle(bool value) {
    shuffle = value;
    notifyListeners();
  }

  int get playableCount => length - _blocked.length;
  int get selectedCount =>
      _selectAll ? playableCount - _exceptions.length : _exceptions.length;
  bool get allSelected => playableCount > 0 && selectedCount == playableCount;
  bool isSelected(String id) =>
      !_blocked.contains(id) && _selectAll != _exceptions.contains(id);

  void toggle(String id) {
    if (!batch || _blocked.contains(id) || !_tracks.containsKey(id)) return;
    if (!_exceptions.remove(id)) _exceptions.add(id);
    notifyListeners();
  }

  // 全选是全歌单的默认值，例外项是手动取消的歌。翻页不会改变这个默认值。
  void toggleAll() {
    if (!batch) return;
    _selectAll = !allSelected;
    _exceptions.clear();
    notifyListeners();
  }

  List<String> selection() {
    final ids = <String>[];
    for (final id in _ids) {
      if (isSelected(id)) ids.add(id);
    }
    return ids;
  }

  PlaylistQueue queue(List<String> ids) => PlaylistQueue(ids, _tracks, _load);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 只保留提交时的顺序与数据，不引用视图。后台按提交顺序补全小批详情，不加载图片。
class PlaylistQueue {
  PlaylistQueue(this.ids, this._known, this._load);
  final List<String> ids;
  final Map<String, MediaItem> _known;
  final Future<List<MediaItem>> Function(List<String>) _load;
  final Map<String, MediaItem> _chunk = <String, MediaItem>{};
  int _start = 0;
  int _end = 0;

  Future<MediaItem?> resolve(int index) async {
    final id = ids[index];
    final cached = _known[id];
    if (cached != null) return cached;
    if (index < _start || index >= _end) {
      final missing = <String>[];
      _start = index;
      _end = index;
      while (_end < ids.length && _end < index + PlaylistController.pageSize) {
        final next = ids[_end];
        if (!_known.containsKey(next)) missing.add(next);
        _end++;
      }
      final songs = await _load(missing);
      _chunk.clear();
      for (final song in songs) {
        _chunk[song.mediaId] = song;
      }
    }
    return _chunk[id];
  }
}
