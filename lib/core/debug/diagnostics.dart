import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// The last lines the app printed and the last errors it hit, kept in
/// memory for the debug menu (and copied into a report). Nothing leaves
/// the device unless you copy it.
abstract final class Diagnostics {
  static const keep = 150;
  static final lines = ListQueue<String>();
  static var errors = 0;
  static var _on = false;

  /// Starts listening (main(), before runApp). Earlier handlers still run.
  static void start() {
    if (_on) return;
    _on = true;
    _frameLog();
    final print = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      add(message ?? '');
      print(message, wrapWidth: wrapWidth);
    };
    final flutter = FlutterError.onError;
    FlutterError.onError = (details) {
      error(details.exceptionAsString(), details.stack);
      flutter?.call(details);
    };
    final platform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (e, stack) {
      error('$e', stack);
      return platform?.call(e, stack) ?? false;
    };
  }

  static void add(String line) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    lines.addLast('${two(now.hour)}:${two(now.minute)}:${two(now.second)} $line');
    while (lines.length > keep) {
      lines.removeFirst();
    }
  }

  static void error(String message, StackTrace? stack) {
    errors++;
    final top = (stack?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(3).join(' | ');
    add('ERROR $message${top.isEmpty ? '' : ' @ $top'}');
  }

  /// This app's build: 'wasm' (WebAssembly), 'js' or 'native'.
  static String get engine =>
      kIsWeb ? (const bool.fromEnvironment('dart.tool.dart2wasm') ? 'wasm' : 'js') : 'native';

  /// The browser opened with `?perf`: every frame's build and raster time
  /// goes to the console (`PERF build,raster;…` in microseconds), for
  /// measuring smoothness from outside (Playwright, DevTools).
  static void _frameLog() {
    if (!kIsWeb || !Uri.base.queryParameters.containsKey('perf')) return;
    SchedulerBinding.instance.addTimingsCallback((timings) {
      // ignore: avoid_print
      print(
        'PERF ${timings.map((t) => '${t.buildDuration.inMicroseconds},${t.rasterDuration.inMicroseconds}').join(';')}',
      );
    });
  }
}
