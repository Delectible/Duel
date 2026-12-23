import 'package:duel/core/account/account.dart';
import 'package:duel/core/cards/card_view.dart';
import 'package:duel/core/theme/motion.dart';
import 'package:duel/core/theme/sight.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// Settings, Accessibility.
void main() {
  tearDown(() {
    Sight.fourColours = false;
    Sight.marks = false;
  });

  test('four colours: every suit its own; off, red and black', () {
    expect({for (final s in Suit.values) suitColour(s)}, {cardRed, cardBlack});
    Sight.fourColours = true;
    expect({for (final s in Suit.values) suitColour(s)}, hasLength(4));
    expect(suitColour(Suit.clubs), cardGreen);
    expect(suitColour(Suit.diamonds), cardBlue);
  });

  testWidgets('the switches are in Settings, work at once and are kept', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account()..name = 'Ana';
    await tester.pumpWidget(DuelApp(account: account, welcome: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const Key('marks')));
    expect(find.text('Accessibility'), findsOneWidget);
    await shot(tester, 'accessibility');
    await tester.ensureVisible(find.byKey(const Key('four colours')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('four colours')));
    await tester.ensureVisible(find.byKey(const Key('marks')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('marks')));
    await tester.pumpAndSettle();
    expect(account.fourColours && account.marks, isTrue);
    expect(Sight.fourColours && Sight.marks, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FadeRoom holds a fade to its own place in the browser only', (tester) async {
    addTearDown(() => FadeRoom.on = false);
    const child = SizedBox(width: 50, height: 40);
    await tester.pumpWidget(const Center(child: FadeRoom(child: child)));
    expect(find.byType(ClipRect), findsNothing);
    FadeRoom.on = true;
    await tester.pumpWidget(const Center(child: FadeRoom(spill: 6, child: child)));
    expect(find.byType(ClipRect), findsOneWidget);
    expect(tester.getSize(find.byType(FadeRoom)), const Size(50, 40));
  });
}
