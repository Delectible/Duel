import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/moderator/notice_banner.dart';
import 'package:duel/main.dart';
import 'package:duel_server/duel_server.dart' show Sanctions;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Luca's phone on screen, Sam's driven by its party service, both on the
/// real referee in memory: Luca reports Sam from the party; then a
/// moderator suspends Luca and resets their name, and home says so.
void main() {
  for (final phone in ['pixel9pro', 'small_land']) {
    testWidgets('$phone: report a party member; a suspension and a name reset show on home', (tester) async {
      usePhone(tester, phones[phone]!);
      // The banner counts down on this device's clock: the referee's agrees.
      final server = FakeServer()..now = DateTime.now().toUtc();
      final account = Account()..name = 'Luca';
      final party = PartyService(server.player('luca'), account: account);
      final sam = PartyService(server.player('sam'), account: Account()..name = 'Sam');

      Future<void> wait([int ms = 300]) async {
        for (var i = 0; i < 4; i++) {
          unawaited(server.publish());
          await tester.pump(Duration(milliseconds: ms ~/ 4));
        }
      }

      Future<T> off<T>(Future<T> Function() f) async {
        late T result;
        var done = false;
        unawaited(
          f().then((v) {
            result = v;
            done = true;
          }),
        );
        for (var i = 0; i < 40 && !done; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(done, isTrue);
        return result;
      }

      await tester.pumpWidget(
        DuelApp(
          account: account,
          setup: PlaySetup(party: party),
          party: party,
        ),
      );
      await wait();
      // The app's hello (its player record: where a moderator finds their party).
      await off(() => server.player('luca').call('/v1/hello', {'name': 'Luca', 'platform': 'android'}));
      await tester.tap(find.text('Friend'));
      await wait();
      await tester.tap(find.textContaining('Party ·'));
      await wait();
      await tester.scrollUntilVisible(
        find.byKey(const Key('create party')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('create party')));
      await wait();
      expect(await off(() => sam.join(party.code!)), isNull);
      await wait();

      // A tap on Sam: their card, then why, then thanks.
      await tester.ensureVisible(find.byKey(const Key('member Sam')));
      await wait();
      await tester.tap(find.byKey(const Key('member Sam')));
      await wait(500);
      expect(find.byKey(const Key('player card')), findsOneWidget);
      await shot(tester, 'report_card_$phone');
      await tester.tap(find.byKey(const Key('report start')));
      await wait(400);
      expect(find.text('Offensive name'), findsOneWidget);
      expect(find.text('Cheating or stalling'), findsOneWidget);
      expect(find.text('Something else'), findsOneWidget);
      await shot(tester, 'report_why_$phone');
      await tester.ensureVisible(find.byKey(const Key('report why name')));
      await tester.tap(find.byKey(const Key('report why name')));
      await wait(400);
      expect(find.byKey(const Key('report sent')), findsOneWidget);
      await shot(tester, 'report_sent_$phone');
      final reports = [
        for (final e in server.store.docs.entries)
          if (e.key.startsWith('reports/')) e.value,
      ];
      expect(reports, hasLength(1));
      expect(reports.single['about'], 'sam');
      expect(reports.single['aboutName'], 'Sam');
      expect(reports.single['by'], 'luca');
      expect(reports.single['reason'], 'name');
      expect((reports.single['where']! as Map)['kind'], 'party');
      await tester.tap(find.byKey(const Key('intro ok')));
      await wait(500);
      expect(find.byKey(const Key('player card')), findsNothing);

      // A moderator suspends Luca: out of the party, and home says how long.
      await off(() => server.referee.modSuspend('luca', hours: 24, by: 'mod', byName: 'Rae', reason: 'test'));
      await wait();
      expect(sam.members.map((m) => m.uid), ['sam'], reason: 'kicked from the party');
      await wait(800);
      while (find.byType(NoticeBanner).evaluate().isEmpty) {
        await tester.pageBack();
        await wait(600);
      }
      expect(find.byKey(const Key('held banner')), findsOneWidget);
      expect(find.textContaining('paused for'), findsOneWidget);
      expect(find.textContaining('play the bots'), findsOneWidget);
      await off(() => server.referee.modResetName('luca', days: 7, by: 'mod', byName: 'Rae'));
      await wait();
      expect(find.byKey(const Key('name banner')), findsOneWidget);
      expect(find.textContaining('see you as Player '), findsOneWidget);
      await shot(tester, 'held_home_$phone');

      // Making a party is refused, calmly.
      final refusal = await off(() => party.create());
      expect(refusal, contains('paused your games with other people'));

      // Lifted: the banner goes.
      await off(() => server.referee.modUnsuspend('luca'));
      await off(() => server.referee.modUnlockName('luca'));
      await wait();
      expect(find.byKey(const Key('held banner')), findsNothing);
      expect(find.byKey(const Key('name banner')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
