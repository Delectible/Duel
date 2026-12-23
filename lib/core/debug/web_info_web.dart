import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// What the browser says about itself (for the debug menu, bug reports and
/// web push).
abstract final class WebInfo {
  static String? get userAgent => web.window.navigator.userAgent;

  /// Cross-origin isolated: the page got its own thread for drawing
  /// (`_headers` COOP / COEP); false means the slower path.
  static bool? get isolated => web.window.crossOriginIsolated;

  static String? get address => web.window.location.href;

  static void reload() => web.window.location.reload();

  /// Notifications here: 'granted', 'denied' or 'default' (not asked yet);
  /// null where the browser has none (an iPhone's Safari outside a Home
  /// Screen app).
  static String? get notifications => globalContext.has('Notification') ? web.Notification.permission : null;

  /// Shown inside another page (dingodigital.app's installed app;
  /// web/moved.js says).
  static bool get framed => globalContext['duelFramed'].dartify() == true;

  /// The strips round the page (status bar, gesture bar) take [rgb]; in
  /// dingodigital.app's frame they're its, so it's told (web/moved.js).
  static void pageColour(int rgb) {
    if (rgb == _colour || !globalContext.has('duelColour')) return;
    _colour = rgb;
    globalContext.callMethod('duelColour'.toJS, '#${rgb.toRadixString(16).padLeft(6, '0')}'.toJS);
  }

  static int? _colour;

  /// Opened from the Home Screen (installed as an app).
  static bool get standalone {
    if (web.window.matchMedia('(display-mode: standalone)').matches) return true;
    final nav = web.window.navigator as JSObject;
    return nav.has('standalone') && nav['standalone'].dartify() == true;
  }

  /// An iPhone or iPad (iPads say they're Macs, but have touch).
  static bool get apple {
    final ua = web.window.navigator.userAgent;
    return ua.contains('iPhone') ||
        ua.contains('iPad') ||
        (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1);
  }
}
