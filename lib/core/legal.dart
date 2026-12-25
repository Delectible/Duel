import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where Duel's paperwork lives and how to reach a person, in one place:
/// the app's links (welcome, Settings > About), the store pages and the
/// update prompts all read these. The pages themselves are plain files
/// under `web/` (terms, privacy, delete, support), served by the site
/// before the app; their words are `docs/TERMS.md` and `docs/PRIVACY.md`.
///
/// **OWNER: fill in the three marked values before release.** Nothing
/// here is invented: an unfilled one hides its button or falls back to the
/// web page, never to a made-up address.
abstract final class Legal {
  /// OWNER TODO: the one address for support, privacy and deletion
  /// requests. Empty until there is one: nothing shows a placeholder
  /// ("Contact support" opens the support page, which points at the
  /// store page's developer contact). When filling it in, name it too in
  /// `web/support`, `web/delete`, `docs/TERMS.md` and `docs/PRIVACY.md`
  /// (each has an `OWNER:` comment where).
  static const supportEmail = '';

  /// OWNER TODO: Duel's numeric App Store id (App Store Connect > App
  /// Information > Apple ID), e.g. '1234567890'. Empty until the record
  /// exists: iPhones then open TestFlight if [testFlight], else nothing.
  static const appStoreId = '';

  /// The Play Store package (never changes).
  static const playPackage = 'com.dingo.duel';

  /// Duel is public on Google Play. Until it is, Play shows its page to
  /// testers only ("not found" to everyone else), so the browser doesn't
  /// send people there. OWNER: true at the public release (with the button
  /// in `web/about/index.html`).
  static bool playPublic = false;

  /// Where someone without the app gets it: until it's public, the page
  /// testers join on.
  static String get playUrl => playPublic
      ? 'https://play.google.com/store/apps/details?id=$playPackage'
      : 'https://play.google.com/apps/testing/$playPackage';

  /// The site the invite links and these pages hang off (the same as
  /// `JoinLink.site`).
  static const site = 'https://duel.dingodigital.app';

  static const termsUrl = '$site/terms';
  static const privacyUrl = '$site/privacy';
  static const deleteUrl = '$site/delete';
  static const supportUrl = '$site/support';

  /// While the App Store page doesn't exist, iPhones update through
  /// TestFlight. Turn off for the public release (then [appStoreId] must
  /// be filled).
  static const testFlight = true;

  /// The first-run question "Are you 18 or over?" (off: straight to the
  /// name screen; the Terms line stays there).
  static bool askAge = true;

  /// Someone who answered "under 18" may say it was a slip and be asked
  /// again (off: the answer stands on this device).
  static bool ageRetry = true;

  /// Bump when the Terms change in a way people must see again.
  static const termsVersion = '1';

  static bool get hasSupportEmail => supportEmail.contains('@');

  /// The store page for this device (null: none to open, e.g. the browser,
  /// or an iPhone with no App Store id and [testFlight] off).
  static Uri? get storeUrl {
    if (kIsWeb) return null;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      if (appStoreId.isNotEmpty) return Uri.parse('https://apps.apple.com/app/id$appStoreId');
      return testFlight ? Uri.parse('itms-beta://') : null;
    }
    return Uri.parse('https://play.google.com/store/apps/details?id=$playPackage');
  }

  /// The page to leave a rating on (the App Store's review sheet where it
  /// has one).
  static Uri? get rateUrl {
    if (kIsWeb) return null;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return appStoreId.isEmpty
          ? null
          : Uri.parse('https://apps.apple.com/app/id$appStoreId?action=write-review');
    }
    return Uri.parse('https://play.google.com/store/apps/details?id=$playPackage');
  }

  /// Opens [url] outside the app (tests swap [launcher]). Never throws.
  static Future<bool> open(String url) async {
    try {
      return await launcher(Uri.parse(url));
    } on Object {
      return false;
    }
  }

  /// Writing to support: mail when there's an address, else the support
  /// page (which says how).
  static Future<bool> contact() =>
      open(hasSupportEmail ? 'mailto:$supportEmail?subject=Duel%20support' : supportUrl);

  @visibleForTesting
  static Future<bool> Function(Uri url) launcher = _launch;

  static Future<bool> _launch(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);
}
