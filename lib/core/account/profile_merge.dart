import 'dart:convert';
import 'dart:math';

/// Your account on the server (`profiles/{uid}`), shared by your linked
/// devices: which parts of the saved account go there, and how two copies
/// (this device's and the server's) come together. Pure functions on the
/// account's saved JSON ([Account]'s `_toJson`), so they test on their own.
///
/// Synced: everything about you (name, face, purchases, record, notebook,
/// choices, settings: sound, music and volumes, recent stakes, a lounge
/// game in progress, the moderator flag). Per device: the pips'
/// bookkeeping (the wallet is the server's already), the table you sit at
/// and its chips, games you left, the debug switches.
abstract final class ProfileMerge {
  /// Saved keys that newest wins: when each changed is kept in [stamps].
  static const newest = {
    'name',
    'face',
    'back',
    'felt',
    'dice',
    'chips',
    'looks',
    'currency',
    'theme',
    'party',
    'odds',
    'track',
    'bjRules',
    'tools',
    ...settings,
  };

  /// The settings that follow you (newest wins too). Profiles from before
  /// they were synced lack them: then this device keeps its own rather
  /// than falling back to the defaults.
  static const settings = {
    'sound',
    'volume',
    'music',
    'musicVolume',
    'stakes',
    'lounge',
    'loungeDraw',
    'poker',
    'mod',
  };

  /// Saved keys merged piece by piece (unions, the higher count).
  static const combined = {
    'owned',
    'sets',
    'daily',
    'stats',
    'ach',
    'rivals',
    'memory',
    'study',
    'boards',
    'bosses',
    'late',
    'tips',
    'tourneys',
    'freeroll',
    'book',
    'bj',
  };

  /// Where the stamps live, in the saved account and the profile: key ->
  /// ms of the last change on the device that made it.
  static const stamps = 'at';

  /// Saved lists that are sets (kept sorted).
  static const _sets = {'owned', 'sets', 'tips'};

  /// Tips that belong to one device (asked about notifications).
  static const deviceTips = {'push.asked'};

  /// The most scoreboards kept (as on the phone).
  static const boards = 12;

  /// The most people remembered per game (Notebook.keep).
  static const people = 40;

  /// The synced part of a saved account [saved].
  static Map<String, Object?> of(Map<String, Object?> saved) => {
    for (final k in [...newest, ...combined])
      k: ?_some(_sets.contains(k) ? _inOrder(k == 'tips' ? _tips(saved[k]) : saved[k]) : saved[k]),
    stamps: {...?(saved[stamps] as Map?)?.cast<String, Object?>()},
  };

  /// [v], or null if it's nothing (null, or an empty list or map): the
  /// same on every device whether a device writes it or not.
  static Object? _some(Object? v) =>
      v == null || (v is List && v.isEmpty) || (v is Map && v.isEmpty) ? null : v;

  /// A saved account: [saved]'s own per-device parts with [profile]'s
  /// synced ones. Music stays on or off as it was (on: the profile's
  /// track plays).
  static Map<String, Object?> apply(Map<String, Object?> saved, Map<String, Object?> profile) {
    final known = _ints(profile[stamps]);
    final out = {...saved}
      ..removeWhere(
        (k, _) =>
            combined.contains(k) ||
            (newest.contains(k) && !(settings.contains(k) && known[k] == null && profile[k] == null)),
      );
    for (final k in [...newest, ...combined]) {
      if (profile[k] != null) out[k] = profile[k];
    }
    // Device tips stay.
    final mine = ((saved['tips'] as List?) ?? const []).where(deviceTips.contains);
    if (mine.isNotEmpty) out['tips'] = {..._tips(out['tips']), ...mine}.toList();
    // (No list at all would mean an old save: whatever it wore it owns.)
    out['owned'] ??= <Object?>[];
    out[stamps] = {...?(profile[stamps] as Map?)?.cast<String, Object?>()};
    return out;
  }

  /// The same synced data (ignoring key order).
  static bool same(Map<String, Object?> a, Map<String, Object?> b) => _canon(a) == _canon(b);

  /// [mine] and [theirs] (both [of]) together: purchases and anything
  /// earned add up, counters keep the higher, the newest name and choices
  /// win. Anything else undecided goes to [theirs] (the server's), so two
  /// devices merging the same copies always agree.
  static Map<String, Object?> merge(Map<String, Object?> mine, Map<String, Object?> theirs) {
    final atA = _ints(mine[stamps]), atB = _ints(theirs[stamps]);
    final out = <String, Object?>{};
    final at = <String, int>{};
    for (final k in newest) {
      final a = atA[k] ?? 0, b = atB[k] ?? 0;
      // A setting the server has never heard of: this device's stands.
      final unheard = settings.contains(k) && b == 0 && !theirs.containsKey(k);
      final pick = a > b || unheard ? mine : theirs;
      if (_some(pick[k]) case final v?) out[k] = v;
      if (max(a, b) > 0) at[k] = max(a, b);
    }
    void put(String k, Object? v) {
      if (_some(v) != null) out[k] = v;
    }

    put('owned', _union(mine['owned'], theirs['owned']));
    put('sets', _union(mine['sets'], theirs['sets']));
    put(
      'tips',
      _union(
        mine['tips'] == null ? null : _tips(mine['tips']),
        theirs['tips'] == null ? null : _tips(theirs['tips']),
      ),
    );
    put('daily', _daily(mine['daily'], theirs['daily']));
    put('stats', _byKey(mine['stats'], theirs['stats'], _stat));
    put('ach', _byKey(mine['ach'], theirs['ach'], _earlier));
    put('rivals', _byKey(mine['rivals'], theirs['rivals'], _higherEach));
    put('memory', _byKey(mine['memory'], theirs['memory'], _memory));
    put('study', _byKey(mine['study'], theirs['study'], _memory));
    put('boards', _boards(mine['boards'], theirs['boards']));
    put('bosses', _higher(mine['bosses'], theirs['bosses']));
    put('late', _higher(mine['late'], theirs['late']));
    put('tourneys', _byKey(mine['tourneys'], theirs['tourneys'], _tourney));
    put('freeroll', _later(mine['freeroll'], theirs['freeroll']));
    put('book', _book(mine['book'], theirs['book']));
    put('bj', _higherEach(mine['bj'], theirs['bj']));
    out[stamps] = at;
    return out;
  }

  // --- Pieces -------------------------------------------------------------------

  static Map<String, int> _ints(Object? m) => {
    if (m is Map)
      for (final e in m.entries)
        if (e.value is int) '${e.key}': e.value as int,
  };

  static List<String> _tips(Object? t) => [
    for (final x in (t is List ? t : const []))
      if (x is String && !deviceTips.contains(x)) x,
  ];

  /// Two lists as one set, sorted (the same whichever device merges).
  static List<Object?>? _union(Object? a, Object? b) {
    if (a is! List && b is! List) return null;
    return _inOrder({...?(a as List?), ...?(b as List?)}.toList());
  }

  static int? _higher(Object? a, Object? b) {
    if (a is int && b is int) return max(a, b);
    return a is int ? a : (b is int ? b : null);
  }

  static String? _later(Object? a, Object? b) {
    if (a is String && b is String) return a.compareTo(b) >= 0 ? a : b;
    return a is String ? a : (b is String ? b : null);
  }

  /// Maps merged key by key: [both] decides where both have one.
  static Map<String, Object?>? _byKey(Object? a, Object? b, Object? Function(Object? a, Object? b) both) {
    if (a is! Map && b is! Map) return null;
    final ma = a is Map ? a : const {}, mb = b is Map ? b : const {};
    return {
      for (final k in {...ma.keys, ...mb.keys})
        '$k': ma.containsKey(k) && mb.containsKey(k) ? both(ma[k], mb[k]) : (ma[k] ?? mb[k]),
    };
  }

  /// Lists of counts: the higher of each.
  static Object? _higherEach(Object? a, Object? b) {
    if (a is! List || b is! List || a.length != b.length) return b ?? a;
    return [for (var i = 0; i < a.length; i++) _higher(a[i], b[i]) ?? a[i]];
  }

  static Object? _earlier(Object? a, Object? b) => a is int && b is int ? min(a, b) : a ?? b;

  /// A game's stats {p, w, l, t, n}: the higher counts; the net goes with
  /// the copy that has played more.
  static Object? _stat(Object? a, Object? b) {
    if (a is! Map || b is! Map) return a ?? b;
    final more = ((b['p'] as int?) ?? 0) >= ((a['p'] as int?) ?? 0) ? b : a;
    return {
      for (final k in const ['p', 'w', 'l', 't']) k: _higher(a[k], b[k]) ?? 0,
      'n': more['n'] ?? 0,
    };
  }

  /// What a bot remembers of you: the copy with more hands (or games: what
  /// the Extra Hard bots have studied) in it.
  static Object? _memory(Object? a, Object? b) {
    if (a is! List || b is! List) return a ?? b;
    num hands(List<Object?> l) => l.isEmpty ? 0 : (l.first as num? ?? 0);
    return hands(b) >= hands(a) ? b : a;
  }

  /// A tournament tier [played, cashes, wins, best place (0: none)].
  static Object? _tourney(Object? a, Object? b) {
    if (a is! List || b is! List || a.length != 4 || b.length != 4) return a ?? b;
    final best = [a[3], b[3]].whereType<int>().where((x) => x > 0);
    return [for (var i = 0; i < 3; i++) _higher(a[i], b[i]) ?? 0, best.isEmpty ? 0 : best.reduce(min)];
  }

  /// Today's challenges {d (day), p (progress x3), c (claimed), g (games
  /// played)}: the later day; the same day adds up.
  static Object? _daily(Object? a, Object? b) {
    if (a is! Map || b is! Map) return a ?? b;
    final da = '${a['d']}', db = '${b['d']}';
    if (da != db) return da.compareTo(db) > 0 ? a : b;
    return {
      'd': da,
      'p': _higherEach(a['p'], b['p']),
      'c': _union(a['c'], b['c']) ?? const [],
      'g': _union(a['g'], b['g']) ?? const [],
      // The day's deal: one for all your devices, the server's.
      's': ?(b['s'] ?? a['s']),
    };
  }

  /// Scoreboards: every board by id (where both have it, the server's),
  /// the server's order first, at most [boards].
  static List<Object?>? _boards(Object? a, Object? b) {
    if (a is! List && b is! List) return null;
    final out = <Object?>[];
    final ids = <Object?>{};
    for (final x in [...?(b as List?), ...?(a as List?)]) {
      final id = x is Map ? x['id'] : x;
      if (ids.add(id)) out.add(x);
    }
    return out.take(boards).toList();
  }

  /// The notebook {r: records, m: people met, f: feats, sd, day, run (it
  /// goes with the copy that has played more)}.
  static Object? _book(Object? a, Object? b) {
    if (a is! Map || b is! Map) return a ?? b;
    final dayA = a['day'] as String?, dayB = b['day'] as String?;
    final sameDay = dayA == dayB;
    final laterDay = _later(dayA, dayB);
    final streakFrom = laterDay == dayA ? a : b;
    int played(Map<Object?, Object?> book) => [
      for (final r in ((book['r'] as Map?) ?? const {}).values)
        if (r is Map) (r['p'] as int?) ?? 0,
    ].fold(0, (s, n) => s + n);
    final out = <String, Object?>{
      'r': _byKey(a['r'], b['r'], _record),
      'm': _byKey(a['m'], b['m'], _met),
      'f': _byKey(a['f'], b['f'], _earlier),
      'sd': sameDay ? _higher(a['sd'], b['sd']) : streakFrom['sd'],
      'day': laterDay,
      'run': (played(b) >= played(a) ? b : a)['run'],
    }..removeWhere((_, v) => v == null || (v is Map && v.isEmpty));
    return out;
  }

  /// Your record in one game {p, w, s (streak), b (best), h (hard wins),
  /// t (traits), n (what to try next)}: the higher counts; the streak and
  /// what to try go with the copy that has played more.
  static Object? _record(Object? a, Object? b) {
    if (a is! Map || b is! Map) return a ?? b;
    final more = ((b['p'] as int?) ?? 0) >= ((a['p'] as int?) ?? 0) ? b : a;
    final traits = _byKey(a['t'], b['t'], _higher);
    final out = <String, Object?>{
      'p': _higher(a['p'], b['p']) ?? 0,
      'w': _higher(a['w'], b['w']) ?? 0,
      's': more['s'],
      'b': _higher(a['b'], b['b']),
      'h': _higher(a['h'], b['h']),
      't': traits,
      'n': more['n'],
      // The rank with more games in it (and the cash hands on their way into
      // it); the mastery that's further.
      'e': _further(a['e'], b['e'], (l) => [l[1]]),
      'c': more['c'],
      'ma': _further(
        a['ma'],
        b['ma'],
        (l) => [l[0], l.skip(1).whereType<int>().fold<int>(0, (s, x) => s + x)],
      ),
    }..removeWhere((_, v) => v == null || (v is Map && v.isEmpty));
    return out;
  }

  /// Whichever list is further by [how] (compared in order; level: [b]).
  static Object? _further(Object? a, Object? b, List<Object?> Function(List<Object?> l) how) {
    if (a is! List || b is! List || a.length < 4 || b.length < 4) return b ?? a;
    final x = how(a), y = how(b);
    for (var i = 0; i < x.length; i++) {
      final p = x[i], q = y[i];
      if (p is num && q is num && p != q) return p > q ? a : b;
    }
    return b;
  }

  /// People met in one game (name -> {g, y, x, at, …}): each person from
  /// the copy that has seen them in more games; the [people] seen latest.
  static Object? _met(Object? a, Object? b) {
    final all = _byKey(a, b, (x, y) {
      if (x is! Map || y is! Map) return x ?? y;
      final gx = (x['g'] as int?) ?? 0, gy = (y['g'] as int?) ?? 0;
      if (gx != gy) return gy > gx ? y : x;
      return ((y['at'] as int?) ?? 0) >= ((x['at'] as int?) ?? 0) ? y : x;
    });
    if (all == null || all.length <= people) return all;
    int seen(Object? v) => v is Map ? (v['at'] as int?) ?? 0 : 0;
    final keep = (all.entries.toList()..sort((x, y) => seen(y.value).compareTo(seen(x.value)))).take(people);
    return {for (final e in keep) e.key: e.value};
  }

  static List<Object?> _inOrder(Object? l) =>
      [...(l is List ? l : const [])]..sort((x, y) => '$x'.compareTo('$y'));

  static String _canon(Object? o) => jsonEncode(_sorted(o));

  static Object? _sorted(Object? o) => switch (o) {
    Map() => {for (final k in (o.keys.map((k) => '$k').toList()..sort())) k: _sorted(o[k])},
    List() => [for (final x in o) _sorted(x)],
    _ => o,
  };
}
