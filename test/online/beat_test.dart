import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';
import 'social_fakes.dart';

/// How often an open app writes to the referee when nothing's happening:
/// a hello every ten minutes (it was two). Only with a referee that says
/// it understands (`beats`): with an older one, as before. (The tables'
/// check-ins: stall_test.dart.)
void main() {
  tearDown(() => Away.set(false));

  int hellos(FakeServer srv) => srv.calls.where((c) => c.path == '/v1/hello').length;

  Future<void> anHour(WidgetTester tester, FakeServer srv) async {
    for (var m = 0; m < 60; m++) {
      srv.now = srv.now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
    }
  }

  testWidgets('an open app, an hour: six hellos, and friends see it online all the while', (tester) async {
    final srv = FakeServer();
    final luca = Phone(srv, uid: 'luca', account: Account()..name = 'Luca')..social.start();
    final sam = Phone(srv, uid: 'sam', account: Account()..name = 'Sam')..social.start();
    await tester.pump(const Duration(seconds: 5));
    for (final (who, other) in [('sam', 'luca'), ('luca', 'sam')]) {
      await srv.referee.addFriend(
        server.Player(uid: who, name: who),
        code: (await srv.store.get('players/$other'))!['friendCode']! as String,
      );
    }
    sam.dispose();
    final before = hellos(srv);
    var online = 0;
    for (var m = 0; m < 60; m++) {
      srv.now = srv.now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      final friends =
          (await srv.referee.friendsOf(const server.Player(uid: 'sam', name: 'Sam')))['friends']! as List;
      if ((friends.single as Map)['online'] == true) online++;
    }
    expect(hellos(srv) - before, 6);
    expect(online, 60);
    // The app goes to the background: said at once, and nothing after.
    Away.set(true);
    await tester.pump(const Duration(seconds: 5));
    final friends =
        (await srv.referee.friendsOf(const server.Player(uid: 'sam', name: 'Sam')))['friends']! as List;
    expect((friends.single as Map)['online'], isFalse);
    final quiet = hellos(srv);
    await anHour(tester, srv);
    expect(hellos(srv), quiet);
    luca.dispose();
  });

  testWidgets('an older referee: a hello every two minutes, as before', (tester) async {
    final srv = FakeServer()..older = true;
    final luca = Phone(srv, uid: 'luca', account: Account()..name = 'Luca')..social.start();
    await tester.pump(const Duration(seconds: 5));
    final before = hellos(srv);
    await anHour(tester, srv);
    expect(hellos(srv) - before, 30);
    expect(
      ((await srv.store.get('players/luca'))!['devices']! as Map).values.single,
      isNot(contains('beat')),
    );
    luca.dispose();
  });
}
