import 'package:flutter/foundation.dart';
import 'package:games_services/games_services.dart' as gs;

import 'games_config.dart';
import 'games_hub.dart';

GamesHub makeHub() => switch (defaultTargetPlatform) {
  TargetPlatform.android when GamesConfig.playOn => PluginHub(apple: false),
  TargetPlatform.iOS when GamesConfig.gameCenterOn => PluginHub(apple: true),
  _ => const NoHub(),
};

/// Play Games or Game Center through the `games_services` plugin. Nothing
/// here throws: a service that's off, signed out or offline is a null or a
/// false.
class PluginHub implements GamesHub {
  PluginHub({required this.apple});

  final bool apple;

  static const _patience = Duration(seconds: 8);

  /// (A person answering Google's or Apple's own screen.)
  static const _asking = Duration(minutes: 3);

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

  Future<T?> _try<T>(String what, Future<T?> Function() f, [Duration patience = _patience]) async {
    try {
      return await f().timeout(patience);
    } on Object catch (e) {
      debugPrint('$name: $what failed ($e)');
      return null;
    }
  }

  /// (Game Center's id for this developer's apps is the one it signs.)
  String? _idOf(gs.PlayerData? p) => apple ? p?.teamPlayerID : p?.playerID;

  @override
  Future<String?> current() => _try('who', () async => _idOf(await gs.GameAuth.player.first));

  @override
  Future<String?> signIn() async {
    final now = await current();
    if (now != null) return now;
    await _try('sign-in', () => gs.GameAuth.signIn(ignoreImages: true), _asking);
    return current();
  }

  @override
  Future<Map<String, Object?>?> proof() => _try('proof', () async {
    if (!apple) {
      final code = await gs.GameAuth.getAuthCode(GamesConfig.playServerClientId);
      return code == null || code.isEmpty ? null : {'service': service, 'code': code};
    }
    final id = _idOf(await gs.GameAuth.player.first);
    final s = await gs.GameAuth.fetchIdentityVerificationSignature();
    if (id == null || s == null) return null;
    return {
      'service': service,
      'id': id,
      'url': s.publicKeyURL,
      'signature': s.signature,
      'salt': s.salt,
      'at': s.timestamp,
    };
  });

  @override
  Future<bool> allowFriends() async =>
      hasFriends && await _try('friends', () => gs.Friends.loadFriends(pageSize: 1), _asking) != null;

  @override
  Future<bool> unlock(String id) async {
    final play = GamesConfig.playAchievements[id];
    if (!apple && play == null) return false;
    return await _try(
          'achievement',
          () => gs.Achievements.unlock(
            achievement: gs.Achievement(androidID: play ?? '', iOSID: 'duel.$id'),
          ),
        ) !=
        null;
  }

  @override
  Future<void> showAchievements() => _try('achievements', gs.Achievements.showAchievements);
}
