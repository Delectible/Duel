import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/app_info.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/profile_sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// Nothing online keeps going for nothing: a listener that keeps breaking
/// waits longer each time instead of asking the referee every 3 s.
void main() {
  testWidgets('a party listener that keeps breaking backs off (at most a minute apart)', (tester) async {
    final backend = _Broken();
    final account = Account()..partyId = 'p1';
    final party = PartyService(backend, account: account);
    await tester.pump(const Duration(minutes: 5));
    // Every 3 s would be 100 tries in five minutes; backing off (3, 6, 12,
    // 24, 48 s, then a minute apart) it's about ten.
    expect(backend.watched['parties/p1'], inInclusiveRange(2, 12));
    expect(backend.calls, lessThan(30));
    party.dispose();
  });

  testWidgets('a party listener refused right after the cached copy backs off too', (tester) async {
    final account = Account()
      ..name = 'Luca'
      ..partyId = 'p1';
    final backend = _HostGone(account, here: true, breaks: true);
    final party = PartyService(backend, account: account);
    await tester.pump(const Duration(minutes: 5));
    expect(backend.watched, inInclusiveRange(2, 12));
    party.dispose();
  });

  testWidgets('a profile listener that keeps breaking backs off too (at most 5 minutes apart)', (
    tester,
  ) async {
    final backend = _Broken();
    final party = PartyService(backend, account: Account()..name = 'Luca');
    final sync = ProfileSync(party)..start();
    await tester.pump(const Duration(minutes: 30));
    // Every 10 s would be 180 tries in half an hour.
    expect(backend.watched['profiles/me'], inInclusiveRange(2, 14));
    sync.dispose();
    party.dispose();
  });

  testWidgets('a party whose host has gone (nobody here to take the crown) is asked once a minute, '
      'not on every account change', (tester) async {
    final account = Account()
      ..name = 'Luca'
      ..partyId = 'p1';
    final backend = _HostGone(account);
    var now = DateTime(2026);
    final party = PartyService(backend, account: account, clock: () => now);
    await tester.pump(const Duration(seconds: 1));
    final launch = backend.checks;
    expect(launch, greaterThanOrEqualTo(1), reason: 'hello on launch');
    for (var i = 0; i < 20; i++) {
      account.volume = i / 20; // any change: a game settling, a stake
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(backend.checks - launch, lessThanOrEqualTo(1));
    now = now.add(const Duration(seconds: 61));
    account.volume = 1;
    await tester.pump();
    expect(backend.checks - launch, inInclusiveRange(1, 2), reason: 'a minute on: asked again');
    party.dispose();
  });
}

/// A party whose host is away, and so is everyone else.
class _HostGone implements OnlineBackend {
  _HostGone(this.account, {this.here = false, this.breaks = false});

  final Account account;

  /// The host is here after all (nothing to hand on).
  final bool here;

  /// The party's listener gives the cached copy, then breaks.
  final bool breaks;
  var checks = 0, watched = 0;

  Doc get _party => {
    'id': 'p1',
    'code': 'ABCDEF',
    'host': 'host',
    'members': ['host', 'me'],
    'away': here ? <String>[] : ['host', 'me'],
    'names': {'host': 'Sam', 'me': account.name},
    'avatars': {'me': account.avatar.toJson()},
    'versions': {'me': AppInfo.version},
  };

  @override
  Future<String> signIn() async => 'me';

  /// Live documents stay open, as Firestore's do.
  @override
  Stream<Doc?> watch(String path) {
    final out = StreamController<Doc?>(); // ignore: close_sinks
    if (path == 'parties/p1') {
      watched++;
      out.add(_party);
      if (breaks) out.addError(StateError('refused'));
    }
    return out.stream;
  }

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    if (path == '/v1/parties/p1/check') {
      checks++;
      return _party;
    }
    throw StateError('offline');
  }
}

/// The network is down: every listener breaks at once, every call fails.
class _Broken implements OnlineBackend {
  final watched = <String, int>{};
  var calls = 0;

  @override
  Future<String> signIn() async => 'me';

  @override
  Stream<Doc?> watch(String path) {
    watched[path] = (watched[path] ?? 0) + 1;
    return Stream<Doc?>.error(StateError('listener broke'));
  }

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    calls++;
    throw StateError('offline');
  }
}
