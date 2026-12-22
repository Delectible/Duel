import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/features/settings/your_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'comply_harness.dart';

/// "Delete my data", end to end: Settings, the typed word, the server's
/// copy gone, this device a new player on the welcome screen, and the
/// player's other device dropped the same way.
void main() {
  for (final look in Comply.looks) {
    testWidgets('delete my data, ${look.$1}', (tester) async {
      Comply.use(tester, look);
      final c = Comply(tester);
      await c.open(dark: look.$3);
      final uid = c.luca.party.uid!;
      final sam = await c.phone('Sam');
      expect(await c.run(() => sam.social.friends.addByCode(c.luca.social.friendCode!)), isNull);
      // The "New friend" banner: out of the way.
      await c.wait(11000);
      // Luca on a second device (a laptop), same player.
      final laptop = await c.phone('Luca', uid: uid);
      c.luca.account.rememberTab('store', 'felts');
      expect(c.naming(uid).length, greaterThan(3));

      await c.go(const SettingsScreen());
      await c.tap(find.byKey(const Key('delete my data')));
      expect(find.byKey(const Key('delete dialog')), findsOneWidget);
      expect(find.text('Your friends, and you from their lists'), findsOneWidget);
      await shot(tester, 'delete_${look.$1}');
      // Nothing happens until the word is typed.
      await tester.tap(find.byKey(const Key('delete go')), warnIfMissed: false);
      await c.wait();
      expect(c.srv.store.docs['players/$uid'], isNotNull);
      await tester.enterText(find.byKey(const Key('delete typed')), 'delete');
      await c.wait(100);
      await c.tap(find.byKey(const Key('delete go')));
      await c.wait(600);

      // The server keeps nothing of them but the marker.
      expect(c.naming(uid), isEmpty);
      expect(c.srv.store.docs['deleted/$uid'], isNotNull);
      // This device: a new player on the welcome screen, nothing remembered.
      expect(find.byKey(const Key('delete dialog')), findsNothing);
      expect(find.byType(SettingsScreen), findsNothing);
      // A first open again, from its first step (nothing remembered, the age answer included).
      expect(find.byKey(const Key('age ask')), findsOneWidget);
      expect(c.luca.account.newPlayer, isTrue);
      expect(c.luca.account.lastTab('store'), isNull);
      expect(c.luca.party.uid, isNot(uid));
      expect(c.luca.social.friends.list, isEmpty);
      await shot(tester, 'delete_done_${look.$1}');

      // The laptop hears its player's document go and starts afresh too,
      // without bringing the player back.
      await c.wait(600);
      expect(laptop.account.newPlayer, isTrue);
      expect(laptop.auth.currentUid, isNot(uid));
      expect(laptop.social.notice, contains('deleted'));
      expect(c.srv.store.docs['players/$uid'], isNull);
      expect(c.srv.store.docs['wallets/$uid'], isNull);
      expect(c.srv.store.docs['profiles/$uid'], isNull);
      // Sam has lost the friend.
      await c.run(() => sam.social.friends.refresh());
      expect(sam.social.friends.list, isEmpty);
      await c.close();
    });
  }

  testWidgets('the server unreachable: nothing is deleted, and it says so', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final c = Comply(tester);
    await c.open();
    final uid = c.luca.party.uid!;
    await c.go(const SettingsScreen());
    await c.tap(find.byKey(const Key('delete my data')));
    await tester.enterText(find.byKey(const Key('delete typed')), deleteWord);
    await c.wait(100);
    c.srv.offline = true;
    await c.tap(find.byKey(const Key('delete go')));
    expect(find.byKey(const Key('delete error')), findsOneWidget);
    expect(find.textContaining('Nothing was deleted'), findsOneWidget);
    expect(c.luca.account.name, 'Luca');
    expect(c.luca.party.uid, uid);
    c.srv.offline = false;
    await c.tap(find.byKey(const Key('delete cancel')));
    expect(find.byKey(const Key('delete dialog')), findsNothing);
    expect(c.srv.store.docs['players/$uid'], isNotNull);
    await c.close();
  });
}
