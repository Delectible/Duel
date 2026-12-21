import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// The party's card dealer: the host deals and runs the table, everyone
/// sees only their own hand and moves only their own cards; nothing
/// secret ever reaches the public doc.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  const kim = Player(uid: 'kim', name: 'Kim');

  Future<(Referee, String)> party() async {
    final ref = Referee(MemoryStore(), rng: Random(1));
    final p = await ref.createParty(luca);
    await ref.joinParty(sam, p['code']! as String);
    return (ref, p['id']! as String);
  }

  Future<List<String>> hand(Referee ref, String id, String uid) async => [
    for (final c in (await ref.store.get('deck/$id/hands/$uid'))!['cards']! as List) '$c',
  ];

  test('Hold\'em: the host deals and turns the board; hands stay private', () async {
    final (ref, id) = await party();
    await expectLater(ref.deckTable(sam, id, {'op': 'deal', 'game': 'holdem'}), throwsA(isA<RefereeError>()));
    var t = await ref.deckTable(luca, id, {'op': 'deal', 'game': 'holdem'});
    expect(t['deck'], 48);
    expect([for (final s in t['seats']! as List) (s as Map)['n']], [2, 2]);
    final samHand = await hand(ref, id, 'sam'), lucaHand = await hand(ref, id, 'luca');
    expect(samHand, hasLength(2));
    expect((t['mine']! as Map)['cards'], lucaHand);
    // Only the host deals the flop.
    await expectLater(ref.deckTable(sam, id, {'op': 'step'}), throwsA(isA<RefereeError>()));
    t = await ref.deckTable(luca, id, {'op': 'step'});
    expect(t['board'], hasLength(3));
    expect(t['muck'], 1);
    // Nobody plays someone else's cards.
    await expectLater(
      ref.deckTable(luca, id, {'op': 'show', 'cards': samHand}),
      throwsA(isA<RefereeError>()),
    );
    t = await ref.deckTable(sam, id, {'op': 'show'});
    expect((t['seats']! as List)[1]['shown'], [samHand]);
    expect(await hand(ref, id, 'sam'), isEmpty);

    // What anyone can read never holds a hand, the deck or a face-down card.
    final secret = (await ref.store.get('deckSecrets/$id'))!['table']! as Map;
    final public = jsonEncode(await ref.store.get('deck/$id'));
    final hidden = [
      ...lucaHand,
      for (final c in secret['deck']! as List) '$c',
      for (final c in secret['muck']! as List) '$c',
    ];
    for (final c in hidden) {
      expect(public, isNot(contains('"$c"')), reason: c);
    }
    expect(public, isNot(contains('seed')));
    expect(public, isNot(contains('undo')));
  });

  test('versions go up with every move; a resend counts once; only changed hands are written', () async {
    final (ref, id) = await party();
    final first = await ref.deckTable(luca, id, const {});
    final v0 = first['version']! as int;
    // Just reading changes nothing.
    expect((await ref.deckTable(sam, id, const {}))['version'], v0);
    var t = await ref.deckTable(luca, id, {'op': 'deal', 'game': 'rummy'});
    final v1 = t['version']! as int;
    expect(v1, greaterThan(v0));
    final samV = (await ref.store.get('deck/$id/hands/sam'))!['version'];
    t = await ref.deckTable(luca, id, {'op': 'draw', 'id': 'luca-1'});
    t = await ref.deckTable(luca, id, {'op': 'draw', 'id': 'luca-1'});
    expect((t['mine']! as Map)['cards'], hasLength(11), reason: 'ten each for two, one drawn once');
    expect(t['version'], greaterThan(v1));
    // Sam's hand didn't change: not written again.
    expect((await ref.store.get('deck/$id/hands/sam'))!['version'], samV);
    // Undo: the mover's (or the host's), and only if nobody moved since.
    await expectLater(
      ref.deckTable(sam, id, {'op': 'undo', 'last': t['moves']}),
      throwsA(isA<RefereeError>()),
    );
    await expectLater(
      ref.deckTable(luca, id, {'op': 'undo', 'last': (t['moves']! as int) - 1}),
      throwsA(isA<RefereeError>()),
    );
    t = await ref.deckTable(luca, id, {'op': 'undo', 'last': t['moves']});
    expect((t['mine']! as Map)['cards'], hasLength(10));
  });

  test('Hearts\' pass waits for everyone; leavers keep their seat, not their copy', () async {
    final (ref, id) = await party();
    await ref.joinParty(kim, (await ref.store.get('parties/$id'))!['code']! as String);
    await ref.deckTable(luca, id, {'op': 'deal', 'game': 'hearts'});
    final passes = {'luca': 'sam', 'sam': 'kim', 'kim': 'luca'};
    final players = {'luca': luca, 'sam': sam, 'kim': kim};
    final sent = <String, List<String>>{};
    for (final MapEntry(key: from, value: to) in passes.entries) {
      final cards = (await hand(ref, id, from)).take(3).toList();
      sent[from] = cards;
      final t = await ref.deckTable(players[from]!, id, {'op': 'pass', 'cards': cards, 'to': to});
      if (from != 'kim') {
        expect(await hand(ref, id, to), isNot(containsAll(cards)));
        expect((t['mine']! as Map)['passing'], cards);
      }
    }
    for (final MapEntry(key: from, value: to) in passes.entries) {
      expect(await hand(ref, id, to), containsAll(sent[from]!));
    }

    // Kim leaves: their seat stays (gone) with the cards; their copy goes.
    await ref.leaveParty(kim, id);
    final t = await ref.deckTable(luca, id, const {});
    final seat = (t['seats']! as List).cast<Map<Object?, Object?>>().firstWhere((s) => s['id'] == 'kim');
    expect(seat['gone'], isTrue);
    expect(seat['n'], 17);
    expect(await ref.store.get('deck/$id/hands/kim'), isNull);
    // Back again: the hand comes back too.
    await ref.joinParty(kim, (await ref.store.get('parties/$id'))!['code']! as String);
    await ref.deckTable(sam, id, const {});
    expect(await hand(ref, id, 'kim'), hasLength(17));

    // The last one out takes the table with them.
    for (final p in [kim, sam, luca]) {
      await ref.leaveParty(p, id);
    }
    for (final path in ['deck/$id', 'deckSecrets/$id', 'deck/$id/hands/sam', 'deck/$id/hands/luca']) {
      expect(await ref.store.get(path), isNull, reason: path);
    }
  });
}
