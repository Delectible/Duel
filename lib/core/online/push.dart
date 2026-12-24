import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

/// Whether this phone lets Duel show notifications.
enum PushAllowed { on, off, unknown }

/// Notifications on this phone: asking may we, the phone's token for the
/// referee, and notifications arriving or tapped. [FcmPush] in the app;
/// [NoPush] where there are none (tests, a sideloaded iPhone build).
abstract interface class PushChannel {
  /// Asks to show notifications (Android 13+, iPhone): once, at a moment
  /// it makes sense (a friend added, an invite, a party joined).
  /// [insist]: they tapped "Turn on": if the phone won't ask any more, its
  /// own page for Duel's notifications opens instead.
  Future<void> ask({bool insist = false});

  /// Whether this phone was asked before, as far as it knows itself;
  /// [remembered] is what the account says. (Android's backup brings the
  /// account back after a reinstall, but not the permission.)
  Future<bool> asked({required bool remembered});

  /// Whether they'd show ([PushAllowed.unknown]: nobody can say here).
  Future<PushAllowed> allowed();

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
  Future<void> ask({bool insist = false}) async {}

  @override
  Future<bool> asked({required bool remembered}) async => remembered;

  @override
  Future<PushAllowed> allowed() async => PushAllowed.unknown;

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

  /// MainActivity: what it keeps in the phone's own file (never backed up)
  /// and what Android says.
  static const _device = MethodChannel('duel/device');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> ask({bool insist = false}) async {
    final asking = Stopwatch()..start();
    try {
      await _fcm.requestPermission();
      if (_android) await _device.invokeMethod<void>('pushAsked');
      // Answered at once and still off: the phone didn't ask (they said no
      // before, or switched it off themselves). Only its own page can.
      if (insist && _android && asking.elapsedMilliseconds < 700 && await allowed() == PushAllowed.off) {
        await _device.invokeMethod<void>('notificationSettings');
      }
    } on Object catch (e) {
      debugPrint('Push: no permission ($e)');
    }
  }

  @override
  Future<bool> asked({required bool remembered}) async {
    if (kIsWeb) return remembered;
    try {
      if (_android) return await _device.invokeMethod<bool>('wasPushAsked') ?? remembered;
      final now = await _fcm.getNotificationSettings();
      return now.authorizationStatus != AuthorizationStatus.notDetermined;
    } on Object {
      return remembered;
    }
  }

  @override
  Future<PushAllowed> allowed() async {
    if (kIsWeb) return PushAllowed.unknown;
    try {
      if (_android) {
        return switch (await _device.invokeMethod<bool>('notificationsOn')) {
          true => PushAllowed.on,
          false => PushAllowed.off,
          null => PushAllowed.unknown,
        };
      }
      final now = await _fcm.getNotificationSettings();
      return switch (now.authorizationStatus) {
        AuthorizationStatus.authorized || AuthorizationStatus.provisional => PushAllowed.on,
        _ => PushAllowed.off,
      };
    } on Object {
      return PushAllowed.unknown;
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
