import 'dart:async';

import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/features/tabletop/scorer/scorer_controller.dart';
import 'package:duel_engine/scoreboard/scoreboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:duel/features/party/party_call.dart';

import 'evening_test.dart' show say;
import 'honest_test.dart' show E9;
import 'rig.dart';

const lostSeed = int.fromEnvironment('SEED', defaultValue: 3);

void main() {
  tearDown(() => Away.set(false));

  for (final how in ['plain', 'restart', 'offline']) {
    testWidgets('liars: knocked out, left, watched again ($how): one loss', (t) async {
      final e = E9(t, seed: 6);
      await e.party(['luca', 'sam', 'kit', 'max']);
      await e.run(() => e.parties['luca']!.start('liars', stake: 10));
      await e.wait(4000);
      if (e.on('intro ok')) await e.tap('intro ok');
      bool out() => e.texts.join(' | ').contains("You're out of dice");
      for (var i = 0; i < 400 && e.me.playing && !out(); i++) {
        await e.poke();
        await e.wait(1000);
      }
      expect(out() && e.me.playing, isTrue, reason: 'setup');
      await e.wait(4000);
      final a = e.accounts['sam']!;
      (int, int, int) rec() => (a.stats('liars').played, a.stats('liars').lost, a.stats('liars').net);
      if (how == 'offline') {
        e.srv.cut.add('sam');
        e.idle.addAll(['luca', 'kit', 'max']);
      }
      if (e.on('over leave')) {
        await e.tap('over leave');
      } else {
        await t.binding.handlePopRoute();
        await e.wait(1500);
        if (e.on('leave')) await e.tap('leave');
      }
      await e.wait(1500);
      say('LEFT ${rec()}');
      if (how == 'restart') {
        await t.pumpWidget(const SizedBox());
        e.me.dispose();
        e.parties['sam'] = PartyService(e.srv.player('sam'), account: a, clock: e.clock);
        await e.app('sam');
        await e.wait(4000);
      } else {
        await t.binding.handlePopRoute();
        await e.wait(1500);
      }
      e.look('home');
      await e.tap(e.on('home watch') ? 'home watch' : 'home rejoin');
      if (e.on('yes')) await e.tap('yes');
      await e.wait(2000);
      e.srv.cut.clear();
      e.idle.clear();
      await e.wait(3000);
      e.look('back');
      say('BACK ${rec()} match ${e.me.match?['status']} inGame ${e.me.inGame}');
      for (var i = 0; i < 400 && e.me.playing; i++) {
        await e.wait(1000);
      }
      // (The table plays what it missed first.)
      for (var i = 0; i < 300 && !e.has('Back to party'); i++) {
        await e.wait(1000);
      }
      e.look('over');
      final r = rec();
      await e.close();
      expect(r, (1, 1, -10));
    });
  }

  // Left, back in, and played to the end.
  for (final how in ['staked', 'free', 'answer lost', 'other device']) {
    testWidgets('crazy8: left and back ($how): one game, the right pips', (t) async {
      final stake = how == 'free' ? 0 : 10;
      final e = E9(t, seed: how == 'answer lost' ? lostSeed : 6);
      if (how == 'other device') e.person('sam', as: 'sam2');
      await e.party(['luca', 'sam', 'kit']);
      await e.run(() => e.parties['luca']!.start('crazy8', stake: stake));
      await e.wait(4000);
      final a = e.accounts['sam']!;
      final before = a.balance;
      (int, int) rec() => (a.stats('crazy8').played, a.stats('crazy8').net);
      await e.tap('Leave game');
      await e.tap('leave');
      await e.wait(1500);
      say('LEFT ${rec()}');
      if (how == 'other device') {
        final other = PartyService(e.srv.player('sam'), account: e.accounts['sam2']!, clock: e.clock);
        e.parties['sam2'] = other;
        await e.run(() => other.join(e.parties['luca']!.code!));
        await e.wait(1000);
        expect(await e.run(other.rejoin), isNull);
      } else {
        await t.binding.handlePopRoute();
        await e.wait(1000);
        await e.tap('home rejoin');
        if (how == 'answer lost') {
          e.idle.addAll(['luca', 'kit']);
          await e.wait(2000);
          e.srv.loseAnswers = 1;
        }
        await e.tap('yes');
        say('LOST ${e.srv.loseAnswers} ${e.srv.calls.last.path} ${e.texts.take(3)}');
        e.idle.clear();
      }
      await e.wait(3000);
      e.look('back');
      if (e.on('home back to game')) await e.tap('home back to game');
      e.look('at the table');
      expect(await e.play(900), isTrue);
      await e.wait(15000);
      e.look('over');
      final res = e.doc!['result']! as Map, seat = e.me.seat;
      final net = (((res['payouts'] as Map?)?['$seat'] as int?) ?? 0) - stake;
      final shown = e.texts.where((s) => RegExp(r'^[+−]\d+ pips$').hasMatch(s)).toList();
      var r = rec();
      // (The first win of the day pays 100 more.)
      if (shown.remove('+100 pips')) r = (r.$1, r.$2 - 100);
      say('RES $res seat $seat rec $r shown $shown balance $before -> ${a.balance}');
      await e.close();
      expect(
        (r, how == 'free' ? '' : shown.join()),
        ((1, net), how == 'free' ? '' : (net > 0 ? '+$net pips' : '−${-net} pips')),
      );
    });
  }

  // The referee has you back, its answer got lost on the way.
  for (final lost in [false, true]) {
    testWidgets('crazy8: back in (answer lost: $lost), then ended by the host: stake back', (t) async {
      final e = E9(t, seed: 3);
      await e.party(['luca', 'sam', 'kit']);
      await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
      e.idle.addAll(['luca', 'kit']);
      await e.wait(4000);
      final a = e.accounts['sam']!;
      await e.tap('Leave game');
      await e.tap('leave');
      await e.wait(1500);
      await t.binding.handlePopRoute();
      await e.wait(1500);
      await e.tap('home rejoin');
      await t.tap(find.byKey(const Key('yes')).hitTestable().first);
      bool heard() => e.srv.calls.any((c) => c.uid == 'sam' && c.path.endsWith('/rejoin'));
      for (var i = 0; i < 100 && !heard(); i++) {
        await e.wait(20, 20);
      }
      // (Another phone's call may be on its way too.)
      if (lost) e.srv.loseAnswers = 9;
      await e.wait(300);
      e.srv.loseAnswers = 0;
      await e.wait(700);
      e.look('just after');
      say('SAM ${e.srv.calls.reversed.take(4).toList()}');
      await e.wait(3000);
      e.look('back');
      if (e.on('home back to game')) await e.tap('home back to game');
      expect((e.srv.loseAnswers, e.me.inGame), (0, true), reason: 'setup');
      await e.run(e.parties['luca']!.endGame);
      await e.wait(5000);
      e.look('ended');
      final st = a.stats('crazy8');
      final r = (st.played, st.lost, st.net, a.balance), lie = e.has('−10 pips');
      await e.close();
      expect((r, lie), ((1, 0, 0, 100), false));
    });
  }

  testWidgets('crazy8: left for another table from home, then back: the record is as it was', (t) async {
    final e = E9(t, seed: 3);
    await e.party(['luca', 'sam', 'kit']);
    final a = e.accounts['sam']!;
    a.stats('crazy8')
      ..played = 5
      ..lost = 5
      ..net = -50;
    await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
    e.idle.addAll(['luca', 'kit']);
    await e.wait(4000);
    await t.binding.handlePopRoute();
    await e.wait(1000);
    if (e.on('no')) await e.tap('no');
    unawaited(takeSeat(t.element(find.byType(Scaffold).first), 'the Kitchen Table'));
    await e.wait(1000);
    await e.tap('leave');
    await e.wait(1500);
    (int, int, int) rec() => (a.stats('crazy8').played, a.stats('crazy8').lost, a.stats('crazy8').net);
    final gone = rec();
    expect(await e.run(e.me.rejoin), isNull);
    await e.wait(1000);
    final back = rec();
    say('GONE $gone BACK $back');
    await e.close();
    expect((gone, back), ((6, 6, -60), (5, 5, -50)));
  });

  testWidgets('liars: left while the table still shows the last call: it counts', (t) async {
    final e = E9(t, seed: lostSeed);
    await e.party(['luca', 'sam']);
    await e.run(() => e.parties['luca']!.start('liars', stake: 10));
    await e.wait(4000);
    if (e.on('intro ok')) await e.tap('intro ok');
    for (var i = 0; i < 4000 && e.me.playing; i++) {
      if (i % 10 == 0) await e.poke();
      await e.wait(100);
    }
    e.look('last call');
    await e.tap('Leave game');
    if (e.on('leave')) await e.tap('leave');
    e.look('left');
    final a = e.accounts['sam']!;
    await e.wait(8000);
    final n = a.stats('liars').played;
    await e.close();
    expect(n, 1);
  });

  testWidgets('score counter: a tap that failed keeps what the others did meanwhile', (t) async {
    final r = Rig(t);
    await r.party(['luca', 'sam']);
    final luca = r.parties['luca']!, sam = r.parties['sam']!;
    expect(await r.run(() => luca.helperCall(kind: 'scorer')), isNull);
    await r.wait(1500);
    final c = ScorerController.shared(account: r.accounts['luca']!, party: luca, seat: true);
    await r.wait(1500);
    final d = ScorerController.shared(account: r.accounts['sam']!, party: sam);
    await r.wait(3000);
    final me = c.me!, other = d.me!;
    // The referee doesn't answer Luca; the live news still comes.
    r.srv.hung.add('luca');
    unawaited(c.score(me, 1));
    await r.wait(500);
    expect(await r.run(() => d.score(other, 7)), isTrue);
    await r.wait(1000);
    expect(c.board.score(other.id), 7);
    unawaited(c.score(me, 5));
    await r.wait(300000, 250);
    final shown = (c.board.score(me.id), c.board.score(other.id));
    final b = ScoreBoard.fromJson(r.srv.store.docs['boards/${luca.partyId}']!['board']! as Map);
    c.dispose();
    d.dispose();
    await r.close();
    expect(shown, (b.score(me.id), b.score(other.id)));
  });
}
