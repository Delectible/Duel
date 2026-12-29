import 'dart:async';
import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/thought.dart';
import 'package:duel_engine/hearts/hearts.dart';
import 'package:duel_engine/hearts/hearts_bot.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/away.dart';
import '../../../core/session/think_ahead.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/banter.dart';
import '../../../core/table/table_bits.dart' show readMs;
import '../../../core/web/desktop.dart';
import '../hearts_banter.dart';
import '../hearts_notes.dart';

enum HeartsStage {
  /// Cards going out.
  dealing,

  /// Everyone picks three cards to pass, at once.
  passing,

  /// The passed cards are changing hands (yours are shown a moment).
  swapping,
  playing,

  /// A trick just ended: it stays on the table a moment, then goes to
  /// whoever took it.
  trickDone,

  /// Scores are up; waiting for Next hand.
  handOver,
  over,
}

/// Runs a game of Hearts against two or three bots, or the party's, for
/// the table screen. Seat 0 is you.
class HeartsController extends ChangeNotifier implements Resumable {
  /// Where the keyboard is in your hand (← →).
  final focus = HandFocus();

  HeartsController({
    required int bots,
    required this.difficulty,
    this.target = 50,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    this.link,
    Map<String, Object?>? saved,
  }) : _rng = rng ?? Random(),
       assert(bots == 2 || bots == 3) {
    final link = this.link;
    if (link != null) {
      personas = link.personas(you);
      _bots = List.filled(link.n, null);
      link.party.addListener(_onServer);
      _startOnline(link);
      return;
    }
    personas = saved == null ? [you, ...Persona.bots(bots, _rng)] : personasFromJson(saved['personas'], you);
    _bots = [
      for (var p = 0; p < personas.length; p++) p == 0 ? null : HeartsBot(difficulty: difficulty, rng: _rng),
    ];
    _start(saved);
  }

  /// The deal's seed, the first dealer and every move so far (bot games):
  /// enough to deal the same hands again and replay them.
  int _seed = 0, _dealer = 0;
  final List<Map<String, Object?>> _moves = [];

  void _record(Map<String, Object?> m) {
    if (link == null) _moves.add(m);
  }

  @override
  int get saveMark => Object.hash(round, _moves.length);

  @override
  Map<String, Object?>? snapshot() => link != null || game.isOver
      ? null
      : {
          'seed': _seed,
          'dealer': _dealer,
          'personas': personasToJson(personas),
          'moves': [..._moves],
        };

  /// Online: the party's game (the others' moves come from the server).
  final OnlineLink? link;

  /// Watching the party's game (not seated): every seat plays from the
  /// log, seat 0 (the host's) included, its hand face down.
  bool get watching => link?.watching ?? false;

  /// Seat [p] is you (never, watching).
  bool isYou(int p) => p == 0 && !watching;

  GameRecap? _recap;
  Hearts? _recapOf;

  /// The finished game for the end card: places by score, the lowest
  /// first (made once per game, so it's written down once).
  GameRecap? get recap {
    if (!game.isOver) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = heartsTraits(game);
    final place = placesFrom(game.scores, lowWins: true);
    _recapOf = game;
    return _recap = GameRecap(
      gameId: 'hearts',
      title: 'Hearts',
      difficulty: link == null ? difficulty : null,
      online: link != null,
      drawn: game.winners!.length > 1,
      notes: const HeartsNotes(),
      players: [
        for (final p in [for (var p = 0; p < players; p++) p]..sort((a, b) => place[a].compareTo(place[b])))
          RecapPlayer(
            who: personas[p],
            place: place[p],
            line: '${game.scores[p]} pts',
            traits: traits[p],
            you: isYou(p),
            bot: link == null ? p != 0 : link!.isBot(p),
            level: link?.levelOf(p),
          ),
      ],
    );
  }

  void _startOnline(OnlineLink link) {
    link.waitingFor = () => waitingNames;
    final t = link.options['target'];
    game = Hearts(
      players: link.n,
      target: t is int ? t.clamp(1, 500) : 50,
      rng: link.rng,
      dealer: link.localDealer,
      veil: link.newVeil(),
    );
    // Coming back to it: everything so far, at once (the server deals the
    // next hand as soon as one ends).
    while (link.next() != null) {
      if (game.phase == HeartsPhase.handOver) {
        if (!link.holds(game.tricks)) break; // its cards are on their way
        game.nextHand();
      }
      // (Asked again: the new hand has used up cards that had come.)
      final m = link.next();
      if (m == null) break;
      link.took(m);
      _apply(m);
    }
    _newHand();
  }

  /// A move from the log (yours or the server's).
  void _apply(Map<String, Object?> m) {
    if (m['kind'] == 'swap') return game.swap(_cardsIn(m));
    game.play(m['p']! as int, PlayingCard.parse('${m['card']}'));
  }

  /// Everyone's passed cards, by seat here (online: yours, as your own
  /// document has them; the others' face down).
  List<List<PlayingCard>> _cardsIn(Map<String, Object?> m) {
    if (game.passBy == 0) return const [];
    final link = this.link;
    if (link == null) return [for (final c in m['cards']! as List) PlayingCard.parseAll('$c')];
    final mine = link.passed.elementAtOrNull(game.handNumber - 1);
    return [
      for (var p = 0; p < players; p++)
        isYou(p) && mine != null ? PlayingCard.parseAll(mine) : List.filled(3, PlayingCard.hidden),
    ];
  }

  final Difficulty difficulty;
  final int target;
  final double pace;
  final Persona you;
  final Random _rng;

  late List<Persona> personas;
  late List<HeartsBot?> _bots;
  late Hearts game;

  HeartsStage stage = HeartsStage.dealing;

  /// Bumped each new game and hand (keys that restart deal animations).
  int round = 0;

  /// The cards you've lifted to pass (three at most).
  final List<PlayingCard> picked = [];

  /// The three you've passed, waiting for the others' (online).
  List<PlayingCard>? sent;

  /// Seats whose three are picked.
  final Set<int> ready = {};

  /// The trick that just ended, shown until it's swept away.
  TrickTaken? lastTrick;

  /// The finished trick is flying to whoever took it.
  var sweeping = false;

  /// What a bot is saying (one at a time, bot games only), gone once read.
  final Map<int, String> speech = {};
  int speechId = 0;
  Banter? _banter;
  Timer? _quiet;

  void _remark(Moment? m) {
    final seat = m?.seat;
    // Counted in tricks taken.
    final line = seat == null ? null : _banter?.word(game.events.whereType<TrickTaken>().length, m!.lines);
    if (line != null) say(seat!, line);
  }

  @visibleForTesting
  void say(int seat, String line) {
    speech
      ..clear()
      ..[seat] = line;
    speechId++;
    _quiet?.cancel();
    _quiet = GameTimer(Duration(milliseconds: (readMs(line) * pace).round()), () {
      if (_disposed) return;
      _hush();
      _notify();
    });
    _notify();
  }

  void _hush() {
    _quiet?.cancel();
    speech.clear();
  }

  Timer? _timer;
  var _disposed = false;

  int get players => game.players;

  bool get yourPick => stage == HeartsStage.passing && !watching && sent == null;
  bool get yourPlay => stage == HeartsStage.playing && isYou(game.turn);

  List<PlayingCard> get yourPlayable => yourPlay ? game.legal(0) : const [];

  void _start([Map<String, Object?>? saved]) {
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    _dealer = saved?['dealer'] as int? ?? _rng.nextInt(personas.length);
    game = Hearts(players: personas.length, target: target, rng: Random(_seed), dealer: _dealer);
    _banter = Banter(Random(_seed ^ 73), gap: 5);
    _hush();
    _moves.clear();
    // Picked up again: everything so far, at once (each hand dealt as the
    // last one ends).
    for (final m in saved == null ? const <Map<String, Object?>>[] : movesOf(saved)) {
      if (game.phase == HeartsPhase.handOver) game.nextHand();
      _apply(m);
      _moves.add(m);
    }
    if (_moves.isEmpty) return _newHand();
    // On from where it was (the table settles a moment first).
    round++;
    _clearPass();
    stage = HeartsStage.dealing;
    _after(300, _step);
  }

  void _clearPass() {
    picked.clear();
    sent = null;
    ready.clear();
  }

  void _newHand() {
    round++;
    lastTrick = null;
    sweeping = false;
    _clearPass();
    stage = HeartsStage.dealing;
    Sound.deal(game.tricks, gapMs: dealGap);
    _notify();
    _after(game.tricks * dealGap + 350, _step);
  }

  /// Between two cards landing in your hand (ms).
  static const dealGap = 45;

  void playAgain() {
    _timer?.cancel();
    _start();
  }

  void nextHand() {
    if (stage != HeartsStage.handOver) return;
    _timer?.cancel();
    _countedDown();
    // (Online, your next cards normally came as this hand ended.)
    if (link case final link? when !link.holds(game.tricks)) {
      return link.until(() => link.holds(game.tricks), nextHand);
    }
    game.nextHand();
    _newHand();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    if (stage == HeartsStage.trickDone) return AutoSkip.ms(ms, keep: 0.5);
    return stage == HeartsStage.playing && !yourPlay ? AutoSkip.ms(ms) : ms;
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

  /// Online: seconds until the next hand comes up by itself (it's dealt
  /// already, and nobody plays until everyone has passed).
  int? nextIn;
  Timer? _counting;
  static const scoresFor = 15;

  void _countDown() {
    if (_counting != null) return;
    nextIn = scoresFor;
    _counting = awakeTimer(const Duration(seconds: 1), (_) {
      nextIn = nextIn! - 1;
      if (nextIn! <= 0) return nextHand();
      _notify();
    });
  }

  void _countedDown() {
    _counting?.cancel();
    _counting = null;
    nextIn = null;
  }

  /// Between hands online: who the table waits for meanwhile (the next
  /// hand's passing is open already), by name.
  String get scoresNote {
    final link = this.link!, m = link.party.match, turn = m?['turn'];
    if (m?['status'] != 'live' || turn is! int) return 'The next hand comes up by itself.';
    // No passing next, or everyone has: it's down to whoever is to play.
    if (link.next() != null) {
      return turn == link.party.seat
          ? 'The table is waiting for your card.'
          : '${link.party.nameAt(turn)} is up in the next hand.';
    }
    final done = {for (final p in (link.state['ready'] as List?) ?? const []) link.local(p as int)};
    if (done.contains(0)) return 'The next hand comes up by itself.';
    final others = [
      for (var p = 1; p < players; p++)
        if (link.person(p) && !done.contains(p)) personas[p].name,
    ];
    return others.isEmpty
        ? 'The table is waiting for you to pass.'
        : 'Everyone passes three next. Waiting for you and ${_and(others)}.';
  }

  void _step() {
    final g = game;
    switch (g.phase) {
      case HeartsPhase.gameOver:
        if (stage != HeartsStage.over) {
          final won = watching || g.winners!.contains(0);
          Sound.play(won ? (g.winners!.length == 1 ? Sfx.winBig : Sfx.winMedium) : Sfx.loseBig);
        }
        stage = HeartsStage.over;
        _notify();
      case HeartsPhase.handOver:
        if (stage != HeartsStage.handOver) _handSound();
        stage = HeartsStage.handOver;
        _notify();
        // Watching: nobody to tap Next hand; the scores stay up a while.
        if (watching) _after(5000, nextHand);
        if (link != null && !watching) _countDown();
      case HeartsPhase.pass:
        _passStep();
      case HeartsPhase.play:
        stage = HeartsStage.playing;
        _notify();
        final p = g.turn;
        if (link case final link?) {
          final m = link.next();
          if (m == null) {
            // (On your turn too: out of time, one is played for you.)
            link.waiting = _step;
            return;
          }
          return _after(isYou(p) ? 0 : 700, () {
            link.took(m);
            _played(p, PlayingCard.parse('${m['card']}'));
          });
        }
        final bot = _bots[p];
        if (bot == null) return;
        _think(650 + _rng.nextInt(450), bot.thought(g, p), (card) => _played(p, card));
    }
  }

  // --- Passing -----------------------------------------------------------------

  void _passStep() {
    final g = game, link = this.link;
    if (link != null) {
      final m = link.next();
      if (m != null) {
        ready.addAll([for (var p = 0; p < players; p++) p]);
        link.took(m);
        return _swap(_cardsIn(m));
      }
      stage = HeartsStage.passing;
      link.waiting = _step;
      _readServer();
      return _notify();
    }
    if (g.passBy == 0) return _swap(const []);
    stage = HeartsStage.passing;
    // The bots know theirs before you've sorted yours.
    ready.addAll([for (var p = 1; p < players; p++) p]);
    _notify();
  }

  /// Online: whose cards are in (and yours, if you'd picked them before
  /// this table was made).
  void _readServer() {
    final link = this.link!;
    if (!link.caughtUp) return;
    ready.addAll([for (final p in (link.state['ready'] as List?) ?? const []) link.local(p as int)]);
    final mine = link.passed.elementAtOrNull(game.handNumber - 1);
    if (!watching && ready.contains(0) && sent == null && mine != null && mine.isNotEmpty) {
      sent = PlayingCard.parseAll(mine);
      picked.clear();
    }
  }

  void _onServer() {
    if (_disposed) return;
    if (stage == HeartsStage.handOver) return _notify(); // (the scores name who's awaited)
    if (stage != HeartsStage.passing) return;
    final had = ready.length;
    _readServer();
    if (ready.length != had) Sound.play(Sfx.deal);
    _notify();
  }

  /// Lifts [card] to pass, or puts it back.
  void toggle(PlayingCard card) {
    if (!yourPick || !game.hands[0].contains(card)) return;
    if (!picked.remove(card) && picked.length < 3) picked.add(card);
    _notify();
  }

  bool get canPass => yourPick && picked.length == 3;

  /// Passes the three you've lifted.
  void pass() {
    if (!canPass) return;
    final cards = [...picked];
    ready.add(0);
    Sound.play(Sfx.place);
    if (link case final link?) {
      sent = cards;
      picked.clear();
      // (It comes back in the log, with everyone's.)
      link.ask({
        'kind': 'pass',
        'cards': [for (final c in cards) '$c'],
        'hand': game.handNumber,
      });
      return _notify();
    }
    final others = [for (var p = 1; p < players; p++) _bots[p]!.passThought(game, p)];
    if (difficulty != Difficulty.extraHard) return _swap([cards, for (final t in others) t.finish()]);
    sent = cards;
    _notify();
    _think(300, Together(others), (rest) => _swap([cards, ...rest]));
  }

  void _swap(List<List<PlayingCard>> cards) {
    game.swap(cards);
    _record({
      'kind': 'swap',
      if (cards.isNotEmpty) 'cards': [for (final c in cards) c.join(' ')],
    });
    picked.clear();
    sent = null;
    if (cards.isEmpty) return _step();
    stage = HeartsStage.swapping;
    Sound.play(Sfx.shuffle, gain: 0.7);
    _notify();
    // Long enough to see what you've been given.
    _after(watching ? 1200 : 2600, _step);
  }

  /// Still to pick, by name; a bot's (or a stand-in's) comes by itself.
  List<int> get stillPicking {
    final left = [
      for (var p = 0; p < players; p++)
        if (!isYou(p) && !ready.contains(p)) p,
    ];
    final people = [
      for (final p in left)
        if (link?.person(p) ?? false) p,
    ];
    return people.isEmpty ? left : people;
  }

  /// The people the table waits for now, by name (none: you, or a bot).
  List<String> get waitingNames => [
    if (stage == HeartsStage.passing && !yourPick)
      for (final p in stillPicking)
        if (link?.person(p) ?? false) personas[p].name,
    if (stage == HeartsStage.playing && !isYou(game.turn) && (link?.person(game.turn) ?? false))
      personas[game.turn].name,
  ];

  // --- Play --------------------------------------------------------------------

  /// The hand's scores: a small win if nobody took fewer.
  void _handSound() {
    final scored = game.events.whereType<HandScored>().lastOrNull;
    if (scored == null) return;
    final best = scored.points.every((p) => p >= scored.points[0]);
    Sound.play(best ? Sfx.winSmall : Sfx.loseSmall, gain: 0.8);
  }

  void _played(int p, PlayingCard card) {
    game.play(p, card);
    _record({'p': p, 'kind': 'play', 'card': '$card'});
    Sound.play(Sfx.place);
    final last = game.events.lastWhere((e) => e is Played || e is TrickTaken);
    if (last is TrickTaken) {
      Sound.later(Sfx.collect, (1100 * pace).round(), gain: 0.6);
      // Leave the trick up a moment, then sweep it to whoever took it.
      lastTrick = last;
      stage = HeartsStage.trickDone;
      _remark(trickMoment(last, taken: game.taken, tricks: game.tricks));
      _notify();
      _after(1100, () {
        sweeping = true;
        _notify();
        _after(450, () {
          lastTrick = null;
          sweeping = false;
          _step();
        });
      });
      return;
    }
    _notify();
    _after(250, _step);
  }

  void play(PlayingCard card) {
    if (!yourPlayable.contains(card)) return;
    link
      ?..waiting = null
      ..send({'kind': 'play', 'card': '$card'});
    _played(0, card);
  }

  // --- Words -------------------------------------------------------------------

  String name(int p) => isYou(p) ? 'You' : personas[p].name;

  static String _and(List<String> names) =>
      names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

  static String _points(int n) => '$n point${n == 1 ? '' : 's'}';

  /// "left", "right", "across".
  String get passWord => switch (game.passBy) {
    1 => 'left',
    2 when players == 4 => 'across',
    _ => 'right',
  };

  /// One line on what's going on and what you can do.
  String commentary() {
    final g = game;
    switch (stage) {
      case HeartsStage.dealing:
        final then = g.passBy == 0
            ? 'No passing this hand.'
            : watching
            ? 'Then everyone passes three.'
            : 'Then pass three $passWord.';
        return 'Dealing ${g.tricks} cards each. $then';
      case HeartsStage.passing:
        final waiting = _and([for (final p in stillPicking) personas[p].name]);
        final on = waiting.isEmpty ? '' : 'Waiting for $waiting to pick three cards…';
        if (g.passBy == 0) return 'No passing this hand. Seeing who has the 2 of clubs…';
        if (watching) return on.isEmpty ? 'Everyone has picked. Passing $passWord…' : on;
        if (!yourPick) {
          return on.isEmpty ? 'Everyone has picked. Passing $passWord…' : 'Yours are picked. $on';
        }
        final to = personas[g.passTo(0)].name;
        final left = 3 - picked.length;
        if (left == 0) return 'Pass these three $passWord to $to?';
        return picked.isEmpty
            ? 'Pick three cards to pass $passWord to $to. High ones are trouble.'
            : 'Pick $left more to pass $passWord to $to.';
      case HeartsStage.swapping:
        if (watching) return 'Everyone passes three cards $passWord.';
        final got = _and([for (final c in sortBySuit(g.received[0])) cardName(c)]);
        return '${personas[g.passFrom(0)].name} passed you the $got.';
      case HeartsStage.trickDone:
        final t = lastTrick!;
        final who = isYou(t.player) ? 'You take' : '${name(t.player)} takes';
        final broke = _broke(t) ? ' Hearts are broken!' : '';
        if (t.cards.any((c) => c.$2 == Hearts.queen)) return '$who the Queen: ${_points(t.points)}.$broke';
        return '$who the trick${t.points == 0 ? ', no points' : ' and ${_points(t.points)}'}.$broke';
      case HeartsStage.playing:
        if (yourPlay) return _yourPlayLine();
        if (g.tricksPlayed == 0 && g.trick.isEmpty) return '${name(g.turn)} has the 2 of clubs, and leads…';
        return '${name(g.turn)} is thinking…';
      case HeartsStage.handOver:
        return 'Hand over: here are the scores.';
      case HeartsStage.over:
        final w = g.winners!, low = g.scores[w.first];
        if (w.length > 1) return 'A tie: ${_and([for (final p in w) name(p)])} on ${_points(low)}.';
        return isYou(w.single)
            ? 'You win with ${_points(low)}!'
            : '${name(w.single)} wins with ${_points(low)}.';
    }
  }

  /// The first heart of the hand was in this trick.
  bool _broke(TrickTaken t) =>
      t.cards.any((c) => c.$2.suit == Suit.hearts) &&
      identical(
        t,
        game.handEvents
            .whereType<TrickTaken>()
            .where((e) => e.cards.any((c) => c.$2.suit == Suit.hearts))
            .first,
      );

  String _yourPlayLine() {
    final g = game;
    final led = g.ledSuit;
    if (led == null) {
      if (g.tricksPlayed == 0) return 'You have the 2 of clubs: lead it.';
      return g.heartsBroken || g.hands[0].every((c) => c.suit == Suit.hearts)
          ? 'Your lead: play any card.'
          : "Your lead: any card but a heart (they're not broken yet).";
    }
    if (g.hands[0].any((c) => c.suit == led)) {
      final points = g.trick.fold(0, (sum, x) => sum + Hearts.worth(x.$2));
      final (p, best) = g.winning!;
      return 'Follow ${suitName(led)}. ${personas[p].name} is winning it with the ${rankWord(best.rank)}'
          '${points == 0 ? '' : ', ${_points(points)} in it'}.';
    }
    return g.tricksPlayed == 0
        ? 'No clubs: play anything but points, this once.'
        : 'No ${suitName(led)}: throw away anything, points too.';
  }

  @override
  void dispose() {
    _disposed = true;
    _counting?.cancel();
    link?.party.removeListener(_onServer);
    _timer?.cancel();
    _quiet?.cancel();
    super.dispose();
  }
}
