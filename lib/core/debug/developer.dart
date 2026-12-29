import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings' Developer section (Debug, Performance), unlocked on this
/// device by holding About ([DeveloperDoor]), for good: it isn't the
/// player's, so it follows nobody to another device, and only clearing the
/// app's data locks it again.
abstract final class Developer {
  static final unlocked = ValueNotifier(false);

  /// Debug: what the store's Gameplay items ask for counts as done (this
  /// run of the app only; pips still count).
  static final grantAll = ValueNotifier(false);

  static const _device = MethodChannel('duel/device');
  static const _key = 'duel.developer';

  /// Android keeps it in a file of its own (MainActivity), which its
  /// backups leave out: a new phone starts locked.
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> load() async {
    try {
      final on = _android
          ? await _device.invokeMethod<bool>('developer')
          : (await SharedPreferences.getInstance()).getBool(_key);
      if (on ?? false) unlocked.value = true;
    } on Object catch (e) {
      debugPrint('Developer: not read ($e)');
    }
  }

  static Future<void> unlock() async {
    unlocked.value = true;
    try {
      _android
          ? await _device.invokeMethod<void>('unlockDeveloper')
          : await (await SharedPreferences.getInstance()).setBool(_key, true);
    } on Object catch (e) {
      // Still unlocked for this run.
      debugPrint('Developer: not kept ($e)');
    }
  }
}
