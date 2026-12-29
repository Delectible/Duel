import 'package:flutter/material.dart';

import '../../core/session/play_setup.dart';
import '../../core/theme/toon.dart';

/// A place for you on your own: the Poker Lounge and its rooms, the
/// Blackjack tables. In a party the games start from home, for everyone;
/// if you've come into one while in here (an invite taken at a table,
/// joined on your other device), this goes up to home by itself, saying
/// so, the moment nothing's open over it. A table you're sitting at is
/// left alone: you're home when you get up.
class WithoutParty extends StatefulWidget {
  const WithoutParty({super.key, required this.child});

  final Widget child;

  @override
  State<WithoutParty> createState() => _WithoutPartyState();
}

class _WithoutPartyState extends State<WithoutParty> {
  var _going = false;

  @override
  Widget build(BuildContext context) {
    final inParty = PlaySetupScope.maybeOf(context)?.party?.inParty ?? false;
    final route = ModalRoute.of(context);
    if (inParty && !_going && (route?.isCurrent ?? false) && !route!.isFirst) {
      _going = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _going = false;
        // (Still so? A frame has gone by.)
        if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
        if (!(PlaySetupScope.read(context)?.party?.inParty ?? false)) return;
        toonSnack(context, "You're in a party: pick a game for everyone here.");
        Navigator.of(context).popUntil((r) => r.isFirst);
      });
    }
    return widget.child;
  }
}
