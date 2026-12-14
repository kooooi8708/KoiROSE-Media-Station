import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_station/media_station_plugin.dart';
import 'package:media_station/model/media_item.dart';
import 'package:media_station/services/playback_favorites.dart';
import 'package:media_station/sources/netease/netease_source.dart';
import 'package:media_station/ui/media_station_dialog.dart';
import 'package:rose_ext/rose_ext.dart';

import 'fake_host.dart';

const _bar = 'room.playback.bar';
const _actions = 'room.media.actions';
const _heartKey = Key('station_playback_heart');
const _controlKey = Key('original_playback_control');
const _cutKey = Key('original_cut_control');
const _song = MediaItem(
  source: MediaSourceId.netease,
  kind: MediaItemKind.song,
  mediaId: '186016',
  title: '晴天',
  author: '周杰伦',
  durationSec: 269,
  websiteUrl: 'https://music.163.com/#/song?id=186016',
);

RoseMedia _playing(String url,
    {bool self = false, bool video = false, double position = 17}) {
  // Deliberately keep metadata identical across IDs. A title alone must
  // never transfer another recording's favorite state to the current one.
  return RoseMedia(
    url: url,
    title: _song.title,
    artist: _song.author,
    coverUrl: '',
    requesterName: self ? '我' : '好友',
    requesterIsSelf: self,
    durationSec: 269,
    positionSec: position,
    isVideo: video,
    platformCode: video ? '!7' : '@0',
  );
}

class _PlaybackHost {
  _PlaybackHost(RoseMedia? initial) {
    host.media.currentValue = initial;
    ctx = FakeRoseContext(host: host);
    MediaStationPlugin().activate(ctx);
  }

  final host = FakeRoseHost();
  late final FakeRoseContext ctx;
  int hostTaps = 0;
  final actionTaps = <String>[];

  Widget _buildBar(BuildContext context) {
    final bar = SizedBox(
      height: 52,
      child: Row(children: [
        IconButton(
          key: _controlKey,
          icon: const Icon(Icons.pause),
          onPressed: () => hostTaps++,
        ),
        const Expanded(child: Text('房间播放器')),
      ]),
    );
    return ctx.slots.wrapped[_bar]?.call(context, bar, const {}) ?? bar;
  }

  Widget _buildActions(BuildContext context) {
    Widget action(String label, {Key? key}) => SizedBox(
          width: 176,
          height: 40,
          child: OutlinedButton(
            key: key,
            onPressed: () => actionTaps.add(label),
            child: Text(label),
          ),
        );
    return ctx.slots.wrapped[_actions]!(
      context,
      Wrap(spacing: 8, runSpacing: 8, children: [
        action('同步播放'),
        action('静音'),
        action('直接切歌', key: _cutKey),
      ]),
      const {},
    );
  }

  Future<void> mount(WidgetTester tester, {bool panel = false}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: Column(children: [
              Builder(key: const Key(_bar), builder: _buildBar),
              Builder(key: const Key(_actions), builder: _buildActions),
              if (panel)
                Expanded(
                  child: Builder(
                    builder: (context) => ctx.slots
                        .replaced['media.request.dialog']!(context, const {}),
                  ),
                ),
            ]),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    ctx.disposeAll();
    expect(ctx.slots.wrapped.containsKey(_bar), isFalse);
    expect(ctx.slots.wrapped.containsKey(_actions), isFalse);
    expect(host.media.hasPlaybackListeners, isFalse);
    host.media.setCurrent(_playing(_song.websiteUrl));
    await tester.pump();
    expect(tester.takeException(), isNull);
  }
}

void _expectHeart(WidgetTester tester, bool marked) {
  final heart = find.byKey(_heartKey);
  expect(heart, findsOneWidget);
  expect(find.descendant(of: find.byKey(const Key(_bar)), matching: heart),
      findsNothing);
  expect(find.descendant(of: find.byKey(const Key(_actions)), matching: heart),
      findsOneWidget);
  expect(
      find.descendant(of: heart, matching: find.text(marked ? '已收藏' : '收藏歌曲')),
      findsOneWidget);
  final cut = tester.getRect(find.byKey(_cutKey));
  final button = tester.getRect(heart);
  expect(cut.size, const Size(176, 40));
  expect(button, cut.shift(const Offset(184, 0)),
      reason: '收藏按钮应与直接切歌同宽、同高、同一行，中间留 8 dp');
  expect(
    find.descendant(
      of: heart,
      matching:
          find.byIcon(marked ? RoseIcons.favorite : RoseIcons.favoriteBorder),
    ),
    findsOneWidget,
  );
}

void main() {
  testWidgets('播放器操作区可收藏他人的点播，与单曲收藏双向同步并保留原按钮', (tester) async {
    final fixture = _PlaybackHost(
        _playing(NeteaseSource.buildSongStreamUrl(_song.mediaId, fee: 8)));
    await fixture.mount(tester);
    expect(find.byType(MediaStationDialog), findsNothing);
    _expectHeart(tester, false);
    await tester.tap(find.byKey(_controlKey));
    for (final action in ['同步播放', '静音', '直接切歌']) {
      await tester.tap(find.text(action));
    }
    await tester.pumpAndSettle();
    expect(fixture.hostTaps, 1);
    expect(fixture.actionTaps, ['同步播放', '静音', '直接切歌']);
    _expectHeart(tester, false);

    await tester.tap(find.byKey(_heartKey));
    await tester.pumpAndSettle();
    _expectHeart(tester, true);
    expect(fixture.hostTaps, 1);
    expect(find.byType(MediaStationDialog), findsNothing);
    await fixture.mount(tester, panel: true);
    final dialog =
        tester.widget<MediaStationDialog>(find.byType(MediaStationDialog));
    final store = dialog.favoritesStore;
    expect(store.hasItem(_song), isTrue);
    expect(store.activeCount, 1);
    expect(store.query(filterGroup: 'song').single.toMediaItem().mediaId,
        _song.mediaId);

    await tester.tap(find.byKey(_heartKey));
    await tester.pumpAndSettle();
    _expectHeart(tester, false);
    expect(store.activeCount, 0);

    store.toggle(_song);
    await tester.pumpAndSettle();
    _expectHeart(tester, true);
    store.toggle(_song);
    await tester.pumpAndSettle();
    _expectHeart(tester, false);
    expect(fixture.host.media.requested, isEmpty);
    expect(fixture.hostTaps, 1);
    expect(fixture.actionTaps, ['同步播放', '静音', '直接切歌']);
    await fixture.unmount(tester);
  });

  testWidgets('播放事件按歌曲 ID 切换爱心，自己的点播与其他人点播共用收藏键', (tester) async {
    final fixture = _PlaybackHost(null);
    await fixture.mount(tester, panel: true);
    final store = tester
        .widget<MediaStationDialog>(find.byType(MediaStationDialog))
        .favoritesStore;
    final media = fixture.host.media;
    expect(find.byKey(_heartKey), findsNothing);
    store.add(_song);
    media.setCurrent(_playing(_song.websiteUrl, self: true));
    await tester.pumpAndSettle();
    _expectHeart(tester, true);

    media.setCurrent(_playing('https://music.163.com/song?id=777777'));
    await tester.pumpAndSettle();
    _expectHeart(tester, false);
    await tester.tap(find.byKey(_heartKey));
    await tester.pumpAndSettle();
    _expectHeart(tester, true);
    expect(store.has('netease:song:777777'), isTrue);
    expect(store.activeCount, 2);
    media.setCurrent(
        _playing(NeteaseSource.buildSongStreamUrl('777777'), self: true));
    await tester.pumpAndSettle();
    _expectHeart(tester, true);
    await tester.tap(find.byKey(_heartKey));
    await tester.pumpAndSettle();
    _expectHeart(tester, false);
    expect(store.activeCount, 1);
    expect(store.hasItem(_song), isTrue);

    // A matching title and a foreign numeric query string do not identify
    // this favorite. An unavailable heart may be omitted or disabled.
    media.setCurrent(_playing('https://example.com/song?id=186016'));
    await tester.pumpAndSettle();
    final unknown = find.byKey(_heartKey);
    if (unknown.evaluate().isNotEmpty) {
      await tester.tap(unknown, warnIfMissed: false);
      await tester.pumpAndSettle();
    }
    expect(store.hasItem(_song), isTrue);
    expect(store.activeCount, 1);

    media.setCurrent(
        _playing('https://music.163.com/mv?id=186016', video: true));
    await tester.pumpAndSettle();
    expect(find.byKey(_heartKey), findsNothing);
    media.setCurrent(_playing(_song.websiteUrl));
    await tester.pumpAndSettle();
    _expectHeart(tester, true);
    media.setCurrent(null);
    await tester.pumpAndSettle();
    expect(find.byKey(_heartKey), findsNothing);
    await tester.tap(find.byKey(_controlKey));
    await tester.pumpAndSettle();
    expect(fixture.hostTaps, 1);
    expect(store.activeCount, 1);
    await fixture.unmount(tester);
  });

  test('只接受可验证的曲目 ID，不把直链、视频、专辑或歌单当作单曲', () {
    for (final url in [
      'https://music.163.com/#/song?id=186016',
      'https://music.163.com/song/media/outer/url?id=186016.mp3',
      'https://y.music.163.com/m/song/186016?foo=1',
      'https://music.163.com/song/186016/',
      NeteaseSource.buildSongStreamUrl('186016', fee: 8),
      '186016',
    ]) {
      final item = PlaybackFavorites.identify(_playing(url), null);
      expect(item?.key, _song.key, reason: url);
      expect(item?.websiteUrl, _song.websiteUrl);
      expect(item?.directUrl, isNull);
      expect(item?.durationSec, 269);
    }
    for (final url in [
      'https://music.163.com/playlist?id=186016',
      'https://music.163.com/#/album?id=186016',
      'https://music.163.com.evil.invalid/song?id=186016',
      'https://music.163.com/song?id=0',
      'https://example.org/audio.mp3?id=186016&platform=netease',
      'https://music.163.com/mv?id=186016',
      'not a URL',
    ]) {
      expect(PlaybackFavorites.identify(_playing(url), null), isNull,
          reason: url);
    }
    const url = 'https://example.org/opaque-stream';
    const previous = MediaRequest(
        url: url,
        title: '晴天',
        artist: '周杰伦',
        coverUrl: '',
        durationSec: 269,
        originUrl: 'https://music.163.com/song?id=186016');
    expect(PlaybackFavorites.identify(_playing(url), previous), isNull);
    expect(PlaybackFavorites.identify(_playing(url, self: true), previous)?.key,
        _song.key);
    expect(
        PlaybackFavorites.identify(
            _playing('$url/other', self: true), previous),
        isNull);
  });

  testWidgets('切歌事件尚未到达时不误收藏，切换用户隔离存储，播放进度不重建爱心', (tester) async {
    final fixture = _PlaybackHost(_playing(_song.websiteUrl));
    await fixture.mount(tester, panel: true);
    final store = tester
        .widget<MediaStationDialog>(find.byType(MediaStationDialog))
        .favoritesStore;
    final heart = find.byKey(_heartKey);
    final before = tester.widget<Widget>(heart);
    final host = fixture.host;
    host.media.setCurrent(_playing(_song.websiteUrl, position: 148));
    await tester.pump();
    expect(tester.widget<Widget>(heart), same(before));
    host.media.currentValue = _playing('https://music.163.com/song?id=12');
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(store.activeCount, 0);
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(store.has('netease:song:12'), isTrue);
    final original = host.user.selfUser;
    host.user.selfUser =
        const RoseUser(uid: 'u2002', name: '乙', avatarUrl: '', color: '000000');
    host.media.setCurrent(_playing(_song.websiteUrl));
    await tester.pumpAndSettle();
    _expectHeart(tester, false);
    expect(store.activeCount, 0);
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(store.hasItem(_song), isTrue);
    host.user.selfUser = original;
    host.media.setCurrent(_playing(_song.websiteUrl));
    await tester.pumpAndSettle();
    _expectHeart(tester, false);
    expect(store.has('netease:song:12'), isTrue);
    expect(store.activeCount, 1);
    await fixture.unmount(tester);
  });

  testWidgets('操作区双行和换行布局适配，已有第四个按钮时保留全部点击区', (tester) async {
    final fixture = _PlaybackHost(_playing(_song.websiteUrl));
    final host = fixture.ctx;
    final taps = <int>[];
    final heart = find.byKey(_heartKey);
    Future<void> show(double width,
        {bool rows = false, bool full = false}) async {
      final cell = (width - 8) / 2;
      Widget action(int i) => SizedBox(
            width: cell,
            height: 38,
            child: OutlinedButton(
                key: Key('original_$i'),
                onPressed: () => taps.add(i),
                child: Text('操作$i')),
          );
      final actions = rows
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [action(0), const SizedBox(width: 8), action(1)]),
              const SizedBox(height: 8),
              Row(children: [
                action(2),
                const SizedBox(width: 8),
                if (full)
                  action(3)
                else
                  const Expanded(child: SizedBox.shrink())
              ]),
            ])
          : LayoutBuilder(
              builder: (_, constraints) =>
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    action(0),
                    action(1),
                    action(2),
                    if (full) action(3),
                  ]));
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: width,
                    child: Builder(
                        builder: (context) => host.slots.wrapped[_actions]!(
                              context,
                              actions,
                              const {},
                            )),
                  )))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(heart, findsOneWidget);
      final cut = tester.getRect(find.byKey(const Key('original_2')));
      final rect = tester.getRect(heart);
      if (full) {
        final fourth = tester.getRect(find.byKey(const Key('original_3')));
        expect(rect.top, greaterThanOrEqualTo(fourth.bottom));
        await tester.tap(find.byKey(const Key('original_3')));
        await tester.pumpAndSettle();
        expect(taps.last, 3);
      } else {
        expect(rect, cut.shift(Offset(cell + 8, 0)));
      }
      for (int i = 0; i < (full ? 4 : 3); i++) {
        expect(rect.overlaps(tester.getRect(find.byKey(Key('original_$i')))),
            isFalse);
      }
      await tester.tap(heart);
      await tester.pumpAndSettle();
      expect(fixture.host.ui.toasts.last, contains('晴天'));
    }

    await show(268);
    await show(548);
    await show(360, full: true);
    await show(360, rows: true);
    await show(360, rows: true, full: true);
    expect(taps, [3, 3]);
    expect(fixture.host.ui.toasts.length, 5);
    await fixture.unmount(tester);
  });
}
