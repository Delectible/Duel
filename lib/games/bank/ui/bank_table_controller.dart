import 'dart:async';
import 'dart:math';

import 'package:duel_engine/bank/bank_table.dart';
import 'package:flutter/foundation.dart';

import '../../../core/online/party.dart';
import '../../../core/online/screen_kind.dart';

/// Bank!'s helper game: on this phone, or the party's on the referee
/// (`tools/{party}`'s `bank`), which every member's phone follows. Moves
/// show at once; party moves queue up and go to the referee one at a time
/// (resent with the same id if the network drops, so they count once), and
/// anything it refuses ("too late: the dice rolled again") is put back.
class BankTableController extends ChangeNotifier {
  BankTableController.local() : party = null {
    _server = BankTable();
    _view = _server;
    loaded = true;
  }

  BankTableController.shared(PartyService this.party) {
    _listen();
    unawaited(read());
    party!.addListener(_notify);
  }

  final PartyService? party;

  BankTable _server = BankTable();
  late BankTable _view = _server;
  int _n = -1;
  final List<(Map<String, Object?>, Completer<bool>)> _pending = [];
  var _sending = false;
  var _disposed = false;
  StreamSubscription<Doc?>? _sub;
  Timer? _relisten;
  final _rng = Random();

  /// The party's game has been heard from (or this phone's is ready).
  bool loaded = false;

  /// The last refusal or connection problem, shown for a moment.
  String? error;

  bool get shared => party != null;
  String? get uid => party?.uid;
  bool get host => !shared || (party?.isHost ?? false);

  /// The game as it stands, with this phone's moves on their way.
  BankTable get table => _view;

  /// The entry this phone plays (a party member's), or null.
  int? get me => shared ? _view.seatOf(uid) : null;

  /// What [p]'s phone is (a phone, a tablet, a computer), if it's someone's.
  ScreenKind? screenOf(int p) {
    final u = p < _view.uids.length ? _view.uids[p] : null;
    if (u == null) return null;
    return party?.members.where((m) => m.uid == u).firstOrNull?.screen;
  }

  String? get _pid => party?.partyId;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _listen() {
    final pid = _pid;
    if (pid == null) return;
    unawaited(_sub?.cancel());
    _sub = party!.backend
        .watch('tools/$pid')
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

  /// A newer game from the referee: everything still on its way goes on
  /// top of it (a move it already has counts once: same id).
  void _adopt(Doc d) {
    final b = d['bank'];
    loaded = true;
    if (b is! Map) {
      _rebuild();
      return;
    }
    final n = (b['n'] as num?)?.toInt() ?? 0;
    if (n < _n) return;
    _n = n;
    final t = b['table'];
    _server = t is Map ? BankTable.fromJson(t) : BankTable();
    _rebuild();
  }

  void _rebuild() {
    final view = _server.copy();
    for (final (op, _) in _pending) {
      try {
        view.apply(op, by: uid, host: host);
      } on BankTableError {
        // Someone else's move got there first; the referee will say.
      }
    }
    _view = view;
    _notify();
  }

  /// Asks the referee for the game.
  Future<void> read() async {
    final pid = _pid;
    if (pid == null) return;
    try {
      await party!.signedIn();
      final d = await party!.backend.call('/v1/tools/$pid', const {});
      if (!_disposed) _adopt(d);
    } on Object {
      // The live document will bring it.
    }
  }

  /// Makes a move: at once on screen; for the party it goes to the
  /// referee. False if refused.
  Future<bool> apply(Map<String, Object?> op) {
    error = null;
    final move = {
      ...op,
      'id': '${uid ?? 'here'}-${DateTime.now().microsecondsSinceEpoch}-${_rng.nextInt(1 << 30)}',
    };
    final t = _view.copy();
    try {
      t.apply(move, by: uid, host: host);
    } on BankTableError catch (e) {
      error = e.message;
      _notify();
      return Future.value(false);
    }
    if (!shared) {
      _server = t;
      _view = t;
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
          answer = await party!.backend.call('/v1/tools/$_pid', {'tool': 'bank', 'op': op});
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
    unawaited(_sub?.cancel());
    _relisten?.cancel();
    party?.removeListener(_notify);
    for (final (_, d) in _pending) {
      if (!d.isCompleted) d.complete(false);
    }
    super.dispose();
  }
}
