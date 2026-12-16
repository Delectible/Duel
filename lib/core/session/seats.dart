import 'package:flutter/widgets.dart';

/// A seat you're holding: a game against bots, a cash or Blackjack table.
class HeldSeat {
  const HeldSeat({required this.name, required this.leave, this.cost, this.where, this.close});

  /// A shared table online (`cash:<stake>`, `bj:<table>`): another of your
  /// devices may sit you down or get you up there too ([close]).
  final String? where;

  /// Closes the screen without getting up (you left on another device:
  /// the referee has already stood you up).
  final VoidCallback? close;

  /// What it is, for "Leave X?": "your Crazy Eights game", "the Kitchen
  /// Table".
  final String name;

  /// What getting up now costs, in the usual words (null: nothing).
  final String? Function()? cost;

  /// Gets up properly: the table's own leave call (chips back), or a game
  /// against bots settled as a loss.
  final Future<void> Function() leave;
}

/// One seat at a time: what you're sitting at right now, so that whatever
/// takes you somewhere else (your party starting a game, Back to party)
/// gets you up from it properly first, never silently.
abstract final class Seats {
  static final _held = <Object, HeldSeat>{};

  /// The seat on top (the screen you're looking at, or under a dialog).
  static HeldSeat? get current => _held.isEmpty ? null : _held.values.last;

  static void hold(Object owner, HeldSeat seat) {
    _held.remove(owner);
    _held[owner] = seat;
    if (seat.where != null && seat.where == opening) opening = null;
  }

  /// The shared table showing (`cash:<stake>`, `bj:<table>`), if any.
  static String? get table => _held.values.where((s) => s.where != null).lastOrNull?.where;

  /// A shared table being opened on this device (sitting down from a
  /// lobby, coming back to it): nothing else opens it meanwhile. Cleared
  /// once its screen holds the seat.
  static String? opening;

  /// Closes the shared table [where] showing here, without getting up.
  /// True if one was.
  static bool closeTable(String where) {
    final seat = _held.values.where((s) => s.where == where).lastOrNull;
    if (seat == null) return false;
    _held.removeWhere((_, s) => s == seat);
    seat.close?.call();
    return true;
  }

  static void release(Object owner) => _held.remove(owner);

  /// Gets up from every seat held (their screens then close).
  static Future<void> leaveAll() async {
    final all = [..._held.values].reversed;
    _held.clear();
    for (final s in all) {
      try {
        await s.leave();
      } on Object {
        // Offline: the tables stand you up by themselves before long.
      }
    }
  }
}

/// Holds [seat] while [child] (a game's screen) is showing.
class SeatHolder extends StatefulWidget {
  const SeatHolder({super.key, required this.seat, required this.child});

  final HeldSeat seat;
  final Widget child;

  @override
  State<SeatHolder> createState() => _SeatHolderState();
}

class _SeatHolderState extends State<SeatHolder> {
  @override
  void initState() {
    super.initState();
    Seats.hold(this, widget.seat);
  }

  @override
  void dispose() {
    Seats.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
