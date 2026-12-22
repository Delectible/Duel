import 'dart:async';
import '../../../core/session/away.dart';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/spades/spades.dart';
import 'package:duel_engine/spades/spades_bot.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../../../core/web/desktop.dart';
import '../../../core/table/banter.dart';
import '../../../core/table/table_bits.dart' show readMs;
import '../spades_banter.dart';
import '../spades_notes.dart';

enum SpadesStage {
  /// Cards going out (four players).
  dealing,

  /// Two-handed: drawing your 13.
  drawing,
  bidding,
  playing,

  /// A trick just ended: it stays on the table a moment, then goes to the
  /// winner.
  trickDone,

  /// Scores are up; waiting for Next hand.
  handOver,
  over,
}

/// Runs a game of Spades against bots for the table screen. Seat 0 is you;
/// with four players seat 2 is your partner.
class SpadesController extends ChangeNotifier implements Resumable {
  /// Where the keyboard is in your hand (← →).
  final focus = HandFocus();

  SpadesController({
    required int bots,
    required this.difficulty,
    this.target = 250,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    this.link,
    Map<String, Object?>? saved,
  }) : _rng = rng ?? Random(),
       assert(bots == 1 || bots == 3) {
    final link = this.link;
    if (link != null) {
      personas = link.personas(you);
      _bots = List.filled(link.n, null);
      _startOnline(link);
      return;
    }
    personas = saved == null ? [you, ...Persona.bots(bots, _rng)] : personasFromJson(saved['personas'], you);
    _bots = [
      for (var p = 0; p < personas.length; p++) p == 0 ? null : SpadesBot(difficulty: difficulty, rng: _rng),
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
  Spades? _recapOf;

  /// The finished game for the end card: the winning side first (partners
  /// share a place), how everyone bid and played (made once per game, so
  /// it's written down once).
  GameRecap? get recap {
    if (!game.isOver) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = spadesTraits(game);
    // Two sides: the winners (partners together) and the rest.
    final place = [for (var p = 0; p < players; p++) game.team(p) == game.winner ? 1 : 2];
    _recapOf = game;
    return _recap = GameRecap(
      gameId: 'spades',
      title: 'Spades',
      difficulty: link == null ? difficulty : null,
      online: link != null,
      notes: const SpadesNotes(),
      players: [
        for (final p in [for (var p = 0; p < players; p++) p]..sort((a, b) => place[a].compareTo(place[b])))
          RecapPlayer(
            who: personas[p],
            place: place[p],
            line: '${game.scores[game.team(p)]} pts',
            traits: traits[p],
            you: isYou(p),
            bot: link == null ? p != 0 : link!.isBot(p),
          ),
      ],
    );
  }

  /// Online: partners came down to a coin toss.
  bool get tossed => link?.state['tossed'] == true;

  void _startOnline(OnlineLink link) {
    final t = link.options['target'];
    game = Spades(
      players: link.n,
      target: t is int ? t : 250,
      rng: link.rng,
      dealer: link.localDealer,
      veil: link.newVeil(),
    );
    // Coming back to it: everything so far, at once (the server deals the
    // next hand as soon as one ends).
    for (var m = link.next(); m != null; m = link.next()) {
      if (game.phase == SpadesPhase.handOver) {
        if (!link.holds(_perDeal)) break; // its cards are on their way
        game.nextHand();
      }
      link.took(m);
      _apply(m);
    }
    _newHand();
  }

  /// Cards each player is dealt with a new hand (two-handed: none, they're
  /// drawn).
  int get _perDeal => teams ? 13 : 0;

  /// A move from the server's log.
  void _apply(Map<String, Object?> m) {
    final p = m['p']! as int;
    switch (m['kind']) {
      case 'draw':
        game.draw(p, keep: m['keep'] == true);
      case 'bid':
        game.bid(p, m['tricks']! as int);
      case 'play':
        game.play(p, PlayingCard.parse('${m['card']}'));
    }
  }

  /// Online: plays the server's next move for whoever is to go (you too,
  /// if it played for you). True if it's handling the turn.
  bool _online(int p) {
    final link = this.link;
    if (link == null) return false;
    final m = link.next();
    if (m == null) {
      if (!isYou(p)) link.waiting = _step;
      return true;
    }
    _after(isYou(p) ? 0 : 700, () {
      link.took(m);
      if (m['kind'] == 'play') {
        _played(p, PlayingCard.parse('${m['card']}'));
      } else {
        _apply(m);
        passing = false;
        if (m['kind'] == 'draw' && isYou(p)) justTook = game.hands[0].last;
        _step();
      }
    });
    return true;
  }

  final Difficulty difficulty;
  final int target;
  final double pace;
  final Persona you;
  final Random _rng;

  late List<Persona> personas;
  late List<SpadesBot?> _bots;
  late Spades game;

  SpadesStage stage = SpadesStage.dealing;

  /// Bumped each new game and hand (keys that restart deal animations).
  int round = 0;

  /// The trick that just ended, shown until it's swept away.
  TrickWon? lastTrick;

  /// The finished trick is flying to its winner.
  var sweeping = false;

  /// Your bid in the picker (starts at a suggestion).
  int yourBid = 1;

  /// Two-handed: the card you got on your last draw.
  PlayingCard? justTook;

  /// What a bot is saying (one at a time, bot games only), gone once read.
  final Map<int, String> speech = {};
  int speechId = 0;
  Banter? _banter;
  Timer? _quiet;

  void _remark(Moment? m) {
    final seat = m?.seat;
    // Counted in tricks taken.
    final line = seat == null ? null : _banter?.word(game.events.whereType<TrickWon>().length, m!.lines);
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
  bool get teams => players == 4;

  bool get yourTurn => isYou(game.turn) && !game.isOver;
  bool get yourDraw =>
      stage == SpadesStage.drawing && yourTurn && !passing && !(game.offered?.isHidden ?? true);

  /// Online: you've passed on the card you saw, and the next one is on its
  /// way (only the referee knows it).
  bool passing = false;
  bool get yourBidTurn => stage == SpadesStage.bidding && yourTurn;
  bool get yourPlay => stage == SpadesStage.playing && yourTurn;

  List<PlayingCard> get yourPlayable => yourPlay ? game.legal(0) : const [];

  /// What your cards look like they'd win.
  int get suggestedBid => SpadesBot.suggest(game.hands[0], game.players);

  void _start([Map<String, Object?>? saved]) {
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    _dealer = saved?['dealer'] as int? ?? _rng.nextInt(personas.length);
    game = Spades(players: personas.length, target: target, rng: Random(_seed), dealer: _dealer);
    _banter = Banter(Random(_seed ^ 73), gap: 4);
    _hush();
    _moves.clear();
    // Picked up again: everything so far, at once (each hand dealt as the
    // last one ends).
    for (final m in saved == null ? const <Map<String, Object?>>[] : movesOf(saved)) {
      if (game.phase == SpadesPhase.handOver) game.nextHand();
      _apply(m);
      _moves.add(m);
    }
    if (_moves.isEmpty) return _newHand();
    // On from where it was (the table settles a moment first).
    round++;
    stage = SpadesStage.dealing;
    _after(300, _step);
  }

  void _newHand() {
    round++;
    lastTrick = null;
    sweeping = false;
    justTook = null;
    stage = teams ? SpadesStage.dealing : SpadesStage.drawing;
    if (teams) {
      Sound.deal(13, gapMs: 90);
    } else {
      Sound.play(Sfx.shuffle);
    }
    _notify();
    _after(teams ? 1600 : 500, _step);
  }

  void playAgain() {
    _timer?.cancel();
    _start();
  }

  void nextHand() {
    if (stage != SpadesStage.handOver) return;
    // (Online, your next cards normally came as this hand ended.)
    if (link case final link? when !link.holds(_perDeal)) {
      return link.until(() => link.holds(_perDeal), nextHand);
    }
    game.nextHand();
    _remark(handMoment([...game.events.whereType<HandScored>()], four: teams));
    _newHand();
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

  void _step() {
    final g = game;
    switch (g.phase) {
      case SpadesPhase.gameOver:
        if (stage != SpadesStage.over) {
          Sound.play(watching || g.winner == g.team(0) ? Sfx.winBig : Sfx.loseBig);
        }
        stage = SpadesStage.over;
        _notify();
      case SpadesPhase.handOver:
        if (stage != SpadesStage.handOver) _handSound();
        stage = SpadesStage.handOver;
        _notify();
        // Watching: nobody to tap Next hand; the scores stay up a while.
        if (watching) _after(5000, nextHand);
      case SpadesPhase.draw:
        stage = SpadesStage.drawing;
        _notify();
        final p = g.turn;
        final link = this.link;
        if (link?.veil != null && isYou(p) && link!.next() == null) {
          // The card you're offered comes in your own document.
          link.until(() => link.offer != null, () {
            if (g.turn != p || g.phase != SpadesPhase.draw) return;
            g.offer(link.offer!);
            _notify();
          });
        }
        if (_online(p)) return;
        final bot = _bots[p];
        if (bot == null) return;
        _after(380, () {
          final keep = bot.keep(g, p, g.offered!);
          g.draw(p, keep: keep);
          _record({'p': p, 'kind': 'draw', 'keep': keep});
          _step();
        });
      case SpadesPhase.bid:
        stage = SpadesStage.bidding;
        if (g.turn == 0) yourBid = suggestedBid;
        _notify();
        final p = g.turn;
        if (_online(p)) return;
        final bot = _bots[p];
        if (bot == null) return;
        _after(800 + _rng.nextInt(500), () {
          final tricks = bot.bid(g, p);
          g.bid(p, tricks);
          _record({'p': p, 'kind': 'bid', 'tricks': tricks});
          _step();
        });
      case SpadesPhase.play:
        stage = SpadesStage.playing;
        _notify();
        final p = g.turn;
        if (_online(p)) return;
        final bot = _bots[p];
        if (bot == null) return;
        _after(650 + _rng.nextInt(450), () => _played(p, bot.play(g, p)));
    }
  }

  /// The hand's scores: a small win if your side did best.
  void _handSound() {
    final scored = game.events.whereType<HandScored>().lastOrNull;
    if (scored == null) return;
    final mine = scored.results.firstWhere((r) => r.team == game.team(0)).total;
    final best = scored.results.every((r) => r.total <= mine);
    Sound.play(best ? Sfx.winSmall : Sfx.loseSmall, gain: 0.8);
  }

  void _played(int p, PlayingCard card) {
    game.play(p, card);
    _record({'p': p, 'kind': 'play', 'card': '$card'});
    Sound.play(Sfx.place);
    final last = game.events.lastWhere((e) => e is Played || e is TrickWon);
    if (last is TrickWon) {
      Sound.later(Sfx.collect, (1100 * pace).round(), gain: 0.6);
      // Leave the trick up a moment, then sweep it to the winner.
      lastTrick = last;
      stage = SpadesStage.trickDone;
      _remark(trickMoment(last, bids: game.bids, tricks: game.tricksWon));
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

  // --- You -------------------------------------------------------------------

  /// Two-handed draw: keep the card on top, or pass and take the next.
  void draw({required bool keep}) {
    if (!yourDraw) return;
    final link = this.link;
    if (link?.veil != null && !keep) {
      passing = true;
      justTook = null;
      link!
        ..waiting = _step
        ..ask({'kind': 'draw', 'keep': false});
      _notify();
      return;
    }
    justTook = game.draw(0, keep: keep);
    link?.send({'kind': 'draw', 'keep': keep});
    _record({'p': 0, 'kind': 'draw', 'keep': keep});
    _step();
  }

  void setBid(int n) {
    if (!yourBidTurn) return;
    yourBid = n.clamp(0, 13);
    _notify();
  }

  void bid() {
    if (!yourBidTurn) return;
    game.bid(0, yourBid);
    link?.send({'kind': 'bid', 'tricks': yourBid});
    _record({'p': 0, 'kind': 'bid', 'tricks': yourBid});
    _step();
  }

  void play(PlayingCard card) {
    if (!yourPlayable.contains(card)) return;
    link?.send({'kind': 'play', 'card': '$card'});
    _played(0, card);
  }

  // --- Words -------------------------------------------------------------------

  String name(int p) => isYou(p) ? 'You' : personas[p].name;

  String teamName(int t) {
    if (!teams) return name(t);
    return t == 0 ? '${name(0)} & ${personas[2].name}' : '${personas[1].name} & ${personas[3].name}';
  }

  String bidWord(int b) => b == 0 ? 'Nil' : '$b';

  /// One line on what's going on and what you can do.
  String commentary() {
    final g = game;
    switch (stage) {
      case SpadesStage.dealing:
        if (watching) {
          return 'Dealing 13 cards each. ${teamName(0)} play ${teamName(1)}, partners sitting opposite.';
        }
        return 'Dealing 13 cards each. ${personas[2].name} is your partner, sitting opposite.';
      case SpadesStage.drawing:
        final have = g.hands[0].length;
        final took = justTook;
        final start = took == null ? '' : 'You took ${cardName(took)}. ';
        if (yourDraw) {
          return '$start${have == 0 ? 'Draw your 13 cards: k' : 'You have $have of 13. K'}eep '
              '${cardName(g.offered!)}, or pass and take the next card instead.';
        }
        if (passing) return 'You pass on ${cardName(g.offered!)}: taking the next card…';
        if (yourTurn) return '${start}Your next card is on its way…';
        if (watching) return '${name(g.turn)} is drawing…';
        return '$start${name(g.turn)} is drawing… (you have $have of 13)';
      case SpadesStage.bidding:
        final said = [
          for (var p = 0; p < players; p++)
            if (!isYou(p) && g.bids[p] != null) '${name(p)} ${bidWord(g.bids[p]!)}',
        ];
        final sofar = said.isEmpty ? '' : 'Bids: ${said.join(', ')}. ';
        if (yourBidTurn) {
          return '${sofar}Your bid: how many tricks will you win?';
        }
        return '$sofar${name(g.turn)} is bidding…';
      case SpadesStage.trickDone:
        final t = lastTrick!;
        final card = t.cards.firstWhere((c) => c.$1 == t.player).$2;
        final who = isYou(t.player) ? 'You win' : '${name(t.player)} wins';
        return '$who the trick with ${cardName(card)}.${_brokeNote(t)}';
      case SpadesStage.playing:
        if (yourPlay) return _yourPlayLine();
        return '${name(g.turn)} is thinking…';
      case SpadesStage.handOver:
        return 'Hand over: here are the scores.';
      case SpadesStage.over:
        final w = g.winner!;
        if (w == 0 && !watching) {
          return '${teams ? 'You and ${personas[2].name} win' : 'You win'}, ${g.scores[0]} to ${g.scores[1]}!';
        }
        return '${teamName(w)} ${teams ? 'win' : 'wins'}, ${g.scores[w]} to ${g.scores[1 - w]}.';
    }
  }

  /// " Spades are broken!" on the first trick of the hand with a spade in it.
  String _brokeNote(TrickWon t) {
    final first = game.handEvents.whereType<TrickWon>().where(
      (e) => e.cards.any((c) => c.$2.suit == Suit.spades),
    );
    return first.isNotEmpty && identical(first.first, t) ? ' Spades are broken!' : '';
  }

  String _yourPlayLine() {
    final g = game;
    final need = g.bids[0] == 0
        ? 'You bid Nil: try not to win any trick.'
        : 'You need ${max(0, g.teamBid(0) - g.teamTricks(0))} more trick${g.teamBid(0) - g.teamTricks(0) == 1 ? '' : 's'}.';
    final led = g.ledSuit;
    if (led == null) {
      final lead = g.spadesBroken || g.hands[0].every((c) => c.suit == Suit.spades)
          ? 'Your lead: play any card.'
          : "Your lead: any card but a spade (they're not broken yet).";
      return '$lead $need';
    }
    final has = g.hands[0].any((c) => c.suit == led);
    final follow = has
        ? 'Follow ${suitName(led)}.'
        : 'No ${suitName(led)}: play anything. A spade will win it.';
    return '$follow $need';
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _quiet?.cancel();
    super.dispose();
  }
}
