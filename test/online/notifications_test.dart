import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/push.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/friends/notifications_group.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:duel/core/online/party.dart';

import 'fake_server.dart';
import 'social_fakes.dart';

/// Whether a phone lets Duel show notifications: asked again after a
/// reinstall, said in Settings, and a test that arrives with Duel closed.
void main() {
  Future<Phone> settings(WidgetTester tester, FakeServer srv, FakePush push) async {
    final phone = Phone(srv, uid: 'luca', account: Account()..name = 'Luca', push: push)..social.start();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(
      PartyScope(
        party: phone.party,
        child: MaterialApp(
          theme: Toon.theme(),
          home: const Scaffold(body: SingleChildScrollView(child: NotificationsGroup())),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return phone;
  }

  testWidgets('a reinstall: the account remembers asking, the phone never has, so it asks', (tester) async {
    final srv = FakeServer(outbox: true);
    final push = FakePush()..askedHere = false;
    final phone = Phone(srv, uid: 'luca', account: Account()..name = 'Luca', push: push)..social.start();
    phone.account.tipShown('push.asked');
    await tester.pump(const Duration(seconds: 1));
    expect(push.asks, 0);
    expect(await phone.party.create(), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(push.asks, 1);
    // Once is enough.
    await phone.social.askForNotifications();
    expect(push.asks, 1);
    phone.social.dispose();
  });

  testWidgets('off: Settings says so, and a tap asks (or opens the phone\'s page); then the test', (
    tester,
  ) async {
    final push = FakePush()..permission = PushAllowed.off;
    final phone = await settings(tester, FakeServer(outbox: true), push);
    expect(find.byKey(const Key('notifications test')), findsNothing);
    await tester.tap(find.byKey(const Key('notifications off')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(push.insisted, 1);
    expect(find.byKey(const Key('notifications test')), findsOneWidget);
    phone.social.dispose();
  });

  testWidgets('switched off in the phone\'s settings meanwhile: said on coming back', (tester) async {
    final push = FakePush()..permission = PushAllowed.on;
    final phone = await settings(tester, FakeServer(outbox: true), push);
    push.permission = PushAllowed.off;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('notifications off')), findsOneWidget);
    phone.social.dispose();
  });

  testWidgets('a test: sent to this phone some seconds later', (tester) async {
    final srv = FakeServer(outbox: true);
    final phone = await settings(tester, srv, FakePush(tokenValue: 'here')..permission = PushAllowed.on);
    await tester.tap(find.byKey(const Key('notifications test')));
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Close Duel now'), findsOneWidget);
    expect(srv.pusher.sent, isEmpty);
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(seconds: 1));
    expect([for (final s in srv.pusher.sent) (s.token, s.push.data['kind'])], [('here', 'test')]);
    expect(find.textContaining('Sent.'), findsOneWidget);
    phone.social.dispose();
  });

  testWidgets('Android: what the phone itself says and keeps', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('duel/device'), (
      c,
    ) async {
      asked.add(c.method);
      return false;
    });
    expect(await FcmPush().allowed(), PushAllowed.off);
    expect(await FcmPush().asked(remembered: true), isFalse);
    expect(asked, ['notificationsOn', 'wasPushAsked']);
    debugDefaultTargetPlatformOverride = null;
  });
}
