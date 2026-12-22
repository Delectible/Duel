import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../features/moderator/moderator.dart';
import '../account/account.dart';
import '../app_info.dart';
import '../online/link_stats.dart';
import '../online/online.dart';
import '../online/party.dart';
import '../online/social.dart';
import '../sound/web_sfx.dart';
import '../startup/launch_curtain.dart';
import 'diagnostics.dart';
import 'web_info.dart';
import '../theme/toon.dart';

/// The hidden debug menu's switches (hold About in Settings 3 s). Kept
/// for this run of the app only.
class Perf extends ChangeNotifier {
  Perf._();
  static final instance = Perf._();

  bool _fps = false, _graphs = false, _layers = false;

  /// A frame-rate counter in the corner.
  bool get fps => _fps;
  set fps(bool v) => _set(() => _fps = v);

  /// Flutter's own graphs of each frame's UI and GPU time.
  bool get graphs => _graphs;
  set graphs(bool v) => _set(() => _graphs = v);

  /// Checkerboards everything drawn in a layer of its own (costly on
  /// older phones: fades and see-through boxes).
  bool get layers => _layers;
  set layers(bool v) => _set(() => _layers = v);

  void _set(VoidCallback f) {
    f();
    notifyListeners();
  }
}

/// What the phone's screen is doing, from Android: the refresh rate it's
/// running at, the ones it offers, and the one the app asked for. Null
/// where the phone doesn't say (iOS, tests).
Future<Map<String, Object?>?> displayInfo() async {
  if (kIsWeb) return null;
  try {
    final info = await const MethodChannel('duel/display').invokeMapMethod<String, Object?>('info');
    return info;
  } on Object {
    return null;
  }
}

/// Frames drawn over the last second, measured from the engine's own
/// frame timings (so the counter costs nothing when off).
class FrameStats {
  FrameStats._();
  static final instance = FrameStats._();

  final _frames = <FrameTiming>[];
  var _listeners = 0;

  void _start() {
    if (_listeners++ == 0) SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _stop() {
    if (--_listeners == 0) {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _frames.clear();
    }
  }

  void _onTimings(List<FrameTiming> timings) {
    _lastHeard = DateTime.now();
    _frames.addAll(timings);
    // Keep about two seconds' worth.
    if (_frames.length > 300) _frames.removeRange(0, _frames.length - 300);
  }

  DateTime? _lastHeard;

  /// The last second: frames, worst UI (build) and GPU (raster) time,
  /// and how many frames missed [budget].
  ({int frames, double ui, double gpu, int slow}) lastSecond(Duration budget) {
    // A still screen draws nothing (timings come in batches about once a
    // second while frames are drawn).
    final heard = _lastHeard;
    if (_frames.isEmpty ||
        heard == null ||
        DateTime.now().difference(heard) > const Duration(milliseconds: 1500)) {
      return (frames: 0, ui: 0, gpu: 0, slow: 0);
    }
    final end = _frames.last.timestampInMicroseconds(FramePhase.rasterFinish);
    var ui = 0.0, gpu = 0.0, slow = 0, n = 0;
    for (final f in _frames) {
      if (end - f.timestampInMicroseconds(FramePhase.rasterFinish) >= 1000000) continue;
      n++;
      ui = max(ui, f.buildDuration.inMicroseconds / 1000);
      gpu = max(gpu, f.rasterDuration.inMicroseconds / 1000);
      if (f.buildDuration > budget || f.rasterDuration > budget) slow++;
    }
    return (frames: n, ui: ui, gpu: gpu, slow: slow);
  }
}

/// The frame-rate counter over the whole app while [Perf.fps] is on.
class PerfOverlay extends StatelessWidget {
  const PerfOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Perf.instance,
    builder: (context, child) => Stack(
      textDirection: TextDirection.ltr,
      children: [
        child!,
        if (Perf.instance.fps)
          const Positioned(
            top: 0,
            right: 0,
            child: SafeArea(child: IgnorePointer(child: _FpsBadge())),
          ),
      ],
    ),
    child: child,
  );
}

class _FpsBadge extends StatefulWidget {
  const _FpsBadge();

  @override
  State<_FpsBadge> createState() => _FpsBadgeState();
}

class _FpsBadgeState extends State<_FpsBadge> {
  Timer? _tick;
  var _text = 'fps…';
  var _hz = 60.0;

  @override
  void initState() {
    super.initState();
    FrameStats.instance._start();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => _update());
  }

  void _update() {
    if (!mounted) return;
    final views = PlatformDispatcher.instance.views;
    if (views.isNotEmpty) _hz = views.first.display.refreshRate;
    final budget = Duration(microseconds: (1000000 / _hz).round());
    final s = FrameStats.instance.lastSecond(budget);
    final text = s.frames == 0
        ? 'still · ${_hz.round()} Hz'
        : '${s.frames} fps · ${_hz.round()} Hz\n'
              'UI ${s.ui.toStringAsFixed(1)} · GPU ${s.gpu.toStringAsFixed(1)} ms'
              '${s.slow > 0 ? '\n${s.slow} slow' : ''}';
    if (text != _text) setState(() => _text = text);
  }

  @override
  void dispose() {
    _tick?.cancel();
    FrameStats.instance._stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      key: const Key('fps badge'),
      margin: const EdgeInsets.all(6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(8)),
      child: Text(
        _text,
        textAlign: TextAlign.right,
        style: const TextStyle(
          color: Color(0xFF7CFF9B),
          fontSize: 11,
          height: 1.25,
          fontFeatures: [FontFeature.tabularFigures()],
          decoration: TextDecoration.none,
        ),
      ),
    ),
  );
}

/// The way into the debug menu, round Settings' About: held still for
/// [hold] (touch: a phone, a phone's browser), or right-clicked twice in a
/// row within [twice] (a mouse). Nothing shows while holding; letting go
/// sooner, or a single right click, does nothing. [held] tells About's own
/// tap (which comes when the finger lifts) not to open About as well.
class DebugDoor extends StatefulWidget {
  const DebugDoor({super.key, required this.onOpen, required this.child});

  final VoidCallback onOpen;
  final Widget child;

  static const hold = Duration(seconds: 3);
  static const twice = Duration(seconds: 1);

  @override
  State<DebugDoor> createState() => DebugDoorState();
}

class DebugDoorState extends State<DebugDoor> {
  Timer? _timer;
  Offset? _from;
  int? _pointer;

  /// Running for a second after a first right click.
  Timer? _firstRight;

  /// The hold opened the menu: the tap that ends it isn't a tap.
  var held = false;

  void _down(PointerDownEvent e) {
    if (e.kind == PointerDeviceKind.mouse) {
      if (e.buttons == kSecondaryMouseButton) {
        if (_firstRight?.isActive ?? false) {
          _firstRight!.cancel();
          widget.onOpen();
        } else {
          _firstRight = Timer(DebugDoor.twice, () {});
        }
      } else {
        // Anything else in between starts the count again.
        _firstRight?.cancel();
      }
      return;
    }
    _cancel();
    held = false;
    _pointer = e.pointer;
    _from = e.position;
    _timer = Timer(DebugDoor.hold, () {
      _cancel();
      held = true;
      widget.onOpen();
    });
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer == _pointer && _from != null && (e.position - _from!).distance > kTouchSlop) _cancel();
  }

  void _up(PointerEvent e) {
    if (e.pointer == _pointer) _cancel();
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
    _pointer = null;
    _from = null;
  }

  @override
  void dispose() {
    _cancel();
    _firstRight?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: widget.child,
  );
}

/// The debug menu: performance switches, what the screen is doing, and a
/// smoothness test.
Future<void> showDebugSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: Toon.paper,
  builder: (context) => const SafeArea(child: _DebugSheet()),
);

class _DebugSheet extends StatefulWidget {
  const _DebugSheet();

  @override
  State<_DebugSheet> createState() => _DebugSheetState();
}

class _DebugSheetState extends State<_DebugSheet> {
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

  Widget _switch(String key, String title, String text, bool value, ValueChanged<bool> onChanged) =>
      SwitchListTile(
        key: Key(key),
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: Toon.text(17, weight: FontWeight.w600)),
        subtitle: Text(text, style: Toon.text(13, color: Toon.muted)),
        value: value,
        onChanged: (v) => setState(() => onChanged(v)),
      );

  @override
  Widget build(BuildContext context) {
    final perf = Perf.instance;
    return SingleChildScrollView(
      key: const Key('debug sheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Debug', style: Toon.text(24, weight: FontWeight.w700)),
              ),
              ToonButton(
                key: const Key('debug moderator'),
                color: Toon.purple,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                onPressed: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  unawaited(openModerator(nav.context));
                },
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Icon(Icons.shield_rounded, size: 18), SizedBox(width: 6), Text('Moderator')],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('Performance', style: Toon.text(18, weight: FontWeight.w700)),
          _switch(
            'debug fps',
            'Frame rate',
            'Frames drawn each second, and the slowest frame. A still screen draws none.',
            perf.fps,
            (v) => perf.fps = v,
          ),
          _switch(
            'debug graphs',
            'Frame graphs',
            "Flutter's graphs: top is the GPU, bottom is the app. Red bars are slow frames.",
            perf.graphs,
            (v) => perf.graphs = v,
          ),
          _switch(
            'debug layers',
            'Show extra layers',
            'Checkerboards what is drawn in a layer of its own (fades, see-through boxes): '
                'each one costs time on older phones.',
            perf.layers,
            (v) => perf.layers = v,
          ),
          const SizedBox(height: 12),
          Text('Screen', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(_screen, key: const Key('debug screen'), style: Toon.text(15)),
          const SizedBox(height: 16),
          const _SmoothnessTest(),
          const SizedBox(height: 18),
          const _Intro(),
          const SizedBox(height: 18),
          const _DeviceInfo(),
          const SizedBox(height: 18),
          Text('Money', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          const _SetMoney(),
        ],
      ),
    );
  }
}

/// Plays the launch animation again, over the app: the whole cut (the
/// first launch of the day) or the short one (every other launch).
class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    void play(LaunchCut cut) {
      final nav = Navigator.of(context, rootNavigator: true);
      nav.pop();
      LaunchCurtain.replayOver(nav.context, cut);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Launch animation', style: Toon.text(18, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ToonButton(
              key: const Key('debug intro full'),
              color: Toon.yellow,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: () => play(LaunchCut.full),
              child: const Text('Play whole'),
            ),
            ToonButton(
              key: const Key('debug intro short'),
              color: Toon.yellow,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: () => play(LaunchCut.short),
              child: const Text('Play short'),
            ),
            ToonButton(
              key: const Key('debug intro again'),
              color: Toon.card,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: () {
                AccountScope.read(context).forgetOpened();
                ScaffoldMessenger.maybeOf(context)
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('The next launch plays the whole one')));
              },
              child: const Text('Whole on next launch'),
            ),
          ],
        ),
      ],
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
    final hz = views.isEmpty ? 60.0 : views.first.display.refreshRate;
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

/// Sets your balance to any amount (testing stakes and cash tables).
class _SetMoney extends StatefulWidget {
  const _SetMoney();

  @override
  State<_SetMoney> createState() => _SetMoneyState();
}

class _SetMoneyState extends State<_SetMoney> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _set(int amount) {
    final account = AccountScope.maybeRead(context);
    if (account == null) return;
    setState(() => account.setBalance(amount));
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeRead(context);
    if (account == null) return const SizedBox.shrink();
    Widget quick(String label, int amount) => ToonButton(
      key: Key('debug money $amount'),
      color: Toon.card,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      onPressed: () => _set(amount),
      child: Text(label, style: Toon.text(14)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Now: ${account.money(account.balance)}', key: const Key('debug balance'), style: Toon.text(15)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('debug money field'),
                controller: _field,
                keyboardType: const TextInputType.numberWithOptions(signed: true),
                decoration: const InputDecoration(hintText: 'Any amount', isDense: true),
                onSubmitted: (v) {
                  final n = int.tryParse(v.replaceAll(',', '').trim());
                  if (n != null) _set(n);
                },
              ),
            ),
            const SizedBox(width: 8),
            ToonButton(
              key: const Key('debug money set'),
              color: Toon.yellow,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: () {
                final n = int.tryParse(_field.text.replaceAll(',', '').trim());
                if (n != null) _set(n);
              },
              child: const Text('Set'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            quick('0', 0),
            quick('1,000', 1000),
            quick('10,000', 10000),
            quick('100,000', 100000),
            quick('1,000,000', 1000000),
          ],
        ),
      ],
    );
  }
}

/// What this device is and how it's connected, a server ping, the recent
/// log, and a report to copy (for bug reports). Works in the browser too.
class _DeviceInfo extends StatefulWidget {
  const _DeviceInfo();

  @override
  State<_DeviceInfo> createState() => _DeviceInfoState();
}

class _DeviceInfoState extends State<_DeviceInfo> {
  String? _ping;
  var _pinging = false;

  List<(String, String)> _facts(BuildContext context) {
    final view = View.of(context);
    final size = view.physicalSize / view.devicePixelRatio;
    final party = PartyScope.of(context);
    final social = party == null ? null : Social.of(party);
    final uid = social?.identity.store.uid;
    return [
      ('App', '${AppInfo.name} ${AppInfo.version} (${Diagnostics.engine}${kDebugMode ? ', debug' : ''})'),
      ('Platform', kIsWeb ? 'browser' : defaultTargetPlatform.name),
      if (WebInfo.userAgent case final ua?) ('Browser', ua),
      if (WebInfo.isolated case final iso?)
        ('Own drawing thread', iso ? 'yes' : 'no (the page lacks its isolation headers: slower)'),
      if (kIsWeb) ('Sound unlocked', WebSfx.unlocked ? 'yes' : 'no (tap anywhere first)'),
      (
        'Screen',
        '${size.width.round()} x ${size.height.round()} at ${view.devicePixelRatio.toStringAsFixed(2)}x',
      ),
      ('Online', Online.ready ? (party?.trouble == true ? 'reconnecting' : 'on') : 'off'),
      // How the line and the drawing have done this run (for reports from
      // a real phone: nothing here can be seen from outside).
      if (Online.ready) ('Server line', LinkStats.instance.summary),
      if (Startup.times.isNotEmpty) ('Start-up', Startup.times),
      ('Frames', Frames.summary),
      if (uid != null) ('Player', uid),
      if (social != null) ('This device', social.identity.store.installId),
      ('Errors this run', '${Diagnostics.errors}'),
    ];
  }

  Future<void> _doPing() async {
    final party = PartyScope.read(context);
    final social = party == null ? null : Social.of(party);
    if (social == null) {
      setState(() => _ping = 'Online is off here.');
      return;
    }
    setState(() => _pinging = true);
    final watch = Stopwatch()..start();
    try {
      await social.hello(force: true).timeout(const Duration(seconds: 20));
      _ping = 'Server answered in ${watch.elapsedMilliseconds} ms.';
    } on Object catch (e) {
      _ping = 'No answer after ${watch.elapsedMilliseconds} ms: $e';
    }
    if (mounted) setState(() => _pinging = false);
  }

  String _report(BuildContext context) => [
    for (final (k, v) in _facts(context)) '$k: $v',
    if (WebInfo.address case final a?) 'Address: $a',
    if (_ping != null) 'Ping: $_ping',
    '',
    'Log:',
    ...Diagnostics.lines,
  ].join('\n');

  void _copy(BuildContext context) {
    unawaited(Clipboard.setData(ClipboardData(text: _report(context))));
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Report copied')));
  }

  void _showLog(BuildContext context) {
    // Newest first, as they stood when the sheet opened.
    final lines = Diagnostics.lines.toList().reversed.toList();
    unawaited(_logSheet(context, lines));
  }

  Future<void> _logSheet(BuildContext context, List<String> lines) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Toon.paper,
    builder: (context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        // Up to 1,500 lines: only the ones on screen are built (all of
        // them at once took the sheet a visible moment to open).
        child: ListView.builder(
          key: const Key('debug log'),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          itemCount: lines.length + 1 + (lines.isEmpty ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Log (kept over restarts)', style: Toon.text(22, weight: FontWeight.w700)),
              );
            }
            if (lines.isEmpty) return Text('Nothing yet.', style: Toon.text(14, color: Toon.muted));
            final line = lines[i - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SelectableText(
                line,
                style: Toon.text(
                  12,
                  weight: FontWeight.w500,
                  color: line.contains(' ERROR ') ? Toon.red : null,
                ).copyWith(fontFamily: 'monospace'),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _button(String key, IconData icon, String text, VoidCallback? onPressed) => ToonButton(
    key: Key(key),
    color: Toon.card,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Text(text, style: Toon.text(15)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('This device', style: Toon.text(18, weight: FontWeight.w700)),
      const SizedBox(height: 4),
      for (final (k, v) in _facts(context))
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: SelectableText.rich(
            TextSpan(
              children: [
                TextSpan(text: '$k: ', style: Toon.text(14)),
                TextSpan(
                  text: v,
                  style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                ),
              ],
            ),
          ),
        ),
      if (_ping != null) ...[
        const SizedBox(height: 4),
        Text(_ping!, key: const Key('debug ping result'), style: Toon.text(14)),
      ],
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _button(
            'debug ping',
            Icons.network_ping_rounded,
            _pinging ? 'Pinging…' : 'Ping server',
            _pinging ? null : _doPing,
          ),
          _button(
            'debug show log',
            Icons.receipt_long_rounded,
            'Log (${Diagnostics.lines.length})',
            () => _showLog(context),
          ),
          _button('debug copy report', Icons.copy_rounded, 'Copy report', () => _copy(context)),
          _button('debug clear log', Icons.delete_sweep_rounded, 'Clear log', () {
            Diagnostics.clear();
            setState(() {});
          }),
          if (kIsWeb) _button('debug reload', Icons.refresh_rounded, 'Reload page', WebInfo.reload),
        ],
      ),
    ],
  );
}
