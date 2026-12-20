import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// The party's chip bank: anyone sets it up the first time, seats follow
/// the members, each moves their own chips, the host pays the pot, two phones
/// at once both count, a resent move counts once, undo is the mover's.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  const ana = Player(uid: 'ana', name: 'Ana');

  Map<String, Object?> seat(Map<String, Object?> doc, String id) => ((doc['table']! as Map)['seats']! as List)
      .cast<Map<String, Object?>>()
      .firstWhere((s) => s['id'] == id);

  test('set up, bet, win, split, members come and go', () async {
    final ref = Referee(MemoryStore(), rng: Random(1));
    final p = await ref.createParty(luca);
    final id = p['id']! as String;
    await ref.joinParty(sam, p['code']! as String);

    // Nothing until someone sets it up; reading writes nothing.
    var t = await ref.chipTable(sam, id, {});
    expect(t['table'], isNull);
    expect(await ref.store.get('chips/$id'), isNull);
    await expectLater(
      ref.chipTable(sam, id, {'op': 'bet', 'p': 'sam', 'n': 5}),
      throwsA(isA<RefereeError>()),
    );

    // Only the host (the banker) sets it up; the party sits down.
    await expectLater(ref.chipTable(sam, id, {'op': 'setup', 'start': 200}), throwsA(isA<RefereeError>()));
    t = await ref.chipTable(luca, id, {
      'op': 'setup',
      'start': 200,
      'chips': [
        {'color': 'white', 'value': 1},
        {'color': 'red', 'value': 5},
      ],
      'extra': ['Grandma'],
    });
    expect(
      [for (final s in (t['table']! as Map)['seats']! as List) (s as Map)['name']],
      ['Luca', 'Sam', 'Grandma'],
    );
    expect(seat(t, 'sam')['stack'], 200);
    // Your own chips only (Grandma has no phone: the host moves hers).
    await expectLater(
      ref.chipTable(sam, id, {'op': 'bet', 'p': 'luca', 'n': 5}),
      throwsA(isA<RefereeError>()),
    );
    await ref.chipTable(sam, id, {'op': 'bet', 'p': 'sam', 'n': 20});
    await expectLater(
      ref.chipTable(sam, id, {'op': 'bet', 'p': 's0', 'n': 21}),
      throwsA(isA<RefereeError>()),
    );
    await ref.chipTable(luca, id, {'op': 'bet', 'p': 's0', 'n': 21});
    await ref.chipTable(luca, id, {'op': 'bet', 'p': 'luca', 'n': 21});
    // The host pays the pot; the odd chip goes to the first from the dealer's left.
    await expectLater(ref.chipTable(sam, id, {'op': 'win', 'p': 'sam'}), throwsA(isA<RefereeError>()));
    t = await ref.chipTable(luca, id, {
      'op': 'split',
      'ps': ['luca', 'sam'],
    });
    expect(seat(t, 'luca')['stack'], 200 - 21 + 31);
    expect(seat(t, 'sam')['stack'], 200 - 20 + 31);
    expect((t['table']! as Map)['pot'], 0);
    expect(t['members'], ['luca', 'sam']);

    // Someone new joins: a seat with the starting stack, no move needed.
    await ref.joinParty(ana, p['code']! as String);
    t = await ref.chipTable(ana, id, {});
    expect(seat(t, 'ana')['stack'], 200);
    expect((await ref.store.get('chips/$id'))!['members'], ['luca', 'sam', 'ana']);

    // Sam leaves: his chips stay, marked gone; he comes back to them.
    await ref.leaveParty(sam, id);
    t = await ref.chipTable(luca, id, {});
    expect(seat(t, 'sam')['gone'], isTrue);
    expect(seat(t, 'sam')['stack'], 211);
    await ref.joinParty(sam, p['code']! as String);
    t = await ref.chipTable(sam, id, {});
    expect(seat(t, 'sam')['gone'], isNull);

    // Everyone leaves: the chips go with the party.
    for (final who in [luca, sam, ana]) {
      await ref.leaveParty(who, id);
    }
    expect(await ref.store.get('chips/$id'), isNull);
  });

  test('two phones at once, resends and undo', () async {
    final ref = Referee(MemoryStore(), rng: Random(1));
    final p = await ref.createParty(luca);
    final id = p['id']! as String;
    await ref.joinParty(sam, p['code']! as String);
    await ref.chipTable(luca, id, {'op': 'setup', 'start': 100});

    // Both bet at the same moment: both count.
    await Future.wait([
      ref.chipTable(luca, id, {'op': 'bet', 'p': 'luca', 'n': 10, 'id': 'a'}),
      ref.chipTable(sam, id, {'op': 'bet', 'p': 'sam', 'n': 25, 'id': 'b'}),
    ]);
    // A resend of a move whose answer was lost counts once.
    var t = await ref.chipTable(sam, id, {'op': 'bet', 'p': 'sam', 'n': 25, 'id': 'b'});
    expect(seat(t, 'luca')['bet'], 10);
    expect(seat(t, 'sam')['bet'], 25);
    final version = t['version']! as int;
    final moves = (t['table']! as Map)['moves']! as int;

    // Undo is the mover's (or the host's), and only if nobody moved since.
    await expectLater(
      ref.chipTable(luca, id, {'op': 'undo', 'last': moves - 1}),
      throwsA(isA<RefereeError>()),
    );
    t = await ref.chipTable(sam, id, {'op': 'undo', 'last': moves});
    expect(seat(t, 'sam')['bet'], 0);
    expect(seat(t, 'sam')['stack'], 100);
    expect(t['version'], version + 1);

    // Only the host fixes stacks or starts over.
    await expectLater(
      ref.chipTable(sam, id, {'op': 'set', 'p': 'sam', 'n': 999}),
      throwsA(isA<RefereeError>()),
    );
    t = await ref.chipTable(luca, id, {'op': 'set', 'p': 'sam', 'n': 150});
    expect(seat(t, 'sam')['stack'], 150);
    // Not in the party: nothing.
    await expectLater(ref.chipTable(ana, id, {}), throwsA(isA<RefereeError>()));
  });
}
