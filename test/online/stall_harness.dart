import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/online_link.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

/// Whole online games on a slow, lossy line, timed: the real referee in
/// memory, each phone a real [PartyService] (and the game's own link),
/// everything on the test's fake clock so calls take time ([FakeServer.lag]),
/// live documents arrive late (`listenLag`) or not at all (`stalled`), and
/// the referee can be asleep (`cold`). [Sim.run] steps the clock and notes
/// when the referee moved the game on and when each phone showed it.
class Sim {
  Sim(this.tester, {int seed = 4}) : srv = FakeServer(seed: seed) {
    final start = tester.binding.clock.now();
    final base = DateTime.utc(2026, 10, 16, 12);
    now = () => base.add(tester.binding.clock.now().difference(start));
    srv.ticking = now;
  }

  final WidgetTester tester;
  final FakeServer srv;
  late final DateTime Function() now;
  final phones = <String, SimPhone>{};

  int get ms => now().millisecondsSinceEpoch;

  SimPhone phone(String uid) => phones[uid] = SimPhone(this, uid);

  /// Lets [ms] pass, a step at a time.
  Future<void> wait(int ms, {int step = 50}) async {
    for (var t = 0; t < ms; t += step) {
      await tester.pump(Duration(milliseconds: step));
      _sample();
    }
  }

  /// Waits for [f] (a call on the slow line).
  Future<T> run<T>(Future<T> Function() f, {int most = 60000}) async {
    T? result;
    var done = false;
    unawaited(
      f().then((v) {
        result = v;
        done = true;
      }),
    );
    for (var t = 0; t < most && !done; t += 50) {
      await wait(50);
    }
    expect(done, isTrue, reason: 'the call answered');
    return result as T;
  }

  /// A party of [people] (the first hosts) with [bots].
  Future<void> party(List<String> people, {int bots = 0}) async {
    final all = [for (final p in people) phone(p)];
    await wait(200);
    expect(await run(() => all.first.party.create()), isNull);
    for (final p in all.skip(1)) {
      expect(await run(() => p.party.join(all.first.party.code!)), isNull);
    }
    if (bots > 0) {
      expect(
        await run(
          () => all.first.party.setBots([
            for (var b = 0; b < bots; b++)
              PartyBot(name: 'Bot$b', look: Look.cap, difficulty: Difficulty.easy),
          ]),
        ),
        isNull,
      );
    }
    await wait(1000);
  }

  /// The host starts [game]; every phone opens its table.
  Future<void> start(String game, {Doc options = const {}}) async {
    final host = phones.values.first;
    expect(await run(() => host.party.start(game, options: options)), isNull);
    for (var t = 0; t < 20000 && phones.values.any((p) => p.party.match?['status'] != 'live'); t += 50) {
      await wait(50);
    }
    for (final p in phones.values) {
      p.open();
    }
  }

  // --- What happened, and when ---------------------------------------------------

  Doc? get serverMatch {
    final id = phones.values.first.party.match?['id'];
    return id == null ? null : srv.store.docs['matches/$id'];
  }

  /// When the referee reached each version of the match (ms).
  final reached = <int, int>{};

  /// When something came due (a deadline passed with the game waiting on
  /// it): the version it was due at -> (when, whether it was a bot's wait).
  final due = <int, ({int at, bool bot})>{};

  /// Every measured wait: from due to the referee moving on ([claim]), and
  /// from the referee moving on to the last phone showing it ([spread]).
  final claims = <({int version, int ms, bool bot})>[];
  final spreads = <({int version, int ms, String last})>[];

  /// The longest any phone went without showing what the referee had.
  int get worstSpread => spreads.fold(0, (a, s) => max(a, s.ms));
  int worstClaim({required bool bot}) => claims.where((c) => c.bot == bot).fold(0, (a, c) => max(a, c.ms));
  int claimsOf({required bool bot}) => claims.where((c) => c.bot == bot).length;

  int? _version;
  final _pending = <int, int>{};

  void _sample() {
    final m = serverMatch;
    if (m == null) return;
    final v = m['version']! as int, t = ms;
    if (v != _version) {
      _version = v;
      reached[v] = t;
      _pending[v] = t;
      for (final d in [...due.keys]) {
        if (d < v && !claims.any((c) => c.version == d)) {
          claims.add((version: d, ms: t - due[d]!.at, bot: due[d]!.bot));
        }
      }
    }
    final deadline = m['deadline'] as int?;
    if (m['status'] == 'live' && m['paused'] == null && deadline != null && t >= deadline) {
      final turn = m['turn'] as int?;
      final bots = (m['bots'] as List?) ?? const [];
      final standIns = (m['standIns'] as Map?) ?? const {};
      final bot = turn != null && (bots[turn] != null || standIns.containsKey('$turn'));
      due.putIfAbsent(v, () => (at: deadline, bot: bot || turn == null));
    }
    // Every phone that should be following shows it.
    for (final v in [..._pending.keys]) {
      final behind = [
        for (final p in phones.values)
          if (p.following && (p.party.match?['version'] as int? ?? -1) < v) p.uid,
      ];
      if (behind.isEmpty) {
        _pending.remove(v);
      } else if (m['version'] != v) {
        // Overtaken: counted against the newest version instead.
        _pending.remove(v);
        _pending.putIfAbsent(m['version']! as int, () => reached[v]!);
        continue;
      } else {
        _lastBehind = behind.last;
        continue;
      }
      spreads.add((version: v, ms: t - reached[v]!, last: _lastBehind ?? ''));
    }
  }

  String? _lastBehind;

  /// Calls made since [from] (ms), by path's last part: {timeout: 12, get: 3…}.
  Map<String, int> callsSince(int from) {
    final out = <String, int>{};
    for (final c in srv.calls) {
      if (c.at.millisecondsSinceEpoch < from) continue;
      final what = c.path.split('/').last;
      out[what] = (out[what] ?? 0) + 1;
    }
    return out;
  }

  String report(String title) {
    final b = StringBuffer('$title\n');
    b.writeln(
      '  due -> referee moved: a person\'s clock ${worstClaim(bot: false)} ms worst of ${claimsOf(bot: false)}; '
      'a bot\'s wait ${worstClaim(bot: true)} ms worst of ${claimsOf(bot: true)}',
    );
    b.writeln('  referee moved -> every phone shows it: $worstSpread ms worst of ${spreads.length}');
    return b.toString();
  }

  /// The end: every phone closes, and calls still on their way land.
  Future<void> dispose() async {
    for (final p in phones.values) {
      p.dispose();
    }
    await tester.pump(const Duration(seconds: 30));
  }
}

/// One phone: its service, the table's link while the game is open, and
/// (if [plays]) a player who makes a legal move [think] ms into each turn.
class SimPhone {
  SimPhone(this.sim, this.uid)
    : party = PartyService(sim.srv.player(uid), account: Account()..name = uid, clock: sim.now);

  final Sim sim;
  final String uid;
  PartyService party;
  OnlineLink? link;

  /// The app is closed and opened again: a new service that remembers
  /// only which party it was in. The game's screen opens once it's heard.
  Future<void> relaunch() async {
    final id = party.partyId;
    link?.dispose();
    link = null;
    party.dispose();
    party = PartyService(
      sim.srv.player(uid),
      account: Account()
        ..name = uid
        ..partyId = id,
      clock: sim.now,
    );
    for (var t = 0; t < 20000 && party.match == null; t += 50) {
      await sim.wait(50);
    }
    open();
  }

  /// Makes its own moves ([think] ms after its turn comes up).
  bool plays = true;
  int think = 800;

  /// Thinks a different time each turn (ms, between these two), if set.
  (int, int)? thinks;

  /// Counted when checking that every phone shows the game (false: its
  /// network is cut, or the app is in the background).
  bool following = true;

  Timer? _timer;
  int? _movedAt;
  final _rng = Random(7);

  /// The game's screen opens: the watchdog runs, the link claims.
  void open() {
    party.showing(this, '${party.match?['game']}');
    link?.dispose();
    link = OnlineLink(party);
    _timer ??= Timer.periodic(const Duration(milliseconds: 100), (_) => _play());
  }

  /// The table is rebuilt from the referee's state (`onReset`).
  void reset() {
    link?.dispose();
    link = OnlineLink(party);
  }

  void _play() {
    final m = party.match;
    if (!plays || m == null || !party.waitingOnYou || party.busy) return;
    final v = m['version']! as int;
    final since = _turnSeen[v] ??= sim.ms;
    final need = _need[v] ??= thinks == null ? think : thinks!.$1 + _rng.nextInt(thinks!.$2 - thinks!.$1);
    if (sim.ms - since < need || _movedAt == v) return;
    _movedAt = v;
    final state = (sim.srv.store.docs['secrets/${m['id']}']!['state']! as Map).cast<String, Object?>();
    final move = ref.onlineGames[m['game']]!.autoMove(state, m['turn']! as int, _rng);
    unawaited(party.move(move));
  }

  final _turnSeen = <int, int>{};
  final _need = <int, int>{};

  void dispose() {
    _timer?.cancel();
    link?.dispose();
    party.dispose();
  }
}
