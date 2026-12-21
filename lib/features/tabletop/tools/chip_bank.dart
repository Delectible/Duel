import 'dart:async';
import 'dart:math';

import 'package:duel_engine/chip_table/chip_table.dart';
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/online/party.dart';
import '../../../core/online/screen_kind.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import '../scorer/scorer_tools.dart';
import 'chip_table_view.dart';
import 'shared_tool.dart';
import 'tool_page.dart';

/// Who owes whom after a home game: [nets] (name → won, negative lost) as
/// the fewest payments, biggest first.
List<(String from, String to, int amount)> settleUp(Map<String, int> nets) {
  final owe = [
    for (final e in nets.entries)
      if (e.value < 0) (e.key, -e.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final get = [
    for (final e in nets.entries)
      if (e.value > 0) (e.key, e.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final out = <(String, String, int)>[];
  var i = 0, j = 0;
  var o = owe.isEmpty ? 0 : owe[0].$2, g = get.isEmpty ? 0 : get[0].$2;
  while (i < owe.length && j < get.length) {
    final pay = min(o, g);
    if (pay > 0) out.add((owe[i].$1, get[j].$1, pay));
    o -= pay;
    g -= pay;
    if (o == 0 && ++i < owe.length) o = owe[i].$2;
    if (g == 0 && ++j < get.length) g = get[j].$2;
  }
  return out;
}

/// The chip bank's table: on this phone (saved in `Account.toolState`), or
/// the party's on the referee (`chips/{party}`), which every member's phone
/// follows. Moves show at once; party moves queue up and go to the referee
/// one at a time (resent with the same id if the network drops, so they
/// count once), and anything it refuses is put back.
class ChipsController extends ChangeNotifier {
  ChipsController.local(this.account) : party = null {
    final saved = account.toolState('chips')?['table'];
    if (saved is Map) {
      try {
        _server = ChipTable.fromJson(saved);
      } on Object {
        _server = null;
      }
    }
    _view = _server;
    loaded = true;
  }

  ChipsController.shared(this.account, PartyService this.party) {
    _listen();
    unawaited(read());
    _members = _memberKey;
    party!.addListener(_partyChanged);
  }

  final Account account;
  final PartyService? party;

  ChipTable? _server;
  ChipTable? _view;
  int _version = -1;
  final List<(Map<String, Object?>, Completer<bool>)> _pending = [];
  var _sending = false;
  var _disposed = false;
  StreamSubscription<Doc?>? _sub;
  Timer? _relisten;
  String _members = '';
  final _rng = Random();

  /// The party's table has been heard from (or this phone's is loaded).
  bool loaded = false;

  /// The last refusal or connection problem, shown for a moment.
  String? error;

  bool get shared => party != null;
  String? get uid => party?.uid;
  bool get host => !shared || (party?.isHost ?? false);

  /// The table as it stands, with this phone's moves on their way.
  ChipTable? get table => _view;

  ChipSeat? get me => shared ? _view?.seatOf(uid) : null;

  bool canMove(ChipSeat s) => _view?.mayMove(s, uid, host: host) ?? false;

  /// A party member may say "that's me" for [s], a seat typed in for
  /// someone without a phone (their own seat goes, if nothing has
  /// happened at it).
  bool canClaim(ChipSeat s) {
    final t = _view;
    if (!shared || host || s.uid != null || t == null) return false;
    final own = me;
    return own == null || (own.bet == 0 && own.stack == own.bought && own.bought == t.start);
  }

  /// What [s]'s player is on (a phone, a tablet, a computer), if it's a
  /// party member's seat.
  ScreenKind? screenOf(ChipSeat s) =>
      s.uid == null ? null : party?.members.where((m) => m.uid == s.uid).firstOrNull?.screen;
  bool get canUndo => _view?.mayUndo(uid, host: host) ?? false;

  /// May this phone start a new game (the host's: the banker)?
  bool get canSetup => host;

  String? get _pid => party?.partyId;
  String get _memberKey => '${party?.members.map((m) => '${m.uid}:${m.persona.name}').join(',')}';

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _listen() {
    final pid = _pid;
    if (pid == null) return;
    _sub?.cancel();
    _sub = party!.backend
        .watch('chips/$pid')
        .listen(
          _heard,
          onError: (Object _) {
            // A broken listener: listen again in a moment and catch up.
            _relisten?.cancel();
            _relisten = Timer(const Duration(seconds: 3), () {
              if (_disposed) return;
              _listen();
              unawaited(read());
            });
          },
        );
  }

  void _heard(Doc? d) {
    if (d == null || _disposed) return;
    _adopt(d);
  }

  /// A newer table from the referee: everything still on its way goes on
  /// top of it (a move it already has counts once: same id).
  void _adopt(Doc d) {
    final v = (d['version'] as num?)?.toInt() ?? 0;
    if (v < _version) return;
    _version = v;
    final t = d['table'];
    _server = t is Map ? ChipTable.fromJson(t) : null;
    loaded = true;
    _rebuild();
  }

  void _rebuild() {
    var view = _server?.copy();
    for (final (op, _) in _pending) {
      final t = view ?? (op['op'] == 'setup' ? ChipTable() : null);
      if (t == null) continue;
      try {
        t.apply(op, by: uid, host: host);
        view = t;
      } on ChipError {
        // Someone else's move got there first; the referee will say.
      }
    }
    _view = view;
    _notify();
  }

  /// Members came or went (or renamed): the referee seats them.
  void _partyChanged() {
    final key = _memberKey;
    if (key == _members || _disposed) return;
    _members = key;
    unawaited(read());
  }

  /// Asks the referee for the table (seating anyone new).
  Future<void> read() async {
    final pid = _pid;
    if (pid == null) return;
    try {
      await party!.signedIn();
      final d = await party!.backend.call('/v1/chips/$pid', const {});
      if (!_disposed) _adopt(d);
    } on Object {
      // The live document will bring it.
    }
  }

  /// Makes a move: at once on screen; on this phone it's saved, for the
  /// party it goes to the referee. False if refused.
  Future<bool> apply(Map<String, Object?> op) {
    error = null;
    final move = {
      ...op,
      'id': '${uid ?? 'here'}-${DateTime.now().microsecondsSinceEpoch}-${_rng.nextInt(1 << 30)}',
    };
    final t = _view?.copy() ?? (op['op'] == 'setup' ? ChipTable() : null);
    if (t == null) return Future.value(false);
    try {
      t.apply(move, by: uid, host: host);
    } on ChipError catch (e) {
      error = e.message;
      _notify();
      return Future.value(false);
    }
    if (!shared) {
      _server = t;
      _view = t;
      _save();
      _notify();
      return Future.value(true);
    }
    final done = Completer<bool>();
    _pending.add((move, done));
    _view = t;
    _notify();
    unawaited(_pump());
    return done.future;
  }

  void _save() {
    final s = {...?account.toolState('chips')};
    s['table'] = _server?.toJson();
    account.saveToolState('chips', s);
  }

  Future<void> _pump() async {
    if (_sending) return;
    _sending = true;
    while (_pending.isNotEmpty && !_disposed) {
      final (op, done) = _pending.first;
      Doc? answer;
      String? refused;
      for (var attempt = 0; attempt < 3 && answer == null && refused == null; attempt++) {
        if (attempt > 0) await Future<void>.delayed(Duration(milliseconds: 700 * attempt * attempt));
        if (_disposed) break;
        try {
          await party!.signedIn();
          answer = await party!.backend.call('/v1/chips/$_pid', op);
        } on OnlineError catch (e) {
          // Refused (a 4xx) is final; anything else is worth another go.
          if (e.status != null && e.status! < 500) refused = e.message;
        } on Object {
          // The network: try again (the id makes a repeat harmless).
        }
      }
      if (_disposed) break;
      if (answer != null) {
        _pending.removeAt(0);
        _adopt(answer);
        done.complete(true);
        continue;
      }
      if (refused != null) {
        _pending.removeAt(0);
        error = refused;
        _rebuild();
        done.complete(false);
        continue;
      }
      // Still no network: everything waiting is put back.
      error = 'Lost the connection: try again';
      final dropped = [..._pending];
      _pending.clear();
      _rebuild();
      for (final (_, d) in dropped) {
        d.complete(false);
      }
      unawaited(read());
    }
    _sending = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _relisten?.cancel();
    party?.removeListener(_partyChanged);
    for (final (_, d) in _pending) {
      if (!d.isCompleted) d.complete(false);
    }
    super.dispose();
  }
}

/// The chip bank's panel when the host opens it for the party: on
/// everyone's own screen ('party'), or one in the middle of the table
/// ('middle'): the host's choice last time.
String chipsPanel(BuildContext context) =>
    AccountScope.read(context).toolState('chips')?['party'] == false ? 'middle' : 'party';

/// Chips for a real game (poker, mostly) played with a real deck: one
/// phone laid in the middle of the table, everyone's stack around its edge
/// turned to face them, the pot in the middle. Tap or drag chips in, tap
/// the pot and then the winner (or several to split it), undo anything.
/// In a party the chips can be on everyone's phone instead, each moving
/// their own.
class ChipBank extends StatefulWidget {
  const ChipBank({super.key, this.controller});

  /// Tests: a ready-made table.
  final ChipsController? controller;

  @override
  State<ChipBank> createState() => _ChipBankState();
}

class _ChipBankState extends State<ChipBank> {
  late final Account _account = AccountScope.read(context);
  PartyService? _party;
  ChipsController? _c;
  var _setup = false;
  var _paying = false;
  final _winners = <String>{};

  ChipsController get c => _c!;

  bool get _inParty => sharedParty(_party) != null;

  /// The party's chip bank session, if this is it (the host opened it).
  PartyHelper? get _session {
    final h = _party?.helper;
    return _inParty && h != null && h.kind == 'chips' ? h : null;
  }

  /// One screen in the middle of the table (the host's), not everyone's.
  bool get _oneScreen => _session?.panel == 'middle';

  /// A member's screen while the chips are on the host's in the middle.
  bool get _elsewhere => _oneScreen && !(_party?.isHost ?? true);

  /// On everyone's screens: the host chose so for the session (or, with
  /// no session, the last choice here).
  bool get _wantShared =>
      _inParty && (_session != null ? !_oneScreen : _account.toolState('chips')?['party'] == true);

  /// Seats turned to face their players (a phone lying flat).
  bool get _face => !c.shared && (_account.toolState('chips')?['face'] as bool? ?? !Desktop.browser);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    _party = context.dependOnInheritedWidgetOfExactType<PlaySetupScope>()?.notifier?.party;
    _party?.addListener(_partyChanged);
    _use(
      widget.controller ??
          (_wantShared ? ChipsController.shared(_account, _party!) : ChipsController.local(_account)),
    );
  }

  /// The host moved the party's chips (everyone's screens, or one in the
  /// middle): this screen follows.
  void _partyChanged() {
    if (!mounted || widget.controller != null || _c == null) return;
    final want = _wantShared;
    if (want == c.shared) return;
    setState(() {
      _setup = false;
      _use(want ? ChipsController.shared(_account, _party!) : ChipsController.local(_account));
    });
  }

  void _use(ChipsController next) {
    _c?.removeListener(_changed);
    if (_c != null && _c != widget.controller) _c!.dispose();
    _c = next..addListener(_changed);
    _paying = false;
    _winners.clear();
  }

  void _changed() {
    final e = c.error;
    if (e != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e), duration: const Duration(seconds: 2)));
      c.error = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _party?.removeListener(_partyChanged);
    _c?.removeListener(_changed);
    if (_c != widget.controller) _c?.dispose();
    super.dispose();
  }

  void _remember(String key, Object? value) =>
      _account.saveToolState('chips', {...?_account.toolState('chips'), key: value});

  Future<void> _move(Map<String, Object?> op, {Sfx? sound}) async {
    if (sound != null) Sound.play(sound);
    await c.apply(op);
  }

  // --- Modes --------------------------------------------------------------------

  Future<void> _chooseMode() async {
    final here = ScreenKind.here;
    final party = await showToonSheet<bool>(
      context,
      title: 'Where are the chips?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (key, party, icon, title, line) in [
            (
              'mode phone',
              false,
              here.icon,
              here == ScreenKind.desktop ? 'All on this computer' : 'One ${here.noun} in the middle',
              here == ScreenKind.desktop
                  ? 'Everyone\'s chips on this screen: you move them for everyone.'
                  : 'Lay this ${here.noun} on the table. Everyone reaches in.',
            ),
            (
              'mode party',
              true,
              Icons.groups_rounded,
              'Everyone\'s own screen',
              'Your party sees the same chips live, each on their own phone or computer, and moves their own.',
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToonButton(
                key: Key(key),
                color: party == c.shared ? Toon.yellow : Toon.card,
                padding: const EdgeInsets.all(12),
                onPressed: () => Navigator.of(context).pop(party),
                child: Row(
                  children: [
                    Icon(icon, size: 30, color: party == c.shared ? Toon.inkLight : Toon.fg),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            textAlign: TextAlign.start,
                            style: Toon.text(
                              17,
                              weight: FontWeight.w700,
                              color: party == c.shared ? Toon.inkLight : null,
                            ),
                          ),
                          Text(
                            line,
                            textAlign: TextAlign.start,
                            style: Toon.text(13, color: party == c.shared ? Toon.inkLight : Toon.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (party == null || party == c.shared || !mounted) return;
    _remember('party', party);
    // The party's session: everyone's screen follows the host's choice.
    if (_session != null) {
      final error = await _party!.helperCall(kind: 'chips', panel: party ? 'party' : 'middle');
      if (error != null && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error)));
      }
      return;
    }
    setState(() {
      _setup = false;
      _use(party ? ChipsController.shared(_account, _party!) : ChipsController.local(_account));
    });
  }

  // --- Paying the pot -------------------------------------------------------------

  Future<void> _pay() async {
    final ids = [
      for (final s in c.table!.seats)
        if (_winners.contains(s.id)) s.id,
    ];
    if (ids.isEmpty) return;
    setState(() {
      _paying = false;
      _winners.clear();
    });
    await _move(
      ids.length == 1 ? {'op': 'win', 'p': ids.single} : {'op': 'split', 'ps': ids},
      sound: Sfx.pot,
    );
  }

  Future<void> _ante() async {
    final t = c.table!;
    final amounts = <int>{for (final k in t.chips) k.value, t.unit * 2, t.unit * 10}.toList()..sort();
    final n = await showToonSheet<int>(
      context,
      title: 'Everyone puts in',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in amounts.take(8))
            ToonButton(
              key: Key('ante $a'),
              color: Toon.card,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              onPressed: () => Navigator.of(context).pop(a),
              child: Text(chipAmount(a)),
            ),
          ToonButton(
            color: Toon.card,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            onPressed: () async {
              final v = await showKeypad(context, title: 'Everyone puts in', signed: false);
              if (!mounted) return;
              Navigator.of(context).pop(v);
            },
            child: const Text('Other'),
          ),
        ],
      ),
    );
    if (n != null && n > 0) await _move({'op': 'ante', 'n': n}, sound: Sfx.chips);
  }

  // --- A seat's menu ----------------------------------------------------------------

  Future<void> _seatMenu(ChipSeat s, int turns) async {
    final t = c.table!;
    final op = await showToonDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => _SeatMenu(
        table: t,
        seat: s,
        turns: turns,
        canMove: c.canMove(s),
        host: c.host,
        atTable: c.host,
        claim: c.canClaim(s),
      ),
    );
    if (op == null || !mounted) return;
    final kind = op['op'];
    await _move(
      op,
      sound: switch (kind) {
        'bet' || 'topup' => Sfx.chips,
        'take' => Sfx.pot,
        'back' => Sfx.collect,
        _ => null,
      },
    );
  }

  // --- Menus ------------------------------------------------------------------------

  Future<void> _addPlayer() async {
    final name = await _askName(context, title: 'Who joined?');
    if (name != null && name.isNotEmpty) await _move({'op': 'add', 'name': name});
  }

  Future<void> _reset() async {
    final ok = await showToonDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Toon.paper,
        title: const Text('Everyone back to the start?'),
        content: Text('Each stack goes back to ${chipAmount(c.table!.start)}; the pot and bets are cleared.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            key: const Key('reset ok'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Start over'),
          ),
        ],
      ),
    );
    if (ok == true) await _move({'op': 'reset'}, sound: Sfx.shuffle);
  }

  Future<void> _settle() async {
    final t = c.table!;
    final pays = settleUp({for (final s in t.seats) s.name: s.net});
    await showToonSheet<void>(
      context,
      title: 'Settle up',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Everyone\'s chips now against what they bought in for.',
            style: Toon.text(14, color: Toon.muted),
          ),
          const SizedBox(height: 8),
          for (final s in t.seats)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(s.name, style: Toon.text(16, weight: FontWeight.w700)),
                  ),
                  Text(
                    '${chipAmount(s.stack + s.bet)} of ${chipAmount(s.bought)}  ',
                    style: Toon.text(14, color: Toon.muted),
                  ),
                  Text(
                    s.net == 0 ? 'even' : (s.net > 0 ? '+${chipAmount(s.net)}' : chipAmount(s.net)),
                    style: Toon.text(
                      16,
                      weight: FontWeight.w700,
                      color: s.net > 0 ? Toon.green : (s.net < 0 ? Toon.red : Toon.muted),
                    ),
                  ),
                ],
              ),
            ),
          if (t.pot > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${chipAmount(t.pot)} is still in the pot.',
                style: Toon.text(14, weight: FontWeight.w600, color: Toon.red),
              ),
            ),
          const SizedBox(height: 10),
          if (pays.isEmpty) Text('Nobody owes anyone.', style: Toon.text(16)),
          for (final (from, to, amount) in pays)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: Toon.box(Toon.card, radius: 14, shadow: 1),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: from,
                            style: Toon.text(16, weight: FontWeight.w700),
                          ),
                          TextSpan(text: ' pays ', style: Toon.text(16)),
                          TextSpan(
                            text: to,
                            style: Toon.text(16, weight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    chipAmount(amount),
                    style: Toon.text(20, weight: FontWeight.w700, color: Toon.green),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _start(List<String> names, List<ChipKind> chips, int start) async {
    setState(() => _setup = false);
    final party = c.shared ? _party!.members : const <PartyMember>[];
    await _move({
      'op': 'setup',
      'start': start,
      'chips': [for (final k in chips) k.toJson()],
      if (c.shared) ...{
        'players': [
          for (final m in party) {'name': m.persona.name, 'uid': m.uid},
          for (final n in names) {'name': n},
        ],
        'extra': names,
      } else
        'players': names,
    }, sound: Sfx.chips);
    _remember('last', {
      'start': start,
      'chips': [for (final k in chips) k.toJson()],
    });
  }

  // --- Building -----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = c.table;
    final setup = _setup || (c.loaded && (t == null || t.seats.isEmpty));
    final here = ScreenKind.here;
    if (_elsewhere) return _inTheMiddle();
    return ToolPage(
      music: true,
      title: 'Chip bank',
      subtitle: c.shared
          ? 'Your party\'s chips, on everyone\'s screen'
          : here == ScreenKind.desktop
          ? 'Everyone\'s chips on this screen'
          : 'Lay the ${here.noun} in the middle of the table',
      actions: [
        if (_inParty && c.host && widget.controller == null)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ToonButton(
              key: const Key('chip mode'),
              color: c.shared ? Toon.blue : Toon.card,
              padding: const EdgeInsets.all(8),
              tooltip: c.shared ? 'On everyone\'s screen' : 'All on this ${here.noun}',
              onPressed: _chooseMode,
              child: Icon(
                c.shared ? Icons.groups_rounded : here.icon,
                color: Toon.on(c.shared ? Toon.blue : Toon.card),
              ),
            ),
          ),
        if (!setup && t != null) ...[
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ToonButton(
              key: const Key('chip undo'),
              color: Toon.card,
              padding: const EdgeInsets.all(8),
              tooltip: c.canUndo ? 'Undo: ${t.lastWhat}' : 'Undo',
              onPressed: c.canUndo ? () => _move({'op': 'undo', 'last': t.moves}, sound: Sfx.tap) : null,
              child: const Icon(Icons.undo_rounded),
            ),
          ),
          PopupMenuButton<String>(
            key: const Key('chip menu'),
            tooltip: 'More',
            icon: Icon(Icons.more_vert_rounded, color: Toon.fg),
            color: Toon.paper,
            onSelected: (v) {
              switch (v) {
                case 'new':
                  setState(() => _setup = true);
                case 'reset':
                  _reset();
                case 'add':
                  _addPlayer();
                case 'settle':
                  _settle();
                case 'face':
                  setState(() => _remember('face', !_face));
              }
            },
            itemBuilder: (_) => [
              if (c.canSetup) const PopupMenuItem(value: 'new', child: Text('New game, chips and stacks')),
              if (c.host) const PopupMenuItem(value: 'reset', child: Text('Everyone back to the start')),
              if (c.host) const PopupMenuItem(value: 'add', child: Text('Add a player')),
              const PopupMenuItem(value: 'settle', child: Text('Settle up')),
              if (!c.shared)
                PopupMenuItem(
                  value: 'face',
                  child: Text(_face ? 'Keep every seat upright' : 'Turn seats to face everyone'),
                ),
            ],
          ),
        ],
      ],
      child: !c.loaded
          ? Center(
              child: Text('Fetching your party\'s chips…', style: Toon.text(16, color: Toon.muted)),
            )
          : setup
          ? (c.canSetup
                ? _Setup(
                    key: const Key('chip setup'),
                    shared: c.shared,
                    members: [
                      for (final m in _party?.members ?? const <PartyMember>[]) (m.persona.name, m.screen),
                    ],
                    names: t != null && t.seats.isNotEmpty
                        ? [
                            for (final s in t.seats)
                              if (s.uid == null) s.name,
                          ]
                        : c.shared
                        ? const []
                        : startingNames(context, me: _account.name),
                    chips: t?.chips ?? _lastChips(),
                    start:
                        t?.start ?? (_account.toolState('chips')?['last'] as Map?)?['start'] as int? ?? 500,
                    onCancel: t != null && t.seats.isNotEmpty ? () => setState(() => _setup = false) : null,
                    onStart: _start,
                  )
                : Center(
                    child: WatchingNote('Waiting for ${_party?.hostName ?? 'the host'} to set up the chips'),
                  ))
          : _table(t!),
    );
  }

  /// A member's screen while the chips are all on the host's, in the
  /// middle of the table.
  Widget _inTheMiddle() {
    final p = _party!;
    final host = p.members.where((m) => m.host).firstOrNull;
    final noun = (host?.screen ?? ScreenKind.phone).noun;
    return ToolPage(
      title: 'Chip bank',
      subtitle: 'On ${p.hostName}\'s $noun',
      music: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              key: const Key('chips in the middle'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon((host?.screen ?? ScreenKind.phone).icon, size: 56, color: Toon.blue),
                const SizedBox(height: 12),
                Text(
                  'The chips are on ${p.hostName}\'s $noun',
                  textAlign: TextAlign.center,
                  style: Toon.text(22, weight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  'It\'s in the middle of the table for everyone to reach. If ${p.hostName} puts the chips on '
                  'everyone\'s screen, yours shows up here.',
                  textAlign: TextAlign.center,
                  style: Toon.text(15, color: Toon.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<ChipKind> _lastChips() {
    final last = (_account.toolState('chips')?['last'] as Map?)?['chips'];
    if (last is List && last.isNotEmpty) return [for (final k in last) ChipKind.fromJson(k as Map)];
    return chipPresets.first.chips;
  }

  Widget _table(ChipTable t) {
    // On everyone's phones, you sit at the bottom.
    final mine = c.me;
    final seats = [...t.seats];
    if (mine != null) {
      final i = seats.indexOf(mine);
      seats
        ..removeRange(0, i)
        ..addAll(t.seats.take(i));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Container(
        decoration: BoxDecoration(
          color: Toon.felt,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Toon.ink, width: Toon.outline),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: LayoutBuilder(
            builder: (context, box) {
              final size = Size(box.maxWidth - 8, box.maxHeight - 8);
              final big = MediaQuery.sizeOf(context).shortestSide > 600;
              final (slots, middle) = seatSlots(size, seats.length, face: _face, maxScale: big ? 1.3 : 1);
              return Padding(
                padding: const EdgeInsets.all(4),
                child: Stack(
                  children: [
                    Positioned.fromRect(
                      rect: middle,
                      child: DragTarget<ChipDrag>(
                        onWillAcceptWithDetails: (d) => d.data.kind != 'pot' && !_paying,
                        onAcceptWithDetails: (d) {
                          final data = d.data;
                          if (data.kind == 'chip') {
                            _move({'op': 'bet', 'p': data.seat, 'n': data.value}, sound: Sfx.chips);
                          }
                          if (data.kind == 'bet') _move({'op': 'gather', 'p': data.seat}, sound: Sfx.collect);
                        },
                        builder: (context, hover, _) => Center(child: _middle(t, hover: hover.isNotEmpty)),
                      ),
                    ),
                    for (final (i, s) in seats.indexed)
                      Positioned.fromRect(
                        rect: slots[i].rect,
                        child: FittedBox(
                          child: RotatedBox(
                            quarterTurns: slots[i].turns,
                            child: SeatPanel(
                              key: ValueKey('seat panel ${s.id}'),
                              table: t,
                              seat: s,
                              color: seatColor(t.seats.indexOf(s)),
                              canMove: c.canMove(s),
                              me: mine == s,
                              screen: c.screenOf(s),
                              betBelow: slots[i].betBelow,
                              paying: _paying,
                              chosen: _winners.contains(s.id),
                              onChoose: () => setState(() {
                                if (!_winners.remove(s.id)) _winners.add(s.id);
                              }),
                              onBet: (n) => _move({'op': 'bet', 'p': s.id, 'n': n}, sound: Sfx.chips),
                              onBack: () => _move({'op': 'back', 'p': s.id}, sound: Sfx.collect),
                              onMenu: () => _seatMenu(s, slots[i].turns),
                              onDrop: (d) => _move({'op': 'win', 'p': s.id}, sound: Sfx.pot),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _middle(ChipTable t, {bool hover = false}) {
    final bets = t.middle - t.pot;
    final chosen = [
      for (final s in t.seats)
        if (_winners.contains(s.id)) s,
    ];
    // The pot and the bets in the middle: the host's (the banker).
    final atTable = c.host;
    Widget button(String key, String label, Color color, VoidCallback? onTap) => Padding(
      padding: const EdgeInsets.all(3),
      child: ToonButton(
        key: Key(key),
        color: color,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        onPressed: onTap,
        child: Text(
          label,
          style: Toon.text(14, weight: FontWeight.w700, color: Toon.on(color)),
        ),
      ),
    );
    final String hint;
    if (_paying) {
      hint = chosen.isEmpty
          ? 'Tap who won. Tap more than one to split it.'
          : chosen.length == 1
          ? '${chosen.single.name} takes ${chipAmount(t.middle)}'
          : 'Split ${chipAmount(t.middle)} ${chosen.length} ways';
    } else if (t.middle == 0) {
      hint = t.log.isEmpty ? 'Tap a chip to bet it, or drag it in' : t.log.last;
    } else {
      hint = t.log.isEmpty ? '' : t.log.last;
    }
    final inside = t.pot == 0
        ? SizedBox(
            width: 84,
            height: 64,
            child: Center(
              child: Text(
                bets > 0 ? 'Bets\n${chipAmount(bets)}' : 'Pot',
                textAlign: TextAlign.center,
                style: Toon.text(15, weight: FontWeight.w700, color: Colors.white70),
              ),
            ),
          )
        : Pop(
            key: ValueKey('pot ${t.pot}'),
            child: ChipPileView(
              amount: t.pot,
              kinds: t.chips,
              chipWidth: 28,
              maxColumns: 5,
              perColumn: 10,
              label: 'Pot ',
            ),
          );
    // Tap the pot to pay it out, or drag it to the winner.
    final pot = MouseRegion(
      cursor: atTable && t.middle > 0 ? SystemMouseCursors.click : MouseCursor.defer,
      child: Draggable<ChipDrag>(
        data: const ChipDrag.pot(),
        maxSimultaneousDrags: atTable && !_paying && t.middle > 0 ? 1 : 0,
        feedback: Material(
          type: MaterialType.transparency,
          child: ChipPileView(amount: t.middle, kinds: t.chips, chipWidth: 26, label: 'Pot '),
        ),
        childWhenDragging: const SizedBox(width: 100, height: 80),
        child: GestureDetector(
          key: const Key('pot'),
          onTap: atTable && t.middle > 0 ? () => setState(() => _paying = !_paying) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hover || _paying ? Colors.white24 : Colors.black.withValues(alpha: 0.08),
              border: Border.all(color: Colors.white.withValues(alpha: _paying ? 0.8 : 0.3), width: 2),
            ),
            child: inside,
          ),
        ),
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            pot,
            if (t.pot > 0 && bets > 0)
              Text(
                '+ ${chipAmount(bets)} in bets',
                style: Toon.text(13, weight: FontWeight.w600, color: Colors.white70),
              ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (_paying) ...[
                  button(
                    'pay',
                    chosen.length > 1 ? 'Split it' : 'Pay',
                    Toon.green,
                    chosen.isEmpty ? null : _pay,
                  ),
                  button(
                    'pay cancel',
                    'Cancel',
                    Toon.card,
                    () => setState(() {
                      _paying = false;
                      _winners.clear();
                    }),
                  ),
                ] else if (atTable) ...[
                  if (bets > 0)
                    button(
                      'collect',
                      'Collect bets',
                      Toon.yellow,
                      () => _move({'op': 'gather'}, sound: Sfx.collect),
                    ),
                  if (t.middle > 0)
                    button('pay winner', 'Pay the winner', Toon.green, () => setState(() => _paying = true)),
                  if (t.middle == 0) button('ante', 'Everyone in…', Toon.card, _ante),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(
              Desktop.words(hint),
              key: const Key('chip hint'),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Toon.text(14, weight: FontWeight.w600, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> _askName(BuildContext context, {required String title, String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showToonDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: Toon.paper,
      title: Text(title),
      content: TextField(
        key: const Key('chip name'),
        controller: c,
        autofocus: true,
        maxLength: 20,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          key: const Key('chip name ok'),
          onPressed: () => Navigator.of(context).pop(c.text.trim()),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

// --- A seat's menu, turned to face them ---------------------------------------------

class _SeatMenu extends StatefulWidget {
  const _SeatMenu({
    required this.table,
    required this.seat,
    required this.turns,
    required this.canMove,
    required this.host,
    required this.atTable,
    this.claim = false,
  });

  final ChipTable table;
  final ChipSeat seat;
  final int turns;
  final bool canMove, host, atTable;

  /// "That's me": a seat typed in for someone without a phone, claimed
  /// from your own.
  final bool claim;

  @override
  State<_SeatMenu> createState() => _SeatMenuState();
}

class _SeatMenuState extends State<_SeatMenu> {
  /// Typing an amount for: bet, topup, set, take (null: the menu).
  String? _pad;
  var _text = '';

  ChipSeat get s => widget.seat;
  ChipTable get t => widget.table;

  void _done(Map<String, Object?> op) => Navigator.of(context).pop(op);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final sideways = widget.turns.isOdd;
    final maxW = min(340.0, (sideways ? size.height : size.width) - 32);
    final maxH = (sideways ? size.width : size.height) - 48;
    return Center(
      child: RotatedBox(
        quarterTurns: widget.turns,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
          child: Material(
            color: Toon.paper,
            borderRadius: BorderRadius.circular(22),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: _pad == null ? _menu() : _amount(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: Toon.text(19, weight: FontWeight.w700)),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    ),
  );

  Widget _button(String key, String label, Color color, VoidCallback? onTap, {IconData? icon}) => Padding(
    padding: const EdgeInsets.all(3),
    child: ToonButton(
      key: Key(key),
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 18, color: Toon.on(color)), const SizedBox(width: 6)],
          Flexible(
            child: Text(label, style: TextStyle(color: Toon.on(color))),
          ),
        ],
      ),
    ),
  );

  Widget _menu() {
    final call = t.toCall(s);
    final half = min(s.stack, max(t.unit, (t.middle / 2 / t.unit).round() * t.unit));
    final pot = min(s.stack, t.middle);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('${s.name} · ${chipAmount(s.stack)}'),
        if (widget.claim)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _button(
              'menu claim',
              'That\'s me: play ${s.name}\'s chips here',
              Toon.blue,
              () => _done({'op': 'adopt', 'p': s.id}),
              icon: Icons.how_to_reg_rounded,
            ),
          ),
        if (widget.canMove && s.stack > 0) ...[
          Text('Bet', style: Toon.text(14, color: Toon.muted)),
          Wrap(
            children: [
              if (call > 0)
                _button('menu call', 'Call ${chipAmount(call)}', Toon.green, () => _done(_bet(call))),
              if (t.middle > 0 && half > 0 && half != call)
                _button('menu half', '½ pot ${chipAmount(half)}', Toon.card, () => _done(_bet(half))),
              if (t.middle > 0 && pot > 0 && pot != half)
                _button('menu pot', 'Pot ${chipAmount(pot)}', Toon.card, () => _done(_bet(pot))),
              _button('menu all in', 'All in ${chipAmount(s.stack)}', Toon.red, () => _done(_bet(s.stack))),
              _button('menu amount', 'Other amount', Toon.yellow, () => setState(() => _pad = 'bet')),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          children: [
            if (widget.canMove && s.bet > 0)
              _button(
                'menu back',
                'Take back ${chipAmount(s.bet)}',
                Toon.card,
                () => _done({'op': 'back', 'p': s.id}),
                icon: Icons.undo_rounded,
              ),
            if (widget.host)
              _button(
                'menu topup',
                'Top up',
                Toon.card,
                () => setState(() => _pad = 'topup'),
                icon: Icons.add_circle_outline_rounded,
              ),
            if (widget.host)
              _button(
                'menu set',
                'Change stack',
                Toon.card,
                () => setState(() => _pad = 'set'),
                icon: Icons.edit_rounded,
              ),
            if (widget.atTable && t.middle > 0)
              _button(
                'menu take',
                'Take part of the pot',
                Toon.card,
                () => setState(() => _pad = 'take'),
                icon: Icons.call_split_rounded,
              ),
            if (widget.atTable && t.button != s.id)
              _button(
                'menu dealer',
                'Dealer button',
                Toon.card,
                () => _done({'op': 'button', 'p': s.id}),
                icon: Icons.radio_button_checked_rounded,
              ),
            if (widget.canMove)
              _button('menu rename', 'Rename', Toon.card, () async {
                final name = await _askName(context, title: 'Name', initial: s.name);
                if (name != null && name.isNotEmpty && mounted) {
                  _done({'op': 'rename', 'p': s.id, 'name': name});
                }
              }, icon: Icons.badge_rounded),
            if (widget.host)
              _button(
                'menu remove',
                'Leaves the table',
                Toon.card,
                () => _done({'op': 'remove', 'p': s.id}),
                icon: Icons.logout_rounded,
              ),
          ],
        ),
      ],
    );
  }

  Map<String, Object?> _bet(int n) => {'op': 'bet', 'p': s.id, 'n': n};

  Widget _amount() {
    final size = MediaQuery.sizeOf(context);
    final compact = (widget.turns.isOdd ? size.width : size.height) < 600;
    final value = int.tryParse(_text) ?? 0;
    final (title, limit) = switch (_pad) {
      'bet' => ('${s.name} bets', s.stack),
      'topup' => ('${s.name} tops up', 1 << 30),
      'set' => ('${s.name} now has', 1 << 30),
      _ => ('${s.name} takes from the pot', t.middle),
    };
    final ok = (value > 0 || _pad == 'set') && value <= limit;
    Widget key(String k) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: ToonButton(
          key: Key('key $k'),
          color: Toon.card,
          padding: EdgeInsets.symmetric(vertical: compact ? 3 : 10),
          onPressed: () => setState(() {
            if (k == 'del') {
              if (_text.isNotEmpty) _text = _text.substring(0, _text.length - 1);
            } else if (_text.length < 7) {
              _text = _text == '0' ? k : _text + k;
            }
          }),
          child: k == 'del'
              ? const Icon(Icons.backspace_outlined)
              : Text(k, style: Toon.text(20, weight: FontWeight.w700)),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(title),
        if (_pad == 'topup')
          Wrap(
            children: [
              for (final n in {t.start, t.start ~/ 2, t.start * 2})
                if (n > 0)
                  _button('topup $n', '+${chipAmount(n)}', Toon.card, () => setState(() => _text = '$n')),
            ],
          ),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: Toon.box(Toon.yellow, radius: 14, shadow: 2),
          child: Text(
            _text.isEmpty ? '0' : chipAmount(value),
            textAlign: TextAlign.center,
            style: Toon.text(compact ? 22 : 30, weight: FontWeight.w700, color: Toon.inkLight),
          ),
        ),
        const SizedBox(height: 4),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
          ['00', '0', 'del'],
        ])
          Row(children: [for (final k in row) key(k)]),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: ToonButton(
                color: Toon.card,
                padding: const EdgeInsets.symmetric(vertical: 12),
                onPressed: () => setState(() {
                  _pad = null;
                  _text = '';
                }),
                child: const Text('Back'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ToonButton(
                key: const Key('amount ok'),
                color: Toon.green,
                padding: const EdgeInsets.symmetric(vertical: 12),
                onPressed: ok ? () => _done({'op': _pad, 'p': s.id, 'n': value}) : null,
                child: Text(value > limit ? 'Too much' : 'OK'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// --- Setting up -------------------------------------------------------------------

/// Who's playing, the chips (a preset or your own colours and values) and
/// what everyone starts with; then Deal the chips.
class _Setup extends StatefulWidget {
  const _Setup({
    super.key,
    required this.shared,
    required this.members,
    required this.names,
    required this.chips,
    required this.start,
    required this.onStart,
    this.onCancel,
  });

  final bool shared;

  /// The party (everyone's own screen): they sit down by themselves (a
  /// name and what they're on).
  final List<(String, ScreenKind?)> members;

  /// Players without a phone of their own (all of them on one phone).
  final List<String> names;
  final List<ChipKind> chips;
  final int start;
  final void Function(List<String> names, List<ChipKind> chips, int start) onStart;
  final VoidCallback? onCancel;

  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  late final List<String> _names = [...widget.names];
  late List<ChipKind> _chips = [...widget.chips]..sort((a, b) => a.value.compareTo(b.value));
  late int _start = widget.start;

  int get _seats => _names.length + (widget.shared ? widget.members.length : 0);

  Widget _section(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Toon.text(17, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        child,
      ],
    ),
  );

  Widget _pill(String key, String label, {required bool on, VoidCallback? onTap, Widget? leading}) => Padding(
    padding: const EdgeInsets.only(right: 6, bottom: 6),
    child: ToonButton(
      key: Key(key),
      color: on ? Toon.yellow : Toon.card,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 6)],
          Text(
            label,
            style: Toon.text(15, weight: FontWeight.w700, color: on ? Toon.inkLight : null),
          ),
        ],
      ),
    ),
  );

  Future<void> _editChip(int i) async {
    final k = _chips[i];
    final v = await showKeypad(
      context,
      title: 'A ${k.color} chip is worth',
      color: chipColor(k.color),
      signed: false,
    );
    if (v == null || v <= 0) return;
    setState(() {
      _chips[i] = ChipKind(k.color, v);
      _chips.sort((a, b) => a.value.compareTo(b.value));
    });
  }

  void _recolour(int i) {
    final k = _chips[i];
    final used = {for (final c in _chips) c.color};
    final order = [...chipColors];
    var next = order.indexOf(k.color);
    for (var n = 0; n < order.length; n++) {
      next = (next + 1) % order.length;
      if (!used.contains(order[next])) break;
    }
    setState(() => _chips[i] = ChipKind(order[next], k.value));
  }

  @override
  Widget build(BuildContext context) {
    final preset = chipPresets
        .where((p) => '${[for (final k in p.chips) k.toJson()]}' == '${[for (final k in _chips) k.toJson()]}')
        .firstOrNull;
    final side = gutter(MediaQuery.sizeOf(context).width, 600);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(side, 4, side, 8),
            children: [
              _section(
                widget.shared ? 'At the table' : 'Who\'s playing',
                Wrap(
                  children: [
                    for (final (m, screen) in widget.members)
                      if (widget.shared)
                        _pill(
                          'member $m',
                          m,
                          on: false,
                          leading: Icon((screen ?? ScreenKind.phone).icon, size: 16, color: Toon.fg),
                        ),
                    for (final (i, n) in _names.indexed)
                      _pill(
                        'player $i',
                        n,
                        on: false,
                        onTap: () async {
                          final name = await _askName(context, title: 'Name', initial: n);
                          if (name == null || !mounted) return;
                          setState(() => name.isEmpty ? _names.removeAt(i) : _names[i] = name);
                        },
                        leading: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: seatColor(i + widget.members.length),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    if (_seats < 10)
                      _pill(
                        'add player',
                        widget.shared ? 'Someone without the app' : 'Add',
                        on: false,
                        leading: const Icon(Icons.person_add_rounded, size: 18),
                        onTap: () async {
                          final name = await _askName(context, title: 'Who\'s playing?');
                          if (name != null && name.isNotEmpty && mounted) setState(() => _names.add(name));
                        },
                      ),
                  ],
                ),
              ),
              _section(
                'Chips',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      children: [
                        for (final p in chipPresets)
                          _pill(
                            'preset ${p.name}',
                            p.name,
                            on: p == preset,
                            onTap: () => setState(() {
                              _chips = [...p.chips];
                              _start = p.start;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Toon.felt,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Toon.ink, width: Toon.outline),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          for (final (i, k) in _chips.indexed)
                            Padding(
                              padding: const EdgeInsets.all(4),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GestureDetector(
                                    key: Key('colour $i'),
                                    onTap: () => _recolour(i),
                                    child: CustomPaint(
                                      size: const Size(48, 40),
                                      painter: ChipPilePainter([(chipColor(k.color), 3)], chipWidth: 44),
                                    ),
                                  ).clickable,
                                  const SizedBox(height: 4),
                                  GestureDetector(
                                    key: Key('value $i'),
                                    onTap: () => _editChip(i),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                      decoration: Toon.box(Toon.cardFace, radius: 10, shadow: 1),
                                      child: Text(
                                        chipAmount(k.value),
                                        style: Toon.text(15, weight: FontWeight.w800, color: Toon.inkLight),
                                      ),
                                    ),
                                  ).clickable,
                                  if (_chips.length > 1)
                                    GestureDetector(
                                      key: Key('drop chip $i'),
                                      onTap: () => setState(() => _chips.removeAt(i)),
                                      child: const Padding(
                                        padding: EdgeInsets.all(2),
                                        child: Icon(Icons.close_rounded, size: 18, color: Colors.white70),
                                      ),
                                    ).clickable,
                                ],
                              ),
                            ),
                          if (_chips.length < 7)
                            Padding(
                              padding: const EdgeInsets.all(4),
                              child: ToonButton(
                                key: const Key('add chip'),
                                color: Toon.card,
                                padding: const EdgeInsets.all(10),
                                tooltip: 'Another colour',
                                onPressed: () => setState(() {
                                  final used = {for (final c in _chips) c.color};
                                  final colour = chipColors.firstWhere(
                                    (c) => !used.contains(c),
                                    orElse: () => 'grey',
                                  );
                                  _chips.add(ChipKind(colour, _chips.isEmpty ? 1 : _chips.last.value * 5));
                                }),
                                child: const Icon(Icons.add_rounded),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      Desktop.words(
                        'Tap a chip to change its colour, its number to change what it\'s worth.',
                      ),
                      style: Toon.text(13, color: Toon.muted),
                    ),
                  ],
                ),
              ),
              _section(
                'Everyone starts with',
                Wrap(
                  children: [
                    for (final n in {...startingStacks, _start}.toList()..sort())
                      _pill(
                        'start $n',
                        chipAmount(n),
                        on: n == _start,
                        onTap: () => setState(() => _start = n),
                      ),
                    _pill(
                      'start other',
                      'Other',
                      on: false,
                      onTap: () async {
                        final v = await showKeypad(context, title: 'Everyone starts with', signed: false);
                        if (v != null && v > 0) setState(() => _start = v);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(side, 4, side, 12),
          child: Row(
            children: [
              if (widget.onCancel != null) ...[
                ToonButton(
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  onPressed: widget.onCancel,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: ToonButton(
                  key: const Key('deal chips'),
                  color: Toon.green,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  onPressed: _seats >= 1 && _chips.isNotEmpty
                      ? () => widget.onStart(_names, _chips, _start)
                      : null,
                  child: Text(widget.onCancel != null ? 'Start a new game' : 'Deal the chips'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
