import 'dart:async';

import 'package:duel_engine/scoreboard/scoreboard.dart';
import 'package:flutter/foundation.dart';

import '../../../core/account/account.dart';
import '../../../core/online/party.dart';
import '../../../core/online/party_doc.dart';
import '../../../core/online/screen_kind.dart';

/// A scoreboard in use: on this phone (saved in the account), or the
/// party's (on the referee, the same for everyone; changes go there and
/// come back live). Rights follow [ScoreBoard.apply]: here you can do
/// anything; shared, you add yourself once (or claim the entry typed in
/// for you) and change your own score (the host can keep the score alone,
/// or let anyone change any), and the host can do anything. The board's
/// dice rolls and timer show on every phone.
class ScorerController extends ChangeNotifier {
  /// A board on this phone ([id] in the account's saved boards).
  ScorerController.local({required this.account, required ScoreBoard board, required this.id})
    : party = null,
      _board = board; // ignore: prefer_initializing_formals

  /// The party's board. [seat]: the host opening it gives everyone in the
  /// party an entry (theirs, on their phone).
  ScorerController.shared({required this.account, required PartyService this.party, bool seat = false})
    : id = 'party',
      _board = ScoreBoard(selfScores: true) {
    final pid = party!.party?['id'] as String?;
    if (pid != null) {
      _doc = PartyDoc(
        party!,
        'boards/$pid',
        ask: () => party!.backend.call('/v1/boards/$pid'),
        heard: _heard,
      );
      // Make sure it exists (and pick up the members).
      unawaited(_send(seat ? const {'op': 'seat'} : const {}));
    }
    party!.addListener(_notify);
  }

  final Account account;
  final PartyService? party;
  final String id;

  ScoreBoard _board;
  ScoreBoard get board => _board;

  PartyDoc? _doc;
  var _disposed = false;
  int _version = -1;

  /// The referee's clock less this phone's (its answers say), for the
  /// board's timer.
  int _skew = 0;

  /// Now, on the referee's clock (ms).
  int get serverNow => DateTime.now().millisecondsSinceEpoch + _skew;

  /// The last refusal or connection problem, shown for a moment.
  String? error;

  /// Last change per player (the "+3" bubble), with when.
  final Map<String, (int, DateTime)> recent = {};

  bool get shared => party != null;
  bool get loaded => !shared || _loaded;
  bool _loaded = false;

  String? get uid => party?.uid;
  bool get host => !shared || (party?.isHost ?? false);

  ScorePlayer? get me => shared ? _board.players.where((p) => p.uid == uid).firstOrNull : null;

  bool canScore(ScorePlayer p) =>
      host || _board.anyoneScores || (_board.selfScores && p.uid != null && p.uid == uid);
  bool canEdit(ScorePlayer p) => host || (p.uid != null && p.uid == uid);
  bool get canAddSelf => shared && me == null;

  /// Entries typed in for someone without a phone (one may be you).
  List<ScorePlayer> get unowned => [
    for (final p in _board.players)
      if (p.uid == null) p,
  ];

  /// What [p]'s player is on (a phone, a tablet, a computer), if the entry
  /// is a party member's.
  ScreenKind? screenOf(ScorePlayer p) =>
      p.uid == null ? null : party?.members.where((m) => m.uid == p.uid).firstOrNull?.screen;
  bool get canAddAny => host;
  bool get canSettings => host;
  bool get canNextRound => host || _board.anyoneScores;

  void _heard(Doc d) {
    if (_disposed) return;
    final now = d['now'];
    if (now is int) _skew = now - DateTime.now().millisecondsSinceEpoch;
    final v = (d['version'] as num?)?.toInt() ?? 0;
    if (v < _version) return;
    _version = v;
    final b = d['board'];
    if (b is Map) {
      _board = ScoreBoard.fromJson(b);
      if (_waits.isNotEmpty) _sure = _board.copy();
      _loaded = true;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Applies a change: at once here (and saved), or optimistically for a
  /// shared board while the referee checks it (put back if refused).
  Future<bool> apply(Map<String, Object?> op) async {
    error = null;
    final before = _board.copy(), version = _version;
    try {
      _board.apply(op, by: uid, host: host, now: serverNow);
    } on ScoreError catch (e) {
      error = e.message;
      _notify();
      return false;
    }
    if (op['op'] == 'score') {
      final pid = op['id']! as String;
      final prev = recent[pid];
      final fresh = prev != null && DateTime.now().difference(prev.$2).inMilliseconds < 1600;
      recent[pid] = ((fresh ? prev.$1 : 0) + (op['delta']! as int), DateTime.now());
    }
    _notify();
    if (!shared) {
      account.saveScoreBoard(id, _board.toJson());
      return true;
    }
    if (_waits.isEmpty) _sure = before;
    _waits.add(op);
    final ok = await _send(op);
    _waits.remove(op);
    // (Put back, unless the referee's has come meanwhile: that's the truth.)
    if (!ok && !_disposed && _version == version) {
      final now = (_sure ?? before).copy();
      for (final o in _waits) {
        try {
          now.apply(o, by: uid, host: host, now: serverNow);
        } on ScoreError {
          // The referee will say so.
        }
      }
      _board = now;
      _notify();
    }
    return ok;
  }

  /// The board before the first change still on its way ([_waits]): what a
  /// change that failed goes back to, with the others made again.
  ScoreBoard? _sure;
  final _waits = <Map<String, Object?>>[];

  /// One at a time, in order: the referee knows a resend by the last
  /// number it had from this player.
  Future<void> _line = Future.value();

  Future<bool> _send(Map<String, Object?> op) {
    final sent = _line.then((_) => _say(op));
    _line = sent;
    return sent;
  }

  Future<bool> _say(Map<String, Object?> op) async {
    final pid = party?.party?['id'] as String?;
    if (pid == null) return false;
    try {
      await party!.signedIn();
      _heard(await party!.callOnce('/v1/boards/$pid', op));
      return true;
    } on OnlineError catch (e) {
      error = e.message;
      _notify();
      return false;
    } on Object {
      error = 'Lost the connection: try again';
      _notify();
      return false;
    }
  }

  // --- Shortcuts ---------------------------------------------------------------

  Future<bool> score(ScorePlayer p, int delta, {String? note}) =>
      apply({'op': 'score', 'id': p.id, 'delta': delta, 'note': ?note});

  /// A special score: [self] to [p], [others] to everyone else.
  Future<void> quick(ScorePlayer p, int self, int others, String note) async {
    if (self != 0) await score(p, self, note: note);
    if (others != 0) {
      for (final q in [..._board.players]) {
        if (q.id != p.id) await score(q, others, note: '$note (${p.name})');
      }
    }
  }

  Future<bool> addPlayer(String name, int color, {bool self = false}) =>
      apply({'op': 'add', 'name': name, 'color': color, 'self': self});

  /// A party member by uid, as everyone sees them ("You" for yours).
  String nameOf(String? uid) {
    if (uid == null) return 'Someone';
    if (uid == this.uid) return 'You';
    return party?.members.where((m) => m.uid == uid).firstOrNull?.persona.name ??
        _board.players.where((p) => p.uid == uid).firstOrNull?.name ??
        'Someone';
  }

  /// "That's me": [p] (typed in for someone without a phone) is yours.
  Future<bool> claim(ScorePlayer p) => apply({'op': 'adopt', 'id': p.id});

  Future<bool> undo() => apply({'op': 'undo'});

  /// Team / player bags so far in Spades: the last digit of the score.
  int bags(ScorePlayer p) => (_board.score(p.id) % 10 + 10) % 10;

  @override
  void dispose() {
    _disposed = true;
    _doc?.dispose();
    party?.removeListener(_notify);
    super.dispose();
  }
}
