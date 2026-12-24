import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/recap/recap.dart';
import '../../core/session/away.dart';
import '../../core/sound/sound.dart';
import '../../core/startup/launch_curtain.dart';
import '../../core/theme/toon.dart';

/// Opening the app on a new day (or coming back to it): the daily
/// streak's reward, with the week's ladder. As the launch curtain lifts,
/// or, if you've gone somewhere by then (a join link, a game), the moment
/// you're back on home: never out of the blue while you're using it. Only
/// in the real app (tests leave [on] false).
class DailyStreak extends StatefulWidget {
  const DailyStreak({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  State<DailyStreak> createState() => _DailyStreakState();
}

class _DailyStreakState extends State<DailyStreak> {
  /// The app was opened, or came back, and today hasn't been looked at.
  var _due = false;
  var _home = true;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    if (!widget.on) return;
    Away.notifier.addListener(_back);
    // (Home first built after it: a new player's welcome.)
    if (Startup.isLifted) return _opened();
    unawaited(
      Startup.lifted.then((_) {
        if (mounted) _opened();
      }),
    );
  }

  void _back() {
    // (Behind the curtain: as it lifts.)
    if (!Away.now && !LaunchCurtain.covering.value) _opened();
  }

  void _opened() {
    _due = true;
    _soon();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // (Asked for here, so this runs again as home is covered or back.)
    _home = ModalRoute.isCurrentOf(context) ?? true;
    if (_home) _soon();
  }

  /// Once what was over home has slid away.
  void _soon() {
    if (!_due || !_home) return;
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 350), _check);
  }

  @override
  void dispose() {
    _wait?.cancel();
    Away.notifier.removeListener(_back);
    super.dispose();
  }

  void _check() {
    // (Left again this very moment: the next time home shows.)
    if (!mounted || !_due || Away.now || ModalRoute.of(context)?.isCurrent == false) return;
    _due = false;
    final account = AccountScope.read(context);
    final reward = account.dailyCheckIn();
    if (reward == null) return;
    Sound.play(Sfx.winSmall);
    unawaited(
      showToonDialog<void>(
        context: context,
        builder: (context) =>
            _StreakCard(days: account.notebook.streakDays, reward: reward, account: account),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _StreakCard extends StatelessWidget {
  const _StreakCard({required this.days, required this.reward, required this.account});

  final int days;
  final int reward;
  final Account account;

  @override
  Widget build(BuildContext context) {
    final week = streakRewards.length;
    // Which of the week's days today is (the last repeats).
    final today = days > week ? week : days;
    return Dialog(
      backgroundColor: Colors.transparent,
      // Not the whole width of a desktop window.
      constraints: const BoxConstraints(maxWidth: 520),
      child: ToonBox(
        key: const Key('daily streak'),
        color: Toon.paper,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.local_fire_department_rounded, color: Toon.orange, size: 48),
            Text(
              days > 1
                  ? '$days days in a row'
                  : account.notebook.isEmpty
                  ? 'Day one'
                  : 'Welcome back',
              textAlign: TextAlign.center,
              style: Toon.text(24, weight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              "Today's bonus: +${account.money(reward)}",
              textAlign: TextAlign.center,
              style: Toon.text(16, weight: FontWeight.w600),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                for (var d = 1; d <= week; d++)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: Toon.box(
                        d < today ? Toon.green : (d == today ? Toon.yellow : Toon.card),
                        radius: 8,
                        shadow: d == today ? 2 : 0,
                      ),
                      child: Column(
                        children: [
                          Text('$d', style: Toon.text(11, weight: FontWeight.w700)),
                          FittedBox(
                            child: Text(
                              '${streakRewards[d - 1]}',
                              style: Toon.text(12, weight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Come back tomorrow for more. Miss a day and it starts again.',
              textAlign: TextAlign.center,
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 14),
            ToonButton(
              key: const Key('streak ok'),
              color: Toon.green,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Nice!'),
            ),
          ],
        ),
      ),
    );
  }
}
