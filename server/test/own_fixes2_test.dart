import 'dart:math';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

void main() {
  const ana = Player(uid: 'ana', name: 'Ana', version: '1.18.3');
  const ben = Player(uid: 'ben', name: 'Ben', version: '1.18.3');
  const cleo = Player(uid: 'cleo', name: 'Cleo', version: '1.18.3');
  for (final (old, rich) in [(false, false), (true, false), (false, true)]) {
    test(
      rich
          ? 'knocked out, left, never asked: no second stake from them'
          : "knocked out, left, can't cover the stake again: the others' rematch starts (as before: $old)",
      () async {
        final store = MemoryStore();
        final ref = Referee(store, rng: Random(3), clock: () => DateTime.utc(2027, 1, 1, 12));
        for (final p in [ana, ben, cleo]) {
          await ref.wallet(p, carry: 5000);
          await ref.hello(p, {'installId': p.uid, 'name': p.name, 'version': p.version});
        }
        var p = await ref.createParty(ana);
        for (final x in [ben, cleo]) {
          p = await ref.joinParty(x, p['code']! as String);
        }
        final id = '${p['id']}';
        final by = {'ana': ana, 'ben': ben, 'cleo': cleo};
        final g = onlineGames['holdem']!;
        Doc match(String m) => store.docs['matches/$m']!;
        for (var tries = 0; tries < 40; tries++) {
          // Ben has enough for this one, not for two.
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
                for (var a = 4500; a > 20; a -= 5) {'kind': 'raise', 'amount': a},
              if (!shoves(t) && seats[t] == 'cleo') {'kind': 'fold'},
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

          for (var i = 0; i < 200 && match(m)['status'] == 'live' && !g.isOut(state(), b); i++) {
            await step((s) => s == b);
          }
          if (match(m)['status'] != 'live') continue;
          await ref.forfeit(ben, m);
          for (var i = 0; i < 600 && match(m)['status'] == 'live'; i++) {
            await step((s) => true);
          }
          expect((match(m)['result']! as Map)['reason'], 'won');
          if (old) {
            await store.transaction((tx) async => tx.set('matches/$m', {...match(m)}..remove('outFirst')));
          }
          await ref.rematch(ana, m);
          final r = await ref.rematch(cleo, m);
          if (rich) return expect(store.docs['wallets/ben']!['balance'], 1050);
          expect(r['next'], isNotNull);
          return;
        }
        fail('never out');
      },
    );
  }
}
