import 'dart:async';
import '../../../core/session/away.dart';
import '../../../core/session/think_ahead.dart';
import 'dart:math';

import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/thought.dart';
import 'package:duel_engine/go_fish/fish_bot.dart';
import 'package:duel_engine/go_fish/go_fish.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../../../core/web/desktop.dart';
import '../../../core/table/banter.dart';
import '../fish_banter.dart';
import '../fish_notes.dart';

enum FishPhase { dealing, playing, over }

/// Cards moving across the table, for the animations.
class Flight {
  const Flight(this.id, {required this.from, required this.to, required this.cards, this.faceUp = false});

  final int id;

  /// Seats; -1 = the pond.
  final int from;
  final int to;
  final List<PlayingCard> cards;
  final bool faceUp;
}

/// Runs a game of Go Fish against bots. Seat 0 is you.
class FishController extends ChangeNotifier implements Resumable {
  /// Where the keyboard is in your hand (← →).
  final focus = HandFocus();

  FishController({
    required int bots,
    required this.difficulty,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    this.link,
    this._saved,
  }) : _rng = rng ?? Random(),
       assert(bots >= 1 && bots <= 5) {
    _start(bots);
  }

  /// A game picked up again ([snapshot]), used by the first deal.
  Map<String, Object?>? _saved;

  /// The deck's seed and every ask and fish so far (bot games).
  int _seed = 0;
  final List<Map<String, Object?>> _moves = [];

  @override
  int get saveMark => Object.hash(round, _moves.length);

  @override
  Map<String, Object?>? snapshot() => link != null || game.isOver
      ? null
      : {
          'seed': _seed,
          'personas': personasToJson(personas),
          'moves': [..._moves],
        };

  final Difficulty difficulty;
  final double pace;
  final Persona you;
  final Random _rng;

  late List<Persona> personas;
  late GoFish game;
  late List<FishBot?> _bots;

  FishPhase phase = FishPhase.dealing;
  int round = 0;

  /// Your chosen rank, waiting for you to pick who to ask.
  int? selected;

  /// What each seat is saying ("Got any 7s?", "Go fish!").
  final Map<int, String> speech = {};

  /// Bumped each time anyone speaks (bubble animations).
  int speechId = 0;

  /// An ask on its way: shown as a question before it's answered.
  (int, int, int)? asking;

  final List<Flight> flights = [];
  var _flightId = 0;

  /// The last book made, for the "Book of 7s!" pop.
  Booked? lastBook;

  Timer? _timer;
  var _disposed = false;

  int get players => game.players;

  bool get yourTurn =>
      phase == FishPhase.playing && isYou(game.turn) && asking == null && !fishing && !game.isOver;

  /// Online: you've tapped the pond and the card is on its way (only the
  /// referee knows it).
  bool fishing = false;

  bool get youMustFish => yourTurn && game.mustFish;

  /// Online: the party's game (the others' moves come from the server).
  final OnlineLink? link;

  /// Watching the party's game (not seated): every seat plays from the
  /// log, seat 0 (the host's) included, its hand face down.
  bool get watching => link?.watching ?? false;

  /// Seat [p] is you (never, watching).
  bool isYou(int p) => p == 0 && !watching;

  GameRecap? _recap;
  GoFish? _recapOf;

  /// The finished game for the end card: places by books, how everyone
  /// played (made once per game, so it's written down once).
  GameRecap? get recap {
    if (!game.isOver) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = fishTraits(game);
    final books = [for (final b in game.books) b.length];
    final places = placesFrom(books);
    _recapOf = game;
    return _recap = GameRecap(
      gameId: 'gofish',
      title: 'Go Fish',
      difficulty: link == null ? difficulty : null,
      online: link != null,
      notes: const FishNotes(),
      players: [
        for (final p in [for (var p = 0; p < players; p++) p]..sort((a, b) => places[a].compareTo(places[b])))
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: '${books[p]} ${books[p] == 1 ? 'book' : 'books'}',
            traits: traits[p],
            you: isYou(p),
            bot: link == null ? p != 0 : link!.isBot(p),
            level: link?.levelOf(p),
          ),
      ],
    );
  }

  void _start(int bots) {
    final link = this.link;
    if (link != null) {
      personas = link.personas(you);
      game = GoFish(players: link.n, rng: link.rng, dealer: link.localDealer, veil: link.newVeil());
      _bots = List.filled(link.n, null);
      // Coming back to it: everything so far, at once.
      for (var m = link.next(); m != null; m = link.next()) {
        link.took(m);
        final p = m['p']! as int;
        if (m['kind'] == 'ask') {
          game.ask(p, link.local(m['target']! as int), m['rank']! as int);
        } else {
          game.fish(p);
        }
      }
      selected = null;
      asking = null;
      speech.clear();
      flights.clear();
      lastBook = null;
      round++;
      phase = FishPhase.dealing;
      _seenEvents = game.events.length;
      if (game.events.isEmpty) Sound.deal(link.n <= 3 ? 7 : 5);
      _after(1400, _step);
      return;
    }
    final saved = _saved;
    _saved = null;
    personas = saved == null ? [you, ...Persona.bots(bots, _rng)] : personasFromJson(saved['personas'], you);
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    game = GoFish(players: personas.length, rng: Random(_seed));
    _banter = Banter(Random(_seed ^ 73), gap: 8);
    _bots = [
      for (var p = 0; p < personas.length; p++)
        p == 0 ? null : FishBot(me: p, difficulty: difficulty, rng: _rng),
    ];
    _moves.clear();
    if (saved != null) {
      // Picked up again: everything so far, at once.
      for (final m in movesOf(saved)) {
        if (m['kind'] == 'ask') {
          game.ask(m['p']! as int, m['target']! as int, m['rank']! as int);
        } else {
          game.fish(m['p']! as int);
        }
        _moves.add(m);
      }
    }
    selected = null;
    asking = null;
    speech.clear();
    flights.clear();
    lastBook = null;
    round++;
    phase = FishPhase.dealing;
    _seenEvents = game.events.length;
    if (saved != null) {
      _after(300, _step);
      return;
    }
    Sound.deal(bots <= 2 ? 7 : 5);
    _after(1400, _step);
  }

  void playAgain() {
    _timer?.cancel();
    _start(players - 1);
    _notify();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return phase == FishPhase.playing && !yourTurn && !fishing ? AutoSkip.ms(ms) : ms;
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

  /// Seats whose last words were only a remark: left out on a table with no
  /// clear room for them, where the game's own lines always show.
  final Set<int> asides = {};

  void _say(int seat, String text, {bool aside = false}) {
    aside ? asides.add(seat) : asides.remove(seat);
    speech[seat] = text;
    speechId++;
  }

  void _step() {
    if (game.isOver) {
      if (phase != FishPhase.over) {
        Sound.play(game.winners!.any(isYou) || watching ? Sfx.winBig : Sfx.loseBig);
      }
      phase = FishPhase.over;
      _notify();
      return;
    }
    phase = FishPhase.playing;
    _notify();
    final p = game.turn;
    final link = this.link;
    if (link != null) {
      // The server's next move (yours too, if it played for you).
      final m = link.next();
      if (m == null) {
        link.waiting = _step;
        return;
      }
      _after(isYou(p) ? 0 : 800, () {
        link.took(m);
        selected = null;
        if (m['kind'] == 'ask') {
          _ask(p, link.local(m['target']! as int), m['rank']! as int);
        } else {
          _fish(p);
        }
      });
      return;
    }
    final bot = _bots[p];
    if (bot == null) return; // you
    if (game.mustFish) return _after(800 + _rng.nextInt(500), () => _fish(p));
    _think(800 + _rng.nextInt(500), bot.thought(game), (ask) => _ask(p, ask.$1, ask.$2));
  }

  /// Tap a rank in your hand. Heads-up there's only one player to ask.
  void pick(int rank) {
    if (!yourTurn || game.mustFish || !game.askable(0).contains(rank)) return;
    final targets = game.targets(0);
    if (targets.length == 1) {
      _yourAsk(targets.single, rank);
      return;
    }
    selected = selected == rank ? null : rank;
    _notify();
  }

  /// Tap a player to ask them for your selected rank.
  void askPlayer(int target) {
    final r = selected;
    if (!yourTurn || r == null || !game.targets(0).contains(target)) return;
    selected = null;
    _yourAsk(target, r);
  }

  void _yourAsk(int target, int rank) {
    final link = this.link;
    final move = {'kind': 'ask', 'target': link?.pos(target) ?? target, 'rank': rank};
    if (link?.veil == null) {
      link?.send(move);
      _ask(0, target, rank);
      return;
    }
    // What they hold is the referee's to say: the question goes at once,
    // the answer when it's here (and the question has had its beat).
    link!
      ..waiting = null
      ..ask(move);
    _question(0, target, rank);
    void answer() {
      final m = link.next();
      if (m == null) {
        link.waiting = answer;
        return;
      }
      link.took(m);
      _answer(0, link.local(m['target']! as int), m['rank']! as int);
    }

    _after(900, answer);
  }

  /// Tap the pond after a miss.
  void fish() {
    if (!youMustFish) return;
    final link = this.link;
    if (link?.veil != null) {
      fishing = true;
      link!
        ..waiting = _step
        ..ask({'kind': 'fish'});
      _notify();
      return;
    }
    link?.send({'kind': 'fish'});
    _fish(0);
  }

  void _ask(int p, int target, int rank) {
    _question(p, target, rank);
    // A beat for the question, then the answer.
    _after(900, () => _answer(p, target, rank));
  }

  void _question(int p, int target, int rank) {
    speech.clear();
    asking = (p, target, rank);
    _say(p, '${personas[target].name}, got any ${rankPlural(rank)}?');
    _notify();
  }

  void _answer(int p, int target, int rank) {
    asking = null;
    final got = game.ask(p, target, rank);
    if (link == null) _moves.add({'p': p, 'kind': 'ask', 'target': target, 'rank': rank});
    if (got > 0) {
      _say(target, got == 1 ? 'Here, one ${rankName(rank)}.' : 'Here, $got ${rankPlural(rank)}.');
    } else {
      _say(target, 'Go fish!');
    }
    _readEvents();
    _notify();
    _after(got > 0 ? 900 : 700, _step);
  }

  void _fish(int p) {
    game.fish(p);
    fishing = false;
    if (link == null) _moves.add({'p': p, 'kind': 'fish'});
    _readEvents();
    _notify();
    _after(800, _step);
  }

  var _seenEvents = 0;

  /// What the bots remark on (null online).
  Banter? _banter;

  /// A bot with nothing else to say has a word about what just happened.
  void _remark(int seen) {
    final banter = _banter;
    final m = banter == null || game.isOver ? null : fishMoment(game.events, seen, players: players);
    if (m == null) return;
    final free = [
      for (var p = 1; p < players; p++)
        if (!speech.containsKey(p)) p,
    ];
    if (free.isEmpty) return;
    final line = banter!.word(_moves.length, m.lines);
    if (line != null) _say(free[_moves.length % free.length], line, aside: true);
  }

  /// Turns new events into flights and the book pop.
  void _readEvents() {
    for (final e in game.events.skip(_seenEvents)) {
      switch (e) {
        case Asked(:final player, :final target, :final cards) when cards.isNotEmpty:
          Sound.play(Sfx.place);
          flights.add(Flight(_flightId++, from: target, to: player, cards: cards, faceUp: true));
        case Fished(:final player, :final card, :final lucky):
          flights.add(
            Flight(_flightId++, from: -1, to: player, cards: [card], faceUp: lucky || isYou(player)),
          );
          Sound.play(Sfx.deal);
          if (lucky) _say(player, 'Got one: a ${rankName(card.rank)}! Go again.');
        case Booked():
          lastBook = e;
          Sound.later(Sfx.book, 300);
        case Asked() || SatOut() || GameEnded():
          break;
      }
    }
    _remark(_seenEvents);
    _seenEvents = game.events.length;
    if (flights.length > 8) flights.removeRange(0, flights.length - 8);
  }

  String _name(int p) => isYou(p) ? 'You' : personas[p].name;

  /// One line on what's happening and what you can do.
  String commentary() {
    final g = game;
    if (phase == FishPhase.dealing) {
      return 'Dealing ${g.players <= 3 ? 7 : 5} cards each. ${_name(g.turn)} ${isYou(g.turn) ? 'go' : 'goes'} first.';
    }
    if (g.isOver) {
      final w = g.winners!;
      final books = g.books[w.first].length;
      if (w.length > 1) {
        return '${w.any(isYou) ? "It's a tie" : 'A tie'}: ${w.map(_name).join(' & ')} with $books books each.';
      }
      return isYou(w.single) ? 'You win with $books books!' : '${_name(w.single)} wins with $books books.';
    }
    final a = asking;
    if (a != null) {
      final (asker, target, rank) = a;
      return '${_name(asker)} ${isYou(asker) ? 'ask' : 'asks'} ${isYou(target) ? 'you' : _name(target)} for '
          '${rankPlural(rank)}…';
    }
    if (fishing) return 'Fishing…';
    if (yourTurn) {
      if (g.mustFish) {
        final miss = g.events.whereType<Asked>().last;
        return '${_name(miss.target)} has no ${rankPlural(miss.rank)}: go fish! Tap the pond to draw.';
      }
      final last = g.events.isEmpty ? null : g.events.last;
      final again =
          last is Asked && last.player == 0 && last.given > 0 ||
          last is Fished && last.player == 0 && last.lucky;
      final start = again ? 'Go again! ' : 'Your turn: ';
      if (selected != null) return '${start}ask who for ${rankPlural(selected!)}? Tap a player.';
      return g.targets(0).length == 1
          ? '${start}tap a rank in your hand to ask ${personas[g.targets(0).single].name} for it.'
          : '${start}tap a rank in your hand, then who to ask.';
    }
    final news = lastNews();
    final thinking = g.mustFish ? '${_name(g.turn)} is fishing…' : '${_name(g.turn)} is thinking…';
    return news == null ? thinking : '$news  ·  $thinking';
  }

  /// The latest thing that happened, in words.
  String? lastNews() {
    for (final e in game.events.reversed) {
      switch (e) {
        case Booked(:final player, :final rank):
          return '${_name(player)} made a book of ${rankPlural(rank)}';
        case Asked(:final player, :final target, :final rank, :final given):
          final who = isYou(target) ? 'you' : _name(target);
          return given > 0
              ? '${_name(player)} got $given ${given == 1 ? rankName(rank) : rankPlural(rank)} from $who'
              : '${_name(player)} asked $who for ${rankPlural(rank)}: go fish';
        case Fished(:final player, :final lucky):
          return lucky
              ? '${_name(player)} fished what they asked for'
              : '${_name(player)} drew from the pond';
        case SatOut(:final player):
          return '${_name(player)} is out of cards';
        case GameEnded():
          return null;
      }
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
