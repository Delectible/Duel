import 'package:flutter/foundation.dart';

abstract final class WebPage {
  static String? get path => null;

  static void showPath(String path) {}

  /// Off the web there are no tabs: never elsewhere.
  static final elsewhere = ValueNotifier<bool>(false);

  static void guardTabs() {}

  static void useHere() {}

  /// Off the web: never offered.
  static final installable = ValueNotifier<bool>(false);

  static void watchInstall() {}

  static Future<void> install() async {}
}
