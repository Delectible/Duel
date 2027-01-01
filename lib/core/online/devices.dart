import 'dart:async';

import 'package:flutter/foundation.dart';

import 'doing.dart';
import 'party.dart';

/// Another of your devices (linked: the same player), in the app now.
@immutable
class OtherDevice {
  const OtherDevice({required this.id, required this.label, required this.platform, required this.doing});

  final String id;

  /// "Android phone", "iPad", "Browser"…
  final String label;

  /// android / ios / web.
  final String platform;
  final DoingNow doing;

  bool get browser => platform == 'web';
  bool get tablet => label.contains('iPad') || label.contains('tablet');

  /// For sentences: "your phone", "your browser", "your iPad".
  String get name => browser
      ? 'browser'
      : tablet
      ? label
      : label.endsWith('phone')
      ? 'phone'
      : label;

  /// At [kind] (`match` / `cash` / `bj`) [id] right now.
  bool isAt(String kind, String? id) => doing.kind == kind && id != null && doing.id == id;

  @override
  bool operator ==(Object other) =>
      other is OtherDevice &&
      other.id == id &&
      other.label == label &&
      other.platform == platform &&
      other.doing == doing;

  @override
  int get hashCode => Object.hash(id, label, platform, doing);
}

/// Where the referee has you seated at the shared tables (cash or
/// Blackjack), from `players/{uid}.at`.
@immutable
class SeatAt {
  const SeatAt(this.kind, this.id, this.name);

  /// `cash` or `bj`.
  final String kind;

  /// The stake or table id.
  final String id;

  /// "the Kitchen Table".
  final String name;

  /// As [HeldSeat.where] has it: `cash:kitchen`.
  String get key => '$kind:$id';

  static SeatAt? fromJson(Object? j) {
    if (j is! Map || j['kind'] is! String || j['id'] is! String) return null;
    return SeatAt(j['kind']! as String, j['id']! as String, '${j['name'] ?? 'your table'}');
  }
}

/// Your other devices, live: `players/{uid}` (only you read it; the
/// referee writes it on hellos and when you sit down or get up). It says
/// which of your devices are in the app and what each is doing, where you
/// sit at the shared tables ([at]), and the party you're in (adopted here
/// the moment another device joins one). A device that follows another
/// only ever reads: nothing it does here is written back, so two devices
/// can't set each other off.
class MyDevices extends ChangeNotifier {
  MyDevices(
    this.party, {
    required this.installId,
    DateTime Function()? clock,
    @visibleForTesting this.recheck = const Duration(seconds: 30),
  }) : _clock = clock ?? DateTime.now;

  final PartyService party;

  /// This device (left out of [others]).
  final String installId;
  final DateTime Function() _clock;

  /// How often [others] is worked out again (a device that goes quiet
  /// drops off without its document changing).
  final Duration recheck;

  /// A device seen this long ago (and not away) is in the app (as the
  /// referee's `Outbox.presentFor`).
  static const presentFor = Duration(minutes: 4);

  /// The player document has come at least once.
  bool heard = false;

  Doc? _player;
  StreamSubscription<Doc?>? _sub;
  Timer? _tick, _again;
  String? _watching;
  Object? _lastParty;
  var _disposed = false;

  /// Your other devices in the app now, latest seen first.
  List<OtherDevice> others = const [];

  /// Where the referee has you seated (a cash or Blackjack table), or null.
  SeatAt? get at => SeatAt.fromJson(_player?['at']);

  /// This player is backed up with [service] (`play`, `gc`; see GamerLink).
  bool backedUpWith(String service) => ((_player?['games'] as Map?) ?? const {})[service] is String;

  /// Another device of yours is in the app.
  bool get othersHere => others.isNotEmpty;

  /// The other device at [kind] [id] (a match, a cash or Blackjack table).
  OtherDevice? atWith(String kind, String? id) => others.where((d) => d.isAt(kind, id)).firstOrNull;

  /// Starts following (once signed in); again as whoever is signed in
  /// after a restart.
  Future<void> start() async {
    if (_disposed) return;
    final uid = await party.signedIn();
    if (_disposed || uid == _watching) return;
    _watching = uid;
    _player = null;
    heard = false;
    _listen();
    _tick ??= Timer.periodic(recheck, (_) => _work());
  }

  void _listen() {
    unawaited(_sub?.cancel());
    final uid = _watching;
    if (uid == null || _disposed) return;
    _sub = party.backend
        .watch('players/$uid')
        .listen(
          (d) {
            if (_watching != uid) return;
            _player = d;
            heard = true;
            _work();
          },
          onError: (Object e) {
            debugPrint('devices: listener broke ($e): again in 5 s');
            _again?.cancel();
            _again = Timer(const Duration(seconds: 5), _listen);
          },
        );
  }

  /// Another device joined a party: this one follows it at once (it hears
  /// it only when the party changes on the server, never on every update).
  void _adopt() {
    final p = _player?['party'];
    // This device is making or joining a party itself right now: it
    // follows its own answer (tried again on the next check).
    // (In none: noted at once, so that joining the same one again counts.)
    if (p == null) _lastParty = null;
    if (p == _lastParty || party.busy) return;
    _lastParty = p;
    if (p is String && party.partyId == null) {
      debugPrint('devices: following party $p');
      party.adopt(p, live: true);
    }
  }

  void _work() {
    if (_disposed) return;
    _adopt();
    final now = _clock().millisecondsSinceEpoch;
    final devices = _player?['devices'];
    final list = <(int, OtherDevice)>[];
    if (devices is Map) {
      for (final MapEntry(:key, :value) in devices.entries) {
        if (key == installId || value is! Map || value['away'] == true) continue;
        final seen = value['seen'];
        // (A device that says hello less often says how often: `beat`.)
        final beat = value['beat'];
        final slack = beat is int && beat > 120 ? (beat.clamp(120, 900) - 120) * 1000 : 0;
        if (seen is! int || now - seen > presentFor.inMilliseconds + slack) continue;
        final d = value['doing'];
        final platform = value['platform'] is String ? value['platform']! as String : 'android';
        list.add((
          seen,
          OtherDevice(
            id: '$key',
            platform: platform,
            label: value['label'] is String ? value['label']! as String : _labelFor(platform),
            doing: d is Map && d['kind'] is String
                ? DoingNow(d['kind']! as String, game: d['game'] as String?, id: d['id'] as String?)
                : DoingNow.home,
          ),
        ));
      }
    }
    list.sort((a, b) => b.$1.compareTo(a.$1));
    final next = [for (final (_, d) in list) d];
    final changed = !listEquals(next, others);
    others = next;
    if (changed || _player != _shown) {
      _shown = _player;
      notifyListeners();
    }
  }

  Doc? _shown;

  static String _labelFor(String platform) => switch (platform) {
    'web' => 'Browser',
    'ios' => 'iPhone',
    _ => 'Android phone',
  };

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _again?.cancel();
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
