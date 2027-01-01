import 'dart:async';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/cash_service.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/party_doc.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/features/tabletop/scorer/scorer_controller.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';
import 'social_fakes.dart';

/// As Firestore: a document the phone has kept comes at once, then the
/// rules refuse it.
class Kept extends FakeBackend {
  Kept(super.server, super.uid);
  var asked = 0;
  String? gateway;
  @override
  Stream<Doc?> watch(String path) {
    if (!path.startsWith('tools/')) return super.watch(path);
    return () async* {
      yield <String, Object?>{'party': 'x'};
      await Future<void>.delayed(const Duration(milliseconds: 100));
      throw StateError('permission-denied');
    }();
  }

  @override
  Future<Doc> call(String path, [Doc body = const {}]) async {
    if (path.startsWith('/v1/tools/')) {
      asked++;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      throw const OnlineError('No such party', status: 404);
    }
    if (gateway != null && path.endsWith(gateway!)) {
      gateway = null;
      throw const OnlineError('The server had a problem (503). Try again.', status: 503);
    }
    return super.call(path, body);
  }
}

void main() {
  setUp(() => PartyService.watchesLobby = true);
  tearDown(() {
    PartyService.watchesLobby = false;
    Away.set(false);
  });
  void onClock(void Function(FakeAsync time, FakeServer srv) body) => fakeAsync((time) {
    final srv = socialServer();
    final start = DateTime.now().toUtc();
    srv.ticking = () => start.add(time.elapsed);
    body(time, srv);
  });
  Phone phone(FakeServer srv, String uid) =>
      Phone(srv, uid: uid, account: Account()..name = uid, clock: srv.ticking);
  List<Phone> people(FakeAsync time, FakeServer srv, List<String> who, {String mode = 'host'}) {
    final all = [for (final u in who) phone(srv, u)..social.start()];
    time.elapse(const Duration(seconds: 1));
    all.first.party.create(mode: mode);
    time.elapse(const Duration(seconds: 1));
    for (final p in all.skip(1)) {
      p.party.join(all.first.party.code!);
      time.elapse(const Duration(seconds: 1));
    }
    return all;
  }

  void done(FakeAsync time, List<Phone> phones) {
    for (final p in phones) {
      p.dispose();
    }
    time.elapse(const Duration(minutes: 3));
  }

  test('two quick +1s, the first answer lost: two points', () {
    onClock((time, srv) {
      final all = people(time, srv, ['ana', 'ben']);
      final c = ScorerController.shared(account: all[0].account, party: all[0].party, seat: true);
      time.elapse(const Duration(seconds: 2));
      srv.loseAnswers = 1;
      c.score(c.me!, 1);
      time.elapse(const Duration(milliseconds: 400));
      c.score(c.me!, 1);
      time.elapse(const Duration(seconds: 10));
      expect(c.board.score(c.me!.id), 2);
      c.dispose();
      done(time, all);
    });
  });

  test('a quiet lobby: calls an hour', () {
    onClock((time, srv) {
      final all = people(time, srv, ['ana', 'ben']);
      srv.calls.clear();
      time.elapse(const Duration(hours: 1));
      expect(srv.calls.where((c) => c.uid == 'ana').length, lessThan(75));
      done(time, all);
    });
  });

  test('everyone here voted, one away, whatever the referee: not said for ever', () {
    onClock((time, srv) {
      final all = people(time, srv, ['ana', 'ben', 'cleo'], mode: 'vote');
      final id = all[0].party.partyId!;
      srv.store.transaction((tx) async {
        final p = (await tx.get('parties/$id'))!;
        tx.set('parties/$id', {
          ...p,
          'away': ['cleo'],
        });
      });
      srv.listenLagAll = const Duration(milliseconds: 300);
      all[0].party.vote('gops');
      time.elapse(const Duration(milliseconds: 500));
      all[1].party.vote('gops');
      time.elapse(const Duration(seconds: 1));
      srv.calls.clear();
      time.elapse(const Duration(minutes: 1));
      final n = srv.calls.where((c) => c.path.endsWith('/vote')).length;
      expect(n, lessThan(3));
      done(time, all);
    });
  });

  test('a kept copy, then refused: the referee is not asked on and on', () {
    fakeAsync((time) {
      final srv = FakeServer();
      final b = Kept(srv, 'ana');
      final p = PartyService(b, account: Account());
      final d = PartyDoc(p, 'tools/x', ask: () => b.call('/v1/tools/x'), heard: (_) {});
      time.elapse(const Duration(minutes: 1));
      expect(b.asked, lessThan(10));
      d.dispose();
      p.dispose();
    });
  });

  test('getting up while the server restarts (503): said again', () {
    fakeAsync((time) {
      final srv = FakeServer();
      final b = Kept(srv, 'ana');
      final a = Account()..name = 'ana';
      final p = PartyService(b, account: a);
      p.signedIn();
      time.elapse(const Duration(seconds: 1));
      srv.referee.wallet(
        const ref.Player(uid: 'ana', name: 'ana'),
        id: 'x',
        delta: 5000,
      );
      final cash = CashService(p);
      cash.sit(CashStake.kitchen, 500);
      time.elapse(const Duration(seconds: 1));
      b.gateway = '/leave';
      cash.leave(CashStake.kitchen).then<void>((_) {}, onError: (Object _) {});
      time.elapse(const Duration(minutes: 1));
      final seats = srv.store.docs['cash/kitchen']!['seats']! as List;
      expect(seats.where((s) => s is Map && s['id'] == 'ana'), isEmpty);
      p.dispose();
    });
  });
}
