/// A light limit on how fast one player may call the referee (1.13): a
/// token bucket each, in this instance's memory (no reads, no writes).
/// [burst] calls at once and [perSecond] after that is far more than play
/// needs (a busy table is a call every second or two; an app starting up,
/// a dozen at once), and enough to keep a script from running up the bill.
/// Over it, the call is turned down calmly (429) and works again a moment
/// later.
class RateLimit {
  RateLimit({this.burst = 240, this.perSecond = 4, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// The switch.
  static bool on = true;

  final int burst;
  final double perSecond;
  final DateTime Function() _clock;
  final _buckets = <String, (double tokens, int at)>{};

  /// How many players it remembers before forgetting the idle ones.
  static const remembered = 20000;

  /// May [uid] call now? (Counts the call.)
  bool allow(String uid) {
    if (!on) return true;
    final now = _clock().millisecondsSinceEpoch;
    final was = _buckets[uid];
    var tokens = was == null ? burst.toDouble() : was.$1 + (now - was.$2) / 1000 * perSecond;
    if (tokens > burst) tokens = burst.toDouble();
    if (tokens < 1) {
      _buckets[uid] = (tokens, now);
      return false;
    }
    _buckets[uid] = (tokens - 1, now);
    if (_buckets.length > remembered) {
      // Full buckets are players who've been away: nothing to remember.
      _buckets.removeWhere((_, b) => b.$1 + (now - b.$2) / 1000 * perSecond >= burst);
    }
    return true;
  }
}
