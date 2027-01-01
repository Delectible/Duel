import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';
import 'social_fakes.dart';

/// What the storms ([Storm]) found in the app, one small test each (the
/// referee's own: `server/test/never_stuck_test.dart`).
void main() {
  setUp(() => PartyService.watchesLobby = true);
  tearDown(() {
    PartyService.watchesLobby = false;
    Away.set(false);
  });

  /// [body] on a made-up clock that the referee's runs by too.
  void onClock(void Function(FakeAsync time, FakeServer srv) body) => fakeAsync((time) {
    final srv = socialServer();
    final start = DateTime.now().toUtc();
    srv.ticking = () => start.add(time.elapsed);
    body(time, srv);
  });

  Phone phone(FakeServer srv, String uid) =>
      Phone(srv, uid: uid, account: Account()..name = uid, clock: srv.ticking);

  test('a join whose answer got lost: in the party a few seconds later', () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana'), ben = phone(srv, 'ben');
      ana.social.start();
      ben.social.start();
      time.elapse(const Duration(seconds: 1));
      ana.party.create();
      time.elapse(const Duration(seconds: 1));
      // The line drops as the referee answers, and stays down a while.
      String? said;
      srv.loseAnswers = 1;
      ben.party.join(ana.party.code!).then((e) => said = e);
      time.elapse(const Duration(milliseconds: 500));
      srv.cut.add('ben');
      expect(said, OnlineError.unreachable);
      expect(ben.party.inParty, isFalse);
      time.elapse(const Duration(seconds: 10));
      srv.cut.clear();
      time.elapse(const Duration(seconds: 15));
      expect(
        ben.party.partyId,
        ana.party.partyId,
        reason: "the referee has Ben there, and Ben's phone knows",
      );
      ana.dispose();
      ben.dispose();
      time.elapse(const Duration(minutes: 2));
    });
  });

  test('back from a locked phone with a bad line: said again in seconds', () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana')..social.start();
      time.elapse(const Duration(seconds: 5));
      Away.set(true);
      time.elapse(const Duration(seconds: 5));
      expect(srv.store.docs['players/ana']!['away'], isTrue);
      srv.cut.add('ana');
      Away.set(false);
      time.elapse(const Duration(seconds: 2));
      srv.cut.clear();
      time.elapse(const Duration(seconds: 5));
      expect(srv.store.docs['players/ana']!['away'], isFalse);
      ana.dispose();
      time.elapse(const Duration(minutes: 2));
    });
  });

  test('a party left without a line is left once there is one, and not come back to', () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana')..social.start(), ben = phone(srv, 'ben')..social.start();
      time.elapse(const Duration(seconds: 1));
      ana.party.create();
      time.elapse(const Duration(seconds: 1));
      ben.party.join(ana.party.code!);
      time.elapse(const Duration(seconds: 2));
      final id = ana.party.partyId!;
      ben.dispose();
      // Duel is opened again with no connection, and the party given up on.
      srv.cut.add('ben');
      final again = Phone(
        srv,
        uid: 'ben',
        account: Account()
          ..name = 'ben'
          ..partyId = id,
      )..social.start();
      time.elapse(const Duration(seconds: 2));
      expect(again.party.returning, isTrue);
      again.party.leave();
      time.elapse(const Duration(seconds: 20));
      srv.cut.clear();
      time.elapse(const Duration(seconds: 30));
      expect(srv.store.docs['parties/$id']!['members'], ['ana']);
      expect(again.party.inParty, isFalse);
      expect(again.party.account.partyId, isNull);
      ana.dispose();
      again.dispose();
      time.elapse(const Duration(minutes: 2));
    });
  });

  test("a phone whose listeners have gone quiet still hears that the host started a game", () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana'), ben = phone(srv, 'ben');
      time.elapse(const Duration(seconds: 1));
      ana.party.create();
      time.elapse(const Duration(seconds: 1));
      ben.party.join(ana.party.code!);
      time.elapse(const Duration(seconds: 2));
      srv.stalled.add('ben');
      ana.party.start('connect4');
      time.elapse(const Duration(seconds: 50));
      expect(ben.party.match?['id'], ana.party.match!['id']);
      expect(ben.party.playing, isTrue);
      // A quiet party costs little: at most a call a minute, in the end.
      srv.stalled.clear();
      ana.party.endGame();
      time.elapse(const Duration(minutes: 20));
      srv.calls.clear();
      time.elapse(const Duration(minutes: 10));
      expect(srv.calls.where((c) => c.uid == 'ben').length, lessThanOrEqualTo(11));
      // And nothing with the phone in a pocket.
      Away.set(true);
      time.elapse(const Duration(seconds: 1));
      srv.calls.clear();
      time.elapse(const Duration(minutes: 10));
      expect(srv.calls, isEmpty);
      ana.dispose();
      ben.dispose();
      time.elapse(const Duration(minutes: 2));
    });
  });

  test('a move whose answer got lost is in: no error, no table rebuilt', () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana'), ben = phone(srv, 'ben');
      time.elapse(const Duration(seconds: 1));
      ana.party.create();
      time.elapse(const Duration(seconds: 1));
      ben.party.join(ana.party.code!);
      time.elapse(const Duration(seconds: 2));
      ana.party.start('connect4');
      time.elapse(const Duration(seconds: 2));
      for (var i = 0; i < 4; i++) {
        final who = ana.party.waitingOnYou ? ana.party : ben.party;
        final m = srv.store.docs['matches/${who.match!['id']}']!;
        final state = (srv.store.docs['secrets/${m['id']}']!['state']! as Map).cast<String, Object?>();
        String? error = 'nothing yet';
        srv.loseAnswers = 1;
        // (The live document brings it before it's sent again.)
        who
            .move(ref.onlineGames['connect4']!.autoMove(state, m['turn']! as int, Random(i)))
            .then((e) => error = e);
        time.elapse(const Duration(seconds: 3));
        expect(error, isNull);
        expect(srv.store.docs['matches/${m['id']}']!['version'], (m['version']! as int) + 1);
      }
      ana.dispose();
      ben.dispose();
      time.elapse(const Duration(minutes: 2));
    });
  });

  test('coming back to a game that has long been paused: no fresh half minute', () {
    onClock((time, srv) {
      final all = [
        for (final u in ['ana', 'ben', 'cleo']) phone(srv, u),
      ];
      time.elapse(const Duration(seconds: 1));
      all.first.party.create();
      time.elapse(const Duration(seconds: 1));
      for (final p in all.skip(1)) {
        p.party.join(all.first.party.code!);
      }
      time.elapse(const Duration(seconds: 2));
      all.first.party.start('farkle');
      time.elapse(const Duration(seconds: 2));
      all[1].party.forfeit();
      time.elapse(const Duration(seconds: 2));
      expect(all.first.party.paused, isNotNull);
      expect(all.first.party.pauseMsLeft, inInclusiveRange(20000, 30000));
      final id = all.first.party.partyId!;
      all[2].dispose();
      time.elapse(const Duration(minutes: 1));
      final back = Phone(
        srv,
        uid: 'cleo',
        account: Account()
          ..name = 'cleo'
          ..partyId = id,
      );
      time.elapse(const Duration(seconds: 3));
      back.party.refresh();
      time.elapse(const Duration(seconds: 1));
      expect(back.party.paused, isNotNull);
      expect(back.party.pauseMsLeft, lessThan(-20000));
      for (final p in [all[0], all[1], back]) {
        p.dispose();
      }
      time.elapse(const Duration(minutes: 2));
    });
  });

  // --- The fresh pair of eyes' finds ----------------------------------------

  /// Three people in Ana's party.
  (Phone, Phone, Phone) three(FakeAsync time, FakeServer srv, {String mode = 'host'}) {
    final all = [
      for (final u in ['ana', 'ben', 'cleo']) phone(srv, u)..social.start(),
    ];
    time.elapse(const Duration(seconds: 1));
    all.first.party.create(mode: mode);
    time.elapse(const Duration(seconds: 1));
    for (final p in all.skip(1)) {
      p.party.join(all.first.party.code!);
      time.elapse(const Duration(seconds: 1));
    }
    return (all[0], all[1], all[2]);
  }

  void done(FakeAsync time, List<Phone> phones) {
    for (final p in phones) {
      p.dispose();
    }
    time.elapse(const Duration(minutes: 3));
  }

  test('the last one to vote leaves: the game everyone else picked starts', () {
    onClock((time, srv) {
      final (ana, ben, cleo) = three(time, srv, mode: 'vote');
      ana.party.vote('gops');
      ben.party.vote('gops');
      time.elapse(const Duration(seconds: 2));
      expect(ana.party.playing, isFalse);
      cleo.party.leave();
      time.elapse(const Duration(seconds: 5));
      expect(ana.party.playing, isTrue);
      expect(ben.party.match?['id'], ana.party.match?['id']);
      done(time, [ana, ben, cleo]);
    });
  });

  test('the last one to ask for a rematch leaves the party: it starts without them', () {
    onClock((time, srv) {
      final (ana, ben, cleo) = three(time, srv);
      ana.party.start('farkle');
      time.elapse(const Duration(seconds: 2));
      final id = ana.party.match!['id']! as String;
      // (Played out: what the referee would write.)
      srv.store.transaction((tx) async {
        final m = (await tx.get('matches/$id'))!;
        tx.set('matches/$id', {
          ...m,
          'status': 'over',
          'deadline': null,
          'version': (m['version']! as int) + 1,
          'result': {'winner': 0, 'draw': false, 'reason': 'won'},
        });
      });
      time.elapse(const Duration(seconds: 1));
      srv.publish();
      time.elapse(const Duration(seconds: 1));
      ana.party.rematch();
      ben.party.rematch();
      time.elapse(const Duration(seconds: 2));
      expect(ana.party.match!['id'], id);
      cleo.party.leave();
      time.elapse(const Duration(seconds: 6));
      expect(ana.party.match!['id'], isNot(id));
      expect(ana.party.match!['seats'], unorderedEquals([ana.party.uid, ben.party.uid]));
      done(time, [ana, ben, cleo]);
    });
  });

  test("straight from one party into another: the first one's game stays behind", () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana'), ben = phone(srv, 'ben'), cleo = phone(srv, 'cleo');
      final all = [ana, ben, cleo]..forEach((p) => p.social.start());
      time.elapse(const Duration(seconds: 1));
      ana.party.create();
      cleo.party.create();
      time.elapse(const Duration(seconds: 1));
      ana.party.setBots([const PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.normal)]);
      time.elapse(const Duration(seconds: 1));
      ana.party.start('farkle');
      time.elapse(const Duration(seconds: 1));
      ben.party.join(ana.party.code!);
      time.elapse(const Duration(seconds: 2));
      expect(ben.party.match, isNotNull, reason: "he watches Ana's game");
      ben.party.join(cleo.party.code!);
      time.elapse(const Duration(seconds: 5));
      expect(ben.party.partyId, cleo.party.partyId);
      expect(ben.party.match, isNull);
      for (final p in all) {
        p.dispose();
      }
      time.elapse(const Duration(minutes: 2));
    });
  });

  test('a slow answer never puts an older party over the live one', () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana'), ben = phone(srv, 'ben');
      ana.social.start();
      ben.social.start();
      time.elapse(const Duration(seconds: 1));
      ana.party.create();
      time.elapse(const Duration(seconds: 1));
      srv.slowAnswers['ana'] = const Duration(seconds: 3);
      ana.party.hello(force: true);
      time.elapse(const Duration(milliseconds: 500));
      ben.party.join(ana.party.code!);
      time.elapse(const Duration(seconds: 1));
      expect(ana.party.party!['members'], hasLength(2));
      time.elapse(const Duration(seconds: 4));
      expect(ana.party.party!['members'], hasLength(2));
      ana.dispose();
      ben.dispose();
      time.elapse(const Duration(minutes: 2));
    });
  });

  test('left on the phone, joined again on the tablet: the phone follows', () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana')..social.start(), ben = phone(srv, 'ben')..social.start();
      final tablet = phone(srv, 'ben')..social.start();
      time.elapse(const Duration(seconds: 2));
      ana.party.create();
      time.elapse(const Duration(seconds: 1));
      final code = ana.party.code!;
      ben.party.join(code);
      time.elapse(const Duration(seconds: 5));
      expect(tablet.party.inParty, isTrue);
      ben.party.leave();
      time.elapse(const Duration(seconds: 10));
      expect(tablet.party.inParty, isFalse);
      tablet.party.join(code);
      time.elapse(const Duration(seconds: 10));
      expect(ben.party.partyId, ana.party.partyId);
      for (final p in [ana, ben, tablet]) {
        p.dispose();
      }
      time.elapse(const Duration(minutes: 2));
    });
  });

  test('a slow answer never puts an older balance over a newer one', () {
    final a = Account()
      ..walletHeard({'balance': 1000, 'applied': <Object?>[], 'updatedAt': 10})
      ..walletHeard({'balance': 1500, 'applied': <Object?>[], 'updatedAt': 30})
      ..walletHeard({'balance': 1200, 'applied': <Object?>[], 'updatedAt': 20});
    expect(a.balance, 1500);
  });

  test('chips: a top-up counts once, and getting up reaches the referee', () {
    onClock((time, srv) {
      final ana = phone(srv, 'ana')..social.start();
      time.elapse(const Duration(seconds: 1));
      srv.referee.wallet(
        const ref.Player(uid: 'ana', name: 'ana'),
        id: 'x',
        delta: 5000,
      );
      final cash = CashService(ana.party);
      cash.sit(CashStake.kitchen, 500);
      time.elapse(const Duration(seconds: 1));
      int had() => srv.store.docs['wallets/ana']!['balance']! as int;
      final before = had();
      srv.loseAnswers = 1;
      Object? wrong;
      cash.topUp(CashStake.kitchen, 100).then<void>((_) {}, onError: (Object e) => wrong = e);
      time.elapse(const Duration(seconds: 5));
      expect(wrong, isNull);
      expect(before - had(), 100);
      // The line drops as she gets up; she sits down elsewhere at once.
      srv.dropCalls = 1;
      cash.leave(CashStake.kitchen).then<void>((_) {}, onError: (Object _) {});
      time.elapse(const Duration(milliseconds: 500));
      cash.sit(CashStake.backRoom, 2500).then<void>((_) {}, onError: (Object e) => wrong = e);
      time.elapse(const Duration(seconds: 1));
      expect(wrong, isNull);
      // And just gets up: the referee hears it within seconds.
      srv.dropCalls = 1;
      cash.leave(CashStake.backRoom).then<void>((_) {}, onError: (Object _) {});
      time.elapse(const Duration(seconds: 5));
      expect((srv.store.docs['players/ana']?['at'] as Map?)?['kind'], isNot('cash'));
      done(time, [ana]);
    });
  });

  test("a phone whose clock is ten minutes fast still sees a friend's invite", () {
    onClock((time, srv) {
      final start = DateTime.now().toUtc().subtract(const Duration(minutes: 10));
      srv.ticking = () => start.add(time.elapsed);
      final ana = phone(srv, 'ana')..social.start(), ben = phone(srv, 'ben')..social.start();
      time.elapse(const Duration(seconds: 1));
      ben.social.friends.addByCode(ana.social.friendCode!);
      time.elapse(const Duration(seconds: 1));
      ana.party.create();
      ana.social.friends.refresh();
      time.elapse(const Duration(seconds: 1));
      ana.social.friends.invite('ben');
      time.elapse(const Duration(seconds: 1));
      ben.social.friends.refresh();
      time.elapse(const Duration(seconds: 1));
      expect(ben.social.friends.invites, hasLength(1));
      done(time, [ana, ben]);
    });
  });
}
