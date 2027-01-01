import 'dart:async';
import '../../../core/session/away.dart';
import '../../../core/session/think_ahead.dart';
import 'dart:math';

import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/thought.dart';
import '../../../core/avatars/faces.dart';
import 'package:duel_engine/crazy_eights/crazy_eights.dart';
import 'package:duel_engine/crazy_eights/eights_bot.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../../../core/web/desktop.dart';
import '../eights_notes.dart';

enum EightsPhase {
  /// Cards going out.
  dealing,

  /// Someone's turn (yours: waiting for you).
  playing,

  /// You played an eight: pick the suit.
  pickSuit,

  /// Someone went out.
  over,
}

/// Runs a game of Crazy Eights against bots for the table screen. Seat 0 is
/// you.
class EightsController extends ChangeNotifier implements Resumable {
  /// Where the keyboard is in your hand (← →).
  final focus = HandFocus();

  EightsController({
    required int bots,
    required this.difficulty,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    this.link,
    this._saved,
  }) : _rng = rng ?? Random(),
       assert(bots >= 1 && bots <= 3) {
    _start(bots);
  }

  /// A game picked up again ([snapshot]), used by the first deal.
  Map<String, Object?>? _saved;

  /// The deck's seed and every move so far (bot games): enough to deal
  /// the same game again and replay it.
  int _seed = 0;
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

  final Difficulty difficulty;

  /// Your face and name at the table.
  final Persona you;

  /// Multiplies every delay (tests).
  final double pace;
  final Random _rng;

  late List<Persona> personas;
  late CrazyEights game;
  late List<EightsBot?> _bots;

  EightsPhase phase = EightsPhase.dealing;

  /// Bumped each new game (keys that restart deal animations).
  int round = 0;

  /// The eight you're about to play while you pick its suit.
  PlayingCard? pendingEight;

  /// Cards drawn, for the deck-to-hand flights: (event index, player).
  final List<(int, int)> draws = [];

  Timer? _timer;
  var _disposed = false;

  int get players => game.players;

  bool get yourTurn => phase == EightsPhase.playing && isYou(game.turn) && !game.isOver && !drawing;

  /// Online: you've tapped the deck and the card is on its way (only the
  /// referee knows it): a card back flies over meanwhile.
  bool drawing = false;

  List<PlayingCard> get yourPlayable => yourTurn ? game.playable(0) : const [];

  GameRecap? _recap;

  /// The finished game for the end card: places, lines, how everyone
  /// played (made once per game, so it's written down once).
  GameRecap? get recap {
    if (!game.isOver) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = eightsTraits(game);
    final left = [for (final h in game.hands) h.length];
    final places = placesFrom(left, lowWins: true, winner: game.winner);
    _recapOf = game;
    return _recap = GameRecap(
      gameId: 'crazy8',
      title: 'Crazy Eights',
      difficulty: link == null ? difficulty : null,
      online: link != null,
      notes: const EightsNotes(),
      players: [
        for (final p in [for (var p = 0; p < players; p++) p]..sort((a, b) => places[a].compareTo(places[b])))
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: p == game.winner ? 'Out' : '${left[p]} left',
            traits: traits[p],
            you: isYou(p),
            bot: link == null ? p != 0 : link!.isBot(p),
            level: link?.levelOf(p),
          ),
      ],
    );
  }

  CrazyEights? _recapOf;

  void _start(int bots) {
    final link = this.link;
    if (link != null) {
      personas = link.personas(you);
      game = CrazyEights(players: link.n, rng: link.rng, dealer: link.localDealer, veil: link.newVeil());
      _bots = List.filled(link.n, null);
      draws.clear();
      round++;
      phase = EightsPhase.dealing;
      // Coming back to it: everything so far, at once.
      final caughtUp = link.cursor < link.moves.length;
      for (var m = link.next(); m != null; m = link.next()) {
        link.took(m);
        pendingEight = null;
        _apply(m);
      }
      draws.clear();
      _heard = game.events.length;
      if (!caughtUp) Sound.deal(link.n == 2 ? 7 : 5, gapMs: 110);
      _after(caughtUp ? 300 : 1400, _step);
      return;
    }
    final saved = _saved;
    _saved = null;
    personas = saved == null ? [you, ...Persona.bots(bots, _rng)] : personasFromJson(saved['personas'], you);
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    game = CrazyEights(players: personas.length, rng: Random(_seed));
    _bots = [
      for (var p = 0; p < personas.length; p++) p == 0 ? null : EightsBot(difficulty: difficulty, rng: _rng),
    ];
    _moves.clear();
    pendingEight = null;
    round++;
    phase = EightsPhase.dealing;
    if (saved != null) {
      // Picked up again: everything so far, at once.
      for (final m in movesOf(saved)) {
        _apply(m);
        _moves.add(m);
      }
      draws.clear();
      _heard = game.events.length;
      _after(300, _step);
      return;
    }
    draws.clear();
    _heard = game.events.length;
    // Your cards come in 110 ms apart.
    Sound.deal(bots == 1 ? 7 : 5, gapMs: 110);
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
    return phase == EightsPhase.playing && !yourTurn ? AutoSkip.ms(ms) : ms;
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

  void _step() {
    if (game.isOver) {
      if (phase != EightsPhase.over) Sound.play(isYou(game.winner!) || watching ? Sfx.winBig : Sfx.loseBig);
      phase = EightsPhase.over;
      _notify();
      return;
    }
    phase = EightsPhase.playing;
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
      _after(isYou(p) ? 0 : 700 + _rng.nextInt(500), () {
        link.took(m);
        pendingEight = null;
        _apply(m);
        _afterMove();
      });
      return;
    }
    final bot = _bots[p];
    if (bot == null) return; // your turn
    _think(700 + _rng.nextInt(600), bot.thought(game, p), (move) {
      final m = switch (move) {
        PlayCard(:final card, :final suit) => {'p': p, 'kind': 'play', 'card': '$card', 'suit': ?suit?.index},
        DrawCard() => {'p': p, 'kind': 'draw'},
        PassTurn() => {'p': p, 'kind': 'pass'},
      };
      _apply(m);
      _record(m);
      _afterMove();
    });
  }

  /// A move from the server's log.
  void _apply(Map<String, Object?> m) {
    final p = m['p']! as int;
    switch (m['kind']) {
      case 'play':
        final card = PlayingCard.parse('${m['card']}');
        final suit = m['suit'] is int ? Suit.values[m['suit']! as int] : null;
        game.play(p, card, chose: card.rank == 8 ? (suit ?? card.suit) : null);
      case 'draw':
        game.draw(p);
        // (Yours flew when you tapped.)
        if (!(drawing && isYou(p))) draws.add((game.events.length, p));
      case 'pass':
        game.pass(p);
    }
  }

  /// Events already heard.
  var _heard = 0;

  void _afterMove() {
    final news = game.events.skip(_heard);
    _heard = game.events.length;
    final tapped = drawing;
    drawing = false;
    if (news.any((e) => e is Reshuffled)) Sound.play(Sfx.shuffle);
    if (news.any((e) => e is Played)) Sound.play(Sfx.place);
    if (!tapped && news.any((e) => e is Drew)) Sound.play(Sfx.deal);
    _notify();
    // Time for the card to fly before the next player goes.
    _after(500, _step);
  }

  /// Tap a card in your hand.
  void play(PlayingCard card) {
    if (!yourPlayable.contains(card)) return;
    if (card.rank == 8) {
      pendingEight = card;
      phase = EightsPhase.pickSuit;
      _notify();
      return;
    }
    game.play(0, card);
    link?.send({'kind': 'play', 'card': '$card'});
    _record({'p': 0, 'kind': 'play', 'card': '$card'});
    _afterMove();
  }

  void chooseSuit(Suit suit) {
    final eight = pendingEight;
    if (phase != EightsPhase.pickSuit || eight == null) return;
    pendingEight = null;
    phase = EightsPhase.playing;
    game.play(0, eight, chose: suit);
    link?.send({'kind': 'play', 'card': '$eight', 'suit': suit.index});
    _record({'p': 0, 'kind': 'play', 'card': '$eight', 'suit': suit.index});
    _afterMove();
  }

  void cancelEight() {
    if (phase != EightsPhase.pickSuit) return;
    pendingEight = null;
    phase = EightsPhase.playing;
    _notify();
  }

  void draw() {
    if (!yourTurn || !game.canDraw) return;
    final link = this.link;
    if (link?.veil != null) {
      drawing = true;
      // (Not an event yet: a key no event's flight has.)
      draws.add((-1 - game.events.length, 0));
      Sound.play(Sfx.deal);
      link!
        ..waiting = _step
        ..ask({'kind': 'draw'});
      _notify();
      return;
    }
    game.draw(0);
    link?.send({'kind': 'draw'});
    _record({'p': 0, 'kind': 'draw'});
    draws.add((game.events.length, 0));
    if (game.turn == 0) {
      _heard = game.events.length;
      Sound.play(Sfx.deal);
      _notify(); // it fits: play it or keep it
    } else {
      _afterMove(); // didn't fit: turn over
    }
  }

  /// Keep the card you drew (or pass with nothing to draw).
  void pass() {
    if (!yourTurn || !game.canPass) return;
    game.pass(0);
    link?.send({'kind': 'pass'});
    _record({'p': 0, 'kind': 'pass'});
    _afterMove();
  }

  /// One line on what's going on and what you can do.
  String commentary() {
    final g = game;
    if (phase == EightsPhase.dealing) {
      return 'Dealing ${g.players == 2 ? 7 : 5} cards each. ${_name(g.turn)} ${isYou(g.turn) ? 'go' : 'goes'} first.';
    }
    if (g.isOver) {
      final w = g.winner!;
      final blocked = (g.events.last as Won).blocked;
      if (blocked) {
        return 'Nobody can go: ${isYou(w) ? 'you win' : '${_name(w)} wins'} with the fewest cards.';
      }
      return isYou(w)
          ? 'You played your last card. You win!'
          : '${_name(w)} played their last card and wins.';
    }
    if (phase == EightsPhase.pickSuit) return 'Eights are wild: pick the suit the next player has to follow.';
    if (drawing) return 'Drawing a card…';
    if (yourTurn) {
      final d = g.drawn;
      if (d != null) return 'You drew ${cardName(d)} and it fits: play it, or keep it.';
      final options = g.playable(0);
      final follow = _follow();
      if (options.isEmpty) {
        return g.canDraw
            ? 'Nothing fits $follow. Tap the deck to draw a card.'
            : 'Nothing fits and the deck is empty: pass.';
      }
      final eight = options.any((c) => c.rank == 8) ? ', or an 8 (wild)' : '';
      return 'Your turn: play $follow$eight. Lifted cards fit.';
    }
    final last = lastNews();
    final thinking = '${_name(g.turn)} is thinking…';
    return last == null ? thinking : '$last  ·  $thinking';
  }

  /// "a heart or a 7" (or just "a heart" after an eight).
  String _follow() {
    final g = game;
    final suit = suitName(g.suit, plural: false);
    if (g.top.rank == 8) return 'a $suit (${_name(_eightBy())} chose ${suitName(g.suit)})';
    final rank = rankWord(g.top.rank);
    return 'a $suit or ${rank == 'Ace' ? 'an' : 'a'} $rank';
  }

  int _eightBy() {
    for (final e in game.events.reversed) {
      if (e is Played && e.card.rank == 8) return e.player;
    }
    return 0;
  }

  /// The latest thing another player did, in words.
  String? lastNews() {
    final events = game.events;
    for (var i = events.length - 1; i >= 0; i--) {
      final e = events[i];
      final who = _name(e.player);
      switch (e) {
        case Played(:final card, :final chose):
          return chose != null
              ? '$who played an 8 and chose ${suitName(chose)}'
              : '$who played ${cardName(card)}';
        case Passed():
          final before = i > 0 ? events[i - 1] : null;
          if (before is Drew && before.player == e.player) {
            return before.playable ? '$who drew and kept it' : '$who couldn\'t match and drew a card';
          }
          return '$who passed';
        case Drew():
          return '$who drew a card';
        case Reshuffled():
          continue;
        case Won():
          return null;
      }
    }
    return null;
  }

  String _name(int p) => isYou(p) ? 'You' : personas[p].name;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
