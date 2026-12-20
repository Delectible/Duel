import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// A party's shared helpers: only the host writes them, every member reads
/// them, each change counts up, and they go with the party.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  const kim = Player(uid: 'kim', name: 'Kim');

  test('the host rolls, the party sees it', () async {
    final ref = Referee(MemoryStore(), rng: Random(1));
    final p = await ref.createParty(luca);
    final id = p['id']! as String;
    await ref.joinParty(sam, p['code']! as String);

    // Reading first: the party's names, no helpers yet.
    var d = await ref.toolTable(sam, id, {});
    expect(d['dice'], isNull);
    expect(d['host'], 'luca');
    expect(d['members'], ['luca', 'sam']);

    // Only the host drives.
    await expectLater(
      ref.toolTable(sam, id, {
        'tool': 'dice',
        'state': {
          'tray': [6, 6],
        },
      }),
      throwsA(isA<RefereeError>()),
    );
    d = await ref.toolTable(luca, id, {
      'tool': 'dice',
      'state': {
        'tray': [3, 4],
        'roll': 1,
      },
    });
    d = await ref.toolTable(luca, id, {
      'tool': 'bank',
      'state': {
        'names': ['Luca', 'Sam'],
        'steps': [
          ['r', 3, 4],
        ],
      },
    });
    d = await ref.toolTable(sam, id, {});
    expect((d['dice']! as Map)['tray'], [3, 4]);
    expect((d['dice']! as Map)['n'], 1);
    expect((d['bank']! as Map)['n'], 1);
    d = await ref.toolTable(luca, id, {
      'tool': 'dice',
      'state': {
        'tray': [1, 1],
        'roll': 2,
      },
    });
    expect((d['dice']! as Map)['n'], 2);
    expect((d['bank']! as Map)['names'], ['Luca', 'Sam']);

    // Not a tool, or not a member: no.
    await expectLater(
      ref.toolTable(luca, id, {'tool': 'cannon', 'state': <String, Object?>{}}),
      throwsA(isA<RefereeError>()),
    );
    await expectLater(ref.toolTable(kim, id, {}), throwsA(isA<RefereeError>()));

    // The host leaves: Sam drives now.
    await ref.leaveParty(luca, id);
    d = await ref.toolTable(sam, id, {
      'tool': 'coin',
      'state': {'heads': true},
    });
    expect(d['host'], 'sam');

    // Everyone gone: the helpers go with the party.
    await ref.leaveParty(sam, id);
    expect(await ref.store.get('tools/$id'), isNull);
  });
}
