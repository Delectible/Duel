import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'party.dart';

/// Who this phone is online, kept on the phone: the player's uid, a random
/// restore key (the referee keeps only its hash) and this install's id.
/// In the app's shared preferences, which Android's Auto Backup copies
/// (android/app/src/main/res/xml/backup_rules.xml), so a reinstall can get
/// its player back with the key; on iOS, Firebase keeps the signed-in
/// player in the keychain, which outlives a reinstall by itself.
abstract interface class IdentityStore {
  String? get uid;
  set uid(String? v);

  String? get key;
  set key(String? v);

  /// The referee has this [key]'s hash (sent in a hello).
  bool get keySent;
  set keySent(bool v);

  /// This install (made once).
  String get installId;
}

/// A random secret, URL-safe.
String randomKey([int bytes = 24]) {
  final r = Random.secure();
  return base64UrlEncode(List.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
}

class PrefsIdentityStore implements IdentityStore {
  PrefsIdentityStore(this._prefs);

  final SharedPreferences _prefs;

  @override
  String? get uid => _prefs.getString('duel.id.uid');
  @override
  set uid(String? v) => _set('duel.id.uid', v);

  @override
  String? get key => _prefs.getString('duel.id.key');
  @override
  set key(String? v) => _set('duel.id.key', v);

  @override
  bool get keySent => _prefs.getBool('duel.id.keySent') ?? false;
  @override
  set keySent(bool v) => _prefs.setBool('duel.id.keySent', v);

  @override
  String get installId {
    final id = _prefs.getString('duel.id.install');
    if (id != null) return id;
    final made = randomKey(12);
    _prefs.setString('duel.id.install', made);
    return made;
  }

  void _set(String k, String? v) => v == null ? _prefs.remove(k) : _prefs.setString(k, v);
}

class MemoryIdentityStore implements IdentityStore {
  MemoryIdentityStore({this.uid, this.key, this.keySent = false, String? installId})
    : installId = installId ?? randomKey(12);

  @override
  String? uid;
  @override
  String? key;
  @override
  bool keySent;
  @override
  final String installId;
}

/// Changing who the phone is signed in as ([FirebaseBackend]; test fakes).
abstract interface class AuthSwitch {
  /// Signed in as now (null: not yet).
  String? get currentUid;

  /// Becomes the player a custom token from the referee names.
  Future<String> signInWithToken(String token);

  /// Signs out and starts again as a new anonymous player.
  Future<String> signInFresh();
}

/// Deleting the signed-in player's sign-in itself ("Delete my data").
abstract interface class AuthForget {
  /// Deletes the current sign-in (best effort: the referee does it too).
  Future<void> forgetUser();
}

/// The [OnlineBackend] the app uses: [inner] (Firebase) plus keeping your
/// player across a reinstall. Signing in, if this phone has a saved player
/// that isn't the one signed in (a reinstall: Firebase made a new one),
/// asks the referee for the old one back with the saved key
/// (`/v1/restore`) and signs in as it.
class IdentityBackend implements OnlineBackend, Wakeable {
  IdentityBackend(this.inner, this.store, {this.onNewPlayer});

  @override
  Future<void> wake() async {
    if (inner case final Wakeable w) await w.wake();
  }

  final OnlineBackend inner;
  final IdentityStore store;

  /// This phone became a different player than the one it had saved (the
  /// old one couldn't be restored): its pips start over on the server.
  void Function()? onNewPlayer;

  /// The saved player deleted their data (on another device): this phone's
  /// copy goes too, rather than coming back as a new player's.
  void Function()? onDeleted;

  /// The saved player came back after a reinstall (this launch).
  var restored = false;

  AuthSwitch? get _auth => inner is AuthSwitch ? inner as AuthSwitch : null;

  Future<String>? _signing;

  @override
  Future<String> signIn() {
    final now = _signing ??= _signIn();
    // A failed sign-in (offline) is tried again next time.
    now.then((_) {}, onError: (Object _) => _signing = null);
    return now;
  }

  Future<String> _signIn() async {
    final auth = _auth;
    final saved = store.uid, key = store.key;
    if (auth != null && saved != null && key != null && auth.currentUid != saved) {
      // Signed in (anonymously) to ask the referee.
      final anon = await inner.signIn();
      if (anon != saved) {
        try {
          final r = await inner.call('/v1/restore', {'uid': saved, 'key': key});
          final uid = await auth.signInWithToken('${r['token']}');
          restored = true;
          return keep(uid);
        } on OnlineError catch (e) {
          // The referee doesn't know the key: this phone is someone new
          // (410: that player deleted their data, so nothing is carried).
          (e.status == 410 ? onDeleted ?? onNewPlayer : onNewPlayer)?.call();
          return keep(anon);
        }
      }
    }
    return keep(await inner.signIn());
  }

  /// [uid] is who this phone is now; a new player gets a new key (sent
  /// with the next hello). [key]: one the referee already has.
  String keep(String uid, {String? key}) {
    if (key != null) {
      store
        ..uid = uid
        ..key = key
        ..keySent = true;
    } else if (store.uid != uid || store.key == null) {
      store
        ..uid = uid
        ..key = randomKey()
        ..keySent = false;
    }
    _signing = Future.value(uid);
    return uid;
  }

  /// Becomes the player [token] names (moving here from another phone),
  /// whose referee already has [key].
  Future<String> become(String token, {required String key}) async {
    final auth = _auth;
    if (auth == null) throw const OnlineError("Can't switch players here");
    return keep(await auth.signInWithToken(token), key: key);
  }

  /// Starts again as a brand-new player (this phone's player moved away).
  /// [forget]: the old sign-in is deleted first (they deleted their data).
  Future<String> startAfresh({bool forget = false}) async {
    final auth = _auth;
    if (auth == null) throw const OnlineError("Can't switch players here");
    if (forget && inner is AuthForget) {
      try {
        await (inner as AuthForget).forgetUser();
      } on Object {
        // Already gone (the referee deletes it too).
      }
    }
    return keep(await auth.signInFresh());
  }

  @override
  Stream<Doc?> watch(String path) => inner.watch(path);

  /// A call refused for want of a sign-in (the browser on an iPhone can
  /// lose it in the background): signs in again, as the same player, and
  /// tries once more.
  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    try {
      return await inner.call(path, body);
    } on OnlineError catch (e) {
      if (e.status != 401) rethrow;
      _signing = null;
      await signIn();
      return inner.call(path, body);
    }
  }
}
