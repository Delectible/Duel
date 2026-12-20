import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/session/screen_awake.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// The screen stays on while a live online game is on screen, and goes
/// back to normal once it's over or left.
void main() {
  test('off a device it only keeps count (the plugin is never asked)', () {
    final a = Object(), b = Object();
    expect(ScreenAwake.held, isFalse);
    ScreenAwake.hold(a);
    ScreenAwake.hold(b);
    ScreenAwake.hold(a);
    expect(ScreenAwake.held, isTrue);
    ScreenAwake.release(a);
    expect(ScreenAwake.held, isTrue);
    ScreenAwake.release(b);
    expect(ScreenAwake.held, isFalse);
  });

  late FakeServer srv;
  late WidgetTester t;

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 6; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 6));
    }
  }

  Future<T> run<T>(Future<T> Function() f) async {
    late T result;
    var done = false;
    unawaited(
      f().then((v) {
        result = v;
        done = true;
      }),
    );
    for (var i = 0; i < 200 && !done; i++) {
      unawaited(srv.publish());
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(done, isTrue);
    return result;
  }

  for (final (game, screen) in [('connect4', RowScreen), ('crazy8', EightsScreen), ('holdem', TableView)]) {
    testWidgets('$game: on while the game is live, off once it is over and left', (tester) async {
      t = tester;
      usePhone(tester, phones['pixel9pro']!);
      srv = FakeServer(seed: 7);
      final luca = Account()..name = 'Luca';
      final phone = PartyService(srv.player('luca'), account: luca);
      final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
      await tester.pumpWidget(
        DuelApp(
          account: luca,
          setup: PlaySetup(party: phone),
          party: phone,
        ),
      );
      await wait();
      expect(await run(phone.create), isNull);
      expect(await run(() => sam.join(phone.code!)), isNull);
      expect(ScreenAwake.held, isFalse);
      expect(await run(() => phone.start(game)), isNull);
      await wait(1500);
      expect(find.byType(screen), findsOneWidget);
      expect(ScreenAwake.held, isTrue, reason: 'live: kept on');

      // Sam leaves: the game is over (Luca wins), the screen may sleep.
      expect(await run(sam.forfeit), isNull);
      await wait(1500);
      expect(phone.match!['status'], 'over');
      expect(find.byType(screen), findsOneWidget, reason: 'the result is still up');
      expect(ScreenAwake.held, isFalse);

      // A rematch is live again; leaving the screen lets go.
      expect(await run(() => phone.start(game)), isNull);
      await wait(1500);
      expect(ScreenAwake.held, isTrue);
      await tester.pumpWidget(const SizedBox());
      await wait();
      expect(ScreenAwake.held, isFalse);
      sam.dispose();
    });
  }
}
