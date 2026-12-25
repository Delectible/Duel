import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/blitz/blitz.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/crazy_eights/crazy_eights.dart' as eights;
import 'package:duel_engine/go_fish/go_fish.dart';
import 'package:duel_engine/hearts/hearts.dart' as hearts;
import 'package:duel_engine/spades/spades.dart' as spades;
import 'package:duel_engine/veil.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Online card games keep the deck to themselves (docs/dev/online.md,
/// "Hidden cards"): whatever one phone can read (the match, its own hand,
/// the party, every answer and every push) never names a card its player
/// hasn't seen, and yet it's enough to play the same table.
void main() {
  for (final (game, people, bots, options) in [
    ('crazy8', 2, 0, const <String, Object?>{}),
    ('crazy8', 3, 1, const <String, Object?>{}),
    ('gofish', 2, 0, const <String, Object?>{}),
    ('gofish', 3, 2, const <String, Object?>{}),
    ('spades', 2, 0, const {'target': 150}),
    ('spades', 3, 1, const {'target': 150}),
    ('hearts', 2, 1, const <String, Object?>{}),
    ('hearts', 2, 2, const <String, Object?>{}),
    ('hearts', 4, 0, const <String, Object?>{}),
    ('blitz', 2, 0, const {'wars': true}),
    ('blitz', 2, 1, const <String, Object?>{}),
    ('blitz', 3, 1, const {'wars': true}),
  ]) {
    final name =
        '$game: $people people${bots > 0 ? ' and $bots bots' : ''}${options.isEmpty ? '' : ' $options'}';
    test('$name: nobody can read a hidden card', () => _night(game, people, bots, options, seeds: 6));
    test('$name: a phone plays the same table from what it is given', () {
      for (var seed = 0; seed < 25; seed++) {
        _twins(onlineGames[game]! as SeededCardGame<Object>, people + bots, Random(seed), options);
      }
    });
  }

  test('no online game puts its seed where a phone can read it', () {
    for (final g in onlineGames.values) {
      for (var i = 0; i < 4; i++) {
        final rng = Random(i);
        // (Those two don't seat three.)
        final n = g.id == 'connect4' || g.id == 'spades' ? 2 : 3;
        var s = g.start(n, rng, first: 0, humans: {0, 1});
        final seeds = <String>{};
        for (var step = 0; step < 400; step++) {
          _seeds(s, seeds);
          final shown = jsonEncode([
            g.public(s),
            for (var p = 0; p < n; p++) g.private(s, p),
          ], toEncodable: encodeTime);
          expect(shown.contains('"seed"'), isFalse, reason: '${g.id} shows a seed');
          for (final seed in seeds) {
            expect(shown.contains(seed), isFalse, reason: '${g.id} shows its seed under another name');
          }
          final turn = g.turn(s);
          if (turn == null) break;
          s = g.play(s, turn, g.autoMove(s, turn, rng));
        }
        if (g.id != 'connect4' && g.id != 'tourney') expect(seeds, isNotEmpty, reason: g.id);
      }
    }
  });

  test('a client cannot write the notes that go with a move', () {
    const g = EightsGame();
    final s = g.start(2, Random(1), first: 0, humans: {0, 1});
    final t = g.play(s, 0, {
      'kind': 'draw',
      'up': ['7h'],
      'say': [9],
      'to': {'1': 5},
      'p': 1,
    });
    final m = (t['moves']! as List).single as Map;
    expect(m['p'], isNot(isNull));
    expect(m['up'], isNull);
    expect(m['say'], anyOf(isNull, [1]));
    expect((m['to']! as Map).values, [1]);
  });
}

// --- Whole games through the referee ----------------------------------------------

/// Plays [game] through the referee with people, bots and a watcher, and
/// after every move looks through everything each of them could have read.
Future<void> _night(String game, int people, int bots, Doc options, {required int seeds}) async {
  var checked = 0;
  for (var seed = 0; seed < seeds; seed++) {
    final store = MemoryStore();
    final pusher = FakePusher();
    var now = DateTime.utc(2026, 12, 22, 12);
    final ref = Referee(
      Outbox(store, pusher, clock: () => now),
      rng: Random(seed),
      clock: () => now,
    );
    Player person(int i) => Player(uid: 'u$i', name: 'Player $i', version: '1.16.0');
    final all = [for (var i = 0; i < people; i++) person(i)];
    final watcher = person(9);
    // Everything each of them has been sent, as text.
    final read = {
      for (final p in [...all, watcher]) p.uid: <Object?>[],
    };
    void heard(Player p, Doc? answer) => read[p.uid]!.add(answer);
    // Spades, Hearts: a new hand is a new deck. What was played before
    // says nothing about it, so only what came since the deal is looked at.
    var hand = 1, dealtAt = 0;
    // (Cards everyone was given before it; Hearts passes three a hand.)
    var givenBefore = 0;
    Object? since(Object? doc) => doc is! Map
        ? doc
        : {
            for (final e in doc.entries)
              e.key: switch (e.key) {
                'match' || 'mine' || 'state' => since(e.value),
                'moves' when e.value is List => (e.value! as List).skip(dealtAt).toList(),
                'cards' when e.value is List => (e.value! as List).skip(givenBefore).toList(),
                'passed' when e.value is List => (e.value! as List).skip(hand - 1).toList(),
                _ => e.value,
              },
          };
    String text(Object? doc) => jsonEncode(since(doc), toEncodable: encodeTime);

    for (final p in [...all, watcher]) {
      await ref.wallet(p, carry: 1000);
      await ref.hello(p, {
        'installId': 'phone-${p.uid}',
        'name': p.name,
        'version': p.version,
        'push': 't-${p.uid}',
      });
    }
    final party = await ref.createParty(all.first);
    final pid = party['id']! as String, code = party['code']! as String;
    for (final p in all.skip(1)) {
      heard(p, await ref.joinParty(p, code));
    }
    if (bots > 0) {
      heard(
        all.first,
        await ref.setBots(all.first, pid, [
          for (var b = 0; b < bots; b++) {'name': 'Bot$b', 'look': 'cap', 'difficulty': 'easy'},
        ]),
      );
    }
    var m = await ref.startMatch(all.first, pid, game, options: options);
    heard(all.first, m);
    heard(watcher, await ref.joinParty(watcher, code));
    final id = m['id']! as String;
    final seats = (m['seats']! as List).cast<String>();
    final rules = onlineGames[game]! as SeededCardGame<Object>;
    final rng = Random(seed + 100);
    // Cards that have lain face up at the table.
    final seen = <PlayingCard>{};
    _hiddenFrom(rules.replay(store.docs['secrets/$id']!['state']! as Doc), seen);

    for (var i = 0; i < 4000 && m['status'] == 'live'; i++) {
      final seat = m['turn']! as int;
      // The odd turn runs out, claimed by someone else.
      final Player mover = all.firstWhere((p) => p.uid == seats[seat]);
      if (i % 17 == 16) {
        now = now.add(const Duration(minutes: 20));
        final other = all.firstWhere((p) => p != mover);
        for (final p in all) {
          await ref.hello(p, {'installId': 'phone-${p.uid}', 'name': p.name, 'version': p.version});
        }
        m = await ref.claimTimeout(other, id);
        heard(other, m);
        if (m['paused'] != null) {
          final host = all.firstWhere((p) => p.uid == seats[(m['paused']! as Map)['decider']! as int]);
          m = await ref.decide(host, id, 'wait');
          heard(host, m);
        }
        for (final p in all) {
          if (m['status'] != 'live') continue;
          m = await ref.rejoin(p, id);
          heard(p, m);
        }
        if (m['turn'] != seat || m['status'] != 'live') continue;
      }
      final state = store.docs['secrets/$id']!['state']! as Doc;
      m = await ref.move(mover, id, m['version']! as int, rules.autoMove(state, seat, rng));
      now = now.add(const Duration(seconds: 3));

      final secret = store.docs['secrets/$id']!['state']! as Doc;
      final table = rules.replay(secret);
      final handNow = switch (table) {
        spades.Spades() => table.handNumber,
        hearts.Hearts() => table.handNumber,
        _ => 1,
      };
      if (handNow != hand) {
        hand = handNow;
        givenBefore = table is hearts.Hearts
            ? [
                for (var h = 1; h < hand; h++)
                  table.tricks + (hearts.Hearts.passes(table.players, h) == 0 ? 0 : 3),
              ].reduce((a, b) => a + b)
            : (hand - 1) * 13;
        dealtAt = (secret['moves']! as List).length;
        seen.clear();
        for (final l in read.values) {
          l.clear();
        }
      }
      // (As the API answers it: with your own part.)
      heard(mover, Referee.answer(mover, m));
      final hidden = _hiddenFrom(table, seen) ?? const [];
      for (final p in [...all, watcher]) {
        // Everything on this phone: the live documents, a fetch, what it
        // was answered before, its pushes, its lists.
        final got = [
          ...read[p.uid]!.map(text),
          text(store.docs['matches/$id']),
          text(store.docs['matches/$id/hands/${p.uid}']),
          text(store.docs['parties/$pid']),
          text(await ref.getMatch(p, id)),
          for (final s in pusher.sent)
            if (s.token == 't-${p.uid}') '${s.push.title} ${s.push.body} ${s.push.data}',
        ].join('\n');
        expect(got.contains('${secret['seed']}'), isFalse, reason: 'the seed');
        expect(got.contains('"seed"'), isFalse, reason: 'any seed');
        final pos = rules.order(secret)?.indexOf(seats.indexOf(p.uid));
        for (final (owner, card) in hidden) {
          if (owner == pos) continue; // your own
          // You know what you passed on.
          if (table is hearts.Hearts && pos != null && pos >= 0 && table.passed[pos].contains(card)) continue;
          expect(
            RegExp('\\b$card\\b').hasMatch(got),
            isFalse,
            reason:
                '${p.uid} can read $card, ${owner < 0 ? 'in the deck' : 'player $owner\'s'}, after ${jsonEncode((secret['moves']! as List).lastOrNull)}',
          );
          checked++;
        }
      }
      // Reading everything again each move is slow: half a game will do.
      if (i > 160) break;
    }
    if (m['status'] == 'over') expect('$m'.contains('seed'), isFalse);
  }
  expect(checked, greaterThan(1000), reason: 'there was something to hide');
}

/// The cards nobody but their holder (engine position; -1: nobody at all)
/// has ever seen, adding to [seen] what lies face up now. Null before the
/// deal.
List<(int, PlayingCard)>? _hiddenFrom(Object? g, Set<PlayingCard> seen) {
  if (g == null) return null;
  final hands = <List<PlayingCard>>[], deck = <PlayingCard>[];
  switch (g) {
    case eights.CrazyEights():
      hands.addAll(g.hands);
      deck.addAll(g.drawPile);
      seen.addAll(g.discard);
      seen.addAll([for (final e in g.events.whereType<eights.Played>()) e.card]);
    case GoFish():
      hands.addAll(g.hands);
      deck.addAll(g.pond);
      for (final e in g.events) {
        if (e is Asked) seen.addAll(e.cards);
        if (e is Fished && e.lucky) seen.add(e.card);
      }
    case spades.Spades():
      hands.addAll(g.hands);
      deck.addAll(g.stock);
      seen.addAll(g.seen);
    case hearts.Hearts():
      hands.addAll(g.hands);
      seen.addAll(g.seen);
    case Blitz():
      hands.addAll(g.hands);
      deck.addAll(g.drawPile);
      for (final c in g.castles) {
        deck.addAll([
          for (final x in c)
            if (!x.faceUp) x.card,
        ]);
      }
      seen.addAll(g.discard);
      // Shuffled back in: any of them has been seen once.
      if (g.events.any((e) => e is Reshuffled)) return const [];
  }
  return [
    for (final (p, h) in hands.indexed)
      for (final c in h)
        if (!seen.contains(c)) (p, c),
    for (final c in deck)
      if (!seen.contains(c)) (-1, c),
  ];
}

// --- The same game on a phone -----------------------------------------------------

/// Plays a game out, and after each move plays it on phones that have only
/// the public state and their own part: each must show the referee's table,
/// face down where it can't see.
void _twins(SeededCardGame<Object> rules, int n, Random rng, Doc options) {
  var state = rules.start(
    n,
    rng,
    first: rng.nextInt(n),
    humans: {for (var i = 0; i < n; i++) i},
    options: options,
  );
  while (rules.order(state) == null) {
    state = rules.play(state, rules.turn(state)!, {'kind': 'partner', 'want': -1});
  }
  // Every position's phone, and a watcher's (null).
  final phones = [for (var p = 0; p < n; p++) _Phone(rules, p), _Phone(rules, null)];
  for (var i = 0; i < 5000; i++) {
    final json = jsonDecode(jsonEncode(rules.public(state))) as Doc;
    for (final phone in phones) {
      final p = phone.me;
      final mine = p == null ? null : rules.private(state, rules.order(state)![p]);
      phone.follow(json, mine);
      _same(rules.replay(state)!, phone.game, p);
    }
    final t = rules.turn(state);
    if (t == null) return;
    state = rules.play(state, t, rules.autoMove(state, t, rng));
  }
  fail('never ended');
}

/// One phone's table, kept going move by move.
class _Phone {
  _Phone(this.rules, this.me);
  final SeededCardGame<Object> rules;
  final int? me;
  late final veil = Veil.phone(me: me);
  late final Object game;
  var _at = -1;

  void follow(Doc state, Doc? mine) {
    veil.mine = [for (final c in (mine?['cards'] as List?) ?? const []) PlayingCard.parse('$c')];
    if (_at < 0) {
      veil.read(state['open']! as Map);
      game = rules.deal(state, Random(0), veil);
      _at = 0;
    }
    final moves = (state['moves']! as List).cast<Map<String, Object?>>();
    for (; _at < moves.length; _at++) {
      final m = moves[_at];
      rules.settle(game);
      veil.read(m);
      _apply(game, m['p']! as int, m, me: me, passed: (mine?['passed'] as List?) ?? const []);
    }
    rules.settle(game);
  }
}

/// A move from the log on a phone's table, as the app's controllers play it.
void _apply(Object g, int p, Doc m, {int? me, List<Object?> passed = const []}) {
  PlayingCard card() => PlayingCard.parse('${m['card']}');
  switch ((g, m['kind'])) {
    case (final eights.CrazyEights g, 'play'):
      final c = card();
      final suit = m['suit'] is int ? Suit.values[m['suit']! as int] : null;
      g.play(p, c, chose: c.rank == 8 ? (suit ?? c.suit) : null);
    case (final eights.CrazyEights g, 'draw'):
      g.draw(p);
    case (final eights.CrazyEights g, 'pass'):
      g.pass(p);
    case (final GoFish g, 'ask'):
      g.ask(p, m['target']! as int, m['rank']! as int);
    case (final GoFish g, 'fish'):
      g.fish(p);
    case (final spades.Spades g, 'draw'):
      g.draw(p, keep: m['keep'] == true);
    case (final spades.Spades g, 'bid'):
      g.bid(p, m['tricks']! as int);
    case (final spades.Spades g, 'play'):
      g.play(p, card());
    case (final hearts.Hearts g, 'play'):
      g.play(p, card());
    case (final hearts.Hearts g, 'swap'):
      expect(m['cards'], isNull, reason: 'the log names nobody\'s pass');
      g.swap([
        if (g.passBy != 0)
          for (var q = 0; q < g.players; q++)
            q == me
                ? PlayingCard.parseAll('${passed[g.handNumber - 1]}')
                : List.filled(3, PlayingCard.hidden),
      ]);
    case (final Blitz g, _):
      final move = blitzMoveFromJson(m);
      if (!g.reveals(move)) {
        // Played on your own phone the moment you tap: nothing to be told.
        expect([m['up'], m['say'], (m['to'] as Map?)?['$p']], everyElement(isNull));
      }
      g.apply(move);
    default:
      fail('no such move: $m');
  }
}

String _cards(Iterable<PlayingCard> c) => ([for (final x in c) '$x']..sort()).join(' ');

/// [phone]'s table is [real]'s, as player [me] sees it.
void _same(Object real, Object phone, int? me) {
  void hands(List<List<PlayingCard>> a, List<List<PlayingCard>> b) {
    for (var p = 0; p < a.length; p++) {
      expect(b[p].length, a[p].length, reason: 'player $p\'s cards');
      if (p == me) {
        expect(_cards(b[p]), _cards(a[p]));
      } else {
        // What's named there has been seen, and is right.
        for (final c in b[p].where((c) => !c.isHidden)) {
          expect(a[p], contains(c));
        }
      }
    }
  }

  switch ((real, phone)) {
    case (final eights.CrazyEights a, final eights.CrazyEights b):
      hands(a.hands, b.hands);
      expect(b.drawPile.every((c) => c.isHidden), isTrue);
      expect(b.hands.indexed.where((h) => h.$1 != me).expand((h) => h.$2).every((c) => c.isHidden), isTrue);
      expect(
        (b.top, b.suit, b.turn, b.winner, b.drawPile.length, b.drawn != null, b.events.length),
        (a.top, a.suit, a.turn, a.winner, a.drawPile.length, a.drawn != null, a.events.length),
      );
    case (final GoFish a, final GoFish b):
      hands(a.hands, b.hands);
      expect(
        (b.turn, b.mustFish, b.pond.length, '${b.books}', '${b.winners}', b.events.length),
        (a.turn, a.mustFish, a.pond.length, '${a.books}', '${a.winners}', a.events.length),
      );
    case (final spades.Spades a, final spades.Spades b):
      hands(a.hands, b.hands);
      expect(
        (
          b.turn,
          b.phase,
          '${b.trick}',
          '${b.scores}',
          '${b.bids}',
          b.stock.length,
          b.winner,
          b.events.length,
        ),
        (
          a.turn,
          a.phase,
          '${a.trick}',
          '${a.scores}',
          '${a.bids}',
          a.stock.length,
          a.winner,
          a.events.length,
        ),
      );
    case (final hearts.Hearts a, final hearts.Hearts b):
      hands(a.hands, b.hands);
      expect(b.hands.indexed.where((h) => h.$1 != me).expand((h) => h.$2).every((c) => c.isHidden), isTrue);
      if (me != null) {
        expect(
          (_cards(b.passed[me]), _cards(b.received[me])),
          (_cards(a.passed[me]), _cards(a.received[me])),
        );
      }
      expect(
        (b.turn, b.phase, '${b.trick}', '${b.scores}', '${b.taken}', '${b.winners}', b.events.length),
        (a.turn, a.phase, '${a.trick}', '${a.scores}', '${a.taken}', '${a.winners}', a.events.length),
      );
    case (final Blitz a, final Blitz b):
      hands(a.hands, b.hands);
      for (final (p, c) in a.castles.indexed) {
        expect(
          [for (final x in b.castles[p]) x.faceUp ? '${x.card}' : (x.card.isHidden ? '-' : 'seen')],
          [for (final x in c) x.faceUp ? '${x.card}' : '-'],
        );
      }
      expect(
        (b.turn, b.winner, '${b.places}', b.drawPile.length, b.discard.length, b.pairUsed, b.events.length),
        (a.turn, a.winner, '${a.places}', a.drawPile.length, a.discard.length, a.pairUsed, a.events.length),
      );
    default:
      fail('no such pair');
  }
}

/// Every seed anywhere in [doc], as text.
void _seeds(Object? doc, Set<String> out) {
  if (doc is Map) {
    for (final e in doc.entries) {
      if (e.key == 'seed' && e.value is int && (e.value! as int) > 9999) out.add('${e.value}');
      _seeds(e.value, out);
    }
  } else if (doc is List) {
    for (final x in doc) {
      _seeds(x, out);
    }
  }
}
