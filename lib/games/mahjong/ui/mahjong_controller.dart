import 'dart:async';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/online/reconnecting.dart' show namesOf;
import '../../../core/recap/recap.dart';
import '../../../core/session/away.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../../../core/theme/haptics.dart';
import '../../../core/theme/motion.dart';
import '../../../core/table/banter.dart';
import '../mahjong_banter.dart';
import '../mahjong_notes.dart';
import 'mahjong_tiles.dart';

part 'mahjong_online.dart';

enum MjStage {
  /// The start: walls, dice, the break, the deal.
  opening,

  /// Passing tiles: the Charleston, its vote, the courtesy pass.
  charleston,

  /// Someone's turn, or a discard being settled.
  playing,

  /// A discard you could call: the call buttons are up.
  calling,

  /// A hand's over: who won and what it paid (the last hand too, before
  /// the end card).
  handOver,

  /// The game's over: the end card.
  over,
}

/// The steps of the start.
enum MjOpen { walls, dice, breaking, dealing }

/// How much the table tells you.
enum MjHints {
  off('Off', 'Only what you\'re allowed to do.'),
  light('Light', 'Marks tiles that fit a line you pinned, and how far off it is.'),
  more('More', 'Also suggests a line to go for and a tile to throw.');

  const MjHints(this.label, this.about);

  final String label;
  final String about;
}

/// How much of the start you play.
enum MjStart {
  full('Full', 'Both Charlestons and the courtesy pass.', Charleston.full),
  quick('Quick', 'The first Charleston only: three passes.', Charleston.quick),
  skip('Skip', 'No passing, no dice: straight to play.', Charleston.none);

  const MjStart(this.label, this.about, this.rule);

  final String label;
  final String about;
  final Charleston rule;
}

/// What a player set once and keeps ([Account.toolState] 'mahjong').
class MjOptions {
  const MjOptions({this.start = MjStart.full, this.hints = MjHints.light});

  factory MjOptions.fromJson(Map<String, Object?>? j) => MjOptions(
    start: MjStart.values.asNameMap()[j?['start']] ?? MjStart.full,
    hints: MjHints.values.asNameMap()[j?['hints']] ?? MjHints.light,
  );

  final MjStart start;
  final MjHints hints;

  Map<String, Object?> toJson() => {'start': start.name, 'hints': hints.name};

  MjOptions copyWith({MjStart? start, MjHints? hints}) =>
      MjOptions(start: start ?? this.start, hints: hints ?? this.hints);
}

/// A tile on your rack: [id] stays with it while you move it about.
class RackTile {
  const RackTile(this.id, this.tile);

  final int id;
  final int tile;
}

/// A line you're going for, as the strip by your rack shows it.
class PinView {
  const PinView(this.line, this.instance, this.away, this.looks);

  final CardLine line;

  /// The way of filling it in that's closest to your hand.
  final CardInstance instance;

  /// Tiles still needed ([mjNever]: it can't be made any more).
  final int away;

  /// Which of its tiles you hold (null with hints off).
  final List<MiniLook>? looks;

  bool get dead => away >= mjNever;
}

/// A line's groups as kinds, for [MjLineView].
List<List<int>> groupsOf(CardInstance i) {
  final out = <List<int>>[];
  var at = 0;
  for (final g in i.line.groups) {
    out.add(i.shown.sublist(at, at + g.size));
    at += g.size;
  }
  return out;
}

/// "3 away", "1 away", "Mahjong!".
String awayWords(int away) => away >= mjNever
    ? 'Can\'t be made'
    : away == 0
    ? 'Mahjong!'
    : '$away away';

/// Runs a game of American Mahjong for the table screen, against three
/// bots or with friends ([link]; `mahjong_online.dart`). Seat 0 is you;
/// play goes 0 → 1 (on your right) → 2 (across) → 3 (on your left).
class MahjongController extends ChangeNotifier implements Resumable {
  MahjongController({
    required this.difficulty,
    this.hands = 4,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    Map<String, Object?>? saved,
    this.options = const MjOptions(),
    this.wantsIntro,
    this.onOptions,
    this.link,
  }) : _rng = rng ?? Random() {
    link == null ? _start(saved) : _startOnline();
  }

  /// The party's game (null: against bots).
  final OnlineLink? link;
  bool get online => link != null;

  /// Online: your side of the referee's table, and where it stands.
  MjPhone? _phone;
  final _net = _Net();

  final Difficulty difficulty;

  /// Hands in the game (1 or 4).
  final int hands;

  /// Multiplies every delay (tests).
  final double pace;
  final Persona you;
  final Random _rng;

  /// Whether to show the first-game walkthrough (asked once, at the start).
  final bool Function()? wantsIntro;

  /// Options changed: the screen keeps them.
  final void Function(MjOptions)? onOptions;

  late List<Persona> personas;
  late Mahjong game;
  late List<MahjongBot?> _bots;
  late int _seed;

  /// Plays your seat when you skip the Charleston.
  late MahjongBot _helper;

  MjStage stage = MjStage.opening;

  /// The walkthrough is up (the start waits behind it).
  bool intro = false;

  /// Where the start has got to, and how many of the deal's sixteen
  /// little deals are out.
  MjOpen open = MjOpen.walls;
  int dealStep = 0;
  static const dealSteps = 16;

  /// Bumped each new hand (keys that restart animations), each dice roll,
  /// each discard.
  int round = 0;
  int discardId = 0;

  /// Your rack, in the order you keep it.
  List<RackTile> rack = [];
  var _nextId = 0;

  /// Tiles picked to pass (ids, in the order picked), the tile lifted to
  /// discard, tiles sliding away in a pass and towards whom, and tiles
  /// that just arrived and from whom (null: the wall).
  final List<int> picked = [];
  int? lifted;
  Set<int> leaving = const {};
  int leavingTo = 0;
  Set<int> fresh = const {};
  int? freshFrom;

  /// What each seat just said, and a counter that changes with every line
  /// so bubbles pop in again.
  final Map<int, String> speech = {};
  int speechId = 0;

  /// The calls you can make now ([MjStage.calling]), why they'd help
  /// (hints on), and the bots' calls waiting on yours.
  List<MjCall> calls = const [];
  String? callWhy;
  Map<int, MjCall> _botCalls = const {};

  /// How long you have to call for an exposure (Mahjong waits for you).
  Duration get callTime => Duration(milliseconds: online ? _net.callMs : (9000 * pace).round());
  bool get callTimed => pace > 0 && (online || !calls.contains(const MjCall.mahjong()));

  /// Changes with each call window (restarts its clock).
  int callId = 0;

  /// Lines you're going for (ids, three at most).
  final List<String> pins = [];
  static const maxPins = 3;

  /// The rest of the start plays itself (you tapped Skip).
  var _auto = false;

  /// A pass is on its way: nothing else until it lands.
  var _busy = false;

  Timer? _timer, _quiet;
  var _disposed = false;

  // --- Options ---------------------------------------------------------------

  MjOptions options;

  MjHints get hints => options.hints;

  /// Hints change at once; the start from the next hand.
  void setOptions(MjOptions o) {
    options = o;
    onOptions?.call(o);
    _hintKey = null;
    _notify();
  }

  // --- Saving ------------------------------------------------------------------

  @override
  int get saveMark => game.moves.length * 64 + pins.length + (_rackMoved % 16) * 4;
  var _rackMoved = 0;

  @override
  Map<String, Object?>? snapshot() => game.isOver
      ? null
      : {
          'seed': _seed,
          'hands': hands,
          'start': _startedAs.name,
          'personas': personasToJson(personas),
          'moves': [...game.moves],
          'rack': [for (final r in rack) r.tile],
          'pins': [...pins],
        };

  /// How the game was set up (the rules a replay needs).
  late MjStart _startedAs;

  void _start(Map<String, Object?>? saved) {
    personas = saved == null ? [you, ...Persona.bots(3, _rng)] : personasFromJson(saved['personas'], you);
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    _startedAs = saved == null ? options.start : MjStart.values.asNameMap()[saved['start']] ?? MjStart.full;
    game = Mahjong(
      seed: _seed,
      rules: MahjongRules(hands: hands, charleston: _startedAs.rule),
    );
    _bots = [for (var p = 0; p < 4; p++) p == 0 ? null : MahjongBot(difficulty: difficulty, rng: _rng)];
    _helper = MahjongBot(difficulty: Difficulty.normal, rng: Random(_seed));
    _banter = Banter(Random(_seed ^ 73), gap: 12);
    speech.clear();
    picked.clear();
    pins.clear();
    lifted = null;
    calls = const [];
    _hintKey = null;
    if (saved != null) {
      // Picked up again: everything so far, at once, and no start.
      for (final m in movesOf(saved)) {
        game.apply(m);
      }
      pins.addAll([
        for (final id in (saved['pins'] as List?) ?? const [])
          if (game.card.byId.containsKey(id)) '$id',
      ]);
      // The rack as it was left, as far as it still matches.
      final hand = [...game.concealed[0]];
      rack = [
        for (final t in (saved['rack'] as List?) ?? const [])
          if (hand.remove(t)) RackTile(_nextId++, t as int),
        for (final t in hand) RackTile(_nextId++, t),
      ];
      round++;
      stage = game.passingPhase ? MjStage.charleston : MjStage.playing;
      _after(300, _step);
      return;
    }
    intro = wantsIntro?.call() ?? false;
    _beginHand();
  }

  void playAgain() {
    _timer?.cancel();
    _start(null);
    _notify();
  }

  // --- The start -----------------------------------------------------------------

  /// A new hand is dealt in the engine: the table catches up, step by step.
  void _beginHand() {
    round++;
    // (Skip for good, online: your passes are picked for you.)
    _auto = online && options.start == MjStart.skip;
    _busy = false;
    speech.clear();
    picked.clear();
    lifted = null;
    leaving = const {};
    calls = const [];
    rack = [for (final t in game.concealed[0]) RackTile(_nextId++, t)];
    fresh = const {};
    freshFrom = null;
    _hintKey = null;
    stage = MjStage.opening;
    open = MjOpen.walls;
    dealStep = 0;
    if (intro) {
      _notify();
      return;
    }
    _runOpening();
  }

  /// The walkthrough's read: the start begins.
  void closeIntro() {
    if (!intro) return;
    intro = false;
    if (stage == MjStage.opening) {
      _runOpening();
    } else {
      _notify();
    }
  }

  void _runOpening() {
    // Skipped for good, or no motion wanted: the tiles are just there.
    if (game.charleston == Charleston.none || Motion.reduce) {
      dealStep = dealSteps;
      Sound.play(Sfx.tiles);
      _opened();
      return;
    }
    open = MjOpen.walls;
    Sound.play(Sfx.tiles);
    _notify();
    _after(1100, _toDice);
  }

  void _toDice() {
    open = MjOpen.dice;
    Sound.dice();
    _notify();
    _after(1700, _toBreak);
  }

  void _toBreak() {
    open = MjOpen.breaking;
    Sound.play(Sfx.tile);
    Haptics.tick();
    _notify();
    _after(1000, _toDeal);
  }

  void _toDeal() {
    open = MjOpen.dealing;
    dealStep = 0;
    _dealTick();
  }

  void _dealTick() {
    dealStep++;
    Sound.play(Sfx.tile, gain: 0.55);
    _notify();
    if (dealStep < dealSteps) {
      _after(115, _dealTick);
    } else {
      _after(450, _opened);
    }
  }

  /// The tiles are out: yours sort themselves, and the passing (or play)
  /// starts.
  void _opened() {
    dealStep = dealSteps;
    _sort();
    stage = game.passingPhase ? MjStage.charleston : MjStage.playing;
    _notify();
    _after(350, _step);
  }

  /// A tap on the table while the start runs: on to its next step.
  void speedUp() {
    if (stage != MjStage.opening || intro) return;
    _timer?.cancel();
    switch (open) {
      case MjOpen.walls:
        _toDice();
      case MjOpen.dice:
        _toBreak();
      case MjOpen.breaking:
        _toDeal();
      case MjOpen.dealing:
        _opened();
    }
  }

  /// Whether Skip is on offer: the start is running, or the passing is.
  bool get canSkip =>
      !intro &&
      !_busy &&
      !sent &&
      !(online && _auto) &&
      (stage == MjStage.opening || (stage == MjStage.charleston && game.passingPhase));

  /// Skip: straight to play. Whatever is left of the Charleston is passed
  /// for you the way a careful player would, and stops as soon as it may.
  void skipStart() {
    if (!canSkip) return;
    _timer?.cancel();
    _auto = true;
    picked.clear();
    if (stage == MjStage.opening) {
      _opened();
    } else {
      _step();
    }
  }

  /// Tiles [p] has been dealt so far (the deal comes out in fours, East
  /// first, three times round; then East two and the others one).
  int dealtTo(int p) {
    if (stage != MjStage.opening) return game.concealed[p].length;
    if (open != MjOpen.dealing && dealStep < dealSteps) return 0;
    final i = (p - game.dealer + 4) % 4;
    var n = 0;
    for (var s = 0; s < dealStep; s++) {
      if (s < 12) {
        if (s % 4 == i) n += 4;
      } else if (s - 12 == i) {
        n += i == 0 ? 2 : 1;
      }
    }
    return n;
  }

  /// Tiles the wall shows.
  int get wallShown {
    if (stage != MjStage.opening) return game.wall.length;
    return mjSetSize - [for (var p = 0; p < 4; p++) dealtTo(p)].reduce((a, b) => a + b);
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return (stage == MjStage.playing || stage == MjStage.charleston) && !yourMove && !intro
        ? AutoSkip.ms(ms)
        : ms;
  }

  void _after(int ms, VoidCallback f) {
    _timer?.cancel();
    _timer = GameTimer(Duration(milliseconds: (_rush(ms) * pace).round()), () {
      if (!_disposed) f();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// What the bots remark on.
  late Banter _banter;

  void _remark(MjEvent e) {
    final m = mahjongMoment(e, scores: game.scores);
    final seat = m?.seat;
    if (seat == null || speech.containsKey(seat)) return;
    // Counted in tiles discarded.
    final line = _banter.word(game.events.whereType<Discarded>().length, m!.lines);
    if (line != null) _say(seat, line, aside: true);
  }

  /// Seats whose last words were only a remark: left out on a table with no
  /// clear room for them, where the game's own lines always show.
  final Set<int> asides = {};

  void _say(int p, String text, {bool aside = false}) {
    aside ? asides.add(p) : asides.remove(p);
    speech[p] = text;
    speechId++;
    _quiet?.cancel();
    _quiet = GameTimer(Duration(milliseconds: (1900 * pace).round()), () {
      if (_disposed) return;
      speech.clear();
      _notify();
    });
  }

  // --- Your rack -----------------------------------------------------------------

  /// The rack catches up with the hand: tiles that left go, new ones go on
  /// the end ([from]: who they came from; null: the wall).
  void _syncRack({int? from}) {
    final hand = [...game.concealed[0]];
    final kept = <RackTile>[
      for (final r in rack)
        if (hand.remove(r.tile)) r,
    ];
    final added = <int>{};
    for (final t in hand) {
      kept.add(RackTile(_nextId++, t));
      added.add(kept.last.id);
    }
    rack = kept;
    fresh = added;
    freshFrom = from;
    final ids = {for (final r in rack) r.id};
    picked.removeWhere((id) => !ids.contains(id));
    if (!ids.contains(lifted)) lifted = null;
    _hintKey = null;
  }

  /// For tests that set the table by hand: the rack and hints catch up.
  @visibleForTesting
  void refresh({MjStage? stage, bool step = false}) {
    if (stage != null) this.stage = stage;
    _timer?.cancel();
    _syncRack();
    fresh = const {};
    _notify();
    if (step) _step();
  }

  void _sort() {
    final order = sortTiles([for (final r in rack) r.tile]);
    final left = [...rack];
    rack = [for (final t in order) left.removeAt(left.indexWhere((r) => r.tile == t))];
  }

  /// Sort: flowers, Bams, Craks, Dots, winds, dragons, jokers.
  void sortRack() {
    _sort();
    fresh = const {};
    _rackMoved++;
    Sound.play(Sfx.tile, gain: 0.5);
    _notify();
  }

  /// Tile [id] dropped at place [to] in the rack.
  void moveTile(int id, int to) {
    final from = rack.indexWhere((r) => r.id == id);
    if (from < 0) return;
    final t = rack.removeAt(from);
    rack.insert(to.clamp(0, rack.length), t);
    if (from != to) {
      _rackMoved++;
      Sound.play(Sfx.tile, gain: 0.45);
    }
    _notify();
  }

  RackTile? _tile(int id) => rack.where((r) => r.id == id).firstOrNull;

  /// Picking tiles to pass now, and how many.
  bool get picking =>
      stage == MjStage.charleston &&
      !_busy &&
      !_auto &&
      !sent &&
      (game.phase == MjPhase.passing || (game.phase == MjPhase.courtesyPass && game.courtesyCount(0) > 0));

  int get pickCount => game.phase == MjPhase.courtesyPass ? game.courtesyCount(0) : 3;

  /// Tap a tile. Passing: picks it (or puts it back). Your turn: lifts it;
  /// tap it again to discard. Comes back with why not, if it can't.
  String? tapTile(int id) {
    final t = _tile(id);
    if (t == null || _busy) return null;
    if (picking) {
      if (picked.remove(id)) {
        Sound.play(Sfx.tap, gain: 0.4);
      } else {
        if (isJoker(t.tile)) return 'Jokers are never passed.';
        // One too many: the first one picked goes back.
        if (picked.length >= pickCount) picked.removeAt(0);
        picked.add(id);
        Haptics.tick();
        Sound.play(Sfx.tile, gain: 0.4);
      }
      _notify();
      return null;
    }
    if (!yourTurn) return stage == MjStage.playing || stage == MjStage.calling ? 'Not your turn yet.' : null;
    if (lifted == id) {
      discard(id);
      return null;
    }
    lifted = id;
    Haptics.tick();
    Sound.play(Sfx.tap, gain: 0.5);
    _notify();
    return null;
  }

  /// Whether what's picked can go, and if not, why.
  String? get whyNotPass {
    if (!picking) return 'Not now.';
    final n = picked.length;
    if (game.phase == MjPhase.courtesyPass) return n == pickCount ? null : 'Pick $pickCount to swap.';
    if (n == 3) return null;
    if (game.blindAllowed) return null;
    return 'Pick three tiles first.';
  }

  /// Passes what's picked: the tiles slide off, the pass happens, the new
  /// ones slide in.
  void passPicked() {
    if (whyNotPass != null) return;
    final g = game;
    final own = [
      for (final r in rack)
        if (picked.contains(r.id)) r.tile,
    ];
    final courtesy = g.phase == MjPhase.courtesyPass;
    final from = g.passFrom(0);
    leaving = {...picked};
    leavingTo = g.passTo(0);
    picked.clear();
    _busy = true;
    if (online) {
      _answer({'k': courtesy ? 'y' : 'x', 't': own});
      // (What comes back waits for them to be off the rack.)
      _net.idle = false;
    }
    Haptics.tap();
    Sound.play(Sfx.tile);
    _notify();
    _after(Motion.reduce ? 0 : 340, () {
      rack = [
        for (final r in rack)
          if (!leaving.contains(r.id)) r,
      ];
      leaving = const {};
      _busy = false;
      if (online) {
        _notify();
        return _step();
      }
      _pass(own, courtesy: courtesy);
      _syncRack(from: from);
      Sound.play(Sfx.tile, gain: 0.8);
      _notify();
      _after(650, _step);
    });
  }

  void _pass(List<int> own, {required bool courtesy}) {
    final g = game;
    final tiles = [
      own,
      for (var p = 1; p < 4; p++) courtesy ? _bots[p]!.courtesyTiles(g, p) : _bots[p]!.passTiles(g, p),
    ];
    courtesy ? g.courtesyTiles(tiles) : g.pass(tiles);
  }

  /// After the first Charleston: go round again, or stop here?
  void vote(bool goOn) {
    final g = game;
    if (stage != MjStage.charleston || g.phase != MjPhase.voting || _busy || sent) return;
    if (online) return _chose({'k': 'v', 'go': goOn});
    final votes = [goOn, for (var p = 1; p < 4; p++) _bots[p]!.goOn(g, p)];
    g.vote(votes);
    for (var p = 1; p < 4; p++) {
      if (!votes[p]) _say(p, 'Let\'s stop there.');
    }
    if (votes.every((v) => v)) Sound.play(Sfx.tile, gain: 0.6);
    _notify();
    _after(votes.skip(1).every((v) => v) ? 200 : 900, _step);
  }

  /// The courtesy pass: how many you'd swap with the player across.
  void offerCourtesy(int n) {
    final g = game;
    if (stage != MjStage.charleston || g.phase != MjPhase.courtesy || _busy || sent) return;
    if (online) return _chose({'k': 'q', 'n': n.clamp(0, 3)});
    g.courtesyWants([n.clamp(0, 3), for (var p = 1; p < 4; p++) _bots[p]!.courtesyWant(g, p)]);
    final agreed = g.courtesy[0];
    if (n > 0) _say(2, agreed == 0 ? 'None for me, thanks.' : (agreed < n ? 'I can do $agreed.' : 'Deal.'));
    _notify();
    _after(n > 0 ? 800 : 200, _step);
  }

  /// The rest of the Charleston, played for you.
  void _autoCharleston() {
    final g = game;
    final seats = [_helper, ..._bots.skip(1)];
    var guard = 0;
    while (g.passingPhase && guard++ < 20) {
      switch (g.phase) {
        case MjPhase.passing:
          g.pass([for (var p = 0; p < 4; p++) seats[p]!.passTiles(g, p)]);
        case MjPhase.voting:
          g.vote([false, for (var p = 1; p < 4; p++) seats[p]!.goOn(g, p)]);
        case MjPhase.courtesy:
          g.courtesyWants([0, for (var p = 1; p < 4; p++) seats[p]!.courtesyWant(g, p)]);
        case MjPhase.courtesyPass:
          g.courtesyTiles([for (var p = 0; p < 4; p++) seats[p]!.courtesyTiles(g, p)]);
        default:
          break;
      }
    }
    _auto = false;
    _syncRack();
    _sort();
    fresh = const {};
    Sound.play(Sfx.tile);
    stage = MjStage.playing;
    _notify();
    _after(450, _step);
  }

  // --- The loop ------------------------------------------------------------------

  bool get yourTurn => stage == MjStage.playing && game.phase == MjPhase.turn && game.turn == 0 && !_busy;

  /// Something for you to do (the strip pulses).
  bool get yourMove =>
      !intro &&
      (yourTurn ||
          stage == MjStage.calling ||
          picking ||
          (stage == MjStage.charleston &&
              !_busy &&
              !sent &&
              !_auto &&
              (game.phase == MjPhase.voting || game.phase == MjPhase.courtesy)));

  void _step() {
    if (online) return _stepOnline();
    final g = game;
    switch (g.phase) {
      case MjPhase.handOver || MjPhase.over:
        if (stage == MjStage.over) return;
        stage = MjStage.handOver;
        _notify();
      case MjPhase.passing || MjPhase.voting || MjPhase.courtesy || MjPhase.courtesyPass:
        stage = MjStage.charleston;
        if (_auto) return _autoCharleston();
        // Nothing of yours to swap, but the other two may.
        if (g.phase == MjPhase.courtesyPass && g.courtesyCount(0) == 0) {
          _pass(const [], courtesy: true);
          _syncRack();
          _notify();
          _after(300, _step);
          return;
        }
        _notify();
      case MjPhase.turn:
        stage = MjStage.playing;
        final p = g.turn;
        if (p == 0) {
          lifted = null;
          if (g.canDeclare(0)) {
            Sound.play(Sfx.yourTurn);
            Haptics.confirm();
          }
          _notify();
          return;
        }
        _notify();
        _after(620 + _rng.nextInt(420), () => _play(_bots[p]!.turn(g, p)));
      case MjPhase.claims:
        stage = MjStage.playing;
        _botCalls = {
          for (var p = 1; p < 4; p++)
            if (p != g.discarder) p: ?_bots[p]!.claim(g, p),
        };
        final ask = _yourCalls();
        if (ask.isNotEmpty) {
          calls = ask;
          stage = MjStage.calling;
          callId++;
          Sound.play(Sfx.yourTurn);
          Haptics.confirm();
          _notify();
          if (callTimed) {
            _after(9000, letGo);
          } else {
            _timer?.cancel();
          }
          return;
        }
        _notify();
        _after(_botCalls.isEmpty ? 420 : 650, () => _settle(_botCalls));
    }
  }

  /// The calls worth asking you about: Mahjong always; an exposure when it
  /// fits a line you pinned, or leaves you no further from a line than you
  /// are now.
  List<MjCall> _yourCalls() {
    final g = game;
    if (g.discarder == 0) return const [];
    callWhy = null;
    final out = <MjCall>[];
    for (final c in g.claimOptions(0)) {
      final w = g.winningClaim({..._botCalls, 0: c});
      if (w == null || w.$1 != 0) continue;
      if (c.mahjong) {
        out.add(c);
        continue;
      }
      final why = _callHelps(c.size);
      if (why == null) continue;
      out.add(c);
      // A line you pinned is the better reason.
      if (callWhy == null || why.$2) callWhy = why.$1;
    }
    return out;
  }

  /// Why calling the discard for a group of [size] would help, and whether
  /// that's for a line you pinned (null: it wouldn't, much).
  (String, bool)? _callHelps(int size) {
    final h = callHelps(game, 0, size, pins: pins);
    if (h == null) return null;
    return h.pinned
        ? ('It fits your pinned ${h.line.section.title} line.', true)
        : ('That leaves you ${awayWords(h.away)} on a ${h.line.section.title} line.', false);
  }

  /// Settles the discard with [claims] (yours among them, or not).
  void _settle(Map<int, MjCall> claims) {
    calls = const [];
    _botCalls = const {};
    _play({
      'k': 'c',
      'c': {for (final e in claims.entries) '${e.key}': e.value.code},
    });
  }

  /// A move by anyone: played, then the table catches up.
  void _play(Map<String, Object?> m) {
    final g = game;
    final before = g.events.length;
    g.apply(m);
    _played(before);
  }

  /// The table catches up with what happened since event [before].
  void _played(int before) {
    final g = game;
    var delay = 480;
    for (final e in g.events.sublist(before)) {
      switch (e) {
        case Discarded():
          discardId++;
          Sound.play(Sfx.tile);
          if (e.player == 0) Haptics.tap();
          delay = 360;
        case Called(:final exposure):
          _say(e.player, '${groupName(exposure.size)}!');
          Sound.play(Sfx.tile);
          Sound.later(Sfx.tile, (140 * pace).round(), gain: 0.8);
          if (e.player == 0) Haptics.confirm();
          delay = 900;
        case Exchanged(:final kind):
          _say(e.player, 'My ${kindName(kind)} for that joker.');
          Sound.play(Sfx.tile, gain: 0.8);
          if (e.player == 0) Haptics.tap();
          delay = 750;
        case Won(:final result):
          _say(e.player, result.selfDrawn ? 'Mahjong! I drew it.' : 'Mahjong!');
          Sound.play(e.player == 0 ? Sfx.winMedium : (result.from == 0 ? Sfx.loseMedium : Sfx.loseSmall));
          if (e.player == 0) Haptics.thud();
          delay = 1700;
        case WallGame():
          Sound.play(Sfx.tension);
          delay = 1300;
        case Drew():
          if (e.player == 0) {
            Sound.play(Sfx.tile, gain: 0.5);
            Haptics.tick();
          }
        case HandDealt() || Passed() || Voted():
          break;
      }
      _remark(e);
    }
    lifted = null;
    _syncRack();
    _notify();
    _after(delay, _step);
  }

  // --- You ------------------------------------------------------------------------------

  /// Discards tile [id] from your rack.
  void discard(int id) {
    final t = _tile(id);
    if (!yourTurn || t == null) return;
    // This very tile goes, not just one like it.
    rack = [
      for (final r in rack)
        if (r.id != id) r,
    ];
    _own({'k': 'd', 'p': 0, 't': t.tile});
  }

  void discardLifted() {
    final id = lifted;
    if (id != null) discard(id);
  }

  /// Why Discard is greyed out, if it is.
  String? get whyNotDiscard => !yourTurn
      ? 'Not your turn yet.'
      : lifted == null
      ? 'Tap a tile to lift it first.'
      : null;

  bool get canWinNow => yourTurn && game.canDeclare(0);

  void declareWin() {
    if (!canWinNow) return;
    _timer?.cancel();
    _own({'k': 'w', 'p': 0});
  }

  /// Jokers you could take now: whose exposure (seat, which one).
  List<(int, int)> get swaps => yourTurn ? game.exchangeOptions(0) : const [];

  void exchange(int seat, int index) {
    if (!swaps.contains((seat, index))) return;
    _timer?.cancel();
    _own({'k': 'j', 'p': 0, 's': seat, 'e': index});
  }

  /// A move on your own turn.
  void _own(Map<String, Object?> m) => online ? _ownOnline(m) : _play(m);

  /// Make a call on the discard.
  void call(MjCall c) {
    if (stage != MjStage.calling || !calls.contains(c)) return;
    _timer?.cancel();
    stage = MjStage.playing;
    if (online) return _called(c);
    _settle({..._botCalls, 0: c});
  }

  /// Let the discard go.
  void letGo() {
    if (stage != MjStage.calling) return;
    _timer?.cancel();
    stage = MjStage.playing;
    if (online) return _called(null);
    _settle(_botCalls);
  }

  /// On from the hand's card: the next deal, or the end card after the
  /// last hand.
  void nextHand() {
    if (stage != MjStage.handOver) return;
    _timer?.cancel();
    if (game.isOver) {
      stage = MjStage.over;
      Sound.play(game.leaders.contains(0) ? Sfx.winBig : Sfx.loseBig);
      _notify();
      return;
    }
    if (online) return _readyForNext();
    game.nextHand(charleston: options.start.rule);
    _beginHand();
  }

  // --- The card, pins and hints ---------------------------------------------------

  bool pinned(CardLine l) => pins.contains(l.id);

  /// Pins [l] as a line you're going for (or lets it go). False if three
  /// are pinned already.
  bool togglePin(CardLine l) {
    if (!pins.remove(l.id)) {
      if (pins.length >= maxPins) return false;
      pins.add(l.id);
    }
    Haptics.tick();
    _hintKey = null;
    _notify();
    return true;
  }

  String? _hintKey;
  List<PinView> _pinViews = const [];
  Set<int> _marks = const {};
  int? _nudge;
  CardLine? _suggestion;
  List<(CardLine, CardInstance, int)> _ranked = const [];

  void _hint() {
    final g = game;
    final key = '${g.moves.length}/${pins.join(',')}/${hints.name}/${rack.length}/${g.hand}';
    if (_hintKey == key) return;
    _hintKey = key;
    final counts = countsOf(g.concealed[0]);
    final exposed = g.exposed[0];
    final on = hints != MjHints.off;
    _ranked = [
      for (final l in g.card.lines)
        () {
          final (i, d) = g.card.closest(l, counts, exposed);
          return (l, i, d);
        }(),
    ];
    final by = {for (final r in _ranked) r.$1.id: r};
    _pinViews = [
      for (final id in pins) PinView(by[id]!.$1, by[id]!.$2, by[id]!.$3, on ? looksFor(by[id]!.$2) : null),
    ];
    // Rack tiles a pinned line wants.
    final marks = <int>{};
    if (on) {
      for (final v in _pinViews) {
        if (v.dead) continue;
        final want = List.filled(mjKinds, 0);
        var groups = 0;
        for (final x in v.instance.needs) {
          final down = exposed.where((e) => e.kind == x.kind).fold(0, (a, e) => a + e.size);
          want[x.kind] = max(0, x.count - down);
          if (x.group) groups += max(0, x.count - down - counts[x.kind]);
        }
        want[mjJoker] = groups;
        final used = List.filled(mjKinds, 0);
        for (final r in rack) {
          final k = kindOf(r.tile);
          if (used[k] < want[k]) {
            used[k]++;
            marks.add(r.id);
          }
        }
      }
    }
    _marks = marks;
    _suggestion = null;
    _nudge = null;
    if (hints == MjHints.more && stage != MjStage.opening && !g.passingPhase) {
      final targets = rankTargets(g.card, counts, exposed, unseen: g.unseenBy(0), take: 4);
      final best = targets.firstOrNull;
      if (best != null && !pins.contains(best.line.id)) _suggestion = best.line;
      if (g.phase == MjPhase.turn && g.turn == 0 && !g.canDeclare(0)) {
        // What to throw: for the lines you pinned if any, else the closest.
        final going = _pinViews.where((v) => !v.dead).toList();
        final keep = keepValues(
          going.isEmpty ? targets : [for (final v in going) MjTarget(v.instance, v.away, v.away.toDouble())],
          counts,
        );
        var least = double.infinity;
        for (final r in rack.reversed) {
          final k = kindOf(r.tile);
          if (k == mjJoker) continue;
          if (keep[k] < least) {
            _nudge = r.id;
            least = keep[k];
          }
        }
      }
    }
  }

  /// Which tiles of [i] you hold: yours and what you've exposed first,
  /// then your jokers for its groups.
  List<MiniLook> looksFor(CardInstance i) {
    final g = game;
    final have = countsOf(g.concealed[0]);
    var jokers = have[mjJoker];
    final down = List.filled(mjKinds, 0);
    for (final e in g.exposed[0]) {
      for (final t in e.tiles) {
        isJoker(t) ? down[e.kind]++ : have[e.kind]++;
      }
    }
    final used = List.filled(mjKinds, 0);
    final out = <MiniLook>[];
    for (final k in i.shown) {
      final n = used[k]++;
      if (n < have[k]) {
        out.add(MiniLook.have);
      } else if (i.groupOf(k) && n < have[k] + down[k]) {
        out.add(MiniLook.joker);
      } else if (i.groupOf(k) && jokers > 0) {
        jokers--;
        out.add(MiniLook.joker);
      } else {
        out.add(MiniLook.want);
      }
    }
    return out;
  }

  /// The lines you pinned, closest filling-in first worked out.
  List<PinView> get pinViews {
    _hint();
    return _pinViews;
  }

  /// Rack tiles (ids) a pinned line wants (hints Light and More).
  Set<int> get marks {
    _hint();
    return _marks;
  }

  /// The tile (id) the table would throw, and the line it would go for
  /// (hints More).
  int? get nudge {
    _hint();
    return yourTurn ? _nudge : null;
  }

  CardLine? get suggestion {
    _hint();
    return _suggestion;
  }

  /// Every line with its closest filling-in and how far off it is, in the
  /// card's order.
  List<(CardLine, CardInstance, int)> get ranked {
    _hint();
    return _ranked;
  }

  /// The card's lines closest to your hand first (dead ones left out).
  List<(CardLine, CardInstance, int)> get closestLines =>
      [
        for (final r in ranked)
          if (r.$3 < mjNever) r,
      ]..sort((a, b) {
        final d = a.$3 - b.$3;
        return d != 0 ? d : b.$1.value - a.$1.value;
      });

  // --- Words ------------------------------------------------------------------------------

  String name(int p) => p == 0 ? 'You' : personas[p].name;

  String _their(int p) => p == 0 ? 'your' : '${personas[p].name}\'s';

  String get handLabel => hands == 1 ? 'One hand' : 'Hand ${max(game.hand, 0) + 1} of $hands';

  /// Where a seat sits, as you see it.
  static const sides = ['you', 'on your right', 'across', 'on your left'];

  /// One line on what's going on and what you can do.
  String commentary() {
    final g = game;
    if (online) {
      if (_onlineWords() case final words?) return words;
    }
    switch (stage) {
      case MjStage.opening:
        final east = g.dealer == 0 ? 'You are' : '${name(g.dealer)} is';
        return switch (open) {
          MjOpen.walls => '$handLabel. Four walls, two tiles high.',
          MjOpen.dice => '$east East. The dice say where the wall breaks.',
          MjOpen.breaking => '${g.dice[0]} and ${g.dice[1]}: the wall breaks ${g.dice[0] + g.dice[1]} along.',
          MjOpen.dealing => 'East takes 14 tiles, everyone else 13.',
        };
      case MjStage.charleston:
        if (_busy) return 'Passing…';
        switch (g.phase) {
          case MjPhase.voting:
            return 'One Charleston done. Once more round, the other way? Anyone can stop it.';
          case MjPhase.courtesy:
            return 'Courtesy pass: swap up to three with ${name(2)}, across. The lower number goes.';
          case MjPhase.courtesyPass:
            final n = g.courtesyCount(0);
            return n == 0
                ? 'The others swap their tiles.'
                : 'Pick $n tile${n == 1 ? '' : 's'} to swap with ${name(2)}, across.';
          default:
            final where = '${Mahjong.passNames[min(g.passNo, 5)]}, to ${name(g.passTo(0))}';
            final head =
                '${g.passNo >= 3 ? 'Second Charleston' : 'Charleston'}, pass ${g.passNo % 3 + 1} of 3';
            return g.blindAllowed
                ? '$head: pick up to three to go $where. The rest pass on unseen.'
                : '$head: pick three tiles to go $where.';
        }
      case MjStage.handOver || MjStage.over:
        final r = g.lastResult;
        if (r == null) return '';
        if (r.wallGame) return 'The wall ran out: a wall game. Nobody pays.';
        final how = r.selfDrawn ? 'drawing the tile' : 'on ${_their(r.from!)} discard';
        return '${r.winner == 0 ? 'You win' : '${name(r.winner!)} wins'} $how: ${r.made!.line.section.title}, '
            '${r.value}${r.jokerless ? ', doubled for no jokers' : ''}.';
      case MjStage.calling:
        final t = tileName(g.discard!);
        if (calls.contains(const MjCall.mahjong())) {
          return '${name(g.discarder)} discarded $t: that\'s your Mahjong!';
        }
        final words = [for (final c in calls) groupName(c.size).toLowerCase()];
        final why = hints == MjHints.off || callWhy == null ? '' : ' $callWhy';
        return '${name(g.discarder)} discarded $t. Call it for a ${_or(words)}? It goes face up.$why';
      case MjStage.playing:
        if (yourTurn) {
          if (g.canDeclare(0)) return 'That makes a line on the card: call Mahjong!';
          final swap = swaps.isEmpty ? '' : ' A joker on the table is yours to swap.';
          if (g.drawn == null) {
            return g.discards.isEmpty && g.exposed[0].isEmpty
                ? 'You\'re East: discard to start. Tap a tile to lift it, again to throw it.'
                : 'Now discard: tap a tile to lift it, again to throw it.$swap';
          }
          return 'You drew ${tileName(g.drawn!)}. Tap a tile to lift it, again to throw it.$swap';
        }
        if (g.phase == MjPhase.claims) return '${name(g.discarder)} discarded ${tileName(g.discard!)}.';
        return '${name(g.turn)} is thinking…';
    }
  }

  static String _or(List<String> words) =>
      words.length <= 1 ? words.join() : '${words.sublist(0, words.length - 1).join(', ')} or ${words.last}';

  // --- The end ------------------------------------------------------------------------------

  GameRecap? _recap;
  Mahjong? _recapOf;

  /// The finished game for the end card.
  GameRecap? get recap {
    if (!game.isOver) return null;
    if (_recap != null && identical(_recapOf, game)) return _recap;
    final traits = mahjongTraits(game);
    final places = placesFrom(game.scores);
    _recapOf = game;
    return _recap = GameRecap(
      gameId: 'mahjong',
      title: 'Mahjong',
      difficulty: online ? null : difficulty,
      online: online,
      // Four wall games: nobody won a thing.
      drawn: game.scores.every((s) => s == 0),
      notes: const MahjongNotes(),
      players: [
        for (final p in [0, 1, 2, 3]..sort((a, b) => places[a].compareTo(places[b])))
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: '${signed(game.scores[p])} pts',
            traits: traits[p],
            you: p == 0,
            bot: online ? link!.isBot(p) : p != 0,
            level: link?.levelOf(p),
          ),
      ],
    );
  }

  static String signed(int n) => n > 0 ? '+$n' : '$n';

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _quiet?.cancel();
    _stopOnline();
    super.dispose();
  }
}
