import 'package:flutter/foundation.dart';
import 'package:rose_ext/rose_ext.dart';

import '../l10n.dart';
import '../model/media_item.dart';
import '../sources/netease/netease_source.dart';
import 'favorites_store.dart';
import 'request_service.dart';

/// 每次插件激活只订阅一次，播放栏的重建不增加订阅。播放进度不参与歌曲识别。
class PlaybackFavorites extends ChangeNotifier {
  PlaybackFavorites(this._ctx, this.store, this._requests) {
    _uid = store.currentUid;
    try {
      _ctx.listen(_ctx.host.media.currentChanges, _update);
    } catch (error) {
      _ctx.log('无法订阅房间播放变化：$error');
    }
    refresh();
  }

  final RoseContext _ctx;
  final FavoritesStore store;
  final RequestService _requests;
  String _uid = '';
  RoseMedia? _current;
  MediaItem? song;
  bool _disposed = false;

  bool get hasAudio => _current != null && !_current!.isVideo;

  void refresh() {
    if (_disposed) return;
    try {
      _update(_ctx.host.media.current);
    } catch (_) {
      _update(null);
    }
  }

  void _update(RoseMedia? next) {
    if (_disposed) return;
    final uid = store.currentUid;
    final previous = _current;
    if (_uid != uid) {
      _uid = uid;
      store.ensureLoaded();
    } else if (previous?.url == next?.url &&
        previous?.title == next?.title &&
        previous?.artist == next?.artist &&
        previous?.isVideo == next?.isVideo &&
        previous?.platformCode == next?.platformCode &&
        previous?.coverUrl == next?.coverUrl &&
        previous?.durationSec == next?.durationSec &&
        previous?.requesterIsSelf == next?.requesterIsSelf) {
      return;
    }

    _current = next;
    song = identify(next, _requests.lastSelfRequest);
    notifyListeners();
  }

  void toggle(MediaItem? displayed) {
    if (_disposed) return;
    // 切歌事件可能尚未送到。只允许修改用户点击时看见的那一首。
    final owner = _uid;
    refresh();
    final current = song;
    if (owner != _uid || !store.readyForCurrentUser) return;
    if (displayed == null || current == null) {
      _ctx.host.ui.toast(MediaStationL10n.t('无法识别当前歌曲的网易云 ID，请在点歌台搜索后收藏'));
      return;
    }
    if (displayed.key != current.key) return;
    final added = store.toggle(current);
    _ctx.host.ui.toast(MediaStationL10n.trf(
      added ? '已收藏《{title}》' : '已取消收藏《{title}》',
      <String, String>{'title': current.title},
    ));
  }

  // RoseMedia 没有独立的单曲 ID，不能从歌名、队列位置或任意 URL 的 id 猜测。
  static MediaItem? identify(RoseMedia? media, MediaRequest? last) {
    if (media == null || media.isVideo || media.url.trim().isEmpty) return null;
    try {
      final raw = media.url.trim();
      final uri = Uri.tryParse(raw);
      String? id = _songId(uri);
      if (id == null &&
          media.platformCode == '@0' &&
          RegExp(r'^[1-9][0-9]*$').hasMatch(raw)) {
        id = raw;
      }
      if (id == null &&
          media.requesterIsSelf &&
          last != null &&
          !last.isVideo &&
          last.url == media.url &&
          last.originUrl != null) {
        id = _songId(Uri.tryParse(last.originUrl!));
      }
      if (id == null) return null;
      final fee = int.tryParse(uri?.queryParameters['vip'] ?? '');
      final seconds = media.durationSec;
      return MediaItem(
        source: MediaSourceId.netease,
        kind: MediaItemKind.song,
        mediaId: id,
        title: media.title.trim().isEmpty ? 'ID $id' : media.title.trim(),
        author: media.artist.trim(),
        coverUrl: normalizeHttpsUrl(media.coverUrl),
        durationSec: seconds.isFinite && seconds > 0 ? seconds.round() : null,
        websiteUrl: 'https://music.163.com/#/song?id=$id',
        fee: fee != null && fee >= 0 ? fee : 0,
      );
    } catch (_) {
      return null;
    }
  }

  static String? _songId(Uri? uri) {
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http'))
      return null;
    final host = uri.host.toLowerCase();
    final proxy = Uri.parse(NeteaseSource.streamBaseUrl);
    String? raw;
    if (host == proxy.host &&
        uri.path == proxy.path &&
        uri.queryParameters['platform'] == 'netease') {
      raw = uri.queryParameters['id'];
    } else if (host == 'music.163.com' || host.endsWith('.music.163.com')) {
      var source = uri;
      if ((uri.path == '/' || uri.path.isEmpty) &&
          uri.fragment.startsWith('/')) {
        source = Uri.parse(uri.fragment);
      }
      final path = source.path;
      final match = RegExp(r'^/(?:m/)?song(?:/([0-9]+))?/?$').firstMatch(path);
      if (match != null) {
        raw = match.group(1) ?? source.queryParameters['id'];
      } else if (path == '/song/media/outer/url') {
        raw = source.queryParameters['id']?.replaceFirst(RegExp(r'\.mp3$'), '');
      }
    }
    if (raw == null || !RegExp(r'^[0-9]+$').hasMatch(raw)) return null;
    final id = int.tryParse(raw);
    return id != null && id > 0 ? id.toString() : null;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
