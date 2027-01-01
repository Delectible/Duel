import 'dart:math';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

void main() {
  const v = '1.18.3';
  const ana = Player(uid: 'ana', name: 'Ana', version: v);
  const ben = Player(uid: 'ben', name: 'Ben', version: v);
  const cleo = Player(uid: 'cleo', name: 'Cleo', version: v);
  const dan = Player(uid: 'dan', name: 'Dan', version: v);
  final by = {'ana': ana, 'ben': ben, 'cleo': cleo, 'dan': dan};
  for (final why in ['joined', 'phone gone']) {
    for (final rich in [true, false]) {
      test('knocked out of a staked game and left, never asked; $why; rich $rich', () async {
        var now = DateTime.utc(2027, 1, 1, 12);
        final store = MemoryStore();
        final ref = Referee(store, rng: Random(3), clock: () => now);
        for (final p in by.values) {
          await ref.wallet(p, carry: 5000);
          await ref.hello(p, {'installId': p.uid, 'name': p.name, 'version': p.version});
        }
        var p = await ref.createParty(ana);
        final code = '${p['code']}', id = '${p['id']}';
        for (final x in [ben, cleo, if (why != 'joined') dan]) {
          p = await ref.joinParty(x, code);
        }
        final g = onlineGames['holdem']!;
        Doc match(String m) => store.docs['matches/$m']!;
        for (var tries = 0; tries < 60; tries++) {
          final has = store.docs['wallets/ben']!['balance']! as int;
          await ref.wallet(ben, id: 'set$tries', delta: (rich ? 1150 : 150) - has);
          final m = '${(await ref.startMatch(ana, id, 'holdem', stake: 100))['id']}';
          final seats = (match(m)['seats']! as List).cast<String>();
          final b = seats.indexOf('ben');
          Doc state() => (store.docs['secrets/$m']!['state']! as Map).cast();
          Future<void> step(bool Function(int) shoves) async {
            final t = match(m)['turn']! as int, v = match(m)['version']! as int;
            for (final mv in [
              if (shoves(t))
                for (var a = 6000; a > 20; a -= 5) {'kind': 'raise', 'amount': a},
              if (!shoves(t) && seats[t] != 'ana') {'kind': 'fold'},
              {'kind': 'call'},
              {'kind': 'check'},
            ]) {
              try {
                await ref.move(by[seats[t]]!, m, v, mv);
                return;
              } on RefereeError {
                //
              }
            }
          }

          for (var i = 0; i < 300 && match(m)['status'] == 'live' && !g.isOut(state(), b); i++) {
            await step((s) => s == b);
          }
          if (match(m)['status'] != 'live') continue;
          await ref.forfeit(ben, m);
          if (why == 'joined') await ref.joinParty(dan, code);
          for (var i = 0; i < 900 && match(m)['status'] == 'live'; i++) {
            await step((s) => true);
          }
          expect((match(m)['result']! as Map)['reason'], 'won');
          if (why != 'joined') {
            // Dan's phone goes; the others say hello as usual.
            for (var i = 0; i < 40; i++) {
              now = now.add(const Duration(minutes: 1));
              if (i == 0) {
                await ref.hello(dan, {'installId': 'dan', 'name': 'Dan', 'version': v, 'away': true});
              }
              for (final x in [ana, ben, cleo]) {
                await ref.hello(x, {'installId': x.uid, 'name': x.name, 'version': x.version});
                await ref.checkParty(x, id);
              }
            }
          }
          final before = store.docs['wallets/ben']!['balance']! as int;
          Object? error;
          Doc? r;
          try {
            await ref.rematch(ana, m);
            r = await ref.rematch(cleo, m);
          } on RefereeError catch (e) {
            error = e.message;
          }
          expect(error, isNull);
          expect(r!['next'], isNotNull);
          expect(store.docs['wallets/ben']!['balance'], before);
          return;
        }
        fail('never out');
      });
    }
  }
}
