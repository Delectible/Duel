part of 'referee.dart';

/// Switches the moderators can flip without a build (`config/features`,
/// readable by every signed-in app like `config/notice`; only the referee
/// writes it, through the desk's `features` action, which is logged):
///
/// - `sharedTables` (bool): the shared poker and blackjack tables, where
///   strangers meet ([sharedTablesDefault] while unset). Off: the lobbies
///   answer with no shared tables (`shared: false`) and a sit is refused. Party games, a party's home table and bot games carry on.
/// - `minVersion` ("2.0.0"): apps older than this must update (the app
///   blocks itself; the referee still answers them).
/// - `latestVersion`: apps older than this are nudged, once a day at most.
///
/// Each instance keeps its copy for [featuresFresh], so no call pays a read
/// for it; a change made on one instance reaches the others within that.
/// The app hears through `hello`'s answer (`features`) and the lobbies'.
extension Features on Referee {
  static const path = 'config/features';
  static const featuresFresh = Duration(seconds: 60);

  /// What `sharedTables` is while nobody has set it. 1.13 (testers): open.
  /// For the public release, close them from the desk (Admin > Switches)
  /// or make this false.
  static const sharedTablesDefault = true;

  static final _cache = Expando<({Doc doc, int at})>('features');
  static final _unset = Expando<bool>('sharedTablesUnset');

  /// What `sharedTables` counts as while the document doesn't say (tests of
  /// the tables themselves open them this way, with nothing written).
  bool get sharedTablesUnset => _unset[this] ?? sharedTablesDefault;
  set sharedTablesUnset(bool v) => _unset[this] = v;

  /// The switches as this instance has them (never null).
  Future<Doc> features({bool fresh = false}) async {
    final c = _cache[this];
    if (!fresh && c != null && _now - c.at < featuresFresh.inMilliseconds) return c.doc;
    try {
      final doc = await store.get(path) ?? const <String, Object?>{};
      _cache[this] = (doc: doc, at: _now);
      return doc;
    } on Object {
      // A Firestore hiccup: the copy we have, and ask again soon.
      final doc = c?.doc ?? const <String, Object?>{};
      _cache[this] = (doc: doc, at: _now - featuresFresh.inMilliseconds + 10000);
      return doc;
    }
  }

  /// What apps are told: {sharedTables, minVersion?, latestVersion?}.
  Future<Doc> featuresForApps() async {
    final f = await features();
    return {
      'sharedTables': f['sharedTables'] is bool ? f['sharedTables'] : sharedTablesUnset,
      if (f['minVersion'] case final String v when v.isNotEmpty) 'minVersion': v,
      if (f['latestVersion'] case final String v when v.isNotEmpty) 'latestVersion': v,
    };
  }

  Future<bool> sharedTablesOn() async => (await featuresForApps())['sharedTables'] == true;

  static final _version = RegExp(r'^\d{1,4}(\.\d{1,4}){0,2}$');

  /// A moderator changes switches: only the keys given ([sharedTables];
  /// [minVersion] / [latestVersion]: '' clears). Answers [featuresForApps].
  Future<Doc> setFeatures({bool? sharedTables, String? minVersion, String? latestVersion, String? by}) async {
    for (final v in [minVersion, latestVersion]) {
      if (v != null && v.isNotEmpty && !_version.hasMatch(v)) {
        throw const RefereeError(400, 'A version looks like 2.0.0');
      }
    }
    await store.transaction((tx) async {
      final doc = {...?await tx.get(path)};
      if (sharedTables != null) doc['sharedTables'] = sharedTables;
      if (minVersion != null) minVersion.isEmpty ? doc.remove('minVersion') : doc['minVersion'] = minVersion;
      if (latestVersion != null) {
        latestVersion.isEmpty ? doc.remove('latestVersion') : doc['latestVersion'] = latestVersion;
      }
      doc['at'] = _now;
      if (by != null) doc['by'] = by;
      tx.set(path, doc);
      _cache[this] = (doc: doc, at: _now);
    });
    return featuresForApps();
  }

  static final _cashSit = RegExp(r'^v1/cash/[^/]+/sit$');
  static final _bjSit = RegExp(r'^v1/bj/([^/]+)/sit$');

  /// Shared tables closed: nobody sits down at one (a party's home table
  /// isn't one). Everything else at a table still answers, so someone
  /// seated when the switch went off plays their hand out and leaves.
  Future<void> _featureGate(String path) async {
    final bj = _bjSit.firstMatch(path)?.group(1);
    final shared = _cashSit.hasMatch(path) || (bj != null && homeTableParty(bj) == null);
    if (shared && !await sharedTablesOn()) {
      throw const RefereeError(403, 'The shared tables are closed for now', {'shared': false});
    }
  }

  /// The poker lobby: no shared tables when they're closed (but the one
  /// you're still sitting at, so you can go back and leave it).
  Future<Doc> cashLobbyFor(Player p, {PokerVariant game = PokerVariant.holdem}) async {
    if (await sharedTablesOn()) return {...await cashLobby(p, game: game), 'shared': true};
    final at = (await store.get('players/${p.uid}'))?['at'];
    if (at is Map && at['kind'] == 'cash') {
      // (The table you're still at, whichever game's.)
      final r = await cashLobby(p, game: CashStake.values.asNameMap()[at['id']]?.game ?? game);
      return {
        ...r,
        'tables': [
          for (final t in r['tables']! as List)
            if (t is Map && t['stake'] == r['mine']) t,
        ],
        'shared': false,
      };
    }
    return {'tables': const <Object?>[], 'mine': null, 'elsewhere': null, 'shared': false};
  }

  /// The blackjack lobby: your party's home table only when the shared
  /// ones are closed (and the one you're still sitting at).
  Future<Doc> bjLobbyFor(Player p, {String? party}) async {
    if (await sharedTablesOn()) return {...await bjLobby(p, party: party), 'shared': true};
    final at = (await store.get('players/${p.uid}'))?['at'];
    final seated =
        at is Map && at['kind'] == 'bj' && at['id'] is String && homeTableParty('${at['id']}') == null;
    final r = await bjLobby(p, party: party, casino: seated);
    return {
      ...r,
      'tables': [
        for (final t in r['tables']! as List)
          if (t is Map && (homeTableParty('${t['table']}') != null || t['table'] == r['mine'])) t,
      ],
      'shared': false,
    };
  }
}
