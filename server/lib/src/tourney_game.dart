import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/names.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/tournament.dart';

import 'games.dart';
import 'store.dart';

/// The poker tournament with the party: the party (and its bots) and bots
/// to fill a field of 12, 18 or 27 at two to five tables, everyone on
/// 1,500 chips, the blinds up every few minutes on the clock. Every table
/// plays at once at its own pace ([Tournament]: the bots' moves worked out
/// at once, timed for the screen; a person's turn waits for them, 30
/// seconds). Tables break up and even out as players go, down to the
/// final table. The buy-in (500 or 5,000, or none) makes the pot with the
/// bots' (from the bank); the top three (four of 27) are paid by place.
///
/// The state: `t` (the [Tournament] with its secrets: shuffles and hole
/// cards), `seats` (the match's uids), `humans`, `bots` (the party's),
/// `game` (`draw`: five-card draw; absent: Hold'em), `field`, `together` (the party seated at one table), `level` (the
/// bots' difficulty), `left` (seats that left: they sit out).
///
/// Moves (all unversioned; `at` is the referee's time):
/// - `{k: act, table, no, kind, amount}`: your move in hand `no` at
///   `table` (a [MoveKind] name; `amount` to raise to);
/// - `{k: next, table, no}`: you've seen hand `no` at `table` played out
///   (Next hand, or its countdown ran out): once everyone still in there
///   who's at their phone has, the next hand is dealt at once rather than
///   when the last one's time on screen is up;
/// - `{k: back}`: back from sitting out (your clock ran out, or your phone
///   went quiet): dealt in again.
///
/// Phones see the tournament without its secrets ([public]); your own
/// cards come in `hands/{uid}` (`me`: {table, no, cards}) and, once you're
/// out, the hole cam (`cam`: each table's hand, cards by seat): live at
/// tables with no one still in to tell, else once the hand is over.
class TourneyGame extends ClockedGame {
  const TourneyGame();

  @override
  String get id => 'tourney';

  @override
  int get minPlayers => 2;

  /// The party's at most six (people and bots); the rest are bots.
  @override
  int get maxPlayers => 6;

  /// The buy-ins a host can pick (0: for fun), as the lounge's.
  static const buyIns = [0, 500, 5000];

  @override
  int stakeFor(int stake) => buyIns.contains(stake) ? stake : 0;

  /// How long the phones show the seat draw before the cards go out. The
  /// first hands are dealt with the draw (each table's bots play up to
  /// the first person's turn), timed to show from then: no phone has to
  /// ask for them.
  static const drawMs = 4000;

  static const _looks = ['cap', 'shades', 'fin', 'spiky'];

  @override
  Doc start(int players, Random rng, {required int first, required Set<int> humans, Doc options = const {}}) {
    final field = options['field'];
    final level = options['level'];
    return {
      'n': players,
      'humans': (humans.toList()..sort()),
      'field': tournamentFields.contains(field) ? field : tournamentPlayers,
      'together': options['seating'] == 'together',
      'level': const {'easy', 'normal', 'hard'}.contains(level) ? level : 'normal',
      'bots': List<Object?>.filled(players, null),
      'left': <int>[],
      'seed': wideSeed(rng),
      't': null,
      if (options['game'] == PokerVariant.draw.name) 'game': PokerVariant.draw.name,
    };
  }

  @override
  Doc withBots(Doc state, List<Object?> bots) => {...state, 'bots': bots};

  @override
  Doc seat(
    Doc state, {
    required List<String> seats,
    required List<String> names,
    required List<Doc?> avatars,
    required int now,
    required Random rng,
  }) {
    final humans = _humans(state);
    final partyBots = (state['bots']! as List).cast<Map<Object?, Object?>?>();
    final field = state['field']! as int;
    final taken = <String>{...names};
    final styles = [...BotStyle.values]..shuffle(rng);
    var k = 0;
    ({String name, String look, String style}) bot(String name, String? look) => (
      name: name,
      look: _looks.contains(look) ? look! : _looks[rng.nextInt(_looks.length)],
      style: styles[k++ % styles.length].name,
    );
    final bots = [
      for (var i = 0; i < seats.length; i++)
        if (!humans.contains(i)) bot(names[i], partyBots[i]?['look'] as String?),
    ];
    final pool = [...botNames.where((n) => !taken.contains(n))]..shuffle(rng);
    while (humans.length + bots.length < field && pool.isNotEmpty) {
      bots.add(bot(pool.removeLast(), null));
    }
    final t = Tournament.field(
      people: [for (final i in humans) (name: names[i], look: 'headband', id: seats[i], avatar: avatars[i])],
      bots: bots,
      rng: rng,
      now: now + drawMs,
      together: state['together'] == true,
      variant: PokerVariant.values.asNameMap()[state['game']] ?? PokerVariant.holdem,
    );
    t
      ..advance(now + drawMs, bot: _bots(state, rng), rng: rng)
      ..now = now;
    return {...state, 'seats': seats, 't': t.toJson()};
  }

  static List<int> _humans(Doc state) => (state['humans']! as List).cast<int>();
  static List<String> _seats(Doc state) => ((state['seats'] as List?) ?? const []).cast<String>();
  static Tournament _t(Doc state) => Tournament.fromJson((state['t']! as Map).cast<String, Object?>());

  static PokerBot Function(Entrant e) _bots(Doc state, Random rng) {
    final d = Difficulty.parse(state['level']);
    return (e) => PokerBot(style: e.botStyle, difficulty: d, rng: rng);
  }

  /// No person is still playing (each has left, or is out of chips): it
  /// plays straight through to the podium, rather than keep the party
  /// waiting on the bots.
  static bool _deserted(Doc state, Tournament t) {
    final left = ((state['left'] as List?) ?? const []).cast<int>();
    final seats = _seats(state);
    bool out(int i) => left.contains(i) || i >= seats.length || !(t.byId(seats[i])?.live ?? false);
    return _humans(state).every(out);
  }

  @override
  Doc? atTime(Doc state, int now, Random rng) {
    if (state['t'] == null) return null;
    final t = _t(state);
    if (t.over) return null;
    final bot = _bots(state, rng);
    var changed = t.advance(now, bot: bot, rng: rng, budget: 120);
    if (_deserted(state, t) && !t.over) {
      t.finishFast(bot: bot, rng: rng);
      changed = true;
    }
    return changed ? {...state, 't': t.toJson()} : null;
  }

  @override
  int? dueAt(Doc state) {
    if (state['t'] == null) return null;
    final t = _t(state);
    return t.over ? null : t.nextDue;
  }

  @override
  Doc seatsOut(Doc state, {required Set<int> left, required Set<int> away}) {
    if (state['t'] == null) return state;
    final t = _t(state);
    final seats = _seats(state);
    for (final i in _humans(state)) {
      final e = i < seats.length ? t.byId(seats[i]) : null;
      if (e == null) continue;
      e.left = left.contains(i);
      if (away.contains(i)) e.away = true;
    }
    return {...state, 'left': (left.toList()..sort()), 't': t.toJson()};
  }

  @override
  Doc play(Doc state, int seat, Doc move) {
    final t = _t(state);
    if (t.over) throw const MoveError('The tournament is over');
    final seats = _seats(state);
    final e = seat < seats.length ? t.byId(seats[seat]) : null;
    if (e == null) throw const MoveError("You're not in this tournament");
    final at = move['at'] is int ? move['at']! as int : t.now;
    switch (move['k']) {
      case 'act':
        final kind = MoveKind.values.asNameMap()[move['kind']];
        final table = move['table'], no = move['no'];
        if (kind == null || table is! int || no is! int) throw const MoveError('Send table, no and kind');
        final amount = move['amount'] is int ? move['amount']! as int : 0;
        try {
          t.act(
            e,
            table,
            no,
            kind,
            amount,
            time: at,
            bot: _bots(state, Random((state['seed']! as int) ^ at)),
          );
        } on TourneyError catch (x) {
          throw MoveError(x.message);
        }
      case 'next':
        final table = move['table'], no = move['no'];
        if (table is! int || no is! int) throw const MoveError('Send table and no');
        if (!t.next(e, table, no, time: at)) return state;
      case 'back':
        if (!e.live) return state;
        e
          ..away = false
          ..left = false;
      case 'tick':
        return state;
      default:
        throw const MoveError('Act, or say you are back');
    }
    return {...state, 't': t.toJson()};
  }

  @override
  Result? result(Doc state) {
    if (state['t'] == null) return null;
    final t = _t(state);
    if (!t.over) return null;
    final champ = t.champion;
    final seat = champ?.id == null ? -1 : _seats(state).indexOf(champ!.id!);
    return seat >= 0 && _humans(state).contains(seat) ? Result(winner: seat) : const Result();
  }

  @override
  Doc autoMove(Doc state, int seat, Random rng) => const {'k': 'tick'};

  @override
  Doc? leave(Doc state, int seat) => state;

  @override
  bool isOut(Doc state, int seat) {
    if (state['t'] == null) return false;
    final seats = _seats(state);
    return seat < seats.length && _t(state).byId(seats[seat])?.place != null;
  }

  @override
  Doc rejoin(Doc state, int seat) {
    if (state['t'] == null) return state;
    final t = _t(state);
    final seats = _seats(state);
    final e = seat < seats.length ? t.byId(seats[seat]) : null;
    if (e == null) return state;
    e
      ..left = false
      ..away = false;
    return {
      ...state,
      'left': [...((state['left'] as List?) ?? const []).cast<int>()]..remove(seat),
      't': t.toJson(),
    };
  }

  @override
  Doc public(Doc state) => {
    'field': state['field'],
    'together': state['together'],
    'level': state['level'],
    't': state['t'] == null ? null : _t(state).toJson(secret: false),
  };

  /// Your cards in your table's hand; once you're out, the hole cam.
  @override
  Doc? private(Doc state, int seat) {
    if (state['t'] == null) return null;
    final t = _t(state);
    final seats = _seats(state);
    final e = seat < seats.length ? t.byId(seats[seat]) : null;
    if (e == null) return null;
    final lh = t.tables[e.table].hand;
    final mine = e.live && lh != null && !lh.settled ? (lh.holes?[e.seat]) : null;
    final drawn = mine == null ? null : lh!.drawn?[e.seat];
    return {
      'me': mine == null ? null : {'table': e.table, 'no': lh!.no, 'cards': mine, 'drawn': ?drawn},
      'cam': e.live ? null : _cam(t),
    };
  }

  /// Every table's hand face up, for those out: live where nobody still in
  /// sits (nobody to tell), else once the hand's played out.
  static Doc _cam(Tournament t) {
    final cam = <String, Object?>{};
    for (var n = 0; n < t.tables.length; n++) {
      final lh = t.tables[n].hand;
      final holes = lh?.holes;
      if (lh == null || lh.settled || holes == null) continue;
      if (!lh.over && t.playersAt(n).any((x) => x.person)) continue;
      cam['$n'] = {
        'no': lh.no,
        'holes': {for (final h in holes.entries) '${h.key}': h.value},
        if (lh.drawn case final d?) 'drawn': {for (final h in d.entries) '${h.key}': h.value},
      };
    }
    return cam;
  }

  @override
  Map<int, int> payouts(Doc public, int stake, List<String> seats) {
    final j = public['t'];
    if (j is! Map) return const {};
    final t = Tournament.fromJson(j.cast<String, Object?>());
    final pool = stake * t.field;
    final out = <int, int>{};
    // Ended before the money: nobody has won anything yet, so whoever is
    // still in gets their buy-in back (as in every other game).
    final early = !t.over && t.prizeFor(pool, t.left) == 0;
    for (final (k, e) in t.standings.indexed) {
      if (!e.person || e.id == null) continue;
      final seat = seats.indexOf(e.id!);
      if (seat < 0) continue;
      final prize = early ? (e.live ? stake : 0) : t.prizeFor(pool, e.place ?? k + 1);
      if (prize > 0) out[seat] = prize;
    }
    return out;
  }
}
