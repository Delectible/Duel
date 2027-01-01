import 'dart:async';

import 'package:duel/core/online/cash_service.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/features/tabletop/tools/shared_tool.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart' as server;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';
import 'rig.dart';

server.Player pl(String u) => server.Player(uid: u, name: u);

bool says(Pattern p) => find.textContaining(p).hitTestable().evaluate().isNotEmpty;

/// Real lines: a call takes 0.15 s each way, the live documents 0.3 s.
void lags(Rig r) {
  r.srv.lagAll = const Duration(milliseconds: 150);
  r.srv.listenLagAll = const Duration(milliseconds: 300);
}

/// The phone's put away, the host ends the party; back 40 minutes later.
Future<void> awayWhileItCloses(Rig r, String who, PartyService host) async {
  Away.set(true);
  r.srv.cut.add(who);
  await r.run(host.endParty);
  await r.wait(40 * 60000, 60000);
  r.srv.cut.clear();
  Away.set(false);
  await r.wait(8000);
}

/// The screens of an online game, when it stops under you: always told, and
/// always a way out.
void main() {
  tearDown(() => Away.set(false));

  testWidgets('spades partner picker: the party closes while away, there is a way out', (t) async {
    final r = Rig(t);
    await r.party(['luca', 'sam', 'kit'], bots: 1);
    final luca = r.parties['luca']!;
    lags(r);
    expect(await r.run(() => luca.start('spades', stake: 10)), isNull);
    await r.wait(3000);
    expect(find.byKey(const Key('partner picker')), findsOneWidget);
    await awayWhileItCloses(r, 'sam', luca);
    final crash = t.takeException();
    final ways = r.buttons;
    await r.close();
    expect(crash, isNull);
    expect(ways, isNotEmpty);
  });

  testWidgets('spades partner picker: Back to party really leaves', (t) async {
    final r = Rig(t);
    await r.party(['luca', 'sam', 'kit'], bots: 1);
    final luca = r.parties['luca']!;
    lags(r);
    expect(await r.run(() => luca.start('spades', stake: 10)), isNull);
    await r.wait(3000);
    await t.tap(find.text('Back to party'));
    await r.wait(500);
    await t.tap(find.text('Leave'));
    await r.wait(1500);
    final m = luca.match!;
    // (Nobody's turn once leaving really left: the table waits on the host.)
    final who = m['turn'] is int ? (m['seats']! as List)[m['turn']! as int] as String : null;
    if (who != null) {
      await r.run(
        () => r.srv.referee.move(pl(who), m['id']! as String, m['version']! as int, {
          'kind': 'partner',
          'want': ((m['turn']! as int) + 1) % 4,
        }),
      );
    }
    await r.wait(3000);
    final back =
        find.byKey(const Key('partner picker')).evaluate().isNotEmpty || r.buttons.contains('Leave game');
    await r.close();
    expect(back, isFalse, reason: 'thrown back into the game');
  });

  testWidgets("hold'em: out while the others play on, Back to party keeps you out", (t) async {
    final r = Rig(t, seed: 3);
    await r.party(['luca', 'sam', 'kit']);
    final luca = r.parties['luca']!, sam = r.parties['sam']!;
    lags(r);
    expect(await r.run(() => luca.start('holdem', stake: 10)), isNull);
    final id = luca.match!['id']! as String;
    Map<String, Object?> doc() => r.srv.store.docs['matches/$id']!;
    Map<Object?, Object?> places() => ((doc()['state']! as Map)['places'] as Map?) ?? const {};
    for (var i = 0; i < 6 && ((doc()['state']! as Map)['hands'] as List).length < 2; i++) {
      final m = doc();
      if (m['status'] != 'live') break;
      final uid = (m['seats']! as List)[m['turn']! as int] as String;
      for (final mv
          in uid == 'kit'
              ? [
                  {'kind': 'fold'},
                ]
              : [
                  for (var a = 1500; a > 1300; a -= 5) {'kind': 'raise', 'amount': a},
                  {'kind': 'call'},
                ]) {
        try {
          await r.run(() => r.srv.referee.move(pl(uid), id, m['version']! as int, mv));
          break;
        } on Object catch (_) {}
      }
    }
    await r.wait(30000, 200);
    expect(places().containsKey('${sam.seat}'), isTrue, reason: 'sam is out');
    expect(doc()['status'], 'live');
    await t.tap(find.byKey(const Key('over leave')));
    await r.wait(1500);
    expect(find.byType(TableView), findsNothing, reason: 'home');
    final m = doc();
    final uid = (m['seats']! as List)[m['turn']! as int] as String;
    await r.run(() => r.srv.referee.move(pl(uid), id, m['version']! as int, {'kind': 'fold'}));
    await r.wait(3000);
    final back = find.byType(TableView).evaluate().isNotEmpty;
    // (Opening it again also settles the stake mid-build: debug only.)
    while (t.takeException() != null) {}
    await r.close();
    expect(back, isFalse, reason: 'thrown back to the table by the next move');
  });

  testWidgets('the Leave question up while the game ends and the rematch starts: Leave spares the rematch', (
    t,
  ) async {
    final r = Rig(t);
    await r.party(['luca', 'sam', 'kit']);
    final luca = r.parties['luca']!, sam = r.parties['sam']!;
    lags(r);
    expect(await r.run(() => luca.start('crazy8', stake: 10)), isNull);
    await r.wait(3000);
    await t.tap(find.byTooltip('Leave game'));
    await r.wait(500);
    await r.run(luca.endGame);
    await r.wait(3000);
    expect(await r.run(() => luca.rematch(start: true)), isNull);
    await r.wait(3000);
    await t.tap(find.byKey(const Key('leave')));
    await r.wait(3000);
    final left = [...?(luca.match!['left'] as List?)], seat = sam.seat;
    await r.close();
    expect(left, isNot(contains(seat)), reason: 'the new game was left, its stake lost');
  });

  testWidgets('four in a row: the host ends it, nobody won', (t) async {
    final r = Rig(t);
    await r.party(['luca', 'sam']);
    final luca = r.parties['luca']!;
    lags(r);
    expect(await r.run(() => luca.start('connect4', stake: 10)), isNull);
    await r.wait(2000);
    await r.run(luca.endGame);
    await r.wait(3000);
    final lie = says('luca won') || says('Four in a row, 0 moves');
    await r.close();
    expect(lie, isFalse);
  });

  for (final game in ['crazy8', 'holdem', 'tourney', 'connect4']) {
    testWidgets('$game: the party closed while away, the table says so', (t) async {
      final r = Rig(t);
      await r.party(['luca', 'sam', if (game != 'connect4') 'kit']);
      final luca = r.parties['luca']!;
      lags(r);
      expect(await r.run(() => luca.start(game, stake: game == 'tourney' ? 0 : 10)), isNull);
      await r.wait(3000);
      await awayWhileItCloses(r, 'sam', luca);
      while (t.takeException() != null) {}
      final told = find
          .textContaining(RegExp('party (is|has)|ended|moved on|is over', caseSensitive: false))
          .hitTestable()
          .evaluate()
          .isNotEmpty;
      await r.close();
      expect(told, isTrue, reason: 'still "Your turn", for ever');
    });
  }

  for (final game in ['crazy8', 'tourney', 'connect4']) {
    testWidgets('watching $game: the party closes, the screen says so', (t) async {
      final r = Rig(t);
      await r.party(['luca', 'sam'], screen: 'luca');
      final luca = r.parties['luca']!;
      expect(await r.run(() => luca.start(game, stake: 0)), isNull);
      final kit = r.person('kit');
      await t.pumpWidget(const SizedBox());
      await r.app('kit');
      expect(await r.run(() => kit.join(luca.code!)), isNull);
      await r.wait(2000);
      await t.tap(find.byKey(const Key('home watch')));
      await r.wait(3000);
      lags(r);
      await r.run(luca.endParty);
      await r.wait(10000);
      final told = find
          .textContaining(RegExp('ended|moved on|is over|stopped', caseSensitive: false))
          .hitTestable()
          .evaluate()
          .isNotEmpty;
      await r.close();
      expect(told, isTrue);
    });
  }

  testWidgets('Leave with the line down: out at once, and the referee hears it when it can', (t) async {
    final r = Rig(t);
    await r.party(['luca', 'sam', 'kit']);
    final luca = r.parties['luca']!, sam = r.parties['sam']!;
    bool left() => (luca.match!['left'] as List?)?.contains(sam.seat) ?? false;
    lags(r);
    expect(await r.run(() => luca.start('crazy8', stake: 10)), isNull);
    await r.wait(3000);
    await t.tap(find.byTooltip('Leave game'));
    await r.wait(500);
    r.srv.dropCalls = 2;
    await t.tap(find.byKey(const Key('leave')));
    await r.wait(2000);
    final out = !r.buttons.contains('Leave game') && !sam.inGame, before = left();
    await r.wait(15000);
    final after = left(), stays = !r.buttons.contains('Leave game');
    await r.close();
    expect((out, before, after, stays), (true, false, true, true));
  });

  testWidgets('Left with the line down, then back before the referee heard: still in, stake and all', (
    t,
  ) async {
    final r = Rig(t);
    await r.party(['luca', 'sam', 'kit']);
    final luca = r.parties['luca']!, sam = r.parties['sam']!;
    expect(await r.run(() => luca.start('crazy8', stake: 10)), isNull);
    await r.wait(3000);
    r.srv.dropCalls = 1;
    expect(await r.run(() => sam.forfeit(stake: 10)), isNull);
    final out = sam.leftGame;
    expect(await r.run(sam.rejoin), isNull);
    await r.wait(20000);
    final back = sam.inGame, left = luca.match!['left'] as List?;
    await r.close();
    expect((out, back), (true, true));
    expect(left ?? const [], isEmpty);
  });

  testWidgets('cash table: the buy-in went through but its answer was lost, you are back in the game', (
    t,
  ) async {
    usePhone(t, phones['small']!);
    final srv = FakeServer(seed: 5);
    final account = Account()..name = 'Luca';
    account.bonus('test', 2900);
    final service = CashService(PartyService(srv.player('luca'), account: account));
    Future<void> wait([int ms = 400]) async {
      for (var i = 0; i < 4; i++) {
        srv.now = srv.now.add(Duration(milliseconds: ms ~/ 4));
        unawaited(srv.publish());
        await t.pump(Duration(milliseconds: ms ~/ 4));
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
      for (var i = 0; i < 600 && !done; i++) {
        await wait(40);
      }
      expect(done, isTrue);
      return result;
    }

    Future<Map<String, Object?>> table() async =>
        (await run<Map<String, Object?>?>(() => srv.store.get('cash/kitchen')))!;
    await wait(1500);
    final doc = await run(() => service.sit(CashStake.kitchen, 1000));
    final c = OnlineCashController.forTable(
      service,
      doc,
      you: account.persona,
      pace: 0.05,
      clock: () => srv.now,
    );
    final first = c.mySeat;
    c.start();
    var broke = false;
    for (var i = 0; i < 600 && c.phase != TablePhase.finished; i++) {
      await wait(200);
      if (c.yourTurn) c.act(const Move.fold());
      final d = await table();
      if (!broke && (d['hand'] as Map?)?['won'] != null) {
        final seats = [...d['seats']! as List];
        seats[first] = {...seats[first]! as Map, 'stack': 0};
        await run(() => srv.store.transaction((tx) async => tx.set('cash/kitchen', {...d, 'seats': seats})));
        broke = true;
      }
      if (c.waitingForYou) c.nextHand();
    }
    expect(c.phase, TablePhase.finished);
    for (var i = 0; i < 50 && CashTableState.fromJson(await table()).people.isNotEmpty; i++) {
      await wait(3000);
      await run(() => service.tick(CashStake.kitchen));
    }
    expect(c.seated, isFalse);
    final before = account.balance;
    srv.loseAnswers = 1;
    await run(() => c.rebuy(1000));
    await wait(8000);
    final seated = CashTableState.fromJson(await table()).people.any((s) => s.id == 'luca');
    final stuck = c.phase == TablePhase.finished;
    final paid = before - account.balance;
    c.dispose();
    await t.pumpWidget(const SizedBox());
    await wait(20000);
    expect((seated, stuck, paid), (true, false, 1000), reason: 'charged and seated, yet "Out of chips"');
  });

  testWidgets("dice helper: the host's roll lost on the way still reaches the others", (t) async {
    final r = Rig(t);
    await r.party(['luca', 'sam']);
    final luca = r.parties['luca']!, sam = r.parties['sam']!;
    expect(await r.run(() => luca.helperCall(kind: 'dice')), isNull);
    await r.wait(1000);
    final host = SharedTool('dice', luca), watcher = SharedTool('dice', sam);
    await r.wait(1000);
    host.send({
      'tray': [1],
      'roll': 1,
    });
    await r.wait(1000);
    expect(watcher.state?['roll'], 1);
    r.srv.dropCalls = 1;
    host.send({
      'tray': [6],
      'roll': 2,
    });
    await r.wait(30000, 250);
    final seen = watcher.state?['roll'];
    host.dispose();
    watcher.dispose();
    await r.close();
    expect(seen, 2);
  });
}
