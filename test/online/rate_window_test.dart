import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/rate_moment.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/legal.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'comply_harness.dart';

/// The store's rating window: after a win with friends, never after a loss,
/// never in the browser, three times at most.
void main() {
  var shown = 0;
  setUp(() {
    shown = 0;
    RateMoment.window = () async => shown++;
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

    final t0 = DateTime(2027);
    RateMoment.asked(a, t0);
    expect(RateMoment.ask(a), isFalse);
    void play(DateTime at) {
      for (var i = 0; i < 10; i++) {
        RateMoment.finished(a, game(a, won: true), at);
      }
    }

    play(t0.add(const Duration(days: 119)));
    expect(RateMoment.ask(a), isFalse, reason: 'not again so soon');
    for (final day in [121, 242]) {
      play(t0.add(Duration(days: day)));
      expect(RateMoment.ask(a), isTrue);
      RateMoment.asked(a, t0.add(Duration(days: day)));
    }
    play(t0.add(const Duration(days: 3000)));
    expect(RateMoment.ask(a), isFalse, reason: 'three times at most');
  });

  test('whoever answered 1.13’s card is left alone', () {
    final a = Account()..setDeviceNote('rate done', '1');
    for (var i = 0; i < 10; i++) {
      a.recordGame(game(a, won: true));
    }
    expect(RateMoment.ask(a), isFalse);
  });

  testWidgets('on home a moment after the win, not over a game, and once', (tester) async {
    Comply.use(tester, Comply.looks.first);
    final c = Comply(tester);
    await c.open();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('a game')))));
    await c.wait(600);
    for (var i = 0; i < 5; i++) {
      c.luca.account.recordGame(game(c.luca.account, won: true));
    }
    await c.wait(5000);
    expect(shown, 0, reason: 'still at the table');
    nav.pop();
    await c.wait(3000);
    expect(shown, 1);
    c.luca.account.recordGame(game(c.luca.account, won: true));
    await c.wait(3000);
    expect(shown, 1);
    await c.close();
  });
}
