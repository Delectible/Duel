/// Not in a browser: nothing to do.
abstract final class WebSfx {
  static Future<void> load(Iterable<String> files) async {}

  static bool get unlocked => false;

  static void unlock() {}

  static void play(String file, double volume) {}
}
