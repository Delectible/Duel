import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/identity.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/push.dart';
import 'package:duel/core/online/social.dart';
import 'package:duel_server/duel_server.dart' as ref;

import 'fake_server.dart';

/// A [FakeServer] whose referee mints custom tokens ([ref.FakeMinter]).
FakeServer socialServer({int seed = 1}) {
  final srv = FakeServer(seed: seed, outbox: true)..now = DateTime.now().toUtc();
  srv.referee.tokens = const ref.FakeMinter();
  return srv;
}

/// A phone's Firebase sign-in, played by hand: anonymous players get fresh
/// uids, custom tokens from the referee's [ref.FakeMinter] switch to the
/// uid they name. Calls and documents go to [FakeServer] as whoever is
/// signed in.
class FakeAuth implements OnlineBackend, AuthSwitch {
  FakeAuth(this.server, {this.currentUid});

  final FakeServer server;

  @override
  String? currentUid;

  static var _anon = 0;

  FakeBackend get _as => server.player(currentUid!);

  @override
  Future<String> signIn() async => currentUid ??= 'anon${++_anon}';

  @override
  Future<String> signInWithToken(String token) async {
    final uid = ref.FakeMinter.uidOf(token);
    if (uid == null) throw const OnlineError('Bad token');
    return currentUid = uid;
  }

  @override
  Future<String> signInFresh() async {
    currentUid = null;
    return signIn();
  }

  @override
  Stream<Doc?> watch(String path) => _as.watch(path);

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    if (currentUid == null) throw const OnlineError("You're not signed in yet. Try again.", status: 401);
    return _as.call(path, body);
  }
}

/// Notifications by hand: [tap] and [arrive] as if FCM did.
class FakePush implements PushChannel {
  FakePush({this.tokenValue = 'fcm-token'});

  String? tokenValue;
  var asked = 0;
  // Never closed: they live as long as the test.
  // ignore: close_sinks
  final _tokens = StreamController<String>.broadcast();
  final _received = StreamController<PushNote>.broadcast();
  final _opened = StreamController<Map<String, String>>.broadcast();
  Map<String, String>? first;

  void tap(Map<String, String> data) => _opened.add(data);
  void arrive(PushNote note) => _received.add(note);

  @override
  Future<void> ask() async => asked++;

  @override
  Future<String?> token() async => tokenValue;

  @override
  Stream<String> get tokens => _tokens.stream;

  @override
  Stream<PushNote> get received => _received.stream;

  @override
  Stream<Map<String, String>> get opened => _opened.stream;

  @override
  Future<Map<String, String>?> initial() async => first;
}

/// One phone: its sign-in, identity, party and social side.
class Phone {
  Phone(
    FakeServer srv, {
    String? uid,
    IdentityStore? ids,
    Account? account,
    FakePush? push,
    Duration settle = Duration.zero,
    Duration profileSettle = Duration.zero,
    String label = 'Android phone',
    String? platform,
  }) : auth = FakeAuth(srv, currentUid: uid),
       ids = ids ?? MemoryIdentityStore(),
       account = account ?? Account(),
       push = push ?? FakePush() {
    identity = IdentityBackend(auth, this.ids, onNewPlayer: this.account.restartWallet);
    party = PartyService(identity, account: this.account);
    social = Social(
      party: party,
      identity: identity,
      push: this.push,
      label: label,
      platform: platform,
      settle: settle,
      profileSettle: profileSettle,
    );
  }

  final FakeAuth auth;
  final IdentityStore ids;
  final Account account;
  final FakePush push;
  late final IdentityBackend identity;
  late final PartyService party;
  late final Social social;

  void dispose() {
    social.dispose();
    party.dispose();
  }
}
