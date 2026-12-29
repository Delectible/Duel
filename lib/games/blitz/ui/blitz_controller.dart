import 'dart:async';
import '../../../core/session/away.dart';
import '../../../core/session/think_ahead.dart';
import 'dart:math';

import 'package:duel_engine/blitz/blitz.dart';
import 'package:duel_engine/blitz/blitz_bot.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/thought.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../../../core/web/desktop.dart';
import '../blitz_notes.dart';

enum BlitzPhase {
  /// Castles going up.
  dealing,

  /// Someone's turn (yours: waiting for you).
  playing,

  /// You hit Blitz with more than one opponent left: pick whose castle.
  blitzTarget,

  /// One castle left standing.
  over,
}

/// Runs a game of Blitz against bots for the table screen. Seat 0 is you.
///
/// Your turn: tap a hand card to pick it up; what it can do lights up on
/// the castles (a strike, a scout, a fortify), and Pair / Blitz light up
/// when your hand allows them.
class BlitzController extends ChangeNotifier implements Resumable {
  /// Where the keyboard is in your hand (← →).
  final focus = HandFocus();

  BlitzController({
    required int bots,
    required this.difficulty,
    this._wars = false,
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

  /// The deal's seed and every move so far (bot games).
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

  /// Plays [move] on the engine (and keeps it, in a bot game).
  void _apply(BlitzMove move) {
    if (link == null) _moves.add(blitzMoveToJson(move, (p) => p));
    game.apply(move);
  }

  /// Online: the party's game (the others' moves come from the server).
  final OnlineLink? link;

  /// Watching the party's game (not seated): every seat plays from the
  /// log, seat 0 (the host's) included, its hand face down.
  bool get watching => link?.watching ?? false;

  /// Seat [p] is you (never, watching).
  bool isYou(int p) => p == 0 && !watching;

  final Difficulty difficulty;
  final bool _wars;
  bool get wars => link == null ? _wars : const [true, 1].contains(link!.options['wars']);
  final Persona you;

  /// Multiplies every delay (tests).
  final double pace;
  final Random _rng;

  late List<Persona> personas;
  late Blitz game;
  late List<BlitzBot?> _bots;

  BlitzPhase phase = BlitzPhase.dealing;

  /// Bumped each new game (keys that restart deal animations).
  int round = 0;

  /// The hand card you've picked up.
  PlayingCard? selected;

  /// The last thing someone did, for bubbles and highlights (and a
  /// counter so each one animates once).
  BlitzEvent? lastAction;
  int actionId = 0;

  /// Wars fought by the last action.
  List<War> lastWars = const [];

  /// The war scene is playing (the table waits for it).
  bool fighting = false;

  /// How long one war's scene lasts (each war in [lastWars] plays in turn).
  Duration get warTime => Duration(milliseconds: (2600 * pace).round());

  /// [p]'s castle as the table should show it: while a war is fought, as it
  /// stood before the war (its result shows once the scene is over).
  List<CastleCard> castle(int p) {
    final before = fighting ? lastWars.first.before : const <List<CastleCard>>[];
    return before.isNotEmpty ? before[p] : game.castles[p];
  }

  int get _warPause => fighting ? 2600 * lastWars.length : 0;

  Timer? _timer;
  var _disposed = false;

  int get players => game.players;

  bool get yourTurn =>
      phase == BlitzPhase.playing && isYou(game.turn) && !game.isOver && !fighting && sent == null;

  /// Online: your move that turns up or draws a card, on its way to the
  /// referee (only it knows the card). What you tapped stays lit meanwhile.
  BlitzMove? sent;

  /// [sent], if it's aimed at castle card ([player], [index]).
  BlitzMove? sentAt(int player, int index) => switch (sent) {
    final Strike m when m.target == player && m.index == index => m,
    final Scout m when m.target == player && m.index == index => m,
    final Fortify m when player == 0 && m.index == index => m,
    _ => null,
  };

  List<BlitzMove> get _yours => yourTurn ? game.moves(0) : const [];

  /// Your hand by suit, the colours taking turns (as in every game).
  List<PlayingCard> get hand => sortBySuit(game.hands[0]);

  /// What the picked-up card can do to castle card ([player], [index]).
  BlitzMove? moveAt(int player, int index) {
    final s = selected;
    if (s == null) return null;
    final moves = _yours;
    BlitzMove? find(BlitzMove m) => moves.contains(m) ? m : null;
    if (player == 0) return find(Fortify(s, index));
    // An Ace on a face-down card strikes it (better than a scout).
    return find(Strike(s, player, index)) ?? find(Scout(s, player, index));
  }

  /// A pair you could play (the picked-up card's, if it's in one).
  int? get pairRank {
    final pairs = _yours.whereType<Pair>().map((p) => p.rank).toList();
    if (pairs.isEmpty) return null;
    final s = selected;
    return s != null && pairs.contains(s.rank) ? s.rank : pairs.first;
  }

  /// A Blitz you could play: the colour (the one you have more of).
  bool? get blitzRed {
    final blitz = _yours.whereType<BlitzAttack>().toList();
    if (blitz.isEmpty) return null;
    final reds = blitz.any((b) => b.red);
    final blacks = blitz.any((b) => !b.red);
    if (reds && blacks) {
      final r = game.hands[0].where((c) => c.suit.isRed).length;
      return r >= game.hands[0].length - r;
    }
    return reds;
  }

  /// Nothing at all you can do: Pass.
  bool get mustPass => _yours.length == 1 && _yours.single is PassTurn;

  /// Nothing to hit, scout or fortify: throw a card away (pick it up, then
  /// Throw away).
  bool get mustDiscard => _yours.isNotEmpty && _yours.every((m) => m is Discard);

  void throwAway() {
    final s = selected;
    if (mustDiscard && s != null) _you(Discard(s));
  }

  GameRecap? _recap;
  Blitz? _recapOf;

  /// The finished game for the end card: places, castles left, how
  /// everyone played (made once per game, so it's written down once).
  GameRecap? get recap {
    final g = game;
    if (!g.isOver) return null;
    if (_recap != null && identical(_recapOf, g)) return _recap;
    final traits = blitzTraits(g);
    final seats = [for (var p = 0; p < players; p++) p]
      ..sort((a, b) => (g.places[a] ?? players).compareTo(g.places[b] ?? players));
    _recapOf = g;
    return _recap = GameRecap(
      gameId: 'blitz',
      title: 'Blitz',
      difficulty: link == null ? difficulty : null,
      online: link != null,
      notes: const BlitzNotes(),
      players: [
        for (final p in seats)
          RecapPlayer(
            who: personas[p],
            place: g.places[p] ?? players,
            line: g.castles[p].isEmpty ? 'Out' : 'Castle ${g.castles[p].length}',
            traits: traits[p],
            you: isYou(p),
            bot: link == null ? p != 0 : link!.isBot(p),
            level: link?.levelOf(p),
          ),
      ],
    );
  }

  void _start(int bots) {
    selected = null;
    sent = null;
    lastAction = null;
    lastWars = const [];
    fighting = false;
    round++;
    phase = BlitzPhase.dealing;
    final link = this.link;
    if (link != null) {
      // The server's table turned round so you're 0, counting from the
      // server's seat 0 (so the deal and every war come out the same).
      final n = link.n;
      personas = link.personas(you);
      game = Blitz(
        players: n,
        rng: link.rng,
        wars: wars,
        first: (link.localDealer + 1) % n,
        origin: link.local(0),
        veil: link.newVeil(),
      );
      _bots = List.filled(n, null);
      // Coming back to it: everything so far, at once.
      final caughtUp = link.cursor < link.moves.length;
      for (var m = link.next(); m != null; m = link.next()) {
        link.took(m);
        game.apply(blitzMoveFromJson(m, link.local));
      }
      _after(caughtUp ? 300 : 1300, _step);
      return;
    }
    final saved = _saved;
    _saved = null;
    personas = saved == null ? [you, ...Persona.bots(bots, _rng)] : personasFromJson(saved['personas'], you);
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    game = Blitz(players: personas.length, rng: Random(_seed), wars: wars);
    _bots = [
      for (var p = 0; p < personas.length; p++) p == 0 ? null : BlitzBot(difficulty: difficulty, rng: _rng),
    ];
    _moves.clear();
    if (saved != null) {
      // Picked up again: everything so far, at once.
      for (final m in movesOf(saved)) {
        _apply(blitzMoveFromJson(m, (p) => p));
      }
      _after(300, _step);
      return;
    }
    _after(1300, _step);
  }

  void playAgain() {
    _timer?.cancel();
    _start(players - 1);
    _notify();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return phase == BlitzPhase.playing && !yourTurn && !fighting ? AutoSkip.ms(ms) : ms;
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
    fighting = false;
    if (this.link == null && game.isOut(0) && !game.isOver) {
      // You're out: the bots settle the rest at once (for the final order).
      final quick = BlitzBot.quick(_rng);
      while (!game.isOver) {
        final p = game.turn, bot = _bots[p]!;
        _apply((bot.difficulty == Difficulty.extraHard ? quick : bot).decide(game, p));
      }
    }
    if (game.isOver) {
      if (phase != BlitzPhase.over) Sound.play(isYou(game.winner!) || watching ? Sfx.winBig : Sfx.loseBig);
      phase = BlitzPhase.over;
      _notify();
      return;
    }
    phase = BlitzPhase.playing;
    _notify();
    final p = game.turn;
    final link = this.link;
    if (link != null) {
      // The server's next move (yours too, if it played for you).
      final m = link.next();
      if (m == null) {
        if (!isYou(p)) link.waiting = _step;
        return;
      }
      _after(isYou(p) ? 0 : 800 + _rng.nextInt(400), () {
        link.took(m);
        if (sent != null) selected = null;
        sent = null;
        _play(blitzMoveFromJson(m, link.local));
        _after((game.isOver ? 900 : 1100) + _warPause, _step);
      });
      return;
    }
    final bot = _bots[p];
    if (bot == null) return; // your turn
    _think(800 + _rng.nextInt(700), bot.thought(game, p), (move) {
      _play(move);
      // A pair or a Blitz: the same bot goes again after a beat.
      _after((game.isOver ? 900 : 1100) + _warPause, _step);
    });
  }

  void _play(BlitzMove move) {
    final before = game.events.length;
    _apply(move);
    final fresh = game.events.sublist(before);
    lastAction = fresh.firstWhere(
      (e) =>
          e is Struck ||
          e is Scouted ||
          e is Fortified ||
          e is Paired ||
          e is Blitzed ||
          e is Passed ||
          e is Discarded,
      orElse: () => fresh.first,
    );
    lastWars = fresh.whereType<War>().toList();
    fighting = lastWars.isNotEmpty;
    _sounds(fresh);
    actionId++;
    _notify();
  }

  /// A move's sounds: the card, a hit, the war's clash, someone knocked out.
  void _sounds(List<BlitzEvent> fresh) {
    if (fresh.any((e) => e is Blitzed)) {
      Sound.play(Sfx.clash);
    } else if (fresh.any((e) => e is Struck)) {
      Sound.play(Sfx.place);
      Sound.later(Sfx.fall, 250, gain: 0.7);
    } else if (fresh.any((e) => e is Scouted || e is Fortified || e is Paired || e is Discarded)) {
      Sound.play(Sfx.place);
    }
    if (fresh.any((e) => e is Drew)) Sound.later(Sfx.deal, 300, gain: 0.6);
    // Each war: the drum as it starts, the clash, then the losers fall
    // (in step with the war scene).
    for (final (i, w) in fresh.whereType<War>().indexed) {
      final at = (2600 * i * pace).round();
      Sound.later(Sfx.tension, at);
      Sound.later(Sfx.clash, at + (470 * pace).round());
      if (w.losers.isNotEmpty) Sound.later(Sfx.fall, at + (1300 * pace).round());
    }
    if (!game.isOver && fresh.any((e) => e is Out && !isYou(e.player))) Sound.later(Sfx.winSmall, 400);
  }

  // --- You -----------------------------------------------------------------

  /// Picks a hand card up (or puts it back).
  void select(PlayingCard card) {
    if (!yourTurn) return;
    selected = selected == card ? null : card;
    _notify();
  }

  /// Tap a castle card: plays what the picked-up card can do there.
  void tapCastle(int player, int index) {
    final m = moveAt(player, index);
    if (m == null) return;
    _you(m);
  }

  void pair() {
    final r = pairRank;
    if (r != null) _you(Pair(r));
  }

  /// Blitz: straight at the only opponent, or pick one.
  void blitz() {
    final red = blitzRed;
    if (red == null) return;
    final targets = _yours.whereType<BlitzAttack>().where((b) => b.red == red).toList();
    if (targets.length == 1) {
      _you(targets.single);
    } else {
      phase = BlitzPhase.blitzTarget;
      selected = null;
      _notify();
    }
  }

  /// While picking: may [player] be blitzed?
  bool blitzable(int player) => phase == BlitzPhase.blitzTarget && player != 0 && !game.isOut(player);

  void blitzAt(int player) {
    if (!blitzable(player)) return;
    phase = BlitzPhase.playing;
    _you(BlitzAttack(red: blitzRed!, target: player));
  }

  void cancelBlitz() {
    if (phase != BlitzPhase.blitzTarget) return;
    phase = BlitzPhase.playing;
    _notify();
  }

  void pass() {
    if (mustPass) _you(const PassTurn());
  }

  void _you(BlitzMove m) {
    if (game.turn != 0 || game.isOver) return;
    final link = this.link;
    if (link?.veil != null && game.reveals(m)) {
      sent = m;
      link!
        ..waiting = _step
        ..ask(blitzMoveToJson(m, link.pos));
      _notify();
      return;
    }
    selected = null;
    link?.send(blitzMoveToJson(m, link.pos));
    _play(m);
    _after((game.turn == 0 && !game.isOver ? 300 : 700) + _warPause, _step);
  }

  // --- Words -----------------------------------------------------------------

  String _name(int p) => isYou(p) ? 'You' : personas[p].name;
  String _whose(int p) => isYou(p) ? 'your' : "${personas[p].name}'s";

  static String _value(PlayingCard c) => c.rank == 14 ? 'an Ace' : 'a ${rankWord(c.rank)}';

  /// What just happened, then what you can do.
  String commentary() {
    if (phase == BlitzPhase.dealing) return 'Building the castles: 7 cards each, the top one face up.';
    if (phase == BlitzPhase.over) {
      final w = game.winner!;
      return isYou(w)
          ? 'Your castle is the last one standing. You win!'
          : "${personas[w].name}'s castle is the last one standing.";
    }
    if (phase == BlitzPhase.blitzTarget) {
      return 'BLITZ! Tap the castle to knock down (every face-up card goes).';
    }
    final said = _said();
    if (sent case final m?) {
      return switch (m) {
        Strike(:final target) => 'Striking ${_whose(target)} castle…',
        Scout(:final target) => 'Scouting ${_whose(target)} castle…',
        Fortify() => 'Fortifying your castle…',
        Pair(:final rank) => 'A pair of ${rankWord(rank)}s: drawing two…',
        BlitzAttack(:final target) => 'BLITZ on ${_whose(target)} castle…',
        Discard() || PassTurn() => 'Playing…',
      };
    }
    if (fighting) return said ?? 'War!';
    if (!yourTurn) {
      final p = game.turn;
      return [said, '${personas[p].name} is thinking…'].whereType<String>().join('  ·  ');
    }
    final s = selected;
    String now;
    if (mustDiscard) {
      now = s == null
          ? 'Nothing to hit or scout: pick a card to throw away.'
          : 'Throw away your ${rankWord(s.rank)}? Tap Throw away (or pick another).';
    } else if (mustPass) {
      now = "Nothing you can do this turn: tap Pass.";
    } else if (s == null) {
      final extra = [if (pairRank != null) 'Pair', if (blitzRed != null) 'BLITZ'];
      now =
          'Your turn: pick up a card to see what it can hit'
          '${extra.isEmpty ? '.' : ', or play ${extra.join(' / ')}.'}';
    } else if (s.rank == 14) {
      now = 'An Ace hits any card, even face down. Tap a glowing card.';
    } else {
      now =
          'Your ${rankWord(s.rank)}: hit a glowing ${rankWord(s.rank)} or Ace, scout a face-down card, '
          'or match your own to fortify.';
    }
    return said == null ? now : '$said  ·  $now';
  }

  /// The last action in words.
  String? _said() {
    final e = lastAction;
    if (e == null) return null;
    final who = _name(e.player);
    final war = lastWars.isEmpty
        ? ''
        : ' War over ${lastWars.map((w) => '${rankWord(w.rank)}s').join(', ')}!';
    return switch (e) {
      Struck(:final card, :final target, :final hit, :final blind) =>
        blind
            ? '$who hit a face-down card in ${_whose(target)} castle with ${_value(card)}.$war'
            : '$who knocked out ${_whose(target)} ${rankWord(hit.rank)} with ${_value(card)}.$war',
      Scouted(:final target, :final revealed) =>
        '$who scouted ${_whose(target)} castle: ${_value(revealed)}.$war',
      Fortified() => '$who fortified: +1 castle card.$war',
      Paired(:final rank) => '$who played a pair of ${rankWord(rank)}s and drew two.$war',
      Blitzed(:final target, :final knocked) =>
        '$who BLITZED ${_whose(target)} castle: $knocked card${knocked == 1 ? '' : 's'} down!$war',
      Passed() => '$who had nothing to do.',
      Discarded(:final card) => '$who had nothing to hit and threw away ${_value(card)}.',
      _ => null,
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
