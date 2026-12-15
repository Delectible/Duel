import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'store.dart';

/// One notification for one player. [data] travels with it (strings only,
/// as FCM wants): the app reads `kind` (invite, friend, start, turn) and
/// what goes with it when the notification is tapped.
class Push {
  const Push({
    required this.uid,
    required this.title,
    required this.body,
    this.data = const {},
    this.onlyIfAway = false,
  });

  final String uid;
  final String title;
  final String body;
  final Map<String, String> data;

  /// Only if they're not in the app right now (see [Outbox.present]).
  final bool onlyIfAway;

  @override
  String toString() => 'Push($uid: $title / $body $data)';
}

enum Sent {
  ok,

  /// FCM says the token is no good (app uninstalled, token rotated): drop it.
  badToken,
  failed,
}

/// Sends a notification to one phone (its FCM token).
abstract interface class Pusher {
  Future<Sent> send(String token, Push push);
}

/// Nothing set up to send with: notifications are skipped.
class NoPusher implements Pusher {
  const NoPusher();

  @override
  Future<Sent> send(String token, Push push) async => Sent.failed;
}

/// Tests: keeps what would have gone out; tokens in [bad] are refused.
class FakePusher implements Pusher {
  final sent = <({String token, Push push})>[];
  final bad = <String>{};

  @override
  Future<Sent> send(String token, Push push) async {
    if (bad.contains(token)) return Sent.badToken;
    sent.add((token: token, push: push));
    return Sent.ok;
  }
}

/// Firebase Cloud Messaging (HTTP v1), signed in as the referee's own
/// service account (role Firebase Cloud Messaging Admin; the client's
/// token needs the firebase.messaging or cloud-platform scope).
/// https://firebase.google.com/docs/cloud-messaging/send/v1-api
class FcmPusher implements Pusher {
  FcmPusher(this._client, this.projectId);

  final http.Client _client;
  final String projectId;

  /// The Android notification channel the app makes (MainActivity.kt).
  static const channel = 'duel';

  @override
  Future<Sent> send(String token, Push push) async {
    final res = await _client.post(
      Uri.parse('https://fcm.googleapis.com/v1/projects/$projectId/messages:send'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({
        'message': {
          'token': token,
          'notification': {'title': push.title, 'body': push.body},
          'data': push.data,
          'android': {
            'priority': 'HIGH',
            'notification': {'channel_id': channel},
          },
          'apns': {
            'payload': {
              'aps': {'sound': 'default'},
            },
          },
        },
      }),
    );
    if (res.statusCode == 200) return Sent.ok;
    // UNREGISTERED (404), a token from another project (403), or a token
    // FCM can't read (400 naming the registration token).
    final body = res.body;
    if (res.statusCode == 404 ||
        body.contains('UNREGISTERED') ||
        body.contains('SENDER_ID_MISMATCH') ||
        (res.statusCode == 400 && body.contains('registration token'))) {
      return Sent.badToken;
    }
    // ignore: avoid_print
    print('FCM ${res.statusCode}: $body');
    return Sent.failed;
  }
}

/// A [Store] that sends the notifications a transaction asked for once it
/// has committed (a transaction that's retried, or fails, sends nothing
/// twice or at all). Every notification goes out from here: the referee
/// queues them with [queue] and [Outbox] looks up each player's token and
/// whether they're in the app. Without an Outbox (tests that don't care)
/// queued notifications are dropped.
class Outbox implements Store {
  Outbox(this.inner, this.pusher, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Store inner;
  final Pusher pusher;
  final DateTime Function() _clock;

  static final _queues = Expando<List<Push>>();

  /// Sends [push] once the transaction [tx] has committed.
  static void queue(Tx tx, Push push) => _queues[tx]?.add(push);

  /// In the app this long after its last hello (the app says hello every
  /// two minutes while it's open), unless it said it went away.
  static const presentFor = Duration(minutes: 4);

  /// [player] (`players/{uid}`) has the app open right now.
  static bool present(Doc? player, DateTime now) {
    if (player == null || player['away'] == true) return false;
    final seen = player['seen'];
    return seen is int && now.millisecondsSinceEpoch - seen < presentFor.inMilliseconds;
  }

  @override
  Future<Doc?> get(String path) => inner.get(path);

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) async {
    var queued = <Push>[];
    final result = await inner.transaction((tx) {
      queued = _queues[tx] = [];
      return body(tx);
    });
    if (queued.isNotEmpty) {
      try {
        await deliver(queued).timeout(const Duration(seconds: 5));
      } on Object catch (e) {
        // ignore: avoid_print
        print('Push failed: $e');
      }
    }
    return result;
  }

  /// Sends each of [pushes] to its player's phone, if they have one.
  Future<void> deliver(List<Push> pushes) => Future.wait([
    for (final p in pushes)
      () async {
        final player = await inner.get('players/${p.uid}');
        final token = player?['fcm'];
        if (token is! String || token.isEmpty) return;
        if (p.onlyIfAway && present(player, _clock())) return;
        if (await pusher.send(token, p) == Sent.badToken) await _drop(p.uid, token);
      }(),
  ]);

  /// Forgets [token] (unless the phone has sent a new one since).
  Future<void> _drop(String uid, String token) => inner.transaction((tx) async {
    final player = await tx.get('players/$uid');
    if (player == null || player['fcm'] != token) return;
    tx.set('players/$uid', {...player}..remove('fcm'));
  });
}
