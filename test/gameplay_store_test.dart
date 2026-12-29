import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/achievements.dart';
import 'package:duel/core/debug/developer.dart';
import 'package:duel/core/debug/perf.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/store/gameplay.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

Widget _app(Account a, Widget home) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(theme: Toon.theme(), home: home),
  ),
);

/// The store's Gameplay shelf: what an item asks for, the one that won't
/// say what it is, and Debug's way past both.
void main() {
  tearDown(() => Developer.grantAll.value = false);

  for (final phone in [phones.keys.first, phones.keys.last]) {
    testWidgets('conditions and the secret on $phone', (tester) async {
      usePhone(tester, phones[phone]!);
      final a = Account()..setBalance(120000);
      await tester.pumpWidget(_app(a, const StoreScreen(tab: StoreTab.gameplay)));
      await tester.pump(const Duration(seconds: 1));
      final list = find.byType(Scrollable).last;
      Future<void> see(String key) async {
        await tester.scrollUntilVisible(find.byKey(Key(key)), 150, scrollable: list);
        await tester.pump(const Duration(milliseconds: 600));
      }

      await see('buy ranks');
      await shot(tester, 'store_ranks_$phone');
      expect(find.text('0/15'), findsOneWidget);
      await see('buy after_hours');
      await shot(tester, 'store_secret_$phone');
      expect(find.text('After Hours'), findsNothing);
      expect(find.text('? ? ?'), findsOneWidget);
      expect(tester.widget<ToonButton>(find.byKey(const Key('buy after_hours'))).onPressed, isNull);

      // The Final Table won: it says what it is, and it's for sale.
      a.earn(Achievement.finalTable);
      await tester.pump(const Duration(milliseconds: 600));
      await see('buy after_hours');
      await shot(tester, 'store_after_hours_$phone');
      expect(find.text('After Hours'), findsOneWidget);
      expect(tester.widget<ToonButton>(find.byKey(const Key('buy after_hours'))).onPressed, isNotNull);
    });
  }

  testWidgets('Debug meets every condition, and puts an item back', (tester) async {
    usePhone(tester, phones.values.first);
    final a = Account();
    await tester.pumpWidget(
      _app(
        a,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => showDebugSheet(context), child: const Text('go')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final grant = find.byKey(const Key('debug grant'));
    await tester.scrollUntilVisible(grant, 300, scrollable: find.byType(Scrollable).last);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(grant);
    await tester.pump(const Duration(milliseconds: 400));
    for (final i in gameplayItems) {
      expect(a.buyGameplay(i), isTrue, reason: i.name);
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.byKey(const Key('debug give back ranks')));
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'debug_shop');
    await tester.tap(find.byKey(const Key('debug give back ranks')));
    expect(a.hasRanks, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });
}
