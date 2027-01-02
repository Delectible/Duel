import 'dart:async';
import 'dart:io';

import 'package:duel/core/session/away.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:duel/core/online/bj_service.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/features/friends/invites.dart';
import 'package:duel/games/poker/ui/tourney_party.dart';
import 'evening_test.dart' show Eve, say;

/// What the screens say is true: after sitting out, being stood up, knocked
/// out, away, or a game that was ended.
///
/// As [Eve], with a player who closes what opens and uses the buttons.
class E9 extends Eve {
  E9(super.t, {super.seed, super.screen});
  bool on(String k) => find.byKey(Key(k)).hitTestable().evaluate().isNotEmpty;
  bool enabled(String k) => live.any((b) => b.startsWith('[$k]'));
  int _n = 0;

  /// Runs as time passes (someone at the same casino table).
  void Function()? also;
  @override
  Future<void> wait([int total = 300, int step = 100]) async {
    for (var i = 0; i < total; i += 100) {
      also?.call();
      // "Are you still here?" is one per app: the others have their own.
      for (final p in parties.values) {
        if (!identical(p, me)) IdleWatch.expect(p, false);
      }
      await super.wait(total - i < 100 ? total - i : 100, step);
    }
  }

  var shove = false;

  @override
  Map<String, Object?>? moveFor(PartyService p) {
    final m = p.match;
    if (m?['game'] != 'tourney' || m!['status'] != 'live') return super.moveFor(p);
    final tt = tourneyOf(m);
    final who = tt?.byId(p.uid!);
    if (tt == null || who == null || !who.live) return null;
    final table = tt.tables[who.table];
    final h = table.hand;
    if (h == null || h.over || table.turn != who.seat) return null;
    return {
      'k': 'act', 'table': who.table, 'no': h.no,
      'kind': rng.nextInt(4) == 0 ? 'fold' : 'call', 'amount': 0, //
    };
  }

  @override
  Future<void> poke() async {
    if (sheet ||
        t.state<NavigatorState>(find.byType(Navigator).first).canPop() && has('tap a line to pin it')) {
      await t.binding.handlePopRoute();
      return;
    }
    final game = me.match?['game'];
    if (game == 'tourney' || game == 'holdem') {
      for (final k in [
        'intro ok',
        if (shove) ...['confirm raise', 'quick All-in', 'raise'],
        'call', 'next hand', 'hurry', 'fold', //
      ]) {
        if (enabled(k)) return t.tap(find.byKey(Key(k)).hitTestable().first);
      }
      return;
    }
    if (game == 'mahjong') {
      for (final k in [
        'intro ok',
        'mahjong',
        'next hand',
        'hurry',
        'let go',
        'courtesy 0',
        'pass',
        'discard',
      ]) {
        if (enabled(k)) return t.tap(find.byKey(Key(k)).hitTestable().first);
      }
      final tiles = find
          .byWidgetPredicate((w) => '${w.key}'.startsWith("[<'rack ") || '${w.key}'.startsWith("[<'tile "))
          .hitTestable();
      final n = tiles.evaluate().length;
      if (n > 0) await t.tap(tiles.at(_n++ % n), warnIfMissed: false);
      return;
    }
    await super.poke();
  }
}

extension on E9 {
  Map<String, Object?> bj(String id) => srv.store.docs['bj/$id']!;

  /// Sam alone at a shared blackjack table, by taps from home.
  Future<String> sitBj({int min = 50, int pips = 5100}) async {
    person('sam').account.bonus('test', pips - 100);
    await app('sam');
    await wait(2000);
    await tap('bar bots');
    await pick('Blackjack Tables');
    await tap('sit $min', after: 4000);
    return srv.store.docs.keys
        .firstWhere((k) => k.startsWith('bj/') && '${srv.store.docs[k]}'.contains('id: sam'))
        .substring(3);
  }

  /// Kit at the same table: bets the least and stands.
  Future<void> kitAt(String id, {int min = 50}) async {
    person('kit').account.bonus('test', 5000);
    final kit = BjService(parties['kit']!);
    await run(kit.party.signedIn);
    await run(() => kit.sit(id));
    var at = 0;
    Future<void> go() async {
      if (ms < at) return;
      at = ms + 2500;
      try {
        await kit.tick(id);
        final x = bj(id);
        final i = (x['seats']! as List).indexWhere((s) => s is Map && s['id'] == 'kit');
        if (x['phase'] == 'betting' && (x['wants'] as Map?)?.containsKey('$i') != true) {
          await kit.bet(id, min);
        }
        if (x['phase'] == 'insurance') await kit.insure(id, false);
        if (x['phase'] == 'playing' && x['turn'] == i) await kit.move(id, x['version']! as int, 'stand');
      } on Object catch (_) {}
    }

    also = () => unawaited(go());
  }

  ({int played, int won, int lost, int tied, int net}) get record {
    final s = me.account.stats('blackjack');
    return (played: s.played, won: s.won, lost: s.lost, tied: s.tied, net: s.net);
  }
}

void main() {
  tearDown(() => Away.set(false));

  testWidgets('blackjack table: a round you sat out is not one you played', (t) async {
    final e = E9(t);
    final id = await e.sitBj();
    await e.kitAt(id);
    final no = e.bj(id)['no']! as int;
    // No bet: the round goes round without you.
    for (var i = 0; i < 90 && !e.has('Round over'); i++) {
      await e.wait(1000);
    }
    e.look('sat out');
    final rec = e.record, now = e.bj(id)['no']! as int;
    await e.close();
    expect(now, greaterThan(no));
    expect(rec, (played: 0, won: 0, lost: 0, tied: 0, net: 0));
  });

  testWidgets('blackjack table: stood up for sitting out, the bot in your seat plays for itself', (t) async {
    final e = E9(t, seed: int.parse(Platform.environment['SEED'] ?? '6'));
    final id = await e.sitBj();
    await e.kitAt(id);
    final seat = (e.bj(id)['seats']! as List).indexWhere((s) => s is Map && s['id'] == 'sam');
    for (var i = 0; i < 400 && !e.on('sit again'); i++) {
      await e.wait(1000);
    }
    e.look('stood up');
    // Until someone else has the chair.
    bool taken() => (e.bj(id)['seats']! as List)[seat] != null;
    for (var i = 0; i < 600 && !taken(); i++) {
      await e.wait(1000);
    }
    say('in your chair: ${(e.bj(id)['seats']! as List)[seat]}');
    final before = e.record, pips = e.me.account.balance;
    say('before $before');
    await e.wait(60000);
    e.look('two minutes on');
    final after = e.record;
    say('after $after');
    expect(e.me.account.balance, pips);
    await e.close();
    expect((after.won, after.lost, after.net), (before.won, before.lost, before.net));
  });

  testWidgets('blackjack table: stood up already, an invite does not talk of your bet', (t) async {
    final e = E9(t);
    e.person('luca');
    await e.kitAt(await e.sitBj());
    for (var i = 0; i < 400 && !e.on('sit again'); i++) {
      await e.wait(1000);
    }
    expect(await e.run(e.parties['luca']!.create), isNull);
    // (Until a bot has taken the seat and is playing a round.)
    var lie = false;
    for (var i = 0; i < 6 && !lie; i++) {
      await e.wait(7000);
      unawaited(openInvite(t.element(find.byType(Scaffold).first), e.me, {'code': e.parties['luca']!.code!}));
      await e.wait(1500);
      e.look('invited');
      lie = e.has('The dealer stands for you this round');
      if (!lie && e.on('stay')) await e.tap('stay');
    }
    await e.close();
    expect(lie, isFalse);
  });

  testWidgets('blackjack table: leaving in a round you sat out, nothing of yours is on the table', (t) async {
    final e = E9(t);
    final id = await e.sitBj();
    await e.kitAt(id);
    for (var i = 0; i < 90 && !e.has('Dealing'); i++) {
      await e.wait(1000);
    }
    await e.wait(1000);
    e.look('a round without you');
    await e.tap('Leave game');
    e.look('leave?');
    final lie = e.has('your 0 pips stays in');
    await e.close();
    expect(lie, isFalse);
  });

  testWidgets('blackjack table: the pips at the top wait for the dealer to play', (t) async {
    final e = E9(t);
    final id = await e.sitBj();
    await e.kitAt(id);
    int shown() => int.parse(
      e.texts.firstWhere((s) => RegExp(r'^[\d,]+ pips$').hasMatch(s)).replaceAll(RegExp('[^0-9]'), ''),
    );
    String? early;
    var bet = 0;
    for (var i = 0; i < 400 && early == null; i++) {
      if (e.on('deal') && e.enabled('deal')) {
        await e.tap('deal', after: 3000);
        bet = shown();
      } else if (e.enabled('no insurance')) {
        await e.tap('no insurance');
      } else if (e.enabled('stand')) {
        await e.tap('stand', after: 300);
      }
      await e.wait(300);
      if (bet > 0 && e.has(RegExp('turns over the hole card|drawing to 17')) && shown() > bet) {
        early = 'bet made: $bet, now ${shown()}: ${e.texts.take(5).join(' | ')}';
      }
    }
    say('$early');
    await e.close();
    expect(early, isNull);
  });

  testWidgets('blackjack table: a Double that is lit can be paid for', (t) async {
    final e = E9(t);
    final id = await e.sitBj(pips: 600);
    await e.kitAt(id);
    await e.tap('chip 250');
    await e.tap('deal');
    for (var i = 0; i < 60 && !e.enabled('insure'); i++) {
      await e.wait(300);
    }
    await e.tap('insure', after: 300);
    for (var i = 0; i < 60 && !e.enabled('hit'); i++) {
      await e.wait(300);
    }
    e.look('insured');
    final lit = e.enabled('double');
    String? said;
    if (lit) {
      await e.tap('double', after: 200);
      for (var i = 0; i < 20; i++) {
        await e.wait(200);
        final c = find.textContaining("You can't do that").evaluate();
        if (c.isNotEmpty) said = "You can't do that now";
      }
      e.look('doubled');
    }
    final doubled = '${e.bj(id)['moves']}'.contains('double');
    await e.close();
    expect((said, lit), (null, doubled));
  });

  testWidgets("hold'em: what a bot did for you while you were away is told as it was", (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('holdem', stake: 10));
    // Every move of Sam's seat so far, as the referee has it.
    List<String> mine() {
      final s = (e.srv.store.docs['secrets/${e.doc!['id']}']!['state']! as Map).cast<String, Object?>();
      final hands = (s['hands']! as List).cast<List<Object?>>();
      return [
        for (final (h, all) in hands.indexed)
          for (var k = 0; k < all.length; k++)
            if (const ref.PokerGame().turn({
                  ...s,
                  'hands': [...hands.take(h), all.sublist(0, k)],
                }) ==
                e.me.seat)
              const ['fold', 'check', 'call', 'raise'][(all[k]! as List).first as int],
      ];
    }

    for (var i = 0; i < 1000 && !e.has('still here'); i++) {
      await e.wait(100);
    }
    final before = mine().length;
    await e.wait(12000);
    final kinds = mine().sublist(before);
    await e.tap("I'm here", after: 1500);
    final told = e.texts.firstWhere((s) => s.contains('for you'), orElse: () => '');
    say('did $kinds\ntold "$told"');
    await e.close();
    final checks = RegExp(r'checked for you (\d+) times').firstMatch(told)?.group(1);
    expect(checks, '${kinds.where((k) => k == 'check').length}');
  });

  for (final how in ['watching', 'playing', 'board']) {
    testWidgets('tournament ended by the host, $how', (t) async {
      final e = E9(t);
      for (final w in ['luca', 'kit', 'sam']) {
        e.person(w);
      }
      await e.app('sam');
      final luca = e.parties['luca']!;
      await e.run(luca.create);
      await e.run(() => e.parties['kit']!.join(luca.code!));
      if (how != 'watching') await e.run(() => e.me.join(luca.code!));
      await e.run(() => luca.start('tourney', options: {'field': 12}));
      await e.wait(6000);
      if (how == 'watching') {
        await e.run(() => e.me.join(luca.code!));
        await e.wait(2000);
        await e.tap('Watch');
      } else {
        await e.tap('intro ok', must: false);
        await e.wait(4000);
        if (how == 'board') await e.tap('live board');
      }
      await e.wait(4000);
      e.look('before');
      say('end ${await e.run(luca.endGame)}');
      await e.wait(5000);
      e.look('5 s after the end');
      await e.wait(30000);
      e.look('35 s after');
      final lie = e.has(RegExp(r'^LIVE$|up in|/ \d+ in |Your turn!'));
      await t.binding.handlePopRoute();
      await e.wait(2000);
      e.look('back');
      await e.close();
      expect(lie, isFalse, reason: 'over for 35 s, and the board still says it is on');
    });
  }

  testWidgets('tournament stopped in its first hand, all level: nobody is the champion', (t) async {
    final e = E9(t);
    await e.party(['luca', 'kit', 'sam']);
    await e.run(() => e.parties['luca']!.start('tourney', options: {'field': 12}));
    await e.wait(8000);
    await e.run(e.parties['luca']!.endGame);
    await e.wait(5000);
    e.look('stopped');
    final lie = e.has('Champion!');
    await e.close();
    expect(lie, isFalse);
  });

  for (final g in ['holdem', 'liars']) {
    testWidgets('out of the game, then back to the party: $g', (t) async {
      final e = E9(t, seed: 6);
      await e.party(['luca', 'sam', 'kit', 'max']);
      await e.run(() => e.parties['luca']!.start(g, stake: 10));
      await e.wait(4000);
      if (e.on('intro ok')) await e.tap('intro ok');
      bool out() => switch (g) {
        'holdem' => e.texts.join(" | ").contains('Out in'),
        'blitz' =>
          e.texts.join(" | ").contains('You’re out') ||
              e.texts.join(" | ").contains("You're out") ||
              RegExp(r'You \| [^|]*Out \(').hasMatch(e.texts.join(" | ")),
        _ => e.texts.join(" | ").contains("You're out of dice"),
      };
      for (var i = 0; i < 400 && e.parties['sam']!.playing && !out(); i++) {
        if (g == 'holdem' && e.on('raise')) {
          await e.tap('raise', after: 400);
          if (e.on('quick All-in')) await e.tap('quick All-in', after: 400);
          if (e.on('confirm raise')) await e.tap('confirm raise', after: 400);
        } else {
          await e.poke();
        }
        await e.wait(1000);
      }
      e.look('out?');
      final me = e.accounts['sam']!;
      (int, int, int) rec() => (me.stats(g).played, me.stats(g).lost, me.stats(g).net);
      await e.wait(4000);
      say('RECORD out ${rec()}');
      if (!out()) {
        say('NEVER OUT');
        await e.close();
        return;
      }
      if (e.on('over leave')) {
        await e.tap('over leave');
      } else {
        await t.binding.handlePopRoute();
        await e.wait(1500);
        e.look('back');
        if (e.on('leave')) await e.tap('leave');
      }
      await e.wait(2500);
      e.look('back at the party');
      final said = e.texts.join(" | ");
      await t.binding.handlePopRoute();
      await e.wait(1500);
      e.look('home');
      final home = e.texts.join(" | ");
      final on = e.on('home watch');
      if (on) {
        await e.tap('home watch');
        await e.wait(3000);
        e.look('rejoin?');
        if (e.on('yes')) await e.tap('yes');
        await e.wait(3000);
        e.look('rejoined');
        say('RECORD rejoined ${rec()}');
        for (var i = 0; i < 300 && e.parties['sam']!.playing; i++) {
          await e.wait(1000);
        }
        await e.wait(20000);
        e.look('over');
        say('RECORD over ${rec()}');
      }
      final played = rec();
      say('FAULTS ${e.faults}');
      await e.close();
      expect(on, isTrue);
      expect([
        if (played != (1, 1, -10)) 'one game lost counts as $played',
        for (final x in [said, home])
          if (x.toLowerCase().contains('your seat is waiting')) 'out, but told: your seat is waiting',
      ], isEmpty);
    });
  }
}
