import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:duel_engine/cards.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../cards/card_view.dart';
import '../theme/ghost_mark.dart';
import '../theme/toon.dart';
import '../web/web_engine.dart';
import 'draw_ahead.dart';
import 'launch_sim.dart';

export 'launch_sim.dart' show LaunchCut;

/// What start-up is still doing: the curtain stays up until it's done (so
/// the first taps aren't swallowed by a busy app).
abstract final class Startup {
  static var _pending = 0;
  static var _started = false;

  /// Runs [work] while the curtain waits for it (never longer than
  /// [limit]: whatever is slower finishes behind the app).
  static void track(Future<void> work, {Duration limit = const Duration(seconds: 4)}) {
    _started = true;
    _pending++;
    unawaited(work.timeout(limit).then((_) {}, onError: (Object _) {}).whenComplete(() => _pending--));
  }

  static bool get ready => _pending == 0;

  static final _lifted = Completer<void>();

  /// The launch animation is over (work that can wait for it does).
  static Future<void> get lifted => _lifted.future;
  static bool get isLifted => _lifted.isCompleted;

  static void lift() {
    if (!_lifted.isCompleted) _lifted.complete();
  }

  // --- How long it took (the debug menu's report) -----------------------------

  static final _clock = Stopwatch();
  static final _steps = <(String, int)>[];

  /// main() began: the steps count from here.
  static void begin() {
    _steps.clear();
    _clock
      ..reset()
      ..start();
  }

  /// [step] is done now ("first frame", "online", "sounds"…).
  static void mark(String step) {
    if (_clock.isRunning) _steps.add((step, _clock.elapsedMilliseconds));
  }

  /// [work], marked as [step] when it finishes (however it ends).
  static Future<T> timed<T>(String step, Future<T> work) => work.whenComplete(() => mark(step));

  /// "account 41 ms · first frame 380 ms · online 900 ms · …", each
  /// counted from the start of main(); empty before [begin] (tests).
  static String get times => [for (final (step, ms) in _steps) '$step $ms ms'].join(' · ');

  /// Tests and screens built on their own have no start-up to wait for.
  static bool get tracking => _started;
}

/// The launch screen carried on into the app: on Duel's yellow, where the
/// phone's own launch screen showed the icon, its ghost stands. The whole
/// cut ([LaunchCut.full], the first launch of the day): he looks about,
/// ducks, jumps; at the top a fan of cards flicks open behind him; he
/// lands, and the landing pops "Duel" up out of the ground letter by
/// letter; a line of table chatter. The short cut (every other launch): a
/// duck, a hop with the fan, the landing and "Duel". Then, once start-up
/// is done, the hand-off: he takes off and pulls the curtain up after
/// him, home's tiles arriving as its hem passes.
///
/// All of it is [LaunchSim]'s physics, not easing curves; this widget only
/// draws what the simulation says, steps it by the time that has passed
/// (so it's the same at any frame rate), and waits for [Startup]. Up at
/// least the cut's own length, at most [maximum]. With motion reduced: the
/// finished picture, then a short cross-fade.
class LaunchCurtain extends StatefulWidget {
  const LaunchCurtain({
    super.key,
    required this.child,
    this.cut = LaunchCut.full,
    Duration? maximum,
    this.line,
    this.replay = false,
    this.onDone,
  }) : maximum =
           maximum ??
           (cut == LaunchCut.short ? const Duration(milliseconds: 900) : const Duration(seconds: 3));

  final Widget child;
  final LaunchCut cut;

  /// The longest it stays before the hand-off, start-up done or not: going
  /// online finishes behind the app (it shows its own state).
  final Duration maximum;

  /// The line of chatter (one of [lines], picked for you).
  final String? line;

  /// Played again from the debug menu: nothing waits for it, and it's not
  /// the launch in the start-up times.
  final bool replay;

  /// The curtain has gone.
  final VoidCallback? onDone;

  /// The curtain is still over the app (what arrives with a flourish
  /// waits for it to lift, so it's seen).
  static final covering = ValueNotifier<bool>(false);

  /// The first frame draws ahead what comes later (the browser).
  @visibleForTesting
  static var drawAhead = kIsWeb;

  /// With motion reduced: how long the still picture shows at least, and
  /// its cross-fade.
  static const calmHold = Duration(milliseconds: 400), calmFade = Duration(milliseconds: 300);

  /// Plays [cut] again over the whole app (the debug menu).
  static void replayOver(BuildContext context, LaunchCut cut) {
    final overlay = Navigator.of(context, rootNavigator: true).overlay!;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => LaunchCurtain(
        cut: cut,
        replay: true,
        onDone: () => entry
          ..remove()
          ..dispose(),
        child: const SizedBox.expand(),
      ),
    );
    overlay.insert(entry);
  }

  static const lines = [
    'Shuffling the deck',
    'Teaching the bots to bluff',
    'Counting the chips twice',
    'Dusting off the felt',
    'Waking up the dealer',
    'Hiding the jokers',
    'Polishing the poker face',
    'Stacking the castles',
    'Warming up the lucky dice',
    'Practising the riffle',
    'Letting the bots stretch',
  ];

  @override
  State<LaunchCurtain> createState() => _LaunchCurtainState();
}

class _LaunchCurtainState extends State<LaunchCurtain> with TickerProviderStateMixin {
  late final _scene = _Scene(
    LaunchSim(widget.cut),
    widget.line ?? LaunchCurtain.lines[Random().nextInt(LaunchCurtain.lines.length)],
  );
  late final Ticker _ticker = createTicker(_tick);

  /// Motion reduced: no animation, the finished picture and a cross-fade.
  late final bool _calm = Motion.reduce;
  AnimationController? _fade;
  var _up = true;
  var _ready = false, _leaving = false;

  @override
  void initState() {
    super.initState();
    if (!widget.replay) LaunchCurtain.covering.value = true;
    if (_calm) {
      // The picture the whole cut ends on.
      _scene.sim.advanceTo(LaunchCut.full.length);
      _fade = AnimationController(vsync: this, duration: LaunchCurtain.calmFade);
    }
    _ticker.start();
  }

  /// The browser builds each kind of drawing (a shader) the first time it's
  /// asked for, several milliseconds each on a phone, and what's under the
  /// curtain isn't asked for: home's came all at once as the curtain left
  /// the ground, and its first lift stood still. So the very first frame
  /// asks for them, while the page is still plain yellow: one of every kind
  /// ([DrawAhead]), and home itself, whole (its pictures and letters too).
  final _under = GlobalKey();

  /// [plainWebEngine]: the frames in which what's under the curtain is
  /// drawn in earnest ([DrawAhead]'s sheet, and home).
  late final _Warming? _warming = plainWebEngine && LaunchCurtain.drawAhead && !widget.replay
      ? _Warming()
      : null;
  late final _sheet = switch (_warming) {
    final w? => _SheetPainter(w),
    null => null,
  };

  List<ui.Image> _ahead() {
    final app = _under.currentContext?.findRenderObject();
    return [
      DrawAhead.sheet(),
      // (Painted just before the curtain, in this same frame.)
      if (app is RenderRepaintBoundary) app.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context)),
    ];
  }

  void _tick(Duration elapsed) {
    final t = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final sim = _scene.sim;
    final least = _calm ? LaunchCurtain.calmHold.inMicroseconds / 1e6 : widget.cut.length;
    final most = max(least, widget.maximum.inMicroseconds / 1e6);
    // The hand-off begins once start-up is done: never before the cut
    // has played, never after the maximum.
    if (!_ready) {
      if (widget.replay || Startup.ready) {
        _ready = true;
        sim.exitAt = t.clamp(least, most);
      } else {
        sim.exitAt = most;
      }
    }
    if (_calm) {
      if (t >= sim.exitAt && !_leaving) {
        _lifts();
        _uncover();
        unawaited(_fade!.forward().whenComplete(_gone));
      }
      return;
    }
    final heard = sim.contacts.length;
    sim.advanceTo(t);
    // One soft tick as he lands (the first landing: the big one).
    if (heard == 0 && sim.contacts.isNotEmpty) Haptics.tick();
    if (sim.leaving && !_leaving) _lifts();
    // Home's tiles start as the hem leaves the ground, so they're still
    // arriving as it passes them.
    if (sim.lift > 0) _uncover();
    if (sim.done) {
      _gone();
    } else {
      _scene.changed();
    }
  }

  /// The hand-off begins: one line in the log, where the launch's time
  /// went on this device.
  void _lifts() {
    _leaving = true;
    if (widget.replay) return;
    Startup.mark('curtain lifts');
    if (Startup.times.isNotEmpty) debugPrint('startup: ${Startup.times}');
  }

  void _uncover() {
    if (!widget.replay) LaunchCurtain.covering.value = false;
  }

  void _gone() {
    _ticker.stop();
    _uncover();
    if (!mounted || !_up) return;
    setState(() => _up = false);
    if (!widget.replay) Startup.lift();
    widget.onDone?.call();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _fade?.dispose();
    _scene.dispose();
    _uncover();
    super.dispose();
  }

  // Red and black take turns, as in every hand in Duel. Built once: the
  // simulation only moves them.
  late final _children = <Widget>[
    CustomPaint(key: const Key('launch curtain'), painter: _CurtainPainter(_warming)),
    CustomPaint(
      painter: _GroundPainter(_scene),
      foregroundPainter: LaunchCurtain.drawAhead && !plainWebEngine && !widget.replay
          ? _AheadPainter(_ahead)
          : null,
    ),
    for (final c in ['As', 'Kh', 'Qc', 'Jd', '10s'])
      CardView(card: PlayingCard.parse(c), width: _Scene.cardWidth),
    ValueListenableBuilder<(double, double, double, double)>(
      valueListenable: _scene.face,
      builder: (context, face, _) => GhostMark(
        key: const Key('launch ghost'),
        size: _Scene.ghostSize,
        split: face.$1,
        look: Offset(face.$2, face.$3),
        open: face.$4,
      ),
    ),
    CustomPaint(key: const Key('launch line'), painter: _WordsPainter(_scene)),
  ];

  @override
  Widget build(BuildContext context) {
    final app = RepaintBoundary(key: _under, child: widget.child);
    // (The same shape with the curtain gone: nothing under it is built again.)
    if (!_up) return Stack(fit: StackFit.expand, children: [app]);
    Widget curtain = LayoutBuilder(
      builder: (context, box) {
        _scene.fit(box.biggest);
        return Flow(delegate: _Stage(_scene), clipBehavior: Clip.none, children: _children);
      },
    );
    if (_fade case final fade?) {
      curtain = FadeTransition(opacity: ReverseAnimation(fade), child: curtain);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        app,
        // (Hidden by the curtain. Home itself is drawn under it too.)
        if (plainWebEngine) RepaintBoundary(child: CustomPaint(painter: _sheet)),
        AbsorbPointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              // Text in the cards has no page under it to take its style from.
              child: DefaultTextStyle(
                style: Toon.text(16, color: Toon.inkLight),
                child: curtain,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the painters share: the simulation, and how it sits on this
/// screen. It tells them when a new frame's worth has been stepped.
class _Scene extends ChangeNotifier {
  _Scene(this.sim, String line)
    : word = [
        for (final letter in 'Duel'.split(''))
          TextPainter(
            text: TextSpan(
              text: letter,
              style: Toon.text(56, weight: FontWeight.w700, color: Toon.inkLight),
            ),
            textDirection: TextDirection.ltr,
          )..layout(),
      ],
      line = TextPainter(
        text: TextSpan(
          text: '$line…',
          style: Toon.text(16, weight: FontWeight.w600, color: Toon.inkLight),
        ),
        textDirection: TextDirection.ltr,
      )..layout() {
    // Each letter's place: side by side as the word is written.
    var x = -word.fold(0.0, (w, p) => w + p.width) / 2;
    for (final p in word) {
      places.add(x + p.width / 2);
      x += p.width;
    }
  }

  static const ghostSize = 128.0, cardWidth = 56.0, cardHeight = cardWidth * 1.4;

  final LaunchSim sim;
  final List<TextPainter> word;
  final places = <double>[];
  final TextPainter line;

  /// The ghost's split, where his eyes look and how open they are, in
  /// quarter steps (his picture is only redrawn when it would show).
  final face = ValueNotifier<(double, double, double, double)>((5, 0, 0, 1));

  /// Screen px per scene unit, and the middle of the screen.
  double k = 1;
  Offset middle = Offset.zero;
  Size size = Size.zero;

  /// The jump and the fan need [headroom] above the middle; the fan and
  /// the word about 165 each side.
  static double scale(Size screen) => min(
    screen.width / (2 * LaunchSim.elbowRoom),
    (screen.height / 2 - 8) / LaunchSim.headroom,
  ).clamp(0.4, 1.7);

  void fit(Size screen) {
    size = screen;
    middle = screen.center(Offset.zero);
    k = scale(screen);
    sim
      ..top = screen.height / 2 / k + LaunchSim.ground
      ..height = screen.height / k;
  }

  void changed() {
    double fine(double v, double steps) => (v * steps).roundToDouble() / steps;
    face.value = (
      fine(sim.ghostSplit, 4),
      fine(sim.eyeAside, 4),
      fine(sim.eyeDown, 4),
      fine(sim.eyeOpen, 50),
    );
    notifyListeners();
  }

  @override
  void dispose() {
    for (final p in word) {
      p.dispose();
    }
    line.dispose();
    face.dispose();
    super.dispose();
  }

  /// The ground under the ghost, on the screen (it lifts with the curtain).
  Offset get ground => middle + Offset(0, (LaunchSim.ground - sim.lift) * k);
}

/// Moved to ([x], [y]), turned by [angle], scaled, with ([ax], [ay]) of
/// the child at that point.
Matrix4 _placed(double x, double y, double angle, double sx, double sy, double ax, double ay) {
  final c = cos(angle), s = sin(angle);
  final a = c * sx, b = s * sx, e = -s * sy, d = c * sy;
  return Matrix4(a, b, 0, 0, e, d, 0, 0, 0, 0, 1, 0, x - a * ax - e * ay, y - b * ax - d * ay, 0, 1);
}

/// Puts each piece where the simulation has it. Only this is done each
/// frame: nothing is rebuilt or laid out, and the cards and the curtain
/// keep their pictures.
class _Stage extends FlowDelegate {
  _Stage(this.scene) : super(repaint: scene);

  final _Scene scene;

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      i < 2 || i == 8 ? BoxConstraints.tight(constraints.biggest) : constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    final sim = scene.sim, k = scene.k;
    final up = Matrix4.translationValues(0, -sim.lift * k, 0);
    // The curtain and the ground's shadow.
    context.paintChild(0, transform: up);
    context.paintChild(1);
    // The ghost stands on his base and leans about it; the fan's pivot
    // rides his body.
    final tall = exp(sim.ghostSquash), lean = sim.ghostLean;
    final base = scene.middle + Offset(0, (LaunchSim.ground - sim.ghostHeight) * k);
    final reach = LaunchSim.pivot * tall * k;
    final pivot = base + Offset(sin(lean), -cos(lean)) * reach;
    for (var i = 0; i < LaunchSim.cards; i++) {
      final angle = lean + sim.cardAngle(i);
      final at = pivot + Offset(sin(angle), -cos(angle)) * (sim.cardRadius(i) * k);
      context.paintChild(
        2 + i,
        transform: _placed(at.dx, at.dy, angle, k, k, _Scene.cardWidth / 2, _Scene.cardHeight / 2),
      );
    }
    context.paintChild(
      7,
      transform: _placed(
        base.dx,
        base.dy,
        lean,
        k / tall,
        k * tall,
        _Scene.ghostSize / 2,
        _Scene.ghostSize * (131 / 132),
      ),
    );
    context.paintChild(8);
  }

  @override
  bool shouldRepaint(_Stage old) => old.scene != scene;
}

/// The curtain: Duel's yellow, with a scalloped hem (the ghost's own) that
/// only shows once it lifts, and the hem's shadow on what's under it.
class _CurtainPainter extends CustomPainter {
  const _CurtainPainter(this.warming) : super(repaint: warming);

  final _Warming? warming;

  @override
  void paint(Canvas canvas, Size size) {
    final k = _Scene.scale(size);
    final hem = LaunchSim.hem * k, shade = LaunchSim.hemShadow * k;
    canvas.drawRect(
      Rect.fromLTWH(0, size.height, size.width, hem + shade),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Toon.inkLight.withValues(alpha: 0.22), Toon.inkLight.withValues(alpha: 0)],
          stops: const [0.35, 1],
        ).createShader(Rect.fromLTWH(0, size.height, size.width, hem + shade)),
    );
    final yellow = Paint()..color = Toon.yellow;
    // A little over the top, so nothing shows above it as it starts up.
    final all = Rect.fromLTRB(0, -4, size.width, size.height + 0.5);
    if (warming?.on ?? false) {
      // In two halves: the graphics engine leaves out whatever is under one
      // box that covers the whole screen.
      final middle = (size.height / 2).roundToDouble();
      canvas
        ..drawRect(Rect.fromLTRB(0, -4, size.width, middle + 1), yellow)
        ..drawRect(Rect.fromLTRB(0, middle, size.width, all.bottom), yellow);
    } else {
      canvas.drawRect(all, yellow);
    }
    final scallops = max(3, (size.width / (hem * 2.6)).round());
    final w = size.width / scallops;
    for (var i = 0; i < scallops; i++) {
      canvas.drawOval(Rect.fromLTWH(i * w, size.height - hem, w, hem * 2), yellow);
    }
  }

  @override
  bool shouldRepaint(_CurtainPainter old) => false;
}

/// [images], each as one dot behind the ghost, in the first few frames:
/// asking for them at all is what counts. (Not only in the very first: the
/// browser may skip that one for the next.)
class _AheadPainter extends CustomPainter {
  _AheadPainter(this.images);

  final List<ui.Image> Function() images;
  List<ui.Image>? _drawn;
  var _left = 5;

  @override
  void paint(Canvas canvas, Size size) {
    if (_left == 0) return;
    final all = _drawn ??= images();
    for (final image in all) {
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(center: size.center(Offset.zero), width: 1, height: 1),
        Paint(),
      );
    }
    if (--_left > 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final image in all) {
        image.dispose();
      }
    });
  }

  @override
  bool shouldRepaint(_AheadPainter old) => false;
}

/// On for the first two frames (the very first is left out: measured).
class _Warming extends ChangeNotifier {
  var _left = 2;
  bool get on => _left > 0;

  void drawn() => WidgetsBinding.instance.addPostFrameCallback((_) {
    _left--;
    notifyListeners();
  });
}

/// [DrawAhead]'s sheet drawn as it is, while [warming].
class _SheetPainter extends CustomPainter {
  const _SheetPainter(this.warming) : super(repaint: warming);

  final _Warming warming;

  @override
  void paint(Canvas canvas, Size size) {
    if (!warming.on) return;
    canvas
      ..save()
      ..translate(size.width / 2 - 100, size.height / 2 - 60);
    DrawAhead.draw(canvas);
    canvas.restore();
    warming.drawn();
  }

  @override
  bool shouldRepaint(_SheetPainter old) => false;
}

/// The ghost's shadow on the ground: wide and faint while he's up, tight
/// and dark as he comes down.
class _GroundPainter extends CustomPainter {
  _GroundPainter(this.scene) : super(repaint: scene);

  final _Scene scene;

  @override
  void paint(Canvas canvas, Size size) {
    final sim = scene.sim, k = scene.k;
    final dark = sim.shadowDark;
    if (dark < 0.02) return;
    canvas.drawOval(
      Rect.fromCenter(
        center: scene.ground + Offset(0, 1.5 * k),
        width: 104 * k * sim.shadowWidth,
        height: 15 * k,
      ),
      Paint()..color = Toon.inkLight.withValues(alpha: 0.26 * dark),
    );
  }

  @override
  bool shouldRepaint(_GroundPainter old) => old.scene != scene;
}

/// "Duel", letter by letter as the landing throws them up, and the line
/// of chatter under it.
class _WordsPainter extends CustomPainter {
  _WordsPainter(this.scene) : super(repaint: scene);

  final _Scene scene;

  @override
  void paint(Canvas canvas, Size size) {
    final sim = scene.sim, k = scene.k;
    final ground = scene.ground;
    for (var j = 0; j < LaunchSim.letters; j++) {
      final grown = sim.letterGrown(j);
      if (grown <= 0.001) continue;
      final p = scene.word[j];
      final tall = exp(sim.letterSquash(j));
      final foot = p.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      canvas
        ..save()
        ..transform(
          _placed(
            ground.dx + (scene.places[j] + sim.letterAside(j)) * k,
            ground.dy + (LaunchSim.baseline - sim.letterHeight(j)) * k,
            sim.letterTurn(j),
            k * grown / tall,
            k * grown * tall,
            p.width / 2,
            foot,
          ).storage,
        );
      p.paint(canvas, Offset.zero);
      canvas.restore();
    }
    final grown = sim.lineGrown;
    if (grown > 0.001) {
      final p = scene.line;
      // Never wider than the screen.
      final fits = min(1.0, (size.width - 24) / (p.width * k));
      canvas
        ..save()
        ..transform(
          _placed(
            ground.dx,
            ground.dy + (LaunchSim.baseline + 26) * k,
            0,
            k * grown * fits,
            k * grown * fits,
            p.width / 2,
            p.height / 2,
          ).storage,
        );
      p.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_WordsPainter old) => old.scene != scene;
}
