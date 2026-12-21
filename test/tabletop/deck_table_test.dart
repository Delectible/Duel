import 'dart:convert';

import 'package:duel_engine/deck_table/deck_table.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every card is somewhere, once.
void conserved(DeckTable t) {
  final all = [
    ...t.deck,
    ...t.discard,
    ...t.muck,
    for (final b in t.board) b.card!,
    for (final s in t.seats) ...[
      ...s.hand,
      ...s.passing,
      for (final g in s.shown) ...g,
      ...s.won,
      ...s.wonDown,
    ],
  ];
  expect(all.length, t.spec.size);
  expect(all.toSet().length, all.length, reason: 'a card twice');
}

DeckTable local(int n) => DeckTable.local([for (var i = 0; i < n; i++) 'P$i'], seed: 7);

void main() {
  test('Hold\'em: 2 each, flop, turn and river with burns; the deal goes round', () {
    final t = local(4);
    t.apply({'op': 'deal', 'game': 'holdem'});
    expect([for (final s in t.seats) s.hand.length], [2, 2, 2, 2]);
    expect(t.deck, hasLength(44));
    expect(t.dealer, 'p0');
    t.apply({'op': 'step'});
    expect(t.board, hasLength(3));
    expect(t.muck, hasLength(1));
    t.apply({'op': 'step'});
    t.apply({'op': 'step'});
    expect(t.board, hasLength(5));
    expect(t.muck, hasLength(3));
    expect(() => t.apply({'op': 'step'}), throwsA(isA<DeckError>()));
    conserved(t);
    // Showdown on one phone, then a new hand dealt by the next seat.
    t.apply({'op': 'showAll'});
    expect(t.seats.every((s) => s.hand.isEmpty && s.shown.single.length == 2), isTrue);
    t.apply({'op': 'deal'});
    expect(t.dealer, 'p1');
    expect(t.board, isEmpty);
    expect(t.stage, 0);
    conserved(t);
  });

  test('Rummy: draw, take, lay down, discard; an empty deck takes the pile back', () {
    final t = local(2);
    t.apply({'op': 'deal', 'game': 'rummy'});
    expect(t.seats[0].hand, hasLength(10));
    expect(t.discard, hasLength(1));
    final top = t.discard.last;
    t.apply({'op': 'take', 'as': 'p1'});
    expect(t.seats[1].hand.last, top);
    final meld = t.seats[1].hand.take(3).map((c) => c.token).toList();
    t.apply({'op': 'show', 'as': 'p1', 'cards': meld});
    expect(t.seats[1].shown.single.map((c) => c.token), meld);
    t.apply({
      'op': 'discard',
      'as': 'p1',
      'cards': [t.seats[1].hand.first.token],
    });
    // Run the deck dry onto the pile, then draw again.
    while (t.deck.isNotEmpty) {
      t.apply({'op': 'draw', 'as': 'p0'});
      t.apply({
        'op': 'discard',
        'as': 'p0',
        'cards': [t.seats[0].hand.last.token],
      });
    }
    final pileTop = t.discard.last;
    t.apply({'op': 'draw', 'as': 'p0'});
    expect(t.discard, [pileTop]);
    expect(t.deck, isNotEmpty);
    expect(t.log.last, contains('new deck'));
    conserved(t);
  });

  test('Hearts: everyone passes 3, then the cards change hands together', () {
    final t = local(4);
    t.apply({'op': 'deal', 'game': 'hearts'});
    expect([for (final s in t.seats) s.hand.length], [13, 13, 13, 13]);
    expect(t.passPhase, isTrue);
    final passed = <String, List<String>>{};
    for (final (i, s) in t.seats.indexed) {
      final cards = [for (final c in s.hand.take(3)) c.token];
      passed[s.id] = cards;
      t.apply({'op': 'pass', 'as': s.id, 'cards': cards, 'to': 'p${(i + 1) % 4}'});
      if (i < 3) {
        // Nothing arrives till everyone has passed, and nobody plays yet.
        expect(t.seats[(i + 1) % 4].hand.map((c) => c.token), isNot(containsAll(cards)));
        expect(
          () => t.apply({
            'op': 'play',
            'as': 'p3',
            'cards': [t.seats[3].hand.first.token],
          }),
          throwsA(isA<DeckError>()),
        );
      }
    }
    expect(t.passPhase, isFalse);
    for (var i = 0; i < 4; i++) {
      expect(t.seats[(i + 1) % 4].hand.map((c) => c.token), containsAll(passed['p$i']!));
      expect(t.seats[i].hand, hasLength(13));
    }
    // A trick: everyone plays, one takes it.
    for (final s in t.seats) {
      t.apply({
        'op': 'play',
        'as': s.id,
        'cards': [s.hand.first.token],
      });
    }
    t.apply({'op': 'takeBoard', 'as': 'p2'});
    expect(t.seats[2].tricks, 1);
    expect(t.seats[2].won, hasLength(4));
    expect(t.board, isEmpty);
    conserved(t);
  });

  test('Blackjack: hands face up, the house card hidden until the dealer turns it', () {
    final t = local(3);
    t.apply({'op': 'deal', 'game': 'blackjack'});
    expect(t.seats.every((s) => s.hand.isEmpty && s.shown.single.length == 2), isTrue);
    expect([for (final b in t.board) b.up], [true, false]);
    final view = DeckView.fromJson(t.public());
    expect(view.board[1].card, isNull);
    expect(jsonEncode(t.public()), isNot(contains('"${t.board[1].card}"')));
    t.apply({'op': 'draw', 'as': 'p1', 'up': true});
    expect(t.seats[1].shown.single, hasLength(3));
    t.apply({'op': 'step'});
    expect(t.board.every((b) => b.up), isTrue);
    t.apply({'op': 'step'});
    t.apply({'op': 'step'});
    expect(t.board, hasLength(4), reason: 'the house draws as often as it needs');
    expect(blackjackTotal([TableCard('As'), TableCard('Kd')]), 21);
    expect(blackjackTotal([TableCard('As'), TableCard('Ad'), TableCard('9c')]), 21);
    expect(blackjackTotal([TableCard('Ts'), TableCard('9d'), TableCard('5c')]), 24);
    conserved(t);
  });

  test('War: the whole deck dealt, top cards turned, the winner takes them under their pile', () {
    final t = local(2);
    t.apply({'op': 'deal', 'game': 'war'});
    expect(t.seats[0].hand, hasLength(26));
    expect(t.deck, isEmpty);
    final a = t.seats[0].hand.last, b = t.seats[1].hand.last;
    t.apply({'op': 'top', 'as': 'p0'});
    t.apply({'op': 'top', 'as': 'p1', 'down': true});
    expect(t.board.map((x) => x.up), [true, false]);
    t.apply({'op': 'takeBoard', 'as': 'p0', 'into': 'hand'});
    expect(t.seats[0].hand.take(2), [a, b]);
    expect(t.seats[0].hand, hasLength(27));
    conserved(t);
  });

  test('decks: two decks with jokers, short decks, Euchre\'s 24', () {
    const two = DeckSpec(decks: 2, jokers: 2);
    expect(two.size, 108);
    expect(two.cards().toSet(), hasLength(108));
    expect(const DeckSpec(low: 9).size, 24);
    expect(const DeckSpec(low: 7).label, '32 cards, 7 to Ace');
    final t = local(4);
    t.apply({'op': 'deal', 'game': 'euchre'});
    expect(t.spec.size, 24);
    expect([for (final s in t.seats) s.hand.length], [5, 5, 5, 5]);
    expect(t.discard, hasLength(1));
    expect(t.deck, hasLength(3));
    conserved(t);
    t.apply({'op': 'deal', 'game': 'custom', 'n': 20, 'spec': two.toJson()});
    expect(t.spec, two);
    expect(t.seats.first.hand, hasLength(20));
    expect(
      sortCards([TableCard('XB'), TableCard('As+'), TableCard('2s'), TableCard('As')]).map((c) => '$c'),
      ['2s', 'As', 'As+', 'XB'],
    );
    conserved(t);
    // Too many: refused, and nothing moved.
    final before = jsonEncode(t.toJson());
    expect(() => t.apply({'op': 'deal', 'game': 'custom', 'n': 30}), throwsA(isA<DeckError>()));
    expect(jsonEncode(t.toJson()), before);
  });

  test('a party\'s rights: the host deals, your cards are yours, undo is yours or the host\'s', () {
    final t = DeckTable(seed: 3)
      ..syncMembers(['luca', 'sam', 'kim'], {'luca': 'Luca', 'sam': 'Sam', 'kim': 'Kim'});
    expect(() => t.apply({'op': 'deal', 'game': 'rummy'}, by: 'sam', host: false), throwsA(isA<DeckError>()));
    t.apply({'op': 'deal', 'game': 'rummy'}, by: 'luca', host: true);
    final samCard = t.seat('sam')!.hand.first.token;
    expect(
      () => t.apply(
        {
          'op': 'discard',
          'cards': [samCard],
        },
        by: 'kim',
        host: false,
      ),
      throwsA(isA<DeckError>()),
    );
    expect(() => t.apply({'op': 'step'}, by: 'sam', host: false), throwsA(isA<DeckError>()));
    expect(() => t.apply({'op': 'showAll'}, by: 'luca', host: true), throwsA(isA<DeckError>()));
    t.apply(
      {
        'op': 'discard',
        'cards': [samCard],
      },
      by: 'sam',
      host: false,
    );
    expect(t.mayUndo('kim'), isFalse);
    expect(t.mayUndo('sam'), isTrue);
    expect(() => t.apply({'op': 'undo'}, by: 'kim', host: false), throwsA(isA<DeckError>()));
    // Stale: someone moved since.
    expect(
      () => t.apply({'op': 'undo', 'last': t.moves - 1}, by: 'sam', host: false),
      throwsA(isA<DeckError>()),
    );
    t.apply({'op': 'undo', 'last': t.moves}, by: 'sam', host: false);
    expect(t.seat('sam')!.hand.map((c) => c.token), contains(samCard));
    // A resend counts once.
    t.apply({'op': 'draw', 'id': 'x1'}, by: 'kim', host: false);
    t.apply({'op': 'draw', 'id': 'x1'}, by: 'kim', host: false);
    expect(t.seat('kim')!.hand, hasLength(8));
    conserved(t);
  });

  test('members come and go: seats follow, cards stay till the next deal', () {
    final t = DeckTable(seed: 3)..syncMembers(['luca', 'sam'], {'luca': 'Luca', 'sam': 'Sam'});
    t.apply({'op': 'deal', 'game': 'gofish'}, by: 'luca');
    expect(t.syncMembers(['luca'], {'luca': 'Luca'}), isTrue);
    expect(t.seat('sam')!.gone, isTrue);
    expect(t.seat('sam')!.hand, hasLength(7));
    expect(() => t.apply({'op': 'draw'}, by: 'sam', host: false), throwsA(isA<DeckError>()));
    t.syncMembers(['luca', 'kim'], {'luca': 'Luca', 'kim': 'Kim'});
    t.syncMembers(['luca', 'kim', 'sam'], {'luca': 'Luca', 'kim': 'Kim', 'sam': 'Sammy'});
    expect(t.seat('sam')!.gone, isFalse);
    expect(t.seat('sam')!.name, 'Sammy');
    expect(t.seat('sam')!.hand, hasLength(7));
    // Kim sits out; the deal skips them.
    t.apply({
      'op': 'deal',
      'seats': ['luca', 'sam'],
    }, by: 'luca');
    expect(t.seat('kim')!.hand, isEmpty);
    expect(t.seat('kim')!.out, isTrue);
    conserved(t);
  });

  test('saved and read back; the public part holds no secret', () {
    final t = local(3);
    t.apply({'op': 'deal', 'game': 'holdem'});
    t.apply({'op': 'step'});
    final back = DeckTable.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map)!;
    expect(jsonEncode(back.toJson()), jsonEncode(t.toJson()));
    expect(DeckTable.fromJson({'players': [], 'deck': []}), isNull, reason: 'the old format starts afresh');
    final public = jsonEncode(t.public());
    for (final s in t.seats) {
      for (final c in s.hand) {
        expect(public, isNot(contains('"$c"')), reason: 'a hand card');
      }
    }
    for (final c in [...t.deck, ...t.muck]) {
      expect(public, isNot(contains('"$c"')), reason: 'a deck or burned card');
    }
    final view = DeckView.fromJson(t.public());
    expect(view.seats.map((s) => s.count), [2, 2, 2]);
    expect(view.deckLeft, t.deck.length);
    expect(view.nextStep?.label, 'Turn');
    expect(view.game?.name, 'Texas Hold\'em');
  });

  test('your own deal: none each is just a shuffled deck; give and swap', () {
    final t = local(2);
    t.apply({'op': 'deal', 'game': 'custom', 'n': 0});
    expect(t.deck, hasLength(52));
    expect(t.seats.every((s) => s.hand.isEmpty), isTrue);
    t.apply({'op': 'draw', 'as': 'p0', 'n': 3});
    final give = t.seats[0].hand.first.token;
    t.apply({
      'op': 'give',
      'as': 'p0',
      'cards': [give],
      'to': 'p1',
    });
    expect(t.seats[1].hand.single.token, give);
    final old = [for (final c in t.seats[0].hand) c.token];
    t.apply({'op': 'swap', 'as': 'p0', 'cards': old});
    expect(t.seats[0].hand, hasLength(2));
    expect(t.seats[0].hand.map((c) => c.token), isNot(containsAll(old)));
    t.apply({'op': 'muck', 'as': 'p0'});
    expect(t.seats[0].hand, isEmpty);
    expect(t.log.last, 'P0 folded');
    t.apply({
      'op': 'players',
      'names': ['Ann', 'Bo', 'Cy'],
    });
    expect(t.seats.map((s) => s.name), ['Ann', 'Bo', 'Cy']);
    conserved(t);
  });
}
