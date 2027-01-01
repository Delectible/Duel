import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/bj_service.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/session/seats.dart';
import 'package:duel/games/blackjack/ui/bj_lobby.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/core/session/places.dart';
import 'package:duel/features/friends/invites.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/features/tabletop/tools/cards/dealer_controller.dart';
import 'package:duel/features/tabletop/tools/chip_bank.dart';
import 'package:duel/games/bank/ui/bank_table_controller.dart';
import 'package:duel/features/tabletop/scorer/scorer_controller.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/scoreboard/scoreboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/main.dart';
import 'rig.dart';
import 'social_fakes.dart';

Finder key(String k) => find.byKey(Key(k)).hitTestable();
bool on(Finder f) => f.evaluate().isNotEmpty;
bool says(Pattern p) => on(find.textContaining(p).hitTestable());

String texts() => [
  for (final e in find.byType(Text).hitTestable().evaluate()) (e.widget as Text).data ?? '',
].where((s) => s.isNotEmpty).join(' | ');

extension on Rig {
  NavigatorState get nav => t.state<NavigatorState>(find.byType(Navigator).first);
  Map<String, Object?> doc(String p) => srv.store.docs[p] ?? const {};
  int wallet(String u) => doc('wallets/$u')['balance'] as int? ?? -1;
  Map<Object?, Object?>? seatAt(String table, String u) =>
      ((doc(table)['seats'] as List?) ?? const []).where((s) => s is Map && s['id'] == u).firstOrNull as Map?;

  Future<void> alone(String who, {int bonus = 2900}) async {
    final p = person(who);
    accounts[who]!.bonus('test', bonus);
    await app(who);
    await wait(1500);
    expect(p.uid, who);
  }

  Future<void> push(Widget w) async {
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => w)));
    await wait(1500);
  }

  Future<bool> until(bool Function() f, [int ms = 90000, int step = 200]) async {
    for (var i = 0; i < ms && !f(); i += step) {
      await wait(step, step);
    }
    return f();
  }

  Future<void> sitCash(String stake) async {
    await t.ensureVisible(find.byKey(Key('table $stake')));
    await wait(300);
    await t.tap(key('table $stake'));
    await wait(800);
    final pick = [
      for (var i = 0; i < 6; i++)
        if (on(key('pick seat $i'))) i,
    ];
    if (pick.isNotEmpty) {
      await t.tap(key('pick seat ${pick.first}'));
      await wait(800);
    }
    await t.tap(key('buy in go'));
    await wait(1500);
    expect(find.byType(CashScreen), findsOneWidget);
  }

  Future<void> sitBj(int min) async {
    await t.ensureVisible(find.byKey(Key('sit $min')));
    await wait(300);
    await t.tap(key('sit $min'));
    await wait(2000);
    expect(find.byType(BjScreen), findsOneWidget);
  }

  Future<void> cash(String who, {CashStake stake = CashStake.kitchen, int buyIn = 1000}) async {
    final s = CashService(parties[who]!);
    final d = await run(() => s.sit(stake, buyIn));
    await push(CashScreen.online(service: s, doc: d));
  }
}

/// Random taps at the tables, in the helpers and on the party screen: how
/// many runs of each (`SOAKS=8` for a long look).
final _soaks = int.parse(Platform.environment['SOAKS'] ?? '1');

void main() {
  // (As in the app; the tests' config turns it off.)
  setUp(() => PartyService.watchesLobby = true);
  tearDown(() {
    PartyService.watchesLobby = false;
    Away.set(false);
    Seats.opening = null;
  });

  testWidgets('cash: a call tapped as the line drops for six seconds still gets played', (t) async {
    final r = Rig(t);
    await r.alone('sam');
    r.srv.lagAll = const Duration(milliseconds: 100);
    await r.cash('sam');
    expect(await r.until(() => on(key('call'))), isTrue);
    await r.wait(600);
    int mine() => ((r.doc('cash/kitchen')['hand'] as Map)['moves'] as List).length;
    final n = mine();
    r.srv.cut.add('sam');
    await t.tap(key('call'));
    await r.wait(6000);
    r.srv.cut.clear();
    await r.wait(10000);
    final after = mine(), again = on(key('call'));
    Object? crash;
    var turns = 0;
    for (var i = 0; i < 100; i++) {
      await r.wait(2000, 100);
      crash ??= t.takeException();
      while (t.takeException() != null) {}
      if (on(key('fold'))) turns++;
    }
    debugPrint(texts());
    debugPrint(
      'moves $n -> $after, call again $again; crash $crash; my turns shown later $turns; '
      'af ${r.seatAt('cash/kitchen', 'sam')?['af']} hand ${(r.doc('cash/kitchen')['hand'] as Map?)?['no']}',
    );
    await r.close();
    expect(after > n || again, isTrue, reason: 'neither played nor asked again');
    expect(crash, isNull);
  });

  testWidgets('bj: back tapped twice ends in the lobby', (t) async {
    final r = Rig(t);
    await r.alone('sam');
    r.srv.lagAll = const Duration(milliseconds: 250);
    await r.push(const BjLobby());
    await r.wait(2000);
    await t.ensureVisible(find.byKey(const Key('sit 10')));
    await r.wait(300);
    await t.tap(key('sit 10'));
    await r.wait(3000);
    expect(find.byType(BjScreen), findsOneWidget);
    await t.tap(find.byTooltip('Leave game'));
    await r.wait(200);
    await t.tap(find.byTooltip('Leave game'));
    await r.wait(3000);
    final lobby = on(find.byType(BjLobby));
    await r.close();
    expect(lobby, isTrue);
  });

  for (final kind in ['bj', 'cash']) {
    testWidgets('$kind: back at your table on launch, getting up tapped twice on a slow line: home', (
      t,
    ) async {
      final r = Rig(t);
      final p = r.person('sam');
      r.accounts['sam']!.bonus('test', 2900);
      await r.wait(1500);
      if (kind == 'bj') {
        await r.run(() => BjService(p).sit('corner'));
        r.accounts['sam']!.seatedAt = 'bj:corner';
      } else {
        await r.run(() => CashService(p).sit(CashStake.kitchen, 1000));
        r.accounts['sam']!.seatedAt = 'cash:kitchen';
      }
      await r.app('sam');
      await r.wait(3000);
      final screen = kind == 'bj' ? find.byType(BjScreen) : find.byType(CashScreen);
      expect(screen, findsOneWidget);
      if (kind == 'bj') {
        r.srv.lagAll = const Duration(milliseconds: 250);
        await t.tap(find.byTooltip('Leave game'));
        await r.wait(200);
        await t.tap(find.byTooltip('Leave game'));
      } else {
        r.srv.lagAll = const Duration(milliseconds: 1200);
        for (var i = 0; i < 2; i++) {
          if (on(key('leave'))) await t.tap(key('leave'));
          await r.wait(500);
          if (on(key('cash out'))) await t.tap(key('cash out'));
          await r.wait(500);
        }
      }
      await r.wait(8000);
      final blank = !r.nav.canPop() && find.byType(ToonBox).evaluate().isEmpty;
      final routes = find.byType(Text).evaluate().length;
      debugPrint('texts on screen: $routes');
      await r.close();
      expect(blank || routes == 0, isFalse, reason: 'an empty screen');
    });
  }

  testWidgets('cash: sat down, the answer lost: at that table, charged once', (t) async {
    final r = Rig(t);
    await r.alone('sam');
    await r.push(const CashLobbyScreen());
    await r.wait(1500);
    final before = r.wallet('sam');
    await t.ensureVisible(find.byKey(const Key('table kitchen')));
    await r.wait(300);
    await t.tap(key('table kitchen'));
    await r.wait(800);
    final pick = [
      for (var i = 0; i < 6; i++)
        if (on(key('pick seat $i'))) i,
    ];
    if (pick.isNotEmpty) {
      await t.tap(key('pick seat ${pick.first}'));
      await r.wait(800);
    }
    r.srv.loseAnswers = 1;
    await t.tap(key('buy in go'));
    await r.wait(5000);
    final s = t.widgetList<CashScreen>(find.byType(CashScreen)).firstOrNull;
    final local = s != null && s.service == null, seat = r.seatAt('cash/kitchen', 'sam');
    debugPrint(
      'before $before wallet ${r.wallet('sam')} shown ${r.accounts['sam']!.balance} '
      'seat ${seat?['stack']} local $local',
    );
    await r.close();
    expect(seat != null && local, isFalse, reason: 'seated and charged online, yet playing at a local one');
  });

  testWidgets('cash: got up with the line down, back at the same table: left in peace', (t) async {
    final r = Rig(t);
    await r.alone('sam');
    await r.push(const CashLobbyScreen());
    await r.wait(1000);
    await r.sitCash('kitchen');
    await r.wait(3000);
    r.srv.dropCalls = 1;
    await t.tap(key('leave'));
    await r.wait(500);
    await t.tap(key('cash out'));
    await r.wait(1000);
    await t.ensureVisible(find.byKey(const Key('table kitchen')));
    await t.tap(key('table kitchen'));
    await r.wait(1000);
    final back = on(find.byType(CashScreen));
    debugPrint('back: $back ${texts()}');
    await r.wait(8000);
    final seat = r.seatAt('cash/kitchen', 'sam');
    debugPrint('seat $seat; ${texts()}');
    while (t.takeException() != null) {}
    await r.close();
    expect(back && (seat == null || seat['leaving'] == true), isFalse, reason: 'stood up while playing');
  });

  testWidgets('bj: got up with the line down, back at the same table: left in peace', (t) async {
    final r = Rig(t);
    await r.alone('sam');
    await r.push(const BjLobby());
    await r.wait(1000);
    await r.sitBj(10);
    r.srv.dropCalls = 1;
    await t.tap(find.byTooltip('Leave game'));
    await r.wait(1000);
    await t.ensureVisible(find.byKey(const Key('sit 10')));
    await t.tap(key('sit 10'));
    await r.wait(800);
    final back = on(find.byType(BjScreen));
    debugPrint('back: $back ${texts()}');
    await r.wait(8000);
    final seat = r.seatAt('bj/corner', 'sam');
    debugPrint('seat $seat; ${texts()}');
    while (t.takeException() != null) {}
    await r.close();
    expect(back && seat == null, isFalse, reason: 'stood up while playing');
  });

  testWidgets('bj: slow answers, quick documents: the next hit is not held up', (t) async {
    final r = Rig(t, seed: 3);
    await r.alone('sam');
    await r.push(const BjLobby());
    await r.wait(1000);
    await r.sitBj(10);
    var held = 0, longest = 0;
    r.srv.slowAnswers['sam'] = const Duration(seconds: 12);
    for (var i = 0; i < 900; i++) {
      await r.wait(200, 100);
      if (on(key('deal')) && t.widget<ToonButton>(find.byKey(const Key('deal'))).onPressed != null) {
        await t.tap(key('deal'));
      }
      if (on(key('no insurance'))) await t.tap(key('no insurance'));
      if (on(key('hit'))) {
        final live = t.widget<ToonButton>(find.byKey(const Key('hit'))).onPressed != null;
        final d = r.doc('bj/corner');
        if (live) {
          held = 0;
          await t.tap(key('hit'));
        } else if (d['phase'] == 'playing' && (d['seats'] as List)[d['turn'] as int]?['id'] == 'sam') {
          held += 200;
          if (held > longest) longest = held;
        }
      }
    }
    debugPrint('longest dead $longest; ${texts()}');
    await r.close();
    expect(longest, lessThan(9000));
  });

  testWidgets('cash: sitting idle with the phone on: told the truth about your chips', (t) async {
    final r = Rig(t);
    await r.alone('sam');
    await r.cash('sam');
    String? last;
    for (var i = 0; i < 240; i++) {
      await r.wait(2000, 200);
      final x = [
        for (final e in find.byType(ToonButton).hitTestable().evaluate()) '${(e.widget as ToonButton).key}',
      ].join(',');
      final s = r.seatAt('cash/kitchen', 'sam');
      final line =
          'seat ${s?['stack']} leaving ${s?['leaving']} away ${s?['away']} out ${says('Out of chips')}'
          ' still ${says('till here')}';
      if (line != last) debugPrint('${i * 2}s $line $x');
      last = line;
      if (s == null) break;
    }
    await r.wait(20000, 200);
    debugPrint('${r.wallet('sam')} ${texts()}');
    final lie = says('Out of chips');
    while (t.takeException() != null) {}
    await r.close();
    expect(lie, isFalse);
  });

  for (final kind in ['cash', 'bj']) {
    for (var seed = 1; seed <= _soaks; seed++) {
      testWidgets('$kind: soak $seed', (t) async {
        final r = Rig(t, seed: seed);
        final rnd = Random(seed * 77);
        await r.alone('sam', bonus: 30000);
        r.srv.lagAll = const Duration(milliseconds: 120);
        r.srv.listenLagAll = const Duration(milliseconds: 250);
        final log = <String>[];
        await r.push(kind == 'cash' ? const CashLobbyScreen() : const BjLobby());
        await r.wait(1500);
        kind == 'cash' ? await r.sitCash('kitchen') : await r.sitBj(10);
        final skip = {'sound sheet', 'guide', 'history', 'hand chart', 'hurry'};
        Future<void> poke() async {
          final bs = [
            for (final e in find.byType(ToonButton).hitTestable().evaluate())
              if ((e.widget as ToonButton).onPressed != null && (e.widget as ToonButton).key != null)
                if (!skip.any((s) => '${(e.widget as ToonButton).key}'.contains(s))) e.widget as ToonButton,
          ];
          if (bs.isEmpty) return;
          final b = bs[rnd.nextInt(bs.length)];
          if ('${b.key}'.contains(RegExp('lobby|table ')) || b.tooltip == 'Back') return;
          if (b.key == const Key('leave') && rnd.nextInt(10) > 0) return;
          log.add('${r.ms ~/ 1000}s ${b.key}');
          await t.tap(find.byWidget(b), warnIfMissed: false);
        }

        var out = 0;
        for (var i = 0; i < 260; i++) {
          switch (rnd.nextInt(30)) {
            case 0:
              r.srv.dropCalls = 1 + rnd.nextInt(3);
              log.add('${r.ms ~/ 1000}s drop');
            case 1:
              r.srv.loseAnswers = 1 + rnd.nextInt(2);
              log.add('${r.ms ~/ 1000}s lose');
            case 2:
              r.srv.cut.add('sam');
              log.add('${r.ms ~/ 1000}s cut');
            case 3 || 4:
              r.srv.cut.clear();
              r.srv.slowAnswers.clear();
            case 5:
              r.srv.slowAnswers['sam'] = Duration(seconds: 1 + rnd.nextInt(7));
              log.add('${r.ms ~/ 1000}s slow');
            case 6:
              Away.set(true);
              log.add('${r.ms ~/ 1000}s away');
              await r.wait(2000 + rnd.nextInt(60000), 500);
              Away.set(false);
            case 7:
              r.srv.breakListeners();
              log.add('${r.ms ~/ 1000}s break');
          }
          await poke();
          await r.wait(800 + rnd.nextInt(1500), 100);
          final e = t.takeException();
          if (e != null) fail('crash $e\n${log.reversed.take(25).join('\n')}');
          if (!on(find.byType(kind == 'cash' ? CashScreen : BjScreen)) && !on(key('still here'))) out++;
          if (out > 2) {
            while (r.nav.canPop() && !on(find.byType(kind == 'cash' ? CashLobbyScreen : BjLobby))) {
              r.nav.pop();
              await r.wait(500);
            }
            if (!on(find.byType(kind == 'cash' ? CashLobbyScreen : BjLobby))) {
              await r.push(kind == 'cash' ? const CashLobbyScreen() : const BjLobby());
            }
            r.srv.cut.clear();
            r.srv.slowAnswers.clear();
            r.srv.dropCalls = r.srv.loseAnswers = 0;
            await r.wait(20000, 500);
            log.add('${r.ms ~/ 1000}s lobby');
            final k = kind == 'cash' ? 'table kitchen' : 'sit 10';
            await t.ensureVisible(find.byKey(Key(k)));
            await r.wait(300);
            await t.tap(key(k));
            await r.wait(900);
            for (var s = 0; s < 6; s++) {
              if (on(key('pick seat $s'))) {
                await t.tap(key('pick seat $s'));
                break;
              }
            }
            await r.wait(900);
            if (on(key('buy in go'))) await t.tap(key('buy in go'));
            await r.wait(2500);
            out = 0;
          }
        }
        // The line's fine from here: something to do before long.
        r.srv.cut.clear();
        r.srv.slowAnswers.clear();
        r.srv.dropCalls = r.srv.loseAnswers = 0;
        if (on(key('still here'))) await t.tap(key('still here'));
        for (final k in ['stay', 'back in', 'sit again']) {
          if (on(key(k))) await t.tap(key(k));
          await r.wait(500);
        }
        bool live() => !on(find.byType(kind == 'cash' ? CashScreen : BjScreen)) || kind == 'cash'
            ? on(key('fold')) || on(key('rebuy')) || on(find.byType(CashLobbyScreen)) || on(key('keep all'))
            : on(key('hit')) ||
                  on(key('sit again')) ||
                  on(find.byType(BjLobby)) ||
                  (on(key('deal')) && t.widget<ToonButton>(find.byKey(const Key('deal'))).onPressed != null);
        var ok = live();
        for (var i = 0; i < 500 && !ok; i++) {
          if (on(key('back in'))) await t.tap(key('back in'));
          if (on(key('next hand'))) await t.tap(key('next hand'));
          await r.wait(200, 200);
          ok = live();
        }
        final shown = r.accounts['sam']!.balance, wallet = r.wallet('sam');
        final end = '${texts()}\n${r.buttons}\n${log.reversed.take(25).join('\n')}';
        await r.close();
        expect(ok, isTrue, reason: end);
        expect(shown, wallet, reason: end);
      });
    }
  }

  testWidgets('the balance follows again after the live lines broke once', (t) async {
    final r = Rig(t);
    await r.alone('sam');
    final a = r.accounts['sam']!;
    expect(a.balance, r.wallet('sam'));
    r.srv.breakListeners();
    await r.wait(15000, 250);
    // Sits down and gets up again on another device: the referee moves the
    // pips, this phone only has its wallet document to go by.
    final tablet = CashService(
      PartyService(r.srv.player('sam'), account: Account()..name = 'sam', clock: r.clock),
    );
    final d = await r.run(() => tablet.sit(CashStake.kitchen, 1000));
    await r.wait(60000, 500);
    final shown = a.balance, real = r.wallet('sam');
    debugPrint('${d.keys}; shown $shown, real $real');
    tablet.party.dispose();
    await r.close();
    expect(shown, real);
  });

  testWidgets('score counter: two quick taps, the first answer lost, count twice, not three times', (
    t,
  ) async {
    final r = Rig(t);
    await r.party(['luca', 'sam']);
    final luca = r.parties['luca']!;
    expect(await r.run(() => luca.helperCall(kind: 'scorer')), isNull);
    await r.wait(1500);
    final c = ScorerController.shared(account: r.accounts['luca']!, party: luca, seat: true);
    await r.wait(1500);
    final me = c.me!;
    r.srv.loseAnswers = 1;
    unawaited(c.score(me, 1));
    await r.wait(300);
    unawaited(c.score(c.me!, 1));
    await r.wait(10000, 250);
    final shown = c.board.score(me.id);
    final real = ScoreBoard.fromJson(r.doc('boards/${luca.partyId}')['board']! as Map).score(me.id);
    c.dispose();
    await r.close();
    expect((shown, real), (2, 2));
  });

  for (var seed = 1; seed <= _soaks; seed++) {
    testWidgets('helpers: soak $seed', (t) async {
      final rng = Random(seed);
      final r = Rig(t, seed: seed);
      await r.party(['luca', 'sam']);
      final who = ['luca', 'sam'];
      final luca = r.parties['luca']!;
      await r.wait(1000);
      final sc = {
        for (final w in who)
          w: ScorerController.shared(account: r.accounts[w]!, party: r.parties[w]!, seat: w == 'luca'),
      };
      final ch = {for (final w in who) w: ChipsController.shared(r.accounts[w]!, r.parties[w]!)};
      final de = {for (final w in who) w: DealerController.shared(r.parties[w]!)};
      final ba = {for (final w in who) w: BankTableController.shared(r.parties[w]!)};
      await r.wait(1500);
      await r.run(() => ch['luca']!.apply({'op': 'setup', 'start': 1000}));
      await r.run(
        () => ba['luca']!.apply({
          'op': 'new',
          'names': ['luca', 'sam'],
          'uids': who,
          'rounds': 10,
          'dice': true,
        }),
      );
      await r.wait(1000);
      var oks = 0;
      for (var n = 0; n < 120; n++) {
        final f = rng.nextInt(18);
        final uid = who[rng.nextInt(2)];
        if (f == 0) r.srv.loseAnswers = 1 + rng.nextInt(3);
        if (f == 1) r.srv.dropCalls = 1 + rng.nextInt(4);
        if (f == 2) r.srv.cut.add(uid);
        if (f == 3) r.srv.slowAnswers[uid] = Duration(milliseconds: rng.nextInt(5000));
        if (f == 4) r.srv.breakListeners();
        if (f == 5) r.srv.listenLag[uid] = Duration(milliseconds: rng.nextInt(3000));
        if (f >= 6 && f < 10) {
          r.srv.cut.clear();
          r.srv.slowAnswers.clear();
        }
        final w = who[rng.nextInt(2)];
        final g = ba[w]!.table;
        Future<bool>? did;
        switch (rng.nextInt(4)) {
          case 0:
            final ps = sc[w]!.board.players;
            if (ps.isNotEmpty) {
              did = rng.nextInt(5) == 0
                  ? sc[w]!.undo()
                  : sc[w]!.score(ps[rng.nextInt(ps.length)], 1 + rng.nextInt(5));
            }
          case 1:
            final seat = ch[w]!.me;
            if (seat != null) {
              did = ch[w]!.apply(
                rng.nextInt(5) == 0
                    ? {'op': 'win', 'p': seat.id}
                    : {'op': 'bet', 'p': seat.id, 'n': 10 * (1 + rng.nextInt(4))},
              );
            }
          case 2:
            did = de[w]!.apply(
              rng.nextInt(6) == 0 ? {'op': 'collect'} : {'op': rng.nextBool() ? 'draw' : 'turn', 'n': 1},
            );
          case 3:
            final me = ba[w]!.me;
            did = ba[w]!.apply(
              rng.nextInt(3) == 0 && me != null
                  ? {'op': 'bank', 'p': me, 'round': g.play().round, 'at': 0}
                  : {'op': 'roll', 'a': 1 + rng.nextInt(6), 'b': 1 + rng.nextInt(6)},
            );
        }
        if (did != null) unawaited(did.then((v) => v ? oks++ : 0));
        await r.wait(const [100, 300, 1000, 3000][rng.nextInt(4)], 100);
        if (n == 60) {
          // Sam's phone is put away for forty minutes, and comes back.
          r.srv.cut.add('sam');
          await r.wait(40 * 60000, 10000);
          r.srv.cut.clear();
        }
      }
      r.srv
        ..cut.clear()
        ..slowAnswers.clear()
        ..listenLag.clear()
        ..loseAnswers = 0
        ..dropCalls = 0;
      await r.wait(90000, 500);
      final pid = luca.partyId!;
      final bad = <String>[];
      for (final w in who) {
        void same(String what, Object? a, Object? b) {
          if (jsonEncode(a) != jsonEncode(b)) bad.add('$w $what: ${jsonEncode(a)} != ${jsonEncode(b)}');
        }

        if (r.parties[w]!.partyId != pid) bad.add('$w out of the party');
        same('scores', sc[w]!.board.toJson(), r.doc('boards/$pid')['board']);
        same('chips', ch[w]!.table?.toJson(), r.doc('chips/$pid')['table']);
        same('bank', ba[w]!.table.toJson(), (r.doc('tools/$pid')['bank'] as Map?)?['table']);
        final d = Map.of(r.doc('deck/$pid/hands/$w'));
        same(
          'hand',
          [for (final c in de[w]!.hand(w)) '$c'].length,
          ((d['cards'] as List?) ?? const []).length,
        );
        if (de[w]!.busy) bad.add('$w dealer busy');
        // Everything still works.
        if (!await r.run(() => sc[w]!.score(sc[w]!.me ?? sc[w]!.board.players.first, 1))) {
          bad.add('$w cannot score: ${sc[w]!.error}');
        }
        if (!await r.run(() => de[w]!.apply({'op': 'draw', 'n': 1}))) {
          bad.add('$w cannot draw: ${de[w]!.error}');
        }
      }
      final total = ch['luca']!.table!;
      final sum = total.pot + total.seats.fold<int>(0, (a, s) => a + s.stack + s.bet);
      if (sum != 2000) bad.add('chips add up to $sum');
      debugPrint('oks $oks');
      for (final w in who) {
        sc[w]!.dispose();
        ch[w]!.dispose();
        de[w]!.dispose();
        ba[w]!.dispose();
      }
      await r.close();
      expect(bad, isEmpty);
    });
  }

  for (var seed = 1; seed <= _soaks; seed++) {
    testWidgets('party: soak $seed', (t) async {
      final rng = Random(seed);
      final r = Rig(t, seed: seed);
      await r.party(seed.isEven ? ['sam', 'luca'] : ['luca', 'sam']);
      final sam = r.parties['sam']!, luca = r.parties['luca']!;
      for (final a in r.accounts.values) {
        a.bonus('b', 3000);
      }
      // What [Social] does: a hello makes the player, and finds the party a
      // lost answer put them in.
      for (final (w, p) in [('sam', sam), ('luca', luca)]) {
        Future<void> hello() async {
          for (var n = 0; n < 40; n++) {
            try {
              final d = await r.srv.player(w).call('/v1/hello', {'installId': w, 'name': w});
              if (d['party'] case final String id) p.adopt(id);
              return;
            } on Object {
              await Future<void>.delayed(const Duration(seconds: 5));
            }
          }
        }

        await r.run(hello);
        p.onUnsure = () => unawaited(hello());
      }
      await r.wait(1500);
      const games = ['connect4', 'gofish', 'holdem', 'farkle', 'gops', 'crazy8', 'liars', 'bs'];
      final log = <String>[];
      for (var n = 0; n < 110; n++) {
        final f = rng.nextInt(20);
        if (f == 0) r.srv.loseAnswers = 1;
        if (f == 1) r.srv.dropCalls = 1 + rng.nextInt(2);
        if (f == 2) r.srv.cut.add(rng.nextBool() ? 'sam' : 'luca');
        if (f == 3) r.srv.slowAnswers['sam'] = Duration(milliseconds: rng.nextInt(6000));
        if (f == 4) r.srv.breakListeners();
        if (f == 5) r.srv.listenLag['sam'] = Duration(milliseconds: rng.nextInt(3000));
        if (f >= 6 && f < 11) {
          r.srv.cut.clear();
          r.srv.slowAnswers.clear();
        }
        // Luca, by himself.
        final game = games[rng.nextInt(games.length)];
        switch (rng.nextInt(12)) {
          case 0:
            unawaited(luca.leave());
          case 1 || 2:
            final code = sam.code;
            if (!luca.inParty && code != null) unawaited(luca.join(code));
          case 3:
            unawaited(luca.mode == 'vote' ? luca.vote(game) : luca.start(game));
          case 4:
            unawaited(luca.rematch());
          case 5:
            unawaited(luca.setMode(const ['host', 'vote', 'first'][rng.nextInt(3)]));
          case 6:
            if (luca.playing) unawaited(luca.forfeit());
          case 7:
            if (luca.isHost) unawaited(luca.helperCall(kind: 'scorer'));
        }
        // Sam taps.
        if (rng.nextInt(7) == 0 && !on(find.byType(PartyScreen)) && !sam.inGame) {
          r.nav.popUntil((x) => x.isFirst);
          unawaited(r.nav.push(placeRoute(Place.party, (_) => const PartyScreen())));
          await r.wait(600);
        } else {
          if (rng.nextInt(8) == 0) {
            unawaited(sam.mode == 'vote' ? sam.vote(game) : sam.start(game));
          }
          if (!sam.inParty && rng.nextInt(3) == 0) {
            final code = luca.code;
            unawaited(code != null ? sam.join(code) : sam.create());
          }
          final live = [
            for (final e in find.byType(ToonButton).hitTestable().evaluate())
              if ((e.widget as ToonButton).onPressed != null &&
                  !RegExp(
                    'copy|share|report|menu|store|Settings',
                  ).hasMatch('${e.widget.key} ${(e.widget as ToonButton).tooltip}'))
                e.widget,
          ];
          if (live.isNotEmpty) {
            final b = live[rng.nextInt(live.length)];
            log.add('${b.key ?? (b as ToonButton).tooltip}');
            final f = find.byWidget(b).hitTestable();
            await t.tap(f.first, warnIfMissed: false);
            if (rng.nextInt(3) == 0) {
              await r.wait(100);
              if (on(f)) await t.tap(f.first, warnIfMissed: false);
            }
          }
        }
        await r.wait(const [100, 500, 2000, 4000][rng.nextInt(4)], 100);
        final e = t.takeException();
        if (e != null) fail('$e after $log');
      }
      r.srv
        ..cut.clear()
        ..slowAnswers.clear()
        ..listenLag.clear()
        ..loseAnswers = 0
        ..dropCalls = 0;
      await r.wait(120000, 500);
      final bad = <String>[];
      for (final (w, p) in [('sam', sam), ('luca', luca)]) {
        final real = [
          for (final e in r.srv.store.docs.entries)
            if (e.key.startsWith('parties/') && ((e.value['members'] as List?) ?? const []).contains(w))
              e.value['id'],
        ].firstOrNull;
        final pid = p.partyId;
        if (pid != real) bad.add('$w thinks $pid, referee $real');
        if (p.busy) bad.add('$w busy for good');
        if (p.sending('bots') || p.sending('mode') || p.sending('vote')) bad.add('$w still sending');
        if (pid != null) {
          final d = r.doc('parties/$pid');
          for (final k in ['members', 'mode', 'bots', 'votes', 'host', 'matchId', 'helper']) {
            if (jsonEncode(d[k]) != jsonEncode(p.party![k])) bad.add('$w $k: ${p.party![k]} != ${d[k]}');
          }
          final m = d['matchId'];
          if (m != null &&
              p.match?['version'] != r.doc('matches/$m')['version'] &&
              p.match?['status'] == 'live') {
            bad.add('$w match behind');
          }
        }
        if (r.accounts[w]!.balance != r.wallet(w)) {
          bad.add('$w balance ${r.accounts[w]!.balance} != ${r.wallet(w)}');
        }
      }
      debugPrint('${texts()}\nlog ${log.length}: $log');
      await r.close();
      expect(bad, isEmpty);
    });
  }

  for (final next in ['connect4', 'farkle', 'crazy8', 'gops']) {
    testWidgets("hold'em over on screen, the host starts $next: you're in it", (t) async {
      final r = Rig(t);
      await r.party(['luca', 'sam']);
      final luca = r.parties['luca']!;
      expect(await r.run(() => luca.start('holdem')), isNull);
      await r.wait(8000, 100);
      expect(find.byType(PokerScreen), findsOneWidget);
      await r.run(luca.endGame);
      await r.wait(5000, 100);
      final e0 = t.takeException();
      expect(await r.run(() => luca.start(next)), isNull);
      Object? crash;
      for (var i = 0; i < 80; i++) {
        await r.wait(200);
        crash ??= t.takeException();
        while (t.takeException() != null) {}
      }
      final text = texts(), poker = on(find.byType(PokerScreen));
      debugPrint('$next: $e0 / $crash; poker still $poker; $text');
      await r.close();
      while (t.takeException() != null) {}
      expect(poker, isFalse, reason: text);
      expect(crash, isNull);
    });
  }

  for (final next in ['holdem', 'farkle']) {
    testWidgets("hold'em over on screen, phone away while the others start $next: no made-up table", (
      t,
    ) async {
      final r = Rig(t);
      await r.party(['luca', 'sam', 'ana']);
      final luca = r.parties['luca']!, sam = r.parties['sam']!;
      expect(await r.run(() => luca.start('holdem')), isNull);
      await r.wait(8000, 100);
      expect(find.byType(PokerScreen), findsOneWidget);
      await r.run(luca.endGame);
      await r.wait(5000, 100);
      // Sam's phone is locked for a few minutes.
      await r.run(() => r.srv.player('sam').call('/v1/hello', {'id': 'phone', 'name': 'sam', 'away': true}));
      r.srv.cut.add('sam');
      await r.wait(11 * 60000, 1000);
      while (t.takeException() != null) {}
      expect(await r.run(() => luca.start(next)), isNull);
      await r.wait(5000, 100);
      r.srv.cut.clear();
      final seats = '${luca.match!['seats']}';
      String? first;
      for (var i = 0; i < 100; i++) {
        await r.wait(200);
        if (i == 30) first = texts();
      }
      while (t.takeException() != null) {}
      final text = texts(), dead = on(key('fold')) || says('Fold');
      if (dead) {
        await t.tap(on(key('fold')) ? key('fold') : find.text('Fold').hitTestable().first);
        await r.wait(40000, 200);
      }
      while (t.takeException() != null) {}
      final after = texts();
      debugPrint(
        '$next: seats $seats, sam seat ${sam.seat} watching ${sam.watching};\n$first\n$text\n$after',
      );
      await r.close();
      while (t.takeException() != null) {}
      expect(dead, isFalse, reason: 'a hand to play in a game sam is not in; after Fold: $after');
    });
  }

  for (final game in [
    'farkle',
    'crazy8',
    'hearts',
    'gofish',
    'bs',
    'liars',
    'gops',
    'mahjong',
    'blackjack',
    'spades',
    'tourney',
    'bank',
    'connect4',
    'holdem',
  ]) {
    testWidgets('$game: phone away, the others end it and start another: nothing to play', (t) async {
      final r = Rig(t);
      final two = game == 'connect4' || game == 'gops' || game == 'holdem2';
      await r.party(['luca', 'sam', if (!two) 'ana'], bots: two ? 0 : 1);
      final luca = r.parties['luca']!, sam = r.parties['sam']!;
      final e = await r.run(() => luca.start(game));
      if (e != null) {
        debugPrint('$game: $e');
        await r.close();
        return;
      }
      await r.wait(8000, 100);
      final before = texts();
      await r.run(() => r.srv.player('sam').call('/v1/hello', {'id': 'phone', 'name': 'sam', 'away': true}));
      r.srv.cut.add('sam');
      await r.wait(11 * 60000, 2000);
      await r.run(luca.endGame);
      await r.wait(2000);
      if (two) {
        await r.run(
          () => luca.setBots([const PartyBot(name: 'Bot0', look: Look.cap, difficulty: Difficulty.easy)]),
        );
      }
      final e2 = await r.run(() => luca.start(game == 'farkle' ? 'crazy8' : 'farkle'));
      await r.wait(5000, 100);
      r.srv.cut.clear();
      await r.wait(30000, 200);
      final crash = t.takeException();
      while (t.takeException() != null) {}
      debugPrint(
        '=== $game: $e2 seat ${sam.seat} watching ${sam.watching} crash $crash\nBEFORE $before\nAFTER ${texts()}\nBUTTONS ${r.buttons}',
      );
      final gone = on(key('gone leave')) || says('Back to party');
      final text = texts(), buttons = '${r.buttons}';
      await r.close();
      while (t.takeException() != null) {}
      expect(gone, isTrue, reason: 'in no game, yet: $text $buttons');
    });
  }

  testWidgets('party: a slow answer never puts the party back to before a friend came in', (t) async {
    final r = Rig(t);
    await r.party(['sam']);
    final sam = r.parties['sam']!, luca = r.person('luca');
    unawaited(r.nav.push(placeRoute(Place.party, (_) => const PartyScreen())));
    await r.wait(1000);
    r.srv.slowAnswers['sam'] = const Duration(seconds: 3);
    await t.ensureVisible(find.byKey(const Key('add bot')));
    await r.wait(300);
    await t.tap(key('add bot'));
    await r.wait(1000);
    expect(await r.run(() => luca.join(sam.code!)), isNull);
    await r.wait(500);
    final before = on(find.byKey(const Key('member luca')));
    r.srv.slowAnswers.clear();
    var gone = 0;
    for (var i = 0; i < 240; i++) {
      await r.wait(500, 100);
      if (sam.members.length < 2) gone += 500;
    }
    debugPrint('gone for $gone ms');
    await r.close();
    expect((before, gone), (true, 0));
  });

  for (final game in [
    'holdem',
    'farkle',
    'crazy8',
    'hearts',
    'gofish',
    'bs',
    'liars',
    'gops',
    'blackjack',
    'bank',
    'connect4',
    'tourney',
  ]) {
    testWidgets('$game: moves refused, lost, cut off or hanging: your own taps play on after', (t) async {
      final rng = Random(4);
      final r = Rig(t, seed: 3);
      final two = game == 'connect4';
      await r.party(['luca', 'sam'], bots: two || game == 'bs' ? 0 : 1);
      final sam = r.parties['sam']!, luca = r.parties['luca']!;
      String? e = await r.run<String?>(() => luca.start(game));
      if (e != null) {
        await r.run(
          () => luca.setBots([
            for (var i = 0; i < 2; i++) PartyBot(name: 'Bot$i', look: Look.cap, difficulty: Difficulty.easy),
          ]),
        );
        e = await r.run<String?>(() => luca.start(game));
      }
      expect(e, isNull);
      await r.wait(3000, 100);
      final route = ModalRoute.of(t.element(find.byType(GameLayout).first))!;
      int moves() => r.srv.calls.where((c) => c.uid == 'sam' && c.path.endsWith('/move')).length;
      final crashes = <String>[];
      Future<void> tap() async {
        for (var c = t.takeException(); c != null; c = t.takeException()) {
          crashes.add('$c');
        }
        if (!route.isCurrent && route.isActive) r.nav.popUntil((x) => x == route);
        await r.wait(100);
        for (final k in ['still here', 'intro ok']) {
          if (on(key(k))) {
            await t.tap(key(k));
            return r.wait(500);
          }
        }
        final all = [
          for (final f in [find.byType(ToonButton), find.byType(GestureDetector), find.byType(InkWell)])
            for (final e in f.hitTestable().evaluate())
              if (!RegExp(
                'eave|ack|guide|chart|sound|report|store|home',
              ).hasMatch('${e.widget.key} ${e.widget is ToonButton ? (e.widget as ToonButton).tooltip : ''}'))
                e,
        ];
        if (all.isEmpty) return;
        final box = all[rng.nextInt(all.length)].renderObject! as RenderBox;
        final at = box.localToGlobal(box.size.center(Offset.zero));
        if (rng.nextInt(3) == 0) {
          await t.flingFrom(at, const Offset(0, -200), 1500);
        } else {
          await t.tapAt(at);
        }
      }

      bool on_() => sam.playing && route.isActive;
      // A move of sam's by his own taps, in at most [s] seconds.
      Future<bool> play([int s = 150]) async {
        final n = moves();
        for (var i = 0; i < s * 4 && on_() && moves() == n; i++) {
          await tap();
          await r.wait(150, 50);
        }
        return moves() > n;
      }

      final said = <String>[];
      for (final fault in ['none', 'refuse', 'lose', 'cut', 'hang']) {
        if (!on_()) break;
        if (fault == 'refuse') r.srv.refuse['sam'] = 'move';
        if (fault == 'hang') r.srv.slowAnswers['sam'] = const Duration(seconds: 20);
        final n = moves();
        if (fault == 'lose') r.srv.loseAnswers = 2;
        // (On sam's turn: the line goes just as he taps.)
        if (fault == 'cut') {
          await r.until(() => !on_() || sam.match!['turn'] == sam.seat, 60000, 100);
          r.srv.cut.add('sam');
        }
        final did = await play(fault == 'cut' ? 7 : 150);
        await r.wait(fault == 'cut' ? 100 : 7000, 100);
        r.srv
          ..cut.clear()
          ..slowAnswers.clear()
          ..refuse.clear()
          ..loseAnswers = 0;
        await r.wait(3000, 100);
        final again = await play();
        said.add('$fault: $did/$again (${moves() - n})${on_() ? '' : ' over'}');
        if (on_() && !again) {
          fail('$game after $fault, no move in 150 s: ${texts()} ${r.buttons} $said');
        }
      }
      debugPrint('=== $game $said');
      await r.close();
      while (t.takeException() != null) {}
      expect(crashes, isEmpty);
    });
  }

  for (final how in ['good', 'lost', 'cut', 'slow']) {
    for (final kind in ['cash', 'bj']) {
      testWidgets('$kind: to a party game from the table and back, line $how', (t) async {
        final r = Rig(t);
        await r.alone('sam');
        final sam = r.parties['sam']!, luca = r.person('luca');
        await r.push(kind == 'cash' ? const CashLobbyScreen() : const BjLobby());
        await r.wait(1500);
        kind == 'cash' ? await r.sitCash('kitchen') : await r.sitBj(10);
        await r.wait(3000);
        // (Into the party by his other device, say.)
        expect(await r.run(luca.create), isNull);
        expect(await r.run(() => sam.join(luca.code!)), isNull);
        expect(await r.run(() => luca.start('farkle')), isNull);
        await r.wait(1500);
        expect(on(key('party call')), isTrue, reason: texts());
        if (how == 'lost') r.srv.loseAnswers = 2;
        if (how == 'cut') r.srv.cut.add('sam');
        if (how == 'slow') r.srv.slowAnswers['sam'] = const Duration(seconds: 15);
        await t.tap(key('call join'));
        var ms = 0;
        while (!says('To 10,000') && ms < 60000) {
          await r.wait(200);
          ms += 200;
          if (ms == 6000) r.srv.cut.clear();
        }
        final there = texts();
        r.srv
          ..cut.clear()
          ..slowAnswers.clear()
          ..loseAnswers = 0;
        await r.wait(5000, 100);
        final table = kind == 'cash' ? 'cash/kitchen' : 'bj/corner';
        await r.run(luca.endGame);
        await r.wait(3000, 100);
        r.nav.popUntil((x) => x.isFirst);
        await r.wait(70000, 200);
        final still = r.seatAt(table, 'sam');
        final shown = r.accounts['sam']!.balance, real = r.wallet('sam');
        // And back.
        await r.run(sam.leave);
        await r.push(kind == 'cash' ? const CashLobbyScreen() : const BjLobby());
        await r.wait(1500);
        kind == 'cash' ? await r.sitCash('kitchen') : await r.sitBj(10);
        await r.wait(12000, 200);
        final back = r.seatAt(table, 'sam');
        debugPrint(
          '=== $kind $how: Farkle after $ms ms; seat left behind $still; $shown/$real; back ${back != null} ${texts()}',
        );
        expect(t.takeException(), isNull);
        await r.close();
        expect(ms, lessThan(5000), reason: 'after Join: $there');
        expect(still, isNull);
        expect(shown, real);
        expect(back, isNotNull);
      });
    }
  }

  for (final kind in ['cash', 'bj']) {
    testWidgets('$kind: at the table on a device just removed from its player: told so, and out', (t) async {
      usePhone(t, phones['pixel9pro']!);
      final srv = socialServer(seed: 4);
      final phone = Phone(srv, uid: 'luca', account: Account()..name = 'Luca');
      final tablet = Phone(srv, uid: 'luca', account: Account()..name = 'Luca', label: 'Tablet');
      phone.account.bonus('test', 4000);
      Future<void> wait(int ms) async {
        for (var i = 0; i < ms; i += 50) {
          unawaited(srv.publish());
          await t.pump(const Duration(milliseconds: 50));
        }
      }

      for (final p in [phone, tablet]) {
        p.social.start();
        unawaited(p.social.hello(force: true));
        await wait(1000);
      }
      await t.pumpWidget(
        DuelApp(
          account: tablet.account,
          setup: PlaySetup(party: tablet.party),
          party: tablet.party,
        ),
      );
      await wait(2000);
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      if (kind == 'cash') {
        final s = CashService(tablet.party);
        Object? d;
        unawaited(s.sit(CashStake.kitchen, 600).then((v) => d = v));
        await wait(1000);
        expect(d, isNotNull);
      } else {
        unawaited(BjService(tablet.party).sit('corner').then((_) {}));
        await wait(1000);
      }
      await wait(3000);
      final sat = on(find.byType(CashScreen)) || on(find.byType(BjScreen));
      String? said;
      unawaited(phone.social.removeDevice(tablet.ids.installId).then((v) => said = '$v'));
      await wait(1000);
      unawaited(tablet.social.hello(force: true));
      await wait(20000);
      debugPrint(
        '=== $kind sat $sat removed $said; uid ${tablet.party.uid}; top ${texts()}; can pop ${nav.canPop()}',
      );
      await t.tap(find.text('OK').hitTestable());
      await wait(30000);
      for (var i = 0; i < 3 && on(key('call')); i++) {
        await t.tap(key('call'));
        await wait(40000);
        debugPrint('after Call: ${texts()}');
      }
      final text = texts();
      debugPrint('after OK: $text; ${t.takeException()}');
      final wallet = srv.store.docs['wallets/luca']?['balance'];
      debugPrint('wallet $wallet phone ${phone.account.balance} tablet ${tablet.account.balance}');
      await t.pumpWidget(const SizedBox());
      for (final p in [phone, tablet]) {
        p.dispose();
      }
      await t.pump(const Duration(seconds: 6));
      expect(sat, isTrue);
      expect(
        text.contains('Out of chips') || text.contains('given up while you were away'),
        isFalse,
        reason: text,
      );
    });
  }

  for (final why in ['full', 'over', 'cut']) {
    testWidgets('invite: leave and join, but that party is $why: still in your own', (t) async {
      final r = Rig(t);
      await r.party(['luca', 'sam']);
      final sam = r.parties['sam']!, mine = sam.partyId;
      final zed = r.person('zed');
      expect(await r.run(zed.create), isNull);
      final code = zed.code!;
      for (var i = 0; i < 5; i++) {
        final p = r.person('p$i');
        expect(await r.run(() => p.join(code)), isNull);
      }
      if (why == 'over') await r.run(zed.endParty);
      if (why == 'cut') await r.run(r.parties['p0']!.leave);
      await r.run(() => r.parties['luca']!.start('farkle', stake: 50));
      await r.wait(4000);
      unawaited(openInvite(t.element(find.byType(Scaffold).first), sam, {'code': code}));
      await r.wait(1500);
      await t.tap(key('leave and join'));
      if (why == 'cut') {
        // The line goes right after the party has been left.
        await r.until(() => r.srv.calls.last.path.endsWith('/leave'), 2000, 50);
        r.srv.cut.add('sam');
      }
      await r.wait(3000);
      final said = texts();
      r.srv.cut.clear();
      await r.wait(30000, 200);
      final now = sam.partyId, zeds = zed.partyId;
      debugPrint('=== $why: was $mine now $now; $said');
      await r.close();
      expect(now, why == 'cut' ? anyOf(mine, zeds) : mine);
    });
  }
}
