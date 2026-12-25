import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:audio_session/audio_session.dart'
    as ja
    show AndroidAudioAttributes, AndroidAudioContentType, AndroidAudioUsage;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as ja;

import '../session/away.dart';
import 'track_files.dart';
import 'web_sfx.dart';

/// Every sound in the app (Kenney's CC0 packs, `assets/sounds`).
enum Sfx {
  tap('tap'),
  shuffle('shuffle'),
  deal('deal', 3),
  place('place', 3),

  /// A Mahjong tile set down (tool/sounds/synth_tiles.py).
  tile('tile', 3),

  /// Dice (tool/sounds/synth_dice.py): rattled in the hand as they're
  /// thrown, hitting the table, shaken in a cup; and Mahjong's tiles being
  /// washed.
  diceShake('dice_shake'),
  diceLand('dice_land', 3),
  diceCup('dice_cup'),
  tiles('tiles'),
  chips('chips', 3),
  collect('collect'),
  pot('pot'),
  yourTurn('your_turn'),
  tension('tension'),
  clash('clash'),
  fall('fall'),
  drop('drop'),
  book('book'),
  winSmall('win_small'),
  winMedium('win_medium'),
  winBig('win_big'),
  loseSmall('lose_small'),
  loseMedium('lose_medium'),
  loseBig('lose_big'),

  /// Someone joined your party; a game pinned to home's front
  /// (tool/sounds/synth_motion.py).
  arrive('arrive'),
  pin('pin');

  const Sfx(this.file, [this.variants = 0]);

  final String file;

  /// Recordings to pick from at random (file1, file2…), or 0 for one.
  final int variants;
}

/// Plays sound effects: quietly does nothing until [start] (so tests and
/// screenshots stay silent), and when turned off in Settings. Mixes with
/// other apps' audio and follows the iPhone's silent switch.
abstract final class Sound {
  /// Dice thrown: the rattle, then the table as the first one hits it
  /// ([landMs] after the throw; null: a [Sfx.diceLand] of its own later).
  static void dice({int? landMs = 700, double gain = 1}) {
    play(Sfx.diceShake, gain: gain);
    if (landMs != null) later(Sfx.diceLand, landMs, gain: gain);
  }

  static bool _started = false;
  static bool on = true;
  static double volume = 0.8;

  static final _rng = Random();

  /// Tests: what would have been heard, newest last (null: not recording).
  @visibleForTesting
  static List<Sfx>? debugLog;

  /// Each recording has its own few players, loaded once: a sound plays at
  /// once (nothing to load) and the same one can overlap itself (a deal).
  static final _pools = <String, _Pool>{};
  static final _last = <Sfx, DateTime>{};

  static List<String> _files(Sfx s) => [
    if (s.variants == 0) s.file else for (var v = 1; v <= s.variants; v++) '${s.file}$v',
  ];

  /// Called once from main(). The tap comes first; the rest load after
  /// [calm] (the launch animation: loading them is a few hundred calls to
  /// the phone, which would make it stutter).
  static Future<void> start({Future<void>? calm}) async {
    // The music's fade-in counts from launch.
    Music._appStart;
    if (kIsWeb) return _startWeb();
    try {
      // Media volume (not the ringer) and no audio focus on Android, so
      // Spotify and the like keep playing underneath; on iOS "ambient":
      // mixes with other audio and follows the silent switch.
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            usageType: AndroidUsageType.game,
            contentType: AndroidContentType.sonification,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
        ),
      );
      _started = true;
      unawaited(Music._sync());
      // Load every sound now, quietly, rather than on its first play
      // (slow storage). Ones that come in quick runs get more players.
      for (final s in Sfx.values) {
        final busy = s == Sfx.deal || s == Sfx.place || s == Sfx.tile || s == Sfx.chips || s == Sfx.tap;
        for (final f in _files(s)) {
          _pools[f] = _Pool(f, busy ? 3 : 2);
        }
      }
      for (final f in _files(Sfx.tap)) {
        await _pools[f]!.load();
      }
      if (calm != null) {
        // (Home's tiles are still arriving as the curtain goes.)
        await calm;
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      for (final pool in _pools.values) {
        await pool.load();
        // A few frames' rest after each: never a pile of work in one.
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    } on Object {
      // No audio on this device: stay silent.
    }
  }

  /// The browser: Web Audio for the effects ([WebSfx]), and nothing
  /// sounds until the first tap or key (browsers' rule): then the effects
  /// unlock and the music, if any, starts.
  static Future<void> _startWeb() async {
    _started = true;
    unawaited(Music._sync());
    GestureBinding.instance.pointerRouter.addGlobalRoute(_firstTouch);
    HardwareKeyboard.instance.addHandler(_firstKey);
    await WebSfx.load([for (final s in Sfx.values) ..._files(s)]);
  }

  static void _firstTouch(PointerEvent e) {
    if (e is PointerUpEvent) _unlock();
  }

  static bool _firstKey(KeyEvent e) {
    _unlock();
    return false;
  }

  /// Once: after that the page may make sound (later picks of music come
  /// from taps anyway).
  static void _unlock() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_firstTouch);
    HardwareKeyboard.instance.removeHandler(_firstKey);
    WebSfx.unlock();
    Music._kick();
  }

  /// Plays [s] at [gain] (of the volume). The same sound twice within
  /// 40 ms plays once.
  static void play(Sfx s, {double gain = 1}) {
    if (!on || volume <= 0 || Away.now) return;
    debugLog?.add(s);
    if (!_started) return;
    final now = DateTime.now();
    final last = _last[s];
    if (last != null && now.difference(last).inMilliseconds < 40) return;
    _last[s] = now;
    final files = _files(s);
    final file = files[_rng.nextInt(files.length)];
    if (kIsWeb) return WebSfx.play(file, (volume * gain).clamp(0.0, 1.0));
    _pools[file]?.play((volume * gain).clamp(0.0, 1.0));
  }

  /// [cards] dealt one after another, [gapMs] apart (as the deal animates).
  static void deal(int cards, {int gapMs = 100}) {
    for (var i = 0; i < cards; i++) {
      later(Sfx.deal, i * gapMs, gain: 0.7);
    }
  }

  /// Tests: loads [file]'s players as [start] does and plays it.
  @visibleForTesting
  static Future<void> debugPlayer(String file, {int times = 1}) async {
    final pool = _Pool(file, 2);
    await pool.load();
    for (var i = 0; i < times; i++) {
      pool.play(0.5);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  /// [s] after [ms] (a deal: one card after another).
  static void later(Sfx s, int ms, {double gain = 1}) {
    if (!_started || !on) return;
    Timer(Duration(milliseconds: ms), () => play(s, gain: gain));
  }
}

/// A few players for one recording, taking turns.
class _Pool {
  _Pool(this.file, this.size);

  final String file;
  final int size;
  final _players = <AudioPlayer>[];
  final _volumes = <AudioPlayer, double>{};
  var _next = 0;

  Future<void>? _loading;

  /// Once, however often it's asked.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    for (var i = 0; i < size; i++) {
      // No position updater: audioplayers asks the phone where each playing
      // sound has got to on every frame, and in low-latency mode it never
      // hears that one has ended. Every player used stayed at it for good:
      // no screen ever came to rest, and each frame paid for all of them.
      final p = AudioPlayer()..positionUpdater = null;
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setPlayerMode(PlayerMode.lowLatency);
      await p.setSource(AssetSource('sounds/$file.mp3'));
      _players.add(p);
    }
  }

  void play(double volume) {
    if (_players.isEmpty) {
      // Wanted before its turn to load: next, so it's there next time.
      unawaited(load().catchError((Object _) {}));
      return;
    }
    final p = _players[_next++ % _players.length];
    unawaited(
      () async {
        // Stop first: in low-latency mode a player never hears that its sound
        // ended, and would otherwise ignore being asked to play it again.
        await p.stop();
        if (_volumes[p] != volume) {
          _volumes[p] = volume;
          await p.setVolume(volume);
        }
        await p.resume();
      }().catchError((Object _) {}),
    );
  }
}

/// Background music (`assets/music`): the first five are free (CC0, from
/// OpenGameArt); the rest are Duel's own (`tool/music`), sold in the Store.
enum Track {
  lounge('Lounge', '8-bit bossa nova', 0xFFE9B949),
  lofi('Lo-fi', 'Chill beats', 0xFF9C89B8),
  tavern('Tavern', 'Medieval inn', 0xFFB5654B),
  tiki('Tiki', 'Island exotica', 0xFF3BA99C),
  arcade('Arcade', 'Chiptune', 0xFFEF5D8F),
  lateDeal('Late Deal', 'Dusty piano beats', 0xFFE8A33D),
  nylonSunday('Nylon Sunday', 'Bossa nova guitar', 0xFF2A9D8F),
  ghostLight('Ghost Light', 'Dreamy keys, music box', 0xFF7FB7E6),
  smallBlind('Small Blind', 'Bouncy chillhop', 0xFFEF6F6C),
  riverboat('Riverboat', 'Acoustic waltz', 0xFFC08552),
  goldenHour('Golden Hour', 'Kalimba at sunset', 0xFFF4A259),
  smokeRings('Smoke Rings', 'Slow tenor sax', 0xFF9B5DE5),
  coolHand('Cool Hand', 'Vibes and soft ride', 0xFF4F772D),
  nightOwl('Night Owl', 'Jazz piano beats', 0xFF5465A8),
  velvetRoom('Velvet Room', 'Neo-soul keys and sax', 0xFFB5446E),
  blueFelt('Blue Felt', 'Jazz waltz', 0xFF2F6F9F),
  secondHand('Second Hand', 'Bossa nova sax', 0xFFD08C3A),
  pocketAces('Pocket Aces', 'Chillhop guitar', 0xFF3A9D6B),
  cityLights('City Lights', 'Lo-fi keys after dark', 0xFFE0B84C),
  softShuffle('Soft Shuffle', 'Piano and guitar, slow swing', 0xFF8A6D5A),
  penthouse('Penthouse', 'Neo-soul groove', 0xFF7A4FB5);

  const Track(this.label, this.blurb, this.color);

  final String label;
  final String blurb;

  /// Its record's label colour (the Store and Settings).
  final int color;

  /// Sold in the Store: on Duel's site, not in the phone apps
  /// ([TrackFiles]).
  bool get onShelf => index >= lateDeal.index;
}

/// One track on a loop under everything, at its own volume. Quiet while
/// the app is in the background, and (like [Sound]) until [Sound.start].
///
/// Played by just_audio, not audioplayers: its players loop without a gap
/// (ExoPlayer on Android; on iOS a queue of the same track twice), and the
/// tracks are gapless AAC (`tool/music/encode_loop.py`: the edit list trims
/// the encoder's padding to the sample), so the end runs straight into the
/// start.
abstract final class Music {
  /// When the app started: the music comes in a second after, fading up
  /// over a second (during the launch curtain's intro).
  static final _appStart = DateTime.now();
  static var _firstPlay = true;

  static Track? _track;
  static Track? _preview;
  static double _volume = 0.5;
  static var _away = false;

  static ja.AudioPlayer? _player;
  static Track? _playing;
  static var _paused = false;

  /// The chosen track (null: no music) and its volume.
  static void set(Track? track, double volume) {
    if (track == _track && volume == _volume) return;
    _track = track;
    _volume = volume;
    unawaited(_sync());
  }

  /// A track to listen to for now (the Store's preview), over the chosen
  /// one, even with music off; null goes back to the chosen one.
  static void preview(Track? track) {
    if (track == _preview) return;
    _preview = track;
    unawaited(_sync());
  }

  /// The app went to the background (or came back).
  static void away(bool away) {
    if (away == _away) return;
    _away = away;
    unawaited(_sync());
  }

  static String asset(Track t) => 'assets/music/${t.onShelf ? 'shelf/' : ''}music_${t.name}.m4a';

  /// The track being fetched, while the phone doesn't have it yet.
  static final fetching = ValueNotifier<Track?>(null);

  /// The last track asked for couldn't be fetched.
  static var unreachable = false;

  static Timer? _again;

  /// Where a track plays from: the asset on phones; in the browser its
  /// address on the site (Flutter serves assets under `/assets/`; the
  /// base href is always the root, also on /j/CODE). A Store track on a
  /// phone: its file, fetched the first time; null if it can't be had now.
  static Future<ja.AudioSource?> _source(Track t) async {
    if (kIsWeb) return ja.AudioSource.uri(Uri.base.resolve('/assets/${asset(t)}'));
    if (!t.onShelf) return ja.AudioSource.asset(asset(t));
    fetching.value = t;
    final file = await TrackFiles.get(asset(t));
    unreachable = file == null;
    if (fetching.value == t) fetching.value = null;
    return file == null ? null : ja.AudioSource.uri(file);
  }

  /// The browser refused to play before the first tap: try again now (a
  /// tap or key, see [Sound._unlock]).
  static void _kick() {
    final p = _player;
    if (p == null || _playing == null || _paused) return;
    // It still thinks it's playing (the refusal doesn't say otherwise):
    // a pause makes the play go through again.
    unawaited(
      () async {
        await p.pause();
        if (_playing != null && !_paused) await p.play();
      }().catchError((Object _) {}),
    );
  }

  static Track? get _want => _away ? null : _preview ?? (_volume <= 0 ? null : _track);

  /// A preview plays at least at half volume.
  static double get _level => _preview != null ? max(_volume, 0.5) : _volume;

  static Future<ja.AudioPlayer> _make() async {
    // The app looks after the audio session (Sound.start: ambient on iOS,
    // no audio focus on Android, so it mixes with other apps' music).
    final p = ja.AudioPlayer(
      handleInterruptions: false,
      androidApplyAudioAttributes: false,
      handleAudioSessionActivation: false,
    );
    await p.setAndroidAudioAttributes(
      const ja.AndroidAudioAttributes(
        contentType: ja.AndroidAudioContentType.music,
        usage: ja.AndroidAudioUsage.game,
      ),
    );
    await p.setLoopMode(ja.LoopMode.one);
    return p;
  }

  static Future<void> _sync() async {
    if (!Sound._started) return;
    try {
      final p = _player ??= await _make();
      final want = _want;
      // Music sits under the effects.
      final volume = _level * 0.6;
      if (want == null) {
        if (_playing != null && !_paused) {
          _paused = true;
          await p.pause();
        }
        return;
      }
      if (want != _playing) {
        _playing = want;
        _paused = false;
        // The old track stops at once, whatever the new one takes to load.
        await p.pause();
        // The browser: a fresh player for every track, streamed from its
        // address (not read whole into memory), and never waited on for
        // long. One player reused for track after track could stick on a
        // load that never finished, and every later pick queued behind it
        // (the same song until a reload).
        var player = p;
        if (kIsWeb) {
          _player = null;
          unawaited(p.dispose().catchError((Object _) {}));
          player = _player = await _make();
          if (_playing != want) return;
        }
        final source = await _source(want);
        if (_playing != want) return;
        if (source == null) {
          // No connection: silence, and another try in a while (or as the
          // app comes back).
          _playing = null;
          _again?.cancel();
          _again = Timer(const Duration(seconds: 30), () => unawaited(_sync()));
          return;
        }
        try {
          await player.setAudioSource(source).timeout(const Duration(seconds: 20));
        } on Object {
          // Replaced by a newer pick (or it couldn't load): that call (or
          // silence) it is. A browser player that hung is let go.
          if (kIsWeb && _player == player) {
            _player = null;
            unawaited(player.dispose().catchError((Object _) {}));
          }
          if (_playing == want) _playing = null;
          return;
        }
        if (_player != player) return;
        // Picked another one (or none) meanwhile: that call sorts it out.
        if (_playing != want) return;
        if (_want != want) {
          _playing = null;
          return;
        }
        // The first track of the day waits a second after launch, then
        // fades in.
        final fade = _firstPlay;
        _firstPlay = false;
        if (fade) {
          final wait = const Duration(seconds: 1) - DateTime.now().difference(_appStart);
          if (wait > Duration.zero) await Future<void>.delayed(wait);
          if (_playing != want || _want != want) return;
        }
        await player.setVolume(fade ? 0 : volume);
        // Gone to the background (or another pick) meanwhile.
        if (_playing != want || _want != want) {
          if (_playing == want) _playing = null;
          return;
        }
        // play() only finishes when the music stops, so it isn't awaited.
        unawaited(player.play().catchError((Object _) {}));
        if (fade) {
          for (var i = 1; i <= 20; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            if (_playing != want || _paused) return;
            // Eased, so it doesn't jump in at the start.
            final k = i / 20;
            await player.setVolume(_level * 0.6 * k * k);
          }
        }
        return;
      }
      await p.setVolume(volume);
      if (_paused) {
        _paused = false;
        unawaited(p.play().catchError((Object _) {}));
      }
    } on Object {
      // No music then.
    }
  }
}
