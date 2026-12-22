import 'package:duel/core/account/account.dart';
import 'package:duel/features/home/welcome.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final dark in [false, true]) {
      testWidgets('first open on $phone${dark ? ' (dark)' : ''}: a name, then home', (tester) async {
        usePhone(tester, size);
        final account = Account()..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
        await tester.pumpWidget(DuelApp(account: account, welcome: true));
        await tester.pumpAndSettle();
        // One step first: 18 or over, and the Terms. One tap.
        expect(find.byKey(const Key('age ask')), findsOneWidget);
        expect(find.text('Welcome to Duel'), findsNothing);
        await tester.tap(find.byKey(const Key('intro ok')));
        await tester.pumpAndSettle();
        expect(find.text('Welcome to Duel'), findsOneWidget);
        expect(find.text('Pick a game'), findsNothing);
        // Offline: moving over needs a connection.
        expect(find.textContaining('Connect to the internet'), findsOneWidget);
        await shot(tester, 'welcome_$phone${dark ? '_dark' : ''}');
        // No name yet: Let's play does nothing.
        await tester.tap(find.byKey(const Key('welcome go')));
        await tester.pumpAndSettle();
        expect(find.text('Welcome to Duel'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('welcome name')), '  Lu  ');
        await tester.pump();
        await tester.tap(find.byKey(const Key('welcome go')));
        await tester.pumpAndSettle();
        expect(account.name, 'Lu');
        // Who are you playing with? Nobody yet.
        await tester.ensureVisible(find.byKey(const Key('first look around')));
        await tester.tap(find.byKey(const Key('first look around')));
        await tester.pumpAndSettle();
        expect(find.text('Pick a game'), findsOneWidget);
        expect(FirstRun.needed(account), isFalse);
      });
    }
  }

  testWidgets('a phone that has played skips it', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account()..name = 'Sam';
    await tester.pumpWidget(DuelApp(account: account, welcome: true));
    await tester.pumpAndSettle();
    // 1.13: asked once whether they're 18 or over (with the Terms), never for a name.
    expect(find.byKey(const Key('age ask')), findsOneWidget);
    await tester.tap(find.byKey(const Key('intro ok')));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Duel'), findsNothing);
    expect(find.text('Pick a game'), findsOneWidget);
    // And not again.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(DuelApp(account: account, welcome: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('age ask')), findsNothing);
    expect(find.text('Pick a game'), findsOneWidget);
  });
}
