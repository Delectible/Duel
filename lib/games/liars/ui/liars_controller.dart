import 'dart:async';
import '../../../core/session/away.dart';
import '../../../core/session/think_ahead.dart';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/thought.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel_engine/liars/liars_bot.dart';
import 'package:duel_engine/liars/liars_study.dart';
import 'package:duel_engine/study.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../liars_notes.dart';

enum LiarsPhase {
  /// Cups rattling: a new round.
  shaking,

  /// Bids going round.
  bidding,

  /// Someone called: the cups come up and the dice are counted.
  reveal,

  over,
}

/// Runs Liar's Dice: with your party (the referee rolls and keeps the log;
/// this table plays it back) or against bots here. Seat 0 is you.
class LiarsController extends ChangeNotifier implements Resumable {
  LiarsController({
    int bots = 2,
    this.difficulty = Difficulty.normal,
    this.rules = const LiarsRules(),
    this.pace = 1,
    this.you = const Persona.you(),
    Random? rng,
    this.link,
    this.studied,
    Map<String, Object?>? saved,
  }) : _rng = rng ?? Random() {
    final l = link;
    if (l != null) {
      personas = l.personas(you);
      rulesNow = LiarsRules.fromJson(l.state['rules'] as Map?);
      game = LiarsGame(players: l.n, rules: rulesNow, first: l.local(l.state['first']! as int));
      final bots = (l.party.match?['bots'] as List?) ?? const [];
      _botSeats = {
        for (var p = 0; p < l.n; p++)
          if (bots.length > l.order![l.pos(p)] && bots[l.order![l.pos(p)]] != null) p,
      };
      l.party.addListener(_heard);
      _catchUp();
    } else {
      personas = saved == null
          ? [you, ...Persona.bots(bots, _rng)]
          : personasFromJson(saved['personas'], you);
      rulesNow = rules;
      _start(saved);
    }
    _after(600, _step);
  }

  final Difficulty difficulty;
  final LiarsRules rules;
  final double pace;
  final Persona you;
  final OnlineLink? link;

  /// Watching the party's game (not seated): every seat plays from the
  /// log, seat 0 (the host's) included; its cup stays down (this phone
  /// never has its dice) until a call turns every cup up.
  bool get watching => link?.watching ?? false;

  /// Seat [p] is you (never, watching).
  bool isYou(int p) => p == 0 && !watching;
  final Random _rng;

  late LiarsRules rulesNow;
  late List<Persona> personas;
  late LiarsGame game;
  late List<LiarsBot?> _bots;
  late LiarsReads _reads;
  Set<int> _botSeats = {};

  LiarsPhase phase = LiarsPhase.shaking;

  /// Bumped when the cups shake (animations).
  int shakes = 0;

  /// Your cup's up (you're looking at your dice).
  bool peeking = true;

  /// What you're about to bid.
  int pickCount = 1;
  int pickFace = 2;

  /// The reveal: dice counted so far (they light up one by one), and
  /// whether the verdict is out.
  int counted = 0;
  bool verdict = false;

  /// The die flying off the loser's cup (or onto the winner's).
  int? lostBy, gainedBy;

  /// The last thing each seat said (a bid, "Liar!").
  final Map<int, String> speech = {};
  int speechId = 0;

  /// Your move's on its way to the referee.
  bool _sent = false;

  Timer? _timer;
  var _disposed = false;

  int get players => game.players;
  bool get online => link != null;

  bool get yourTurn => phase == LiarsPhase.bidding && isYou(game.turn) && game.isIn(0) && !_sent && !_pending;

  /// Online: moves are waiting to be shown (it isn't really your turn yet).
  bool get _pending => link != null && link!.next() != null;

  /// Who went first, the bots' styles and every roll, bid and call so far
  /// (bot games): the whole game, to play back.
  int _first = 0;
  final List<Map<String, Object?>> _moves = [];

  void _record(Map<String, Object?> m) {
    if (link == null) _moves.add(m);
  }

  @override
  int get saveMark => Object.hash(shakes, _moves.length);

  @override
  Map<String, Object?>? snapshot() => online || game.isOver
      ? null
      : {
          'personas': personasToJson(personas),
          'first': _first,
          'styles': [for (final b in _bots) b?.style.name],
          'moves': [..._moves],
          if (difficulty == Difficulty.extraHard) 'study': _study.toJson(),
        };

  /// What the bots know of how you play, from the games before this one
  /// (bot games; it only changes how Extra Hard plays). Asked for at each
  /// new game; a saved game keeps its own.
  final StudyNotes Function()? studied;
  StudyNotes _study = StudyNotes();

  void _start([Map<String, Object?>? saved]) {
    _first = saved?['first'] as int? ?? _rng.nextInt(personas.length);
    final styles = (saved?['styles'] as List?) ?? const [];
    game = LiarsGame(players: personas.length, rules: rulesNow, first: _first);
    _reads = LiarsReads(personas.length);
    _study = StudyNotes.fromJson(saved?['study']) ?? studied?.call() ?? StudyNotes();
    _bots = [
      for (var p = 0; p < personas.length; p++)
        p == 0
            ? null
            : LiarsBot(
                me: p,
                difficulty: difficulty,
                style: p < styles.length
                    ? LiarsStyle.values.asNameMap()[styles[p]] ?? LiarsStyle.values[p % 3]
                    : LiarsStyle.values[(p + _rng.nextInt(3)) % 3],
                rng: _rng,
                reads: _reads,
                study: difficulty == Difficulty.extraHard ? _study : null,
              ),
    ];
    _botSeats = {for (var p = 1; p < personas.length; p++) p};
    _moves.clear();
    if (saved == null) return;
    // Picked up again: every roll, bid and call so far, at once.
    for (final m in movesOf(saved)) {
      _moves.add(m);
      if (m['kind'] == 'roll') {
        game.roll([
          for (final cup in m['cups']! as List) [for (final d in cup as List) d as int],
        ]);
      } else if (m['kind'] == 'bid') {
        game.raise(m['p']! as int, LiarsBid(m['count']! as int, m['face']! as int));
      } else {
        _reads.saw(game.challenge(m['p']! as int, LiarsCall.values.byName(m['kind']! as String)));
      }
    }
    if (!game.needsRoll) {
      phase = LiarsPhase.bidding;
      shakes++;
    }
  }

  void playAgain() {
    if (online) return;
    _timer?.cancel();
    speech.clear();
    _start();
    phase = LiarsPhase.shaking;
    _after(400, _step);
    _notify();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return phase == LiarsPhase.bidding && !yourTurn ? AutoSkip.ms(ms) : ms;
  }

  void _after(int ms, VoidCallback f) {
    _timer?.cancel();
    _timer = GameTimer(Duration(milliseconds: (_rush(ms) * pace).round()), () {
      if (!_disposed) f();
    });
  }

  /// [_after], with [thought] worked out meanwhile.
  void _think<M>(int ms, Thought<M> thought, void Function(M) f) {
    _timer?.cancel();
    _timer = ThinkAhead(thought, Duration(milliseconds: (_rush(ms) * pace).round()), (m) {
      if (!_disposed) f(m);
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _say(int seat, String text) {
    speech[seat] = text;
    speechId++;
  }

  bool isBot(int p) => _botSeats.contains(p);

  GameRecap? _recap;
  LiarsGame? _recapOf;

  /// The finished game for the end card: the last cup first, then the
  /// last out; how everyone bid and called (made once per game, so it's
  /// written down once).
  GameRecap? get recap {
    final w = game.winner;
    if (w == null) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = liarsTraits(game);
    final order = [...game.outOrder.reversed];
    for (var p = 0; p < players; p++) {
      if (!order.contains(p)) order.add(p);
    }
    final outIn = <int, int>{};
    var round = 0;
    for (final e in game.events) {
      if (e is LiarsRolled) round = e.round;
      if (e is LiarsOut) outIn[e.player] = round;
    }
    _recapOf = game;
    final study = online ? null : LiarsStudy.learn(studied?.call() ?? _study, game);
    return _recap = GameRecap(
      gameId: 'liars',
      title: 'Liar\'s Dice',
      difficulty: online ? null : difficulty,
      online: online,
      notes: const LiarsNotes(),
      study: study,
      learned: study != null && difficulty == Difficulty.extraHard ? LiarsStudy.words(study) : null,
      players: [
        for (final (i, p) in order.indexed)
          RecapPlayer(
            who: personas[p],
            place: i + 1,
            line: p == w
                ? '${game.counts[p]} ${game.counts[p] == 1 ? 'die' : 'dice'} left'
                : 'Out in round ${outIn[p] ?? game.round}',
            traits: traits[p],
            you: p == 0,
            bot: isBot(p),
          ),
      ],
    );
  }

  /// Online, back at a game already going: straight to where it is (the
  /// finished rounds from the public cups, this one with your cup).
  void _catchUp() {
    final l = link!;
    if (l.moves.isEmpty) return;
    final cups = (l.state['cups'] as List?) ?? const [];
    List<List<int>> real(int round) => [
      for (var q = 0; q < players; q++)
        [for (final d in (cups[round] as List)[l.order![l.pos(q)]] as List) d as int],
    ];
    for (var m = l.next(); m != null; m = l.next()) {
      if (game.needsRoll) {
        if (game.round < cups.length) {
          game.roll(real(game.round));
        } else {
          final mine = _cupFromServer();
          if (mine == null) return;
          game.roll([for (var p = 0; p < players; p++) p == 0 ? mine : List.filled(game.counts[p], 0)]);
        }
      }
      l.cursor++;
      final p = m['p']! as int;
      if (m['kind'] == 'bid') {
        game.raise(p, LiarsBid(m['count']! as int, m['face']! as int));
      } else {
        game.challenge(p, LiarsCall.values.byName(m['kind']! as String));
      }
    }
    if (!game.needsRoll) phase = LiarsPhase.bidding;
  }

  // --- The table moves on ------------------------------------------------------

  /// Online: something new from the referee (a move, your cup).
  void _heard() {
    if (_disposed) return;
    if (_waitingForCup &&
        (_cupFromServer() != null || game.round < ((link!.state['cups'] as List?)?.length ?? 0))) {
      _waitingForCup = false;
      _step();
    } else {
      _notify();
    }
  }

  bool _waitingForCup = false;

  /// Online: your cup for the round about to start, or null until it's in.
  List<int>? _cupFromServer() {
    // Watching: the host's dice stay hidden (blanks until a call).
    if (watching) return List.filled(game.counts[0], 0);
    final mine = link!.party.mine;
    if (mine == null || mine['round'] != game.round + 1) return null;
    return [for (final d in (mine['dice'] as List?) ?? const []) d as int];
  }

  void _step() {
    if (_disposed) return;
    if (game.isOver) return _finish();
    if (game.needsRoll) return _roll();
    final l = link;
    if (l != null) {
      final m = l.next();
      if (m == null) {
        l.waiting = _step;
        if (isYou(game.turn)) _yourTurn();
        _notify();
        return;
      }
      l.cursor++;
      final p = m['p']! as int;
      if (isYou(p)) {
        // Ours, already shown (a reset: replay it).
        if (game.turn == 0) _apply(0, m);
        return _after(150, _step);
      }
      // Bots seem to think (their tempo); people already took their time.
      final think = isBot(p) ? 900 + ((m['tempo'] as int? ?? 50) * 28) : 350;
      _thinking = p;
      _notify();
      _after(think, () {
        _thinking = null;
        _apply(p, m);
      });
      return;
    }
    // Here: a bot's turn, or yours.
    final p = game.turn;
    if (p == 0) {
      _yourTurn();
      _notify();
      return;
    }
    if (_bots[p]!.difficulty == Difficulty.extraHard) {
      _thinking = p;
      _notify();
      return _think(1200 + _rng.nextInt(1500), _bots[p]!.think(game), (move) {
        _thinking = null;
        _apply(p, move.toJson());
      });
    }
    final move = _bots[p]!.decide(game);
    _thinking = p;
    _notify();
    _after(900 + (move.tempo * 2800).round(), () {
      _thinking = null;
      _apply(p, move.toJson());
    });
  }

  /// Who's thinking (a bubble of dots over them).
  int? get thinking => _thinking;
  int? _thinking;

  void _yourTurn() {
    phase = LiarsPhase.bidding;
    Sound.play(Sfx.yourTurn, gain: 0.7);
    _suggest();
  }

  /// Starts the next round: everyone shakes.
  void _roll() {
    final l = link;
    List<List<int>> cups;
    if (l != null) {
      final public = (l.state['cups'] as List?) ?? const [];
      if (game.round < public.length) {
        // A round the table has already finished (this phone's behind):
        // its cups are public now.
        final real = public[game.round] as List;
        cups = [
          for (var q = 0; q < players; q++) [for (final d in real[l.order![l.pos(q)]] as List) d as int],
        ];
      } else {
        final mine = _cupFromServer();
        if (mine == null) {
          _waitingForCup = true;
          return;
        }
        cups = [for (var p = 0; p < players; p++) p == 0 ? mine : List.filled(game.counts[p], 0)];
      }
    } else {
      cups = game.rollFor(_rng);
      _record({'kind': 'roll', 'cups': cups});
    }
    game.roll(cups);
    phase = LiarsPhase.shaking;
    shakes++;
    peeking = false;
    counted = 0;
    verdict = false;
    lostBy = null;
    gainedBy = null;
    speech.clear();
    Sound.play(Sfx.diceCup);
    _notify();
    _after(1400, () {
      Sound.play(Sfx.drop);
      peeking = true;
      phase = LiarsPhase.bidding;
      _notify();
      _after(500, _step);
    });
  }

  /// Plays a move (any seat's, local seat numbers).
  void _apply(int p, Map<String, Object?> m) {
    final kind = m['kind'];
    _record({...m, 'p': p});
    if (kind == 'bid') {
      final b = LiarsBid(m['count']! as int, m['face']! as int);
      game.raise(p, b);
      _say(p, bidWords(b));
      Sound.play(Sfx.chips, gain: 0.6);
      _notify();
      _after(450, _step);
      return;
    }
    // A call: everyone's real dice (online, from the public cups).
    final l = link;
    if (l != null) {
      final cups = (l.state['cups'] as List?) ?? const [];
      final round = game.round - 1;
      if (round < cups.length) {
        final real = cups[round] as List;
        for (var q = 0; q < players; q++) {
          game.dice[q]
            ..clear()
            ..addAll([for (final d in real[l.order![l.pos(q)]] as List) d as int]);
        }
      }
    }
    final call = LiarsCall.values.byName(kind! as String);
    _say(p, call == LiarsCall.liar ? 'Liar!' : 'Spot on!');
    Sound.play(Sfx.tension);
    final r = game.challenge(p, call);
    if (!online) _reads.saw(r);
    _revealing(r);
  }

  /// The cups come up; the dice that count light up one at a time; then the
  /// verdict, and a die goes.
  void _revealing(LiarsReveal r) {
    phase = LiarsPhase.reveal;
    peeking = true;
    counted = 0;
    verdict = false;
    _notify();
    final total = r.found;
    void tick() {
      if (counted < total) {
        counted++;
        Sound.play(Sfx.place, gain: 0.5);
        _notify();
        _after(counted < 4 ? 320 : 220, tick);
        return;
      }
      verdict = true;
      lostBy = r.loser;
      gainedBy = r.gainer;
      if (isYou(r.loser ?? -1)) {
        Sound.play(Sfx.loseSmall);
      } else if (isYou(r.gainer ?? -1) || (r.loser != null && (isYou(r.caller) || isYou(r.bidder)))) {
        Sound.play(Sfx.winSmall);
      } else {
        Sound.play(Sfx.clash);
      }
      _react(r);
      _notify();
      _after(2600, _step);
    }

    _after(1100, tick);
  }

  void _react(LiarsReveal r) {
    String pick(List<String> lines) => lines[_rng.nextInt(lines.length)];
    final loser = r.loser;
    if (loser != null && isBot(loser) && _rng.nextDouble() < 0.7) {
      _say(
        loser,
        game.counts[loser] == 0
            ? game.isOver && game.counts[game.winner!] == 1
                  ? 'Beaten by one die.'
                  : pick(['I\'m out!', 'Well played.', 'Next time…'])
            : r.call == LiarsCall.liar && r.bidder == loser
            ? pick(['Caught.', 'Worth a try!', 'Hmph.'])
            : pick(['How?!', 'No way!', 'Unbelievable.']),
      );
    }
    final winner = loser == r.caller ? r.bidder : r.caller;
    if (r.gainer != null && isBot(r.gainer!)) {
      _say(r.gainer!, pick(['Spot on!', 'Called it exactly.', 'Read you like a book.']));
    } else if (loser != null && winner != loser && isBot(winner) && _rng.nextDouble() < 0.5) {
      final over = r.bid.count - r.found;
      _say(
        winner,
        pick(
          // A bid nowhere near, or one that stood to the very die.
          over >= 3
              ? const ['Not even close.', 'Where did you see those?']
              : over == 0
              ? const ['To the die.', 'Counted it myself.']
              : const ['Told you.', 'Ha!', 'Never doubt me.'],
        ),
      );
    }
  }

  void _finish() {
    phase = LiarsPhase.over;
    Sound.play(isYou(game.winner!) || watching ? Sfx.winBig : Sfx.loseBig);
    _notify();
  }

  // --- Your turn -----------------------------------------------------------------

  /// The bid to start from: the lowest that beats the standing one, on your
  /// most common face.
  void _suggest() {
    var best = rulesNow.lowFace, most = -1;
    for (var f = rulesNow.lowFace; f <= 6; f++) {
      final n = game.mine(0, f);
      if (n > most) {
        most = n;
        best = f;
      }
    }
    final low = game.lowest(best) ?? _anyLowest();
    if (low != null) {
      pickCount = low.count;
      pickFace = low.face;
    }
  }

  LiarsBid? _anyLowest() {
    for (var f = rulesNow.lowFace; f <= 6; f++) {
      final b = game.lowest(f);
      if (b != null) return b;
    }
    return null;
  }

  LiarsBid get picked => LiarsBid(pickCount, pickFace);
  bool get pickOk => game.beats(picked);

  void setFace(int f) {
    pickFace = f;
    // Keep the count legal: up to the lowest on this face.
    final low = game.lowest(f);
    if (low != null && pickCount < low.count) pickCount = low.count;
    _notify();
  }

  void setCount(int n) {
    pickCount = n.clamp(1, game.totalDice);
    _notify();
  }

  bool canFace(int f) => game.lowest(f) != null;

  void bid() {
    if (!yourTurn || !pickOk) return;
    _mine({'kind': 'bid', 'count': pickCount, 'face': pickFace});
  }

  bool get canCall => yourTurn && game.canCall;
  bool get canSpotOn => canCall && rulesNow.spotOn;

  void callLiar() {
    if (canCall) _mine({'kind': 'liar'});
  }

  void callSpotOn() {
    if (canSpotOn) _mine({'kind': 'spotOn'});
  }

  void _mine(Map<String, Object?> m) {
    final l = link;
    if (l == null) {
      _apply(0, m);
      return;
    }
    if (m['kind'] == 'bid') {
      // Shown now; the referee agrees in a moment.
      l.send(m);
      _apply(0, m);
    } else {
      // A call needs the cups from the referee: wait for it to come back.
      _sent = true;
      _notify();
      unawaited(
        l.party.move(m).then((e) {
          _sent = false;
          if (e != null && !_disposed) l.onReset?.call();
        }),
      );
    }
  }

  void togglePeek() {
    if (phase != LiarsPhase.bidding || watching) return;
    peeking = !peeking;
    _notify();
  }

  /// How likely the standing bid is, from your cup (a hint for you).
  double? get odds {
    final b = game.bid;
    if (b == null || !game.isIn(0) || watching) return null;
    return game.oddsFor(0, b);
  }

  /// How likely your picked bid is.
  double get pickOdds => game.oddsFor(0, picked);

  // --- Words ---------------------------------------------------------------------------

  String _name(int p) => isYou(p) ? 'You' : personas[p].name;

  String commentary() {
    final g = game;
    switch (phase) {
      case LiarsPhase.over:
        return isYou(g.winner!)
            ? 'Last cup standing: you win!'
            : '${_name(g.winner!)} wins: the last with dice.';
      case LiarsPhase.shaking:
        return g.round <= 1 ? 'Everyone shakes their cup…' : 'Round ${g.round}: shake!';
      case LiarsPhase.reveal:
        final r = g.reveal;
        if (r == null) return '';
        final you = isYou(r.caller);
        final call = r.call == LiarsCall.liar
            ? '${you ? 'call' : 'calls'} ${_name(r.bidder)} a liar'
            : '${you ? 'say' : 'says'} spot on';
        if (!verdict) {
          return '${_name(r.caller)} $call: counting ${faceNames[r.bid.face]}… $counted';
        }
        final there = 'There ${r.found == 1 ? 'was' : 'were'} ${r.found}';
        if (r.gainer != null) {
          return '$there: spot on! ${_name(r.gainer!)} ${isYou(r.gainer!) ? 'win' : 'wins'} a die back.';
        }
        if (r.loser == null) return '$there: spot on!';
        final out = g.counts[r.loser!] == 0;
        return '$there. ${_name(r.loser!)} ${isYou(r.loser!) ? 'lose' : 'loses'} a die${out ? ' and ${isYou(r.loser!) ? 'are' : 'is'} out' : ''}.';
      case LiarsPhase.bidding:
        if (!watching && !g.isIn(0)) return 'You\'re out: watching ${_name(g.turn)}…';
        final b = g.bid;
        if (_sent) return 'Calling…';
        if (yourTurn) {
          if (b == null) return 'You start: bid on what you think is under all the cups.';
          return '${_name(g.bidder!)} bid ${bidWords(b)}. Raise it, or call Liar!';
        }
        final t = _thinking ?? g.turn;
        return b == null
            ? '${_name(t)} starts…'
            : '${bidWords(b)} from ${_name(g.bidder!)}. ${_name(t)} to go…';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    link?.party.removeListener(_heard);
    super.dispose();
  }
}

const faceNames = ['', 'ones', 'twos', 'threes', 'fours', 'fives', 'sixes'];

/// "Three 5s", "One 2".
String bidWords(LiarsBid b) {
  const words = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten'];
  final n = b.count < words.length ? words[b.count] : '${b.count}';
  return '$n ${b.face}${b.count == 1 ? '' : 's'}';
}
