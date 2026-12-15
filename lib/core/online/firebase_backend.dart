import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import 'identity.dart';
import 'nested_lists.dart';
import 'party.dart';

/// [OnlineBackend] on Firebase: anonymous sign-in, Firestore for the live
/// party and game, HTTPS calls to the referee on Cloud Run. Switching
/// players ([AuthSwitch]): custom tokens from the referee (a reinstall, a
/// move to a new phone).
class FirebaseBackend implements OnlineBackend, AuthSwitch {
  FirebaseBackend(this.referee, {http.Client? client}) : _http = client ?? http.Client();

  /// The referee's address (FirebaseConfig.referee).
  final String referee;
  final http.Client _http;

  @override
  Future<String> signIn() async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser ?? (await auth.signInAnonymously()).user;
    if (user == null) throw const OnlineError("Couldn't sign in. Try again in a moment.");
    return user.uid;
  }

  @override
  String? get currentUid => FirebaseAuth.instance.currentUser?.uid;

  @override
  Future<String> signInWithToken(String token) async {
    final user = (await FirebaseAuth.instance.signInWithCustomToken(token)).user;
    if (user == null) throw const OnlineError("Couldn't sign in. Try again in a moment.");
    return user.uid;
  }

  @override
  Future<String> signInFresh() async {
    await FirebaseAuth.instance.signOut();
    return signIn();
  }

  @override
  Stream<Doc?> watch(String path) => FirebaseFirestore.instance
      .doc(path)
      .snapshots()
      // Offline, a document that isn't in the phone's cache comes as
      // "missing" from the cache: that says nothing (only the server's
      // "missing" means it's gone).
      .where((s) => s.exists || !s.metadata.isFromCache)
      .map(
        // Lists inside lists come stored as {_list: [...]}.
        (s) => s.exists ? unnestLists(s.data()) as Doc : null,
      );

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) throw const OnlineError("You're not signed in yet. Try again.", status: 401);
    final res = await _http
        .post(
          Uri.parse('$referee$path'),
          headers: {'authorization': 'Bearer $token', 'content-type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    Object? json;
    try {
      json = jsonDecode(res.body);
    } on FormatException {
      json = null;
    }
    if (res.statusCode != 200) {
      final error = json is Map ? json['error'] : null;
      throw OnlineError(
        error is String ? error : 'The server had a problem (${res.statusCode}). Try again.',
        status: res.statusCode,
      );
    }
    return (json! as Map).cast<String, Object?>();
  }
}
