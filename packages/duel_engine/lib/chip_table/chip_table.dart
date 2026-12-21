import 'dart:math';

/// Refused: not allowed, or makes no sense.
class ChipError implements Exception {
  const ChipError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One colour of chip and what it's worth.
class ChipKind {
  const ChipKind(this.color, this.value);

  /// A colour name the app knows how to paint ([chipColors]).
  final String color;
  final int value;

  Map<String, Object?> toJson() => {'color': color, 'value': value};
  static ChipKind fromJson(Map<Object?, Object?> j) =>
      ChipKind('${j['color'] ?? 'white'}', (j['value'] as num?)?.toInt() ?? 1);
}

/// The colours a chip can be, in the order the setup offers them.
const chipColors = ['white', 'red', 'blue', 'green', 'black', 'purple', 'yellow', 'orange', 'pink', 'grey'];

/// A ready-made chip set and starting stack.
class ChipPreset {
  const ChipPreset(this.name, this.chips, this.start);
  final String name;
  final List<ChipKind> chips;
  final int start;
}

const chipPresets = [
  ChipPreset('Home game', [
    ChipKind('white', 1),
    ChipKind('red', 5),
    ChipKind('blue', 10),
    ChipKind('green', 25),
    ChipKind('black', 100),
  ], 500),
  ChipPreset('Casino', [
    ChipKind('white', 1),
    ChipKind('red', 5),
    ChipKind('green', 25),
    ChipKind('black', 100),
    ChipKind('purple', 500),
  ], 1000),
  ChipPreset('Tournament', [
    ChipKind('green', 25),
    ChipKind('black', 100),
    ChipKind('purple', 500),
    ChipKind('yellow', 1000),
  ], 10000),
  ChipPreset('Pennies', [
    ChipKind('white', 1),
    ChipKind('red', 2),
    ChipKind('blue', 5),
    ChipKind('green', 10),
  ], 100),
];

/// Starting stacks the setup offers.
const startingStacks = [100, 200, 500, 1000, 1500, 2000, 5000, 10000];

/// Someone at the table: their stack, what they've put in front of them
/// this round ([bet]), and what they've bought in for (to settle up).
class ChipSeat {
  ChipSeat({
    required this.id,
    required this.name,
    this.uid,
    this.stack = 0,
    this.bet = 0,
    this.bought = 0,
    this.gone = false,
  });

  final String id;
  String name;

  /// A party member's seat (online): theirs to bet from. Null: someone at
  /// the table without the app (the host moves their chips; a member may
  /// claim it: "that's me").
  String? uid;
  int stack, bet, bought;

  /// Left the party (online): chips stay on the table until they come back
  /// or the host takes the seat away.
  bool gone;

  /// What they'd walk away with now, less what they bought in for.
  int get net => stack + bet - bought;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'uid': ?uid,
    'stack': stack,
    'bet': bet,
    'bought': bought,
    if (gone) 'gone': true,
  };

  static ChipSeat fromJson(Map<Object?, Object?> j) => ChipSeat(
    id: '${j['id']}',
    name: '${j['name'] ?? 'Player'}',
    uid: j['uid'] as String?,
    stack: (j['stack'] as num?)?.toInt() ?? 0,
    bet: (j['bet'] as num?)?.toInt() ?? 0,
    bought: (j['bought'] as num?)?.toInt() ?? 0,
    gone: j['gone'] == true,
  );
}

/// [total] shared between [ways] winners in whole [unit]s (the smallest
/// chip): everyone gets the same, and the chips left over go one each to
/// the first winners (in the order given), as at a real table.
List<int> splitShares(int total, int ways, {int unit = 1}) {
  if (ways <= 0) return const [];
  final u = max(1, unit);
  final units = total ~/ u;
  final rest = total - units * u;
  return [
    for (var i = 0; i < ways; i++) (units ~/ ways + (i < units % ways ? 1 : 0)) * u + (i == 0 ? rest : 0),
  ];
}

/// A stack of [amount] as chips of [kinds] (any order), biggest first: some
/// of every smaller colour kept back for betting, the rest in the biggest
/// that fit, as players stack them. Returns (kind, count) pairs, biggest
/// first, and whatever no chip is small enough for.
(List<(ChipKind, int)>, int) breakDown(int amount, List<ChipKind> kinds) {
  final sorted = [...kinds]..sort((a, b) => a.value.compareTo(b.value));
  if (sorted.isEmpty || amount <= 0) return (const [], max(0, amount));
  final counts = {for (final k in sorted) k: 0};
  var left = amount;
  // Small change first: up to a handful of each smaller chip, so a stack
  // shows every colour it can bet with.
  for (final k in sorted.take(sorted.length - 1)) {
    final keep = min(left ~/ k.value, max(0, min(5, amount ~/ (k.value * sorted.length * 2))));
    counts[k] = keep;
    left -= keep * k.value;
  }
  for (final k in sorted.reversed) {
    final n = left ~/ k.value;
    counts[k] = counts[k]! + n;
    left -= n * k.value;
  }
  return ([for (final k in sorted.reversed) (k, counts[k]!)], left);
}

/// The chips on a table for a real game (poker, mostly) played with a real
/// deck: everyone's stack, bets in front of each player, the pot in the
/// middle. One phone in the middle of the table, or the party's table on
/// the referee (`chips/{party}`), which applies the same [apply].
///
/// Ops (`p`: a seat's id, `n`: an amount):
/// - `{op: setup, chips, start, players: [{name, uid?}]}`: a new game.
/// - `{op: bet, p, n}` stack → bet · `{op: back, p}` the bet back ·
///   `{op: ante, n}` everyone puts in [n].
/// - `{op: gather, p?}` bets → pot (one seat's, or all).
/// - `{op: win, p}` the pot and the bets to one · `{op: split, ps}` shared
///   (odd chips from the dealer's left) · `{op: take, p, n}` part of the
///   pot (side pots).
/// - `{op: topup, p, n}` more chips from the bank (counted as bought) ·
///   `{op: set, p, n}` fix a stack · `{op: add, name}` · `{op: remove, p}` ·
///   `{op: rename, p, name}` · `{op: chips, chips}` · `{op: button, p}` ·
///   `{op: reset}` everyone back to the starting stack · `{op: adopt, p}`
///   a member claims a seat with no phone (theirs, if they've done nothing
///   at their own yet, goes).
/// - `{op: undo, last}`: puts back the last move, if [moves] is still
///   [last] (nobody moved meanwhile).
///
/// Any op may carry an `id`: one already applied is ignored (a phone's
/// resend after a lost answer).
class ChipTable {
  ChipTable({List<ChipKind>? chips, this.start = 500}) : chips = chips ?? [...chipPresets.first.chips];

  List<ChipKind> chips;
  int start;
  final List<ChipSeat> seats = [];
  int pot = 0;

  /// The dealer button's seat, if anyone set it; it moves on after a pot
  /// is paid.
  String? button;

  /// Moves so far (never goes back, undo included).
  int moves = 0;
  int _next = 0;

  /// What happened, newest last.
  final List<String> log = [];

  /// The last moves' tables before them, for undo: {by, what, at, state}.
  final List<Map<String, Object?>> _undo = [];

  /// Recent op ids.
  final List<String> _seen = [];

  static const undoDepth = 12;

  /// The smallest chip.
  int get unit => chips.isEmpty ? 1 : chips.map((c) => c.value).reduce(min);

  /// The biggest bet in front of anyone.
  int get highBet => seats.fold(0, (a, s) => max(a, s.bet));

  /// Everything in the middle: the pot and every bet.
  int get middle => pot + seats.fold(0, (a, s) => a + s.bet);

  int get total => middle + seats.fold(0, (a, s) => a + s.stack);

  /// What [s] needs to put in to match the biggest bet.
  int toCall(ChipSeat s) => min(s.stack, max(0, highBet - s.bet));

  ChipSeat? seat(String? id) => seats.where((s) => s.id == id).firstOrNull;
  ChipSeat? seatOf(String? uid) => uid == null ? null : seats.where((s) => s.uid == uid).firstOrNull;

  /// Who made the last move (undo's owner), and what it was.
  String? get lastBy => _undo.isEmpty ? null : _undo.last['by'] as String?;
  String? get lastWhat => _undo.isEmpty ? null : _undo.last['what'] as String?;
  bool get canUndo => _undo.isNotEmpty;

  /// May [by] (a uid; null: this phone) undo the last move?
  bool mayUndo(String? by, {bool host = true}) =>
      _undo.isNotEmpty && (by == null || host || _undo.last['by'] == by);

  /// May [by] move [s]'s chips? Your own; the host (the banker) anyone's,
  /// those without a phone too.
  bool mayMove(ChipSeat s, String? by, {bool host = true}) => by == null || host || s.uid == by;

  void _say(String s) {
    log.add(s);
    if (log.length > 30) log.removeAt(0);
  }

  String _fmt(int v) => '$v'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

  ChipSeat _addSeat(String name, {String? uid}) {
    final s = ChipSeat(id: uid ?? 's${_next++}', name: name, uid: uid, stack: start, bought: start);
    seats.add(s);
    return s;
  }

  /// Online: seats follow the party's [members] (new ones sit down with the
  /// starting stack; leavers' seats stay, marked gone, until they come
  /// back), names follow theirs. True if anything changed.
  bool syncMembers(List<String> members, Map<String, String> names) {
    final before = '${_core()}';
    for (final s in seats) {
      if (s.uid == null) continue;
      s.gone = !members.contains(s.uid);
      final n = names[s.uid];
      if (n != null && n.isNotEmpty) s.name = n;
    }
    if (seats.isNotEmpty || moves > 0) {
      for (final m in members) {
        if (seatOf(m) != null) continue;
        // The host typed them in before they joined: that seat is theirs.
        final name = (names[m] ?? '').trim().toLowerCase();
        final typed = seats.where((s) => s.uid == null && s.name.trim().toLowerCase() == name).firstOrNull;
        if (name.isNotEmpty && typed != null) {
          typed.uid = m;
          _say('${names[m]} took their seat');
        } else {
          _addSeat(names[m] ?? 'Player', uid: m);
          _say('${names[m] ?? 'Someone'} sat down with ${_fmt(start)}');
        }
      }
    }
    return '${_core()}' != before;
  }

  /// Applies [op] for [by] (a party member's uid; null: this phone, which
  /// may do anything). [host] may fix anyone's chips and start over.
  void apply(Map<Object?, Object?> op, {String? by, bool host = true}) {
    final id = op['id'];
    if (id is String && _seen.contains(id)) return;
    void need(bool ok, String why) {
      if (!ok) throw ChipError(why);
    }

    int amount() {
      final n = op['n'];
      need(n is num && n.toInt() > 0, 'How much?');
      return (n! as num).toInt();
    }

    ChipSeat who([String key = 'p']) {
      final s = seat(op[key] as String?);
      need(s != null, 'They\'re not at the table');
      return s!;
    }

    ChipSeat mine([String key = 'p']) {
      final s = who(key);
      need(mayMove(s, by, host: host), 'Only ${s.name} or the host can move those chips');
      return s;
    }

    final kind = op['op'];
    if (kind == 'undo') {
      need(_undo.isNotEmpty, 'Nothing to undo');
      need(op['last'] == null || op['last'] == moves, 'Someone moved meanwhile: have another look');
      need(mayUndo(by, host: host), 'Only whoever moved, or the host, can undo that');
      final u = _undo.removeLast();
      _restore((u['state']! as Map).cast<String, Object?>());
      moves++;
      _say('Undone: ${u['what']}');
      _remember(id);
      return;
    }
    final snapshot = _core();
    String? what;
    // The banker's moves (the pot, the button, top-ups): the host's.
    final boss = by == null || host;
    switch (kind) {
      case 'setup':
        need(boss, 'Only the host can start a new game');
        final raw = op['chips'];
        if (raw is List && raw.isNotEmpty) {
          chips = [for (final c in raw) ChipKind.fromJson(c as Map)];
        }
        _checkChips();
        final st = op['start'];
        if (st is num && st > 0) start = st.toInt();
        seats.clear();
        pot = 0;
        button = null;
        for (final p in (op['players'] as List?) ?? const []) {
          if (p is Map) {
            _addSeat('${p['name'] ?? 'Player'}'.trim(), uid: p['uid'] as String?);
          } else {
            _addSeat('$p'.trim());
          }
        }
        _undo.clear();
        _say('New game: ${_fmt(start)} each');
      case 'bet':
        final s = mine();
        final n = amount();
        need(n <= s.stack, '${s.name} has only ${_fmt(s.stack)}');
        s.stack -= n;
        s.bet += n;
        what = '${s.name} bet ${_fmt(n)}';
      case 'back':
        final s = mine();
        need(s.bet > 0, 'No bet to take back');
        what = '${s.name} took back ${_fmt(s.bet)}';
        s.stack += s.bet;
        s.bet = 0;
      case 'ante':
        need(boss, 'Only the host can take antes');
        final n = amount();
        var any = false;
        for (final s in seats) {
          if (s.gone || s.stack <= 0) continue;
          final put = min(n, s.stack);
          s.stack -= put;
          s.bet += put;
          any = true;
        }
        need(any, 'Nobody has chips');
        what = 'Everyone put in ${_fmt(n)}';
      case 'gather':
        final only = op['p'] == null ? null : who();
        need(boss || (only != null && mayMove(only, by, host: host)), 'Only the host collects the bets');
        final moving = only == null ? seats : [only];
        final sum = moving.fold(0, (a, s) => a + s.bet);
        need(sum > 0, 'No bets to collect');
        for (final s in moving) {
          s.bet = 0;
        }
        pot += sum;
        what = only == null ? 'Bets into the pot: ${_fmt(pot)}' : '${only.name}\'s ${_fmt(sum)} into the pot';
      case 'win':
        need(boss, 'Only the host pays the pot');
        final s = who();
        final sum = _collect();
        need(sum > 0, 'The pot is empty');
        s.stack += sum;
        pot = 0;
        _moveButton();
        what = '${s.name} won ${_fmt(sum)}';
      case 'split':
        need(boss, 'Only the host pays the pot');
        final ids = [for (final p in (op['ps'] as List?) ?? const []) '$p'];
        final winners = [
          for (final s in _fromButton())
            if (ids.contains(s.id)) s,
        ];
        need(winners.isNotEmpty && winners.length == ids.toSet().length, 'Who\'s sharing it?');
        final sum = _collect();
        need(sum > 0, 'The pot is empty');
        final shares = splitShares(sum, winners.length, unit: unit);
        for (final (i, s) in winners.indexed) {
          s.stack += shares[i];
        }
        pot = 0;
        _moveButton();
        what = winners.length == 1
            ? '${winners.first.name} won ${_fmt(sum)}'
            : 'Split ${_fmt(sum)}: ${[for (final (i, s) in winners.indexed) '${s.name} ${_fmt(shares[i])}'].join(', ')}';
      case 'take':
        need(boss, 'Only the host pays the pot');
        final s = who();
        final n = amount();
        _collect();
        need(n <= pot, 'The pot has only ${_fmt(pot)}');
        pot -= n;
        s.stack += n;
        what = '${s.name} took ${_fmt(n)} from the pot';
      case 'topup':
        need(boss, 'Only the host can top up');
        final s = who();
        final n = amount();
        s.stack += n;
        s.bought += n;
        what = '${s.name} topped up ${_fmt(n)}';
      case 'set':
        need(by == null || host, 'Only the host can change a stack');
        final s = who();
        final n = op['n'];
        need(n is num && n >= 0, 'How much?');
        s.stack = (n! as num).toInt();
        what = '${s.name} now has ${_fmt(s.stack)}';
      case 'add':
        need(by == null || host, 'Only the host can add players');
        final name = '${op['name'] ?? ''}'.trim();
        need(name.isNotEmpty, 'What\'s their name?');
        need(seats.length < 12, 'That\'s a full table');
        _addSeat(name);
        what = '$name sat down with ${_fmt(start)}';
      case 'remove':
        need(by == null || host, 'Only the host can take a seat away');
        final s = who();
        pot += s.bet;
        seats.remove(s);
        if (button == s.id) button = null;
        what = '${s.name} left with ${_fmt(s.stack)}';
      case 'adopt':
        // A seat with no phone is yours ("that's me"): the one you were
        // given as you joined goes, if nothing has happened at it.
        need(by != null, 'Only a party member can take a seat');
        final s = who();
        need(s.uid == null, 'That seat is someone else\'s');
        final own = seatOf(by);
        need(
          own == null || (own.bet == 0 && own.stack == own.bought && own.bought == start),
          'You have chips of your own at the table',
        );
        if (own != null) {
          seats.remove(own);
          if (button == own.id) button = s.id;
        }
        s.uid = by;
        // Not undone: whose seat it is isn't a move of chips.
        _say('${s.name} is on their own screen now');
      case 'rename':
        final s = mine();
        final name = '${op['name'] ?? ''}'.trim();
        need(name.isNotEmpty, 'What\'s their name?');
        what = '${s.name} is now $name';
        s.name = name;
      case 'chips':
        need(by == null || host, 'Only the host can change the chips');
        final raw = op['chips'];
        need(raw is List && raw.isNotEmpty, 'Which chips?');
        chips = [for (final c in raw! as List) ChipKind.fromJson(c as Map)];
        _checkChips();
        what = 'New chip values';
      case 'button':
        need(boss, 'Only the host moves the button');
        final s = who();
        button = s.id;
        what = '${s.name} deals';
      case 'reset':
        need(by == null || host, 'Only the host can start over');
        for (final s in seats) {
          s.stack = start;
          s.bet = 0;
          s.bought = start;
        }
        pot = 0;
        what = 'Everyone back to ${_fmt(start)}';
      default:
        throw const ChipError('Unknown move');
    }
    moves++;
    if (what != null) {
      _undo.add({'by': by, 'what': what, 'state': snapshot});
      if (_undo.length > undoDepth) _undo.removeAt(0);
      _say(what);
    }
    _remember(id);
  }

  void _checkChips() {
    if (chips.isEmpty) throw const ChipError('Which chips?');
    for (final c in chips) {
      if (c.value <= 0) throw const ChipError('Chips are worth something');
    }
    chips.sort((a, b) => a.value.compareTo(b.value));
  }

  void _remember(Object? id) {
    if (id is! String) return;
    _seen.add(id);
    if (_seen.length > 40) _seen.removeAt(0);
  }

  /// Every bet into the pot; the pot's size.
  int _collect() {
    for (final s in seats) {
      pot += s.bet;
      s.bet = 0;
    }
    return pot;
  }

  /// Seats from the dealer's left, clockwise (all of them).
  List<ChipSeat> _fromButton() {
    final b = seats.indexWhere((s) => s.id == button);
    if (b < 0) return [...seats];
    return [for (var i = 1; i <= seats.length; i++) seats[(b + i) % seats.length]];
  }

  void _moveButton() {
    if (button == null) return;
    final next = _fromButton().where((s) => !s.gone && s.stack > 0).firstOrNull;
    if (next != null) button = next.id;
  }

  /// The chips, seats and pot (what undo puts back).
  Map<String, Object?> _core() => {
    'chips': [for (final c in chips) c.toJson()],
    'start': start,
    'seats': [for (final s in seats) s.toJson()],
    'pot': pot,
    'button': ?button,
    'next': _next,
  };

  void _restore(Map<String, Object?> j) {
    chips = [for (final c in (j['chips'] as List?) ?? const []) ChipKind.fromJson(c as Map)];
    if (chips.isEmpty) chips = [...chipPresets.first.chips];
    start = (j['start'] as num?)?.toInt() ?? 500;
    seats
      ..clear()
      ..addAll([for (final s in (j['seats'] as List?) ?? const []) ChipSeat.fromJson(s as Map)]);
    pot = (j['pot'] as num?)?.toInt() ?? 0;
    button = j['button'] as String?;
    _next = (j['next'] as num?)?.toInt() ?? seats.length;
  }

  Map<String, Object?> toJson() => {
    ..._core(),
    'moves': moves,
    'log': [...log],
    'undo': [..._undo],
    'seen': [..._seen],
  };

  static ChipTable fromJson(Map<Object?, Object?> j) {
    final t = ChipTable().._restore(j.cast<String, Object?>());
    t.moves = (j['moves'] as num?)?.toInt() ?? 0;
    t.log.addAll([for (final s in (j['log'] as List?) ?? const []) '$s']);
    t._undo.addAll([
      for (final u in (j['undo'] as List?) ?? const [])
        if (u is Map) u.cast<String, Object?>(),
    ]);
    t._seen.addAll([for (final s in (j['seen'] as List?) ?? const []) '$s']);
    return t;
  }

  ChipTable copy() => fromJson(toJson());
}
