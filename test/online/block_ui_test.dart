import 'package:duel/core/online/blocks.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'comply_harness.dart';

/// Blocking from a player's card, the list in Settings, and what a shared
/// table shows of someone blocked.
void main() {
  for (final look in Comply.looks) {
    testWidgets('block from the card, unblock in Settings, ${look.$1}', (tester) async {
      Comply.use(tester, look);
      final c = Comply(tester);
      await c.open(dark: look.$3);
      final sam = await c.phone('Sam');
      final samUid = sam.party.uid!;
      expect(await c.run(() => sam.social.friends.addByCode(c.luca.social.friendCode!)), isNull);
      await c.wait(11000);
      // Sam hosts; Luca's in the party.
      expect(await c.run(() => sam.party.create()), isNull);
      expect(await c.run(() => c.luca.party.join(sam.party.code!)), isNull);
      await c.go(const PartyScreen());
      await c.tap(find.byKey(const Key('member Sam')));
      expect(find.byKey(const Key('player card')), findsOneWidget);
      await shot(tester, 'block_card_${look.$1}');
      await c.tap(find.byKey(const Key('block start')));
      expect(find.text('Block Sam?'), findsOneWidget);
      expect(find.textContaining('You leave this party now.'), findsOneWidget);
      await shot(tester, 'block_ask_${look.$1}');
      await c.tap(find.byKey(const Key('block go')));
      expect(find.byKey(const Key('block done')), findsOneWidget);
      await shot(tester, 'block_done_${look.$1}');

      final blocks = Blocks.of(c.luca.party)!;
      expect(blocks.has(samUid), isTrue);
      // The referee did the rest: no friendship, and Luca's out of the party.
      expect((c.srv.store.docs['parties/${sam.party.party!['id']}']!['members']! as List), [samUid]);
      await c.run(() => c.luca.social.friends.refresh());
      expect(c.luca.social.friends.list, isEmpty);
      expect(
        await c.run(() => sam.social.friends.addByCode(c.luca.social.friendCode!)),
        "Couldn't add that player",
      );
      expect(await c.run(() => c.luca.party.join(sam.party.code!)), "Couldn't join that party");
      await c.tap(find.byKey(const Key('intro ok')));
      await c.wait(600);

      // Settings lists them; Unblock takes them off.
      final nav = Navigator.of(tester.element(find.byType(PartyScreen).first));
      nav.popUntil((r) => r.isFirst);
      await c.wait(600);
      await c.go(const SettingsScreen());
      await c.tap(find.byKey(const Key('blocked players')));
      expect(find.byKey(const Key('blocked sheet')), findsOneWidget);
      expect(find.text('Sam'), findsOneWidget);
      await shot(tester, 'blocked_list_${look.$1}');
      await c.tap(find.byKey(Key('unblock $samUid')));
      expect(blocks.list, isEmpty);
      expect(find.textContaining('Nobody.'), findsOneWidget);
      expect(await c.run(() => c.luca.party.join(sam.party.code!)), isNull);
      await c.tap(find.byKey(const Key('intro ok')));
      await c.close();
    });
  }

  testWidgets('report and block in one step', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final c = Comply(tester);
    await c.open();
    final sam = await c.phone('Sam');
    expect(await c.run(() => c.luca.party.create()), isNull);
    expect(await c.run(() => sam.party.join(c.luca.party.code!)), isNull);
    await c.go(const PartyScreen());
    await c.tap(find.byKey(const Key('member Sam')));
    await c.tap(find.byKey(const Key('report start')));
    await c.tap(find.byKey(const Key('report also block')));
    await shot(tester, 'report_and_block');
    await c.tap(find.byKey(const Key('report why name')));
    expect(find.byKey(const Key('report sent')), findsOneWidget);
    expect(find.textContaining('Sam is blocked.'), findsOneWidget);
    expect(c.srv.store.docs.keys.where((k) => k.startsWith('reports/')), hasLength(1));
    expect(Blocks.of(c.luca.party)!.has(sam.party.uid), isTrue);
    // Luca hosts: Sam's the one put out.
    expect((c.srv.store.docs['parties/${c.luca.party.party!['id']}']!['members']! as List), [
      c.luca.party.uid,
    ]);
    await c.tap(find.byKey(const Key('intro ok')));
    await c.close();
  });

  test('a shared table: someone blocked is "Player", plain-faced and silent', () async {
    final luca = await Comply.quietPhone(Comply.server(), 'Luca');
    final blocks = Blocks.of(luca.party)!
      ..heard({
        'blocked': {
          'sam': {'name': 'Sam', 'at': 5},
        },
      });
    final table = <String, Object?>{
      'seats': [
        {'id': 'eve', 'name': 'Eve', 'avatar': <String, Object?>{}},
        null,
        {'id': 'sam', 'name': 'Sam', 'avatar': <String, Object?>{}, 'chips': 400},
      ],
      'said': {'seat': 2, 'line': 1, 'n': 3},
    };
    final seen = blocks.masked(table);
    final seats = seen['seats']! as List;
    expect(seats[0], (table['seats']! as List)[0]);
    expect(seats[2], {'id': 'sam', 'name': 'Player', 'chips': 400});
    expect(seen['said'], isNull);
    // Someone else speaking is still heard; nobody blocked: untouched.
    expect(
      blocks.masked({
        ...table,
        'said': {'seat': 0, 'line': 1, 'n': 4},
      })['said'],
      isNotNull,
    );
    blocks.heard(null);
    expect(identical(blocks.masked(table), table), isTrue);
    luca.dispose();
  });
}
