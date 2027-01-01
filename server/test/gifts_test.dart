import 'dart:math';

import 'package:duel_engine/shop_prices.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Presents between friends: paid by the giver, kept by the receiver, and
/// never a way to move pips.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.17.0');
  const sam = Player(uid: 'sam', name: 'Sam', version: '1.17.0');
  late MemoryStore memory;
  late FakePusher pusher;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 26, 12);

  setUp(() async {
    now = DateTime.utc(2026, 12, 26, 12);
    memory = MemoryStore();
    pusher = FakePusher();
    ref = Referee(
      Outbox(memory, pusher, clock: () => now),
      rng: Random(3),
      clock: () => now,
    );
    for (final p in [luca, sam]) {
      await ref.hello(p, {
        'name': p.name,
        'version': '1.17.0',
        'platform': 'android',
        'installId': 'phone-${p.uid}',
        'fcm': 'tok-${p.uid}',
        'away': true,
      });
      await ref.wallet(p, carry: 5000);
    }
    await ref.addFriend(luca, code: '${memory.docs['players/sam']!['friendCode']}');
    pusher.sent.clear();
  });

  int pips(String uid) => memory.docs['wallets/$uid']!['balance']! as int;
  Map<Object?, Object?> waiting(String uid) => (memory.docs['players/$uid']!['gifts'] as Map?) ?? const {};
  Matcher refused(int code) => throwsA(isA<RefereeError>().having((e) => e.status, 'status', code));

  test('paid once, told, waiting on the friend\'s own document, then theirs', () async {
    final cost = shopPrices['dice.gold']!;
    final r = await ref.sendGift(luca, to: 'sam', item: 'dice.gold', id: 'gift-0001');
    expect((r['wallet']! as Map)['balance'], 5000 - cost);
    // No answer came: sent again, paid once.
    await ref.sendGift(luca, to: 'sam', item: 'dice.gold', id: 'gift-0001');
    expect(pips('luca'), 5000 - cost);
    expect(waiting('sam'), hasLength(1));
    expect((waiting('sam')['gift-0001']! as Map)['name'], 'Luca');
    expect(pusher.sent.single.push.title, 'A present from Luca');
    expect(pusher.sent.single.push.data['kind'], 'gift');
    // Saying hello keeps it.
    await ref.hello(sam, {'name': 'Sam', 'installId': 'phone-sam', 'away': false});
    expect(waiting('sam'), hasLength(1));

    expect(await ref.takeGift(sam, 'gift-0001'), {'taken': true});
    expect(memory.docs['players/sam']!.containsKey('gifts'), isFalse);
    expect(await ref.takeGift(sam, 'gift-0001', had: true), {'taken': false});
    expect(pips('luca'), 5000 - cost);
    expect(pips('sam'), 5000);
  });

  test('no answer came just before midnight: sent again just after, paid once', () async {
    now = DateTime.utc(2026, 12, 26, 23, 59, 58);
    await ref.sendGift(luca, to: 'sam', item: 'dice.gold', id: 'gift-0001');
    final left = pips('luca');
    now = DateTime.utc(2026, 12, 27, 0, 0, 3);
    await ref.sendGift(luca, to: 'sam', item: 'dice.gold', id: 'gift-0001');
    expect(pips('luca'), left);
  });

  test('had it already: the pips go back to the giver, never to the receiver', () async {
    await ref.sendGift(luca, to: 'sam', item: 'hat.crown', id: 'gift-0002');
    pusher.sent.clear();
    await ref.takeGift(sam, 'gift-0002', had: true);
    expect(pips('luca'), 5000);
    expect(pips('sam'), 5000);
    expect(pusher.sent.single.push.uid, 'luca');
  });

  test('only friends, only what\'s sold, only with the pips, ten a day', () async {
    await expectLater(ref.sendGift(luca, to: 'eve', item: 'hat.crown', id: 'gift-0003'), refused(403));
    await expectLater(ref.sendGift(luca, to: 'sam', item: 'hat.none', id: 'gift-0004'), refused(400));
    await expectLater(ref.sendGift(luca, to: 'sam', item: 'play.extra_hard', id: 'gift-0005'), refused(400));
    await expectLater(ref.sendGift(luca, to: 'sam', item: 'hat.crown', id: 'no/pe'), refused(400));
    for (var i = 0; i < Gifts.maxADay; i++) {
      await ref.sendGift(luca, to: 'sam', item: 'extra.tear', id: 'gift-a-day-$i');
    }
    await expectLater(ref.sendGift(luca, to: 'sam', item: 'extra.tear', id: 'gift-one-more'), refused(409));
    now = now.add(const Duration(days: 1));
    await ref.sendGift(luca, to: 'sam', item: 'extra.tear', id: 'gift-tomorrow');
    await ref.wallet(luca, id: 'lost-it-all', delta: -pips('luca'));
    await expectLater(ref.sendGift(luca, to: 'sam', item: 'extra.tear', id: 'gift-broke'), refused(409));
    // They delete their data: the presents stay, from nobody.
    await ref.deleteMe(luca);
    expect(waiting('sam').values.map((g) => (g! as Map)['name']).toSet(), {'A friend'});
    expect('${memory.docs['players/sam']}', isNot(contains('luca')));
  });

  test('off the list: no more', () async {
    await ref.removeFriend(sam, 'luca');
    await expectLater(ref.sendGift(luca, to: 'sam', item: 'extra.tear', id: 'gift-stranger'), refused(403));
  });
}
