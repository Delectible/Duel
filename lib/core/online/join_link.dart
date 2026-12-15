import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../web/web_page.dart';

/// One link to join a party: https://duel.darkroomcamera.app/j/CODE. In a
/// browser it opens Duel there; on an Android phone with Duel it opens the
/// app (App Links: AndroidManifest.xml + web/.well-known/assetlinks.json).
/// The code waits in [pending] until someone ([JoinLinkWatcher], after the
/// welcome screen) takes it.
abstract final class JoinLink {
  static const site = 'https://duel.darkroomcamera.app';

  static String url(String code) => '$site/j/$code';

  /// What Share sends.
  static String message(String code) => 'Play Duel with me! Tap to join my party: ${url(code)}  (code $code)';

  /// The party code in [link] (`/j/CODE`, or the whole address), or null.
  static String? codeIn(String? link) {
    if (link == null) return null;
    final uri = Uri.tryParse(link.trim());
    if (uri == null) return null;
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length != 2 || parts[0] != 'j') return null;
    final code = parts[1].toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    return code.length == 6 ? code : null;
  }

  /// A link's code, not yet acted on.
  static final pending = ValueNotifier<String?>(null);

  /// What the app was opened with (a phone's link, the browser's address).
  static void fromLaunch() {
    pending.value ??=
        codeIn(WidgetsBinding.instance.platformDispatcher.defaultRouteName) ??
        (kIsWeb ? codeIn(WebPage.path) : null);
  }

  /// [route] came in while the app was open (Android): true if it was a
  /// join link (now [pending]).
  static bool arrived(String route) {
    final code = codeIn(route);
    if (code == null) return false;
    pending.value = code;
    return true;
  }

  /// Taken: in a browser the address goes back to the site's own, so a
  /// reload doesn't join again.
  static String? take() {
    final code = pending.value;
    pending.value = null;
    if (code != null && kIsWeb) WebPage.showPath('/');
    return code;
  }
}
