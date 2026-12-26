import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/toon.dart';
import '../dice.dart';
import '../../../core/web/desktop.dart';

/// How long the dice take to land.
const diceRollMs = 1300;

/// ... and until the first one hits the table.
const diceHitMs = 700;

/// Two dice thrown onto the table when [roll] changes: they fly up from
/// the bottom (where you swiped) on an arc, tumbling end over end in 3D,
/// land with a thud, skid a little on a bounce and settle on [a] and [b].
/// Doubles glow as they land.
class RollingDice extends StatelessWidget {
  const RollingDice({
    super.key,
    required this.a,
    required this.b,
    required this.roll,
    this.size = 80,
    this.color,
    this.time = diceRollMs,
  });

  /// How long the throw takes (milliseconds).
  final int time;

  final int a, b;

  /// Bumped on every roll (restarts the throw).
  final int roll;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final w = size * 2.6, h = size * 1.9;
    return SizedBox(
      width: w,
      height: h,
      child: TweenAnimationBuilder<double>(
        key: ValueKey('roll$roll'),
        tween: Tween(begin: roll == 0 ? 1 : 0, end: 1),
        duration: Duration(milliseconds: time),
        builder: (context, t, _) {
          final ms = t * diceRollMs;
          final landed = t >= 1;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              for (final k in [0, 1]) ..._die(k, k == 0 ? a : b, ms, landed, w, h),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _die(int k, int value, double ms, bool landed, double w, double h) {
    final rng = Random(roll * 97 + k * 13);
    // Where it settles, and how it's turned there.
    // Always turned enough to show a side.
    final yaw = (k == 0 ? -1 : 1) * (0.32 + rng.nextDouble() * 0.4);
    final rest = Offset(
      w / 2 + (k == 0 ? -size * 0.62 : size * 0.62) + (rng.nextDouble() - 0.5) * size * 0.15,
      h - size * 0.6 + (rng.nextDouble() - 0.5) * size * 0.12,
    );
    final rested = Turn.yaw(yaw) * faceUp(value);
    // It tumbles about a roughly horizontal axis (rolling away from you),
    // whole turns plus a bit, slowing as it settles.
    final axisAngle = (k == 0 ? 0.3 : -0.3) + (rng.nextDouble() - 0.5) * 0.8;
    final axis = (cos(axisAngle), sin(axisAngle), 0.0);
    final spins = (3 + rng.nextInt(2)) * 2 * pi;
    // Each die lands a little apart in time.
    final land = 760.0 + k * 80;
    final start = Offset(w / 2 + (k == 0 ? -size * 0.3 : size * 0.3), h + size * 1.8);
    Offset at;
    double lift, spin;
    if (landed) {
      at = rest;
      lift = 0;
      spin = 0;
    } else if (ms < land) {
      // In the air: up from below on an arc, tumbling.
      final u = ms / land;
      final e = Curves.easeOutCubic.transform(u);
      at = Offset.lerp(start, rest - Offset(0, size * 0.25), e)! - Offset(0, sin(u * pi) * size * 1.2);
      lift = sin(u * pi) * 0.8 + (1 - u) * 0.4;
      spin = spins * (1 - e) + 0.9;
    } else {
      // Down: one low bounce, a skid forward, rocking to a stop.
      final v = ((ms - land) / (diceRollMs - land)).clamp(0.0, 1.0);
      final bounce = v < 0.55 ? sin(v / 0.55 * pi) * size * 0.28 : 0.0;
      final skid = Curves.easeOutCubic.transform(v);
      at = Offset.lerp(rest - Offset(0, size * 0.25), rest, skid)! - Offset(0, bounce);
      lift = bounce / size;
      spin = 0.9 * (1 - Curves.easeOutBack.transform(v));
    }
    final turn = spin == 0 ? rested : Turn.about(axis, spin) * rested;
    final glow = landed && a == b;
    return [
      // Its shadow on the felt while it's up, smaller the higher it is.
      // (On the table the die's own shadow does.)
      if (lift > 0.02)
        Positioned(
          left: at.dx - size * 0.45 * (1 - lift * 0.4),
          top: rest.dy + size * 0.2,
          child: Opacity(
            opacity: (0.3 * min(1.0, lift * 4) - lift * 0.15).clamp(0.0, 0.3),
            child: Container(
              width: size * 0.9 * (1 - lift * 0.4),
              height: size * 0.24,
              decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(size)),
            ),
          ),
        ),
      Positioned(
        left: at.dx - size / 2,
        top: at.dy - size / 2 - lift * size * 0.3,
        child: Container(
          decoration: glow
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(size * 0.3),
                  boxShadow: [
                    BoxShadow(color: Toon.yellow.withValues(alpha: 0.75), blurRadius: 20, spreadRadius: 2),
                  ],
                )
              : null,
          child: RepaintBoundary(
            child: CustomPaint(size: Size.square(size), painter: CubePainter(turn, color ?? Toon.cardFace)),
          ),
        ),
      ),
    ];
  }
}

/// Swipe up (or tap) to roll: wraps the dice area, says so with a hint
/// that bobs while [enabled].
class SwipeToRoll extends StatelessWidget {
  const SwipeToRoll({super.key, required this.enabled, required this.onRoll, required this.child, this.hint});

  final bool enabled;
  final VoidCallback onRoll;
  final Widget child;

  /// Under the dice while you can roll ("Swipe up to roll").
  final String? hint;

  // Your throw: one tap of the phone, as for any move you make.
  void _roll() {
    Haptics.tap();
    onRoll();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: enabled ? _roll : null,
    onVerticalDragEnd: enabled
        ? (d) {
            if ((d.primaryVelocity ?? 0) < -150) _roll();
          }
        : null,
    child: Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        child,
        if (enabled && hint != null) Positioned(bottom: -4, child: IgnorePointer(child: SwipeHint(hint!))),
      ],
    ),
  ).clickable;
}

/// "Swipe up to roll": bobs a few times, then rests.
class SwipeHint extends StatefulWidget {
  const SwipeHint(this.text, {super.key, this.space = false});

  final String text;

  /// Space rolls too (on a desktop the hint says so).
  final bool space;

  @override
  State<SwipeHint> createState() => SwipeHintState();
}

class SwipeHintState extends State<SwipeHint> with SingleTickerProviderStateMixin {
  // Bobs a few times, then rests (it's still there).
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat(count: 3);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, child) =>
          Transform.translate(offset: Offset(0, -sin(_c.value * pi) * 6), child: child),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.keyboard_double_arrow_up_rounded, color: Colors.white, size: 18),
            const SizedBox(width: 4),
            Text(
              // A desktop: no swiping there (and Space where it rolls).
              Desktop.hints && widget.space
                  ? widget.text.replaceFirst(RegExp(r'^Swipe up( or tap)?'), 'Click or press Space')
                  : Desktop.words(widget.text),
              style: Toon.text(14, weight: FontWeight.w700, color: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The bank's total, counting up (or crashing to zero) when it changes.
class BankTotal extends StatelessWidget {
  const BankTotal({
    super.key,
    required this.value,
    this.size = 44,
    this.color = Colors.white,
    this.glow = false,
  });

  final int value;
  final double size;
  final Color color;

  /// A hot glow around the number (the high stages).
  final bool glow;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value.toDouble()),
    duration: const Duration(milliseconds: 600),
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => Text(
      '${v.round()}',
      style: Toon.text(size, weight: FontWeight.w700, color: color).copyWith(
        shadows: glow
            ? const [Shadow(color: Ember.flame, blurRadius: 18), Shadow(color: Ember.orange, blurRadius: 6)]
            : null,
      ),
    ),
  );
}

/// What a roll did, said big: "+70!", "DOUBLED!", "SEVEN! Bank's gone".
(String, Color, bool)? rollReaction(BankRoll r, {int danger = 300}) => switch (r.kind) {
  BankRollKind.safeSeven => ('Lucky 7! +70', Toon.green, false),
  BankRollKind.doubled => (
    r.after >= danger * 2 ? 'DOUBLED! ${r.after}!' : 'Doubles! ×2',
    Toon.yellow,
    r.after >= danger * 2,
  ),
  BankRollKind.bust => (
    r.before >= danger ? 'SEVEN! ${r.before} gone!' : 'Seven! Round over',
    Toon.red,
    r.before >= danger,
  ),
  // In the safe rolls doubles are just a total.
  BankRollKind.add => null,
};

/// A word popping over the dice, bigger for the big moments; a seven at
/// high stakes shakes.
class RollPop extends StatelessWidget {
  const RollPop({super.key, required this.text, required this.color, this.big = false, this.shake = false});

  final String text;
  final Color color;
  final bool big;
  final bool shake;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: big ? 2000 : 1400),
    builder: (context, t, _) {
      if (t >= 1) return const SizedBox.shrink();
      final grow = Curves.elasticOut.transform((t / 0.4).clamp(0, 1));
      final dx = shake && t < 0.5 ? sin(t * 60) * 10 * (0.5 - t) * 2 : 0.0;
      return Center(
        child: Opacity(
          opacity: t < 0.8 ? 1 : (1 - t) / 0.2,
          child: Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.rotate(
              angle: big ? -0.05 : 0,
              child: Transform.scale(
                scale: (0.3 + 0.7 * grow) * (big ? 1.5 : 1),
                child: ToonBox(
                  color: color,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    text,
                    style: Toon.text(24, weight: FontWeight.w700, color: Toon.on(color)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// A red flash over everything (a seven at high stakes).
class Flash extends StatelessWidget {
  const Flash({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.5, end: 0),
      duration: const Duration(milliseconds: 700),
      builder: (context, t, _) => ColoredBox(color: color.withValues(alpha: t)),
    ),
  );
}

/// "Safe: 2 rolls left" / "Danger: a 7 ends it".
Widget safetyChip(BankGame g) {
  final left = bankSafeRolls - g.rolls;
  final safe = left > 0;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: safe ? Toon.green : Toon.red,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Toon.inkLight, width: 2),
    ),
    child: Text(
      safe ? 'Safe · ${left == 1 ? '1 roll' : '$left rolls'} left' : 'Danger · a 7 ends it',
      style: Toon.text(13, weight: FontWeight.w700, color: Toon.on(safe ? Toon.green : Toon.red)),
    ),
  );
}

/// How tense the round is, by the bank (nothing in the safe rolls): 0 calm
/// up to 6 at 4000+.
int bankStage(BankGame g) => g.roundOver ? 0 : bankStageFor(g.bank, safe: g.safe);

int bankStageFor(int bank, {required bool safe}) =>
    safe ? 0 : bankStages.lastIndexWhere((at) => bank >= at) + 1;

/// Where each stage starts.
const bankStages = [150, 300, 600, 1000, 2000, 4000];

/// What a stage is called (none for the calm ones).
String? bankStageName(int stage) => switch (stage) {
  3 => 'Getting hot',
  4 => 'On fire',
  5 => 'Inferno',
  >= 6 => 'MELTDOWN',
  _ => null,
};

/// The fire as the bank gets hot: the number's glow, the table's pulse, the sparks.
abstract final class Ember {
  static const flame = Color(0xFFFF4A1A);
  static const orange = Color(0xFFFF8A00);
  static const hot = Color(0xFFFF5A1F);
  static const alarm = Color(0xFFFF2E3A);
  static const spark = Color(0xFFFFD54A);
}

/// The table's colour at each stage: purple warming to red, then a deep
/// crimson, then nearly black.
Color bankStageColor(int stage) => switch (stage) {
  0 => Toon.purple,
  1 => Color.lerp(Toon.purple, Toon.red, 0.18)!,
  2 => Color.lerp(Toon.purple, Toon.red, 0.35)!,
  3 => Color.lerp(Toon.purple, Toon.red, 0.6)!,
  4 => const Color(0xFFB0222C),
  5 => const Color(0xFF7A101C),
  _ => const Color(0xFF3A0610),
};

/// The bank's colour as it grows.
Color bankStageInk(int stage) => switch (stage) {
  <= 1 => Colors.white,
  2 => const Color(0xFFFFF1B8),
  3 || 4 => Toon.yellow,
  _ => const Color(0xFFFFB347),
};

/// The table behind a round of Bank!: its colour follows [stage]; from
/// stage 3 the edges glow and pulse (faster as it climbs, a heartbeat at
/// 5+), and embers rise at 5+.
class DramaBackdrop extends StatefulWidget {
  const DramaBackdrop({super.key, required this.stage, required this.child});

  final int stage;
  final Widget child;

  @override
  State<DramaBackdrop> createState() => _DramaBackdropState();
}

class _DramaBackdropState extends State<DramaBackdrop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(DramaBackdrop old) {
    super.didUpdateWidget(old);
    if (old.stage != widget.stage) _sync();
  }

  void _sync() {
    final s = widget.stage;
    if (s < 3) {
      _c.stop();
      _c.value = 0;
      return;
    }
    _c.duration = Duration(
      milliseconds: switch (s) {
        3 => 1800,
        4 => 1300,
        5 => 1000,
        _ => 750,
      },
    );
    _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: bankStageColor(widget.stage)),
    duration: const Duration(milliseconds: 700),
    builder: (context, color, child) => ColoredBox(color: color!, child: child),
    child: Stack(
      children: [
        if (widget.stage >= 3)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(child: CustomPaint(painter: _HeatPainter(_c, widget.stage))),
            ),
          ),
        widget.child,
      ],
    ),
  );
}

class _HeatPainter extends CustomPainter {
  _HeatPainter(this.t, this.stage) : super(repaint: t);

  final Animation<double> t;
  final int stage;

  /// 0..1: one beat (two at 5+: a heartbeat).
  double get _beat {
    final v = t.value;
    double thump(double at) {
      final d = (v - at) / 0.18;
      return d < 0 || d > 1 ? 0 : sin(d * pi);
    }

    return stage >= 5 ? max(thump(0), thump(0.26) * 0.7) : sin(v * pi);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final strength = switch (stage) {
      3 => 0.28,
      4 => 0.42,
      5 => 0.58,
      _ => 0.72,
    };
    final glow = stage >= 5 ? Ember.hot : Ember.alarm;
    final a = strength * (0.55 + 0.45 * _beat);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.85,
          colors: [
            glow.withValues(alpha: 0),
            glow.withValues(alpha: a * 0.35),
            glow.withValues(alpha: a),
          ],
          stops: const [0.45, 0.8, 1],
        ).createShader(rect),
    );
    if (stage < 5) return;
    // Embers drifting up, more at a meltdown.
    final n = stage >= 6 ? 34 : 18;
    final rng = Random(7);
    for (var i = 0; i < n; i++) {
      final x = rng.nextDouble(), speed = 0.6 + rng.nextDouble() * 0.8, phase = rng.nextDouble();
      final u = (t.value * speed + phase) % 1;
      final p = Offset(size.width * x + sin((u + phase) * 2 * pi) * 14, size.height * (1.05 - u * 1.1));
      final r = 1.5 + rng.nextDouble() * 2.5;
      canvas.drawCircle(
        p,
        r,
        Paint()..color = Color.lerp(Ember.spark, Ember.flame, u)!.withValues(alpha: (1 - u) * 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(_HeatPainter old) => old.stage != stage;
}

/// The stage under the bank: flames and a name ("On fire").
Widget bankStageTag(int stage) {
  final name = bankStageName(stage);
  if (name == null) return const SizedBox(height: 22);
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < stage - 2; i++)
        Icon(Icons.local_fire_department_rounded, size: 20, color: bankStageInk(stage)),
      const SizedBox(width: 4),
      Text(
        name,
        style: Toon.text(stage >= 6 ? 18 : 15, weight: FontWeight.w700, color: bankStageInk(stage)),
      ),
    ],
  );
}
