import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../avatars/faces.dart';
import '../online/party.dart';
import '../online/social.dart';
import 'games_hub.dart';
import 'store_achievements.dart';

/// What this device remembers about its gamer service.
abstract interface class GamerMemory {
  /// Whose Play Games (or Game Center) backs up the player here: their id
  /// there, kept on this device only. Null: nobody's.
  String? get who;
  set who(String? v);

  /// Achievements [who] has been given.
  Set<String> get sent;
  set sent(Set<String> v);
}

class PrefsGamerMemory implements GamerMemory {
  PrefsGamerMemory(this._prefs);

  final SharedPreferences _prefs;

  @override
  String? get who => _prefs.getString('duel.games.who');
  @override
  set who(String? v) => v == null ? _prefs.remove('duel.games.who') : _prefs.setString('duel.games.who', v);

  @override
  Set<String> get sent => {...?_prefs.getStringList('duel.games.sent')};
  @override
  set sent(Set<String> v) => _prefs.setStringList('duel.games.sent', [...v]);
}

class LocalGamerMemory implements GamerMemory {
  @override
  String? who;
  @override
  Set<String> sent = {};
}

/// The player someone has backed up, as the referee describes it, with the
/// [ticket] to have it back (or put this device's in its place).
@immutable
class BackedUp {
  const BackedUp({
    required this.ticket,
    required this.who,
    required this.name,
    this.avatar = const Avatar(),
    this.pips,
    this.friends = 0,
    this.mine = false,
  });

  final String ticket;

  /// Their id in Play Games or Game Center.
  final String who;
  final String name;
  final Avatar avatar;
  final int? pips;
  final int friends;

  /// The player this device is already.
  final bool mine;

  Persona get persona => Persona(name: name, look: Look.headband, avatar: avatar);
}

/// How [GamerLink.turnOn] went: done, an [error] to show, or [other]: this
/// person already has another player backed up, and has to pick one.
typedef TurnedOn = ({String? error, BackedUp? other});

/// Your player and Play Games (or Game Center): backing it up, having it
/// back on a new phone, achievements, and friends who play there too.
/// [Social] makes one ([Social.gamer]).
///
/// Whether it's on is the referee's to say (`players/{uid}.games`, which
/// [MyDevices] follows). Achievements only go to the person who backed up
/// this player on this device ([GamerMemory.who]).
class GamerLink extends ChangeNotifier {
  GamerLink(this.social, this.hub, this.memory, {this.settle = const Duration(seconds: 3)}) {
    social.mine.addListener(_heard);
    social.account.addListener(_later);
  }

  final Social social;
  final GamesHub hub;
  final GamerMemory memory;

  /// Achievements go once things settle for this long.
  final Duration settle;

  PartyService get _party => social.party;

  /// This device has the service.
  bool get available => hub.ready;
  String get name => hub.name;

  /// This player is backed up with it.
  bool get on => _on ?? social.mine.backedUpWith(hub.service);

  /// What this device just did, until the player's document says so.
  bool? _on;

  /// Something's on its way.
  var busy = false;

  /// On a device that hasn't been set up: the player waiting to be had
  /// back ("Welcome back, Luca?").
  BackedUp? waiting;

  var _lookedQuietly = false, _disposed = false;

  void _heard() {
    if (_on != null && _on == social.mine.backedUpWith(hub.service)) _on = null;
    _changed();
    _later();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // --- Backing up ----------------------------------------------------------

  /// Backs up this player with whoever is signed in there (asking them to
  /// sign in).
  Future<TurnedOn> turnOn() async {
    BackedUp? other;
    final error = await _run(() async {
      final seen = await _look(ask: true);
      if (seen.player case final p? when !p.mine) {
        other = p;
        return;
      }
      await _keep(seen.ticket, seen.who);
    });
    return (error: error, other: other);
  }

  /// This device's player is the one to keep: it's backed up in place of
  /// [other].
  Future<String?> keepThis(BackedUp other) => _run(() => _keep(other.ticket, other.who));

  /// Becomes [them]; whatever this device was is left behind. Returns an
  /// error to show, or null.
  Future<String?> takeBack(BackedUp them) => _run(() async {
    await social.become('/v1/games/claim', {'ticket': them.ticket});
    memory
      ..who = them.who
      ..sent = {};
    _on = true;
    waiting = null;
    _later();
  });

  /// Stops backing up this player, on every device.
  Future<String?> turnOff() => _run(() async {
    await _party.signedIn();
    await _party.backend.call('/v1/games/off');
    forget();
    _on = false;
  });

  /// This device is someone else now (or someone new).
  void forget() {
    memory
      ..who = null
      ..sent = {};
    _on = null;
    waiting = null;
  }

  Future<void> _keep(String ticket, String who) async {
    // The referee must know this player, and have the account to give back.
    await social.hello(force: true);
    await social.profile.save();
    await _party.backend.call('/v1/games/keep', {'ticket': ticket});
    if (memory.who != who) {
      memory
        ..who = who
        ..sent = {};
    }
    _on = true;
    _later();
  }

  /// On a new device: is there a player to have back? Without a sound
  /// unless [ask]ed for. Returns what to say when there's none (asked
  /// only).
  Future<String?> lookForPlayer({bool ask = false}) async {
    if (!hub.ready || busy || waiting != null) return null;
    if (!ask && (_lookedQuietly || !hub.quiet)) return null;
    _lookedQuietly = true;
    final error = await _run(() async {
      final who = ask ? null : await hub.current();
      if (!ask && who == null) return;
      final seen = await _look(ask: ask);
      if (seen.player case final p? when !p.mine) waiting = p;
    });
    if (!ask) return null;
    return error ?? (waiting == null ? 'No Duel player is backed up in $name yet.' : null);
  }

  Future<({String ticket, String who, BackedUp? player})> _look({bool ask = false}) async {
    final who = await (ask ? hub.signIn() : hub.current());
    final proof = who == null ? null : await hub.proof();
    if (who == null || proof == null) {
      throw OnlineError("$name didn't sign you in. Open it once to check, then try again.");
    }
    await _party.signedIn();
    final r = await _party.backend.call('/v1/games/look', {'proof': proof});
    final ticket = '${r['ticket']}';
    final p = r['player'];
    final face = p is Map ? p['face'] : null;
    return (
      ticket: ticket,
      who: who,
      player: p is! Map
          ? null
          : BackedUp(
              ticket: ticket,
              who: who,
              name: '${p['name']}',
              avatar: face is Map && face.isNotEmpty
                  ? Avatar.fromJson(face.cast<String, dynamic>())
                  : const Avatar(),
              pips: p['pips'] as int?,
              friends: p['friends'] as int? ?? 0,
              mine: p['mine'] == true,
            ),
    );
  }

  // --- Achievements ----------------------------------------------------------

  Timer? _soon;
  var _sending = false;

  void _later() {
    if (_disposed || !hub.ready || memory.who == null || _soon != null) return;
    _soon = Timer(settle, () {
      _soon = null;
      unawaited(sendAchievements());
    });
  }

  /// Gives whoever backed up this player here the achievements it has
  /// earned (earlier ones too, the first time).
  Future<void> sendAchievements() async {
    if (_sending || _disposed || !hub.ready || !on || memory.who == null) return;
    final sent = memory.sent;
    final due = [
      for (final a in StoreAchievement.all)
        if (!sent.contains(a.id) && a.earned(social.account)) a.id,
    ];
    if (due.isEmpty) return;
    _sending = true;
    try {
      // (Someone else signed in there meanwhile: not theirs.)
      final who = await hub.current();
      if (who == null || who != memory.who) return;
      for (final id in due) {
        if (_disposed || memory.who != who) return;
        if (await hub.unlock(id)) memory.sent = {...memory.sent, id};
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> showAchievements() async {
    await sendAchievements();
    await hub.showAchievements();
  }

  // --- Friends ---------------------------------------------------------------

  /// Your friends there who play Duel (backed up too, so Duel knows them)
  /// and aren't your friends here yet, with the ticket to add them.
  Future<({String? error, String ticket, List<BackedFriend> found})> findFriends() async {
    var ticket = '';
    var found = const <BackedFriend>[];
    final error = await _run(() async {
      if (await hub.signIn() == null) {
        throw OnlineError("$name didn't sign you in. Open it once to check, then try again.");
      }
      if (!await hub.allowFriends()) {
        throw OnlineError('$name needs your OK to share your friends list.');
      }
      final proof = await hub.proof();
      if (proof == null) throw const OnlineError(OnlineError.unreachable);
      await _party.signedIn();
      final r = await _party.backend.call('/v1/games/friends', {'proof': proof});
      ticket = '${r['ticket']}';
      found = [for (final f in (r['friends'] as List?) ?? const []) BackedFriend.fromJson(f as Map)];
    });
    return (error: error, ticket: ticket, found: found);
  }

  Future<String?> _run(Future<void> Function() f) async {
    if (busy) return 'One moment…';
    busy = true;
    _changed();
    try {
      await f();
      return null;
    } on OnlineError catch (e) {
      return e.message;
    } on Object catch (e) {
      debugPrint('$name: $e');
      return OnlineError.unreachable;
    } finally {
      busy = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _soon?.cancel();
    social.mine.removeListener(_heard);
    social.account.removeListener(_later);
    super.dispose();
  }
}

/// A friend from Play Games who plays Duel.
@immutable
class BackedFriend {
  const BackedFriend({required this.uid, required this.name, this.avatar = const Avatar()});

  final String uid;
  final String name;
  final Avatar avatar;

  Persona get persona => Persona(name: name, look: Look.headband, avatar: avatar);

  static BackedFriend fromJson(Map<Object?, Object?> j) {
    final face = j['face'];
    return BackedFriend(
      uid: '${j['uid']}',
      name: '${j['name'] ?? 'Player'}',
      avatar: face is Map && face.isNotEmpty ? Avatar.fromJson(face.cast<String, dynamic>()) : const Avatar(),
    );
  }
}
