import 'dart:math';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../theme/desktop.dart';
import '../theme/toon.dart';
import 'mastery.dart';
import 'rating.dart';
import 'recap.dart';

/// A game's mastery at a glance, the same mark everywhere: the layer
/// you're on inside a ring of ten, one lit for each layer cleared.
class MasteryRing extends StatelessWidget {
  const MasteryRing(this.mastery, {super.key, required this.color, this.size = 46});

  final Mastery mastery;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: mastery.complete ? 'Mastery complete' : 'Mastery layer ${mastery.layer + 1} of ${Mastery.layers}',
    child: ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _Ring(mastery.layer, color, Toon.grey, Toon.ink),
          child: Center(
            child: mastery.complete
                ? Icon(Icons.workspace_premium_rounded, size: size * 0.56, color: Toon.orange)
                : TextCap(
                    max: 1,
                    child: Text(
                      '${mastery.layer + 1}',
                      style: Toon.text(size * 0.38, weight: FontWeight.w800).copyWith(height: 1),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

class _Ring extends CustomPainter {
  const _Ring(this.lit, this.color, this.empty, this.ink);

  final int lit;
  final Color color, empty, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final wide = size.width * 0.13;
    final rect = (Offset.zero & size).deflate(wide / 2 + 1);
    const n = Mastery.layers, gap = 0.16, each = 2 * pi / n;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;
    for (var i = 0; i < n; i++) {
      final from = -pi / 2 + i * each + gap / 2;
      // Lit ones are outlined, so they read on any card.
      if (i < lit) {
        canvas.drawArc(
          rect,
          from - 0.035,
          each - gap + 0.07,
          false,
          paint
            ..strokeWidth = wide + 2.4
            ..color = ink,
        );
      }
      canvas.drawArc(
        rect,
        from,
        each - gap,
        false,
        paint
          ..strokeWidth = wide
          ..color = i < lit ? color : empty,
      );
    }
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.lit != lit || old.color != color || old.empty != empty || old.ink != ink;
}

/// "Layer 4 of 10", and the title it's worth.
String layerWords(Mastery m) =>
    m.complete ? 'All ${Mastery.layers} layers' : 'Layer ${m.layer + 1} of ${Mastery.layers}';

/// The three things to do on the layer you're on, each with how far it is,
/// under the ring and what clearing it pays. [slim]: only the tasks.
class MasteryTasks extends StatelessWidget {
  const MasteryTasks({
    super.key,
    required this.gameId,
    required this.notes,
    this.color = Toon.yellow,
    this.slim = false,
    this.ink,
    this.faint,
  });

  final String gameId;
  final GameNotes? notes;
  final Color color;
  final bool slim;

  /// The words' colours on a wall that isn't paper (the lounge, the
  /// casino).
  final Color? ink, faint;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final all = notes?.mastery ?? const <List<MasteryTask>>[];
    if (all.isEmpty) return const SizedBox.shrink();
    final m = account.notebook.record(gameId).mastery;
    final title = Mastery.title(m.layer);
    return Column(
      key: const Key('mastery tasks'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!slim)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                MasteryRing(m, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OneLine(
                        title.isEmpty ? 'Mastery' : title,
                        style: Toon.text(17, weight: FontWeight.w800, color: ink).copyWith(height: 1.15),
                      ),
                      Text(
                        m.complete
                            ? 'All ${Mastery.layers} layers cleared. Nothing left to prove.'
                            : layerWords(m),
                        style: Toon.text(13, weight: FontWeight.w500, color: faint ?? Toon.muted),
                      ),
                    ],
                  ),
                ),
                // What these three are worth: the next title and its pips.
                if (!m.complete) ...[
                  const SizedBox(width: 10),
                  TextCap(
                    max: 1.3,
                    child: Column(
                      key: const Key('next layer'),
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Next: ${Mastery.names[m.layer]}',
                          style: Toon.text(13, weight: FontWeight.w800, color: ink).copyWith(height: 1.3),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                          decoration: BoxDecoration(
                            color: Toon.yellow,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '+${account.money(Mastery.rewards[m.layer])}',
                            style: Toon.text(12.5, weight: FontWeight.w800, color: Toon.inkLight),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (!m.complete)
          for (final (i, t) in all[m.layer].indexed) TaskLine(t, done: m.done[i], ink: ink, faint: faint),
      ],
    );
  }
}

/// One task: a tick once it's done, else how far it is.
class TaskLine extends StatelessWidget {
  const TaskLine(this.task, {super.key, required this.done, this.moved = false, this.ink, this.faint});

  final MasteryTask task;
  final int done;

  /// This game moved it (the end card).
  final bool moved;
  final Color? ink, faint;

  @override
  Widget build(BuildContext context) {
    final whole = done >= task.need, faint = this.faint ?? Toon.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            whole ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
            size: 19,
            color: whole ? Toon.green : faint,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              task.text,
              style: Toon.text(
                14,
                weight: moved ? FontWeight.w700 : FontWeight.w500,
                color: whole ? faint : ink ?? Toon.fg,
              ),
            ),
          ),
          if (!whole && task.need > 1) ...[
            const SizedBox(width: 8),
            SizedBox(width: 44, child: ToonMeter(value: done / task.need, height: 9)),
            const SizedBox(width: 6),
            TextCap(
              max: 1.4,
              child: Text(
                '$done/${task.need}',
                style: Toon.text(12.5, weight: FontWeight.w700, color: faint),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The end of a game: what it did for your mastery (only the tasks it
/// moved; a cleared layer gets its banner) and, once ranks are yours, for
/// your rank. Nothing at all when it did neither.
class GameGains extends StatelessWidget {
  const GameGains(this.recap, {super.key});

  final GameRecap recap;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeOf(context);
    final step = recap.mastery;
    final tasks = recap.notes?.mastery ?? const <List<MasteryTask>>[];
    if (account == null) return const SizedBox.shrink();
    final rating = account.notebook.record(recap.gameId).rating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (step != null && step.cleared)
          Container(
            key: const Key('layer cleared'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: Toon.box(Toon.yellow, radius: 12, shadow: 2),
            child: Row(
              children: [
                const Icon(Icons.workspace_premium_rounded, color: Toon.inkLight, size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Layer ${step.layer + 1} cleared: ${Mastery.names[step.layer]}',
                    style: Toon.text(15, weight: FontWeight.w800, color: Toon.inkLight),
                  ),
                ),
                Text(
                  '+${account.money(step.reward)}',
                  style: Toon.text(15, weight: FontWeight.w800, color: Toon.inkLight),
                ),
              ],
            ),
          )
        else if (step != null && step.moved)
          Padding(
            key: const Key('mastery moved'),
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
            child: Column(
              children: [
                for (final (i, t) in tasks[step.layer].indexed)
                  if (step.after[i] > step.before[i]) TaskLine(t, done: step.after[i], moved: true),
              ],
            ),
          ),
        if (account.hasRanks && recap.rankChange != null)
          Padding(
            key: const Key('rank moved'),
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
            child: Row(
              children: [
                Icon(Icons.trending_up_rounded, size: 19, color: Toon.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Your rank', style: Toon.text(14, weight: FontWeight.w700)),
                ),
                RankBadge(rating, change: recap.rankChange!),
              ],
            ),
          ),
      ],
    );
  }
}

/// A rank: the number, and how it just moved. Until it has settled, how
/// many games are left.
class RankBadge extends StatelessWidget {
  const RankBadge(this.rating, {super.key, this.change = 0, this.size = 16});

  final Rating rating;
  final int change;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (!rating.placed) {
      return Text(
        'Settling ${rating.games}/${Ratings.placing}',
        style: Toon.text(size * 0.82, weight: FontWeight.w700, color: Toon.muted),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RollingNumber(
          value: rating.shown,
          format: (v) => '$v',
          style: Toon.text(size, weight: FontWeight.w800),
        ),
        if (change != 0) ...[
          const SizedBox(width: 4),
          Text(
            change > 0 ? '+$change' : '−${-change}',
            style: Toon.text(size * 0.82, weight: FontWeight.w800, color: change > 0 ? Toon.green : Toon.red),
          ),
        ],
      ],
    );
  }
}

/// Where a rank has been lately: a small line, its last point marked.
class RankLine extends StatelessWidget {
  const RankLine(this.past, {super.key, this.color = Toon.teal, this.height = 44});

  final List<int> past;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: RepaintBoundary(child: CustomPaint(painter: _Line([...past], color, Toon.ink))),
  );
}

class _Line extends CustomPainter {
  const _Line(this.past, this.color, this.ink);

  final List<int> past;
  final Color color, ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (past.length < 2) return;
    final low = past.reduce(min), high = past.reduce(max), span = max(40, high - low);
    final mid = (low + high) / 2;
    Offset at(int i) => Offset(
      6 + (size.width - 12) * i / (past.length - 1),
      size.height / 2 - (past[i] - mid) / span * (size.height - 14),
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < past.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    canvas
      ..drawCircle(at(past.length - 1), 5.5, Paint()..color = ink)
      ..drawCircle(at(past.length - 1), 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Line old) => old.past.join() != past.join() || old.color != color || old.ink != ink;
}
