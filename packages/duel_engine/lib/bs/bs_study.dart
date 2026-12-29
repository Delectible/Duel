import 'dart:math';

import '../difficulty.dart';
import '../study.dart';
import 'bs.dart';
import 'bs_bot.dart';

/// What the bots pick up about how one player plays BS ([StudyNotes]):
/// their plays that came to light (a call, or a bot picking up the pile),
/// each against how likely a lie it looked to the bot who saw it; and how
/// often they call, against how often a level-headed player does.
class BsStudy {
  BsStudy({this.player = 0});

  final int player;

  /// Their plays on the pile: how likely a lie each looked to every seat.
  final Map<BsPlay, List<double>> _looked = {};
  final List<void Function(StudyNotes n)> _saw = [];

  /// How often a good player calls a play of 1, 2, and 3 cards or more: with
  /// two players, with four (measured: `tool/balance/study.dart usual`), and
  /// one that would win the game.
  static double calls(int count, int players) {
    const two = [0.4, 0.16, 0.09], four = [0.33, 0.28, 0.26];
    final i = min(count, 3) - 1, many = ((players - 2) / 2).clamp(0.0, 1.0);
    return two[i] + (four[i] - two[i]) * many;
  }

  static const last = 0.95;

  /// How full the hand was that a play came out of.
  static String hand(int cards) => cards <= 3 ? 'few' : (cards <= 7 ? 'some' : 'many');

  static String _claim(int count) => count == 1 ? 'one' : 'more';

  /// Cards just went down in [g] (nobody has answered yet).
  void played(BsGame g) {
    final play = g.last;
    if (g.phase != BsPhase.answer || play == null || play.player != player) return;
    _looked[play] = [
      for (var p = 0; p < g.players; p++)
        p == player ? 0 : BsBot(me: p, difficulty: Difficulty.extraHard).lieOdds(g),
    ];
  }

  /// The last play in [g] has just been answered by everyone. [left]: the
  /// cards its player had left.
  void resolved(BsResolved e, {required int left, required int players}) {
    final by = e.play.player;
    if (by != player) {
      final key = left == 0 ? 'last' : '${min(e.play.count, 3)}';
      final usual = left == 0 ? last : calls(e.play.count, players);
      final did = e.callers.contains(player) ? 1.0 : 0.0;
      _saw.add((n) => n.saw('call.$key', usual, did));
    } else if (e.called) {
      _came(e.play, e.caller!, left);
    }
    if (!e.called) return;
    // The rest of the pile, seen by whoever took it.
    if (e.taker != player) {
      for (final p in e.taken.take(e.taken.length - 1)) {
        if (p.player == player) _came(p, e.taker!, _left[p] ?? 9);
      }
    }
    _looked.clear();
    _left.clear();
  }

  final Map<BsPlay, int> _left = {};

  void _came(BsPlay play, int seer, int left) {
    final looked = _looked[play];
    if (looked == null) return;
    // Proof teaches nothing.
    final odds = looked[seer];
    if (odds > 0.98) return;
    final lied = play.honest ? 0.0 : 1.0;
    final from = hand(left + play.count), claim = _claim(play.count);
    _saw.add(
      (n) => n
        ..saw('lie', odds, lied)
        ..saw('lie.$from', odds, lied)
        ..saw('lie.$claim', odds, lied),
    );
  }

  /// Follows [g] through what's just happened, whoever's move it was (call
  /// it after every play and answer).
  void follow(BsGame g) {
    for (; _at < g.events.length; _at++) {
      switch (g.events[_at]) {
        case BsPlayed(:final play):
          _left[play] = _held = g.hands[play.player].length;
          played(g);
        case BsResolved() && final e:
          resolved(e, left: _held, players: g.players);
        case BsBooked() || BsFed() || BsWon():
          break;
      }
    }
  }

  var _at = 0, _held = 0;

  /// [before] with this game added.
  StudyNotes learn(StudyNotes before) {
    final n = before.copy()..next();
    for (final f in _saw) {
      f(n);
    }
    return n;
  }

  // --- What the bots do with it -------------------------------------------------

  /// How many times likelier than anyone's their play is a lie: [count]
  /// cards out of a hand of [cards].
  static double lies(StudyNotes n, {required int cards, required int count}) {
    final all = n.lean('lie', trust: 4);
    final from = n.lean('lie.${hand(cards)}', trust: 3, from: all);
    final claim = n.lean('lie.${_claim(count)}', trust: 3, from: all);
    return (from * claim / all).clamp(0.15, 6.0);
  }

  /// How much more (or less) often than anyone they call [count] cards
  /// ([won]: a play that would win).
  static double eager(StudyNotes n, {required int count, bool won = false}) {
    if (won) return n.lean('call.last', trust: 2).clamp(0.0, 1.1);
    // All their calls together, then this many cards.
    var expected = 4.0, did = 4.0;
    for (final k in const ['1', '2', '3']) {
      expected += n.seen('call.$k') * n.usual('call.$k');
      did += n.seen('call.$k') * n.rate('call.$k');
    }
    return n.lean('call.${min(count, 3)}', trust: 4, from: did / expected).clamp(0.05, 4.0);
  }

  /// The one thing most worth saying about them, or null when nothing
  /// stands out yet.
  static String? words(StudyNotes n) {
    final said = <(double, String)>[];
    void say(double sure, String text) {
      if (sure >= 2) said.add((sure, text));
    }

    // How far [key] is off what's usual, in standard errors.
    double off(String key) {
      final seen = n.seen(key), u = n.usual(key).clamp(0.05, 0.95);
      return seen < 5 ? 0 : (n.rate(key) - u) * sqrt(seen) / sqrt(u * (1 - u));
    }

    // Lies by how many cards were left: the most against the rest.
    const hands = {
      'few': 'You bluff most with three cards or fewer left.',
      'some': 'You bluff most with four to seven cards left.',
      'many': 'You bluff most while your hand is still big.',
    };
    final all = n.seen('lie');
    for (final MapEntry(key: h, value: text) in hands.entries) {
      final here = n.seen('lie.$h'), rest = all - here;
      if (here < 5 || rest < 5) continue;
      final a = n.rate('lie.$h'), b = (n.rate('lie') * all - a * here) / rest;
      final p = n.rate('lie').clamp(0.1, 0.9);
      if (a > 0.5 && a - b > 0.2 && a > n.usual('lie.$h') + 0.1) {
        say((a - b) / sqrt(p * (1 - p) * (1 / here + 1 / rest)), text);
      }
    }
    if (n.rate('lie.more') > 0.4) say(off('lie.more'), 'When you put down two or more, it\'s often a lie.');
    if (n.rate('lie.more') < 0.05) say(-off('lie.more'), 'When you say two or more, you mean it.');
    if (n.rate('lie') > n.usual('lie') * 1.4) say(off('lie'), 'You lie more than most.');
    if (n.rate('lie') < n.usual('lie') * 0.4) say(-off('lie'), 'You lie less than most.');
    var seen = 0.0, usual = 0.0, did = 0.0;
    for (final k in const ['1', '2', '3']) {
      final s = n.seen('call.$k');
      seen += s;
      usual += s * n.usual('call.$k');
      did += s * n.rate('call.$k');
    }
    if (seen >= 25) {
      final sure = (did - usual) / sqrt(usual * (1 - usual / seen));
      if (did < usual * 0.6) say(-sure, 'You hardly ever call BS.');
      if (did > usual * 1.5) say(sure, 'You call BS more than most.');
    }
    if (n.seen('call.last') >= 3 && n.rate('call.last') < 0.5) {
      say(-off('call.last') + 1, 'You let people get away with their last card.');
    }
    if (said.isEmpty) return null;
    return said.reduce((a, b) => b.$1 > a.$1 ? b : a).$2;
  }
}
