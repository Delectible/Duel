import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Made-up evenings at the shared tables (cash poker and Blackjack): people
/// who sit, play, tap twice, sit out, top up, get up in the middle of a
/// hand, and whose phones go quiet for a while. What must always hold:
/// - the referee never falls over (any error but a [RefereeError] is a 500);
/// - a table moves on while anyone's phone there checks in;
/// - nobody is asked to play somebody else's hand;
/// - every pip is accounted for.
///
/// `TABLES_STORM=500 dart test test/tables_storm_test.dart` for a proper
/// look, `TABLES_SEED=n` for one evening.
void main() {
  final env = Platform.environment;
  final one = int.tryParse(env['TABLES_SEED'] ?? '');
  final many = int.parse(env['TABLES_STORM'] ?? '10');
  final from = int.parse(env['TABLES_FROM'] ?? '1');
  for (final kind in ['cash', 'bj']) {
    test('$kind: ${one == null ? '$many evenings' : 'evening $one'}', () async {
      final bad = <String>[];
      final seen = <String, int>{};
      for (var seed = one ?? from; seed < (one ?? from) + (one == null ? many : 1); seed++) {
        final e = _Evening(kind, seed, seen, log: one != null);
        await e.play();
        if (e.wrong.isNotEmpty) bad.add('seed $seed: ${e.wrong.take(4).join('\n    ')}');
      }
      // ignore: avoid_print
      if (many > 10 || one != null) print('$kind: $seen');
      expect(bad, isEmpty, reason: '${bad.length} evenings went wrong:\n${bad.join('\n')}');
    }, timeout: Timeout.none);
  }
}

class _Evening {
  _Evening(this.kind, this.seed, this.seen, {required this.log}) : rng = Random(seed * 31 + 7) {
    ref = Referee(store, rng: Random(seed), clock: () => now);
    where = kind == 'cash'
        ? const ['kitchen', 'drawKitchen', 'backRoom'][rng.nextInt(3)]
        : const ['corner', 'main'][rng.nextInt(2)];
  }

  final String kind;
  final int seed;
  final Map<String, int> seen;
  final bool log;
  final Random rng;
  final store = MemoryStore();
  late final Referee ref;
  late final String where;
  var now = DateTime.utc(2027, 1, 1, 12);
  int get ms => now.millisecondsSinceEpoch;

  static const names = ['ana', 'ben', 'cleo', 'dan', 'eva', 'finn', 'gus'];
  late final people = [for (final n in names.take(2 + rng.nextInt(6))) Player(uid: n, name: n)];
  final wrong = <String>[];

  /// Until when each phone is quiet, when it checks in next, and since when
  /// it has without a gap.
  final quiet = <String, int>{}, beat = <String, int>{}, steady = <String, int>{};
  final slow = <String>{};

  /// What each person should have, all told.
  final owns = <String, int>{};

  Doc? get doc => store.docs['$kind/$where'];
  List<Map<Object?, Object?>?> get seats =>
      ((doc?['seats'] as List?) ?? const []).cast<Map<Object?, Object?>?>();
  int seatOf(String uid) => seats.indexWhere((s) => s?['id'] == uid);

  void fault(String what) {
    if (wrong.contains(what)) return;
    wrong.add(what);
    say('!! $what');
  }

  void say(String s) {
    if (!log) return;
    final at = (ms - DateTime.utc(2027, 1, 1, 12).millisecondsSinceEpoch) / 1000;
    // ignore: avoid_print
    print('${at.toStringAsFixed(1)}  $s');
  }

  Future<void> play() async {
    for (final p in people) {
      await ref.wallet(p, carry: 20000);
      await ref.hello(p, {'installId': p.uid, 'name': p.name, 'version': '1.18.2'});
      owns[p.uid] = store.docs['wallets/${p.uid}']!['balance']! as int;
      if (rng.nextBool()) slow.add(p.uid);
    }
    for (var i = 0; i < 700 && wrong.length < 4; i++) {
      final gap = rng.nextInt(60) == 0 ? 60000 + rng.nextInt(400000) : 200 + rng.nextInt(2500);
      now = now.add(Duration(milliseconds: gap));
      if (gap > 10000) steady.clear();
      for (final p in people) {
        if (seatOf(p.uid) < 0) {
          steady.remove(p.uid);
          continue;
        }
        if (ms < (quiet[p.uid] ?? 0)) {
          steady.remove(p.uid);
          continue;
        }
        final waited = doc?['turn'] == seatOf(p.uid) && ms - ((doc?['turnAt'] as int?) ?? 0) > 5000;
        if (ms < (beat[p.uid] ?? 0) && !waited) continue;
        beat[p.uid] = ms + (slow.contains(p.uid) ? 20000 : 5000);
        steady[p.uid] ??= ms;
        await call(p, 'tick', () => tick(p));
      }
      await act(people[rng.nextInt(people.length)]);
      check();
    }
    // Everyone gets up: nothing stays on the table.
    for (final p in people) {
      await call(p, 'leave', () => kind == 'cash' ? ref.cashLeave(p, where) : ref.bjLeave(p, where));
    }
    // (At the Blackjack tables a round may still have to end.)
    if (kind == 'bj') {
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(minutes: 11));
        await call(people.first, 'lobby', () => ref.bjLobby(people.first));
      }
    }
    for (final p in people) {
      if (seatOf(p.uid) >= 0) fault('${p.uid} is still seated after everyone got up');
      if (log && seatOf(p.uid) >= 0) say(jsonEncode(doc, toEncodable: encodeTime));
    }
    check();
  }

  Future<Doc> tick(Player p) => kind == 'cash'
      ? ref.cashTick(p, where, here: true, device: p.uid, beat: slow.contains(p.uid) ? 20 : null)
      : ref.bjTick(p, where, here: true, device: p.uid, beat: slow.contains(p.uid) ? 20 : null);

  Future<void> call(Player p, String what, Future<Object?> Function() f) async {
    final before = doc == null
        ? null
        : (jsonDecode(jsonEncode(doc, toEncodable: encodeTime)) as Map).cast<String, Object?>();
    final had = {for (final q in people) q.uid: worth(q.uid)};
    try {
      await f();
      seen[what] = (seen[what] ?? 0) + 1;
      if (what != 'tick') say('${p.uid} $what');
    } on RefereeError catch (e) {
      seen['no: $what: ${e.message}'] = (seen['no: $what: ${e.message}'] ?? 0) + 1;
      say('${p.uid} $what -> ${e.message}');
      return;
    } on Object catch (e, s) {
      fault('the referee fell over: $what: $e\n${'$s'.split('\n').take(4).join('\n')}');
      return;
    }
    kind == 'cash' ? cashPips(before, had) : bjPips(before);
  }

  Future<void> act(Player p) async {
    final at = seatOf(p.uid), d = doc;
    if (ms < (quiet[p.uid] ?? 0)) return;
    if (at < 0) {
      if (rng.nextInt(4) > 0) return;
      return call(p, 'sit', () {
        final seat = rng.nextBool() ? rng.nextInt(5) : null;
        return kind == 'cash'
            ? ref.cashSit(p, where, CashStake.values.byName(where).minBuyIn, seat: seat, checksIn: true)
            : ref.bjSit(p, where, seat: seat, checksIn: true);
      });
    }
    switch (rng.nextInt(60)) {
      case 0:
        return call(p, 'leave', () => kind == 'cash' ? ref.cashLeave(p, where) : ref.bjLeave(p, where));
      case 1:
        quiet[p.uid] = ms + const [15000, 40000, 120000, 400000][rng.nextInt(4)];
        return say('${p.uid} goes quiet');
      case 2 when kind == 'cash':
        return call(p, 'sit out', () => ref.cashSitOut(p, where, rng.nextBool()));
      case 3 when kind == 'cash':
        return call(p, 'top up', () => ref.cashTopUp(p, where, 1 + rng.nextInt(400)));
      case 4:
        return call(
          p,
          'away',
          () => kind == 'cash'
              ? ref.cashTick(p, where, away: true, device: p.uid)
              : ref.bjTick(p, where, away: true, device: p.uid),
        );
    }
    if (kind == 'bj' && d!['phase'] == 'betting' && !((d['wants'] as Map?) ?? const {}).containsKey('$at')) {
      final t = BjTable.byId(where)!;
      return call(
        p,
        'bet',
        () => ref.bjBet(p, where, rng.nextInt(5) == 0 ? 0 : t.min * (1 + rng.nextInt(5))),
      );
    }
    if (kind == 'bj' && d!['phase'] == 'insurance') {
      return call(p, 'insure', () => ref.bjInsure(p, where, rng.nextBool()));
    }
    // Whoever's turn it is, mostly (else nothing'd happen).
    final turn = d!['turn'] as int?;
    if (turn == null) return;
    final q = people.where((q) => q.uid == seats[turn]?['id']).firstOrNull;
    if (q == null || ms < (quiet[q.uid] ?? 0) || rng.nextInt(6) == 0) return;
    final v = d['version']! as int, once = rng.nextInt(1 << 30);
    Future<Doc> move() => kind == 'cash'
        ? ref.cashMove(q, where, v, {
            'kind': const ['check', 'check', 'call', 'call', 'fold', 'raise', 'swap'][_pick],
            'amount': _amount,
          }, once: once)
        : ref.bjMove(
            q,
            where,
            v,
            const ['hit', 'stand', 'stand', 'doubleDown', 'split', 'hit', 'surrender'][_pick],
            once: once,
          );
    _pick = rng.nextInt(7);
    _amount = _pick == 6 ? rng.nextInt(32) : 10 + rng.nextInt(900);
    await call(q, 'move', move);
    if (rng.nextInt(4) == 0) {
      // Its answer was lost: sent again.
      final was = jsonEncode(doc, toEncodable: encodeTime);
      await call(q, 'the same move', move);
      if (was != jsonEncode(doc, toEncodable: encodeTime)) fault('a move sent twice was played twice');
    }
  }

  int _pick = 0, _amount = 0;

  // --- Pips --------------------------------------------------------------------------

  /// A person's pips: the wallet, and the chips in front of them.
  int worth(String uid) {
    final at = seatOf(uid);
    final w = store.docs['wallets/$uid']!['balance']! as int;
    if (w < 0) fault('$uid owes $w');
    if (kind == 'bj' || at < 0) return w;
    return w + (seats[at]!['stack']! as int) + ((seats[at]!['topUp'] as int?) ?? 0);
  }

  /// Chips only move when a hand is settled, and then only across the table.
  void cashPips(Doc? before, Map<String, int> had) {
    Map<Object?, Object?>? hand(Doc? d) => d?['hand'] as Map?;
    final a = hand(before), b = hand(doc);
    final settled = a != null && a['won'] == null && !(b != null && b['no'] == a['no'] && b['won'] == null);
    var moved = 0;
    for (final p in people) {
      final d = worth(p.uid) - had[p.uid]!;
      if (d != 0 && !settled && !(a == null || a['won'] != null)) {
        fault('${p.uid} went from ${had[p.uid]} by $d with no hand settled');
      }
      moved += d;
    }
    if (settled && b != null && b['no'] == a['no']) {
      final was = (a['stacks']! as List).cast<int>(), at = (a['seats']! as List).cast<int>();
      var sum = 0;
      for (final (i, s) in at.indexed) {
        sum += (seats[s]!['stack']! as int) - was[i];
      }
      if (sum != 0) fault('a hand made or lost $sum chips');
      seen['hands'] = (seen['hands'] ?? 0) + 1;
    }
    if (moved.abs() > 1000000) fault('moved $moved');
  }

  /// Seat -> whose bet it is, this round.
  Map<int, String> bettors = {};
  Map<String, int> start = {};

  /// A round pays exactly what it says it did.
  void bjPips(Doc? before) {
    final d = doc;
    if (d == null) return;
    final bets = (d['bets'] as List?) ?? const [];
    final live = d['phase'] == 'playing' || d['phase'] == 'insurance';
    final wasLive = before?['phase'] == 'playing' || before?['phase'] == 'insurance';
    if (d['no'] != before?['no'] || (!wasLive && (live || d['phase'] == 'done'))) {
      bettors = {};
      start = {};
    }
    if (!wasLive && (live || d['phase'] == 'done')) {
      for (final (s, b) in bets.indexed) {
        final id = ((before?['seats'] as List?)?[s] as Map?)?['id'] ?? seats[s]?['id'];
        if (b is int && id is String) {
          bettors[s] = id;
          start[id] = owns[id]!;
        }
      }
    }
    if (d['phase'] == 'done' && before?['phase'] != 'done') {
      seen['rounds'] = (seen['rounds'] ?? 0) + 1;
      final pay = d['payouts']! as Map;
      for (final e in bettors.entries) {
        owns[e.value] = owns[e.value]! + ((pay['${e.key}'] as int?) ?? 0);
        final has = store.docs['wallets/${e.value}']!['balance'];
        if (has != owns[e.value]) {
          fault(
            '${e.value} has $has after a round that paid ${pay['${e.key}']}, should have ${owns[e.value]}',
          );
        }
      }
    }
    if (live && d['turn'] is int) {
      final s = d['turn']! as int;
      if (bettors[s] != null && seats[s]?['id'] != bettors[s]) {
        fault("${seats[s]?['id']} is asked to play ${bettors[s]}'s hand");
      }
    }
    if (live && d['phase'] == 'insurance') {
      for (final e in bettors.entries) {
        final now = seats[e.key]?['id'];
        if (now != null && now != e.value) {
          seen['a new person in a seat with a hand'] = (seen['a new person in a seat with a hand'] ?? 0) + 1;
        }
      }
    }
  }

  // --- Moving on ---------------------------------------------------------------------

  void check() {
    final d = doc;
    if (d == null) return;
    final there = steady.entries.where((e) => ms - e.value > 45000 && seatOf(e.key) >= 0).map((e) => e.key);
    final deadline = d['deadline'] as int?;
    if (there.isNotEmpty && deadline != null && ms - deadline > 30000) {
      fault('stuck: $where ${d['phase'] ?? 'hand'} due ${(ms - deadline) ~/ 1000} s ago with $there there');
    }
    final ended = d['endedAt'] as int?;
    if (there.isNotEmpty &&
        ended != null &&
        d['deadline'] == null &&
        d['turn'] == null &&
        ms - ended > 60000) {
      final playing = seats.where(
        (s) => s != null && s['bot'] != true && s['outSince'] == null && there.contains(s['id']),
      );
      if (playing.isNotEmpty) fault('stuck: $where idle for ${(ms - ended) ~/ 1000} s with $there there');
    }
    for (final p in people) {
      final at = store.docs['players/${p.uid}']?['at'] as Map?;
      final s = seatOf(p.uid);
      final sits = s >= 0 && seats[s]!['leaving'] != true;
      if (sits != (at != null)) fault('${p.uid} ${sits ? 'sits' : 'doesn\'t sit'} here but is noted at $at');
      if (seats.where((x) => x?['id'] == p.uid).length > 1) fault('${p.uid} has two seats');
    }
  }
}
