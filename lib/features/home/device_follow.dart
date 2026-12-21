import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/bj_service.dart';
import '../../core/online/cash_service.dart';
import '../../core/online/devices.dart';
import '../../core/online/doing.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/session/seats.dart';
import '../../core/table/left_table.dart';
import '../../core/theme/toon.dart';
import '../../games/blackjack/ui/bj_screen.dart';
import '../../games/poker/ui/cash_screen.dart';

/// Opens the shared table [kind] [id] you're seated at (a cash or
/// Blackjack table), as the referee has it: coming back to it on launch,
/// or following another of your devices there. Never twice: not while
/// it's showing or being opened. [note]: said once it's open. True if it
/// opened.
Future<bool> openSharedTable(
  BuildContext context,
  PartyService party,
  String kind,
  String id, {
  String? note,
}) async {
  final key = '$kind:$id';
  if (Seats.table == key || Seats.opening != null) return false;
  Seats.opening = key;
  var pushed = false;
  try {
    final nav = Navigator.of(context);
    Widget screen;
    if (kind == 'cash') {
      final service = CashService(party);
      final r = await service.lobby(limit: const Duration(seconds: 25));
      final doc = r.tables.where((t) => t['stake'] == r.mine).firstOrNull;
      if (r.mine != id || doc == null) {
        debugPrint('devices: not seated at $key any more');
        final note = r.mine == null
            ? _goneFrom(party, key, r.tables.where((t) => t['stake'] == id).firstOrNull)
            : null;
        if (note != null && context.mounted) unawaited(showLeftTable(context, cash: true, note: note));
        return false;
      }
      screen = DoingMark(
        doing: DoingNow('cash', game: 'holdem', id: id),
        child: CashScreen.online(service: service, doc: doc),
      );
    } else if (kind == 'bj') {
      final service = BjService(party);
      final r = await service.lobby(limit: const Duration(seconds: 25));
      final doc = r.tables.where((t) => t['table'] == r.mine).firstOrNull;
      if (r.mine != id || doc == null) {
        debugPrint('devices: not seated at $key any more');
        final note = r.mine == null
            ? _goneFrom(party, key, r.tables.where((t) => t['table'] == id).firstOrNull)
            : null;
        if (note != null && context.mounted) unawaited(showLeftTable(context, cash: false, note: note));
        return false;
      }
      screen = DoingMark(
        doing: DoingNow('bj', game: 'blackjack', id: id),
        child: BjScreen.online(service: service, doc: doc),
      );
    } else {
      return false;
    }
    // A party game comes first (the watcher opens it).
    if (!context.mounted || party.onScreen || party.inGame || Seats.table == key) return false;
    debugPrint('devices: opening $key');
    pushed = true;
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => screen)));
    if (note != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) unawaited(showDeviceNote(context, note));
      });
    }
    return true;
  } on Object catch (e) {
    debugPrint("devices: couldn't open $key: $e");
    return false;
  } finally {
    // Its screen clears it once it holds the seat.
    if (!pushed && Seats.opening == key) Seats.opening = null;
  }
}

/// No longer seated at table [key] ([table]: its doc), which this phone
/// thought you were at: forgotten. Returns the referee's note if it stood
/// you up for being away (the caller says so: "You left the cash table").
Map<Object?, Object?>? _goneFrom(PartyService party, String key, Doc? table) {
  if (party.account.seatedAt != key) return null;
  party.account.seatedAt = null;
  return LeftTable.noteOf(table, party.uid);
}

/// "Your phone has a cash game going: joining it here." Goes by itself
/// after a few seconds.
Future<void> showDeviceNote(BuildContext context, String text) => showToonDialog<void>(
  context: context,
  useRootNavigator: true,
  builder: (context) => _DeviceNote(text: text),
);

class _DeviceNote extends StatefulWidget {
  const _DeviceNote({required this.text});

  final String text;

  @override
  State<_DeviceNote> createState() => _DeviceNoteState();
}

class _DeviceNoteState extends State<_DeviceNote> {
  Timer? _gone;

  @override
  void initState() {
    super.initState();
    _gone = Timer(const Duration(seconds: 5), () {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _gone?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    child: ToonBox(
      key: const Key('device note'),
      color: Toon.paper,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.devices_rounded, size: 36),
          const SizedBox(height: 8),
          Text(
            widget.text,
            textAlign: TextAlign.center,
            style: Toon.text(17, weight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          ToonButton(
            key: const Key('device note ok'),
            color: Toon.green,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

/// What another of your devices has going, for the launch note: "Your
/// phone has a cash game going: joining it here."
String deviceNote(OtherDevice d, String kind) {
  final what = switch (kind) {
    'cash' => 'a cash game',
    'bj' => 'a Blackjack table',
    _ => 'a game',
  };
  return 'Your ${d.name} has $what going: joining it here.';
}

/// Online tables follow you between your devices ([MyDevices.at], the
/// seat the referee notes on your player): another device sits down at a
/// cash or Blackjack table and it opens here; gets up there and it closes
/// here. On launch, a table another device is at opens with a note. Only
/// reads: opening or closing here never sits down or gets up, so the two
/// devices can't set each other off. Games against bots stay put: a table
/// isn't opened over one.
class DeviceFollower extends StatefulWidget {
  const DeviceFollower({super.key, required this.child, this.settle = const Duration(milliseconds: 800)});

  final Widget child;

  /// Changes wait this long to settle (moving from one table to another
  /// is a stand-up then a sit-down).
  final Duration settle;

  @override
  State<DeviceFollower> createState() => _DeviceFollowerState();
}

class _DeviceFollowerState extends State<DeviceFollower> {
  PartyService? _party;
  MyDevices? _mine;
  Timer? _soon;

  /// The seat (`cash:<stake>`) last acted on; unset until the player is
  /// first heard (then it's the launch).
  String? _applied;
  var _started = false;
  var _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final party = PartyScope.of(context);
    if (party == _party) return;
    _party?.removeListener(_changed);
    _mine?.removeListener(_changed);
    _party = party?..addListener(_changed);
    _mine = Social.of(party)?.mine?..addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    _soon?.cancel();
    _party?.removeListener(_changed);
    _mine?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final mine = _mine;
    if (mine == null || !mine.heard) return;
    if (_started && mine.at?.key == _applied && !_closeDue) return;
    _soon?.cancel();
    _soon = Timer(_started ? widget.settle : Duration.zero, () => unawaited(_apply()));
  }

  /// A table showing here that you're no longer seated at.
  bool get _closeDue {
    final open = Seats.table;
    return open != null && open != _mine?.at?.key;
  }

  Future<void> _apply() async {
    final mine = _mine, party = _party;
    if (!mounted || mine == null || party == null || _busy) return;
    final launch = !_started;
    _started = true;
    final at = mine.at;
    final want = at?.key;
    final open = Seats.table;
    // Got up on another device (or moved to another table there): closed
    // here too. Alone, a table that stood you up stays as it was (its own
    // Sit again / Buy in).
    if (open != null && open != want && open != Seats.opening) {
      final by = mine.others.firstOrNull;
      if (by != null) {
        debugPrint('devices: left $open on the ${by.name}: closing it here');
        Seats.closeTable(open);
        if (want == null && mounted) {
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text('You left the table on your ${by.name}.')));
        }
      }
    }
    if (want == _applied && !launch) return;
    if (at == null || Seats.table == want || Seats.opening == want) {
      _applied = want;
      return;
    }
    // A party game on screen comes first; this waits until it's closed.
    if (party.onScreen) return;
    // At a game against bots (or a table on this device): it stays.
    if (Seats.current != null) {
      debugPrint('devices: seated at ${at.key} elsewhere; staying at the game here');
      _applied = want;
      return;
    }
    final by = mine.atWith(at.kind, at.id);
    _busy = true;
    try {
      _applied = want;
      debugPrint('devices: following to ${at.key}${by == null ? '' : ' (with the ${by.name})'}');
      final opened = await openSharedTable(
        context,
        party,
        at.kind,
        at.id,
        note: by == null ? null : (launch ? deviceNote(by, at.kind) : null),
      );
      if (!opened && mounted && !launch && by != null) {
        debugPrint('devices: ${at.key} not opened here');
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
