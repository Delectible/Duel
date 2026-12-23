/// Not in a browser: nothing to say.
abstract final class WebInfo {
  static String? get userAgent => null;
  static bool? get isolated => null;
  static String? get address => null;
  static void reload() {}
  static String? get notifications => null;
  static bool get framed => false;
  static void pageColour(int rgb) {}
  static bool get standalone => false;
  static bool get apple => false;
}
