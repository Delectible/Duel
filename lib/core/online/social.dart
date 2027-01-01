import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../account/account.dart';
import '../app_info.dart';
import '../debug/oops.dart';
import '../games/gamer_link.dart';
import '../games/games_hub.dart';
import '../session/away.dart';
import '../session/hand.dart';
import 'blocks.dart';
import 'devices.dart';
import 'features.dart';
import 'doing.dart';
import 'friends_service.dart';
import 'identity.dart';
import '../session/seats.dart';
import 'party.dart';
import 'profile_sync.dart';
import 'push.dart';

/// The social side of being online, next to the [PartyService]: saying
/// hello to the referee (who you are, whether the app is open, what you're
/// doing), your friends, notifications, your linked devices and your
/// account kept on the server ([profile]). [Social.of] finds it from the
/// party (main.dart starts it with online).
class Social extends ChangeNotifier {
  Social({
    required this.party,
    required this.identity,
    this.push = const NoPush(),
    GamesHub games = const NoHub(),
    GamerMemory? gamerMemory,
    String? platform,
    String? label,
    @visibleForTesting this.heartbeat = const Duration(minutes: 2),
    @visibleForTesting this.settle = const Duration(milliseconds: 1500),
    @visibleForTesting Duration profileSettle = const Duration(seconds: 5),
  }) : platform = platform ?? _platform,
       label = label ?? _label(platform ?? _platform) {
    _of[party] = this;
    identity.onNewPlayer ??= () => account.restartWallet();
    identity.onDeleted ??= () => account.wipe();
    friends = FriendsService(party, onFriendAdded: askForNotifications);
    profile = ProfileSync(party, settle: profileSettle);
    party.device = identity.store.installId;
    mine = MyDevices(party, installId: identity.store.installId);
    gamer = GamerLink(this, games, gamerMemory ?? LocalGamerMemory(), settle: settle * 2);
  }

  static final _of = Expando<Social>();

  /// The social side of [party] (null: offline, or not started).
  static Social? of(PartyService? party) => party == null ? null : _of[party];

  final PartyService party;
  final IdentityBackend identity;
  final PushChannel push;
  final String platform;

  /// What this device is called in your devices list ("Android phone",
  /// "iPad", "Browser").
  final String label;

  /// How often an open app says it's still here.
  final Duration heartbeat;

  /// Changes (screens, name) are sent once things settle for this long.
  final Duration settle;

  late final FriendsService friends;

  /// Your account on the server, the same on every linked device.
  late final ProfileSync profile;

  /// Your other devices: what each is doing, where you sit (they follow
  /// each other into online games and tables).
  late final MyDevices mine;

  /// Your player in Play Games or Game Center: the backup, achievements.
  late final GamerLink gamer;

  Account get account => party.account;
  IdentityStore get _ids => identity.store;

  static String get _platform => switch (defaultTargetPlatform) {
    _ when kIsWeb => 'web',
    TargetPlatform.iOS => 'ios',
    _ => 'android',
  };

  static String _label(String platform) {
    if (platform == 'web') return 'Browser';
    final views = PlatformDispatcher.instance.views;
    final view = views.isEmpty ? null : views.first;
    final tablet = view != null && (view.physicalSize / view.devicePixelRatio).shortestSide >= 600;
    return switch (platform) {
      'ios' => tablet ? 'iPad' : 'iPhone',
      _ => tablet ? 'Android tablet' : 'Android phone',
    };
  }

  /// Your friend code (from the referee).
  String? get friendCode => friends.code;

  /// Something to tell you once (and then [noticeSeen]): "This device was
  /// removed from your player".
  String? notice;

  void noticeSeen() {
    notice = null;
    _changed();
  }

  final _received = StreamController<PushNote>.broadcast();
  final _opened = StreamController<Map<String, String>>.broadcast();

  /// Notifications that came in while the app was open.
  Stream<PushNote> get received => _received.stream;

  /// Notifications tapped (the app was in the background, or closed: then
  /// it waits in [pendingTap] until the app is ready for it).
  Stream<Map<String, String>> get opened => _opened.stream;
  Map<String, String>? pendingTap;

  String? _token;
  Timer? _beat, _soon;

  /// With a referee that understands `beat` (its hello answers `beats`;
  /// taken as read until one doesn't), the heartbeat goes once in
  /// this many [heartbeat]s (every ten minutes, not two: each one is a
  /// write, and an open app that does nothing else was thirty an hour).
  /// The hello says so, and the referee gives this device that much longer
  /// before it counts as gone (an app that closes says so itself; only one
  /// that dies without a word is seen as here for longer).
  static const slowBeats = 5;
  var _slow = true, _quietBeats = 0;
  final _subs = <StreamSubscription<Object?>>[];
  var _started = false, _disposed = false;

  /// Starts saying hello and listening for notifications.
  void start() {
    if (_started) return;
    _started = true;
    Away.notifier.addListener(_awayChanged);
    Absent.notifier.addListener(_awayChanged);
    Doing.notifier.addListener(_later);
    party.addListener(_partyChanged);
    account.addListener(_accountChanged);
    _lastName = '$_nameFace ${account.turnPush}';
    _beat = Timer.periodic(heartbeat, (_) async {
      if (Away.now) return;
      // A party, table or game in front: the referee is kept awake between
      // the hellos (a ping that reads nothing, when nothing else has been
      // heard from it for a while).
      party.keepWarm();
      // A referee that knows this app says hello less often ([slowBeats])
      // hears it that often; anything that changes still goes at once.
      if (_slow && ++_quietBeats < slowBeats) return;
      // An iPhone's token can come late (after its APNs registration).
      _token ??= await push.token();
      unawaited(hello(force: true));
    });
    _subs
      ..add(
        push.tokens.listen((t) {
          _token = t;
          unawaited(hello(force: true));
        }),
      )
      ..add(push.received.listen(_note))
      ..add(push.opened.listen(_tap));
    unawaited(() async {
      final first = await push.initial();
      if (first != null) _tap(first);
    }());
    party.onUnsure = _findParty;
    unawaited(() async {
      _token = await push.token();
      await hello(force: true);
      _listen();
      unawaited(mine.start().catchError((Object e) => debugPrint('devices: not following ($e)')));
      await friends.refresh();
    }());
    profile.start();
    // Errors nobody expected go to the referee (Settings turns it off).
    unawaited(Oops.attach(party));
    // Another of your devices at the same game or table: you're there, so
    // this one doesn't ask "Are you still here?".
    IdleWatch.elsewhere = _sharedHere;
  }

  /// Inbox notes already shown (a push and its inbox copy show once).
  final _notes = <String>{};
  final _startedAt = DateTime.now();

  /// How old an inbox note may be and still show when the app opens.
  static const noteFresh = Duration(minutes: 10);

  void _note(PushNote n) {
    final id = n.data['note'];
    if (id != null && !_notes.add(id)) return;
    // An invite: it waits in the Friends screen too. (And the referee
    // starts waking: joining is the likely next tap.)
    if (n.data['kind'] == 'invite') {
      party.warm();
      unawaited(friends.refresh());
    }
    _received.add(n);
  }

  /// The player whose documents are being followed, and the following.
  String? _following;
  final _feeds = <StreamSubscription<Object?>>[];

  /// Follows this player's inbox and own document, once there is one:
  /// after every hello, because the first may come long after [start] (a
  /// new player still typing a name, a launch offline), the player can
  /// change (a linked device), and a feed can break.
  void _listen() {
    final uid = party.uid;
    if (uid == null || uid == _following || _disposed) return;
    _unlisten();
    _following = uid;
    _watchInbox(uid);
    _watchGone(uid);
  }

  void _unlisten() {
    _following = null;
    for (final f in _feeds) {
      unawaited(f.cancel());
    }
    _feeds.clear();
  }

  /// The next hello follows afresh.
  void _feedBroke(Object e) {
    debugPrint('Inbox: not following ($e)');
    _following = null;
  }

  /// `inbox/{uid}`: the latest invite or new friend, for an app that's open
  /// without push (the browser).
  void _watchInbox(String uid) {
    _feeds.add(
      party.backend.watch('inbox/$uid').listen((d) {
        if (d == null) return;
        final at = d['at'];
        final old = _startedAt.subtract(noteFresh);
        if (at is! int || DateTime.fromMillisecondsSinceEpoch(at).isBefore(old)) return;
        _note(
          PushNote(
            title: d['title'] as String?,
            body: d['body'] as String?,
            data: {for (final e in ((d['data'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
          ),
        );
      }, onError: _feedBroke),
    );
  }

  void _tap(Map<String, String> data) {
    if (data['note'] case final String id) _notes.add(id);
    // A notification tapped: whatever it opens asks the referee next.
    party.warm(asked: true);
    if (_opened.hasListener) {
      _opened.add(data);
    } else {
      pendingTap = data;
    }
  }

  // --- Hello -----------------------------------------------------------------

  /// What you're doing: the party's game on screen, else the screens'.
  Map<String, Object?> get doing {
    final game = party.screenGame;
    if (game != null) return DoingNow('match', game: game, id: party.match?['id'] as String?).toJson();
    final now = Doing.now;
    if (now.kind == 'party' && party.partyId != null) return DoingNow('party', id: party.partyId).toJson();
    return now.toJson();
  }

  /// Another device of yours is at the game or table this one shows.
  bool _sharedHere() {
    final d = doing;
    final kind = d['kind'];
    return const {'match', 'cash', 'bj'}.contains(kind) && mine.atWith('$kind', d['id'] as String?) != null;
  }

  String? _lastSent;
  var _sending = false, _again = false;
  String? _lastGame;
  String _lastName = '';

  String get _nameFace => '${account.name}|${jsonEncode(account.avatar.toJson())}';

  Map<String, Object?> _body() => {
    'name': account.name == 'You' ? 'Player' : account.name,
    'face': account.avatar.toJson(),
    'version': AppInfo.version,
    if (account.human case final n when n > 0) 'human': n,
    // Touched by a hand, or by a program (1.18.2).
    'touch': ?Hand.touch,
    'platform': platform,
    'label': label,
    'doing': doing,
    // Stepped away too (a hidden desktop tab, "Are you still here?").
    'away': Away.now || Absent.now,
    if (_slow) 'beat': heartbeat.inSeconds * slowBeats,
    'installId': _ids.installId,
    'fcm': ?_token,
    // Notifications switched off here (1.13; an older referee ignores it).
    if (!account.turnPush) 'mute': ['turn'],
    if (!_ids.keySent) 'restoreKey': ?_ids.key,
  };

  /// Tells the referee who you are and what you're doing (if anything
  /// changed since the last time, or [force]: the heartbeat).
  Future<void> hello({bool force = false}) async {
    // Still on the welcome screen: the name it asks for says hello.
    if (_disposed || account.newPlayer) return;
    if (_sending) {
      _again = true;
      return;
    }
    _soon?.cancel();
    _sending = true;
    try {
      await party.signedIn();
      final body = _body();
      final text = jsonEncode(body);
      if (!force && !_unsaid && text == _lastSent) return;
      final r = await party.backend.call('/v1/hello', body);
      _lastSent = text;
      _unsaid = false;
      _retry?.cancel();
      _retryWait = _firstRetry;
      _quietBeats = 0;
      if (r['owner'] == false) return await _movedAway(deleted: r['deleted'] == true);
      _listen();
      Features.of(party)?.heard(r);
      // An older referee (no `beats`): the heartbeat every time, and said
      // again without a `beat`. (And back, should it change.)
      if (_slow != (r['beats'] == 1)) {
        _slow = !_slow;
        _again = true;
      }
      if (body.containsKey('restoreKey') && body['restoreKey'] == _ids.key) _ids.keySent = true;
      // In a party on another of your devices: here too.
      if (r['party'] case final String id) party.adopt(id);
      final code = r['friendCode'];
      if (code is String && code != friends.code) {
        friends.code = code;
        _changed();
      }
    } on Object catch (e) {
      // Offline: again in a moment (or at the next change).
      _missed();
      debugPrint('Hello failed: $e');
    } finally {
      _sending = false;
      if (_again && !_disposed) {
        _again = false;
        unawaited(hello());
      }
    }
  }

  /// Something changed: say so once things settle.
  void _later() {
    if (_disposed) return;
    _soon?.cancel();
    _soon = Timer(settle, () => unawaited(hello()));
  }

  /// A join or a new party whose answer never came: the hello's answer says
  /// which party the referee has you in.
  void _findParty() {
    _unsaid = true;
    _again = _sending;
    _retry?.cancel();
    _retry = Timer(_retryWait = _firstRetry, () => unawaited(hello()));
  }

  /// The last hello didn't get through (or what it'd say is needed): said
  /// again soon, then less and less often. Until then the referee may have
  /// you away (and leave you out of the party's next game), or a friend
  /// see you where you no longer are.
  var _unsaid = false;
  Timer? _retry;
  static const _firstRetry = Duration(seconds: 3);
  Duration _retryWait = _firstRetry;

  void _missed() {
    _unsaid = true;
    if (_disposed) return;
    _retry?.cancel();
    _retry = Timer(_retryWait, () => unawaited(hello()));
    // (Up to 24 s: with the line back, whoever's in a party is missed.)
    if (_retryWait < _firstRetry * 8) _retryWait *= 2;
  }

  /// Going away or coming back: at once (a phone going to the background
  /// may not get another chance).
  void _awayChanged() => unawaited(hello());

  String? _lastParty;

  void _partyChanged() {
    if (party.screenGame != _lastGame) {
      _lastGame = party.screenGame;
      _later();
    }
    final id = party.partyId;
    if (id != _lastParty) {
      _lastParty = id;
      if (id != null) unawaited(askForNotifications());
      _later();
    }
  }

  void _accountChanged() {
    final now = '$_nameFace ${account.turnPush}';
    if (now == _lastName) return;
    _lastName = now;
    _later();
  }

  // --- Notifications -----------------------------------------------------------

  /// Asks to show notifications, once (the first party, friend or invite),
  /// then sends the phone's token.
  /// [force]: ask again (a tap on Settings' notifications button).
  Future<void> askForNotifications({bool force = false}) async {
    if (!force && await push.asked(remembered: account.sawTip('push.asked'))) return;
    account.tipShown('push.asked');
    await push.ask(insist: force);
    final t = await push.token();
    if (t != null && t != _token) {
      _token = t;
      await hello(force: true);
    }
  }

  /// How long after the tap a test notification is sent: time to close Duel.
  static const testAfter = Duration(seconds: 8);

  /// Asks the referee for a notification to this device in [testAfter].
  /// Answers what to say about it (seen only if Duel stayed open).
  Future<String> testNotification() async {
    try {
      _token ??= await push.token();
      if (_token == null) return 'This phone has no address for notifications yet. Try again in a minute.';
      // The referee needs this device's token first.
      await hello(force: true);
      final r = await party.backend.call('/v1/push/test', {
        'installId': _ids.installId,
        'after': testAfter.inSeconds,
      });
      return switch (r['sent']) {
        'ok' => 'Sent. With Duel open it shows as a banner in the app.',
        'badToken' => 'This phone’s address was out of date. Close Duel, open it and try again.',
        _ => 'It couldn’t be sent. Try again in a minute.',
      };
    } on Object catch (e) {
      debugPrint('Push test: $e');
      return 'Couldn’t reach the server. Try again in a minute.';
    }
  }

  // --- Linked devices ------------------------------------------------------------

  /// On a device already playing: a code for the device to link
  /// ({code, until}). Your account goes up to the server first.
  Future<({String code, DateTime until})> linkOut() async {
    await party.signedIn();
    // The referee needs to know this install, and the other device needs
    // this account.
    await hello(force: true);
    await profile.save();
    final r = await party.backend.call('/v1/link/start');
    return (code: '${r['code']}', until: DateTime.fromMillisecondsSinceEpoch(r['until']! as int));
  }

  /// On the device being linked: becomes the player another device's
  /// [code] names, and takes its account (this device's own is left
  /// behind). A 1.7 phone's move code works too. Returns an error to
  /// show, or null.
  Future<String?> linkIn(String code) async {
    try {
      final c = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
      if (c.length != 8) throw const OnlineError('Codes are 8 letters and numbers.');
      await become('/v1/link/claim', {'code': c});
      return null;
    } on OnlineError catch (e) {
      return e.message;
    } on Object {
      return OnlineError.unreachable;
    }
  }

  /// This device joins another player's: the referee's [path] ([body] says
  /// which) answers with the token to sign in as them, and their account
  /// comes down. This device's own is left behind.
  Future<void> become(String path, Map<String, Object?> body) async {
    await party.signedIn();
    final key = randomKey();
    final r = await party.backend.call(path, {
      ...body,
      'installId': _ids.installId,
      'restoreKey': key,
      'label': label,
      'platform': platform,
    });
    // Out of the old player's party first, while still them.
    if (party.partyId case final id?) {
      try {
        await party.backend.call('/v1/parties/$id/leave');
      } on Object {
        // Its clocks see to it.
      }
    }
    party.switching = true;
    try {
      await _becomeWith(r, key);
    } finally {
      party.switching = false;
    }
  }

  Future<void> _becomeWith(Map<String, Object?> r, String key) async {
    await identity.become('${r['token']}', key: key);
    if (r['moved'] == true) {
      // A 1.7 phone moving here: its account came with the code.
      final data = jsonDecode('${r['data']}');
      account.moveIn(data is Map ? data.cast<String, Object?>() : null);
    } else {
      Map<String, Object?>? data;
      try {
        final p = await party.backend.call('/v1/profile/get');
        final d = p['data'] is String ? jsonDecode(p['data']! as String) : null;
        data = d is Map ? d.cast<String, Object?>() : null;
      } on Object {
        // It arrives with the profile's listener.
      }
      account.linkedIn(data);
    }
    await _restart();
  }

  /// Your devices, this one marked, latest seen first.
  Future<List<LinkedDevice>> devices() async {
    await party.signedIn();
    final r = await party.backend.call('/v1/devices', {'installId': _ids.installId});
    return LinkedDevice.list(r['devices']);
  }

  /// Takes device [id] off your player (it starts afresh there). Returns
  /// the devices left.
  Future<List<LinkedDevice>> removeDevice(String id) async {
    await party.signedIn();
    final r = await party.backend.call('/v1/devices/remove', {'id': id, 'installId': _ids.installId});
    final left = LinkedDevice.list(r['devices']);
    // This device itself: start afresh now.
    if (id == _ids.installId) await _movedAway();
    return left;
  }

  /// This device was removed from its player (or the player moved to
  /// another phone): start afresh here.
  /// [deleted]: the player deleted their data, here ([quiet]: they know)
  /// or on another device: nothing of it stays on this one.
  Future<void> _movedAway({bool deleted = false, bool quiet = false}) async {
    await identity.startAfresh(forget: deleted);
    if (deleted) {
      account.wipe();
    } else {
      account.moveIn(null);
    }
    notice = quiet
        ? null
        : deleted
        ? 'Your data was deleted from another device, so this one starts afresh too.'
        : 'This device was removed from your player, so it starts afresh as a new one.';
    await _restart();
  }

  /// "Delete my data": the referee deletes everything it keeps about you
  /// (`POST /v1/me/delete`), then this device forgets too and starts
  /// afresh as a new player. Returns an error to show (nothing was
  /// deleted), or null.
  Future<String?> deleteMe() async {
    try {
      await party.signedIn();
      await party.backend.call('/v1/me/delete');
    } on OnlineError catch (e) {
      return e.message;
    } on Object {
      return OnlineError.unreachable;
    }
    try {
      await _movedAway(deleted: true, quiet: true);
    } on Object catch (e) {
      // The server's side is done; this device's is too, whatever else.
      debugPrint('delete: starting afresh failed ($e)');
      account.wipe();
    }
    return null;
  }

  /// Your player's document went while the app was open (your data was
  /// deleted on another device): ask the referee now, not at the next
  /// heartbeat.
  void _watchGone(String uid) {
    var seen = false;
    _feeds.add(
      party.backend.watch('players/$uid').listen((d) {
        if (party.uid == uid) {
          Blocks.of(party)?.heard(d);
          friends.heard(d);
        }
        if (d != null) {
          seen = true;
        } else if (seen && party.uid == uid) {
          seen = false;
          unawaited(hello(force: true));
        }
      }, onError: _feedBroke),
    );
  }

  Future<void> _restart() async {
    // The table on screen was the last player's.
    if (Seats.table case final table?) Seats.closeTable(table);
    _lastSent = null;
    gamer.forget();
    friends
      ..list = const []
      ..code = null
      ..gifts = const []
      ..at = null
      ..loaded = false;
    await party.restart();
    await profile.restart();
    unawaited(mine.start().catchError((Object e) => debugPrint('devices: not following ($e)')));
    _changed();
    unawaited(hello(force: true));
    unawaited(friends.refresh());
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _beat?.cancel();
    _soon?.cancel();
    _retry?.cancel();
    _unlisten();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    Away.notifier.removeListener(_awayChanged);
    Absent.notifier.removeListener(_awayChanged);
    Doing.notifier.removeListener(_later);
    party.removeListener(_partyChanged);
    account.removeListener(_accountChanged);
    friends.dispose();
    profile.dispose();
    gamer.dispose();
    mine.dispose();
    if (IdleWatch.elsewhere == _sharedHere) IdleWatch.elsewhere = null;
    unawaited(_received.close());
    unawaited(_opened.close());
    super.dispose();
  }
}

/// One of your devices (Settings > Your devices).
class LinkedDevice {
  const LinkedDevice({
    required this.id,
    required this.label,
    required this.platform,
    required this.seen,
    this.you = false,
    this.away = false,
  });

  final String id;
  final String label;
  final String platform;

  /// Last heard from (null: not yet).
  final DateTime? seen;

  /// This device.
  final bool you;
  final bool away;

  static List<LinkedDevice> list(Object? devices) => [
    for (final d in (devices is List ? devices : const []))
      if (d is Map && d['id'] is String)
        LinkedDevice(
          id: d['id'] as String,
          label: d['label'] is String ? d['label'] as String : 'Device',
          platform: d['platform'] is String ? d['platform'] as String : 'android',
          seen: d['seen'] is int && (d['seen'] as int) > 0
              ? DateTime.fromMillisecondsSinceEpoch(d['seen'] as int)
              : null,
          you: d['you'] == true,
          away: d['away'] == true,
        ),
  ];
}
