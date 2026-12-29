import 'dart:math';

import '../cards.dart';
import 'blackjack.dart';

/// What each move is worth, in bets (+0.2: wins a fifth of the bet on
/// average): worked out card by card from a shoe that never runs down,
/// leaned to 10s and Aces by the count. Close enough to the true shoe to
/// tell a slip that costs a crumb from one that costs half a bet.
class BjValue {
  BjValue._(int count, this._up, this._hitSoft17)
    : _p = [
        for (var v = 0; v <= 11; v++)
          // One more on the count: half a high card more in each deck, half
          // a low one less.
          (v < 2
                  ? 0
                  : v == 10
                  ? 4 / 13
                  : 1 / 13) *
              (1 +
                  (v >= 10
                      ? count / 40
                      : v <= 6
                      ? -count / 40
                      : 0)),
      ] {
    _dealer = _dealerEnds();
  }

  static final _made = <int, BjValue>{};

  /// Against [up], with the true count at [count].
  factory BjValue(PlayingCard up, {double count = 0, bool hitSoft17 = false}) {
    final c = count.round().clamp(-8, 8), d = bjValue(up);
    return _made[(c + 8) * 32 + d * 2 + (hitSoft17 ? 1 : 0)] ??= BjValue._(c, d, hitSoft17);
  }

  final int _up;
  final bool _hitSoft17;

  /// The chance of each card's worth (2 to 11).
  final List<double> _p;

  /// The dealer's end: 17 to 21, and bust at 0 (no blackjack: the dealer
  /// has looked).
  late final List<double> _dealer;
  final _best = <int, double>{};

  static (int, bool) _add(int total, bool soft, int v) {
    var t = total + v, aces = (soft ? 1 : 0) + (v == 11 ? 1 : 0);
    while (t > 21 && aces > 0) {
      t -= 10;
      aces--;
    }
    return (t, aces > 0);
  }

  List<double> _dealerEnds() {
    final ends = List.filled(22, 0.0);
    void go(int total, bool soft, double p, bool first) {
      if (!first && (total > 17 || (total == 17 && !(soft && _hitSoft17)))) {
        ends[total > 21 ? 0 : total] += p;
        return;
      }
      final no = !first
          ? 0
          : _up == 11
          ? 10
          : _up == 10
          ? 11
          : 0;
      final rest = 1 - (no == 0 ? 0 : _p[no]);
      for (var v = 2; v <= 11; v++) {
        if (v == no) continue;
        final (t, s) = _add(total, soft, v);
        go(t, s, p * _p[v] / rest, false);
      }
    }

    go(_up, _up == 11, 1, true);
    return ends;
  }

  double _stand(int total) {
    if (total > 21) return -1;
    var ev = _dealer[0];
    for (var d = 17; d <= 21; d++) {
      ev += _dealer[d] * (total > d ? 1 : (total == d ? 0 : -1));
    }
    return ev;
  }

  double _hit(int total, bool soft) {
    var ev = 0.0;
    for (var v = 2; v <= 11; v++) {
      final (t, s) = _add(total, soft, v);
      ev += _p[v] * _on(t, s);
    }
    return ev;
  }

  /// Playing on as well as can be, hits and stands only.
  double _on(int total, bool soft) => total > 21
      ? -1
      : total == 21
      ? _stand(21)
      : _best[total * 2 + (soft ? 1 : 0)] ??= max(_stand(total), _hit(total, soft));

  double _double(int total, bool soft) {
    var ev = 0.0;
    for (var v = 2; v <= 11; v++) {
      ev += _p[v] * _stand(_add(total, soft, v).$1);
    }
    return 2 * ev;
  }

  double _split(int v, bool doubles) {
    var ev = 0.0;
    for (var n = 2; n <= 11; n++) {
      final (t, s) = _add(v, v == 11, n);
      ev +=
          _p[n] *
          (v == 11
              ? _stand(t)
              : doubles
              ? max(_on(t, s), _double(t, s))
              : _on(t, s));
    }
    return 2 * ev;
  }

  /// [move]'s worth for [h].
  double of(BjHand h, BjMove move, {bool doubleAfterSplit = true}) => switch (move) {
    BjMove.stand => _stand(h.total),
    BjMove.hit => _hit(h.total, h.soft),
    BjMove.double => _double(h.total, h.soft),
    BjMove.split => _split(bjValue(h.cards.first), doubleAfterSplit),
    BjMove.surrender => -0.5,
  };
}
