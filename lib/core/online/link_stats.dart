/// What the line to the referee has carried this run, for the debug
/// menu's report (Settings, hold About): how many calls, how many needed
/// a second try, how many never got through, how long answers took, and
/// how many live documents the app is listening to right now.
class LinkStats {
  LinkStats();

  static final instance = LinkStats();

  var calls = 0, retried = 0, failed = 0;

  /// Wake-up pings sent (`RefereeHttp.ping`).
  var pings = 0;

  /// Live documents being listened to now, and the most at once.
  var listening = 0, mostListening = 0;

  var _answered = 0, _totalMs = 0, _slowestMs = 0;

  void took(Duration d) {
    _answered++;
    _totalMs += d.inMilliseconds;
    if (d.inMilliseconds > _slowestMs) _slowestMs = d.inMilliseconds;
  }

  void listen() {
    listening++;
    if (listening > mostListening) mostListening = listening;
  }

  void unlisten() => listening--;

  /// One line for the report.
  String get summary {
    final avg = _answered == 0 ? 0 : (_totalMs / _answered).round();
    return '$calls calls ($retried second tries, $failed not through), $pings wake-up pings, '
        'answers $avg ms on average, slowest $_slowestMs ms; '
        'listening to $listening live documents (most at once: $mostListening)';
  }
}
