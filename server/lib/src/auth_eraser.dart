import 'dart:convert';

import 'package:http/http.dart' as http;

/// Deletes a player's Firebase sign-in (the anonymous user behind a uid)
/// when they delete their data, so no device can go on as that uid once
/// its hour-long token runs out.
abstract interface class AuthEraser {
  Future<void> erase(String uid);
}

/// Nothing set up (tests, the emulator): the app deletes its own sign-in.
class NoEraser implements AuthEraser {
  const NoEraser();

  @override
  Future<void> erase(String uid) async {}
}

/// Tests: remembers who was erased.
class FakeEraser implements AuthEraser {
  final erased = <String>[];

  @override
  Future<void> erase(String uid) async => erased.add(uid);
}

/// Through the Identity Toolkit API as the referee's own service account
/// (cloud-platform scope; the account needs `roles/firebaseauth.admin`).
/// A user already gone counts as done.
/// https://cloud.google.com/identity-platform/docs/reference/rest/v1/projects.accounts/delete
class IdentityEraser implements AuthEraser {
  IdentityEraser(this._client, this.project);

  final http.Client _client;
  final String project;

  @override
  Future<void> erase(String uid) async {
    final res = await _client.post(
      Uri.parse('https://identitytoolkit.googleapis.com/v1/projects/$project/accounts:delete'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({'localId': uid}),
    );
    if (res.statusCode == 200 || res.body.contains('USER_NOT_FOUND')) return;
    throw StateError('accounts:delete failed (${res.statusCode})');
  }
}
