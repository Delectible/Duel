import 'dart:convert';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:http/http.dart' as http;

/// Turns the `Authorization: Bearer <token>` a player sends into their uid,
/// or null if the token isn't valid.
abstract interface class TokenVerifier {
  Future<String?> uid(String token);
}

/// Checks Firebase Auth ID tokens: signed by Google (keys fetched and
/// cached), for this project, not expired, with a user id.
/// https://firebase.google.com/docs/auth/admin/verify-id-tokens
class FirebaseTokenVerifier implements TokenVerifier {
  FirebaseTokenVerifier(this.projectId, {http.Client? client, DateTime Function()? clock})
    : _client = client ?? http.Client(),
      _clock = clock ?? DateTime.now;

  final String projectId;
  final http.Client _client;
  final DateTime Function() _clock;

  static final _keysUrl = Uri.parse(
    'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com',
  );

  Map<String, String> _certs = {};
  DateTime _certsExpire = DateTime.fromMillisecondsSinceEpoch(0);
  Future<Map<String, String>>? _fetching;

  /// Google's signing keys (by key id). Fetched once for everyone asking
  /// at the same moment; when they're due again and Google can't be
  /// reached, the ones in hand keep working (Google keeps old keys valid
  /// well past a change) and the fetch is tried again in a minute, rather
  /// than every call answering "Sign in first" meanwhile.
  Future<Map<String, String>> keys() async {
    if (_clock().isBefore(_certsExpire) && _certs.isNotEmpty) return _certs;
    try {
      return await (_fetching ??= _fetch().whenComplete(() => _fetching = null));
    } on Object {
      if (_certs.isEmpty) rethrow;
      _certsExpire = _clock().add(const Duration(minutes: 1));
      return _certs;
    }
  }

  Future<Map<String, String>> _fetch() async {
    final res = await _client.get(_keysUrl).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw StateError('Could not fetch Firebase signing keys (${res.statusCode})');
    final certs = (jsonDecode(res.body) as Map).cast<String, String>();
    if (certs.isEmpty) throw StateError('No Firebase signing keys');
    _certs = certs;
    // Cache as long as Google says (max-age), else an hour.
    final maxAge = RegExp(r'max-age=(\d+)').firstMatch(res.headers['cache-control'] ?? '')?.group(1);
    _certsExpire = _clock().add(Duration(seconds: int.tryParse(maxAge ?? '') ?? 3600));
    return certs;
  }

  @override
  Future<String?> uid(String token) async {
    try {
      final unverified = JWT.decode(token);
      final kid = unverified.header?['kid'];
      final cert = kid is String ? (await keys())[kid] : null;
      if (cert == null) return null;
      final jwt = JWT.verify(
        token,
        RSAPublicKey.cert(cert),
        audience: Audience.one(projectId),
        issuer: 'https://securetoken.google.com/$projectId',
      );
      final sub = (jwt.payload as Map)['sub'];
      return sub is String && sub.isNotEmpty ? sub : null;
    } on Object {
      return null;
    }
  }
}

/// Tests and the local emulator: the token is the uid.
class TrustingVerifier implements TokenVerifier {
  const TrustingVerifier();

  @override
  Future<String?> uid(String token) async => token.isEmpty ? null : token;
}
