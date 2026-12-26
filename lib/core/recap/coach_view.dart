import 'package:flutter/material.dart';

import '../account/account.dart';
import '../theme/desktop.dart';
import '../theme/sheet.dart';
import '../theme/toon.dart';
import 'coaching.dart';
import 'recap.dart';

/// Improve your game, the same for every game: how the last thing to try
/// went, the one thing to work on next, what went well, your numbers
/// against a good player's and your own, then the rest. [best] and
/// [worst]: the game's own best and worst moment (poker's hands).
Future<void> showTips(BuildContext context, GameRecap r, {String? best, String? worst}) =>
    showToonSheet<void>(
      context,
      builder: (context) => _Coach(r, best: best, worst: worst),
    );

class _Coach extends StatefulWidget {
  const _Coach(this.r, {this.best, this.worst});

  final GameRecap r;
  final String? best, worst;

  @override
  State<_Coach> createState() => _CoachState();
}

class _CoachState extends State<_Coach> {
  late final GameRecap r = widget.r;
  late final Coaching c = r.coaching;
  var _rest = false;

  /// What your games so far say, beyond this one.
  late final List<CoachTip> _overall = () {
    final record = AccountScope.maybeRead(context)?.notebook.record(r.gameId) ?? PlayRecord();
    if (r.you == null || r.notes == null || record.played < 3) return const <CoachTip>[];
    final said = {for (final t in r.tips) t.title, ?c.next?.title};
    return [
      for (final t in r.notes!.tips(record.traits, players: r.size, won: record.won * 2 >= record.played))
        if (!t.good && !said.contains(t.title)) t,
    ];
  }();

  @override
  Widget build(BuildContext context) {
    final rest = [...c.more, ..._overall];
    final main = <Widget>[
      if (c.check case final k?) _Check(k),
      if (c.next case final n?)
        _Next(n)
      else if (c.clean)
        const _Note(
          key: Key('all good'),
          icon: Icons.verified_rounded,
          color: Toon.green,
          title: 'Nothing to fix',
          text: 'Everything was where it should be this game. Keep it up.',
        ),
      if (widget.best != null || widget.worst != null) ...[
        const _Heading('Hand of the game'),
        if (widget.best case final b?)
          _Note(
            key: const Key('best hand'),
            icon: Icons.thumb_up_alt_rounded,
            color: Toon.green,
            title: 'Your best',
            text: b,
          ),
        if (widget.worst case final w?)
          _Note(
            key: const Key('worst hand'),
            icon: Icons.replay_rounded,
            color: Toon.orange,
            title: 'One to take back',
            text: w,
          ),
      ],
      if (c.well.isNotEmpty) ...[
        const _Heading('What went well'),
        for (final t in c.well)
          _Note(icon: Icons.thumb_up_alt_rounded, color: Toon.green, title: t.title, text: t.text),
      ],
    ];
    final side = <Widget>[
      if (c.reads.isNotEmpty) ...[
        _Heading(
          'Your numbers',
          trailing: c.counted < 2 || c.onTarget == 0 ? null : '${c.onTarget} of ${c.counted} on target',
        ),
        _Numbers(c.reads),
      ],
      if (rest.isNotEmpty) ...[
        const SizedBox(height: 10),
        Tappable(
          key: const Key('more tips'),
          onTap: () => setState(() => _rest = !_rest),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${rest.length} more ${rest.length == 1 ? 'tip' : 'tips'}',
                    style: Toon.text(16, weight: FontWeight.w800),
                  ),
                ),
                AnimatedRotation(
                  turns: _rest ? 0.5 : 0,
                  duration: Motion.of(Motion.normal),
                  child: Icon(Icons.expand_more_rounded, color: Toon.fg),
                ),
              ],
            ),
          ),
        ),
        Fold(
          child: !_rest
              ? null
              : Column(
                  children: [
                    for (final t in rest)
                      _Note(icon: Icons.lightbulb_rounded, color: Toon.orange, title: t.title, text: t.text),
                  ],
                ),
        ),
      ],
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final two = box.maxWidth >= 680 && side.isNotEmpty;
        final pad = gutter(box.maxWidth, two ? 980 : 560);
        return ListView(
          key: const Key('tips'),
          padding: EdgeInsets.fromLTRB(pad, 0, pad, 24),
          children: [
            Text('Improve your game', style: Toon.text(24, weight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(
              c.isEmpty && rest.isEmpty
                  ? 'This one was too short to say much. Play on and there\'ll be tips here.'
                  : r.title,
              style: Toon.text(14, weight: FontWeight.w600, color: Toon.muted),
            ),
            const SizedBox(height: 12),
            if (two)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: side),
                  ),
                ],
              )
            else ...[
              ...main,
              ...side,
            ],
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.trailing});

  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: Toon.text(17, weight: FontWeight.w800)),
        ),
        if (trailing case final t?)
          Text(
            t,
            key: const Key('on target'),
            style: Toon.text(13, weight: FontWeight.w700, color: Toon.muted),
          ),
      ],
    ),
  );
}

/// A line or two with an icon, on a card.
class _Note extends StatelessWidget {
  const _Note({super.key, required this.icon, required this.color, required this.title, required this.text});

  final IconData icon;
  final Color color;
  final String title, text;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(12),
    decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Toon.text(15.5, weight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(text, style: Toon.text(13.5, weight: FontWeight.w500).copyWith(height: 1.25)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// How the last thing to try went.
class _Check extends StatelessWidget {
  const _Check(this.k);

  final FocusCheck k;

  @override
  Widget build(BuildContext context) {
    final change = k.was == null || k.was == k.now ? '' : ' From ${k.was} to ${k.now}.';
    return Container(
      key: Key(k.done ? 'focus done' : 'focus not yet'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: Toon.box(k.done ? Toon.green : Toon.card, radius: 14, shadow: 2),
      child: Row(
        children: [
          Icon(
            k.done
                ? Icons.check_circle_rounded
                : k.better
                ? Icons.trending_up_rounded
                : Icons.flag_rounded,
            color: k.done ? Toon.inkLight : (k.better ? Toon.green : Toon.orange),
            size: 26,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  k.done
                      ? 'You did it!'
                      : k.better
                      ? 'Getting there'
                      : 'Not this time',
                  style: Toon.text(15.5, weight: FontWeight.w800, color: k.done ? Toon.inkLight : null),
                ),
                Text(
                  'Last time’s tip: “${k.title}”.$change',
                  style: Toon.text(13.5, weight: FontWeight.w600, color: k.done ? Toon.inkLight : Toon.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one thing to work on: why (your number), then what to try.
class _Next extends StatelessWidget {
  const _Next(this.n);

  final NextStep n;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('next step'),
    margin: const EdgeInsets.only(bottom: 14),
    decoration: Toon.box(Toon.card, radius: 16, shadow: 4),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16 - Toon.outline),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Toon.yellow,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  n.still ? 'Still the one to work on' : 'Work on this next',
                  style: Toon.text(13, weight: FontWeight.w700, color: Toon.inkLight),
                ),
                Text(
                  n.title,
                  key: const Key('next title'),
                  style: Toon.text(21, weight: FontWeight.w800, color: Toon.inkLight),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (n.read case final r?) ...[MeasureBar(r), const SizedBox(height: 10)],
                if (n.text case final t?) ...[
                  Text(t, style: Toon.text(14, weight: FontWeight.w500).copyWith(height: 1.3)),
                  const SizedBox(height: 10),
                ],
                if (n.todo case final t?)
                  Container(
                    key: const Key('next todo'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Toon.blue.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.flag_rounded, color: Toon.blue, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: 'Next game: ',
                                  style: Toon.text(14.5, weight: FontWeight.w800),
                                ),
                                TextSpan(text: t),
                              ],
                            ),
                            style: Toon.text(14.5, weight: FontWeight.w600).copyWith(height: 1.25),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Every number in one card.
class _Numbers extends StatelessWidget {
  const _Numbers(this.reads);

  final List<MeasureRead> reads;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('numbers'),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, r) in reads.indexed) ...[if (i > 0) const SizedBox(height: 14), MeasureBar(r)],
        const SizedBox(height: 10),
        Text(
          reads.any((r) => r.usual != null)
              ? 'Green is where a good player lands. The dot is this game, the line your usual.'
              : 'Green is where a good player lands. The dot is this game.',
          style: Toon.text(12, weight: FontWeight.w500, color: Toon.muted),
        ),
      ],
    ),
  );
}

/// One number: what it was, on a bar with the good part in green, your
/// usual marked on it, and how it compares.
class MeasureBar extends StatelessWidget {
  const MeasureBar(this.read, {super.key});

  final MeasureRead read;

  @override
  Widget build(BuildContext context) {
    final m = read.measure, usual = read.usual;
    final luck = m.weight == 0;
    final trend = usual == null
        ? null
        : switch (read.trend) {
            1 => 'Better than your usual ${m.say(usual)}',
            -1 => 'Your usual is ${m.say(usual)}',
            _ => m.say(usual) == m.say(read.now) ? 'Same as usual' : 'About your usual ${m.say(usual)}',
          };
    return Semantics(
      key: Key('measure ${m.id}'),
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(m.label, style: Toon.text(14, weight: FontWeight.w700)),
              ),
              const SizedBox(width: 8),
              Text(m.say(read.now), style: Toon.text(17, weight: FontWeight.w800)),
              const SizedBox(width: 4),
              Icon(
                read.good
                    ? Icons.check_circle_rounded
                    : luck
                    ? Icons.casino_rounded
                    : Icons.error_rounded,
                size: 18,
                color: read.good ? Toon.green : (luck ? Toon.muted : Toon.orange),
              ),
            ],
          ),
          const SizedBox(height: 4),
          RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Motion.of(const Duration(milliseconds: 600)),
              curve: Motion.ease,
              builder: (context, t, _) => CustomPaint(
                size: const Size.fromHeight(20),
                painter: _BarPainter(read, t, dark: Toon.dark),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text(
                'Good: ${m.target}${luck ? ' (mostly luck)' : ''}',
                style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
              ),
              if (trend != null)
                Text.rich(
                  TextSpan(
                    children: [
                      if (read.trend > 0)
                        const WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.trending_up_rounded, size: 15, color: Toon.green),
                          ),
                        ),
                      TextSpan(text: trend),
                    ],
                  ),
                  style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.r, this.t, {required this.dark});

  final MeasureRead r;
  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final m = r.measure;
    const h = 10.0, dot = 8.0;
    final mid = size.height / 2;
    // Room for the dot at both ends.
    double x(double v) => dot + (v / m.top).clamp(0.0, 1.0) * (size.width - dot * 2);
    final track = RRect.fromLTRBR(0, mid - h / 2, size.width, mid + h / 2, const Radius.circular(h / 2));
    canvas.drawRRect(track, Paint()..color = Toon.grey);
    // The good part (a single point still shows).
    final from = m.low <= 0 ? 0.0 : x(m.low) - dot, to = m.high >= m.top ? size.width : x(m.high) + dot;
    canvas
      ..save()
      ..clipRRect(track)
      ..drawRect(Rect.fromLTRB(from, 0, to, size.height), Paint()..color = Toon.green)
      ..restore()
      ..drawRRect(
        track,
        Paint()
          ..color = Toon.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    if (r.usual case final u?) {
      final at = x(u);
      canvas.drawLine(
        Offset(at, mid - 9),
        Offset(at, mid + 9),
        Paint()
          ..color = Toon.fg
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
    final start = r.usual ?? 0;
    final c = Offset(x(start + (r.now - start) * t), mid);
    canvas
      ..drawCircle(c, dot, Paint()..color = r.good || m.weight == 0 ? Toon.white : Toon.orange)
      ..drawCircle(
        c,
        dot - 1,
        Paint()
          ..color = Toon.inkLight
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.t != t || old.r != r || old.dark != dark;
}

/// The end screen's way in: what to work on next, by name (and whether you
/// did last time's).
class ImproveTeaser extends StatelessWidget {
  const ImproveTeaser(this.recap, {super.key, this.best, this.worst});

  final GameRecap recap;
  final String? best, worst;

  @override
  Widget build(BuildContext context) {
    // Written down a frame after the card shows: the account says when.
    AccountScope.maybeOf(context);
    final c = recap.coaching;
    final done = c.check?.done ?? false;
    final title = c.next?.title ?? (c.clean ? 'Nothing to fix. See your numbers' : 'Improve your game');
    final over = done
        ? 'You did last time’s tip! Next up:'
        : c.next == null
        ? null
        : c.next!.still
        ? 'Still the one to work on'
        : 'Work on this next';
    return ToonButton(
      key: const Key('improve'),
      color: Toon.card,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      onPressed: () => showTips(context, recap, best: best, worst: worst),
      child: Row(
        children: [
          Icon(
            done || c.clean ? Icons.verified_rounded : Icons.lightbulb_rounded,
            size: 26,
            color: done || c.clean ? Toon.green : Toon.orange,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (over != null)
                  Text(
                    over,
                    style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
                  ),
                Text(
                  title,
                  textAlign: TextAlign.start,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(15.5, weight: FontWeight.w800),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, size: 24, color: Toon.muted),
        ],
      ),
    );
  }
}
