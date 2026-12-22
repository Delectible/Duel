import 'dart:ui';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/debug/developer.dart';
import 'package:duel/core/debug/diagnostics.dart';
import 'package:duel/core/debug/frames.dart';
import 'package:duel/core/debug/perf.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens.dart';

FrameTiming _frame(int build) => FrameTiming(
  vsyncStart: 0,
  buildStart: 0,
  buildFinish: build * 1000,
  rasterStart: build * 1000,
  rasterFinish: (build + 2) * 1000,
  rasterFinishWallTime: (build + 2) * 1000,
);

void main() {
  setUp(() => Developer.unlocked.value = false);
  tearDown(() => Developer.unlocked.value = false);

  testWidgets('a moderator finds Moderation under About, unlocked or not', (tester) async {
    usePhone(tester, phones.values.first);
    await tester.pumpWidget(
      AccountScope(
        account: Account()..moderator = true,
        child: PlaySetupScope(
          setup: PlaySetup(),
          child: MaterialApp(theme: Toon.theme(), home: const SettingsScreen()),
        ),
      ),
    );
    final row = find.byKey(const Key('developer moderation'));
    await tester.scrollUntilVisible(row, 300, scrollable: find.byType(Scrollable).first);
    expect(row, findsOneWidget);
    expect(find.byKey(const Key('developer debug')), findsNothing);
    expect(tester.getTopLeft(row).dy, greaterThan(tester.getTopLeft(find.byKey(const Key('about'))).dy));
  });

  for (final (platform, name) in [(TargetPlatform.android, 'Android'), (TargetPlatform.iOS, 'iPhone')]) {
    testWidgets('$name: unlocked once, unlocked at every launch after', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      SharedPreferences.setMockInitialValues({});
      // The phone's own file (Android).
      var kept = false;
      const device = MethodChannel('duel/device');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(device, (call) async {
        if (call.method == 'unlockDeveloper') kept = true;
        return call.method == 'developer' ? kept : null;
      });
      await Developer.load();
      expect(Developer.unlocked.value, isFalse);
      await Developer.unlock();
      Developer.unlocked.value = false;
      await Developer.load();
      expect(Developer.unlocked.value, isTrue);
      expect(kept, platform == TargetPlatform.android);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: holding About 5 s unlocks Developer: Performance and Debug under it', (
      tester,
    ) async {
      usePhone(tester, size);
      Frames.reset();
      Frames.debugHz = 120;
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
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await hold.up();
      await tester.pumpAndSettle();
      // The hold's lift isn't a tap: About stays shut, and nothing opens.
      expect(find.byType(BottomSheet), findsNothing);
      expect(Developer.unlocked.value, isTrue);
      final performance = find.byKey(const Key('developer performance'));
      expect(performance.hitTestable(), findsOneWidget, reason: 'brought into view');
      expect(find.byKey(const Key('developer moderation')), findsNothing, reason: 'not a moderator');

      // Performance: a page of its own.
      Frames.heard([for (var i = 0; i < 9; i++) _frame(4), _frame(30)]);
      await tester.tap(performance);
      await tester.pumpAndSettle();
      expect(find.text('90.0% on time'), findsOneWidget);
      expect(find.byKey(const Key('debug screen')), findsOneWidget);
      final fps = find.byKey(const Key('debug fps'));
      await tester.ensureVisible(fps);
      await tester.pumpAndSettle();
      await tester.tap(fps);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('fps badge')), findsOneWidget);
      await tester.tap(fps);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fps badge')), findsNothing);
      final again = find.byKey(const Key('performance again'));
      await tester.ensureVisible(again);
      await tester.pumpAndSettle();
      await tester.tap(again);
      await tester.pump();
      expect(find.text('Nothing counted yet'), findsOneWidget);
      Navigator.of(tester.element(again)).pop();
      await tester.pumpAndSettle();

      ScaffoldMessenger.of(tester.element(find.byKey(const Key('about')))).clearSnackBars();
      await tester.pumpAndSettle();
      final debug = find.byKey(const Key('developer debug'));
      await tester.ensureVisible(debug);
      await tester.pumpAndSettle();
      await tester.tap(debug);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byKey(const Key('debug sheet')), findsOneWidget);
      expect(find.byKey(const Key('debug moderator')), findsOneWidget);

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

    final sheet = find.byKey(const Key('developer debug'));

    testWidgets('a 1.5 s hold does nothing; 5 s unlocks, counting down', (tester) async {
      final about = await settings(tester);
      var g = await tester.startGesture(tester.getCenter(about));
      await tester.pump(const Duration(milliseconds: 1500));
      await g.up();
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      // (Letting go was a tap: About opened. Shut it.)
      Navigator.of(tester.element(about)).popUntil((r) => r.isFirst);
      await tester.pumpAndSettle();
      g = await tester.startGesture(tester.getCenter(about));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('3 more seconds'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(sheet, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      await g.up();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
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
