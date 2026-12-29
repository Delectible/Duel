import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app_info.dart';
import '../startup/launch_curtain.dart';
import '../theme/split_page.dart';
import '../theme/toon.dart';
import 'diagnostics.dart';
import 'frames.dart';
import 'perf.dart';
import 'web_info.dart';

/// Developer > Performance: how smooth Duel is on this device. Where the
/// late frames were, screen by screen, and what made them late; the
/// smoothness test; the live graphs. Count from now, use the app, come
/// back and read it (or copy it).
class PerformanceScreen extends StatefulWidget {
  const PerformanceScreen({super.key});

  @override
  State<PerformanceScreen> createState() => _PerformanceScreenState();
}

class _PerformanceScreenState extends State<PerformanceScreen> {
  Map<String, Object?>? _display;
  var _asked = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      displayInfo().then((d) {
        if (mounted) setState(() => (_display = d, _asked = true));
      }),
    );
  }

  String get _screen {
    // (A browser doesn't say; Flutter always answers 60 there.)
    if (kIsWeb) return 'Frames come at ${Frames.hz.round()} Hz (measured).';
    final views = PlatformDispatcher.instance.views;
    final flutter = views.isEmpty ? null : views.first.display.refreshRate.round();
    final d = _display;
    if (d == null) return _asked ? 'Flutter sees ${flutter ?? '?'} Hz.' : 'Asking the phone…';
    String hz(Object? v) => v is num ? '${v.round()} Hz' : '?';
    final modes = ((d['modes'] as List?) ?? const []).map(hz).toSet().join(', ');
    return 'Running at ${hz(d['current'])} (offers $modes). '
        'Duel asked for ${hz(d['asked'])}. Flutter sees ${flutter ?? '?'} Hz.'
        '${d['powerSaver'] == true ? ' Battery saver is on: phones cap the screen at 60 Hz.' : ''}';
  }

  String get _report => [
    'Duel ${AppInfo.version} · ${Diagnostics.engine}',
    'Screen: $_screen',
    if (Startup.times.isNotEmpty) 'Start-up: ${Startup.times}',
    if (WebInfo.fasterSays case final says?) 'Faster frames: $says',
    'Frames: ${Frames.summary}',
    ...Frames.byScreen(),
  ].join('\n');

  void _copy() {
    unawaited(Clipboard.setData(ClipboardData(text: _report)));
    toonSnack(context, 'Copied', icon: Icons.copy_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final perf = Perf.instance;
    final rows = Frames.worstFirst;
    final onTime = Frames.drawn == 0 ? 100.0 : 100 * (Frames.drawn - Frames.late) / Frames.drawn;
    return Scaffold(
      body: SplitPage(
        left: [
          const PageHeader('Performance'),
          const SizedBox(height: Toon.gap20),
          SettingsGroup(
            title: 'This run',
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Frames.drawn == 0 ? 'Nothing counted yet' : '${onTime.toStringAsFixed(1)}% on time',
                      key: const Key('performance on time'),
                      style: Toon.text(24, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      Frames.drawn == 0
                          ? 'Use the app, then come back.'
                          : '${Frames.late} of ${Frames.drawn} frames came late, ${Frames.veryLate} of them '
                                'long enough to see (over 50 ms).',
                      style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ToonButton(
                          key: const Key('performance again'),
                          onPressed: () => setState(Frames.reset),
                          child: const Text('Count from now'),
                        ),
                        ToonButton(
                          key: const Key('performance copy'),
                          color: Toon.card,
                          onPressed: _copy,
                          child: const Text('Copy'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Screen',
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_screen, key: const Key('debug screen'), style: Toon.text(15)),
                    const SizedBox(height: 12),
                    const _SmoothnessTest(),
                  ],
                ),
              ),
              // (Off by itself on a phone where it can't work.)
              if (WebInfo.fasterOffered || WebInfo.fasterOn)
                SettingsRow.toggle(
                  switchKey: const Key('faster frames'),
                  icon: Icons.bolt_rounded,
                  tint: Toon.yellow,
                  label: 'Full speed',
                  note: WebInfo.fasterRests
                      ? 'Off for now: this phone couldn’t keep up. Turn it on to try again. Duel starts again.'
                      : 'The screen’s own rate, where Chrome holds websites to 60. Changing it starts Duel again.',
                  value: WebInfo.fasterOn && !WebInfo.fasterRests,
                  onChanged: (v) {
                    WebInfo.setFaster(v);
                    WebInfo.reload();
                  },
                ),
            ],
          ),
        ],
        right: [
          SettingsGroup(
            title: 'By screen, most late frames first',
            children: [
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Nothing counted yet.', style: Toon.text(14, color: Toon.muted)),
                ),
              for (final (place, tally) in rows.take(12)) _Row(place, tally),
            ],
          ),
          SettingsGroup(
            title: 'Live',
            children: [
              for (final (key, icon, label, note, value, set) in [
                (
                  'debug fps',
                  Icons.speed_rounded,
                  'Frame rate',
                  'Frames drawn each second, and the slowest frame. A still screen draws none.',
                  perf.fps,
                  (bool v) => perf.fps = v,
                ),
                (
                  'debug graphs',
                  Icons.bar_chart_rounded,
                  'Frame graphs',
                  'Top is drawing, bottom is building. Red bars are slow frames.',
                  perf.graphs,
                  (bool v) => perf.graphs = v,
                ),
                (
                  'debug layers',
                  Icons.layers_rounded,
                  'Show extra layers',
                  'Checkerboards what is drawn in a layer of its own: each costs time on older phones.',
                  perf.layers,
                  (bool v) => perf.layers = v,
                ),
              ])
                SettingsRow.toggle(
                  switchKey: Key(key),
                  icon: icon,
                  tint: Toon.blue,
                  label: label,
                  note: note,
                  value: value,
                  onChanged: (v) => setState(() => set(v)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One screen at one moment: how much of it came late, and why.
class _Row extends StatelessWidget {
  const _Row(this.place, this.tally);

  final (String, Phase) place;
  final FrameTally tally;

  @override
  Widget build(BuildContext context) {
    final (screen, phase) = place;
    final part = tally.late / tally.drawn;
    final color = part < 0.02
        ? Toon.green
        : part < 0.1
        ? Toon.yellow
        : Toon.red;
    final moment = switch (phase) {
      Phase.opening => 'opening',
      Phase.scrolling => 'scrolling',
      Phase.other => 'in use',
    };
    final why = [
      if (tally.lateBuild > 0) '${tally.lateBuild} building',
      if (tally.lateDraw > 0) '${tally.lateDraw} drawing',
      if (tally.lateWait > 0) '${tally.lateWait} waiting for the device',
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.only(top: 2, right: 10),
            decoration: Toon.box(color, radius: 7, shadow: 0),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${screen[0].toUpperCase()}${screen.substring(1)}, $moment',
                  style: Toon.text(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '${tally.late} of ${tally.drawn} late${why.isEmpty ? '' : ': $why'}. '
                  'Longest ${tally.worst.inMilliseconds} ms.',
                  style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Spins a card for five seconds and counts the frames: the best this
/// phone does with Duel's drawing, against the screen's rate.
class _SmoothnessTest extends StatefulWidget {
  const _SmoothnessTest();

  @override
  State<_SmoothnessTest> createState() => _SmoothnessTestState();
}

class _SmoothnessTestState extends State<_SmoothnessTest> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  String? _result;
  var _running = false;

  Future<void> _run() async {
    setState(() => (_running = true, _result = null));
    final frames = <FrameTiming>[];
    void collect(List<FrameTiming> t) => frames.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(collect);
    final watch = Stopwatch()..start();
    unawaited(_spin.repeat());
    await Future<void>.delayed(const Duration(seconds: 5));
    _spin.stop();
    // Timings arrive in batches: give the last one a moment.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    SchedulerBinding.instance.removeTimingsCallback(collect);
    if (!mounted) return;
    final seconds = watch.elapsedMilliseconds / 1000;
    final views = PlatformDispatcher.instance.views;
    final hz = kIsWeb || views.isEmpty ? Frames.hz : views.first.display.refreshRate;
    final budget = 1000000 / hz;
    final slow = frames
        .where((f) => f.buildDuration.inMicroseconds > budget || f.rasterDuration.inMicroseconds > budget)
        .length;
    final fps = frames.length / seconds;
    setState(() {
      _running = false;
      _result =
          '${fps.round()} fps on a ${hz.round()} Hz screen, $slow slow frames.'
          '${fps < hz * 0.8 && slow < frames.length / 10 ? ' Frames are quick but fewer than the screen allows: '
                    'the phone is holding the app to a lower rate.' : ''}';
    });
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      RepaintBoundary(
        child: RotationTransition(
          turns: _spin,
          child: Container(
            width: 36,
            height: 50,
            decoration: Toon.box(Toon.cardFace, radius: 6, shadow: 2),
            alignment: Alignment.center,
            child: Text(
              'A',
              style: Toon.text(20, weight: FontWeight.w700, color: Toon.red),
            ),
          ),
        ),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ToonButton(
              key: const Key('debug test'),
              color: Toon.yellow,
              onPressed: _running ? null : () => unawaited(_run()),
              child: Text(_running ? 'Testing…' : 'Smoothness test (5 s)'),
            ),
            if (_result != null) ...[
              const SizedBox(height: 6),
              Text(_result!, key: const Key('debug result'), style: Toon.text(14)),
            ],
          ],
        ),
      ),
    ],
  );
}
