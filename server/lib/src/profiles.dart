part of 'referee.dart';

/// Your account kept on the server, so every linked device has the same
/// one: `profiles/{uid}` = {data (the app's synced account, JSON text),
/// version, at}. Only its owner reads it, only the referee writes it, and
/// it never expires (like wallets). The app merges (purchases add up, the
/// newest name and choices win, counters keep the higher) and saves with
/// the version it read: a stale save is refused with the current one.
extension Profiles on Referee {
  /// Biggest profile (Firestore's document limit is 1 MiB).
  static const maxData = Players.maxMoveData;

  /// Your profile: {data, version, at}, or {version: 0} if there's none yet.
  Future<Doc> profile(Player p) async => await store.get('profiles/${p.uid}') ?? {'version': 0};

  /// Saves [data] over [version] (0: the first). Answers {version, at};
  /// someone saved since: 409 with the current {data, version, at}.
  Future<Doc> saveProfile(Player p, String data, int version) => store.transaction((tx) async {
    if (data.length > maxData) throw const RefereeError(413, 'Your account is too big to keep');
    final path = 'profiles/${p.uid}';
    final now = await tx.get(path);
    if (now == null && await _tomb(tx, p.uid)) throw Deletion._gone;
    final current = (now?['version'] as int?) ?? 0;
    if (current != version) {
      throw RefereeError(409, 'Your account changed on another device', now ?? {'version': 0});
    }
    final next = {'data': data, 'version': current + 1, 'at': _now};
    tx.set(path, next);
    return {'version': next['version'], 'at': next['at']};
  });
}
