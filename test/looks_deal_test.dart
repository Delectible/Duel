import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/store/cosmetics.dart';
import 'package:duel/core/store/shop.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/profile/face_screen.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/games/bank/thrown_dice.dart';
import 'package:duel/games/poker/ui/chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// Saved looks on the face screen, the day's deal in the store, and every
/// dice colour and chip design as the tables draw them.
void main() {
  Widget wrap(Widget child, Account a) => AccountScope(
    account: a,
    child: PlaySetupScope(
      setup: PlaySetup(),
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: child),
    ),
  );

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: looks kept and worn; the deal opens its shelf', (tester) async {
      usePhone(tester, size);
      Shop.deals = true;
      addTearDown(() => Shop.deals = false);
      final a = Account()..setBalance(20000);
      await tester.pumpWidget(wrap(const FaceScreen(), a));
      await tester.pumpAndSettle();
      final first = a.avatar;
      await tester.tap(find.byKey(const Key('look 0')));
      await tester.pumpAndSettle();
      expect(a.look(0), first);
      a.buy(Shop.byId['hat.crown']!);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('look 1')));
      await tester.pumpAndSettle();
      await shot(tester, 'looks_$phone');
      await tester.tap(find.byKey(const Key('look 0')));
      await tester.pumpAndSettle();
      expect(a.avatar, first);
      await tester.tap(find.byKey(const Key('undo face')));
      await tester.pumpAndSettle();
      expect(a.avatar.hat, Hat.crown);
      // Held: put another face there, or clear it.
      await tester.longPress(find.byKey(const Key('look 0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('look clear')));
      await tester.pumpAndSettle();
      expect(a.look(0), isNull);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(wrap(const StoreScreen(tab: StoreTab.daily), a));
      await tester.pumpAndSettle();
      await shot(tester, 'deal_$phone');
      final deal = a.deal!;
      expect(find.text(deal.fullName), findsOneWidget);
      await tester.tap(find.byKey(const Key('deal')));
      await tester.pumpAndSettle();
      await shot(tester, 'deal_shelf_$phone');
      final before = a.balance;
      await tester.ensureVisible(find.byKey(const Key('buy')));
      await tester.tap(find.byKey(const Key('buy')));
      await tester.pumpAndSettle();
      expect(a.owns(deal), isTrue);
      expect(a.balance, before - Shop.dealPrice(deal));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('every dice colour and chip design', (tester) async {
    usePhone(tester, const Size(900, 560));
    addTearDown(() {
      DiceStyle.chosen = DiceStyle.classic;
      ChipStyle.chosen = ChipStyle.classic;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          color: TableFelt.classic.felt,
          child: Column(
            children: [
              Wrap(
                spacing: 16,
                children: [
                  for (final d in DiceStyle.values)
                    Builder(
                      builder: (_) {
                        DiceStyle.chosen = d;
                        return const ThrownDice(values: [1, 6], roll: 0, size: 44, area: Size(160, 90));
                      },
                    ),
                ],
              ),
              Wrap(
                spacing: 30,
                runSpacing: 20,
                children: [
                  for (final c in ChipStyle.values)
                    Builder(
                      builder: (_) {
                        ChipStyle.chosen = c;
                        return Transform.scale(scale: 1.4, child: const ChipPile(amount: 3785, stacks: 3));
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await shot(tester, 'dice_chips');
    expect(tester.takeException(), isNull);
  });
}
