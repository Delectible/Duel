import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/features/home/first_game.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// Past the age step and the name, onto the question.
Future<Account> _arrive(WidgetTester tester, {bool dark = false}) async {
  final account = Account()..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
  await tester.pumpWidget(DuelApp(account: account, welcome: true));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('intro ok')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('welcome name')), 'Ana');
  await tester.pump();
  await tester.ensureVisible(find.byKey(const Key('welcome go')));
  await tester.tap(find.byKey(const Key('welcome go')));
  await tester.pumpAndSettle();
  return account;
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
}

/// Pumps a while (bots think on timers), until [done].
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(done(), isTrue);
}

void main() {
  Finder tip(String text) =>
      find.descendant(of: find.byKey(const Key('first tip')), matching: find.textContaining(text));

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: the question, then a game with its tips, then home', (tester) async {
      usePhone(tester, size);
      final account = await _arrive(tester, dark: phone.startsWith('pixel'));
      expect(find.byKey(const Key('first question')), findsOneWidget);
      expect(find.text('Pick a game'), findsNothing);
      await shot(tester, 'first_question_$phone');
      await _tap(tester, 'first crazy8');
      await _until(tester, () => find.byKey(const Key('first tip')).evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, 'first_crazy8_$phone');
      expect(FirstGame.asking(account), isFalse);
      // Nothing at stake, and it takes no taps.
      expect(account.balance, 100);
      await tester.pumpWidget(const SizedBox());
      // Opened again: no question, no name.
      await tester.pumpWidget(DuelApp(account: Account()..name = 'Ana', welcome: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('first question')), findsNothing);
    });

    testWidgets('$phone: Four in a Row and Blackjack open too, tips and all', (tester) async {
      usePhone(tester, size);
      await _arrive(tester);
      await _tap(tester, 'first connect4');
      await _until(tester, () => tip('Tap a column').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, 'first_connect4_$phone');
      await tester.pumpWidget(const SizedBox());
      await _arrive(tester);
      await _tap(tester, 'first blackjack');
      await _until(tester, () => tip('Set your bet').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, 'first_blackjack_$phone');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a tip shows once, goes by itself, and lets taps through', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = await _arrive(tester);
    await _tap(tester, 'first connect4');
    await _until(tester, () => tip('Tap a column').evaluate().isNotEmpty);
    expect(account.sawTip('first.connect4.drop'), isTrue);
    expect(find.byType(CommentaryStrip), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.byKey(const Key('first tip')), findsNothing);
  });

  testWidgets('Friends: the party screen; Just look around: home', (tester) async {
    usePhone(tester, phones['small']!);
    await _arrive(tester);
    await _tap(tester, 'first friends');
    await tester.pumpAndSettle();
    expect(find.byType(PartyScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _arrive(tester);
    await _tap(tester, 'first look around');
    await tester.pumpAndSettle();
    expect(find.text('Pick a game'), findsOneWidget);
  });

  testWidgets('the face: one of theirs, another on a tap, kept', (tester) async {
    usePhone(tester, phones['small']!);
    final account = Account();
    await tester.pumpWidget(DuelApp(account: account, welcome: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('intro ok')));
    await tester.pumpAndSettle();
    Avatar shown() => tester
        .widget<Face>(find.descendant(of: find.byKey(const Key('welcome face')), matching: find.byType(Face)))
        .avatar;
    final seen = {shown().toJson().toString()};
    for (var i = 0; i < 8; i++) {
      await tester.tap(find.byKey(const Key('welcome face')));
      await tester.pumpAndSettle();
      seen.add(shown().toJson().toString());
    }
    expect(seen.length, greaterThan(3));
    final last = shown();
    await shot(tester, 'first_face');
    await tester.enterText(find.byKey(const Key('welcome name')), 'Ana');
    await tester.pump();
    await tester.tap(find.byKey(const Key('welcome go')));
    await tester.pumpAndSettle();
    expect(account.avatar.toJson(), last.toJson());
  });
}
