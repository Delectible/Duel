import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import 'identity.dart';
import 'nested_lists.dart';
import 'party.dart';
import 'referee_http.dart';
import 'link_stats.dart';

/// [OnlineBackend] on Firebase: anonymous sign-in, Firestore for the live
/// party and game, HTTPS calls to the referee on Cloud Run. Switching
/// players ([AuthSwitch]): custom tokens from the referee (a reinstall, a
/// move to a new phone).
class FirebaseBackend implements OnlineBackend, AuthSwitch, AuthForget, Wakeable {
  FirebaseBackend(this.referee, {http.Client? client}) : _wire = RefereeHttp(referee, client: client);

  /// The referee's address (FirebaseConfig.referee).
  final String referee;

  /// The calls themselves (time-out, second tries: [RefereeHttp]).
  final RefereeHttp _wire;

  @override
  Future<void> wake() => _wire.ping();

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
  Future<void> forgetUser() async => FirebaseAuth.instance.currentUser?.delete();

  @override
  Future<String> signInFresh() async {
    await FirebaseAuth.instance.signOut();
    return signIn();
  }

  @override
  Stream<Doc?> watch(String path) => counted(
    FirebaseFirestore.instance
        .doc(path)
        .snapshots()
        // Offline, a document that isn't in the phone's cache comes as
        // "missing" from the cache: that says nothing (only the server's
        // "missing" means it's gone).
        .where((s) => s.exists || !s.metadata.isFromCache)
        .map(
          // Lists inside lists come stored as {_list: [...]}.
          (s) => s.exists ? unnestLists(s.data()) as Doc : null,
        ),
    LinkStats.instance,
  );

  /// [source], counted in [stats] while someone listens to it (the debug
  /// report says how many live documents are open: one left open after
  /// its screen closed shows there).
  static Stream<T> counted<T>(Stream<T> source, LinkStats stats) {
    late final StreamController<T> out;
    StreamSubscription<T>? sub;
    out = StreamController<T>(
      onListen: () {
        stats.listen();
        sub = source.listen(out.add, onError: out.addError, onDone: out.close);
      },
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () {
        stats.unlisten();
        return sub?.cancel();
      },
    );
    return out.stream;
  }

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) throw const OnlineError("You're not signed in yet. Try again.", status: 401);
    return _wire.post(path, body, token: token);
  }
}
