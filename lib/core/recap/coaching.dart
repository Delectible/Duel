import 'dart:math';

import 'recap.dart';

/// What to do about a number that's off: the headline (the same words as
/// the game's own tip about it, where there is one: its text is then shown
/// too) and one thing to try next game.
class Fix {
  const Fix(this.title, this.todo);

  final String title;
  final String todo;
}

/// One number worth watching in a game: some traits over others, with the
/// range a good player's sits in.
class Measure {
  const Measure(
    this.id,
    this.label, {
    required this.of,
    required this.per,
    this.low = 0,
    double? high,
    double? top,
    this.percent = true,
    this.scale = 1,
    this.least = 1,
    this.weight = 1,
    this.tooLow,
    this.tooHigh,
  }) : high = high ?? top ?? 1,
       top = top ?? 1;

  /// Short: it's what the notebook keeps.
  final String id;

  /// "Hands you played".
  final String label;

  /// Trait names, summed ('-name' takes away).
  final List<String> of, per;

  /// The good range, and the end of the bar.
  final double low, high, top;

  /// Shown as "38%", else as a plain number.
  final bool percent;

  /// Times the plain division (traits kept in tenths).
  final double scale;

  /// Fewer of [per] than this in a game says nothing.
  final int least;

  /// How much it matters when it's off (0: only shown, mostly luck).
  final double weight;

  /// What to do when it's off ([Fix]); null: the game's first tip.
  final Fix? tooLow, tooHigh;

  static int _sum(Traits t, List<String> keys) =>
      keys.fold(0, (s, k) => k.startsWith('-') ? s - (t[k.substring(1)] ?? 0) : s + (t[k] ?? 0));

  /// The number in [t], or null if there's too little to go on.
  double? value(Traits t) {
    final n = _sum(t, per);
    return n < max(1, least) ? null : max(0, _sum(t, of)) * scale / n;
  }

  /// Off by less than this reads as the same number.
  double get _slack => percent ? 0.005 : 0.05;

  /// How far [v] is outside the range (0: in it), as a share of the way
  /// from the range to the end of the bar on that side.
  double off(double v) {
    if (v < low - _slack) return ((low - v) / low).clamp(0.0, 1.0);
    if (v > high + _slack) return ((v - high) / max(top - high, _slack)).clamp(0.0, 1.0);
    return 0;
  }

  bool good(double v) => off(v) == 0;

  String say(double v) => percent
      ? '${(v * 100).round()}%'
      : (v - v.round()).abs() < 0.05 || v >= 100
      ? '${v.round()}'
      : v.toStringAsFixed(1);

  /// The good range in words: "38% or less", "15–38%", "none".
  String get target => low <= 0
      ? (high <= 0 ? 'none' : '${say(high)} or less')
      : high >= top
      ? (percent && low >= 0.99 ? 'all of them' : '${say(low)} or more')
      : '${say(low)}–${say(high)}'.replaceFirst('%–', '–');
}

/// A [Measure] in one game, beside your games before it.
class MeasureRead {
  const MeasureRead(this.measure, this.now, this.usual);

  final Measure measure;
  final double now;

  /// Over your games before this one (null: none, or too little).
  final double? usual;

  bool get good => measure.good(now);

  /// This game against your usual: 1 better, -1 worse, 0 about the same.
  int get trend {
    final u = usual;
    if (u == null || (now - u).abs() < (measure.percent ? 0.03 : 0.15)) return 0;
    final a = measure.off(now), b = measure.off(u);
    return (a - b).abs() < 0.03 ? 0 : (a < b ? 1 : -1);
  }
}

/// What you were asked to try, kept in the notebook till a game shows
/// whether you did: a measure and its side ('vpip+': too high), or a tip's
/// title ('t:Take the middle').
class Aim {
  const Aim(this.id, [this.was]);

  final String id;

  /// The number then.
  final double? was;

  bool get isTip => id.startsWith('t:');
  String get key => isTip ? id.substring(2) : id.substring(0, id.length - 1);
  bool get high => id.endsWith('+');

  Object toJson() => was == null ? id : [id, (was! * 1000).round()];

  static Aim? fromJson(Object? j) => switch (j) {
    final String s when s.length > 1 => Aim(s),
    [final String s, final int v] when s.length > 1 => Aim(s, v / 1000),
    _ => null,
  };
}

/// How the last thing to try went this game.
class FocusCheck {
  const FocusCheck(this.title, {required this.done, this.better = false, this.was, this.now});

  final String title;
  final bool done;

  /// Not there yet, but nearer.
  final bool better;

  /// The number then and now, in words.
  final String? was, now;
}

/// The one thing to work on next.
class NextStep {
  const NextStep(this.title, {required this.focus, this.text, this.todo, this.read, this.still = false});

  final String title;
  final Aim focus;

  /// Why, in the game's words.
  final String? text;

  /// One thing to try next game.
  final String? todo;

  /// The number behind it.
  final MeasureRead? read;

  /// It was the last thing to try too.
  final bool still;
}

/// Everything to say about how you played a game: the one thing to work on
/// next, what went well, your numbers, and the rest.
class Coaching {
  const Coaching._({
    required this.next,
    required this.well,
    required this.more,
    required this.reads,
    required this.check,
    required this.highlight,
  });

  final NextStep? next;
  final List<CoachTip> well, more;
  final List<MeasureRead> reads;
  final FocusCheck? check;

  /// The best of your game, in a line or two.
  final CoachTip? highlight;

  /// Numbers that matter (not just luck), and how many are where they
  /// should be.
  int get counted => reads.where((r) => r.measure.weight > 0).length;
  int get onTarget => reads.where((r) => r.measure.weight > 0 && r.good).length;

  /// Nothing to fix, with enough to say so.
  bool get clean => next == null && counted >= 2;

  bool get isEmpty => next == null && well.isEmpty && reads.isEmpty;

  /// [past]: your traits before this game; [asked]: what you were asked to
  /// try in it.
  factory Coaching.of(GameRecap g, {Traits past = const {}, Aim? asked}) {
    final me = g.you, notes = g.notes;
    if (me == null || notes == null) {
      return const Coaching._(next: null, well: [], more: [], reads: [], check: null, highlight: null);
    }
    final tips = g.tips;
    final work = [
      for (final t in tips)
        if (!t.good) t,
    ];
    final reads = [
      for (final m in notes.measures(me.traits, players: g.size))
        if (m.value(me.traits) case final v?) MeasureRead(m, v, m.value(past)),
    ];

    // The number furthest off (what you were already working on first).
    MeasureRead? worst;
    var most = 0.0;
    for (final r in reads) {
      final m = r.measure;
      final off = m.off(r.now);
      if (off == 0 || m.weight == 0) continue;
      if ((r.now > m.high ? m.tooHigh : m.tooLow) == null && work.isEmpty) continue;
      final same = asked != null && !asked.isTip && asked.key == m.id && asked.high == r.now > m.high;
      final score = (0.3 + off) * m.weight * (same ? 1.5 : 1);
      if (score > most) (worst, most) = (r, score);
    }
    NextStep? next;
    if (worst != null) {
      final m = worst.measure, high = worst.now > m.high;
      final fix = high ? m.tooHigh : m.tooLow;
      final tip = fix == null ? work.first : work.where((t) => t.title == fix.title).firstOrNull;
      final id = '${m.id}${high ? '+' : '-'}';
      next = NextStep(
        fix?.title ?? tip!.title,
        focus: Aim(id, worst.now),
        text: tip?.text,
        todo: fix?.todo ?? tip!.todo,
        read: worst,
        still: asked?.id == id,
      );
    } else if (work.firstOrNull case final t?) {
      next = NextStep(
        t.title,
        focus: Aim('t:${t.title}'),
        text: t.text,
        todo: t.todo,
        still: asked?.id == 't:${t.title}',
      );
    }

    // Won or not, what you did well (not just that you won).
    final did = [
      for (final t in notes.tips(me.traits, players: g.size, won: false))
        if (t.good) t,
    ];
    final proud = reads.where((r) => r.good && r.measure.weight > 0 && r.trend > 0).firstOrNull;
    return Coaching._(
      next: next,
      well: [
        for (final t in tips)
          if (t.good) t,
      ],
      more: [
        for (final t in work)
          if (t.title != next?.title) t,
      ],
      reads: reads,
      check: _check(asked, reads, tips),
      highlight:
          did.firstOrNull ??
          (proud == null
              ? null
              : CoachTip(
                  '${proud.measure.label}: ${proud.measure.say(proud.now)}',
                  'Better than your usual ${proud.measure.say(proud.usual!)}.',
                  good: true,
                )),
    );
  }

  static FocusCheck? _check(Aim? asked, List<MeasureRead> reads, List<CoachTip> tips) {
    if (asked == null) return null;
    if (asked.isTip) {
      if (reads.isEmpty && tips.isEmpty) return null;
      return FocusCheck(asked.key, done: !tips.any((t) => !t.good && t.title == asked.key));
    }
    final r = reads.where((r) => r.measure.id == asked.key).firstOrNull;
    // Nothing to tell by this game: it stays to be done.
    if (r == null) return null;
    final m = r.measure, was = asked.was;
    final done = m.good(r.now) || (asked.high ? r.now <= m.high : r.now >= m.low);
    return FocusCheck(
      (asked.high ? m.tooHigh : m.tooLow)?.title ?? m.label,
      done: done,
      better: was != null && m.off(r.now) < m.off(was) - 0.02,
      was: was == null ? null : m.say(was),
      now: m.say(r.now),
    );
  }
}
