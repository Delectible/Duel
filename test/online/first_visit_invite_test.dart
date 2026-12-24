import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/push.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';
import 'social_fakes.dart';

/// Invites reach an app that's open whatever happened as it opened: on a
/// first visit (still typing a name, so nobody yet), or offline.
void main() {
  Future<void> invited(
    WidgetTester tester,
    FakeServer srv,
    Phone sam,
    List<PushNote> heard,
    Phone luca,
  ) async {
    expect(await sam.social.friends.addByCode(luca.social.friends.code!), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect([for (final n in heard) n.data['kind']], ['friend']);
    expect(await sam.social.friends.invite(luca.auth.currentUid!), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect([for (final n in heard) n.data['kind']], ['friend', 'invite']);
    sam.social.dispose();
    luca.social.dispose();
  }

  testWidgets('a first visit: named after the app opened', (tester) async {
    final srv = FakeServer(outbox: true)..now = DateTime.now();
    final sam = Phone(srv, uid: 'sam', account: Account()..name = 'Sam')..social.start();
    // Safari: no push, no player yet.
    final account = Account();
    final luca = Phone(
      srv,
      account: account,
      push: FakePush(tokenValue: null),
      signInTakes: const Duration(milliseconds: 600),
      platform: 'web',
    )..social.start();
    final heard = <PushNote>[];
    luca.social.received.listen(heard.add);
    await tester.pump(const Duration(seconds: 5));
    account
      ..name = 'Luca'
      ..tipShown('welcome');
    await tester.pump(const Duration(seconds: 2));
    await invited(tester, srv, sam, heard, luca);
  });

  testWidgets('opened offline, online later', (tester) async {
    final srv = FakeServer(outbox: true)
      ..now = DateTime.now()
      ..offline = true;
    final account = Account()..name = 'Luca';
    final luca = Phone(
      srv,
      account: account,
      push: FakePush(tokenValue: null),
      signInTakes: const Duration(milliseconds: 600),
    )..social.start();
    final heard = <PushNote>[];
    luca.social.received.listen(heard.add);
    await tester.pump(const Duration(seconds: 30));
    srv.offline = false;
    final sam = Phone(srv, uid: 'sam', account: Account()..name = 'Sam')..social.start();
    unawaited(luca.social.hello(force: true));
    await tester.pump(const Duration(seconds: 2));
    await invited(tester, srv, sam, heard, luca);
  });
}
