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
    this.surelyThere = false,
    this.inboxOnly = false,
    this.noNote = false,
    this.tag,
    this.ttl,
  });

  final String uid;
  final String title;
  final String body;
  final Map<String, String> data;

  /// Only if they're not in the app right now (see [Outbox.present]).
  final bool onlyIfAway;

  /// With [onlyIfAway]: only a device heard from in the last
  /// [Outbox.presentFor] counts as there, however seldom it says hello. One
  /// killed without a goodbye would keep this quiet for twelve minutes; an
  /// open app shows nothing for these kinds, so once too often is harmless.
  final bool surelyThere;

  /// Only to `inbox/{uid}` (an open app shows it), no notification: a
  /// reminder of something already sent.
  final bool inboxOnly;

  /// No `inbox/{uid}` note though it goes out whoever's there (a turn
  /// nudge: an open app shows the game itself).
  final bool noNote;

  /// Notifications with the same tag replace each other on the phone (a
  /// rematch ask naming one more person; a party's "started" and "your
  /// turn"), and one still on its way is dropped for the newer: null,
  /// each stands alone.
  final String? tag;

  /// Not worth delivering after this long (a phone that was off: "your
  /// turn" once the turn has run out). Null: FCM's own four weeks.
  final Duration? ttl;

  /// The words that mute it on a device (`mute` in its hello): its kind.
  String get kind => data['kind'] ?? '';

  /// The same, with its inbox `note` id in [data].
  Push withNote(String id) => Push(
    uid: uid,
    title: title,
    body: body,
    data: {...data, 'note': id},
    onlyIfAway: onlyIfAway,
    surelyThere: surelyThere,
    inboxOnly: inboxOnly,
    noNote: noNote,
    tag: tag,
    ttl: ttl,
  );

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

  /// The browser version.
  static const site = 'https://duel.dingodigital.app';

  /// Where a tap on [push] goes in a browser: an invite joins the party.
  static String webLink(Push push) => switch (push.data) {
    {'kind': 'invite', 'code': final String code} => '$site/j/$code',
    _ => '$site/',
  };

  /// What FCM is sent for [push] ([now]: when an iPhone's copy runs out
  /// is a time of day). Every kind goes at once (Android HIGH wakes a
  /// dozing phone, APNs 10, web push "high"): they're all someone waiting.
  /// With a [Push.ttl] it's dropped rather than delivered late; with a
  /// [Push.tag] a newer one replaces it, shown or still on its way.
  static Map<String, Object?> message(String token, Push push, DateTime now) {
    final ttl = push.ttl?.inSeconds;
    return {
      'token': token,
      'notification': {'title': push.title, 'body': push.body},
      'data': push.data,
      'android': {
        'priority': 'HIGH',
        'ttl': ?(ttl == null ? null : '${ttl}s'),
        'collapse_key': ?push.tag,
        'notification': {'channel_id': channel, 'tag': ?push.tag},
      },
      'apns': {
        'headers': {
          'apns-priority': '10',
          'apns-collapse-id': ?push.tag,
          'apns-expiration': ?(ttl == null ? null : '${now.millisecondsSinceEpoch ~/ 1000 + ttl}'),
        },
        'payload': {
          'aps': {'sound': 'default'},
        },
      },
      // The browser: a tap opens this (an invite's join link).
      'webpush': {
        'headers': {'Urgency': 'high', 'TTL': ?(ttl == null ? null : '$ttl')},
        'notification': {'tag': ?push.tag},
        'fcm_options': {'link': webLink(push)},
      },
    };
  }

  @override
  Future<Sent> send(String token, Push push) async {
    final res = await _client.post(
      Uri.parse('https://fcm.googleapis.com/v1/projects/$projectId/messages:send'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({'message': message(token, push, DateTime.now())}),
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

  static final _queues = Expando<_Queue>();
  static var _seq = 0;

  /// How long an inbox note is kept (Firestore TTL on `expireAt`).
  static const inboxLife = Duration(days: 1);

  /// Sends [push] once the transaction [tx] has committed.
  ///
  /// One that only goes to someone away (your turn, on every move of a
  /// game) needs to know whether they are: that's looked up now, while
  /// the move is being saved, so the mover's answer doesn't wait for it
  /// afterwards.
  static void queue(Tx tx, Push push) {
    final q = _queues[tx];
    if (q == null) return;
    q.pushes.add(push);
    if (push.onlyIfAway || push.noNote) q.lookUp(push.uid);
  }

  /// Runs [then] once the transaction [tx] has committed (a try that's
  /// thrown away runs nothing): what the referee keeps in memory about
  /// something it has just saved ([Numbers]).
  static void after(Tx tx, void Function() then) => _queues[tx]?.after.add(then);

  /// In the app this long after its last hello (the app says hello every
  /// two minutes while it's open; one that says it less often gets longer:
  /// [slackOf]), unless it said it went away.
  static const presentFor = Duration(minutes: 4);

  /// A newer app says hello less often and says how often (`beat`,
  /// seconds, kept on its device's entry: `Players.hello`). Everything
  /// that asks "seen lately?" gives such a device that much longer than
  /// the two minutes these windows were made for.
  static int slackOf(Map<Object?, Object?> device) {
    final beat = device['beat'];
    return beat is int && beat > 120 ? (beat.clamp(120, beatMost) - 120) * 1000 : 0;
  }

  /// The longest `beat` an app may claim (seconds), and its slack (ms).
  static const beatMost = 900;
  static const slackMost = (beatMost - 120) * 1000;

  /// The most slack any of [player]'s devices has ([slackOf]).
  static int slack(Doc? player) {
    final devices = player?['devices'];
    if (devices is! Map) return 0;
    var most = 0;
    for (final d in devices.values) {
      if (d is Map && slackOf(d) > most) most = slackOf(d);
    }
    return most;
  }

  /// [player] (`players/{uid}`) has the app open right now, on any of its
  /// devices. [surely]: without the slack of an app that says hello less
  /// often ([Push.surelyThere]).
  static bool present(Doc? player, DateTime now, {bool surely = false}) {
    if (player == null) return false;
    bool here(Map<Object?, Object?> d) {
      final seen = d['seen'];
      return d['away'] != true &&
          seen is int &&
          now.millisecondsSinceEpoch - seen < presentFor.inMilliseconds + (surely ? 0 : slackOf(d));
    }

    final devices = player['devices'];
    if (devices is Map && devices.isNotEmpty) return devices.values.any((d) => d is Map && here(d));
    return here(player);
  }

  /// The kinds of notification a device may switch off (`mute` in its
  /// hello, 1.13: "Your turn" in Settings).
  static const mutable = {'turn'};

  /// [player]'s push tokens: one per device that sent one, less those
  /// that have switched [kind] off.
  static Set<String> tokens(Doc? player, {String? kind}) {
    final devices = player?['devices'];
    bool muted(Map<Object?, Object?> d) =>
        kind != null && d['mute'] is List && (d['mute'] as List).contains(kind);
    final quiet = {
      if (devices is Map)
        for (final d in devices.values)
          if (d is Map && muted(d)) d['fcm'],
    };
    return {
      if (devices is Map)
        for (final d in devices.values)
          if (d is Map && !muted(d) && d['fcm'] is String && (d['fcm'] as String).isNotEmpty)
            d['fcm'] as String,
      if (player?['fcm'] case final String t when t.isNotEmpty && !quiet.contains(t)) t,
    };
  }

  @override
  Future<Doc?> get(String path) => inner.get(path);

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) async {
    // (A transaction that's tried again starts a new queue: the last
    // try's is the one that counts.)
    var queue = _Queue(inner);
    final result = await inner.transaction((tx) {
      queue = _queues[tx] = _Queue(inner);
      return body(tx);
    });
    for (final then in queue.after) {
      then();
    }
    if (queue.pushes.isNotEmpty) {
      try {
        await deliver(queue.pushes, players: queue.players).timeout(const Duration(seconds: 5));
      } on Object catch (e) {
        // ignore: avoid_print
        print('Push failed: $e');
      }
    }
    return result;
  }

  /// Sends each of [pushes] to every device of its player that has a
  /// token.
  ///
  /// Those that go out whether or not the app is open (invites, friends)
  /// also land in `inbox/{uid}` (the latest one, kept a day): an app
  /// that's open shows it as a banner even with no push (the browser, an
  /// iPhone build without it). `note` ties the two together, so a phone
  /// that gets both shows it once.
  ///
  /// [players]: `players/{uid}` already being read for some of them
  /// ([queue]); the rest are read here.
  Future<void> deliver(List<Push> pushes, {Map<String, Future<Doc?>> players = const {}}) => Future.wait([
    for (final raw in pushes)
      () async {
        final now = _clock();
        final bare = raw.onlyIfAway || raw.noNote;
        final p = bare ? raw : raw.withNote('${now.microsecondsSinceEpoch}${_seq++}');
        // The note and the look-up go out together.
        final noted = bare
            ? null
            : inner.transaction((tx) async {
                tx.set('inbox/${p.uid}', {
                  'note': p.data['note'],
                  'title': p.title,
                  'body': p.body,
                  'data': p.data,
                  'at': now.millisecondsSinceEpoch,
                  'expireAt': now.toUtc().add(inboxLife),
                });
              });
        if (p.inboxOnly) {
          await noted;
          return;
        }
        final (_, player) = await (
          noted ?? Future<void>.value(),
          players[p.uid] ?? inner.get('players/${p.uid}'),
        ).wait;
        if (p.onlyIfAway && present(player, now, surely: p.surelyThere)) return;
        await Future.wait([
          for (final token in tokens(player, kind: p.kind))
            () async {
              if (await pusher.send(token, p) == Sent.badToken) await _drop(p.uid, token);
            }(),
        ]);
      }(),
  ]);

  /// [push] to one device, whether or not its app is open.
  Future<Sent> sendTo(String token, Push push) async {
    final sent = await pusher.send(token, push);
    if (sent == Sent.badToken) await _drop(push.uid, token);
    return sent;
  }

  /// Forgets [token] wherever it's kept (unless the device has sent a new
  /// one since).
  Future<void> _drop(String uid, String token) => inner.transaction((tx) async {
    final player = await tx.get('players/$uid');
    if (player == null) return;
    final next = {...player};
    var changed = false;
    if (next['fcm'] == token) {
      next.remove('fcm');
      changed = true;
    }
    if (next['devices'] case final Map<Object?, Object?> devices) {
      next['devices'] = {
        for (final e in devices.entries)
          e.key: e.value is Map && (e.value as Map)['fcm'] == token
              ? ({...(e.value as Map)}..remove('fcm'))
              : e.value,
      };
      changed |= devices.values.any((d) => d is Map && d['fcm'] == token);
    }
    if (changed) tx.set('players/$uid', next);
  });
}

/// What one transaction wants sent once it's saved.
class _Queue {
  _Queue(this._store);

  final Store _store;
  final pushes = <Push>[];
  final after = <void Function()>[];

  /// `players/{uid}` being read meanwhile (a read that fails counts as
  /// nobody known: no notification, as for a player who never said hello).
  final players = <String, Future<Doc?>>{};

  void lookUp(String uid) =>
      players[uid] ??= _store.get('players/$uid').then<Doc?>((d) => d, onError: (Object _) => null);
}
