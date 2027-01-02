import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/show_off.dart';
import 'package:duel_engine/poker/sit_and_go.dart';

import 'games.dart';
import 'store.dart';

/// Poker, a Sit & Go: everyone starts with 1,500, blinds rise, last one
/// with chips wins. Texas Hold'em, or five-card draw (`game: draw` in the
/// options and the state).
///
/// The full state is a secret seed (the shuffles) and every move so far,
/// hand by hand; the table is rebuilt by replaying them through the shared
/// engine. Players see each hand's moves, the board as it's turned and the
/// hands shown down ([public]); each sees their own cards ([private]). In
/// five-card draw everyone sees how many a player swapped (and from which
/// places), never the cards.
/// Phones replay the same moves through the same engine.
class PokerGame extends OnlineGame {
  const PokerGame();

  @override
  String get id => 'holdem';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;

  /// Matches started before hidden styles: each bot look played its own
  /// way.
  static const _lookStyles = {
    'cap': BotStyle.rookie,
    'shades': BotStyle.rock,
    'fin': BotStyle.shark,
    'spiky': BotStyle.maniac,
  };

  @override
  Doc start(int players, Random rng, {required int first, required Set<int> humans, Doc options = const {}}) {
    final seed = wideSeed(rng);
    // Every seat gets a hidden way of playing (no two alike), used when a
    // bot sits there, or stands in for someone who left. Revealed at the
    // end.
    final deck = [...BotStyle.values]..shuffle(rng);
    return {
      'seed': seed,
      'n': players,
      'button': first,
      'humans': (humans.toList()..sort()),
      'gone': <int>[],
      // (Not a game already going when this came: its hands stay as seen.)
      'showOff': true,
      'styles': [for (var i = 0; i < players; i++) deck[i % deck.length].name],
      'hands': [<List<int>>[]],
      if (options['game'] == PokerVariant.draw.name) 'game': PokerVariant.draw.name,
    };
  }

  /// Which poker [state] is.
  static PokerVariant variantOf(Doc state) =>
      PokerVariant.values.asNameMap()[state['game']] ?? PokerVariant.holdem;

  /// The tournament rebuilt from [state]; the last hand is the one being
  /// played (or the final one). The table's memory ([TableReads]) is
  /// rebuilt with it, for the bots to read.
  static PokerTable replay(Doc state) {
    final n = state['n']! as int;
    final rng = Random(state['seed']! as int);
    final g = SitAndGo(
      names: List.filled(n, ''),
      config: SitAndGoConfig.forPlayers(n),
      rng: rng,
      button: state['button']! as int,
      variant: variantOf(state),
    );
    final hands = (state['hands']! as List).cast<List<Object?>>();
    final humans = (state['humans']! as List).cast<int>().toSet();
    // People who turned their cards up after a hand: [hand, seat].
    final shows = {
      for (final s in (state['shows'] as List?) ?? const []) ((s as List)[0]! as int, s[1]! as int),
    };
    final history = <Doc>[];
    final canShow = <Set<int>>[];
    final holes = <Map<int, List<PlayingCard>>>[];
    final drawn = <Map<int, List<PlayingCard>>>[];
    final reads = TableReads(n);
    late PokerHand h;
    for (final (number, moves) in hands.indexed) {
      h = g.startHand();
      reads.startHand(h, g.handSeats);
      holes.add({
        for (final (k, p) in h.players.indexed) g.handSeats[k]: [...p.hole],
      });
      for (final m in moves.cast<List<Object?>>()) {
        advance(h);
        final move = toMove(MoveKind.values[m[0]! as int], m[1]! as int);
        reads.observe(h, g.handSeats, move);
        h.apply(move);
      }
      advance(h);
      drawn.add({
        for (final (k, p) in h.players.indexed)
          if (p.swapped != null) g.handSeats[k]: [...p.hole],
      });
      // People who lost a showdown keep their cards down unless they show
      // them; a person everyone folded to may show theirs. (Bots always
      // show at a showdown.)
      final seatOf = g.handSeats;
      final muck = {
        for (final k in h.muckable)
          if (humans.contains(seatOf[k])) k,
      };
      final winner = h.showable;
      final allowed = {
        for (final k in muck) seatOf[k],
        if (winner != null && humans.contains(seatOf[winner])) seatOf[winner],
      };
      canShow.add(allowed);
      final mucked = {
        for (final k in muck)
          if (!shows.contains((number, seatOf[k]))) k,
      };
      final showed =
          winner != null &&
          (allowed.contains(seatOf[winner])
              ? shows.contains((number, seatOf[winner]))
              : _showsOff(state, h, winner, seatOf[winner], number));
      if (h.result != null) {
        reads.endHand(h, seatOf, number: number + 1, mucked: mucked);
        if (showed) reads.reveal(h, seatOf, winner);
      }
      history.add({
        'board': [for (final c in h.board) '$c'],
        // Turned up at a showdown (or an all-in runout), and a winner who
        // chose to show. Mucked hands are sent for the phones' tables to
        // settle the pot, but never turned up.
        'shown': {
          for (final k in h.result?.shown.keys ?? const <int>[])
            '${seatOf[k]}': [for (final c in h.players[k].hole) '$c'],
          if (showed) '${seatOf[winner]}': [for (final c in h.players[winner].hole) '$c'],
        },
        if (mucked.isNotEmpty) 'mucked': [for (final k in mucked) seatOf[k]],
        if (showed) 'showed': [seatOf[winner]],
      });
      if (h.result != null) g.finishHand();
    }
    return PokerTable(g, h, state, history, holes, drawn, reads, canShow);
  }

  /// A bot everyone folded to turns its cards up now and then (the same on
  /// every replay; the shuffle's seed keeps it a surprise).
  static bool _showsOff(Doc state, PokerHand h, int i, int seat, int number) {
    final style = BotStyle.values.asNameMap()[((state['styles'] as List?) ?? const []).elementAtOrNull(seat)];
    if (style == null || state['showOff'] != true) return false;
    final roll = Random((state['seed']! as int) ^ (number * 7919 + seat * 131 + 17)).nextDouble();
    return roll < showOffChance(style, h, i);
  }

  static Move toMove(MoveKind kind, int amount) => switch (kind) {
    MoveKind.fold => const Move.fold(),
    MoveKind.check => const Move.check(),
    MoveKind.call => const Move.call(),
    MoveKind.raise => Move.raiseTo(amount),
    MoveKind.swap => Move.swap(amount),
  };

  /// Deals streets until someone has to act or the hand is over.
  static void advance(PokerHand h) {
    while (h.result == null && h.toAct == null) {
      h.nextStreet();
    }
  }

  @override
  int? turn(Doc state) {
    final t = replay(state);
    if (t.over) return null;
    final h = t.hand;
    return h.toAct == null ? null : t.seats[h.toAct!];
  }

  @override
  bool aside(Doc move) => move['kind'] == 'show';

  /// Turns your cards up after hand number [move]'s `hand` (0-based): you
  /// lost a showdown, or everyone folded to you.
  Doc _show(Doc state, int seat, Doc move) {
    final t = replay(state);
    final hand = move['hand'];
    if (hand is! int || hand < 0 || hand >= t.canShow.length || !t.canShow[hand].contains(seat)) {
      throw const MoveError('Nothing to show');
    }
    final shows = [...(state['shows'] as List?) ?? const []];
    if (shows.any((s) => (s as List)[0] == hand && s[1] == seat)) return state;
    return {
      ...state,
      'shows': [
        ...shows,
        [hand, seat],
      ],
    };
  }

  @override
  Doc play(Doc state, int seat, Doc move) {
    if (move['kind'] == 'show') return _show(state, seat, move);
    final t = replay(state);
    if (t.over) throw const MoveError('The game is over');
    final h = t.hand;
    final i = h.toAct;
    if (i == null || t.seats[i] != seat) throw const MoveError('Not your turn');
    final legal = h.legalMoves();
    final kind = MoveKind.values.asNameMap()[move['kind']];
    // More than you have is all in.
    final mask = move['amount'] is int ? move['amount']! as int : 0;
    final amount = min(mask, legal.maxRaiseTo);
    final ok = switch (kind) {
      MoveKind.fold => !legal.swap,
      MoveKind.check => legal.canCheck,
      MoveKind.call => !legal.canCheck,
      MoveKind.raise => legal.canRaise && amount >= legal.minRaiseTo && amount <= legal.maxRaiseTo,
      MoveKind.swap => legal.swap && mask >= 0 && mask < 32,
      null => false,
    };
    if (!ok) throw const MoveError("That move isn't allowed now");
    final hands = [
      for (final hand in (state['hands']! as List).cast<List<Object?>>()) [...hand.cast<List<Object?>>()],
    ];
    // A bot's move keeps its thinking time (percent) for the phones.
    final humans = (state['humans']! as List).cast<int>();
    final gone = (state['gone']! as List).cast<int>();
    final tempo = move['tempo'];
    final bot = !humans.contains(seat) || gone.contains(seat);
    hands.last.add([
      kind!.index,
      kind == MoveKind.raise ? amount : (kind == MoveKind.swap ? mask : 0),
      if (bot && tempo is int) tempo.clamp(0, 100),
    ]);
    // A person's hand folded for them (their clock ran out, or a bot holds
    // their seat while they're away): counted, for their phone to tell
    // them once they're back.
    final forThem = !bot && move['auto'] == true && !legal.swap;
    final forKind = switch (kind) {
      MoveKind.fold => 'af',
      MoveKind.check => 'ac',
      _ => 'ap',
    };
    List<int> oneMore(String key) => [
      for (final (i, n) in ((state[key] as List?)?.cast<int>() ?? List.filled(state['n']! as int, 0)).indexed)
        i == seat ? n + 1 : n,
    ];
    final next = {...state, 'hands': hands, if (forThem) forKind: oneMore(forKind)};
    // Hand over and the tournament isn't: deal the next one. A hand can
    // also finish with no moves at all (a short stack all in on the
    // blinds), so keep dealing until someone has to act.
    var after = replay(next);
    while (after.hand.result != null && !after.over) {
      hands.add([]);
      after = replay(next);
    }
    return next;
  }

  @override
  Result? result(Doc state) {
    final t = replay(state);
    if (!t.over) return null;
    return Result(winner: t.winner);
  }

  @override
  Doc autoMove(Doc state, int seat, Random rng) {
    final h = replay(state).hand;
    return {'kind': h.legalMoves().canCheck ? 'check' : 'fold', 'auto': true};
  }

  @override
  Doc botMove(Doc state, int seat, Doc bot, Random rng) {
    final t = replay(state);
    final difficulty = Difficulty.parse(bot['difficulty']);
    final d = PokerBot(
      style: styleAt(state, seat, bot),
      difficulty: difficulty,
      rng: rng,
    ).think(t.hand, reads: t.reads, seats: t.seats);
    return {'kind': d.move.kind.name, 'amount': d.move.amount, 'tempo': (d.tempo * 100).round()};
  }

  /// How the bot in [seat] plays: its hidden style (older matches: by look).
  static BotStyle styleAt(Doc state, int seat, Doc bot) {
    final styles = (state['styles'] as List?)?.cast<String>();
    if (styles != null && seat < styles.length) {
      return BotStyle.values.asNameMap()[styles[seat]] ?? BotStyle.shark;
    }
    return _lookStyles[bot['look']] ?? BotStyle.shark;
  }

  @override
  bool isOut(Doc state, int seat) => replay(state).places.containsKey(seat);

  @override
  Doc? leave(Doc state, int seat) => {
    ...state,
    'gone': {...(state['gone']! as List).cast<int>(), seat}.toList()..sort(),
  };

  @override
  Doc rejoin(Doc state, int seat) => {
    ...state,
    'gone': [...(state['gone']! as List).cast<int>()]..remove(seat),
  };

  @override
  Doc public(Doc state) {
    final t = replay(state);
    final hands = (state['hands']! as List).cast<List<Object?>>();
    return {
      'n': state['n'],
      'button': state['button'],
      'gone': state['gone'],
      if (state['game'] != null) 'game': state['game'],
      // Hands folded for each person while they were away (or out of time).
      if (state['af'] != null) 'af': state['af'],
      // Turns checked for them.
      if (state['ac'] != null) 'ac': state['ac'],
      // Calls and raises made for them (1.18.3; 'ac' had them before).
      if (state['ap'] != null) 'ap': state['ap'],
      'places': {for (final e in t.places.entries) '${e.key}': e.value},
      'simulated': t.simulated,
      // Once it's over, how each bot really played.
      if (t.over && state['styles'] is List)
        'styles': {
          for (final (i, s) in (state['styles']! as List).indexed)
            if (!t.humans.contains(i)) '$i': s,
        },
      'hands': [
        for (final (i, moves) in hands.indexed) {'moves': moves, ...t.history[i]},
      ],
    };
  }

  @override
  Doc? private(Doc state, int seat) {
    final t = replay(state);
    final hands = (state['hands']! as List).length;
    // This hand's cards and the last one's (a phone may still be showing it).
    return {
      'hands': {
        for (final i in [hands - 2, hands - 1])
          if (i >= 0 && t.holes[i][seat] != null) '$i': [for (final c in t.holes[i][seat]!) '$c'],
      },
      // Five-card draw: your cards since your swap.
      if (variantOf(state) == PokerVariant.draw)
        'drawn': {
          for (final i in [hands - 2, hands - 1])
            if (i >= 0 && t.drawn[i][seat] != null) '$i': [for (final c in t.drawn[i][seat]!) '$c'],
        },
    };
  }

  @override
  Duration show(Doc before, Doc after) {
    final a = (before['hands']! as List).cast<List<Object?>>();
    final b = (after['hands']! as List).cast<List<Object?>>();
    // Bots' moves as long as phones show them thinking, about a second
    // for anyone else's, a few for each new deal and showdown.
    var ms = (b.length - a.length) * 9000;
    for (var i = 0; i < b.length; i++) {
      final moves = b[i].cast<List<Object?>>();
      for (final m in moves.skip(i < a.length ? a[i].length : 0)) {
        ms += m.length > 2 ? onlineThinkMs((m[2]! as int) / 100) + 300 : 1100;
      }
    }
    return Duration(milliseconds: min(ms, 60000));
  }
}

/// A replayed tournament, with what was dealt (for [PokerGame.public] /
/// [PokerGame.private]).
class PokerTable {
  PokerTable(this.game, this.hand, Doc state, this.history, this.holes, this.drawn, this.reads, this.canShow)
    : humans = (state['humans']! as List).cast<int>().toSet(),
      seats = [for (final p in hand.players) p.seat] {
    final gone = (state['gone']! as List).cast<int>().toSet();
    // Over when one player has every chip, or no one left at the table is
    // a person (bots don't play on alone).
    final people = game.players.where(
      (p) => humans.contains(p.seat) && !gone.contains(p.seat) && p.stack > 0,
    );
    over = game.isOver || (hand.result != null && people.isEmpty);
    places = {
      for (final p in game.players)
        if (p.place != null) p.seat: p.place!,
    };
    simulated = over && !game.isOver;
    if (simulated) {
      // Nobody left to play for: the bots don't play it out. Rank who's
      // left by their chances: the bigger the stack, the likelier to
      // finish higher (a fair draw, the same on every replay).
      final order = rankByChances({
        for (final p in game.players.where((p) => p.stack > 0)) p.seat: p.stack,
      }, Random((state['seed']! as int) ^ game.handsPlayed));
      for (final (i, seat) in order.indexed) {
        places[seat] = i + 1;
      }
    }
  }

  /// Seats best first, drawn one place at a time with odds by stack.
  static List<int> rankByChances(Map<int, int> stacks, Random rng) {
    final left = {...stacks};
    final order = <int>[];
    while (left.isNotEmpty) {
      var pick = rng.nextInt(left.values.fold(0, (a, b) => a + b));
      final seat = left.keys.firstWhere((s) => (pick -= left[s]!) < 0);
      order.add(seat);
      left.remove(seat);
    }
    return order;
  }

  /// Finishing places so far, by table seat (everyone's once it's over).
  late final Map<int, int> places;

  /// It ended with only bots left, so they were ranked rather than played.
  late final bool simulated;

  final SitAndGo game;

  /// The last hand dealt (being played, or the final one).
  final PokerHand hand;

  /// PokerTable seat of each player in [hand].
  final List<int> seats;
  final Set<int> humans;
  late final bool over;

  /// Each hand's board and shown cards.
  final List<Doc> history;

  /// Hole cards per hand, by table seat.
  final List<Map<int, List<PlayingCard>>> holes;

  /// Five-card draw: each hand's cards after the swap, by table seat
  /// (those who've had theirs).
  final List<Map<int, List<PlayingCard>>> drawn;

  /// What the table has seen everyone do (the bots read it).
  final TableReads reads;

  /// Per hand: the seats that may still turn their cards up.
  final List<Set<int>> canShow;

  /// Who won (first place).
  int get winner => places.entries.firstWhere((e) => e.value == 1).key;
}
