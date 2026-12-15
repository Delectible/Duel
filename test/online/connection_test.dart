import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

/// A bad connection never gets in the way of a game: dropped calls are sent
/// again, a stalled or broken listener is caught up, and a party that ended
/// meanwhile is forgotten.
void main() {
  late FakeServer server;
  late DateTime now;
  late PartyService luca, sam;

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await server.publish();
      await Future<void>.delayed(Duration.zero);
    }
  }

  setUp(() async {
    server = FakeServer();
    now = DateTime(2026);
    luca = PartyService(server.player('luca'), account: Account()..name = 'Luca', clock: () => now);
    sam = PartyService(server.player('sam'), account: Account()..name = 'Sam', clock: () => now);
    expect(await luca.create(), isNull);
    expect(await sam.join(luca.code!), isNull);
    await settle();
  });

  tearDown(() {
    luca.dispose();
    sam.dispose();
  });

  Future<(PartyService, PartyService)> started() async {
    expect(await luca.start('connect4'), isNull);
    await settle();
    final mover = luca.match!['turn'] == luca.seat ? luca : sam;
    return (mover, mover == luca ? sam : luca);
  }

  test('a move the network dropped is sent again while it still stands', () async {
    final (mover, other) = await started();
    final before = mover.match!['version'] as int;
    server.dropCalls = 1;
    expect(await mover.move({'column': 3}), isNull, reason: 'no error: it went on the second try');
    await settle();
    expect(other.match!['version'], greaterThan(before));
    expect(mover.trouble, isFalse);
  });

  test('a listener that stalls: the watchdog fetches the game', () async {
    final (mover, other) = await started();
    server.frozen = true;
    expect(await mover.move({'column': 3}), isNull);
    await settle();
    final heard = other.match!['version'];
    other.watchdog();
    await settle();
    expect(other.match!['version'], heard, reason: 'just heard from: nothing fetched');

    // A few quiet seconds: it asks the referee (not waiting for the clock).
    now = now.add(PartyService.quietFetch + const Duration(seconds: 1));
    other.watchdog();
    await settle();
    expect(other.match!['version'], mover.match!['version']);
    expect((other.match!['state']! as Map)['moves'], hasLength(1));
  });

  test('listeners that break are picked up again', () async {
    final (mover, other) = await started();
    server.breakListeners();
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 3200));
    await settle();
    expect(await mover.move({'column': 3}), isNull);
    await settle();
    expect(other.match!['version'], mover.match!['version'], reason: 'listening again');
    expect(other.trouble, isFalse);
  });

  test('a party that ended while the app was closed is forgotten; a live one is kept', () async {
    final id = luca.partyId!;
    // Sam's app closes; the party ends meanwhile (left a month: it expired).
    final account = sam.account;
    sam.dispose();
    await server.store.transaction((tx) async => tx.delete('parties/$id'));
    sam = PartyService(server.player('sam'), account: account, clock: () => now);
    expect(account.partyId, id);
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await settle();
    expect(sam.inParty, isFalse);
    expect(account.partyId, isNull, reason: 'the referee said the party has ended');
  });

  test('a new name reaches the party; a code whose party ended says so', () async {
    sam.account.name = 'Sammy';
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await settle();
    expect(luca.members.map((m) => m.persona.name), contains('Sammy'));

    final code = luca.code!;
    expect(await sam.leave(), isNull);
    expect(await luca.leave(), isNull);
    final kit = PartyService(server.player('kit'), account: Account()..name = 'Kit');
    addTearDown(kit.dispose);
    expect(await kit.join(code), anyOf('That party has ended', 'No party with that code'));
  });
}
