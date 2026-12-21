import 'dart:convert';
import 'dart:io';

import 'package:duel_server/duel_server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// The security rules (firebase/firestore.rules) on the local emulator:
/// `firebase emulators:exec --only firestore "dart test"` in firebase/.
/// Docs are written as the referee (rules don't apply to it), then read as
/// players with the emulator's unsigned test tokens.
void main() {
  final host = Platform.environment['FIRESTORE_EMULATOR_HOST'];
  final skip = host == null ? 'needs the Firestore emulator (FIRESTORE_EMULATOR_HOST)' : false;

  /// An ID token the emulator takes for [uid] (unsigned: the emulator only).
  String token(String uid) {
    String part(Object j) => base64Url.encode(utf8.encode(jsonEncode(j))).replaceAll('=', '');
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return '${part({'alg': 'none', 'kid': 'fakekid', 'typ': 'JWT'})}.${part({
      'iss': 'https://securetoken.google.com/demo-duel',
      'aud': 'demo-duel',
      'iat': now,
      'exp': now + 3600,
      'auth_time': now,
      'sub': uid,
      'user_id': uid,
      'firebase': {'sign_in_provider': 'anonymous', 'identities': <String, Object>{}},
    })}.';
  }

  /// [uid] reads [path]: the HTTP status (200 read, 403 refused).
  Future<int> read(String uid, String path) async {
    final r = await http.get(
      Uri.parse('http://$host/v1/projects/demo-duel/databases/(default)/documents/$path'),
      headers: {'authorization': 'Bearer ${token(uid)}'},
    );
    return r.statusCode;
  }

  test('a live game: its players and the rest of its party read it; hands only their owner', () async {
    final store = FirestoreStore(_Owner(), projectId: 'demo-duel', emulatorHost: host);
    final run = DateTime.now().microsecondsSinceEpoch;
    final (p1, p2, m1, m2) = ('rp1-$run', 'rp2-$run', 'rm1-$run', 'rm2-$run');
    await store.transaction((tx) async {
      // Kit joined p1 after its game started; Zed is in another party.
      tx.set('parties/$p1', {
        'id': p1,
        'members': ['luca', 'sam', 'kit'],
      });
      tx.set('parties/$p2', {
        'id': p2,
        'members': ['zed', 'luca'],
      });
      tx.set('matches/$m1', {
        'id': m1,
        'party': p1,
        'seats': ['luca', 'sam'],
      });
      tx.set('matches/$m1/hands/luca', {'cards': 'AS'});
      tx.set('matches/$m2', {
        'id': m2,
        'party': p2,
        'seats': ['zed', 'luca'],
      });
    });
    // Seated: the match, and only your own hand.
    expect(await read('luca', 'matches/$m1'), 200);
    expect(await read('sam', 'matches/$m1'), 200);
    expect(await read('luca', 'matches/$m1/hands/luca'), 200);
    expect(await read('sam', 'matches/$m1/hands/luca'), 403);
    // In the party, not seated: watches the match, never a hand.
    expect(await read('kit', 'matches/$m1'), 200);
    expect(await read('kit', 'matches/$m1/hands/luca'), 403);
    // Another party's game: no.
    expect(await read('zed', 'matches/$m1'), 403);
    expect(await read('kit', 'matches/$m2'), 403);
    expect(await read('luca', 'matches/$m2'), 200);
    // The party has gone (or never was): only the seats.
    await store.transaction((tx) async => tx.delete('parties/$p1'));
    expect(await read('kit', 'matches/$m1'), 403);
    expect(await read('sam', 'matches/$m1'), 200);
  }, skip: skip);
}

class _Owner extends http.BaseClient {
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['authorization'] = 'Bearer owner';
    return _inner.send(request);
  }
}
