import 'dart:async';

import 'party.dart';

/// A party helper's shared document (`tools/…`, `boards/…`), followed for as
/// long as the helper is open. Its rules let only those named in it read it,
/// so one that isn't there yet, or hasn't heard you joined, refuses you, and
/// Firestore ends the listener: then the referee is asked ([ask]: makes it,
/// with you in it), and it's listened to again. At once the first time,
/// then after 3 s, 6 s… up to a minute.
class PartyDoc {
  PartyDoc(this.party, this.path, {required this.ask, required this.heard}) {
    _listen();
  }

  final PartyService party;
  final String path;
  final Future<Doc> Function() ask;
  final void Function(Doc d) heard;

  StreamSubscription<Doc?>? _sub;
  Timer? _again, _lasts;
  var _closed = false;
  var _wait = Duration.zero;

  void _listen() {
    _sub = party.backend.watch(path).listen((d) {
      if (d == null || _closed) return;
      // (A kept copy comes first, also of one that's then refused: only a
      // listener that lasts counts.)
      if (_wait > Duration.zero) {
        _lasts ??= Timer(const Duration(seconds: 20), () {
          _wait = Duration.zero;
          _lasts = null;
        });
      }
      heard(d);
    }, onError: (Object _) => _broke());
  }

  void _broke() {
    if (_closed) return;
    _lasts?.cancel();
    _lasts = null;
    unawaited(_sub?.cancel());
    _again?.cancel();
    _again = Timer(_wait, () async {
      try {
        await party.signedIn();
        final d = await ask();
        if (!_closed) heard(d);
      } on Object {
        // No line, or the party's over: the next go finds out.
      }
      if (!_closed) _listen();
    });
    final next = _wait == Duration.zero ? const Duration(seconds: 3) : _wait * 2;
    _wait = next > const Duration(minutes: 1) ? const Duration(minutes: 1) : next;
  }

  void dispose() {
    _closed = true;
    _lasts?.cancel();
    _again?.cancel();
    unawaited(_sub?.cancel());
  }
}
