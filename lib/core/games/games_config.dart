/// Google Play Games and Game Center, once Luca has switched them on
/// (docs/RELEASE.md, "Play Games and Game Center"). Until then everything
/// about them stays out of sight. None of these are secret.
///
/// The numbers for Android itself are in
/// `android/app/src/main/res/values/games.xml` (a test keeps them in step).
abstract final class GamesConfig {
  /// The Play Games project's number (Play Console > Play Games Services >
  /// Configuration).
  static const playAppId = '';

  /// The "Game server" credential's OAuth client id
  /// (`….apps.googleusercontent.com`).
  static const playServerClientId = '';

  static const playOn = playAppId != '' && playServerClientId != '';

  /// Play Games' own ids for the achievements ([StoreAchievement.id] ->
  /// `CgkI…`), from Play Console's "Get resources".
  static const playAchievements = <String, String>{};

  /// Game Center is on for the app in App Store Connect (then
  /// `ios/Runner/Runner.entitlements` needs its line too).
  static const gameCenterOn = false;
}
