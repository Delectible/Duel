import 'package:flutter/foundation.dart';

import '../avatars/faces.dart';
import 'party.dart';

/// A friend, as the referee last heard from their phone.
@immutable
class Friend {
  const Friend({
    required this.uid,
    required this.name,
    this.avatar = const Avatar(),
    this.online = false,
    this.seen,
    this.doing = 'home',
    this.game,
  });

  final String uid;
  final String name;
  final Avatar avatar;

  /// In the app right now.
  final bool online;

  /// When their phone last said hello.
  final DateTime? seen;

  /// What they're doing (see `DoingNow`): home, party, match, cash, bj,
  /// bot, menu; [game] for a game.
  final String doing;
  final String? game;

  Persona get persona => Persona(name: name, look: Look.headband, avatar: avatar);

  static Friend fromJson(Map<Object?, Object?> j) {
    final face = j['face'];
    final doing = (j['doing'] as Map?) ?? const {};
    final seen = j['seen'];
    return Friend(
      uid: '${j['uid']}',
      name: '${j['name'] ?? 'Player'}',
      avatar: face is Map && face.isNotEmpty ? Avatar.fromJson(face.cast<String, dynamic>()) : const Avatar(),
      online: j['online'] == true,
      seen: seen is int ? DateTime.fromMillisecondsSinceEpoch(seen) : null,
      doing: '${doing['kind'] ?? 'home'}',
      game: doing['game'] as String?,
    );
  }
}

/// An invite to a friend's party that's still standing (five minutes).
@immutable
class PendingInvite {
  const PendingInvite({
    required this.uid,
    required this.from,
    required this.party,
    required this.code,
    required this.at,
    this.avatar = const Avatar(),
  });

  /// Who sent it.
  final String uid;
  final String from;
  final Avatar avatar;
  final String party;
  final String code;
  final DateTime at;

  /// How long an invite stands (as the referee's `inviteLife`).
  static const life = Duration(minutes: 5);

  Persona get persona => Persona(name: from, look: Look.headband, avatar: avatar);

  /// What a notification or banner carries, for `openInvite`.
  Map<String, String> get data => {
    'kind': 'invite',
    'code': code,
    'party': party,
    'from': from,
    'at': '${at.millisecondsSinceEpoch}',
  };

  static PendingInvite fromJson(Map<Object?, Object?> j) {
    final face = j['face'];
    final at = j['at'];
    return PendingInvite(
      uid: '${j['uid']}',
      from: '${j['from'] ?? 'A friend'}',
      avatar: face is Map && face.isNotEmpty ? Avatar.fromJson(face.cast<String, dynamic>()) : const Avatar(),
      party: '${j['party']}',
      code: '${j['code']}',
      at: DateTime.fromMillisecondsSinceEpoch(at is int ? at : 0),
    );
  }
}

/// Your friends: the list (with who's online), adding by code or from a
/// party, removing, and inviting a friend into your party. All through the
/// referee (nobody reads anyone else's documents).
class FriendsService extends ChangeNotifier {
  FriendsService(this.party, {this.onFriendAdded});

  final PartyService party;

  /// A friend was added here (the first one is a good moment to ask about
  /// notifications).
  final VoidCallback? onFriendAdded;

  List<Friend> list = const [];

  /// Invites to friends' parties still standing, newest first (not the
  /// party you're in).
  List<PendingInvite> get invites => [
    for (final i in _invites)
      if (i.party != party.partyId && DateTime.now().difference(i.at) < PendingInvite.life) i,
  ];
  var _invites = const <PendingInvite>[];

  /// The last [invite] only reminded them (they'd been asked into this
  /// party already: no second notification).
  var reminded = false;

  /// The list has been fetched at least once.
  var loaded = false;

  /// Your own friend code.
  String? code;

  /// People added since the last fetch (so their tiles show it at once).
  final _added = <String>{};

  var busy = false;

  bool isFriend(String uid) => _added.contains(uid) || list.any((f) => f.uid == uid);

  Doc get _me => {
    'name': party.account.name == 'You' ? 'Player' : party.account.name,
    'avatar': party.account.avatar.toJson(),
  };

  /// Fetches the list. Returns an error to show, or null.
  Future<String?> refresh() => _run(() async {
    await party.signedIn();
    final r = await party.backend.call('/v1/friends');
    list = [for (final f in (r['friends'] as List?) ?? const []) Friend.fromJson(f as Map)];
    code = r['code'] as String? ?? code;
    _invites = [for (final i in (r['invites'] as List?) ?? const []) PendingInvite.fromJson(i as Map)];
    loaded = true;
    _added.removeWhere((uid) => list.any((f) => f.uid == uid));
  }, quiet: true);

  /// Adds whoever has friend [code].
  Future<String?> addByCode(String code) => _run(() async {
    final c = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (c.length != 7) throw const OnlineError('Friend codes are 7 letters and numbers.');
    await party.signedIn();
    _took(await party.backend.call('/v1/friends/add', {'code': c}));
  });

  /// Adds [uid], someone in your party (or the game you just played, or a
  /// friend Play Games found: its [ticket]).
  Future<String?> addPlayer(String uid, {String? match, String? ticket}) => _run(() async {
    await party.signedIn();
    _took(
      await party.backend.call('/v1/friends/add', {
        'uid': uid,
        'party': ?party.partyId,
        'match': ?match,
        'ticket': ?ticket,
      }),
    );
  });

  void _took(Doc r) {
    final f = r['friend'];
    if (f is Map) {
      final friend = Friend.fromJson(f);
      _added.add(friend.uid);
      list = [...list.where((x) => x.uid != friend.uid), friend];
    }
    onFriendAdded?.call();
  }

  Future<String?> remove(String uid) => _run(() async {
    await party.signedIn();
    await party.backend.call('/v1/friends/remove', {'uid': uid});
    _added.remove(uid);
    list = list.where((f) => f.uid != uid).toList();
  });

  /// Invites friend [uid] into your party (one is made if you're not in
  /// one, picking games by [mode]): their phone gets a notification that
  /// brings them straight in. Counted on this phone, for quick invites.
  Future<String?> invite(String uid, {String? mode}) => _run(() async {
    await party.signedIn();
    final r = await party.backend.call('/v1/invite', {
      ..._me,
      'to': uid,
      'party': ?party.partyId,
      'mode': ?mode,
    });
    party.account.invitedFriend(uid);
    reminded = r['reminded'] == true;
    final p = r['party'];
    if (p is Map && p['id'] != party.partyId) party.followParty(p.cast<String, Object?>());
    onFriendAdded?.call();
  });

  Future<String?> _run(Future<void> Function() f, {bool quiet = false}) async {
    if (!quiet && !_disposed) {
      busy = true;
      notifyListeners();
    }
    try {
      await f();
      return null;
    } on OnlineError catch (e) {
      return e.message;
    } on Object {
      return OnlineError.unreachable;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  var _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
