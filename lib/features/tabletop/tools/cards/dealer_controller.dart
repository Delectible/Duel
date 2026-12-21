import 'dart:async';
import 'dart:math';

import 'package:duel_engine/deck_table/deck_table.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/account/account.dart';
import '../../../../core/online/party.dart';

/// The card dealer's table, here or the party's: what everyone sees
/// ([view]) and the hands this phone may look at.
///
/// One phone ([DealerController.local]): the whole table lives here (saved
/// on the account, so it's there when you come back); [seat] is whoever
/// holds the phone, and moves are theirs.
///
/// The party's ([DealerController.shared]): the referee keeps the table
/// (`POST /v1/deck/<party>`); this phone reads `deck/{party}` and its own
/// `deck/{party}/hands/{uid}`. Moves go one at a time (a resend carries the
/// same id, so it counts once); there's nothing to guess ahead (the deck is
/// secret), so a move shows when the referee answers.
class DealerController extends ChangeNotifier {
  DealerController.local({this.account, List<String> names = const ['Player 1', 'Player 2']}) : party = null {
    final saved = account?.toolState(saveKey);
    DeckTable? t;
    if (saved?['table'] is Map) {
      try {
        t = DeckTable.fromJson(saved!['table']! as Map);
      } on Object {
        t = null;
      }
    }
    _table = t ?? DeckTable.local(names);
    seat = saved?['seat'] as String?;
    if (_table!.seat(seat) == null) seat = _table!.seats.firstOrNull?.id;
    view = DeckView.fromJson(_table!.public());
    loaded = true;
  }

  DealerController.shared(PartyService this.party) : account = null {
    _listen();
    unawaited(read());
    _members = _memberKey;
    party!.addListener(_partyChanged);
  }

  /// Where the one-phone table is saved ([Account.toolState]).
  static const saveKey = 'cards';

  final Account? account;
  final PartyService? party;
  DeckTable? _table;

  /// The table as this phone sees it.
  DeckView view = DeckView.empty();

  List<TableCard> _mine = const [], _passing = const [];
  int _version = -1, _handVersion = -1;
  final List<(Map<String, Object?>, Completer<bool>)> _pending = [];
  var _sending = false;
  var _disposed = false;
  StreamSubscription<Doc?>? _sub, _handSub;
  Timer? _relisten;
  String _members = '';
  final _rng = Random();

  /// The table has been heard from (always, on one phone).
  bool loaded = false;

  /// The last refusal or connection problem, shown for a moment.
  String? error;

  /// One phone: whoever holds it now (a seat id).
  String? seat;

  bool get shared => party != null;

  /// Deals and runs the table (on one phone, always).
  bool get host => !shared || (party?.isHost ?? false);

  /// Whose cards this phone acts for.
  String? get me => shared ? party?.uid : seat;

  /// A move is on its way to the referee.
  bool get busy => _pending.isNotEmpty;

  String? get _pid => party?.partyId;
  String get _memberKey => '${party?.members.map((m) => '${m.uid}:${m.persona.name}').join(',')}';

  /// The host's name (a party's), for "Waiting for Luca to deal".
  String get hostName {
    for (final m in party?.members ?? const <PartyMember>[]) {
      if (m.host) return m.you ? 'you' : m.persona.name;
    }
    return 'the host';
  }

  /// [id]'s hand, if this phone may see it (in a party, only yours).
  List<TableCard> hand(String? id) {
    final t = _table;
    if (t != null) return t.seat(id)?.hand ?? const [];
    return id != null && id == me ? _mine : const [];
  }

  /// The cards [id] is passing (Hearts), if this phone may see them.
  List<TableCard> passing(String? id) {
    final t = _table;
    if (t != null) return t.seat(id)?.passing ?? const [];
    return id != null && id == me ? _passing : const [];
  }

  bool get canUndo => view.lastWhat != null && (!shared || host || view.lastBy == me);

  /// One phone: the phone goes to [id].
  void pass(String id) {
    if (shared || seat == id) return;
    seat = id;
    _save();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _save() {
    final a = account, t = _table;
    if (a == null || t == null) return;
    a.saveToolState(saveKey, {'table': t.toJson(), 'seat': seat});
  }

  /// Makes a move (for [seat] on one phone; `as` in [op] acts for another
  /// seat). False if it's refused ([error] says why).
  Future<bool> apply(Map<String, Object?> op) {
    error = null;
    final t = _table;
    if (t != null) {
      try {
        t.apply({'as': seat, ...op});
      } on DeckError catch (e) {
        error = e.message;
        _notify();
        return Future.value(false);
      }
      if (t.seat(seat) == null) seat = t.seats.firstOrNull?.id;
      view = DeckView.fromJson(t.public());
      _save();
      _notify();
      return Future.value(true);
    }
    final move = {
      ...op,
      'id': '${party!.uid}-${DateTime.now().microsecondsSinceEpoch}-${_rng.nextInt(1 << 30)}',
    };
    final done = Completer<bool>();
    _pending.add((move, done));
    _notify();
    unawaited(_pump());
    return done.future;
  }

  // --- The party's table ------------------------------------------------------

  void _listen() {
    final pid = _pid, uid = party?.uid;
    if (pid == null || uid == null) return;
    void broke(Object _) {
      // A broken listener: listen again in a moment and catch up.
      _relisten?.cancel();
      _relisten = Timer(const Duration(seconds: 3), () {
        if (_disposed) return;
        _listen();
        unawaited(read());
      });
    }

    _sub?.cancel();
    _handSub?.cancel();
    _sub = party!.backend.watch('deck/$pid').listen(_heard, onError: broke);
    _handSub = party!.backend.watch('deck/$pid/hands/$uid').listen(_heardHand, onError: broke);
  }

  void _heard(Doc? d) {
    if (d == null || _disposed) return;
    _adopt(d);
  }

  void _heardHand(Doc? d) {
    if (d == null || _disposed) return;
    _adoptHand(d, (d['version'] as num?)?.toInt() ?? 0);
    _notify();
  }

  /// A newer table from the referee (an older one, arriving late, is
  /// ignored); an answer carries this phone's hand too.
  void _adopt(Doc d) {
    final v = (d['version'] as num?)?.toInt() ?? 0;
    if (v < _version) return;
    _version = v;
    view = DeckView.fromJson(d);
    loaded = true;
    final mine = d['mine'];
    if (mine is Map) _adoptHand(mine, v);
    _notify();
  }

  void _adoptHand(Map<Object?, Object?> d, int v) {
    if (v < _handVersion) return;
    _handVersion = v;
    _mine = [for (final c in (d['cards'] as List?) ?? const []) TableCard('$c')];
    _passing = [for (final c in (d['passing'] as List?) ?? const []) TableCard('$c')];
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
      final d = await party!.backend.call('/v1/deck/$pid', const {});
      if (!_disposed) _adopt(d);
    } on Object {
      // The live document will bring it.
    }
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
          answer = await party!.backend.call('/v1/deck/$_pid', op);
        } on OnlineError catch (e) {
          // Refused (a 4xx) is final; anything else is worth another go.
          if (e.status != null && e.status! < 500) refused = e.message;
        } on Object {
          // The network: try again (the id makes a repeat harmless).
        }
      }
      if (_disposed) break;
      _pending.removeAt(0);
      if (answer != null) {
        _adopt(answer);
        done.complete(true);
        continue;
      }
      if (refused != null) {
        error = refused;
        _notify();
        done.complete(false);
        continue;
      }
      // Still no network: everything waiting is dropped.
      error = 'Lost the connection: try again';
      final dropped = [..._pending];
      _pending.clear();
      _notify();
      done.complete(false);
      for (final (_, d) in dropped) {
        d.complete(false);
      }
      unawaited(read());
    }
    _sending = false;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _handSub?.cancel();
    _relisten?.cancel();
    party?.removeListener(_partyChanged);
    for (final (_, d) in _pending) {
      if (!d.isCompleted) d.complete(false);
    }
    super.dispose();
  }
}
