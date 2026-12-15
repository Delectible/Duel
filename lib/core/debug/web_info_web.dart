import 'package:web/web.dart' as web;

/// What the browser says about itself (for the debug menu and bug
/// reports).
abstract final class WebInfo {
  static String? get userAgent => web.window.navigator.userAgent;

  /// Cross-origin isolated: the page got its own thread for drawing
  /// (`_headers` COOP / COEP); false means the slower path.
  static bool? get isolated => web.window.crossOriginIsolated;

  static String? get address => web.window.location.href;

  static void reload() => web.window.location.reload();
}
