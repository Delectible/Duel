import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../web/web_page.dart';

/// Where the log lives between runs (tests: a map).
abstract class LogStore {
  Future<List<String>> load();
  Future<void> save(List<String> lines);
}

/// The log in the app's preferences (the browser: local storage), apart
/// from the account's own keys.
class PrefsLogStore implements LogStore {
  static const key = 'diagnostics.log';

  @override
  Future<List<String>> load() async => (await SharedPreferences.getInstance()).getStringList(key) ?? const [];

  @override
  Future<void> save(List<String> lines) async =>
      (await SharedPreferences.getInstance()).setStringList(key, lines);
}

/// The last lines the app printed and the last errors it hit, for the
/// debug menu (and copied into a report). Kept over restarts and crashes
/// ([restore]): each run starts with a "started" line, and errors are
/// saved at once. Nothing leaves the device unless you copy it.
abstract final class Diagnostics {
  static const keep = 1500;
  static final lines = ListQueue<String>();
  static var errors = 0;
  static var _on = false;
  static LogStore? _store;
  static Timer? _saving;

  /// Loads the earlier runs' lines in front of this run's, and saves from
  /// now on ([store]: tests). [started] marks where this run begins.
  static Future<void> restore({LogStore? store, String started = ''}) async {
    final s = store ?? PrefsLogStore();
    List<String> before;
    try {
      before = await s.load();
    } on Object {
      before = const [];
    }
    final now = lines.toList();
    lines
      ..clear()
      ..addAll(before);
    final d = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    lines.add('—— ${d.year}-${two(d.month)}-${two(d.day)} ${_time(d)} started $started ——');
    lines.addAll(now);
    while (lines.length > keep) {
      lines.removeFirst();
    }
    _store = s;
    flush();
  }

  /// Saves now (errors, going to the background).
  static void flush() {
    _saving?.cancel();
    _saving = null;
    final s = _store;
    // An older browser tab mustn't write over the newest one's log.
    if (s == null || WebPage.elsewhere.value) return;
    unawaited(s.save(lines.toList()).catchError((Object _) {}));
  }

  /// Forgets every line, saved ones too.
  static void clear() {
    lines.clear();
    errors = 0;
    flush();
  }

  static String _time(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  /// Starts listening (main(), before runApp). Earlier handlers still run.
  static void start() {
    if (_on) return;
    _on = true;
    _frameLog();
    Frames.start();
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
    lines.addLast('${_time(DateTime.now())} $line');
    while (lines.length > keep) {
      lines.removeFirst();
    }
    // Saved a few seconds later, a batch at a time.
    if (_store != null) _saving ??= Timer(const Duration(seconds: 3), flush);
  }

  /// Told of every error (the error beacon: `Oops`).
  static void Function(String message, StackTrace? stack)? onError;

  static void error(String message, StackTrace? stack) {
    errors++;
    onError?.call(message, stack);
    final top = (stack?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(3).join(' | ');
    add('ERROR $message${top.isEmpty ? '' : ' @ $top'}');
    flush();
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

/// How smooth this run has been, kept all along (the engine hands frame
/// times over about once a second while frames are drawn, so this costs
/// next to nothing): how many frames, how many were late, the worst. The
/// debug report shows it, and a frame over [bad] gets a line in the log
/// (with the "screen:" lines round it saying where), so a stutter on a
/// real phone can be found afterwards.
abstract final class Frames {
  /// A frame at 60 a second has this long.
  static const budget = Duration(microseconds: 16667);

  /// Long enough to see: logged.
  static const bad = Duration(milliseconds: 50);

  static var drawn = 0, late = 0, veryLate = 0;
  static var worstBuild = Duration.zero, worstDraw = Duration.zero;
  static DateTime? _logged;
  static var _on = false;

  static void start() {
    if (_on) return;
    _on = true;
    SchedulerBinding.instance.addTimingsCallback(heard);
  }

  /// A batch of frame times from the engine (tests call it directly).
  static void heard(List<FrameTiming> timings) {
    var batchBad = 0;
    var build = Duration.zero, draw = Duration.zero;
    for (final t in timings) {
      drawn++;
      final b = t.buildDuration, r = t.rasterDuration;
      if (b > worstBuild) worstBuild = b;
      if (r > worstDraw) worstDraw = r;
      if (b > budget || r > budget) late++;
      if (b > bad || r > bad) {
        veryLate++;
        batchBad++;
        if (b + r > build + draw) (build, draw) = (b, r);
      }
    }
    if (batchBad == 0) return;
    // At most a line every two seconds, however rough things get.
    final now = DateTime.now(), last = _logged;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) return;
    _logged = now;
    Diagnostics.add(
      'slow frame${batchBad > 1 ? 's ($batchBad)' : ''}: '
      'build ${build.inMilliseconds} ms, draw ${draw.inMilliseconds} ms',
    );
  }

  /// One line for the report.
  static String get summary => drawn == 0
      ? 'none drawn yet'
      : '$drawn drawn, $late over ${budget.inMilliseconds} ms, $veryLate over ${bad.inMilliseconds} ms '
            '(worst: build ${worstBuild.inMilliseconds} ms, draw ${worstDraw.inMilliseconds} ms)';

  @visibleForTesting
  static void reset() {
    drawn = late = veryLate = 0;
    worstBuild = worstDraw = Duration.zero;
    _logged = null;
  }
}
