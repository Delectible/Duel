import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:http/http.dart' as http;

/// The gamer services a player can be backed up with ([Backups]).
abstract final class GamesService {
  /// Google Play Games (Android).
  static const play = 'play';

  /// Game Center (iPhone, iPad).
  static const gameCenter = 'gc';

  static const all = {play, gameCenter};
}

/// Who someone is in Play Games or Game Center, checked with Google or
/// Apple. Only [link] is ever kept, never the id itself.
class GamesPerson {
  const GamesPerson(this.service, this.id, {this.friends});

  final String service;

  /// Their id there (for Duel only: other games see another).
  final String id;

  /// Their friends' ids, when they were asked for.
  final List<String>? friends;

  String get link => linkOf(service, id);

  /// What the referee keeps in place of an id.
  static String linkOf(String service, String id) => sha256.convert(utf8.encode('$service:$id')).toString();
}

/// Checks what a phone sends to show who it is in Play Games or Game
/// Center: `{service: 'play', code}` (a one-time server auth code) or
/// `{service: 'gc', id, url, signature, salt, at}` (Apple's signature).
abstract interface class GamesProof {
  /// Set up for [service].
  bool has(String service);

  /// Who sent [proof]; null when it isn't genuine. [friends]: with their
  /// friends (Play Games only, once they've allowed it).
  Future<GamesPerson?> check(Map<String, Object?> proof, {bool friends = false});
}

/// Nothing set up: backing up is off.
class NoGamesProof implements GamesProof {
  const NoGamesProof();

  @override
  bool has(String service) => false;

  @override
  Future<GamesPerson?> check(Map<String, Object?> proof, {bool friends = false}) async => null;
}

/// Tests: the code (or id) is who they are; [friendsOf] their friends.
class FakeGamesProof implements GamesProof {
  final friendsOf = <String, List<String>>{};

  @override
  bool has(String service) => GamesService.all.contains(service);

  @override
  Future<GamesPerson?> check(Map<String, Object?> proof, {bool friends = false}) async {
    final id = proof['code'] ?? proof['id'];
    if (id is! String || id.isEmpty || id == 'forged') return null;
    return GamesPerson('${proof['service']}', id, friends: friends ? friendsOf[id] ?? const [] : null);
  }
}

/// The real thing, asking Google and Apple.
///
/// Google: the phone's code becomes a short-lived access token (with the
/// game server's OAuth client), which says whose it is.
/// https://developer.android.com/games/pgs/android/server-access
///
/// Apple: Game Center signs the player's id, the app's id, the time and
/// some salt; the key comes from Apple's own address.
/// https://developer.apple.com/documentation/gamekit/gklocalplayer/fetchitems(foridentityverificationsignature:)
class LiveGamesProof implements GamesProof {
  LiveGamesProof({
    this.playAppId = '',
    this.playClientId = '',
    this.playClientSecret = '',
    this.bundleId = 'com.dingo.duel',
    this.gameCenter = false,
    http.Client? client,
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  /// From Cloud Run's environment (docs/RELEASE.md, "Play Games and Game
  /// Center"). Anything missing: that service is off.
  factory LiveGamesProof.fromEnv(Map<String, String> env, {http.Client? client}) => LiveGamesProof(
    playAppId: env['PLAY_GAMES_APP_ID'] ?? '',
    playClientId: env['PLAY_GAMES_CLIENT_ID'] ?? '',
    playClientSecret: env['PLAY_GAMES_CLIENT_SECRET'] ?? '',
    gameCenter: env['GAME_CENTER'] == 'on',
    client: client,
  );

  final String playAppId, playClientId, playClientSecret, bundleId;
  final bool gameCenter;
  final http.Client _client;
  final DateTime Function() _clock;

  /// A Game Center signature works this long (either side of now).
  static const signatureLife = Duration(minutes: 10);

  /// Most friends looked at (Play Games' own limit is about this).
  static const maxFriends = 200;

  static const _patience = Duration(seconds: 10);

  @override
  bool has(String service) => switch (service) {
    GamesService.play => playAppId.isNotEmpty && playClientId.isNotEmpty && playClientSecret.isNotEmpty,
    GamesService.gameCenter => gameCenter,
    _ => false,
  };

  @override
  Future<GamesPerson?> check(Map<String, Object?> proof, {bool friends = false}) async =>
      switch (proof['service']) {
        GamesService.play => _play(proof, friends),
        GamesService.gameCenter => _gameCenter(proof),
        _ => null,
      };

  // --- Google --------------------------------------------------------------

  Future<GamesPerson?> _play(Map<String, Object?> proof, bool friends) async {
    final code = proof['code'];
    if (code is! String || code.isEmpty) return null;
    final res = await _client
        .post(
          Uri.parse('https://oauth2.googleapis.com/token'),
          body: {
            'grant_type': 'authorization_code',
            'code': code,
            'client_id': playClientId,
            'client_secret': playClientSecret,
            'redirect_uri': '',
          },
        )
        .timeout(_patience);
    if (res.statusCode == 400 && res.body.contains('invalid_grant')) return null;
    if (res.statusCode != 200) throw StateError('Play Games code not taken (${res.statusCode})');
    final token = '${(jsonDecode(res.body) as Map)['access_token']}';
    final me = await _google('applications/$playAppId/verify', token);
    final id = me?['player_id'];
    if (id is! String || id.isEmpty) return null;
    return GamesPerson(GamesService.play, id, friends: friends ? await _friends(token) : null);
  }

  Future<List<String>?> _friends(String token) async {
    final out = <String>[];
    String? page;
    do {
      final d = await _google('players/me/players/friends_all', token, {
        'maxResults': '100',
        'pageToken': ?page,
      });
      // They haven't let Duel see their friends.
      if (d == null) return null;
      for (final p in (d['items'] as List?) ?? const []) {
        if (p is Map && p['playerId'] is String) out.add(p['playerId'] as String);
      }
      page = d['nextPageToken'] as String?;
    } while (page != null && page.isNotEmpty && out.length < maxFriends);
    return out.take(maxFriends).toList();
  }

  Future<Map<String, Object?>?> _google(String path, String token, [Map<String, String>? query]) async {
    final res = await _client
        .get(
          Uri.https('games.googleapis.com', '/games/v1/$path', query),
          headers: {'authorization': 'Bearer $token'},
        )
        .timeout(_patience);
    if (res.statusCode == 401 || res.statusCode == 403) return null;
    if (res.statusCode != 200) throw StateError('Play Games answered ${res.statusCode}');
    return (jsonDecode(res.body) as Map).cast<String, Object?>();
  }

  // --- Apple ---------------------------------------------------------------

  final _keys = <String, RSAPublicKey>{};

  /// Only Apple's own servers may name the key.
  static bool _apples(Uri? u) =>
      u != null &&
      u.scheme == 'https' &&
      u.userInfo.isEmpty &&
      (!u.hasPort || u.port == 443) &&
      u.host.endsWith('.apple.com');

  Future<GamesPerson?> _gameCenter(Map<String, Object?> proof) async {
    final id = proof['id'], at = proof['at'];
    final url = Uri.tryParse('${proof['url']}');
    if (id is! String || id.isEmpty || id.length > 200 || at is! int || !_apples(url)) return null;
    if ((_clock().millisecondsSinceEpoch - at).abs() > signatureLife.inMilliseconds) return null;
    final Uint8List signature, salt;
    try {
      signature = base64Decode('${proof['signature']}');
      salt = base64Decode('${proof['salt']}');
    } on FormatException {
      return null;
    }
    final key = _keys['$url'] ?? await _appleKey(url!);
    if (key == null) return null;
    final signed = BytesBuilder()
      ..add(utf8.encode(id))
      ..add(utf8.encode(bundleId))
      ..add((ByteData(8)..setUint64(0, at)).buffer.asUint8List())
      ..add(salt);
    if (!JWTAlgorithm.RS256.verify(key, signed.toBytes(), signature)) return null;
    return GamesPerson(GamesService.gameCenter, id);
  }

  Future<RSAPublicKey?> _appleKey(Uri url) async {
    // (No redirects: they could lead away from Apple.)
    final req = http.Request('GET', url)..followRedirects = false;
    final res = await http.Response.fromStream(await _client.send(req).timeout(_patience));
    if (res.statusCode != 200) return null;
    final body = base64Encode(res.bodyBytes);
    final lines = [
      for (var i = 0; i < body.length; i += 64) body.substring(i, (i + 64).clamp(0, body.length)),
    ];
    try {
      final key = RSAPublicKey.cert(
        '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----',
      );
      if (_keys.length > 8) _keys.clear();
      return _keys['$url'] = key;
    } on Object {
      return null;
    }
  }
}
