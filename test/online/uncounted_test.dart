import 'dart:async';

import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'evening_test.dart' show say;
import 'honest_test.dart' show E9;

typedef Rec = (int, int, int, int);

extension on E9 {
  Rec rec(String g) {
    final s = accounts['sam']!.stats(g);
    return (s.played, s.won, s.lost, s.net);
  }

  Future<void> finish([int most = 2500]) async {
    await wait(2000);
    final id = me.match!['id'];
    var at = 0;
    also = () {
      if (ms < at) return;
      at = ms + 1000;
      for (final p in parties.values) {
        p.watchdog();
      }
      if (me.match?['game'] == 'tourney') unawaited(parties['luca']!.move(const {'k': 'tick'}));
    };
    for (var i = 0; i < most && srv.store.docs['matches/$id']?['status'] == 'live'; i++) {
      await wait(1000, 100);
    }
    await wait(3000);
    look('finished');
    expect(srv.store.docs['matches/$id']?['status'], 'over', reason: 'setup');
  }
}

void main() {
  tearDown(() => Away.set(false));

  testWidgets('A tournament left, over without you: one game', (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam']);
    await e.run(() => e.parties['luca']!.start('tourney', options: {'field': 12}));
    await e.wait(12000);
    await t.binding.handlePopRoute();
    await e.wait(1500);
    e.look('leaving');
    for (final k in ['yes', 'leave']) {
      if (e.on(k)) await e.tap(k);
    }
    await e.wait(1500);
    e.look('left');
    expect(e.me.leftGame, isTrue, reason: 'setup');
    await e.finish();
    final r = e.rec('tourney');
    say('REC $r ${e.accounts['sam']!.toString()}');
    await e.close();
    expect(r.$1, 1);
  });

  testWidgets('B crazy8: away while it ends, then "I am here": one loss', (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
    await e.finish();
    if (e.on("I'm here") || e.has("I'm here")) await e.tap("I'm here");
    await e.wait(120000);
    e.look('back');
    final r = e.rec('crazy8');
    await e.close();
    expect(r, (1, 0, 1, -10));
  });

  testWidgets('E crazy8: the next game starts while the table catches up: one loss', (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
    await e.finish();
    if (e.on("I'm here") || e.has("I'm here")) await e.tap("I'm here");
    await e.wait(3000);
    e.look('catching up');
    expect(await e.run(() => e.parties['luca']!.start('gofish')), isNull);
    await e.wait(8000);
    e.look('back');
    final r = e.rec('crazy8');
    await e.close();
    expect(r, (1, 0, 1, -10));
  });

  testWidgets('C crazy8: app closed mid-game, opened after the end: one loss', (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
    await e.wait(6000);
    await t.pumpWidget(const SizedBox());
    e.me.dispose();
    final a = e.accounts['sam']!;
    final id = e.parties['luca']!.match!['id'];
    e.parties.remove('sam');
    for (var i = 0; i < 1500 && e.srv.store.docs['matches/$id']!['status'] == 'live'; i++) {
      for (final p in e.parties.values) {
        if (p.deciding) await e.run(() => p.decide('bot'));
      }
      await t.runAsync(() async {});
      e.others2();
      await e.tick();
    }
    final m = e.srv.store.docs['matches/$id']!;
    say('OVER ${m['status']} ${m['result']} left ${m['left']}');
    e.parties['sam'] = PartyService(e.srv.player('sam'), account: a, clock: e.clock);
    await e.app('sam');
    await e.wait(15000);
    e.look('opened again');
    final r = e.rec('crazy8');
    say('REC $r ${a.balance}');
    await e.close();
    expect(m['status'], 'over', reason: 'setup');
    expect(r.$1, 1);
  });

  testWidgets("D hold'em: knocked out and watching, the host ends it", (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('holdem', stake: 10));
    await e.wait(4000);
    e.shove = true;
    for (var i = 0; i < 900 && e.me.playing && !e.on('over leave'); i++) {
      await e.poke();
      await e.wait(700);
    }
    e.look('out');
    expect(e.me.playing, isTrue, reason: 'setup');
    expect(e.rec('holdem'), (1, 0, 1, -10), reason: 'setup: out');
    await e.run(e.parties['luca']!.endGame);
    await e.wait(6000);
    e.look('ended');
    final r = e.rec('holdem'), bal = e.accounts['sam']!.balance;
    final shown = e.texts.toList();
    say('REC $r $bal');
    await e.close();
    expect(r.$4, bal - 100, reason: '$shown');
  });
}

extension on E9 {
  void others2() => others();
  // (`wait` asks for the one on screen; his app is closed.)
  Future<void> tick() async {
    for (var i = 0; i < 10; i++) {
      others();
      ms += 100;
      srv.publish().ignore();
      await t.pump(const Duration(milliseconds: 100));
    }
  }
}
