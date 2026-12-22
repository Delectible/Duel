import 'package:flutter/widgets.dart';

import '../session/play_setup.dart';

/// A screen one tap away from the shared tables (the Poker Lounge): the
/// referee starts waking as it opens ([PartyService.warm]: at most one
/// request that reads nothing, and none if it was heard from lately), so
/// it's up by the time a table is picked.
class WakesReferee extends StatefulWidget {
  const WakesReferee({super.key, required this.child});

  final Widget child;

  @override
  State<WakesReferee> createState() => _WakesRefereeState();
}

class _WakesRefereeState extends State<WakesReferee> {
  @override
  void initState() {
    super.initState();
    PlaySetupScope.read(context)?.party?.warm();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
