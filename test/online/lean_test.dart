import 'dart:async';

import 'package:duel/core/account/account.dart';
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

  testWidgets('a profile listener that keeps breaking backs off too (at most 5 minutes apart)', (tester) async {
    final backend = _Broken();
    final party = PartyService(backend, account: Account()..name = 'Luca');
    final sync = ProfileSync(party)..start();
    await tester.pump(const Duration(minutes: 30));
    // Every 10 s would be 180 tries in half an hour.
    expect(backend.watched['profiles/me'], inInclusiveRange(2, 14));
    sync.dispose();
    party.dispose();
  });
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
