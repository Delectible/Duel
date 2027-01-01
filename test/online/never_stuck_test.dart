import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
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
}
