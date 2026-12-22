import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'firebase_config.dart';

/// Whether this build can go online, and starting Firebase if so.
///
/// Online play needs the Firebase project's settings in [FirebaseConfig].
/// Without them (or if Firebase fails to start, e.g. no network on first
/// launch) the app runs exactly as before: bot games, nothing online.
abstract final class Online {
  static var _ready = false;

  /// Firebase started: online features can be offered.
  static bool get ready => _ready;

  static FirebaseOptions? get _options => switch (defaultTargetPlatform) {
    // The browser (on any device): its own web app.
    _ when kIsWeb => FirebaseConfig.web,
    TargetPlatform.android => FirebaseConfig.android,
    TargetPlatform.iOS => FirebaseConfig.ios,
    _ => null,
  };

  static bool get configured => _options != null;

  static Future<void> start({void Function()? early}) async {
    final options = _options;
    if (options == null) return;
    if (await _testRobot()) {
      debugPrint('Online off: a test robot (pre-launch report)');
      return;
    }
    // Going online: what needn't wait for Firebase starts now (the
    // referee's wake-up ping).
    early?.call();
    try {
      // Never hang on it: after a while the app just stays offline.
      await Firebase.initializeApp(options: options).timeout(const Duration(seconds: 15));
      _ready = true;
      // In the browser, the sign-in is kept in local storage: an iPhone's
      // Safari can lose its IndexedDB (Firebase's default) in the
      // background, and with it who you are.
      if (kIsWeb) {
        // Long polling: Safari's streaming connection can stall without an
        // error, and moves then arrive late.
        FirebaseFirestore.instance.settings = const Settings(webExperimentalForceLongPolling: true);
        unawaited(FirebaseAuth.instance.setPersistence(Persistence.LOCAL).catchError((Object _) {}));
      }
    } on Object catch (e) {
      debugPrint('Online off: Firebase did not start ($e)');
    }
  }

  /// Google Play's pre-launch report runs every build on test phones with a
  /// robot tapping at random (Firebase Test Lab). Kept offline, it can't
  /// sit at the shared tables as "Player" and leave people waiting on it.
  static Future<bool> _testRobot() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await const MethodChannel('duel/device').invokeMethod<bool>('testLab') ?? false;
    } on Object {
      return false;
    }
  }
}
