import 'dart:async';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/away.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../mahjong_notes.dart';

enum MjStage {
  /// Tiles going out.
  dealing,

  /// Someone's turn, or a discard being settled.
  playing,

  /// A discard you could call: the call buttons are up, on a short clock.
  calling,

  /// A hand's over: who won and what it paid (the last hand too, before
  /// the end card).
  handOver,

  /// The game's over: the end card.
  over,
}

/// Runs a game of Mahjong against three bots for the table screen. Seat 0
/// is you; play goes 0 → 1 (on your right) → 2 (across) → 3 (on your left).
class MahjongController extends ChangeNotifier implements Resumable {
  MahjongController({
    required this.difficulty,
    this.hands = 4,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    Map<String, Object?>? saved,
  }) : _rng = rng ?? Random() {
    _start(saved);
  }

  final Difficulty difficulty;

  /// Hands in the game (1 or 4).
  final int hands;

  /// Multiplies every delay (tests).
  final double pace;
  final Persona you;
  final Random _rng;

  late List<Persona> personas;
  late Mahjong game;
  late List<MahjongBot?> _bots;
  late int _seed;

  MjStage stage = MjStage.dealing;

  /// Bumped each new hand (keys that restart deal animations).
  int round = 0;

  /// Your tile lifted to throw: its place in [yourTiles].
  int? selected;

  /// What each seat just said (claims), and a counter that changes with
  /// every line so bubbles pop in again.
  final Map<int, String> speech = {};
  int speechId = 0;

  /// The calls you can make now ([MjStage.calling]) and the bots' calls
  /// waiting on yours.
  List<Claim> calls = const [];
  Map<int, Claim> _botCalls = const {};

  /// How long you have to call.
  Duration get callTime => Duration(milliseconds: (6000 * pace).round());

  /// Changes with each call window (restarts its clock).
  int callId = 0;

  Timer? _timer, _quiet;
  var _disposed = false;

  // --- Saving ------------------------------------------------------------------

  @override
  int get saveMark => game.moves.length;

  @override
  Map<String, Object?>? snapshot() => game.isOver
      ? null
      : {
          'seed': _seed,
          'hands': hands,
          'personas': personasToJson(personas),
          'moves': [...game.moves],
        };

  void _start(Map<String, Object?>? saved) {
    personas = saved == null ? [you, ...Persona.bots(3, _rng)] : personasFromJson(saved['personas'], you);
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    game = Mahjong(
      seed: _seed,
      rules: MahjongRules(hands: hands),
    );
    _bots = [for (var p = 0; p < 4; p++) p == 0 ? null : MahjongBot(difficulty: difficulty, rng: _rng)];
    speech.clear();
    selected = null;
    calls = const [];
    if (saved != null) {
      // Picked up again: everything so far, at once.
      for (final m in movesOf(saved)) {
        game.apply(m);
      }
      round++;
      stage = MjStage.playing;
      _after(300, _step);
      return;
    }
    _dealt();
  }

  void playAgain() {
    _timer?.cancel();
    _start(null);
    _notify();
  }

  /// A new hand is out: tiles fly in, then play starts.
  void _dealt() {
    round++;
    stage = MjStage.dealing;
    speech.clear();
    selected = null;
    Sound.deal(13, gapMs: 55);
    _notify();
    _after(1500, _step);
  }

  void _after(int ms, VoidCallback f) {
    _timer?.cancel();
    _timer = GameTimer(Duration(milliseconds: (ms * pace).round()), () {
      if (!_disposed) f();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _say(int p, String text) {
    speech[p] = text;
    speechId++;
    _quiet?.cancel();
    _quiet = GameTimer(Duration(milliseconds: (1800 * pace).round()), () {
      if (_disposed) return;
      speech.clear();
      _notify();
    });
  }

  // --- The loop ------------------------------------------------------------------

  bool get yourTurn => stage == MjStage.playing && game.phase == MjPhase.turn && game.turn == 0;

  void _step() {
    final g = game;
    switch (g.phase) {
      case MjPhase.handOver || MjPhase.over:
        if (stage == MjStage.over) return;
        stage = MjStage.handOver;
        _notify();
      case MjPhase.turn:
        stage = MjStage.playing;
        final p = g.turn;
        if (p == 0) {
          selected = null;
          if (g.canSelfDraw(0)) Sound.play(Sfx.yourTurn);
          _notify();
          return;
        }
        _notify();
        _after(600 + _rng.nextInt(500), () {
          final m = _bots[p]!.turn(g, p);
          _play(m);
        });
      case MjPhase.claims:
        stage = MjStage.playing;
        _botCalls = {
          for (var p = 1; p < 4; p++)
            if (p != g.discarder) p: ?_bots[p]!.claim(g, p),
        };
        final mine = g.claimOptions(0);
        // Asked only if a call of yours could win the tile.
        final ask = mine.where((c) {
          final w = g.winningClaim({..._botCalls, 0: c});
          return w != null && w.$1 == 0;
        }).toList();
        if (ask.isNotEmpty) {
          calls = ask;
          stage = MjStage.calling;
          callId++;
          Sound.play(Sfx.yourTurn);
          _notify();
          _after(6000, pass);
          return;
        }
        _notify();
        _after(_botCalls.isEmpty ? 450 : 650, () => _settle(_botCalls));
    }
  }

  /// Settles the discard with [claims] (yours among them, or not).
  void _settle(Map<int, Claim> claims) {
    calls = const [];
    _botCalls = const {};
    _play({
      'k': 'c',
      'c': {for (final e in claims.entries) '${e.key}': e.value.code},
    });
  }

  /// A move by anyone: played, then the table catches up.
  void _play(Map<String, Object?> m) {
    final before = game.events.length;
    game.apply(m);
    final news = game.events.sublist(before);
    var delay = 500;
    for (final e in news) {
      switch (e) {
        case Discarded():
          Sound.play(Sfx.place);
          delay = 350;
        case Claimed(:final meld):
          _say(e.player, switch (meld.kind) {
            MeldKind.chow => 'Chow!',
            MeldKind.pung => 'Pung!',
            MeldKind.kong => 'Kong!',
          });
          Sound.play(Sfx.chips);
          delay = 800;
        case Konged():
          _say(e.player, 'Kong!');
          Sound.play(Sfx.drop);
          delay = 800;
        case Won(:final result):
          _say(e.player, result.selfDrawn ? 'Mahjong! Drew it myself.' : 'Mahjong!');
          Sound.play(e.player == 0 ? Sfx.winMedium : (result.from == 0 ? Sfx.loseMedium : Sfx.loseSmall));
          delay = 1600;
        case WallEmpty():
          Sound.play(Sfx.tension);
          delay = 1200;
        case Flowered():
          if (stage != MjStage.dealing) Sound.play(Sfx.book);
        case HandDealt() || Drew():
          break;
      }
    }
    selected = null;
    _notify();
    _after(delay, _step);
  }

  // --- You ------------------------------------------------------------------------------

  /// Your tiles in the order they're shown: sorted, the one just drawn
  /// last.
  List<int> get yourTiles {
    final hand = [...game.concealed[0]];
    final drawn = game.turn == 0 && game.phase == MjPhase.turn ? game.drawn : null;
    if (drawn != null) hand.remove(drawn);
    return [...sortTiles(hand), ?drawn];
  }

  /// Whether the last of [yourTiles] is the drawn tile (shown apart).
  bool get drewLast => game.turn == 0 && game.phase == MjPhase.turn && game.drawn != null;

  /// Tap a tile: lifts it; tap it again to throw it.
  void tapTile(int slot) {
    if (!yourTurn) return;
    if (selected == slot) {
      discardSelected();
      return;
    }
    selected = slot;
    Sound.play(Sfx.tap, gain: 0.5);
    _notify();
  }

  void discardSelected() {
    final s = selected;
    if (!yourTurn || s == null) return;
    final tiles = yourTiles;
    if (s >= tiles.length) return;
    _play({'k': 'd', 'p': 0, 't': tiles[s]});
  }

  bool get canWinNow => yourTurn && game.canSelfDraw(0);

  List<int> get yourKongs => yourTurn ? game.kongOptions(0) : const [];

  void declareWin() {
    if (!canWinNow) return;
    _timer?.cancel();
    _play({'k': 'w', 'p': 0});
  }

  void kong(int t) {
    if (!yourKongs.contains(t)) return;
    _timer?.cancel();
    _play({'k': 'g', 'p': 0, 't': t});
  }

  /// Make a call on the discard.
  void call(Claim c) {
    if (stage != MjStage.calling || !calls.contains(c)) return;
    _timer?.cancel();
    stage = MjStage.playing;
    _settle({..._botCalls, 0: c});
  }

  /// Let the discard go.
  void pass() {
    if (stage != MjStage.calling) return;
    _timer?.cancel();
    stage = MjStage.playing;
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
    game.nextHand();
    _dealt();
  }

  /// The keyboard: lifts the tile [delta] places along (the first or last
  /// when none is lifted).
  void selectBy(int delta) {
    if (!yourTurn) return;
    final n = yourTiles.length;
    final s = selected;
    selected = s == null ? (delta > 0 ? 0 : n - 1) : (s + delta).clamp(0, n - 1);
    Sound.play(Sfx.tap, gain: 0.5);
    _notify();
  }

  /// What would complete your hand now (you hold 13), each once.
  List<int> get yourWaits {
    if (game.phase == MjPhase.turn && game.turn == 0) return const [];
    final key = '${game.moves.length}';
    if (_waitsKey == key) return _waits;
    _waitsKey = key;
    return _waits = waitsFor(game.concealed[0], game.melds[0].length);
  }

  String? _waitsKey;
  List<int> _waits = const [];

  // --- Words ------------------------------------------------------------------------------

  String name(int p) => p == 0 ? 'You' : personas[p].name;

  String get handLabel => hands == 1 ? 'One hand' : 'Hand ${game.hand + 1} of $hands';

  /// One line on what's going on and what you can do.
  String commentary() {
    final g = game;
    switch (stage) {
      case MjStage.dealing:
        final east = g.dealer == 0
            ? 'You deal: you\'re East and start with 14.'
            : '${name(g.dealer)} deals (East).';
        return '$handLabel. $east 13 tiles each.';
      case MjStage.handOver || MjStage.over:
        final r = g.lastResult;
        if (r == null) return '';
        if (r.drawn) return 'The wall ran out: a draw, nobody pays.';
        final how = r.selfDrawn
            ? 'drawing it'
            : 'on ${name(r.from!) == 'You' ? 'your' : '${name(r.from!)}\'s'} throw';
        final pts = '${r.fan} fan, ${r.points} point${r.points == 1 ? '' : 's'}';
        return '${r.winner == 0 ? 'You win' : '${name(r.winner!)} wins'} the hand $how: $pts.';
      case MjStage.calling:
        final t = tileName(g.discard!);
        final words = <String>{
          for (final c in calls)
            switch (c.kind) {
              ClaimKind.win => 'win with it',
              ClaimKind.kong => 'kong',
              ClaimKind.pung => 'pung',
              ClaimKind.chow => 'chow',
            },
        }.toList();
        return '${name(g.discarder)} threw $t. You can ${_or(words)}: quick, or it goes by.';
      case MjStage.playing:
        if (yourTurn) {
          if (g.canSelfDraw(0)) return 'You drew ${tileName(g.drawn!)}: that wins! Tap Mahjong!';
          final drew = g.drawn == null ? 'Your turn' : 'You drew ${tileName(g.drawn!)}';
          return '$drew. Tap a tile to lift it, tap again to throw it.';
        }
        final waits = yourWaits;
        final ready = waits.isEmpty
            ? ''
            : '  ·  Ready! Waiting on ${_or([for (final t in waits.take(4)) tileShort(t)])}${waits.length > 4 ? '…' : ''}.';
        if (g.phase == MjPhase.claims) {
          return '${name(g.discarder)} threw ${tileName(g.discard!)}.$ready';
        }
        return '${name(g.turn)} ${g.turn == 0 ? 'go' : 'is thinking'}…$ready';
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
      difficulty: difficulty,
      notes: const MahjongNotes(),
      players: [
        for (final p in [0, 1, 2, 3]..sort((a, b) => places[a].compareTo(places[b])))
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: '${_signed(game.scores[p])} pts',
            traits: traits[p],
            you: p == 0,
            bot: p != 0,
          ),
      ],
    );
  }

  static String _signed(int n) => n > 0 ? '+$n' : '$n';

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _quiet?.cancel();
    super.dispose();
  }
}
