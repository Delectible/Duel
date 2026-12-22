/// How often a phone at a shared table (cash, Blackjack) tells the
/// referee it's still there.
///
/// It used to be every few seconds, which was most of a table's calls and
/// writes. What the referee needs to know is only whether the person it's
/// waiting on is there, so now a phone checks in every [slow] seconds,
/// says so (`beat`), and shows up within [showUp] of the table starting to
/// wait on it if the person hasn't moved by then (the referee's
/// `Presence.showUp` is how long it waits for that). Steps that fall due
/// are still asked for when they're due, by every phone.
///
/// Back to the old way ([fast], no `beat`) whenever that can't be relied
/// on: a referee that doesn't answer `beats` (an older one), or a listener
/// that has gone deaf (the phone hears of its turn only by asking, so it
/// asks often).
class TableBeat {
  /// The referee's last answer said it understands `beat`.
  bool known = false;

  var _pollWon = 0;

  /// The table's news is coming only from asking: the listener has
  /// missed it twice running.
  bool get deaf => _pollWon >= 2;

  bool get slowNow => known && !deaf;

  /// Seconds between check-ins now.
  int get every => slowNow ? slow : fast;

  /// What to send as `beat` (null: the old way).
  int? get beat => slowNow ? slow : null;

  static const slow = 20, fast = 5;

  /// Shows up this long into a wait on this phone (ms).
  static const showUp = 5000;

  /// The listener brought the table.
  void live() => _pollWon = 0;

  /// A tick's answer: [news] if it was newer than what the listener had
  /// brought.
  void answered(Map<String, Object?> d, {required bool news}) {
    known = d['beats'] == 1;
    if (news) _pollWon++;
  }
}
