import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/rate_moment.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/legal.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'comply_harness.dart';

/// "Enjoying Duel?" (1.13): once ever, after a win with friends, never
/// after a loss, never in the browser.
void main() {
  final opened = <Uri>[];
  setUp(() {
    opened.clear();
    Legal.launcher = (u) async {
      opened.add(u);
      return true;
    };
    RateMoment.webOverride = false;
  });
  tearDown(() {
    RateMoment.webOverride = null;
    RateMoment.on = true;
    debugDefaultTargetPlatformOverride = null;
  });

  GameRecap game(Account a, {required bool won, bool online = true}) => GameRecap(
    gameId: 'goofspiel',
    title: 'Goofspiel',
    online: online,
    players: [
      RecapPlayer(
        who: const Persona.you(name: 'Luca'),
        place: won ? 1 : 2,
        you: true,
        bot: false,
      ),
      RecapPlayer(
        who: const Persona.you(name: 'Sam'),
        place: won ? 2 : 1,
        bot: false,
      ),
    ],
  );

  test('the moment: the fifth game with friends or later, and only on a win', () {
    final a = Account()..name = 'Luca';
    for (var i = 0; i < 20; i++) {
      a.recordGame(game(a, won: true, online: false));
    }
    expect(RateMoment.ask(a), isFalse, reason: 'bot games don’t count');
    for (var i = 0; i < 4; i++) {
      a.recordGame(game(a, won: true));
    }
    expect(RateMoment.ask(a), isFalse, reason: 'four so far');
    a.recordGame(game(a, won: false));
    expect(RateMoment.ask(a), isFalse, reason: 'not after a loss');
    a.recordGame(game(a, won: true));
    expect(RateMoment.ask(a), isTrue);
    a.recordGame(game(a, won: false));
    expect(RateMoment.ask(a), isFalse, reason: 'the moment passed');
    a.recordGame(game(a, won: true));
    expect(RateMoment.ask(a), isTrue);

    RateMoment.webOverride = true;
    expect(RateMoment.ask(a), isFalse, reason: 'never in the browser');
    RateMoment.webOverride = false;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      RateMoment.ask(a),
      Legal.appStoreId.isNotEmpty,
      reason: 'no App Store page yet: nothing to rate on',
    );
    debugDefaultTargetPlatformOverride = null;
    RateMoment.on = false;
    expect(RateMoment.ask(a), isFalse);
    RateMoment.on = true;

    RateMoment.answered(a);
    for (var i = 0; i < 10; i++) {
      a.recordGame(game(a, won: true));
    }
    expect(RateMoment.ask(a), isFalse, reason: 'never again');
  });

  for (final look in Comply.looks) {
    testWidgets('the card on home, ${look.$1}: Rate it opens the store; gone for good', (tester) async {
      Comply.use(tester, look);
      final c = Comply(tester);
      await c.open(dark: look.$3);
      expect(find.byKey(const Key('rate card')), findsNothing);
      for (var i = 0; i < 5; i++) {
        c.luca.account.recordGame(game(c.luca.account, won: true));
      }
      await c.wait(600);
      expect(find.byKey(const Key('rate card')), findsOneWidget);
      await shot(tester, 'rate_card_${look.$1}');
      await tester.tap(find.byKey(Key(look.$1 == 'dark' ? 'rate not now' : 'rate it')));
      await c.wait(600);
      expect(find.byKey(const Key('rate card')), findsNothing);
      expect(opened, hasLength(look.$1 == 'dark' ? 0 : 1));
      if (opened.isNotEmpty) expect('${opened.single}', contains('com.dingo.duel'));
      c.luca.account.recordGame(game(c.luca.account, won: true));
      await c.wait(600);
      expect(find.byKey(const Key('rate card')), findsNothing);
      await c.close();
    });
  }
}
