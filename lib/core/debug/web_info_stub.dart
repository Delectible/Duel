/// Not in a browser: nothing to say.
abstract final class WebInfo {
  static String? get userAgent => null;
  static bool? get isolated => null;
  static String? get address => null;
  static void reload() {}
  static String? get notifications => null;
  static bool get framed => false;
  static void pageColour(int rgb) {}
  static bool get fasterOffered => false;
  static bool get fasterOn => false;
  static bool get fasterRests => false;
  static void setFaster(bool on) {}
  static String? get fasterSays => null;
  static bool get standalone => false;
  static bool get apple => false;
}
