/// The gamer service on this device: Google Play Games on Android, Game
/// Center on an iPhone. ([PluginHub] is the real one; the browser has
/// none.)
abstract interface class GamesHub {
  /// `play` or `gc`, as the referee knows it.
  String get service;

  /// "Play Games" / "Game Center".
  String get name;

  /// Set up, and on this kind of device.
  bool get ready;

  /// Asking who's signed in ([current]) shows nothing on screen (Play
  /// Games signs in by itself as the app starts; Game Center's first ask
  /// can put up its own sign-in).
  bool get quiet;

  /// It can say who your friends are.
  bool get hasFriends;

  /// Who's signed in there (their id), without asking them; null: nobody.
  Future<String?> current();

  /// The same, asking them to sign in if need be; null: they didn't.
  Future<String?> signIn();

  /// Something the referee can check with Google or Apple to know who this
  /// is; null when it can't be had.
  Future<Map<String, Object?>?> proof();

  /// Asks to see the friends list there (once: it's remembered); false:
  /// not allowed.
  Future<bool> allowFriends();

  /// Unlocks an achievement ([StoreAchievement.id]); false: not taken
  /// (tried again next time).
  Future<bool> unlock(String id);

  /// Opens the service's own achievements page.
  Future<void> showAchievements();
}

/// The browser, tests, or nothing set up.
class NoHub implements GamesHub {
  const NoHub();

  @override
  String get service => 'none';
  @override
  String get name => '';
  @override
  bool get ready => false;
  @override
  bool get quiet => false;
  @override
  bool get hasFriends => false;
  @override
  Future<String?> current() async => null;
  @override
  Future<String?> signIn() async => null;
  @override
  Future<Map<String, Object?>?> proof() async => null;
  @override
  Future<bool> allowFriends() async => false;
  @override
  Future<bool> unlock(String id) async => false;
  @override
  Future<void> showAchievements() async {}
}
