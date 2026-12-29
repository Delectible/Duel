import 'dart:math';

import '../study.dart';
import 'goofspiel.dart';

/// What the bots pick up about how one player bids at Goofspiel
/// ([StudyNotes.recent]): for each bid, how big the prize was among those
/// left, and how big their card was among theirs. Every bid is public once
/// it's turned over.
abstract final class GopsStudy {
  /// The bids kept: about six games' worth, the latest counting most.
  static const keep = 66;

  /// Places are kept in twelfths (0 = lowest, 12 = highest), as one number:
  /// prize * 13 + card, and 169 more for a game's first bid.
  static const _opening = 169;

  /// [before] with [g] (finished) added: how seat [player] bid.
  static StudyNotes learn(StudyNotes before, Goofspiel g, {int player = 0}) {
    final n = before.copy()..next();
    final hand = [for (var v = 1; v <= 13; v++) v], unseen = {...hand};
    for (final (i, r) in g.history.indexed) {
      unseen.remove(r.prizes.last);
      // The last card is no choice; two hardly.
      if (hand.length > 2) {
        final f = hand.indexOf(r.bids[player]) / (hand.length - 1);
        n.recent.add(
          (place([...unseen], r.worth) * 12).round() * 13 + (f * 12).round() + (i == 0 ? _opening : 0),
        );
      }
      hand.remove(r.bids[player]);
    }
    if (n.recent.length > keep) n.recent.removeRange(0, n.recent.length - keep);
    return n;
  }

  /// How a pot of [worth] ranks against the prizes to come (0 .. 1).
  static double place(List<int> unseen, int worth) {
    if (unseen.isEmpty) return 1;
    return min(1, unseen.where((v) => v < worth).length / unseen.length);
  }

  // --- What the bots do with it -------------------------------------------------

  static double _bump(double d, double s) => exp(-d * d / (2 * s * s));

  /// How likely each card of their [hand] (low to high) is for a prize in
  /// place [q]: [usual], bent towards how they've bid for prizes like it.
  static List<double> mix(
    StudyNotes n,
    List<int> hand,
    double q,
    List<double> usual, {
    bool opening = false,
  }) {
    if (hand.length < 2 || n.recent.isEmpty) return usual;
    final w = List.filled(hand.length, 0.0);
    var like = 0.0;
    for (final (i, code) in n.recent.indexed) {
      final first = code >= _opening, c = first ? code - _opening : code;
      final p = c ~/ 13 / 12, f = c % 13 / 12;
      // Older ones count less; one like this prize, more; openings for an
      // opening.
      var much = pow(0.98, n.recent.length - 1 - i) * _bump(p - q, 0.13);
      if (opening) much *= first ? 3 : 0.7;
      if (much < 0.01) continue;
      like += much;
      // How far from the prize's own place they went.
      final at = f + (q - p) * 0.8;
      var sum = 0.0;
      final x = [for (var k = 0; k < hand.length; k++) _bump(k / (hand.length - 1) - at, 0.06) + 1e-4];
      for (final v in x) {
        sum += v;
      }
      for (var k = 0; k < hand.length; k++) {
        w[k] += much * x[k] / sum;
      }
    }
    // Plenty to go on before it outweighs the usual.
    final share = like / (like + 12);
    return [
      for (var k = 0; k < hand.length; k++) (1 - share) * usual[k] + (like == 0 ? 0 : share * w[k] / like),
    ];
  }

  /// One card's place for a prize in place [q], drawn from how they've bid
  /// before (null: nothing to go on, this time).
  static double? draw(StudyNotes n, double q, Random rng) {
    if (n.recent.isEmpty || rng.nextInt(n.recent.length + 30) >= n.recent.length) return null;
    // A few tries for one like it.
    for (var i = 0; i < 4; i++) {
      final code = n.recent[rng.nextInt(n.recent.length)] % _opening;
      final p = code ~/ 13 / 12;
      if ((p - q).abs() < 0.2) return (code % 13 / 12 + (q - p)).clamp(0.0, 1.0);
    }
    return null;
  }

  /// The one thing most worth saying about them, or null when nothing
  /// stands out yet.
  static String? words(StudyNotes n) {
    // Per kind of prize: how far their card's place was off the prize's.
    final off = {
      for (final k in const ['small', 'middle', 'big', 'open']) k: <double>[],
    };
    var spot = 0;
    for (final code in n.recent) {
      final first = code >= _opening, c = first ? code - _opening : code;
      final p = c ~/ 13 / 12, f = c % 13 / 12;
      off[p < 0.34 ? 'small' : (p < 0.67 ? 'middle' : 'big')]!.add(f - p);
      if (first) off['open']!.add(f);
      if ((f - p).abs() < 0.1) spot++;
    }
    if (n.recent.length < 20) return null;
    final said = <(double, String)>[];
    void say(double sure, String text) {
      if (sure >= 2.5) said.add((sure, text));
    }

    (double, double) sure(String k) {
      final v = off[k]!;
      if (v.length < 5) return (0, 0);
      final m = v.reduce((a, b) => a + b) / v.length;
      final sq = v.fold(0.0, (s, x) => s + (x - m) * (x - m)) / v.length;
      return (m, sqrt(v.length) / sqrt(sq + 0.01));
    }

    final (small, s) = sure('small');
    if (small > 0.32) say((small - 0.2) * s, 'You spend big cards on small prizes.');
    final (big, b) = sure('big');
    if (big < -0.5) say((-0.35 - big) * b, 'You hold back on the biggest prizes.');
    final (middle, m) = sure('middle');
    if (middle > 0.15) say((middle - 0.08) * m, 'You bid high for the middle prizes.');
    if (middle < -0.3) say((-0.2 - middle) * m, 'You let the middle prizes go cheaply.');
    final (open, o) = sure('open');
    if (open > 0.72) say((open - 0.6) * o, 'You open with a high card.');
    if (open < 0.2 && off['open']!.length >= 5) {
      say((0.4 - open) * o, 'You open with a low card.');
    }
    final hits = spot / n.recent.length;
    if (hits > 0.6) {
      say((hits - 0.35) * sqrt(n.recent.length) * 2, 'You bid each card on the prize that matches it.');
    }
    if (said.isEmpty) return null;
    return said.reduce((a, b) => b.$1 > a.$1 ? b : a).$2;
  }
}
