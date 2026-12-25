import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/rate_moment.dart';
import '../../core/session/away.dart';
import '../../core/startup/launch_curtain.dart';

/// On home, after a win with friends ([RateMoment]): the store's own
/// rating window, a moment after you're back. Nothing of ours round it:
/// both stores ask that no question comes first, and neither says whether
/// the window showed or what was answered. Draws nothing.
class RateWindow extends StatefulWidget {
  const RateWindow({super.key});

  /// Long enough to see you're home; any tap away and it isn't asked.
  static const after = Duration(milliseconds: 1500);

  @override
  State<RateWindow> createState() => _RateWindowState();
}

class _RateWindowState extends State<RateWindow> {
  Timer? _wait;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // (Both asked for here, so this runs again when either changes.)
    final home = ModalRoute.isCurrentOf(context) ?? true;
    final ask = RateMoment.ask(AccountScope.of(context));
    _wait?.cancel();
    _wait = home && ask ? Timer(RateWindow.after, _show) : null;
  }

  void _show() {
    if (!mounted || Away.now || LaunchCurtain.covering.value) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final account = AccountScope.read(context);
    if (!RateMoment.ask(account)) return;
    RateMoment.asked(account);
    unawaited(RateMoment.window());
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
