import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/features/tabletop/scorer/scorer_controller.dart';
import 'package:duel/features/tabletop/tools/chip_bank.dart';
import 'package:duel/features/tabletop/tools/shared_tool.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

/// Party helpers as a phone really hears them: Firestore's rules refuse a
/// helper's document that isn't there or doesn't name you yet.
///
/// Firestore under firebase/firestore.rules: reading a helper's document
/// that isn't there, or whose `members` lacks you, is refused; the
/// listener ends with an error.
class RulesBackend extends FakeBackend {
  RulesBackend(super.server, super.uid);
  int listens = 0;
  @override
  Stream<Doc?> watch(String path) {
    if (!RegExp(r'^(boards|tools|chips|deck)/[^/]+$').hasMatch(path)) return super.watch(path);
    listens++;
    final out = StreamController<Doc?>();
    StreamSubscription<Doc?>? sub;
    out.onListen = () async {
      final d = await server.store.get(path);
      if (d == null || !(d['members']! as List).contains(uid)) {
        if (out.isClosed) return;
        out.addError(StateError('permission-denied'));
        unawaited(out.close());
        return;
      }
      sub = super.watch(path).listen(out.add, onError: out.addError, onDone: out.close);
    };
    out.onCancel = () => sub?.cancel();
    return out.stream;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer srv;
  late PartyService luca, sam;
  Future<void> settle([int ms = 300]) async {
    for (var i = 0; i < ms ~/ 20; i++) {
      await srv.publish();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> party() async {
    srv = FakeServer()..now = DateTime.now().toUtc();
    luca = PartyService(RulesBackend(srv, 'luca'), account: Account()..name = 'Luca');
    sam = PartyService(RulesBackend(srv, 'sam'), account: Account()..name = 'Sam');
    await luca.create();
    await settle();
    await sam.join(luca.code!);
    await settle();
  }

  Future<T> quiet<T>(Future<T> Function() f) {
    final done = Completer<T>();
    runZonedGuarded(() async => done.complete(await f()), (e, s) {
      if (!'$e'.contains('permission-denied')) throw e;
    });
    return done.future;
  }

  tearDown(() {
    luca.dispose();
    sam.dispose();
  });

  test("score counter: opened for the first time, the others' scores arrive", () async {
    await party();
    await quiet(() async {
      final host = ScorerController.shared(account: luca.account, party: luca, seat: true);
      await settle();
      final guest = ScorerController.shared(account: sam.account, party: sam);
      await settle();
      await guest.score(guest.me!, 7);
      await settle(5000);
      final onHost = host.board.players.where((p) => p.uid == 'sam').map((p) => host.board.score(p.id));
      expect(onHost, [7]);
      host.dispose();
      guest.dispose();
    });
  });

  test('dice: watching before the first roll, the guest sees them all', () async {
    await party();
    await quiet(() async {
      final guest = SharedTool('dice', sam);
      final host = SharedTool('dice', luca);
      await settle();
      host.send({'roll': 1});
      await settle(4000);
      host.send({'roll': 2});
      await settle(4000);
      expect(guest.state?['roll'], 2);
      host.dispose();
      guest.dispose();
    });
  });

  test('chip bank: watching before it is set up', () async {
    await party();
    await quiet(() async {
      final guest = ChipsController.shared(sam.account, sam);
      final host = ChipsController.shared(luca.account, luca);
      await settle();
      await host.apply({'op': 'setup', 'start': 200});
      await settle(5000);
      expect(guest.table?.seats.length, 2);
      host.dispose();
      guest.dispose();
    });
  });

  test('score counter: a point whose answer was lost counts once', () async {
    await party();
    await quiet(() async {
      var host = ScorerController.shared(account: luca.account, party: luca, seat: true);
      await settle();
      host.dispose();
      // (Opened again, so its listener works.)
      host = ScorerController.shared(account: luca.account, party: luca);
      await settle();
      int score(String uid) =>
          host.board.players.where((p) => p.uid == uid).map((p) => host.board.score(p.id)).first;
      srv.slowAnswers['luca'] = const Duration(milliseconds: 200);
      srv.loseAnswers = 1;
      final ok = await host.score(host.me!, 5);
      await settle(5000);
      expect(ok, isTrue);
      expect(host.error, isNull);
      expect(score('luca'), 5);
      host.dispose();
    });
  });
}
