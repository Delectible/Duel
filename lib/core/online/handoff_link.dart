import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../web/web_page.dart';
import 'join_link.dart';

/// One link to carry on as the same player on another device:
/// https://duel.dingodigital.app/l/CODE, where CODE is a link code (8
/// characters, one use, ten minutes: `Social.linkOut`, the referee's
/// `links/{CODE}`). The browser makes one for "Continue in the app"; a
/// phone with Duel opens it in the app (App Links, like [JoinLink]), which
/// then plays as the browser's player, in its party. In a browser it links
/// that browser. The code waits in [pending] until `HandoffWatcher` takes
/// it (before the welcome screen: nothing to type first).
abstract final class HandoffLink {
  static String url(String code) => '${JoinLink.site}/l/$code';

  static const _play = 'https://play.google.com/store/apps/details?id=com.dingo.duel';

  /// The same link for a button in an Android browser: opens Duel with
  /// it, or Google Play if Duel isn't there yet. (A plain link to our own
  /// site stays in the browser: Chrome doesn't hand those to an app.) It
  /// names the first address: the app's 1.14.2 and older know no other,
  /// and nobody sees it.
  static String intent(String code) =>
      'intent://duel.darkroomcamera.app/l/$code#Intent;scheme=https;package=com.dingo.duel;'
      'S.browser_fallback_url=${Uri.encodeComponent(_play)};end';

  /// The link code in [link] (`/l/CODE`, or the whole address), or null.
  static String? codeIn(String? link) {
    if (link == null) return null;
    final uri = Uri.tryParse(link.trim());
    if (uri == null) return null;
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length != 2 || parts[0] != 'l') return null;
    final code = parts[1].toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    return code.length == 8 ? code : null;
  }

  /// What someone pasted or typed where a code goes: a handoff link's
  /// code, else the text itself (a bare code, cleaned by whoever sends it).
  static String codeFrom(String text) => codeIn(text) ?? text;

  /// A link's code, not yet acted on.
  static final pending = ValueNotifier<String?>(null);

  /// What the app was opened with (a phone's link, the browser's address).
  static void fromLaunch() {
    pending.value ??=
        codeIn(WidgetsBinding.instance.platformDispatcher.defaultRouteName) ??
        (kIsWeb ? codeIn(WebPage.path) : null);
  }

  /// [route] came in while the app was open: true if it was a handoff
  /// link (now [pending]).
  static bool arrived(String route) {
    final code = codeIn(route);
    if (code == null) return false;
    pending.value = code;
    return true;
  }

  /// Taken (the browser's address goes back to the site's own, so a
  /// reload doesn't try a used code).
  static String? take() {
    final code = pending.value;
    pending.value = null;
    if (code != null && kIsWeb) WebPage.showPath('/');
    return code;
  }
}
