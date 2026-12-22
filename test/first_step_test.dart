import 'package:duel/core/account/account.dart';
import 'package:duel/core/legal.dart';
import 'package:duel/features/home/first_step.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'online/comply_harness.dart';
import 'screens.dart';

/// The step before a name (18 or over, the Terms), the links to the Terms,
/// the privacy policy and support, and the switch that turns the age
/// question off.
void main() {
  final opened = <Uri>[];
  setUp(() {
    opened.clear();
    Legal.launcher = (u) async {
      opened.add(u);
      return true;
    };
  });
  tearDown(() {
    Legal.askAge = true;
    Legal.ageRetry = true;
  });

  for (final look in Comply.looks) {
    testWidgets('first open, ${look.$1}: one tap past the age and Terms step, then the name', (tester) async {
      Comply.use(tester, look);
      final store = MemoryStore();
      final account = Account(store: store)..theme = look.$3 ? ThemeChoice.dark : ThemeChoice.light;
      await tester.pumpWidget(DuelApp(account: account, welcome: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('age ask')), findsOneWidget);
      expect(find.textContaining('Are you 18 or over?'), findsOneWidget);
      expect(find.byKey(const Key('welcome name')), findsNothing);
      await shot(tester, 'first_step_${look.$1}');
      await tester.tap(find.byKey(const Key('intro ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('welcome name')), findsOneWidget);
      expect(FirstStep.needed(account), isFalse);
      expect(FirstStep.hasAgreed(account), isTrue);
      await shot(tester, 'first_step_name_${look.$1}');
      // The answer is a yes on this device, and it survives a restart.
      final again = Account(store: store);
      expect(FirstStep.needed(again), isFalse);
      // It isn't part of what's synced to the server.
      expect('${account.profile()}', isNot(contains('age')));
    });

    testWidgets('under 18, ${look.$1}: a kind no, and no way in', (tester) async {
      Comply.use(tester, look);
      final store = MemoryStore();
      final account = Account(store: store)..theme = look.$3 ? ThemeChoice.dark : ThemeChoice.light;
      await tester.pumpWidget(DuelApp(account: account, welcome: true));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('age no')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('age sorry')), findsOneWidget);
      expect(find.byKey(const Key('welcome name')), findsNothing);
      expect(find.text('Pick a game'), findsNothing);
      expect(find.byKey(const Key('intro ok')), findsNothing);
      await shot(tester, 'first_step_no_${look.$1}');
      // Still no after a restart.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(DuelApp(account: Account(store: store), welcome: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('age sorry')), findsOneWidget);
      // A slip can be put right (a switch: Legal.ageRetry).
      await tester.tap(find.byKey(const Key('age again')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('age ask')), findsOneWidget);
    });
  }

  testWidgets('the links open the Terms and the privacy policy', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(DuelApp(account: Account(), welcome: true));
    await tester.pumpAndSettle();
    final line = find.byKey(const Key('legal line'));
    final span = tester.widget<Text>(line).textSpan! as TextSpan;
    for (final s in span.children!.whereType<TextSpan>()) {
      (s.recognizer as dynamic)?.onTap?.call();
    }
    expect(opened.map((u) => '$u'), [Legal.termsUrl, Legal.privacyUrl]);
  });

  testWidgets('the age question switched off: straight to the name, Terms line there', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    Legal.askAge = false;
    final account = Account();
    await tester.pumpWidget(DuelApp(account: account, welcome: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('age ask')), findsNothing);
    expect(find.byKey(const Key('welcome name')), findsOneWidget);
    expect(find.byKey(const Key('legal line')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('welcome name')), 'Lu');
    await tester.pump();
    await tester.tap(find.byKey(const Key('welcome go')));
    await tester.pumpAndSettle();
    expect(FirstStep.hasAgreed(account), isTrue);
  });

  testWidgets('Settings > About: Terms, privacy, contact support', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(DuelApp(account: Account()..name = 'Luca'));
    await tester.pumpAndSettle();
    final c = Comply(tester);
    Navigator.of(
      tester.element(find.text('Pick a game')),
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await tester.pumpAndSettle();
    for (final key in ['terms', 'privacy', 'contact support']) {
      await c.see(find.byKey(Key(key)));
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pump();
    }
    await shot(tester, 'settings_about_links');
    // No address filled in yet: support is the page, never a made-up mailbox.
    expect(opened.map((u) => '$u'), [Legal.termsUrl, Legal.privacyUrl, Legal.supportUrl]);
    expect(Legal.hasSupportEmail, isFalse);
  });
}
