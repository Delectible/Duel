import 'dart:convert';

import 'package:http/http.dart' as http;

/// Makes Firebase custom tokens: a phone signs in with one
/// (`signInWithCustomToken`) to become [uid] again (after a reinstall, or on
/// the new phone after a move).
abstract interface class TokenMinter {
  Future<String> customToken(String uid);
}

/// Nothing set up: restoring and moving are off.
class NoMinter implements TokenMinter {
  const NoMinter();

  @override
  Future<String> customToken(String uid) => throw StateError('No token minter set up');
}

/// Tests: a token that names the uid ([FakeMinter.uidOf] reads it back).
class FakeMinter implements TokenMinter {
  const FakeMinter();

  static const prefix = 'token-for:';

  static String? uidOf(String token) => token.startsWith(prefix) ? token.substring(prefix.length) : null;

  @override
  Future<String> customToken(String uid) async => '$prefix$uid';
}

/// Signs custom tokens on Cloud Run without a key file: the referee's own
/// service account signs the JWT through the IAM Credentials API
/// (`signJwt`). Needs iamcredentials.googleapis.com on, and the account
/// may sign as itself (roles/iam.serviceAccountTokenCreator on itself):
/// tool/online/setup_gcp.sh does both.
/// https://firebase.google.com/docs/auth/admin/create-custom-tokens
class IamTokenMinter implements TokenMinter {
  /// [client] is signed in as the service account (cloud-platform scope).
  /// [email]: the service account; asked of the metadata server if null.
  IamTokenMinter(this._client, {String? email, http.Client? metadata, DateTime Function()? clock})
    : _email = email,
      _metadata = metadata ?? http.Client(),
      _clock = clock ?? DateTime.now;

  final http.Client _client;
  final http.Client _metadata;
  final DateTime Function() _clock;
  String? _email;

  static const _audience =
      'https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit';

  Future<String> _account() async {
    if (_email case final e?) return e;
    final res = await _metadata.get(
      Uri.parse('http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/email'),
      headers: {'Metadata-Flavor': 'Google'},
    );
    if (res.statusCode != 200) throw StateError('No service account email (${res.statusCode})');
    return _email = res.body.trim();
  }

  @override
  Future<String> customToken(String uid) async {
    final email = await _account();
    final now = _clock().millisecondsSinceEpoch ~/ 1000;
    final payload = jsonEncode({
      'iss': email,
      'sub': email,
      'aud': _audience,
      'iat': now,
      'exp': now + 3600,
      'uid': uid,
    });
    final res = await _client.post(
      Uri.parse('https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/$email:signJwt'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({'payload': payload}),
    );
    if (res.statusCode != 200) throw StateError('signJwt failed (${res.statusCode}): ${res.body}');
    return (jsonDecode(res.body) as Map)['signedJwt']! as String;
  }
}
