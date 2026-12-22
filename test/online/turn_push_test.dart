import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';
import 'social_fakes.dart';

/// "Your turn" notifications (1.13): sent by the call that made it your
/// turn, only while your app is away, never with the switch off; kept only
/// while the turn lasts. (What FCM is told: the server's social_test.)
void main() {
  tearDown(() => Away.set(false));

  testWidgets('away: the move that makes it your turn sends it; the switch off, nothing', (tester) async {
    final srv = FakeServer(outbox: true);
    final lucaAccount = Account()..name = 'Luca', samAccount = Account()..name = 'Sam';
    final luca = Phone(
      srv,
      uid: 'luca',
      account: lucaAccount,
      push: FakePush(tokenValue: 'luca-token'),
    )..social.start();
    final sam = Phone(
      srv,
      uid: 'sam',
      account: samAccount,
      push: FakePush(tokenValue: 'sam-token'),
    )..social.start();
    await tester.pump(const Duration(seconds: 5));
    expect(await luca.party.create(), isNull);
    expect(await sam.party.join(luca.party.code!), isNull);
    expect(await luca.party.start('connect4'), isNull);
    await tester.pump(const Duration(seconds: 2));

    List<String> turns() => [
      for (final s in srv.pusher.sent)
        if (s.push.data['kind'] == 'turn') s.token,
    ];
    Phone mover() => luca.party.waitingOnYou ? luca : sam;
    Phone waiter() => luca.party.waitingOnYou ? sam : luca;
    Future<void> play(Phone p, int column) async {
      expect(await p.party.move({'column': column}), isNull);
      await tester.pump(const Duration(seconds: 1));
    }

    // Both in the app: moves, and nobody is notified.
    await play(mover(), 0);
    await play(mover(), 1);
    expect(turns(), isEmpty);
    // The one waiting puts the app away: their turn is said, by the move.
    final away = waiter(), here = mover();
    final account = away == luca ? lucaAccount : samAccount;
    final token = away == luca ? 'luca-token' : 'sam-token';
    // (Away is the whole test's: the other phone's hello is put right after.)
    Away.set(true);
    await tester.pump(const Duration(seconds: 2));
    await srv.referee.hello(server.Player(uid: here == luca ? 'luca' : 'sam', name: 'x'), {
      'installId': here.ids.installId,
      'name': 'x',
      'away': false,
    });
    await play(here, 2);
    expect(turns(), [token]);
    final push = srv.pusher.sent.last.push;
    expect(push.ttl!.inSeconds, inInclusiveRange(20, 60), reason: 'not after the turn has run out');
    expect(push.tag, 'game-${luca.party.partyId}');
    // They play (still "away" to the referee), switch "Your turn" off:
    // told at once, and the next turn is quiet.
    srv.pusher.sent.clear();
    await play(away, 3);
    account.turnPush = false;
    await tester.pump(const Duration(seconds: 2));
    final device =
        ((await srv.store.get('players/${away == luca ? 'luca' : 'sam'}'))!['devices']! as Map).values.single
            as Map;
    expect(device['mute'], ['turn']);
    await play(here, 4);
    expect(turns(), isEmpty);
    // Back on: said again.
    await play(away, 5);
    account.turnPush = true;
    await tester.pump(const Duration(seconds: 2));
    await play(here, 6);
    expect(turns(), [token]);
    luca.dispose();
    sam.dispose();
  });
}
