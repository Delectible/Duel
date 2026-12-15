import 'package:web/web.dart' as web;

abstract final class WebPage {
  /// The address's path (`/j/CODE` for a join link).
  static String? get path => web.window.location.pathname;

  /// Shows [path] in the address bar (no reload, no new history entry).
  static void showPath(String path) {
    try {
      web.window.history.replaceState(null, '', path);
    } on Object {
      // Never mind.
    }
  }
}
