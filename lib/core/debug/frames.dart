import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../online/doing.dart';
import 'diagnostics.dart';

/// What was going on when a frame was drawn.
enum Phase {
  /// The first moments after a screen opened or closed.
  opening,

  /// A list is moving.
  scrolling,

  /// Anything else (a deal, a button, a loop).
  other,
}

/// Frames on one screen in one [Phase]: how many, how many were late, and
/// which part was slow.
class FrameTally {
  int drawn = 0;

  /// The longest any part of a frame took.
  Duration get worst => [worstBuild, worstDraw, worstWait].reduce((a, b) => a > b ? a : b);

  /// Took longer than the screen gives a frame, by what took it: building
  /// (Duel's own work), drawing (the graphics), waiting (the phone was
  /// busy with something else when the frame should have begun).
  int late = 0, lateBuild = 0, lateDraw = 0, lateWait = 0;
  Duration worstBuild = Duration.zero, worstDraw = Duration.zero, worstWait = Duration.zero;

  /// Build and draw times in half milliseconds, up to 32 ms.
  final _build = List.filled(64, 0), _draw = List.filled(64, 0);

  void add(Duration build, Duration draw, Duration wait, Duration budget) {
    drawn++;
    if (build > worstBuild) worstBuild = build;
    if (draw > worstDraw) worstDraw = draw;
    if (wait > worstWait) worstWait = wait;
    _build[min(63, build.inMicroseconds ~/ 500)]++;
    _draw[min(63, draw.inMicroseconds ~/ 500)]++;
    if (!isLate(build, draw, wait, budget)) return;
    late++;
    if (build >= draw && build >= wait) {
      lateBuild++;
    } else if (draw >= wait) {
      lateDraw++;
    } else {
      lateWait++;
    }
  }

  static bool isLate(Duration build, Duration draw, Duration wait, Duration budget) =>
      build + wait > budget || draw > budget;

  /// The time [part] of frames in a hundred stay under.
  static double _under(List<int> buckets, int drawn, int part) {
    var seen = 0;
    for (final (i, n) in buckets.indexed) {
      seen += n;
      if (seen * 100 >= drawn * part) return (i + 1) / 2;
    }
    return 32;
  }

  @override
  String toString() {
    String ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(1);
    final why = [
      if (lateBuild > 0) 'build $lateBuild',
      if (lateDraw > 0) 'draw $lateDraw',
      if (lateWait > 0) 'waiting $lateWait',
    ].join(', ');
    return '$drawn frames, $late late${why.isEmpty ? '' : ' ($why)'}; '
        '95 in 100 under: build ${_under(_build, drawn, 95)} draw ${_under(_draw, drawn, 95)} ms; '
        'worst: build ${ms(worstBuild)} draw ${ms(worstDraw)} waiting ${ms(worstWait)} ms';
  }
}

/// How smooth this run has been, kept all along (the engine hands frame
/// times over about once a second while frames are drawn, so this costs
/// next to nothing): over the whole run, and screen by screen, told apart
/// by what was happening ([Phase]). A frame is late by the screen's own
/// rate: over 8.3 ms at 120 Hz. The debug report shows it all, and a frame
/// over [bad] gets a line in the log, so a stutter on a real phone or in a
/// real browser can be found afterwards. Nothing leaves the device unless
/// you copy it.
abstract final class Frames {
  /// Long enough to see: logged.
  static const bad = Duration(milliseconds: 50);

  static var drawn = 0, late = 0, over16 = 0, veryLate = 0;
  static var worstBuild = Duration.zero, worstDraw = Duration.zero, worstWait = Duration.zero;
  static final screens = <(String, Phase), FrameTally>{};
  static DateTime? _logged;
  static var _on = false;

  // --- The screen's rate -----------------------------------------------------------

  /// Tests: the rate, whatever the device says.
  @visibleForTesting
  static double? debugHz;

  /// The browser always says 60: there it's worked out from the shortest
  /// gaps between frames.
  static double _webHz = 60;
  static final _gaps = <int>[];
  static int? _lastStart;

  static double get hz {
    if (debugHz case final v?) return v;
    if (kIsWeb) return _webHz;
    final views = PlatformDispatcher.instance.views;
    final said = views.isEmpty ? 60.0 : views.first.display.refreshRate;
    return said < 30 ? 60 : said;
  }

  /// One frame's time at [hz].
  static Duration get budget => Duration(microseconds: (1000000 / hz).round());

  @visibleForTesting
  static double? rateFrom(List<int> gapsUs) {
    if (gapsUs.length < 60) return null;
    final sorted = [...gapsUs]..sort();
    // A quarter of the way up: past the odd pair of frames bunched up after
    // a hold-up, below the gaps where frames were missed.
    final measured = 1000000 / max(1, sorted[sorted.length ~/ 4]);
    const known = [60.0, 72.0, 75.0, 90.0, 120.0, 144.0, 165.0, 240.0];
    return known.reduce((a, b) => (a - measured).abs() <= (b - measured).abs() ? a : b);
  }

  // --- What's going on ----------------------------------------------------------------

  static const _openingFor = Duration(milliseconds: 450);
  static String _screen = 'start-up';
  static final _sinceScreen = Stopwatch()..start();
  static final _sinceScroll = Stopwatch();

  /// The frames begun lately and what was going on, by the engine's frame
  /// number (their times arrive up to a second later).
  static const _keep = 512;
  static final _numbers = List.filled(_keep, -1);
  static final _what = List<(String, Phase)>.filled(_keep, ('start-up', Phase.opening));

  static (String, Phase) get now => (
    _screen,
    _sinceScreen.elapsed < _openingFor
        ? Phase.opening
        : _sinceScroll.isRunning && _sinceScroll.elapsedMilliseconds < 150
        ? Phase.scrolling
        : Phase.other,
  );

  /// The screen on top is [name] from here on.
  static void onScreen(String name) {
    _screen = name;
    _sinceScreen.reset();
  }

  /// A list moved (heard at the top of the app).
  static bool scrolled(ScrollNotification n) {
    if (n is ScrollUpdateNotification) {
      _sinceScroll
        ..reset()
        ..start();
    }
    return false;
  }

  static void _began(Duration _) {
    final n = PlatformDispatcher.instance.frameData.frameNumber;
    if (n < 0) return;
    _numbers[n % _keep] = n;
    _what[n % _keep] = now;
  }

  static (String, Phase) _whatWas(int number) =>
      number >= 0 && _numbers[number % _keep] == number ? _what[number % _keep] : now;

  /// "home/scrolling" for frame [number] (the browser's `?perf` lines).
  static String placeOf(int number) {
    final (screen, phase) = _whatWas(number);
    return '$screen/${phase.name}';
  }

  static void start() {
    if (_on) return;
    _on = true;
    SchedulerBinding.instance
      ..addTimingsCallback(heard)
      ..addPersistentFrameCallback(_began);
    Doing.observer.onTop = _top;
  }

  /// A screen came to the top: its name once it's built.
  static void _top(Route<Object?>? route) {
    if (route == null) return;
    // (Until then it's a screen opening all the same: the frames counted so
    // far become its own, before their times come in.)
    const opening = 'a new screen';
    onScreen(opening);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _screen = nameOf(route);
      for (var i = 0; i < _keep; i++) {
        if (_what[i].$1 == opening) _what[i] = (_screen, _what[i].$2);
      }
    });
  }

  /// The menus' names, by their screens' types (main fills it in: a browser
  /// build strips class names).
  static final names = <Type, String>{};

  /// "home", "game spades", a menu's name ("store"), or the
  /// screen's own class ("StoreScreen").
  static String nameOf(Route<Object?> route) {
    final d = Doing.markOf(route);
    if (d != null && d.kind != 'menu') return d.game == null ? d.kind : '${d.kind} ${d.game}';
    if (route is ModalRoute<Object?> && route.isFirst) return 'home';
    String? found;
    var left = 30;
    void look(Element e) {
      if (found != null || left-- <= 0) return;
      if (names[e.widget.runtimeType] case final known?) {
        found = known;
        return;
      }
      final name = '${e.widget.runtimeType}';
      if (!name.startsWith('_') && (name.endsWith('Screen') || name.endsWith('Page'))) {
        found = name;
        return;
      }
      e.visitChildElements(look);
    }

    if (route is ModalRoute<Object?>) route.subtreeContext?.visitChildElements(look);
    return found ?? route.settings.name ?? 'a menu';
  }

  // --- Frame times --------------------------------------------------------------------

  /// A batch of frame times from the engine (tests call it directly).
  static void heard(List<FrameTiming> timings) {
    if (kIsWeb) _measureRate(timings);
    final each = budget;
    var batchBad = 0;
    var build = Duration.zero, draw = Duration.zero, wait = Duration.zero;
    var where = now;
    for (final t in timings) {
      final b = t.buildDuration, r = t.rasterDuration, w = t.vsyncOverhead;
      final what = _whatWas(t.frameNumber);
      drawn++;
      (screens[what] ??= FrameTally()).add(b, r, w, each);
      if (b > worstBuild) worstBuild = b;
      if (r > worstDraw) worstDraw = r;
      if (w > worstWait) worstWait = w;
      if (FrameTally.isLate(b, r, w, each)) late++;
      if (b.inMicroseconds > 16667 || r.inMicroseconds > 16667) over16++;
      if (b > bad || r > bad || w > bad) {
        veryLate++;
        batchBad++;
        if (b + r + w > build + draw + wait) (build, draw, wait, where) = (b, r, w, what);
      }
    }
    if (batchBad == 0) return;
    // At most a line every two seconds, however rough things get.
    final at = DateTime.now(), last = _logged;
    if (last != null && at.difference(last) < const Duration(seconds: 2)) return;
    _logged = at;
    // (Not worth a save of its own: writing the log is work too.)
    Diagnostics.add(
      'slow frame${batchBad > 1 ? 's ($batchBad)' : ''}: '
      'build ${build.inMilliseconds} ms, draw ${draw.inMilliseconds} ms'
      '${wait > budget ? ', waiting ${wait.inMilliseconds} ms' : ''} · ${where.$1}, ${where.$2.name}',
      save: false,
    );
  }

  static void _measureRate(List<FrameTiming> timings) {
    for (final t in timings) {
      final start = t.timestampInMicroseconds(FramePhase.vsyncStart);
      if (_lastStart case final last? when start > last && start - last < 100000) _gaps.add(start - last);
      _lastStart = start;
    }
    if (_gaps.length > 240) _gaps.removeRange(0, _gaps.length - 240);
    _webHz = rateFrom(_gaps) ?? _webHz;
  }

  // --- The report -----------------------------------------------------------------------

  /// One line for the whole run.
  static String get summary => drawn == 0
      ? 'none drawn yet'
      : '$drawn drawn at ${hz.round()} Hz, '
            '$late late (over ${(budget.inMicroseconds / 1000).toStringAsFixed(1)} ms), '
            '$over16 over 16 ms, $veryLate over ${bad.inMilliseconds} ms '
            '(worst: build ${worstBuild.inMilliseconds} ms, draw ${worstDraw.inMilliseconds} ms, '
            'waiting ${worstWait.inMilliseconds} ms)';

  /// Every screen and phase, the most late frames first.
  static List<((String, Phase), FrameTally)> get worstFirst =>
      [for (final e in screens.entries) (e.key, e.value)]
        ..sort((a, b) => b.$2.late != a.$2.late ? b.$2.late - a.$2.late : b.$2.drawn - a.$2.drawn);

  /// The same as lines of text (Copy report).
  static List<String> byScreen({int most = 25}) => [
    for (final ((screen, phase), tally) in worstFirst.take(most)) '$screen, ${phase.name}: $tally',
  ];

  /// Starts counting again (the debug menu: before trying something).
  static void reset() {
    drawn = late = over16 = veryLate = 0;
    worstBuild = worstDraw = worstWait = Duration.zero;
    screens.clear();
    _logged = null;
  }
}
