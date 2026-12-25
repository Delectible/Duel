part of 'referee.dart';

/// "Is it working?" (1.14): how many new people come each day, how far
/// they get, who comes back, and which games are played, as plain daily
/// counts in one document (`numbers/days`), for the desk's Launch tab.
/// Nothing in it says who anyone is, and there's no list of what a player
/// did.
///
/// **What's counted.** Days are Pacific days, like the rest of the desk.
/// On the day someone was *new* (their first hello, so after they've
/// chosen a name), whenever it happens within [followFor]:
/// - `new`; `party`: in a party with somebody else; `game`: finished a
///   party game (played to a win or a draw, and still in it);
/// - `invited`: joined somebody else's party within [inviteFor] of being
///   new; `invitedGame`: of those, finished a game;
/// - `day`: opened Duel again 18 to 48 hours after they were new; `week`:
///   7 to 14 days after.
///
/// On the day it happened: `active` (players who opened Duel), `links`
/// (an invite link opened by someone without a name yet), `linksDead` (…
/// to a party that had ended), `started:<game>` and `finished:<game>`
/// (party games; a seat taken at a shared or home table is
/// `started:cash` / `started:bj`).
///
/// **The marker.** To count each of those once, `players/{uid}` carries
/// `steps`: one small number, a bit for each step done ([_party]…). It
/// starts at 0 with a new player, goes at their first hello after
/// [followFor], and Delete my data removes it with the player. Players
/// from before this have none and aren't followed. A finished game
/// reaches it through the party (`finished`: the members who have
/// finished one), which the hello reads anyway.
///
/// **What it costs.** The counts wait in this instance's memory and are
/// saved together, at most once every [saveEvery] (one read, one write),
/// after the answer that brought the first of them; a player's marker
/// rides on writes that happen anyway. If an instance dies, what it
/// counted since its last save is lost (at most [saveEvery]'s worth, while
/// busy): Cloud Run warns first and `bin/server.dart` saves then, so only
/// a crash loses any.
extension Numbers on Referee {
  /// The switch: off, nothing is counted and nobody new is marked.
  static bool on = true;

  static const path = 'numbers/days';
  static const saveEvery = Duration(minutes: 5);
  static const keepDays = 90;

  static const followFor = Duration(days: 14);
  static const inviteFor = Duration(hours: 1);
  static const _dayAfter = (Duration(hours: 18), Duration(hours: 48));
  static const _weekAfter = (Duration(days: 7), Duration(days: 14));

  // The marker's bits.
  static const _party = 1, _game = 2, _invited = 4, _day = 8, _week = 16;

  /// The same, for the moderators' "is this a person?" ([Who]).
  static const metSomeone = _party, playedWith = _game, cameBack = _day | _week;

  static final _batches = Expando<_Batch>('numbers');
  _Batch get _batch => _batches[this] ??= _Batch();

  /// One more of [what] on [day] (none: today).
  void _count(String what, {String? day}) {
    if (!on) return;
    final counts = _batch.waiting[day ?? pacificDay(_clock())] ??= {};
    counts.update(what, (n) => n + 1, ifAbsent: () => 1);
  }

  /// The same, once [tx] has committed (one that's tried again, or fails,
  /// counts once, or not at all).
  void _countAfter(Tx tx, String what, {String? day}) => Outbox.after(tx, () => _count(what, day: day));

  /// Saves what's waiting, if the last save was [saveEvery] ago (or
  /// [force]). Never throws: what couldn't be saved waits for the next.
  Future<void> saveNumbers({bool force = false}) async {
    final b = _batch;
    if (b.saving || b.waiting.isEmpty) return;
    if (!force && b.savedAt != 0 && _now - b.savedAt < saveEvery.inMilliseconds) return;
    final batch = b.waiting;
    b
      ..waiting = {}
      ..saving = true
      ..savedAt = _now;
    try {
      await store.transaction((tx) async {
        final days = _daysOf(await tx.get(path));
        _merge(days, batch);
        final old = (days.keys.toList()..sort()).reversed.skip(keepDays).toList();
        old.forEach(days.remove);
        tx.set(path, {'days': days, 'at': _now});
      });
    } on Object catch (e) {
      _merge(b.waiting, batch);
      // ignore: avoid_print
      print('Numbers not saved ($e)');
    } finally {
      b.saving = false;
    }
  }

  static Map<String, Map<String, int>> _daysOf(Doc? doc) => {
    for (final e in ((doc?['days'] as Map?) ?? const {}).entries)
      '${e.key}': {
        for (final c in ((e.value as Map?) ?? const {}).entries)
          if (c.value is int) '${c.key}': c.value as int,
      },
  };

  static void _merge(Map<String, Map<String, int>> into, Map<String, Map<String, int>> from) {
    for (final MapEntry(key: day, value: counts) in from.entries) {
      final to = into[day] ??= {};
      for (final MapEntry(key: what, value: n) in counts.entries) {
        to.update(what, (was) => was + n, ifAbsent: () => n);
      }
    }
  }

  // --- A new player's first two weeks --------------------------------------------

  /// Brings the marker on [player] (a `players/{uid}` about to be saved in
  /// [tx], changed in place) up to date and counts what's new on it.
  /// [party]: the party they're in ([joined]: just now). [open]: they
  /// have Duel open.
  void _follow(Tx tx, String uid, Doc player, {Doc? party, bool joined = false, bool open = false}) {
    final steps = player['steps'], created = player['created'];
    if (steps is! int || created is! int) return;
    final age = _now - created;
    if (!on || age >= followFor.inMilliseconds) {
      player.remove('steps');
      return;
    }
    var next = steps;
    void step(int bit, bool now) {
      if (now) next |= bit;
    }

    bool within((Duration, Duration) w) => age >= w.$1.inMilliseconds && age < w.$2.inMilliseconds;
    final others = ((party?['members'] as List?) ?? const []).any((m) => m != uid);
    if (joined && others && steps & _party == 0) {
      step(_invited, party!['host'] != uid && age < inviteFor.inMilliseconds);
    }
    step(_party, others);
    step(_game, ((party?['finished'] as List?) ?? const []).contains(uid));
    step(_day, open && within(_dayAfter));
    step(_week, open && within(_weekAfter));
    if (next == steps) return;
    player['steps'] = next;
    final day = pacificDay(DateTime.fromMillisecondsSinceEpoch(created));
    void tell(int bits, String what) {
      if (next & bits == bits && steps & bits != bits) _countAfter(tx, what, day: day);
    }

    tell(_party, 'party');
    tell(_game, 'game');
    tell(_invited, 'invited');
    tell(_invited | _game, 'invitedGame');
    tell(_day, 'day');
    tell(_week, 'week');
  }

  /// Someone followed an invite so fast that they joined before their
  /// first hello made them a player: the hello (moments later) picks the
  /// party up from here, or from what it says they're doing.
  void _joinedEarly(String uid, String party) {
    final early = _batch.early;
    if (early.length > 500) early.clear();
    early[uid] = party;
  }

  String? _earlyParty(String uid, Object? doing) =>
      _batch.early.remove(uid) ??
      (doing is Map && doing['kind'] == 'party' && doing['id'] is String ? doing['id'] as String : null);

  /// An invite link was opened on the first screen ([dead]: to a party
  /// that's over). Once a person (this instance's memory; not saved).
  void _linkOpened(String uid, {bool dead = false}) {
    final seen = _batch.links;
    if (seen.length > 5000) seen.clear();
    if (seen.add('$dead $uid')) _count(dead ? 'linksDead' : 'links');
  }

  // --- Games -------------------------------------------------------------------------

  /// [match] is over: a game played to its end counts, and the members
  /// who were in it to the end are noted on [party] (about to be saved;
  /// null: it has moved on to something else) for their next hello.
  void _finished(Tx tx, Doc match, Doc? party) {
    final reason = (match['result'] as Map?)?['reason'];
    if (reason != 'won' && reason != 'draw') return;
    _countAfter(tx, 'finished:${match['game']}');
    if (!on || party == null) return;
    final bots = (match['bots'] as List?) ?? const [];
    final out = {...Referee._left(match), for (final k in Referee._standIns(match).keys) int.tryParse(k)};
    final seats = (match['seats'] as List?) ?? const [];
    final stayed = {
      ...((party['finished'] as List?) ?? const []),
      for (final (i, uid) in seats.indexed)
        if ((i >= bots.length || bots[i] == null) && !out.contains(i)) uid,
    };
    party['finished'] = [
      for (final m in (party['members'] as List?) ?? const [])
        if (stayed.contains(m)) m,
    ];
  }

  // --- The page ------------------------------------------------------------------------

  /// The Launch tab's answer from `numbers/days` ([doc]) at [now]:
  /// - `days`: the last [window] days, {day, active, new};
  /// - `new`, `party`, `game`, `invited`, `invitedGame`, `links`,
  ///   `linksDead`: over those days (the newest are still on their way);
  /// - `day`, `week`: {of, back, from, to}: who came back, of the players
  ///   new on the latest [window] days whose time to come back is over;
  ///   {on}: the day there'll first be an answer;
  /// - `games`: {game, started, finished}, most started first;
  /// - `since`: the first day counted.
  static Doc report(Doc? doc, DateTime now) {
    final days = _daysOf(doc);
    final today = pacificDay(now);
    final since = days.isEmpty ? today : (days.keys.toList()..sort()).first;
    final last = [for (var i = window - 1; i >= 0; i--) _dayPlus(today, -i)];
    int sum(String what, [List<String>? over]) => (over ?? last).fold(0, (n, d) => n + (days[d]?[what] ?? 0));

    /// [what] is settled for a player [after] days after the day they
    /// were new.
    Doc back(String what, int after) {
      final to = _dayPlus(today, -after);
      final from = [_dayPlus(to, 1 - window), since].reduce((a, b) => a.compareTo(b) > 0 ? a : b);
      if (to.compareTo(since) < 0) return {'on': _dayPlus(since, after)};
      final cohort = [for (var d = from; d.compareTo(to) <= 0; d = _dayPlus(d, 1)) d];
      return {'of': sum('new', cohort), 'back': sum(what, cohort), 'from': from, 'to': to};
    }

    final games = <String, Doc>{};
    for (final d in last) {
      for (final MapEntry(key: what, value: n) in (days[d] ?? const <String, int>{}).entries) {
        final cut = what.indexOf(':');
        if (cut < 0) continue;
        final g = games[what.substring(cut + 1)] ??= {
          'game': what.substring(cut + 1),
          'started': 0,
          'finished': 0,
        };
        final key = what.substring(0, cut);
        if (g[key] is int) g[key] = (g[key]! as int) + n;
      }
    }
    return {
      'today': today,
      'since': since,
      'window': window,
      'days': [
        for (final d in last) {'day': d, 'active': days[d]?['active'] ?? 0, 'new': days[d]?['new'] ?? 0},
      ],
      for (final what in const ['new', 'party', 'game', 'invited', 'invitedGame', 'links', 'linksDead'])
        what: sum(what),
      'day': back('day', 3),
      'week': back('week', 15),
      'games': games.values.toList()..sort((a, b) => (b['started']! as int).compareTo(a['started']! as int)),
    };
  }

  static const window = 14;

  /// [day] (`2026-12-22`) and [n] days on.
  static String _dayPlus(String day, int n) =>
      DateTime.parse('${day}T00:00:00Z').add(Duration(days: n)).toIso8601String().substring(0, 10);
}

/// What one instance has counted and not saved yet, and the little it
/// remembers meanwhile (none of it is ever written down).
class _Batch {
  /// Day -> what -> how many more.
  var waiting = <String, Map<String, int>>{};
  var savedAt = 0;
  var saving = false;

  /// Joined a party before their first hello: uid -> party.
  final early = <String, String>{};

  /// Who has opened an invite link.
  final links = <String>{};
}
