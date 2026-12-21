import 'dart:math';

import 'bank.dart';

/// Refused: not yours to do, or too late.
class BankTableError implements Exception {
  const BankTableError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Bank! at a real table with a phone keeping the score (Bank!'s helper):
/// who's playing (a name each, and the party member's uid when the entry is
/// theirs), how many rounds, whether the phone rolls the dice, and every
/// step in order (`['r', a, b]` a roll, `['b', p]` a bank, `['n']` the next
/// round, `['s', p]` someone else rolls now, `['a', p, score]` a fixed
/// score). The game is replayed from the steps, so undo drops the last.
///
/// Shared with a party, the referee applies every change through [apply]:
/// the host does everything; a member banks their own entry (only while
/// the bank they saw stands: a roll since is "too late"), claims an entry
/// nobody's phone has ("that's me"), or gives theirs up before the first
/// roll. A move's `id` is remembered, so a resend counts once.
class BankTable {
  BankTable({
    List<String>? names,
    List<String?>? uids,
    this.rounds = 15,
    this.dice = true,
    this.session,
    this.game = 0,
    List<List<Object?>>? steps,
    List<String>? seen,
  }) : names = names ?? [],
       uids = uids ?? List<String?>.filled((names ?? const []).length, null, growable: true),
       steps = steps ?? [],
       _seen = seen ?? [];

  final List<String> names;

  /// A party member's entry (theirs to bank), or null: someone without a
  /// phone (the host banks for them; a member may claim it).
  final List<String?> uids;
  int rounds;

  /// The phone rolls (big dice), or the table rolls its own and the host
  /// taps in the total.
  bool dice;

  /// The party helper session it belongs to (a new session, a new game).
  String? session;

  /// Counts games started (a phone watching starts over on a new one).
  int game;
  final List<List<Object?>> steps;
  final List<String> _seen;

  static const maxPlayers = 12;

  int get players => names.length;

  /// The entry [uid]'s phone plays, or null.
  int? seatOf(String? uid) {
    if (uid == null) return null;
    final i = uids.indexOf(uid);
    return i < 0 ? null : i;
  }

  /// The game so far, replayed from the steps.
  BankGame play() {
    final g = BankGame(players: max(1, players), rounds: rounds);
    for (final s in steps) {
      try {
        switch (s[0]) {
          case 'r':
            g.roll(s[1]! as int, s[2]! as int);
          case 'b':
            g.bankFor(s[1]! as int);
          case 'n':
            // The dice go on to whoever's next after the last roll.
            final last = g.lastRoller;
            g.nextRound(roller: last == null ? null : last + 1);
          case 's':
            g.roller = s[1]! as int;
          case 'a':
            g.scores[s[1]! as int] = s[2]! as int;
        }
      } on Object {
        // A step that no longer fits (never written that way): skipped.
      }
    }
    return g;
  }

  /// Applies [op] for [by] (a party member's uid; null: this phone, which
  /// may do anything). [host]: [by] is the party's host.
  ///
  /// Ops: `{op: new, names, uids, rounds, dice, session}` ·
  /// `{op: roll, a, b}` · `{op: bank, p, round, at}` (`at`: the rolls made
  /// when the bank was called) · `{op: next}` · `{op: again}` (a new game,
  /// same players) · `{op: roller, p}` · `{op: adjust, p, score}` ·
  /// `{op: undo}` · `{op: adopt, p}` · `{op: leave, p}`.
  void apply(Map<Object?, Object?> op, {String? by, bool host = true}) {
    final id = op['id'];
    if (id is String && _seen.contains(id)) return;
    final boss = by == null || host;
    void need(bool ok, String why) {
      if (!ok) throw BankTableError(why);
    }

    int who() {
      final p = op['p'];
      need(p is int && p >= 0 && p < players, 'They\'re not playing');
      return p! as int;
    }

    final g = play();
    switch (op['op']) {
      case 'new':
        need(boss, 'Only the host starts a game');
        final raw = op['names'];
        need(raw is List && raw.isNotEmpty && raw.length <= maxPlayers, 'Who\'s playing?');
        final list = [for (final n in raw! as List) _name('$n')];
        final ids = (op['uids'] as List?) ?? const [];
        final mine = <String?>[
          for (var i = 0; i < list.length; i++) i < ids.length ? ids[i] as String? : null,
        ];
        // One entry per person.
        final seen = <String>{};
        for (var i = 0; i < mine.length; i++) {
          final u = mine[i];
          if (u != null && !seen.add(u)) mine[i] = null;
        }
        names
          ..clear()
          ..addAll([for (final (i, n) in list.indexed) n.isEmpty ? 'Player ${i + 1}' : n]);
        uids
          ..clear()
          ..addAll(mine);
        final r = op['rounds'];
        rounds = r is int ? r.clamp(1, 50) : rounds;
        dice = op['dice'] != false;
        if (op['session'] is String) session = op['session']! as String;
        steps.clear();
        game++;
      case 'roll':
        need(boss, 'The host rolls');
        final a = op['a'], b = op['b'];
        need(a is int && b is int && a >= 1 && a <= 6 && b >= 1 && b <= 6, 'Not a roll');
        need(!g.roundOver, 'The round is over');
        steps.add(['r', a, b]);
      case 'bank':
        final p = who();
        need(boss || uids[p] == by, 'Only ${names[p]} or the host can bank for them');
        final round = op['round'], at = op['at'];
        if (round is int && at is int) {
          need(round == g.round && at == g.rolls, 'Too late: the dice rolled again');
        }
        need(g.canBank(p), g.banked[p] ? '${names[p]} banked already' : 'Nothing to bank yet');
        steps.add(['b', p]);
      case 'next':
        need(boss, 'The host starts the next round');
        need(g.roundOver && !g.isOver, 'The round isn\'t over');
        steps.add(['n']);
      case 'again':
        need(boss, 'The host starts the next game');
        steps.clear();
        game++;
      case 'roller':
        need(boss, 'The host picks who rolls');
        final p = who();
        need(!g.roundOver && !g.banked[p], '${names[p]} can\'t roll now');
        steps.add(['s', p]);
      case 'adjust':
        need(boss, 'Only the host fixes scores');
        final p = who();
        final score = op['score'];
        need(score is int && score.abs() <= 10000000, 'Not a number');
        steps.add(['a', p, score]);
      case 'undo':
        need(boss, 'Only the host can undo');
        need(steps.isNotEmpty, 'Nothing to undo');
        steps.removeLast();
      case 'adopt':
        need(by != null, 'Only a party member can claim an entry');
        need(seatOf(by) == null, 'You\'re playing already');
        final p = who();
        need(uids[p] == null, 'That\'s someone else\'s');
        uids[p] = by;
      case 'leave':
        final p = who();
        need(boss || uids[p] == by, 'Only ${names[p]} or the host can take them off');
        need(steps.isEmpty, 'Only before the first roll');
        need(players > 1, 'Someone has to play');
        names.removeAt(p);
        uids.removeAt(p);
      default:
        throw const BankTableError('Unknown move');
    }
    if (id is String) {
      _seen.add(id);
      if (_seen.length > 40) _seen.removeAt(0);
    }
  }

  static String _name(String n) {
    final t = n.trim();
    return t.length > 14 ? t.substring(0, 14) : t;
  }

  Map<String, Object?> toJson() => {
    'names': names,
    'uids': uids,
    'rounds': rounds,
    'dice': dice,
    'session': session,
    'game': game,
    'steps': steps,
    'seen': _seen,
  };

  static BankTable fromJson(Map<Object?, Object?> j) {
    final names = [for (final n in (j['names'] as List?) ?? const []) '$n'];
    final raw = (j['uids'] as List?) ?? const [];
    return BankTable(
      names: names,
      uids: [for (var i = 0; i < names.length; i++) i < raw.length ? raw[i] as String? : null],
      rounds: (j['rounds'] as num?)?.toInt() ?? 15,
      dice: j['dice'] != false,
      session: j['session'] as String?,
      game: (j['game'] as num?)?.toInt() ?? 0,
      steps: [
        for (final s in (j['steps'] as List?) ?? const [])
          if (s is List && s.isNotEmpty) [for (final v in s) v is num && v is! int ? v.toInt() : v],
      ],
      seen: [for (final s in (j['seen'] as List?) ?? const []) '$s'],
    );
  }

  BankTable copy() => fromJson(toJson());
}
