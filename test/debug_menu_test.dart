import 'package:duel/core/account/account.dart';
import 'package:duel/core/debug/diagnostics.dart';
import 'package:duel/core/debug/perf.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: holding About 3 s opens the debug menu; the frame rate shows', (tester) async {
      usePhone(tester, size);
      addTearDown(() => Perf.instance.fps = false);
      final account = Account();
      await tester.pumpWidget(
        AccountScope(
          account: account,
          child: PlaySetupScope(
            setup: PlaySetup(),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: Toon.theme(),
              builder: (context, child) => PerfOverlay(child: child!),
              home: const SettingsScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // About is at the end of one of the page's columns.
      final about = find.byKey(const Key('about'));
      for (final scrollable in find.byType(Scrollable).evaluate().toList()) {
        if (about.evaluate().isNotEmpty) break;
        try {
          await tester.scrollUntilVisible(
            about,
            200,
            scrollable: find.byWidget(scrollable.widget),
            maxScrolls: 20,
          );
        } on StateError {
          // Not in this column.
        }
      }
      await tester.ensureVisible(about);
      await tester.pumpAndSettle();
      final hold = await tester.startGesture(tester.getCenter(find.byKey(const Key('about'))));
      await tester.pump(const Duration(seconds: 3));
      await hold.up();
      await tester.pumpAndSettle();
      // The hold's lift isn't a tap: About stays shut.
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byKey(const Key('debug sheet')), findsOneWidget);
      expect(find.byKey(const Key('debug screen')), findsOneWidget);
      expect(find.byKey(const Key('debug moderator')), findsOneWidget);

      await tester.tap(find.byKey(const Key('debug fps')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('fps badge')), findsOneWidget);
      await tester.tap(find.byKey(const Key('debug fps')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fps badge')), findsNothing);

      // This device, the log and a report to copy (the browser has these too).
      Diagnostics.add('Duel: a test line');
      final copy = find.byKey(const Key('debug copy report'));
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      expect(find.textContaining('Errors this run'), findsOneWidget);
      await tester.tap(copy);
      await tester.pump();
      expect(find.text('Report copied'), findsOneWidget);
      await tester.tap(find.byKey(const Key('debug show log')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Duel: a test line'), findsWidgets);
      Navigator.of(tester.element(find.byKey(const Key('debug log')))).pop();
      await tester.pumpAndSettle();

      // Any amount of money.
      await tester.scrollUntilVisible(
        find.byKey(const Key('debug money 100000')),
        200,
        scrollable: find
            .descendant(of: find.byKey(const Key('debug sheet')), matching: find.byType(Scrollable))
            .first,
      );
      await tester.tap(find.byKey(const Key('debug money 100000')));
      await tester.pump();
      expect(account.balance, 100000);
      await tester.enterText(find.byKey(const Key('debug money field')), '-250');
      await tester.tap(find.byKey(const Key('debug money set')));
      await tester.pump();
      expect(account.balance, -250);
      expect(tester.takeException(), isNull);
    });
  }

  group('the debug door', () {
    Future<Finder> settings(WidgetTester tester) async {
      usePhone(tester, phones.values.first);
      await tester.pumpWidget(
        AccountScope(
          account: Account(),
          child: PlaySetupScope(
            setup: PlaySetup(),
            child: MaterialApp(theme: Toon.theme(), home: const SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final about = find.byKey(const Key('about'));
      for (final scrollable in find.byType(Scrollable).evaluate().toList()) {
        if (about.evaluate().isNotEmpty) break;
        try {
          await tester.scrollUntilVisible(
            about,
            200,
            scrollable: find.byWidget(scrollable.widget),
            maxScrolls: 20,
          );
        } on StateError {
          // Not in this column.
        }
      }
      await tester.ensureVisible(about);
      await tester.pumpAndSettle();
      return about;
    }

    final sheet = find.byKey(const Key('debug sheet'));

    testWidgets('a 2 s hold does nothing; 3 s opens it', (tester) async {
      final about = await settings(tester);
      var g = await tester.startGesture(tester.getCenter(about));
      await tester.pump(const Duration(seconds: 2));
      await g.up();
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      // (Letting go was a tap: About opened. Shut it.)
      Navigator.of(tester.element(about)).popUntil((r) => r.isFirst);
      await tester.pumpAndSettle();
      g = await tester.startGesture(tester.getCenter(about));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      await g.up();
    });

    Future<void> rightClick(WidgetTester tester, Finder f) async {
      await tester.tap(f, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    }

    testWidgets('one right click does nothing; two quick ones open it', (tester) async {
      final about = await settings(tester);
      await rightClick(tester, about);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await rightClick(tester, about);
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
    });

    testWidgets('two slow right clicks (over 1 s apart) do nothing', (tester) async {
      final about = await settings(tester);
      await rightClick(tester, about);
      await tester.pump(const Duration(milliseconds: 1500));
      await rightClick(tester, about);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
    });

    testWidgets('a long press (the old way) does nothing', (tester) async {
      final about = await settings(tester);
      await tester.longPress(about);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
    });
  });
}
