import 'dart:math';

import '../cards.dart';

part 'deck_games.dart';

/// Refused: not allowed, or makes no sense.
class DeckError implements Exception {
  const DeckError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A card on the table: a playing card ('As', 'Td') or a joker ('XR' red,
/// 'XB' black); a second deck's cards end in '+' ('As+').
class TableCard {
  TableCard(this.token);

  final String token;

  bool get joker => token.startsWith('X');

  /// From the second deck.
  bool get second => token.endsWith('+');

  /// The playing card (null: a joker).
  late final PlayingCard? card = joker
      ? null
      : PlayingCard.parse(second ? token.substring(0, token.length - 1) : token);

  bool get red => joker ? token.startsWith('XR') : card!.suit.isRed;

  /// "the 7 of hearts", "a red joker".
  String get name => joker ? 'a ${red ? 'red' : 'black'} joker' : 'the ${cardName(card!)}';

  @override
  bool operator ==(Object other) => other is TableCard && other.token == token;

  @override
  int get hashCode => token.hashCode;

  @override
  String toString() => token;
}

List<String> _tokens(Iterable<TableCard> cards) => [for (final c in cards) c.token];
List<TableCard> _cards(Object? raw) => [for (final t in (raw as List?) ?? const []) TableCard('$t')];

/// A hand as every game shows one ([sortBySuit], or [sortByRank] with
/// [byRank]); a second deck's copy next to the first, jokers last.
List<TableCard> sortCards(Iterable<TableCard> cards, {bool byRank = false}) {
  final plain = {
    for (final c in cards)
      if (!c.joker) c.card!,
  };
  final order = byRank ? sortByRank(plain) : sortBySuit(plain);
  int at(TableCard c) => c.joker ? 1000 + (c.red ? 0 : 1) : order.indexOf(c.card!);
  return [...cards]..sort((a, b) {
    final d = at(a).compareTo(at(b));
    return d != 0 ? d : (a.second ? 1 : 0).compareTo(b.second ? 1 : 0);
  });
}

/// A Blackjack hand's best total (Aces 1 or 11, pictures 10); jokers and
/// face-down cards don't count.
int blackjackTotal(Iterable<TableCard?> cards) {
  var total = 0, aces = 0;
  for (final c in cards) {
    final r = c?.card?.rank;
    if (r == null) continue;
    if (r == 14) {
      aces++;
      total += 11;
    } else {
      total += min(r, 10);
    }
  }
  while (total > 21 && aces > 0) {
    total -= 10;
    aces--;
  }
  return total;
}

/// Hearts' points in [cards]: a heart is 1, the Queen of spades 13.
int heartsPoints(Iterable<TableCard> cards) => cards.fold(0, (sum, c) {
  final p = c.card;
  if (p == null) return sum;
  if (p.suit == Suit.hearts) return sum + 1;
  return p.suit == Suit.spades && p.rank == 12 ? sum + 13 : sum;
});

/// A card in the middle of the table, face up or down, and who put it
/// there (null: the dealer). In what a phone sees, [card] is null while
/// it's face down.
class BoardCard {
  BoardCard(this.card, {this.by, this.up = true});

  final TableCard? card;
  final String? by;
  bool up;

  Map<String, Object?> toJson({bool secret = true}) => {
    'c': secret || up ? card?.token : null,
    'by': ?by,
    'up': up,
  };

  static BoardCard fromJson(Object? j) {
    final m = (j as Map?) ?? const {};
    return BoardCard(
      m['c'] == null ? null : TableCard('${m['c']}'),
      by: m['by'] as String?,
      up: m['up'] != false,
    );
  }
}

/// Someone at the table: their hand (secret; the last card is the top of
/// the pile, for War), cards laid face up in front of them (melds, books,
/// a shown hand), the tricks they've taken, and cards on their way to
/// someone (Hearts' pass, until everyone has passed).
class DeckSeat {
  DeckSeat(this.id, this.name);

  final String id;
  String name;
  final hand = <TableCard>[];
  final shown = <List<TableCard>>[];
  final won = <TableCard>[];

  /// Taken face down (never shown to anyone).
  final wonDown = <TableCard>[];
  int tricks = 0;
  final passing = <TableCard>[];
  String? passTo;

  /// Left the party (online): cards stay until a new deal.
  bool gone = false;

  /// Sitting out: dealt nothing until the host deals them back in.
  bool out = false;

  bool get playing => !gone && !out;

  Map<String, Object?> toJson({bool secret = true}) => {
    'id': id,
    'name': name,
    if (secret) 'hand': _tokens(hand) else 'n': hand.length,
    'shown': [for (final g in shown) _tokens(g)],
    'won': _tokens(won),
    if (wonDown.isNotEmpty) 'wonDown': secret ? _tokens(wonDown) : wonDown.length,
    'tricks': tricks,
    if (passTo != null) ...{'passTo': passTo, 'passing': secret ? _tokens(passing) : passing.length},
    if (gone) 'gone': true,
    if (out) 'out': true,
  };

  static DeckSeat fromJson(Map<Object?, Object?> j) {
    final s = DeckSeat('${j['id']}', '${j['name'] ?? 'Player'}')
      ..tricks = (j['tricks'] as num?)?.toInt() ?? 0
      ..passTo = j['passTo'] as String?
      ..gone = j['gone'] == true
      ..out = j['out'] == true;
    s.hand.addAll(_cards(j['hand']));
    s.shown.addAll([for (final g in (j['shown'] as List?) ?? const []) _cards(g)]);
    s.won.addAll(_cards(j['won']));
    if (j['wonDown'] is List) s.wonDown.addAll(_cards(j['wonDown']));
    if (j['passing'] is List) s.passing.addAll(_cards(j['passing']));
    return s;
  }
}

/// A deck of cards on the table, standing in for a real one: the deck to
/// draw from, a face-up discard pile, cards put away face down (burns,
/// folds: the muck), the middle of the table (a board, a trick, the
/// house), and each player's hand, face-up cards and tricks. Online the
/// referee keeps it and each phone gets the public part ([public]) and
/// its own hand ([handDoc]).
///
/// The host deals ([DeckGame]s: how many each, what goes on the table)
/// and runs the dealer's moves (the flop, the house's card), collects and
/// shuffles; everyone moves their own cards. Ops (`{op, ...}`):
/// - dealer: `deal {game?, spec?, seats?, n?, up?, pile?}` (everything back,
///   shuffled, dealt from the seat after the last dealer) · `step` (the
///   game's next dealer move) · `burn` · `turn {n, down}` · `collect` ·
///   `shuffle` · `reshuffle` (the pile, all but its top, back into the
///   deck) · `flip {i}` (a card in the middle; also whoever played it)
/// - your own cards: `draw {n, up}` (an empty deck takes the pile back
///   first) · `take` (the pile's top) · `play {cards}` (into the middle) ·
///   `discard {cards}` · `muck {cards?}` (face down; all of them: fold) ·
///   `swap {cards}` (muck and draw as many) · `show {cards?}` (face up in
///   front of you; all: your hand) · `give {cards, to}` · `pass {cards, to}`
///   (handed over once everyone has passed) · `top {down}` (your top card
///   into the middle) · `takeBoard {into: won|hand}` (a trick; War's
///   cards to the bottom of your pile)
/// - this phone only (one phone passed round): `showAll`, `players {names}`
/// - `undo {last}`: the last move back, by whoever made it or the host,
///   if nobody has moved since ([moves] is still [last]).
///
/// Every op may carry an `id`: one already seen is ignored (a resend).
class DeckTable {
  DeckTable({this.seed = 0}) {
    _gather();
  }

  /// A table on this phone, with [names] at it.
  DeckTable.local(List<String> names, {int? seed}) : seed = seed ?? Random().nextInt(1 << 30) {
    for (final (i, n) in names.indexed) {
      seats.add(DeckSeat('p$i', n));
    }
    _gather();
  }

  /// Saved tables from before this format are started afresh.
  static const format = 2;
  static const undoDepth = 12;

  /// The shuffles' secret.
  int seed;

  /// The game being dealt ([DeckGame.id]; 'custom' for your own deal).
  String? game;

  /// Your own deal's settings {n, up, pile}.
  Map<String, Object?> custom = const {};

  DeckSpec spec = const DeckSpec();
  final seats = <DeckSeat>[];

  /// Face down; the last card is the top.
  List<TableCard> deck = [];

  /// Face up; the last card is the top.
  final discard = <TableCard>[];

  /// Put away face down: burns, folds, swapped cards, a deal's leftovers.
  final muck = <TableCard>[];

  /// The middle of the table, in the order put there.
  final board = <BoardCard>[];

  /// The next of the game's dealer moves ([DeckGame.steps]).
  int stage = 0;

  /// Deals so far, moves so far (undo included), shuffles so far.
  int deals = 0, moves = 0, shuffles = 0;

  /// Who dealt last (the dealer button); the next deal is the next seat's.
  String? dealer;

  /// After a deal with a pass (Hearts), until everyone has passed or
  /// someone plays.
  bool passPhase = false;

  /// What happened, newest last.
  final log = <String>[];

  final _undo = <Map<String, Object?>>[];
  final _seen = <String>[];

  DeckGame? get current => gameOf(game, custom);

  static DeckGame? gameOf(String? id, Map<Object?, Object?>? custom) => id == 'custom'
      ? DeckGame.custom(
          n: (custom?['n'] as num?)?.toInt() ?? 7,
          up: custom?['up'] == true,
          pile: (custom?['pile'] as num?)?.toInt() ?? 0,
        )
      : DeckGame.byId(id);

  DeckSeat? seat(String? id) {
    for (final s in seats) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<DeckSeat> get playing => [
    for (final s in seats)
      if (s.playing) s,
  ];

  String? get lastBy => _undo.isEmpty ? null : _undo.last['by'] as String?;
  String? get lastWhat => _undo.isEmpty ? null : _undo.last['what'] as String?;

  /// May [by] (a uid; null: this phone) undo the last move?
  bool mayUndo(String? by, {bool host = false}) =>
      _undo.isNotEmpty && (by == null || host || _undo.last['by'] == by);

  Random _rng(int salt) => Random((seed + moves * 7919 + salt * 104729) & 0x3fffffff);

  /// Every card back in the deck, shuffled.
  void _gather() {
    for (final s in seats) {
      s.hand.clear();
      s.shown.clear();
      s.won.clear();
      s.wonDown.clear();
      s.tricks = 0;
      s.passing.clear();
      s.passTo = null;
    }
    discard.clear();
    muck.clear();
    board.clear();
    deck = spec.cards()..shuffle(_rng(1));
    shuffles++;
    stage = 0;
    passPhase = false;
  }

  void _say(String s) {
    log.add(s);
    if (log.length > 30) log.removeAt(0);
  }

  /// The party's members sit at the table: newcomers get a seat, leavers'
  /// seats are marked gone (their cards stay till the next deal), names
  /// follow. True if anything changed.
  bool syncMembers(List<String> members, Map<String, String> names) {
    var changed = false;
    for (final m in members) {
      final name = names[m] ?? 'Player';
      final s = seat(m);
      if (s == null) {
        seats.add(DeckSeat(m, name));
        changed = true;
      } else {
        if (s.gone) {
          s.gone = false;
          changed = true;
        }
        if (s.name != name) {
          s.name = name;
          changed = true;
        }
      }
    }
    for (final s in seats) {
      if (!s.gone && !members.contains(s.id)) {
        s.gone = true;
        changed = true;
      }
    }
    return changed;
  }

  /// Applies [op] for [by] (a uid; null: this phone, which may do anything,
  /// for the seat named in `op['as']`). [host] deals and runs the table.
  void apply(Map<Object?, Object?> op, {String? by, bool host = true}) {
    final id = op['id'];
    if (id is String && _seen.contains(id)) return;
    final local = by == null;
    final who = by ?? op['as'] as String?;
    if (op['op'] == 'undo') {
      _undoMove(op, who, local || host);
    } else {
      final before = _state();
      final shuffled = shuffles;
      final String what;
      try {
        what = _move(op, who: who, host: local || host, local: local);
      } on DeckError {
        _restore(before);
        shuffles = shuffled;
        rethrow;
      }
      _say(what);
      _undo.add({'by': who, 'what': what, 'state': before});
      if (_undo.length > undoDepth) _undo.removeAt(0);
    }
    moves++;
    if (id is String) {
      _seen.add(id);
      if (_seen.length > 40) _seen.removeAt(0);
    }
  }

  static void _need(bool ok, String why) {
    if (!ok) throw DeckError(why);
  }

  void _undoMove(Map<Object?, Object?> op, String? who, bool host) {
    _need(_undo.isNotEmpty, 'Nothing to undo');
    _need(op['last'] == null || op['last'] == moves, 'Someone moved meanwhile: have another look');
    _need(host || _undo.last['by'] == who, 'Only whoever moved, or the host, can undo that');
    final u = _undo.removeLast();
    _restore((u['state']! as Map).cast<String, Object?>());
    _say('Undone: ${u['what']}');
  }

  String _name(String? id) => seat(id)?.name ?? 'Someone';

  TableCard _top() {
    _need(deck.isNotEmpty, 'The deck is empty');
    return deck.removeLast();
  }

  /// The pile (all but its top card) shuffled back in as a new deck.
  bool _refill() {
    if (discard.length < 2) return false;
    final top = discard.removeLast();
    deck = [...discard, ...deck]..shuffle(_rng(3));
    shuffles++;
    discard
      ..clear()
      ..add(top);
    return true;
  }

  /// A player's draw: an empty deck takes the pile back first.
  (TableCard, bool) _draw() {
    var refilled = false;
    if (deck.isEmpty) refilled = _refill();
    return (_top(), refilled);
  }

  /// [raw] (card tokens) out of [s]'s hand; nothing named: the whole hand
  /// if [all].
  List<TableCard> _pick(DeckSeat s, Object? raw, {bool all = false}) {
    if (raw == null || (raw is List && raw.isEmpty)) {
      _need(all, 'Pick some cards first');
      _need(s.hand.isNotEmpty, 'You have no cards');
      final h = [...s.hand];
      s.hand.clear();
      return h;
    }
    _need(raw is List, 'Which cards?');
    final want = [for (final t in raw as List) '$t'];
    _need(want.toSet().length == want.length, 'Which cards?');
    for (final t in want) {
      _need(s.hand.any((c) => c.token == t), 'That card isn\'t in your hand');
    }
    return [for (final t in want) s.hand.removeAt(s.hand.indexWhere((c) => c.token == t))];
  }

  static String _count(int n) => n == 1 ? 'a card' : '$n cards';
  static String _what(List<TableCard> cs) => cs.length == 1 ? cs.single.name : '${cs.length} cards';

  String _move(Map<Object?, Object?> op, {String? who, required bool host, required bool local}) {
    // The dealer's moves on one phone are nobody's in particular.
    final byDealer = local ? 'The dealer' : _name(who);
    void dealerOnly() => _need(host, 'Only the host deals and runs the table');
    DeckSeat me() {
      final s = seat(who);
      _need(s != null && !s.gone, 'You\'re not at the table');
      return s!;
    }

    switch (op['op']) {
      case 'deal':
        dealerOnly();
        return _deal(op, byDealer, local);
      case 'step':
        dealerOnly();
        final g = current;
        _need(g != null && stage < g.steps.length, 'Nothing more to deal: start a new hand');
        final step = g!.steps[stage];
        for (final sub in step.ops) {
          switch (sub['op']) {
            case 'burn':
              muck.add(_top());
            case 'turn':
              for (var i = 0; i < ((sub['n'] as int?) ?? 1); i++) {
                board.add(BoardCard(_top()));
              }
            case 'reveal':
              for (final b in board) {
                if (b.by == null) b.up = true;
              }
          }
        }
        if (!step.repeat) stage++;
        return '$byDealer ${step.done}';
      case 'burn':
        dealerOnly();
        muck.add(_top());
        return '$byDealer burned a card';
      case 'turn':
        dealerOnly();
        final n = ((op['n'] as num?)?.toInt() ?? 1).clamp(1, 10);
        final down = op['down'] == true;
        final cs = [for (var i = 0; i < n; i++) _top()];
        board.addAll([for (final c in cs) BoardCard(c, up: !down)]);
        return down
            ? '$byDealer put ${_count(n)} in the middle face down'
            : '$byDealer turned up ${_what(cs)}';
      case 'flip':
        final i = (op['i'] as num?)?.toInt() ?? -1;
        _need(i >= 0 && i < board.length, 'Which card?');
        final b = board[i];
        _need(host || (b.by != null && b.by == who), 'Only the host or whoever put it there can turn it');
        b.up = !b.up;
        return b.up
            ? '${local ? 'Turned up' : '${_name(who)} turned up'} ${b.card!.name}'
            : 'A card turned face down';
      case 'collect':
        dealerOnly();
        seats.removeWhere((s) => s.gone);
        _gather();
        return '$byDealer gathered the cards and shuffled';
      case 'shuffle':
        dealerOnly();
        deck.shuffle(_rng(2));
        shuffles++;
        return '$byDealer shuffled the deck';
      case 'reshuffle':
        dealerOnly();
        _need(_refill(), 'The pile has nothing to shuffle back');
        return '$byDealer shuffled the pile back into the deck';
      case 'draw':
        final s = me();
        final n = ((op['n'] as num?)?.toInt() ?? 1).clamp(1, 20);
        final up = op['up'] == true;
        var refilled = false;
        final got = <TableCard>[];
        for (var i = 0; i < n; i++) {
          final (c, r) = _draw();
          refilled |= r;
          got.add(c);
        }
        if (up) {
          if (s.shown.isEmpty) s.shown.add([]);
          s.shown.last.addAll(got);
        } else {
          s.hand.addAll(got);
        }
        final note = refilled ? ' (the pile became the new deck)' : '';
        return up ? '${s.name} took ${_what(got)}$note' : '${s.name} drew ${_count(n)}$note';
      case 'take':
        final s = me();
        _need(discard.isNotEmpty, 'The pile is empty');
        final c = discard.removeLast();
        s.hand.add(c);
        return '${s.name} took ${c.name} from the pile';
      case 'play':
        final s = me();
        _need(!seats.any((x) => x.passTo != null), 'Wait for everyone to pass first');
        final cs = _pick(s, op['cards']);
        board.addAll([for (final c in cs) BoardCard(c, by: s.id)]);
        passPhase = false;
        return '${s.name} played ${_what(cs)}';
      case 'discard':
        final s = me();
        final cs = _pick(s, op['cards']);
        discard.addAll(cs);
        return '${s.name} put ${_what(cs)} on the pile';
      case 'muck':
        final s = me();
        final all = op['cards'] == null || (op['cards'] is List && (op['cards']! as List).isEmpty);
        final cs = _pick(s, op['cards'], all: true);
        muck.addAll(cs);
        return all ? '${s.name} folded' : '${s.name} put ${_count(cs.length)} away face down';
      case 'swap':
        final s = me();
        final cs = _pick(s, op['cards']);
        muck.addAll(cs);
        var refilled = false;
        for (var i = 0; i < cs.length; i++) {
          final (c, r) = _draw();
          refilled |= r;
          s.hand.add(c);
        }
        return '${s.name} swapped ${_count(cs.length)}${refilled ? ' (the pile became the new deck)' : ''}';
      case 'show':
        final s = me();
        final all = op['cards'] == null || (op['cards'] is List && (op['cards']! as List).isEmpty);
        final cs = _pick(s, op['cards'], all: true);
        s.shown.add(cs);
        return all ? '${s.name} showed their hand' : '${s.name} laid down ${_what(cs)}';
      case 'give':
        final s = me();
        final to = seat(op['to'] as String?);
        _need(to != null && !to.gone && to != s, 'Give them to whom?');
        final cs = _pick(s, op['cards']);
        to!.hand.addAll(cs);
        return '${s.name} gave ${to.name} ${_count(cs.length)}';
      case 'pass':
        final s = me();
        _need(s.passTo == null, 'You\'ve passed already');
        final to = seat(op['to'] as String?);
        _need(to != null && to.playing && to != s, 'Pass them to whom?');
        final cs = _pick(s, op['cards']);
        s.passing.addAll(cs);
        s.passTo = to!.id;
        if (playing.every((x) => x.passTo != null)) {
          for (final x in playing) {
            seat(x.passTo)!.hand.addAll(x.passing);
          }
          for (final x in playing) {
            x.passing.clear();
            x.passTo = null;
          }
          passPhase = false;
          return '${s.name} passed ${_count(cs.length)}. Everyone has passed: the cards are in your hands';
        }
        return '${s.name} passed ${_count(cs.length)} to ${to.name}';
      case 'top':
        final s = me();
        _need(s.hand.isNotEmpty, 'You have no cards');
        final down = op['down'] == true;
        final c = s.hand.removeLast();
        board.add(BoardCard(c, by: s.id, up: !down));
        return down ? '${s.name} put a card down' : '${s.name} turned ${c.name}';
      case 'takeBoard':
        final s = me();
        _need(board.isNotEmpty, 'Nothing in the middle');
        final cs = [for (final b in board) b.card!];
        final up = [for (final b in board) b.up];
        board.clear();
        if (op['into'] == 'hand') {
          s.hand.insertAll(0, cs);
          return '${s.name} took ${_count(cs.length)}';
        }
        for (final (i, c) in cs.indexed) {
          (up[i] ? s.won : s.wonDown).add(c);
        }
        s.tricks++;
        return '${s.name} took the trick';
      case 'showAll':
        _need(local, 'Everyone shows their own hand');
        final who = [
          for (final s in playing)
            if (s.hand.isNotEmpty) s,
        ];
        _need(who.isNotEmpty, 'Nobody has cards');
        for (final s in who) {
          s.shown.add([...s.hand]);
          s.hand.clear();
        }
        return 'Everyone showed their hand';
      case 'players':
        _need(local, 'Your party sits at the table');
        final names = [
          for (final n in (op['names'] as List?) ?? const [])
            if ('$n'.trim().isNotEmpty) '$n'.trim(),
        ];
        _need(names.isNotEmpty && names.length <= 10, 'One to ten players');
        for (final (i, n) in names.indexed) {
          if (i < seats.length) {
            seats[i].name = n;
          } else {
            var k = seats.length;
            while (seat('p$k') != null) {
              k++;
            }
            seats.add(DeckSeat('p$k', n));
          }
        }
        while (seats.length > names.length) {
          final s = seats.removeLast();
          muck.addAll([...s.hand, ...s.passing, for (final g in s.shown) ...g, ...s.won, ...s.wonDown]);
          if (dealer == s.id) dealer = null;
        }
        return 'Players: ${names.join(', ')}';
      default:
        throw const DeckError('Unknown move');
    }
  }

  String _deal(Map<Object?, Object?> op, String dealerName, bool local) {
    final id = (op['game'] as String?) ?? game ?? 'custom';
    final newCustom = id == 'custom'
        ? {
            'n': ((op['n'] as num?)?.toInt() ?? (custom['n'] as int?) ?? 7).clamp(0, 54),
            'up': op['up'] as bool? ?? custom['up'] == true,
            'pile': ((op['pile'] as num?)?.toInt() ?? (custom['pile'] as int?) ?? 0).clamp(0, 1),
          }
        : const <String, Object?>{};
    final g = gameOf(id, newCustom);
    _need(g != null, 'Which game?');
    if (op['spec'] != null) {
      spec = DeckSpec.fromJson(op['spec']);
    } else if (id != game) {
      spec = g!.spec;
    }
    final ins = op['seats'];
    if (ins is List) {
      final want = {for (final x in ins) '$x'};
      for (final s in seats) {
        s.out = !want.contains(s.id);
      }
    }
    seats.removeWhere((s) => s.gone);
    game = id;
    custom = newCustom;
    _gather();
    final players = playing;
    _need(players.isNotEmpty, 'Nobody to deal to');
    // The deal goes round: the seat after the last dealer deals.
    final last = players.indexWhere((s) => s.id == dealer);
    final from = (last + 1) % players.length;
    dealer = players[from].id;
    final n = g!.count(players.length, deck.length);
    final extra = g.startPile + (g.house ? 2 : 0);
    _need(
      n * players.length + extra <= deck.length,
      'Not enough cards: $n each for ${players.length} is ${n * players.length + extra}, the deck has ${deck.length}',
    );
    for (var r = 0; r < n; r++) {
      for (var k = 1; k <= players.length; k++) {
        final s = players[(from + k) % players.length];
        final c = deck.removeLast();
        if (g.dealUp) {
          if (s.shown.isEmpty) s.shown.add([]);
          s.shown.first.add(c);
        } else {
          s.hand.add(c);
        }
      }
    }
    // The whole deck dealt: what's left over is set aside.
    if (g.fixed == null && g.each(players.length) == 0) {
      muck.addAll(deck);
      deck.clear();
    }
    if (g.house) {
      board
        ..add(BoardCard(deck.removeLast()))
        ..add(BoardCard(deck.removeLast(), up: false));
    }
    for (var i = 0; i < g.startPile; i++) {
      discard.add(deck.removeLast());
    }
    deals++;
    passPhase = g.pass > 0;
    final who = local ? _name(dealer) : dealerName;
    if (n == 0) return '$who shuffled a fresh deck';
    return '$who dealt ${g.name}: $n each';
  }

  // --- Saving --------------------------------------------------------------

  /// What undo puts back.
  Map<String, Object?> _state() => {
    'game': game,
    'custom': custom,
    'spec': spec.toJson(),
    'seats': [for (final s in seats) s.toJson()],
    'deck': _tokens(deck),
    'discard': _tokens(discard),
    'muck': _tokens(muck),
    'board': [for (final b in board) b.toJson()],
    'stage': stage,
    'deals': deals,
    'dealer': dealer,
    'passPhase': passPhase,
  };

  void _restore(Map<Object?, Object?> j) {
    game = j['game'] as String?;
    custom = ((j['custom'] as Map?) ?? const {}).cast<String, Object?>();
    spec = DeckSpec.fromJson(j['spec']);
    seats
      ..clear()
      ..addAll([for (final s in (j['seats'] as List?) ?? const []) DeckSeat.fromJson(s as Map)]);
    deck = _cards(j['deck']);
    discard
      ..clear()
      ..addAll(_cards(j['discard']));
    muck
      ..clear()
      ..addAll(_cards(j['muck']));
    board
      ..clear()
      ..addAll([for (final b in (j['board'] as List?) ?? const []) BoardCard.fromJson(b)]);
    stage = (j['stage'] as num?)?.toInt() ?? 0;
    deals = (j['deals'] as num?)?.toInt() ?? 0;
    dealer = j['dealer'] as String?;
    passPhase = j['passPhase'] == true;
  }

  /// Everything (the referee's secret copy, or this phone's save).
  Map<String, Object?> toJson() => {
    ..._state(),
    'v': format,
    'seed': seed,
    'moves': moves,
    'shuffles': shuffles,
    'log': [...log],
    'undo': [..._undo],
    'seen': [..._seen],
  };

  /// A saved table; null if it's from before [format].
  static DeckTable? fromJson(Map<Object?, Object?> j) {
    if (j['v'] != format) return null;
    final t = DeckTable(seed: (j['seed'] as num?)?.toInt() ?? 0);
    t._restore(j);
    t.moves = (j['moves'] as num?)?.toInt() ?? 0;
    t.shuffles = (j['shuffles'] as num?)?.toInt() ?? 0;
    t.log.addAll([for (final s in (j['log'] as List?) ?? const []) '$s']);
    t._undo.addAll([for (final u in (j['undo'] as List?) ?? const []) (u as Map).cast<String, Object?>()]);
    t._seen.addAll([for (final s in (j['seen'] as List?) ?? const []) '$s']);
    return t;
  }

  /// What everyone may see: no hand, no card face down, no deck order.
  Map<String, Object?> public() => {
    'game': game,
    'custom': custom,
    'spec': spec.toJson(),
    'seats': [for (final s in seats) s.toJson(secret: false)],
    'deck': deck.length,
    'discard': _tokens(discard),
    'muck': muck.length,
    'board': [for (final b in board) b.toJson(secret: false)],
    'stage': stage,
    'deals': deals,
    'dealer': dealer,
    'passPhase': passPhase,
    'moves': moves,
    'shuffles': shuffles,
    'log': [...log],
    if (_undo.isNotEmpty) 'last': {'by': lastBy, 'what': lastWhat},
  };

  /// [id]'s own cards: their hand and any they're passing.
  Map<String, Object?> handDoc(String id) {
    final s = seat(id);
    return {
      'cards': _tokens(s?.hand ?? const []),
      if (s?.passTo != null) ...{'passing': _tokens(s!.passing), 'passTo': s.passTo},
    };
  }
}

/// A seat as a phone sees it: how many cards they hold, not which.
class SeatView {
  SeatView.fromJson(Map<Object?, Object?> j)
    : id = '${j['id']}',
      name = '${j['name'] ?? 'Player'}',
      count = (j['n'] as num?)?.toInt() ?? ((j['hand'] as List?)?.length ?? 0),
      shown = [for (final g in (j['shown'] as List?) ?? const []) _cards(g)],
      won = _cards(j['won']),
      wonDown = j['wonDown'] is List ? (j['wonDown'] as List).length : (j['wonDown'] as num?)?.toInt() ?? 0,
      tricks = (j['tricks'] as num?)?.toInt() ?? 0,
      passing = j['passing'] is List ? (j['passing'] as List).length : (j['passing'] as num?)?.toInt() ?? 0,
      passTo = j['passTo'] as String?,
      gone = j['gone'] == true,
      out = j['out'] == true;

  final String id, name;
  final int count;
  final List<List<TableCard>> shown;
  final List<TableCard> won;
  final int wonDown, tricks;

  /// Cards set aside to pass (and to whom).
  final int passing;
  final String? passTo;
  final bool gone, out;

  bool get playing => !gone && !out;
  bool get passed => passTo != null;
}

/// The table as a phone sees it ([DeckTable.public]).
class DeckView {
  DeckView.fromJson(Map<Object?, Object?> j)
    : gameId = j['game'] as String?,
      game = DeckTable.gameOf(j['game'] as String?, j['custom'] as Map?),
      spec = DeckSpec.fromJson(j['spec']),
      seats = [for (final s in (j['seats'] as List?) ?? const []) SeatView.fromJson(s as Map)],
      deckLeft = (j['deck'] is List ? (j['deck'] as List).length : (j['deck'] as num?)?.toInt()) ?? 0,
      discard = _cards(j['discard']),
      muck = j['muck'] is List ? (j['muck'] as List).length : (j['muck'] as num?)?.toInt() ?? 0,
      board = [for (final b in (j['board'] as List?) ?? const []) BoardCard.fromJson(b)],
      stage = (j['stage'] as num?)?.toInt() ?? 0,
      deals = (j['deals'] as num?)?.toInt() ?? 0,
      dealer = j['dealer'] as String?,
      passPhase = j['passPhase'] == true,
      moves = (j['moves'] as num?)?.toInt() ?? 0,
      shuffles = (j['shuffles'] as num?)?.toInt() ?? 0,
      log = [for (final s in (j['log'] as List?) ?? const []) '$s'],
      lastBy = (j['last'] as Map?)?['by'] as String?,
      lastWhat = (j['last'] as Map?)?['what'] as String?;

  /// Nothing yet (before the first read).
  DeckView.empty() : this.fromJson(const {});

  final String? gameId;
  final DeckGame? game;
  final DeckSpec spec;
  final List<SeatView> seats;
  final int deckLeft;
  final List<TableCard> discard;
  final int muck;
  final List<BoardCard> board;
  final int stage, deals;
  final String? dealer;
  final bool passPhase;
  final int moves, shuffles;
  final List<String> log;

  /// The last move (undo's), and whose.
  final String? lastBy, lastWhat;

  bool get dealt => deals > 0;

  SeatView? seat(String? id) {
    for (final s in seats) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<SeatView> get playing => [
    for (final s in seats)
      if (s.playing) s,
  ];

  /// The dealer's next move (the flop), null when there's none left.
  DealerStep? get nextStep {
    final g = game;
    if (g == null || !dealt || stage >= g.steps.length) return null;
    return g.steps[stage];
  }

  /// Seats still to pass (Hearts).
  List<SeatView> get toPass => [
    for (final s in playing)
      if (!s.passed) s,
  ];

  /// The seat [n] places after [id] among those playing (left: 1).
  SeatView? after(String id, int n) {
    final p = playing;
    final i = p.indexWhere((s) => s.id == id);
    if (i < 0 || p.length < 2) return null;
    return p[(i + n) % p.length];
  }
}
