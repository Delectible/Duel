import 'package:duel/core/account/account.dart';
import 'package:duel/core/legal.dart';
import 'package:duel/features/home/get_the_app.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// Bits for the browser (and keyboards): Escape goes back, the "Get the
/// app" line.
void main() {
  testWidgets('Escape goes back a screen', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(DuelApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Friend'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Party · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Your party'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Your party'), findsNothing);
    expect(find.text('Pick a game'), findsOneWidget);
    // Home is the bottom: Escape there does nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Pick a game'), findsOneWidget);
  });

  testWidgets('Get the app: in the browser only, closed for good', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account();
    Widget app(bool web) => AccountScope(
      account: account,
      child: MaterialApp(
        home: Scaffold(body: GetTheApp(web: web)),
      ),
    );
    await tester.pumpWidget(app(true));
    expect(find.byKey(const Key('get the app')), findsNothing, reason: 'Play shows it to testers only');
    Legal.playPublic = true;
    addTearDown(() => Legal.playPublic = false);
    await tester.pumpWidget(app(false));
    expect(find.byKey(const Key('get the app')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(true));
    expect(find.byKey(const Key('get the app')), findsOneWidget);
    expect(find.text('Google Play'), findsOneWidget);
    await tester.tap(find.byKey(const Key('get the app close')));
    await tester.pump();
    expect(find.byKey(const Key('get the app')), findsNothing);
    expect(account.sawTip(GetTheApp.tip), isTrue);
  });

  testWidgets('Get the app on an iPhone: add to the Home Screen, with the steps', (tester) async {
    usePhone(tester, phones['small']!);
    final account = Account();
    Widget app({required bool standalone}) => AccountScope(
      account: account,
      child: MaterialApp(
        home: Scaffold(body: GetTheApp(web: true, onApple: true, atHome: standalone)),
      ),
    );
    await tester.pumpWidget(app(standalone: true));
    expect(find.byKey(const Key('get the app')), findsNothing, reason: 'opened from the Home Screen');
    await tester.pumpWidget(app(standalone: false));
    expect(find.text('Put Duel on your Home Screen.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('get the app go')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home screen steps')), findsOneWidget);
    await shot(tester, 'home_screen_steps');
    await tester.tap(find.byKey(const Key('home screen steps ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home screen steps')), findsNothing);
  });
}
