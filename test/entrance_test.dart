// ignore_for_file: invalid_use_of_protected_member
import 'package:duel/core/table/entrance.dart';
import 'package:duel/core/theme/motion.dart';
import 'package:duel/games/catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// From Play! to the table: each game's own short way in.
void main() {
  setUp(() => Motion.debugReduce = false);
  tearDown(() => Motion.debugReduce = null);
  Future<NavigatorState> page(WidgetTester tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: key,
        home: const Scaffold(
          backgroundColor: Color(0xFFFFF6E5),
          body: Center(child: Text('the page before')),
        ),
      ),
    );
    return key.currentState!;
  }

  TableRoute<void> route(GameInfo g, {VoidCallback? built}) => TableRoute<void>(
    game: g.id,
    color: g.color,
    art: g.art,
    builder: (_) {
      built?.call();
      return const Scaffold(
        backgroundColor: Color(0xFF203028),
        body: Center(
          child: Text('the table', style: TextStyle(color: Colors.white)),
        ),
      );
    },
  );

  for (final phone in ['pixel9pro', 'pixel9pro_land']) {
    for (final g in games) {
      testWidgets('${g.name} on $phone: covered before the table is built, gone within a second', (
        tester,
      ) async {
        usePhone(tester, phones[phone]!);
        final nav = await page(tester);
        var built = false;
        final r = route(g, built: () => built = true);
        nav.push(r);
        await tester.pump();
        var coveredFirst = true;
        for (var ms = 0; ms < 840; ms += 20) {
          await tester.pump(const Duration(milliseconds: 20));
          final v = r.controller!.value;
          if (built && v < TableRoute.covered) coveredFirst = false;
          if (const [160, 280, 400, 580, 680].contains(ms)) {
            await shot(tester, 'in_${g.id}_${phone}_${ms.toString().padLeft(3, '0')}');
          }
        }
        expect(coveredFirst, isTrue);
        await tester.pump(const Duration(milliseconds: 40));
        expect(find.byKey(const Key('entrance')), findsNothing);
        expect(find.text('the table'), findsOneWidget);
        await tester.pumpAndSettle();
        nav.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byKey(const Key('entrance')), findsNothing, reason: 'going back is any page’s way');
        await tester.pumpAndSettle();
        expect(find.text('the page before'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('back in the middle of it, and Reduce motion', (tester) async {
    final nav = await page(tester);
    nav.push(route(games.first));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.text('the page before'), findsOneWidget);
    Motion.debugReduce = true;
    nav.push(route(games.first));
    await tester.pump();
    expect(find.byKey(const Key('entrance')), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('the table'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
