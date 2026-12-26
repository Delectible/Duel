import 'dart:async';
import '../../../core/session/away.dart';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/farkle/farkle.dart';
import 'package:duel_engine/farkle/farkle_bot.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../../../core/theme/toon.dart' show chips;
import '../../bank/thrown_dice.dart';
import '../farkle_notes.dart';

enum FarklePhase {
  /// Waiting for a roll (yours: swipe; a bot's: in a moment).
  ready,

  /// Dice in the air.
  tumbling,

  /// Landed: pick what to keep.
  choosing,

  /// Nothing scored: the turn's lost.
  farkle,

  over,
}

/// Runs Farkle: against bots here, or with your party (the referee rolls;
/// this table plays its log back: dice thrown, keeps picked one by one,
/// banks and Farkles). Seat 0 is you.
class FarkleController extends ChangeNotifier implements Resumable {
  FarkleController({
    required int bots,
    required this.difficulty,
    this.target = 10000,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    this.link,
    this._saved,
  }) : _rng = rng ?? Random() {
    final l = link;
    if (l != null) {
      _startOnline(l);
      return;
    }
    final saved = _saved;
    personas = saved == null ? [you, ...Persona.bots(bots, _rng)] : personasFromJson(saved['personas'], you);
    _start();
  }

  /// A game picked up again ([snapshot]), used by the first game.
  Map<String, Object?>? _saved;

  /// Every roll, keep, bank and farkle so far: the whole game, to play back.
  final List<Map<String, Object?>> _moves = [];

  @override
  int get saveMark => Object.hash(rollId, _moves.length);

  @override
  Map<String, Object?>? snapshot() => online || game.isOver
      ? null
      : {
          'personas': personasToJson(personas),
          'first': _lastFirst,
          'styles': [for (final b in _bots) b?.style.name],
          'moves': [..._moves],
        };

  /// A saved move, played straight onto the table.
  void _replay(Map<String, Object?> m) {
    switch (m['k']) {
      case 'roll':
        _tally.rolling(game);
        game.roll([for (final d in m['dice']! as List) d as int]);
      case 'keep':
        final keep = {for (final i in m['i']! as List) i as int};
        shelf.add([for (final i in keep.toList()..sort()) game.rolled[i]]);
        _tally.keeping(game, keep);
        game.keep(keep);
      case 'bank':
        _tally.banking(game);
        lastTurn = game.bank();
        shelf.clear();
      case 'pass':
        _tally.farkled(game);
        lastTurn = game.pass();
        shelf.clear();
    }
  }

  final Difficulty difficulty;
  final int target;
  final double pace;
  final Persona you;
  final Random _rng;

  /// With the party (null: bots here).
  final OnlineLink? link;
  bool get online => link != null;

  /// Watching the party's game (not seated): every seat plays from the
  /// log, seat 0 (the host's) included, and none of it is yours.
  bool get watching => link?.watching ?? false;

  /// Seat [p] is you (never, watching).
  bool isYou(int p) => p == 0 && !watching;

  /// Seats bots sit in (online: the host's party bots).
  Set<int> _botSeats = {};
  bool isBot(int p) => online ? _botSeats.contains(p) : p != 0;

  /// Your move's on its way to the referee.
  bool _sent = false;

  /// Online: ticks the clock while it's your move.
  Timer? _clock;

  /// The turn (turns done) your turn's chime last rang for.
  int? _rang;

  /// Nothing left to show from the log (always, in a bot game).
  bool get _caughtUp => link == null || link!.next() == null;

  late List<Persona> personas;
  late FarkleGame game;
  late List<FarkleBot?> _bots;

  /// Who did what this game, for the recap.
  late FarkleTally _tally;

  FarklePhase phase = FarklePhase.ready;

  /// Bumped every throw.
  int rollId = 0;

  /// The dice you've picked from this roll.
  final Set<int> picked = {};

  /// This turn's kept dice, roll by roll (the shelf).
  final List<List<int>> shelf = [];

  /// Each seat's last line.
  final Map<int, String> speech = {};
  int speechId = 0;

  /// The last turn's result, for a pop on the scoreboard.
  FarkleTurn? lastTurn;

  Timer? _timer;

  /// A bot picking its dice one by one (cancelled with the rest: a new
  /// game or leaving mustn't leave picks landing later).
  final List<Timer> _picks = [];
  var _disposed = false;

  int get players => game.players;
  bool get yours => isYou(game.turn);

  bool get canRoll => yours && phase == FarklePhase.ready && !game.isOver && !_sent && _caughtUp;
  bool get canPick => yours && phase == FarklePhase.choosing && !_sent && _caughtUp;

  /// What the picked dice score (null: they don't all count).
  int? get pickedScore => picked.isEmpty ? null : game.keepScore(picked);

  /// Dice left to roll if you keep what's picked (6 after hot dice).
  int get afterKeep {
    final left = game.rolled.length - picked.length;
    return left == 0 ? 6 : left;
  }

  bool get canKeepAndRoll => canPick && pickedScore != null;
  bool get canKeepAndBank {
    final s = pickedScore;
    if (!canPick || s == null) return false;
    final pts = game.turnPoints + s;
    return game.scores[0] > 0 || pts >= game.entry;
  }

  /// Bank without rolling again (after hot dice, before rolling six).
  bool get canBankNow => canRoll && game.canBank;

  /// Dice in this roll that score on their own (the rest are dimmed).
  Set<int> get scoring {
    final r = game.rolled;
    final (best, _) = farkleBestKeep(r);
    return best.toSet();
  }

  GameRecap? _recap;
  FarkleGame? _recapOf;

  /// The finished game for the end card: places, scores, how everyone
  /// played (made once per game, so it's written down once).
  GameRecap? get recap {
    if (phase != FarklePhase.over) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = _tally.finish(game);
    final places = placesFrom(game.scores);
    _recapOf = game;
    return _recap = GameRecap(
      gameId: 'farkle',
      title: 'Farkle',
      difficulty: online ? null : difficulty,
      online: online,
      drawn: game.winners.length > 1,
      notes: const FarkleNotes(),
      players: [
        for (final p in [for (var p = 0; p < players; p++) p]..sort((a, b) => places[a].compareTo(places[b])))
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: chips(game.scores[p]),
            traits: traits[p],
            you: isYou(p),
            bot: isBot(p),
          ),
      ],
    );
  }

  /// Who started the last game: the next one starts with the player after
  /// (going first is worth a little, so it goes round the table).
  int? _lastFirst;

  void _start() {
    final saved = _saved;
    _saved = null;
    final styles = (saved?['styles'] as List?) ?? const [];
    final first =
        saved?['first'] as int? ??
        (_lastFirst == null ? _rng.nextInt(personas.length) : (_lastFirst! + 1) % personas.length);
    _lastFirst = first;
    game = FarkleGame(players: personas.length, target: target, first: first);
    _tally = FarkleTally(game.players);
    _bots = [
      for (var p = 0; p < personas.length; p++)
        p == 0
            ? null
            : FarkleBot(
                me: p,
                difficulty: difficulty,
                style: p < styles.length
                    ? FarkleStyle.values.asNameMap()[styles[p]] ?? FarkleStyle.values[p % 3]
                    : FarkleStyle.values[(p + _rng.nextInt(3)) % 3],
                rng: _rng,
              ),
    ];
    phase = FarklePhase.ready;
    shelf.clear();
    picked.clear();
    speech.clear();
    lastTurn = null;
    _moves.clear();
    if (saved != null) {
      // Picked up again: everything so far, then on from there (dice just
      // thrown are looked at again).
      final moves = movesOf(saved);
      for (final m in moves) {
        _replay(m);
        _moves.add(m);
      }
      if (moves.lastOrNull?['k'] == 'roll') {
        phase = FarklePhase.tumbling;
        rollId++;
        _wait(diceMs + 40, _landed);
        return;
      }
    }
    _after(700, _turn);
  }

  void playAgain() {
    if (online) return;
    _cancel();
    _start();
    _notify();
  }

  void _cancel() {
    _timer?.cancel();
    for (final t in _picks) {
      t.cancel();
    }
    _picks.clear();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return !yours && phase != FarklePhase.over ? AutoSkip.ms(ms) : ms;
  }

  /// How long the dice tumble: a bot's are quicker with [AutoSkip].
  int get diceMs => link == null && !yours ? AutoSkip.dice(throwMs) : throwMs;

  void _after(int ms, VoidCallback f) => _wait(_rush(ms), f);

  void _wait(int ms, VoidCallback f) {
    _timer?.cancel();
    _timer = GameTimer(Duration(milliseconds: (ms * pace).round()), () {
      if (!_disposed) f();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _say(int p, String s) {
    speech[p] = s;
    speechId++;
  }

  String _pick(List<String> lines) => lines[_rng.nextInt(lines.length)];

  void _turn() {
    if (game.isOver) return _finish();
    phase = FarklePhase.ready;
    _notify();
    if (yours) {
      Sound.play(Sfx.yourTurn, gain: 0.7);
      return;
    }
    _after(700 + _rng.nextInt(400), _throw);
  }

  /// Your roll (swipe up / tap the tray).
  void roll() {
    if (!canRoll) return;
    if (online) return _send({'k': 'roll'});
    _throw();
  }

  void _throw() {
    if (game.isOver) return _finish();
    picked.clear();
    _tally.rolling(game);
    final dice = game.rollFor(_rng);
    game.roll(dice);
    _moves.add({'k': 'roll', 'dice': dice});
    rollId++;
    phase = FarklePhase.tumbling;
    Sound.dice(landMs: diceMs * 700 ~/ throwMs);
    _notify();
    _wait(diceMs + 40, _landed);
  }

  void _landed() {
    if (game.farkled) {
      _tally.farkled(game);
      phase = FarklePhase.farkle;
      Sound.later(game.turnPoints >= 500 ? Sfx.loseMedium : Sfx.loseSmall, 150);
      if (!yours && _rng.nextDouble() < 0.7) {
        _say(
          game.turn,
          game.turnPoints >= 1000
              ? _pick(['NOOO!', 'All of it?!', 'Ugh!'])
              : _pick(['Farkle.', 'Bah.', 'Typical.']),
        );
      }
      _notify();
      _after(2000, () {
        _moves.add({'k': 'pass'});
        lastTurn = game.pass();
        shelf.clear();
        _turn();
      });
      return;
    }
    phase = FarklePhase.choosing;
    _notify();
    if (yours) return;
    // A bot picks its dice, one by one, then rolls on or banks.
    final c = _bots[game.turn]!.decide(game);
    var t = 500;
    _picks.removeWhere((p) => !p.isActive);
    for (final i in c.keep) {
      t += 260;
      _picks.add(
        GameTimer(Duration(milliseconds: (_rush(t) * pace).round()), () {
          if (_disposed || phase != FarklePhase.choosing) return;
          picked.add(i);
          Sound.play(Sfx.place, gain: 0.5);
          _notify();
        }),
      );
    }
    _after(t + 600, () {
      picked
        ..clear()
        ..addAll(c.keep);
      _keep();
      if (c.rollOn || !game.canBank) {
        if (game.hotDice) _say(game.turn, _pick(['Hot dice!', 'All six again!']));
        _after(700, _throw);
      } else {
        _bank();
      }
    });
  }

  void _keep() {
    shelf.add([for (final i in picked.toList()..sort()) game.rolled[i]]);
    _tally.keeping(game, {...picked});
    _moves.add({
      'k': 'keep',
      'i': [...picked],
    });
    game.keep(picked);
    picked.clear();
    Sound.play(Sfx.chips, gain: 0.6);
    if (game.hotDice) Sound.play(Sfx.winSmall);
    phase = FarklePhase.ready;
    _notify();
  }

  void _bank() {
    final pts = game.turnPoints;
    _tally.banking(game);
    _moves.add({'k': 'bank'});
    lastTurn = game.bank();
    shelf.clear();
    Sound.play(Sfx.pot);
    if (lastTurn!.player == 0) Sound.later(pts >= 1000 ? Sfx.winMedium : Sfx.winSmall, 200);
    if (isBot(lastTurn!.player) && pts >= 1000 && _rng.nextDouble() < 0.6) {
      _say(lastTurn!.player, _pick(['Into the bank!', 'I\'ll take that.', 'Lovely.']));
    }
    _notify();
    _after(900, online ? _step : _turn);
  }

  // --- Your choices -----------------------------------------------------------

  void tapDie(int i) {
    if (!canPick) return;
    if (!picked.remove(i)) picked.add(i);
    Sound.play(Sfx.tap, gain: 0.5);
    _notify();
  }

  /// Picks every scoring die.
  void pickBest() {
    if (!canPick) return;
    picked
      ..clear()
      ..addAll(scoring);
    _notify();
  }

  void keepAndRoll() {
    if (!canKeepAndRoll) return;
    if (online) {
      return _send({
        'k': 'keep',
        'i': [...picked],
        'then': 'roll',
      });
    }
    _keep();
    _after(250, _throw);
  }

  void keepAndBank() {
    if (!canKeepAndBank) return;
    if (online) {
      return _send({
        'k': 'keep',
        'i': [...picked],
        'then': 'bank',
      });
    }
    _keep();
    _bank();
  }

  void bankNow() {
    if (!canBankNow) return;
    if (online) return _send({'k': 'bank'});
    _bank();
  }

  void _finish() {
    phase = FarklePhase.over;
    final w = game.winners;
    Sound.play(w.contains(0) ? Sfx.winBig : Sfx.loseBig);
    _notify();
  }

  String _name(int p) => isYou(p) ? 'You' : personas[p].name;

  String commentary() {
    final g = game;
    if (_sent && phase != FarklePhase.over) return 'Rolling…';
    if (phase == FarklePhase.over) {
      final w = g.winners;
      if (w.length > 1) return 'A tie on ${g.scores[w.first]}: ${w.map(_name).join(' & ')}.';
      return isYou(w.single)
          ? 'You win with ${g.scores[0]}!'
          : '${_name(w.single)} wins with ${g.scores[w.single]}.';
    }
    final beat = g.toBeat;
    final last = beat != null && g.closer != g.turn ? ' Last turn: beat $beat!' : '';
    switch (phase) {
      case FarklePhase.farkle:
        return 'FARKLE! ${yours ? 'You lose' : '${_name(g.turn)} loses'} ${g.turnPoints} this turn.';
      case FarklePhase.tumbling:
        return '${_name(g.turn)} ${yours ? 'roll' : 'rolls'} ${g.rolled.length} ${g.rolled.length == 1 ? 'die' : 'dice'}…';
      case FarklePhase.choosing:
        if (!yours) return '${_name(g.turn)} is picking dice…';
        final s = pickedScore;
        if (picked.isEmpty) return 'Tap the dice to keep (at least one scoring die).$last';
        if (s == null) return 'Those don\'t all score: every die you keep must count.';
        return 'Keep +$s (turn: ${g.turnPoints + s}), then roll $afterKeep or bank.$last';
      case FarklePhase.ready:
        if (!yours) return '${_name(g.turn)} to roll.$last';
        if (g.hotDice) return 'Hot dice! ${g.turnPoints} this turn: roll all six, or bank.$last';
        return g.turnPoints == 0
            ? 'Your turn: swipe up to roll six dice.$last'
            : 'Roll $afterReady or bank ${g.turnPoints}.$last';
      case FarklePhase.over:
        return '';
    }
  }

  int get afterReady => game.diceLeft;

  // --- Online ----------------------------------------------------------------------

  void _startOnline(OnlineLink l) {
    personas = l.personas(you);
    game = FarkleGame(
      players: l.n,
      target: l.state['target'] as int? ?? 10000,
      first: l.local(l.state['first']! as int),
    );
    _tally = FarkleTally(game.players);
    _bots = List.filled(l.n, null);
    _botSeats = {
      for (var p = 0; p < l.n; p++)
        if (l.isBot(p)) p,
    };
    l.party.addListener(_heard);
    _clock = awakeTimer(const Duration(seconds: 1), (_) {
      if (canRoll || canPick) _notify();
    });
    // Back at a game already going: straight to where it is.
    for (var m = l.next(); m != null; m = l.next()) {
      l.cursor++;
      _replay(m);
    }
    phase = game.isOver
        ? FarklePhase.over
        : game.mustKeep
        ? FarklePhase.choosing
        : FarklePhase.ready;
    if (game.isOver) return;
    _after(500, _step);
  }

  void _heard() {
    if (!_disposed) _notify();
  }

  /// Shows the next move from the log, or waits for one.
  void _step() {
    if (_disposed) return;
    final l = link!;
    if (game.isOver) {
      if (phase != FarklePhase.over) _finish();
      return;
    }
    final m = l.next();
    if (m == null) {
      l.waiting = _step;
      phase = game.mustKeep ? FarklePhase.choosing : FarklePhase.ready;
      if (yours && !_sent && game.turnPoints == 0 && _rang != game.history.length) {
        _rang = game.history.length;
        Sound.play(Sfx.yourTurn, gain: 0.7);
      }
      _notify();
      return;
    }
    final p = m['p']! as int;
    void took() {
      l.cursor++;
      if (isYou(p)) _sent = false;
    }

    switch (m['k']) {
      case 'roll':
        final wait = isYou(p) ? 0 : (isBot(p) ? 600 + _rng.nextInt(500) : 200);
        if (!isYou(p)) {
          phase = FarklePhase.ready;
          _notify();
        }
        _after(wait, () {
          took();
          picked.clear();
          _tally.rolling(game);
          game.roll([for (final d in m['dice']! as List) d as int]);
          rollId++;
          phase = FarklePhase.tumbling;
          Sound.dice();
          _notify();
          _after(throwMs + 40, _landedOnline);
        });
      case 'keep':
        final keep = [for (final i in m['i']! as List) i as int];
        void apply() {
          took();
          picked
            ..clear()
            ..addAll(keep);
          _keep();
          if (game.hotDice && isBot(p)) _say(p, _pick(['Hot dice!', 'All six again!']));
          _after(500, _step);
        }
        if (isYou(p)) return apply();
        // They pick their dice one by one.
        picked.clear();
        var t = 300 + (m['tempo'] as int? ?? 20) * 10;
        _picks.removeWhere((x) => !x.isActive);
        for (final i in keep) {
          t += 260;
          _picks.add(
            GameTimer(Duration(milliseconds: (t * pace).round()), () {
              if (_disposed || phase != FarklePhase.choosing) return;
              picked.add(i);
              Sound.play(Sfx.place, gain: 0.5);
              _notify();
            }),
          );
        }
        _after(t + 500, apply);
      case 'bank':
        took();
        _bank();
      case 'pass':
        took();
        lastTurn = game.pass();
        shelf.clear();
        _after(300, _step);
      default:
        took();
        _after(0, _step);
    }
  }

  void _landedOnline() {
    final p = game.turn;
    if (game.farkled) {
      _tally.farkled(game);
      phase = FarklePhase.farkle;
      Sound.later(game.turnPoints >= 500 ? Sfx.loseMedium : Sfx.loseSmall, 150);
      if (isBot(p) && _rng.nextDouble() < 0.7) {
        _say(
          p,
          game.turnPoints >= 1000
              ? _pick(['NOOO!', 'All of it?!', 'Ugh!'])
              : _pick(['Farkle.', 'Bah.', 'Typical.']),
        );
      }
      _notify();
      _after(2000, _step);
      return;
    }
    phase = FarklePhase.choosing;
    _notify();
    _after(150, _step);
  }

  /// Sends your move; the referee's log brings it back to the table.
  void _send(Map<String, Object?> move) {
    final l = link!;
    _sent = true;
    _notify();
    unawaited(
      l.party.move(move).then((e) {
        if (e != null && !_disposed) {
          _sent = false;
          l.onReset?.call();
        }
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel();
    _clock?.cancel();
    link?.party.removeListener(_heard);
    super.dispose();
  }
}
