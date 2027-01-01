import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/bj_service.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart' show Moderation;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

void main() {
  const said = 'Back at nine: new games are paused.';
  (FakeServer, PartyService, PartyService) two(FakeAsync time) {
    final srv = FakeServer();
    final start = DateTime.utc(2026, 10, 16, 12);
    srv.ticking = () => start.add(time.elapsed);
    PartyService p(String u) => PartyService(srv.player(u), account: Account()..name = u, clock: srv.ticking);
    final a = p('ana'), b = p('ben');
    a.create();
    time.elapse(const Duration(seconds: 1));
    b.join(a.code!);
    time.elapse(const Duration(seconds: 1));
    return (srv, a, b);
  }

  test('new games paused by a moderator: the host reads why, not "check your connection"', () {
    fakeAsync((time) {
      final (srv, a, b) = two(time);
      srv.referee.setNotice(message: said, paused: true, by: 'mod');
      time.elapse(const Duration(minutes: 2));
      String? e;
      a.start('connect4').then((x) => e = x);
      time.elapse(const Duration(seconds: 2));
      a.dispose();
      b.dispose();
      time.elapse(const Duration(minutes: 3));
      expect(e, said);
    });
  });

  test('new games paused: sitting down at the tables says so too', () {
    fakeAsync((time) {
      final (srv, a, b) = two(time);
      srv.referee.setNotice(message: said, paused: true, by: 'mod');
      time.elapse(const Duration(minutes: 2));
      final got = <Object>[];
      CashService(a).sit(CashStake.kitchen, 50).then<void>((_) {}, onError: (Object e) => got.add(e));
      BjService(b).sit('low').then<void>((_) {}, onError: (Object e) => got.add(e));
      time.elapse(const Duration(seconds: 2));
      a.dispose();
      b.dispose();
      time.elapse(const Duration(minutes: 3));
      expect(got.map((e) => '$e').toList(), contains(said));
    });
  });

  test('back in the party: the first hello says so, though the listener is late', () {
    fakeAsync((time) {
      final (srv, a, b) = two(time);
      srv
        ..lagAll = const Duration(milliseconds: 200)
        ..listenLagAll = const Duration(seconds: 10);
      final again = PartyService(
        srv.player('ben'),
        account: Account()
          ..name = 'ben'
          ..partyId = a.partyId,
        clock: srv.ticking,
      );
      time.elapse(const Duration(seconds: 2));
      final inside = again.inParty;
      a.dispose();
      b.dispose();
      again.dispose();
      time.elapse(const Duration(minutes: 3));
      expect(inside, isTrue);
    });
  });
}
