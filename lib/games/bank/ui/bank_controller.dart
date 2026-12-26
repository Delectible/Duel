import 'dart:async';
import '../../../core/session/away.dart';
import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/bank/bank_bot.dart';
import 'package:duel_engine/difficulty.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/recap/recap.dart';
import '../../../core/sound/sound.dart';
import '../bank_notes.dart';
import 'bank_bits.dart';

enum BankPhase { rolling, roundOver, over }

/// Runs Bank! against bots. Seat 0 is you. Bots roll by themselves; you tap
/// Roll on your turn. After every roll there's a moment to bank: the bots
/// decide one by one, and you can tap BANK! any time you're in.
class BankController extends ChangeNotifier implements Resumable {
  BankController({
    required int bots,
    required this.difficulty,
    required this.rounds,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    this.link,
    this._saved,
  }) : _rng = rng ?? Random() {
    final l = link;
    final saved = _saved;
    personas = l != null
        ? l.personas(you)
        : saved == null
        ? [you, ...Persona.bots(bots, _rng)]
        : personasFromJson(saved['personas'], you);
    _start();
  }

  /// A game picked up again ([snapshot]), used by the first game.
  Map<String, Object?>? _saved;

  /// Every roll and bank so far (bot games), the first roller and the
  /// bots' styles: the whole game, to play back.
  final List<Map<String, Object?>> _moves = [];
  int _first = 0;

  void _record(Map<String, Object?> m) {
    if (link == null) _moves.add(m);
  }

  @override
  int get saveMark => Object.hash(rollId, _moves.length, game.round);

  @override
  Map<String, Object?>? snapshot() => link != null || game.isOver
      ? null
      : {
          'personas': personasToJson(personas),
          'first': _first,
          'styles': [for (final b in _bots) b?.style.name],
          'moves': [..._moves],
        };

  /// With your party, online: the referee rolls the dice and keeps who
  /// banked; this table plays its log back.
  final OnlineLink? link;

  /// Watching the party's game (not seated): every seat plays from the
  /// log, seat 0 (the host's) included, and none of it is yours.
  bool get watching => link?.watching ?? false;

  /// Seat [p] is you (never, watching).
  bool isYou(int p) => p == 0 && !watching;

  /// Online: your roll or bank is on its way.
  bool _sent = false;

  /// Your roll is on its way to the referee (online).
  bool _threw = false;

  /// Online: a word from the referee (a bank that came too late).
  String? news;

  final Difficulty difficulty;
  final int rounds;
  final double pace;
  final Persona you;
  final Random _rng;

  late List<Persona> personas;
  late BankGame game;
  late List<BankBot?> _bots;

  /// Who did what this game, for the recap.
  late BankTally _tally;

  BankPhase phase = BankPhase.rolling;

  /// Bumped on each roll (dice tumble, pops).
  int rollId = 0;

  /// Rolling: the dice are in the air.
  bool tumbling = false;

  final Map<int, String> speech = {};
  int speechId = 0;

  /// Who banked last, for the "Bank!" flash on their seat.
  final Map<int, int> bankedAtRoll = {};

  Timer? _timer;
  final List<Timer> _quick = [];
  var _disposed = false;

  int get players => game.players;

  bool get yourRoll =>
      phase == BankPhase.rolling &&
      !tumbling &&
      !_sent &&
      isYou(game.roller) &&
      !game.banked[0] &&
      !game.roundOver &&
      (link == null || link!.next() == null);

  bool get canBank => !watching && phase == BankPhase.rolling && !tumbling && !_sent && game.canBank(0);

  GameRecap? _recap;
  BankGame? _recapOf;

  /// The finished game for the end card: places, scores, how everyone
  /// played (made once per game, so it's written down once).
  GameRecap? get recap {
    if (phase != BankPhase.over) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = _tally.finish(game);
    final places = placesFrom(game.scores);
    _recapOf = game;
    return _recap = GameRecap(
      gameId: 'bank',
      title: 'Bank!',
      difficulty: link == null ? difficulty : null,
      online: link != null,
      notes: const BankNotes(),
      players: [
        for (final p in [for (var p = 0; p < players; p++) p]..sort((a, b) => places[a].compareTo(places[b])))
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: '${game.scores[p]}',
            traits: traits[p],
            you: isYou(p),
            bot: link == null ? p != 0 : link!.isBot(p),
          ),
      ],
    );
  }

  void _start() {
    final l = link;
    final saved = _saved;
    _saved = null;
    _first = saved?['first'] as int? ?? (l == null ? _rng.nextInt(personas.length) : 0);
    final styles = (saved?['styles'] as List?) ?? const [];
    game = l == null
        ? BankGame(players: personas.length, rounds: rounds, firstRoller: _first)
        : BankGame(
            players: l.n,
            rounds: l.state['rounds']! as int,
            firstRoller: l.local(l.state['first']! as int),
          );
    _tally = BankTally(game.players);
    _bots = [
      for (var p = 0; p < personas.length; p++)
        p == 0
            ? null
            : BankBot(
                me: p,
                style: p < styles.length
                    ? BankStyle.values.asNameMap()[styles[p]] ?? BankStyle.values[p % 3]
                    : BankStyle.values[(p + _rng.nextInt(3)) % 3],
                difficulty: difficulty,
                rng: _rng,
              ),
    ];
    // Online, back at a game already going: straight to where it is.
    if (l != null && l.cursor == 0 && l.moves.isNotEmpty) {
      for (var m = l.next(); m != null; m = l.next()) {
        l.cursor++;
        if (game.roundOver && !game.isOver) game.nextRound();
        if (m['k'] == 'roll') {
          final roller = game.roller;
          _tally.rolled(game, roller, game.roll(m['a']! as int, m['b']! as int));
        } else {
          final p = m['p']! as int;
          game.bankFor(p);
          _tally.banked(game, p);
        }
      }
      if (game.roundOver && !game.isOver) game.nextRound();
    }
    _moves.clear();
    if (saved != null) {
      // Picked up again: every roll and bank so far, at once.
      for (final m in movesOf(saved)) {
        if (game.roundOver && !game.isOver) game.nextRound();
        if (m['k'] == 'roll') {
          final roller = game.roller;
          _tally.rolled(game, roller, game.roll(m['a']! as int, m['b']! as int));
        } else {
          final p = m['p']! as int;
          game.bankFor(p);
          _tally.banked(game, p);
        }
        _moves.add(m);
      }
      if (game.roundOver && !game.isOver) game.nextRound();
    }
    phase = BankPhase.rolling;
    speech.clear();
    bankedAtRoll.clear();
    rollId = 0;
    _after(900, _nextRoll);
  }

  void playAgain() {
    _cancel();
    _start();
    _notify();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return game.banked[0] && !game.roundOver ? AutoSkip.ms(ms) : ms;
  }

  /// How long the dice tumble: shorter in a round you've banked in.
  int get diceMs => _rushDice ? AutoSkip.dice(diceRollMs) : diceRollMs;
  bool get _rushDice => link == null && game.banked[0];

  void _afterThrow(int ms, VoidCallback f) => _wait(ms, f);

  void _after(int ms, VoidCallback f) => _wait(_rush(ms), f);

  void _wait(int ms, VoidCallback f) {
    _timer?.cancel();
    _timer = GameTimer(Duration(milliseconds: (ms * pace).round()), () {
      if (!_disposed) f();
    });
  }

  void _cancel() {
    _timer?.cancel();
    for (final t in _quick) {
      t.cancel();
    }
    _quick.clear();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _say(int seat, String text) {
    if (link != null) return;
    speech[seat] = text;
    speechId++;
  }

  /// Someone's roll: a bot rolls by itself; you get the Roll button.
  void _nextRoll() {
    if (game.roundOver) return _endRound();
    if (link != null) return _step();
    _notify();
    if (game.roller == 0) {
      Sound.play(Sfx.yourTurn, gain: 0.7);
      return;
    }
    _after(700 + _rng.nextInt(500), () => _roll());
  }

  /// Online: the next thing in the referee's log (a roll, a bank), or wait
  /// for it.
  void _step() {
    final l = link!;
    final m = l.next();
    if (m == null) {
      l.waiting = _step;
      if (isYou(game.roller) && !game.banked[0] && !_sent) Sound.play(Sfx.yourTurn, gain: 0.7);
      _notify();
      return;
    }
    l.cursor++;
    final p = m['p']! as int;
    if (p == 0) _sent = false;
    if (m['k'] == 'roll') {
      _roll(m['a']! as int, m['b']! as int);
    } else {
      if (game.canBank(p)) _bank(p);
      if (!game.roundOver) _after(p == 0 ? 200 : 350, _step);
    }
  }

  /// Your roll.
  void roll() {
    if (!yourRoll) return;
    final l = link;
    if (l != null) return _send({'k': 'roll'});
    _roll();
  }

  void _send(Map<String, Object?> move) {
    _sent = true;
    news = null;
    // Your throw is heard at once (the dice themselves are the referee's:
    // they land when its roll arrives).
    if (move['k'] == 'roll') {
      _threw = true;
      Sound.dice(landMs: null);
    }
    _notify();
    unawaited(
      link!.party.move(move).then((e) {
        if (_disposed || e == null) return;
        _sent = false;
        _threw = false;
        // Refused or not through (the chip says Reconnecting…): only a late bank is news.
        news = move['k'] == 'bank' ? 'Too late: the dice rolled on.' : null;
        _notify();
      }),
    );
  }

  void _roll([int? da, int? db]) {
    tumbling = true;
    rollId++;
    speech.clear();
    final a = da ?? 1 + _rng.nextInt(6), b = db ?? 1 + _rng.nextInt(6);
    final roller = game.roller;
    final r = game.roll(a, b);
    _record({'k': 'roll', 'a': a, 'b': b});
    _tally.rolled(game, roller, r);
    if (!_threw) Sound.dice(landMs: null);
    Sound.later(Sfx.diceLand, diceHitMs * diceMs ~/ diceRollMs);
    _threw = false;
    _notify();
    // The dice land, then the news.
    _afterThrow(diceMs + 30, () {
      tumbling = false;
      _land(r);
    });
  }

  void _land(BankRoll r) {
    switch (r.kind) {
      case BankRollKind.safeSeven:
        Sound.play(Sfx.chips);
      case BankRollKind.doubled:
        Sound.later(r.after >= 400 ? Sfx.winMedium : Sfx.collect, 120);
        _react(
          r.after >= 400 ? ['WHOA!', 'Doubled!', 'Here we go!', 'Keep rolling!'] : ['Doubles!', 'Nice.'],
        );
      case BankRollKind.bust:
        // Your bank lost: small or medium, as a lost hand in poker.
        if (game.banked[0] || r.before == 0) {
          Sound.later(Sfx.clash, 120);
        } else {
          Sound.later(r.before >= 300 ? Sfx.loseMedium : Sfx.loseSmall, 120);
        }
        final hurt = [
          for (final p in game.stillIn)
            if (p != 0) p,
        ];
        if (hurt.isNotEmpty && r.before >= 100) {
          _say(
            hurt[_rng.nextInt(hurt.length)],
            r.before >= 300
                ? _pick(['NOOO!', 'All of it?!', 'Why did I wait?!'])
                : _pick(['Ugh.', 'Should\'ve banked.', 'Typical.']),
          );
        }
        final safe = [
          for (var p = 1; p < players; p++)
            if (game.banked[p]) p,
        ];
        if (safe.isNotEmpty && r.before >= 200 && _rng.nextBool()) {
          _say(safe[_rng.nextInt(safe.length)], _pick(['Called it.', 'Glad I banked!', 'Ha!']));
        }
      case BankRollKind.add:
        break;
    }
    _notify();
    if (game.roundOver) {
      _after(r.kind == BankRollKind.bust ? 1900 : 900, _endRound);
      return;
    }
    if (link != null) return _after(250, _step);
    // The bots have their moment to bank, one at a time.
    final order = [
      for (final p in game.stillIn)
        if (p != 0) p,
    ]..shuffle(_rng);
    var t = 250;
    // Last roll's moments are over: let them go (a long round rolls a lot).
    _quick.removeWhere((q) => !q.isActive);
    for (final p in order) {
      t += 150 + _rng.nextInt(400);
      _quick.add(
        GameTimer(Duration(milliseconds: (_rush(t) * pace).round()), () {
          if (_disposed || game.roundOver || !game.canBank(p)) return;
          if (_bots[p]!.wantsToBank(game)) _bank(p);
        }),
      );
    }
    // Someone who waits to see what the others do looks once more.
    for (final p in order) {
      if (!_bots[p]!.thinksAgain) continue;
      t += 200;
      _quick.add(
        GameTimer(Duration(milliseconds: (t * pace).round()), () {
          if (_disposed || game.roundOver || !game.canBank(p)) return;
          if (_bots[p]!.wantsToBank(game)) _bank(p);
        }),
      );
    }
    _after(t + 700, _nextRoll);
  }

  String _pick(List<String> lines) => lines[_rng.nextInt(lines.length)];

  void _react(List<String> lines) {
    if (link != null) return;
    final in_ = [
      for (final p in game.stillIn)
        if (p != 0) p,
    ];
    if (in_.isEmpty || _rng.nextDouble() > 0.6) return;
    _say(in_[_rng.nextInt(in_.length)], _pick(lines));
  }

  /// Tap BANK!
  void bank() {
    if (!canBank) return;
    if (link != null) return _send({'k': 'bank', 'at': game.rolls, 'round': game.round});
    _bank(0);
  }

  void _bank(int p) {
    final wasRoller = game.roller == p;
    game.bankFor(p);
    _record({'k': 'bank', 'p': p});
    _tally.banked(game, p);
    bankedAtRoll[p] = game.rolls;
    if (isYou(p)) {
      Sound.play(Sfx.pot);
      Sound.later(game.bankedAt[0]! >= 300 ? Sfx.winMedium : Sfx.winSmall, 250);
    } else {
      Sound.play(Sfx.chips, gain: 0.7);
    }
    if (p != 0 && link == null) {
      _say(p, game.bank >= 300 ? _pick(['BANK!', 'Bank! I\'m out!', 'Bank, bank, bank!']) : 'Bank!');
    }
    _notify();
    if (game.roundOver) {
      _cancel();
      _after(1000, _endRound);
    } else if (wasRoller && p == 0 && link == null) {
      // You banked on your own roll: the next player takes the dice.
      _after(600, _nextRoll);
    }
  }

  void _endRound() {
    _cancel();
    if (game.isOver) {
      phase = BankPhase.over;
      final w = game.winners;
      Sound.play(w.any(isYou) || watching ? Sfx.winBig : Sfx.loseBig);
      _notify();
      return;
    }
    phase = BankPhase.roundOver;
    _notify();
    _after(2000, () {
      game.nextRound();
      bankedAtRoll.clear();
      speech.clear();
      phase = BankPhase.rolling;
      _notify();
      _after(600, _nextRoll);
    });
  }

  String _name(int p) => isYou(p) ? 'You' : personas[p].name;

  String commentary() {
    final g = game;
    final n = news;
    if (n != null && phase == BankPhase.rolling && !tumbling) return n;
    if (phase == BankPhase.over) {
      final w = g.winners;
      final top = g.scores[w.first];
      if (w.length > 1) return 'A tie on $top: ${w.map(_name).join(' & ')}.';
      return isYou(w.single) ? 'You win with $top!' : '${_name(w.single)} wins with $top.';
    }
    if (phase == BankPhase.roundOver) {
      final r = g.last;
      final lost = [for (final p in g.stillIn) _name(p)];
      if (r != null && r.kind == BankRollKind.bust) {
        return lost.isEmpty
            ? 'A seven, but everyone had banked. Round ${g.round} done.'
            : 'Seven! ${lost.join(', ')} ${lost.length == 1 && lost.single == 'You' ? 'get' : 'got'} nothing this round.';
      }
      return 'Everyone banked. Round ${g.round} done.';
    }
    if (tumbling || _threw) return '${_name(g.roller)} ${isYou(g.roller) ? 'roll' : 'rolls'}…';
    final r = g.last;
    final what = r == null
        ? 'Round ${g.round} of ${g.rounds}.'
        : switch (r.kind) {
            BankRollKind.safeSeven => 'A safe 7: +70!',
            BankRollKind.doubled => 'Doubles: the bank doubles to ${r.after}!',
            BankRollKind.add => '${r.a} and ${r.b}: +${r.sum}.',
            BankRollKind.bust => '',
          };
    if (isYou(0) && g.banked[0]) return '$what You banked ${g.bankedAt[0]}. Watching the others…';
    if (yourRoll) return '$what Your roll${g.rolls > 0 ? ', or BANK! to keep ${g.bank}' : ''}.';
    if (canBank) return '$what Bank ${g.bank} now, or ride it?';
    return '$what ${_name(g.roller)} to roll.';
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel();
    super.dispose();
  }
}
