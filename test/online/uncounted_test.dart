import 'dart:async';

import 'package:duel/core/account/profile_merge.dart';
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

  testWidgets('H crazy8: app closed mid-game, opened when the party is on its next game: one loss', (
    t,
  ) async {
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
    unawaited(e.parties['luca']!.start('gofish'));
    await e.wait0(5000);
    expect(e.parties['luca']!.match!['game'], 'gofish', reason: 'setup');
    e.parties['sam'] = PartyService(e.srv.player('sam'), account: a, clock: e.clock);
    await e.app('sam');
    await e.wait(15000);
    e.look('opened again');
    final r = e.rec('crazy8');
    say('REC $r ${a.balance}');
    await e.close();
    expect(m['status'], 'over', reason: 'setup');
    expect(r, (1, 0, 1, -10));
  });

  testWidgets('L crazy8: the missed match has expired: asked about once', (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
    await e.wait(6000);
    await t.pumpWidget(const SizedBox());
    e.me.dispose();
    final a = e.accounts['sam']!;
    final id = e.parties['luca']!.match!['id'];
    e.parties.remove('sam');
    unawaited(e.parties['luca']!.endGame());
    await e.wait0(3000);
    unawaited(e.parties['luca']!.start('gofish'));
    await e.wait0(5000);
    expect(e.parties['luca']!.match!['game'], 'gofish', reason: 'setup');
    e.srv.store.docs.remove('matches/$id');
    e.srv.calls.clear();
    e.parties['sam'] = PartyService(e.srv.player('sam'), account: a, clock: e.clock);
    await e.app('sam');
    await e.wait(60000);
    final asked = e.srv.calls.where((c) => c.path.contains('/$id/')).length;
    expect(a.deviceNote('uncounted') ?? '', isNot(contains('$id')));
    await e.close();
    expect(asked, 1);
  });

  testWidgets('F tournament left, then the party left before it ends: one game', (t) async {
    final e = E9(t);
    await e.party(['luca', 'sam']);
    await e.run(() => e.parties['luca']!.start('tourney', options: {'field': 12}));
    await e.wait(12000);
    await t.binding.handlePopRoute();
    await e.wait(1500);
    await e.tap(e.on('yes') ? 'yes' : 'leave');
    await e.wait(1500);
    final id = e.me.match!['id'];
    expect(await e.run(e.me.leave), isNull);
    await e.wait(5000);
    e.look('party left');
    // The app's closed, the host ends it; opened again another day.
    final a = e.accounts['sam']!;
    await t.pumpWidget(const SizedBox());
    e.me.dispose();
    e.parties.remove('sam');
    unawaited(e.parties['luca']!.endGame());
    await e.wait0(5000);
    expect(e.srv.store.docs['matches/$id']!['status'], 'over', reason: 'setup');
    e.parties['sam'] = PartyService(e.srv.player('sam'), account: a, clock: e.clock);
    await e.app('sam');
    await e.run(e.me.signedIn);
    await e.wait(5000);
    final r = e.rec('tourney');
    await e.close();
    expect(r.$1, 1);
  });

  testWidgets('G crazy8: left on another device, this one goes back to the party, host ends it: a loss', (
    t,
  ) async {
    final e = E9(t);
    e.person('sam', as: 'sam2');
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
    await e.wait(4000);
    final other = PartyService(e.srv.player('sam'), account: e.accounts['sam2']!, clock: e.clock);
    e.parties['sam2'] = other;
    await e.run(() => other.join(e.parties['luca']!.code!));
    await e.wait(1000);
    expect(await e.run(other.forfeit), isNull);
    await e.wait(2000);
    await e.tap('left back to party');
    await e.wait(1000);
    await e.run(e.parties['luca']!.endGame);
    await e.wait(5000);
    e.look('ended');
    final s = e.accounts['sam']!.stats('crazy8');
    final r = (s.played, s.won, s.tied, s.lost, s.net), bal = e.accounts['sam']!.balance;
    say('REC $r $bal');
    await e.close();
    expect((r, bal), ((1, 0, 0, 1, -10), 90));
  });

  testWidgets('J crazy8: begun here, finished on your other device, profile synced, opened here: one loss', (
    t,
  ) async {
    final e = E9(t);
    await e.party(['luca', 'sam', 'kit']);
    await e.run(() => e.parties['luca']!.start('crazy8', stake: 10));
    await e.wait(6000);
    e.person('sam', as: 'sam2');
    final a2 = e.accounts['sam2']!;
    final other = PartyService(e.srv.player('sam'), account: a2, clock: e.clock);
    e.parties['sam2'] = other;
    await e.run(() => other.join(e.parties['luca']!.code!));
    await e.wait(1000);
    other.ticket(a2, other.match!); // its table opens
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
    await e.wait0(2000);
    other.ticket(a2, other.match!).settle(other.outcomeOf(other.match!)); // as its table does
    say('OTHER ${a2.stats('crazy8').played}');
    expect(a2.stats('crazy8').played, 1, reason: 'setup');
    a.applyProfile(ProfileMerge.merge(a.profile(), a2.profile()));
    expect(a.stats('crazy8').played, 1, reason: 'setup');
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
  Future<void> wait0(int n) async {
    for (var i = 0; i < n; i += 1000) {
      await tick();
    }
  }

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
