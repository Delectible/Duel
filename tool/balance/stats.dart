// Shared bits for the balance harnesses (tool/balance/*.dart).
import 'dart:math';

/// A win-rate tally: [score] can take fractions (shared wins).
class Tally {
  double score = 0;
  int games = 0;

  void add(double s) {
    score += s;
    games++;
  }

  double get rate => games == 0 ? 0 : score / games;

  /// 95% half-width, as a percentage.
  double get ci => games == 0 ? 0 : 196 * sqrt(rate * (1 - rate) / games);

  String show(double fair) =>
      '${(100 * rate).toStringAsFixed(1).padLeft(5)}% ±${ci.toStringAsFixed(1)} '
      '(fair ${(100 * fair).toStringAsFixed(0)}%, ${rate >= fair ? '+' : ''}${(100 * (rate - fair)).toStringAsFixed(1)})';
}

int argInt(List<String> args, int fallback) => args.isEmpty ? fallback : int.parse(args.first);
