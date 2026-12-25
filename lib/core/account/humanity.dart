part of 'account.dart';

/// How sure this device is that a person plays here, 0..100. Worked out
/// here from what the account keeps anyway; only the total, rounded down
/// to tens, is sent (the hello's `human`), so moderators can tell the app
/// stores' test robots from players. Never what it's made of.
///
/// A robot taps at random for a few minutes, once. It may flip settings,
/// place a stake and wander into a game, so those alone stay under [sure];
/// time, other days and finished games are what take it over.
extension Humanity on Account {
  static const sure = 60;

  int get human {
    final changed = [
      !_sound,
      _volume != 0.8,
      _music != Account.newMusic,
      _musicVolume != 0.5,
      _theme != ThemeChoice.system,
      _currency != CurrencyChoice.pips,
      !_haptics,
      _reduceMotion,
      _fourColours,
      _marks,
      !_pokerOdds,
      !_turnPush,
      !_keepPlaying,
    ].where((c) => c).length;
    final score =
        min(_minutes * 2, 30) +
        // Another day, then a third.
        [0, 30, 40][(_days - 1).clamp(0, 2)] +
        min(gamesPlayed * 10, 40) +
        // How far into games against bots, finished or not.
        min(_moves ~/ 4, 15) +
        (_recentStakes.isNotEmpty ? 10 : 0) +
        min(changed * 5, 10) +
        (_owned.isNotEmpty || _pinned.isNotEmpty ? 5 : 0);
    return min(score, 100) ~/ 10 * 10;
  }

  /// A tap or key at [now]: that minute counts as played (up to an hour:
  /// more says nothing new).
  void touched(DateTime now) {
    final minute = now.millisecondsSinceEpoch ~/ 60000;
    if (minute == _lastMinute || _minutes >= 60) return;
    _lastMinute = minute;
    _minutes++;
    _save();
  }

  /// A move in a game against bots (saved with the game).
  void moved() {
    if (_moves < 100) _moves++;
  }
}
