import 'package:duel_engine/difficulty.dart';
import 'package:duel/core/account/account.dart';
import 'package:flutter_test/flutter_test.dart';

import 'social_fakes.dart';

void main() {
  Future<void> settle([int ms = 60]) async {
    for (var i = 0; i < ms ~/ 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<String> online(Phone phone) async {
    phone.social.start();
    final uid = await phone.party.signedIn();
    await phone.social.hello(force: true);
    await settle();
    return uid;
  }

  test('linking while a pips report is out: the old player\'s balance never shows as yours', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    final uid = await online(a);
    srv.now = srv.now.add(const Duration(seconds: 10));
    final (:code, until: _) = await a.social.linkOut();
    final b = Phone(srv, account: Account()..name = 'Guest');
    final old = await online(b);
    srv.now = srv.now.add(const Duration(seconds: 10));
    // A bot game ends; its report's answer is slow.
    srv.slowAnswers[old] = const Duration(milliseconds: 400);
    b.account.bonus('farkle', 7000);
    await settle(20);
    srv.slowAnswers.remove(old);
    expect(await b.social.linkIn(code), isNull);
    await settle(800);
    expect(b.party.uid, uid);
    final server = (await srv.store.get('wallets/$uid'))!['balance'];
    expect(b.account.balance, server);
  });

  test('linking while a pips report is out: the rest never lands in the other player\'s wallet', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    final uid = await online(a);
    final (:code, until: _) = await a.social.linkOut();
    final b = Phone(srv, account: Account()..name = 'Guest');
    final old = await online(b);
    srv.slowAnswers[old] = const Duration(milliseconds: 300);
    b.account.bonus('farkle', 7000);
    await settle(20);
    b.account.bonus('farkle', 500);
    srv.slowAnswers.remove(old);
    srv.slowAnswers[uid] = const Duration(milliseconds: 600);
    expect(await b.social.linkIn(code), isNull);
    srv.slowAnswers.clear();
    await settle(800);
    final server = (await srv.store.get('wallets/$uid'))!['balance'];
    expect(server, 100);
  });

  test('linking while in a party: nobody is left behind in it', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    await online(a);
    final (:code, until: _) = await a.social.linkOut();
    final host = Phone(srv, account: Account()..name = 'Ana');
    await online(host);
    await host.party.create();
    final b = Phone(srv, account: Account()..name = 'Guest');
    final old = await online(b);
    await b.party.join(host.party.code!);
    await settle();
    expect(await b.social.linkIn(code), isNull);
    await settle();
    final id = host.party.partyId!;
    final members = (await srv.store.get('parties/$id'))!['members']! as List;
    // Five minutes on, Ana starts a game: who's dealt in?
    srv.now = srv.now.add(const Duration(minutes: 5));
    await host.party.setBots(const []);
    await srv
        .player(host.party.uid!)
        .call('/v1/parties/$id/start', {'game': 'farkle'})
        .then<Object?>((m) => m['seats'], onError: (Object e) => e);
    expect(members, isNot(contains(old)));
  });

  test('one finished challenge, two devices of yours: paid once', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    final uid = await online(a);
    final (:code, until: _) = await a.social.linkOut();
    final b = Phone(srv, account: Account()..name = 'Guest');
    await online(b);
    expect(await b.social.linkIn(code), isNull);
    await settle();
    // Play until a challenge is done.
    // (Whatever today's three are: the day's own games, and Hard bots.)
    for (var i = 0; i < 60 && a.account.dailyReady == 0; i++) {
      for (final g in {for (final c in a.account.daily) c.game ?? 'farkle'}) {
        a.account.settle(
          gameId: g,
          stake: 0,
          outcome: Outcome.win,
          opponents: 1,
          difficulty: Difficulty.hard,
        );
      }
    }
    await settle(200);
    final i = [0, 1, 2].firstWhere(a.account.dailyDone);
    await settle(200);
    final before = (await srv.store.get('wallets/$uid'))!['balance']! as int;
    // The browser lost the line for a moment.
    srv.frozen = true;
    a.account.claimDaily(i);
    await settle(100);
    b.account.claimDaily(i);
    srv.frozen = false;
    await srv.publish();
    await settle(300);
    final got = ((await srv.store.get('wallets/$uid'))!['balance']! as int) - before;
    expect(got, a.account.daily[i].reward);
  });

  test('a new day on two devices of yours: its visit is paid once', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    final uid = await online(a);
    final (:code, until: _) = await a.social.linkOut();
    final b = Phone(srv, account: Account()..name = 'Guest');
    await online(b);
    expect(await b.social.linkIn(code), isNull);
    await settle(200);
    final before = (await srv.store.get('wallets/$uid'))!['balance']! as int;
    final day = DateTime.now().add(const Duration(days: 1));
    srv.frozen = true;
    final reward = a.account.dailyCheckIn(day);
    b.account.dailyCheckIn(day);
    await settle(100);
    srv.frozen = false;
    await srv.publish();
    await settle(300);
    expect(((await srv.store.get('wallets/$uid'))!['balance']! as int) - before, reward);
  });
}
