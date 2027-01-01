import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/games/gamer_link.dart';
import 'package:duel/core/games/games_hub.dart';
import 'package:duel/core/online/identity.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/push.dart';
import 'package:duel/core/online/social.dart';
import 'package:duel_server/duel_server.dart' as ref;

import 'fake_server.dart';

/// A [FakeServer] whose referee mints custom tokens ([ref.FakeMinter]).
FakeServer socialServer({int seed = 1}) {
  final srv = FakeServer(seed: seed, outbox: true)..now = DateTime.now().toUtc();
  srv.referee
    ..tokens = const ref.FakeMinter()
    ..games = ref.FakeGamesProof();
  return srv;
}

/// A phone's Firebase sign-in, played by hand: anonymous players get fresh
/// uids, custom tokens from the referee's [ref.FakeMinter] switch to the
/// uid they name. Calls and documents go to [FakeServer] as whoever is
/// signed in.
class FakeAuth implements OnlineBackend, AuthSwitch {
  FakeAuth(this.server, {this.currentUid, this.signInTakes = Duration.zero});

  final FakeServer server;

  @override
  String? currentUid;

  static var _anon = 0;

  FakeBackend get _as => server.player(currentUid!);

  @override
  Future<String> signIn() async {
    if (currentUid == null && signInTakes > Duration.zero) await Future<void>.delayed(signInTakes);
    if (server.offline && signInTakes > Duration.zero) throw const OnlineError('offline');
    return currentUid ??= 'anon${++_anon}';
  }

  /// A first sign-in asks Google for a new player (and needs a network):
  /// zero, at once.
  final Duration signInTakes;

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
  var asks = 0;
  // Never closed: they live as long as the test.
  // ignore: close_sinks
  final _tokens = StreamController<String>.broadcast();
  final _received = StreamController<PushNote>.broadcast();
  final _opened = StreamController<Map<String, String>>.broadcast();
  Map<String, String>? first;

  void tap(Map<String, String> data) => _opened.add(data);
  void arrive(PushNote note) => _received.add(note);

  /// What the phone says; [askedHere]: null, as the account remembers.
  PushAllowed permission = PushAllowed.unknown;
  bool? askedHere;
  var insisted = 0;

  @override
  Future<void> ask({bool insist = false}) async {
    asks++;
    if (insist) insisted++;
    if (permission == PushAllowed.off) permission = PushAllowed.on;
    askedHere = true;
  }

  @override
  Future<bool> asked({required bool remembered}) async => askedHere ?? remembered;

  @override
  Future<PushAllowed> allowed() async => permission;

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

/// Play Games by hand: [account] is who's signed in there.
class FakeHub implements GamesHub {
  FakeHub(this.account, {this.apple = false, this.signsIn});

  final bool apple;
  String? account;

  /// Who signs in when asked (null: they back out).
  String? signsIn;
  var friendsAllowed = true;
  final unlocked = <String>[];
  var shown = 0;

  @override
  String get service => apple ? 'gc' : 'play';
  @override
  String get name => apple ? 'Game Center' : 'Play Games';
  @override
  bool get ready => true;
  @override
  bool get quiet => !apple;
  @override
  bool get hasFriends => !apple;
  @override
  Future<String?> current() async => account;
  @override
  Future<String?> signIn() async => account ??= signsIn;
  @override
  Future<Map<String, Object?>?> proof() async => {'service': service, 'code': account};
  @override
  Future<bool> allowFriends() async => friendsAllowed;
  @override
  Future<bool> unlock(String id) async {
    unlocked.add(id);
    return true;
  }

  @override
  Future<void> showAchievements() async => shown++;
}

/// One phone: its sign-in, identity, party and social side.
class Phone {
  Phone(
    FakeServer srv, {
    String? uid,
    IdentityStore? ids,
    Account? account,
    FakePush? push,
    this.hub,
    Duration settle = Duration.zero,
    Duration profileSettle = Duration.zero,
    String label = 'Android phone',
    String? platform,
    Duration signInTakes = Duration.zero,
    DateTime Function()? clock,
  }) : auth = FakeAuth(srv, currentUid: uid, signInTakes: signInTakes),
       ids = ids ?? MemoryIdentityStore(),
       account = account ?? Account(),
       push = push ?? FakePush() {
    identity = IdentityBackend(auth, this.ids, onNewPlayer: this.account.restartWallet);
    party = PartyService(identity, account: this.account, clock: clock ?? DateTime.now);
    social = Social(
      party: party,
      identity: identity,
      push: this.push,
      games: hub ?? const NoHub(),
      gamerMemory: memory,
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
  final FakeHub? hub;
  final memory = LocalGamerMemory();
  late final IdentityBackend identity;
  late final PartyService party;
  late final Social social;

  void dispose() {
    social.dispose();
    party.dispose();
  }
}
