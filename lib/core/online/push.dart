import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../debug/web_info.dart';
import 'firebase_config.dart';

/// A notification that arrived while the app was open (shown in the app
/// as a banner: phones don't show their own then).
class PushNote {
  const PushNote({this.title, this.body, this.data = const {}});

  final String? title;
  final String? body;

  /// What it's about: `kind` (invite, friend, start, turn) and its details
  /// (invite: code, party, from; friend: uid; start / turn: party, match).
  final Map<String, String> data;
}

/// Notifications on this phone: asking may we, the phone's token for the
/// referee, and notifications arriving or tapped. [FcmPush] in the app;
/// [NoPush] where there are none (tests, a sideloaded iPhone build).
abstract interface class PushChannel {
  /// Asks to show notifications (Android 13+, iPhone): once, at a moment
  /// it makes sense (a friend added, an invite, a party joined).
  Future<void> ask();

  /// This phone's token (null: none, e.g. an iPhone build without push).
  Future<String?> token();

  /// New tokens (the old one stops working).
  Stream<String> get tokens;

  /// Arrived while the app was open.
  Stream<PushNote> get received;

  /// Tapped while the app was in the background.
  Stream<Map<String, String>> get opened;

  /// Tapped while the app was closed: what opened it.
  Future<Map<String, String>?> initial();
}

class NoPush implements PushChannel {
  const NoPush();

  @override
  Future<void> ask() async {}

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokens => const Stream.empty();

  @override
  Stream<PushNote> get received => const Stream.empty();

  @override
  Stream<Map<String, String>> get opened => const Stream.empty();

  @override
  Future<Map<String, String>?> initial() async => null;
}

/// Firebase Cloud Messaging. Notifications are shown by the phone itself
/// when the app isn't open (Android: the `duel` channel, made in
/// MainActivity.kt). Never throws: without push the app just carries on.
class FcmPush implements PushChannel {
  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  static Map<String, String> _data(RemoteMessage m) => {for (final e in m.data.entries) e.key: '${e.value}'};

  @override
  Future<void> ask() async {
    try {
      await _fcm.requestPermission();
    } on Object catch (e) {
      debugPrint('Push: no permission ($e)');
    }
  }

  @override
  Future<String?> token() async {
    try {
      // An iPhone needs its APNs token first (none in a sideloaded build:
      // free Apple IDs can't have push).
      if (kIsWeb) {
        // The browser: only once allowed (asking happens on a tap, in
        // Settings or askForNotifications), never a surprise prompt.
        if (WebInfo.notifications != 'granted') return null;
        // ignore: deprecated_member_use
        return await _fcm.getToken(vapidKey: FirebaseConfig.vapidKey).timeout(const Duration(seconds: 15));
      }
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          await _fcm.getAPNSToken().timeout(const Duration(seconds: 10)) == null) {
        return null;
      }
      // A registration token, as FCM's HTTP v1 send takes (the newer
      // register() / installation ids aren't needed yet).
      // ignore: deprecated_member_use
      return await _fcm.getToken().timeout(const Duration(seconds: 15));
    } on Object catch (e) {
      debugPrint('Push: no token ($e)');
      return null;
    }
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokens => _fcm.onTokenRefresh.handleError((Object _) {});

  @override
  Stream<PushNote> get received => FirebaseMessaging.onMessage.map(
    (m) => PushNote(title: m.notification?.title, body: m.notification?.body, data: _data(m)),
  );

  @override
  Stream<Map<String, String>> get opened => FirebaseMessaging.onMessageOpenedApp.map(_data);

  @override
  Future<Map<String, String>?> initial() async {
    try {
      final m = await _fcm.getInitialMessage();
      return m == null ? null : _data(m);
    } on Object {
      return null;
    }
  }
}
