import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/account/stake.dart';
import 'package:duel/core/sound/sound.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('money: free wins nothing; a win pays stake x opponents x rate; a loss costs the stake', () {
    final a = Account();
    expect(a.balance, 100);
    StakeTicket game(int stake, {int opponents = 3, Difficulty d = Difficulty.normal}) =>
        StakeTicket(account: a, gameId: 'g', stake: a.placeStake(stake), opponents: opponents, difficulty: d);
    final free = game(0)..settle(Outcome.win);
    expect(free.result, 0);
    expect(a.balance, 100);
    final win = game(10);
    expect(a.balance, 90, reason: 'the stake is taken at the start');
    win.settle(Outcome.win);
    expect(a.balance, 137);
    expect(win.result, 37, reason: '10 x 3 x 1.25');
    game(10, d: Difficulty.easy).settle(Outcome.win); // x0.6: +18
    expect(a.balance, 155);
    game(10, opponents: 1, d: Difficulty.hard).settle(Outcome.win); // x1.75: +17
    expect(a.balance, 172);
    game(20).settle(Outcome.loss);
    expect(a.balance, 152);
    game(20).settle(Outcome.tie);
    expect(a.balance, 152);
    final s = a.stats('g');
    expect([s.played, s.won, s.lost, s.tied, s.net], [6, 4, 1, 1, 52]);
  });

  test("out of money: stake 1 on credit, debt is paid off by winnings", () {
    final a = Account();
    a.placeStake(100);
    a.settle(gameId: 'g', stake: 100, outcome: Outcome.loss, opponents: 1, difficulty: Difficulty.normal);
    expect(a.balance, 0);
    expect(a.maxStake, 1);
    expect(a.placeStake(50), 1, reason: 'capped at 1 on credit');
    expect(a.balance, -1);
    expect(a.inDebt, isTrue);
    a.settle(gameId: 'g', stake: 1, outcome: Outcome.loss, opponents: 1, difficulty: Difficulty.normal);
    a.placeStake(1);
    expect(a.balance, -2);
    a.settle(gameId: 'g', stake: 1, outcome: Outcome.win, opponents: 3, difficulty: Difficulty.normal);
    expect(a.balance, 2, reason: 'stake back + 3 pays off the debt');
  });

  test('leaving early forfeits once; settling twice does nothing', () {
    final a = Account();
    final t = StakeTicket(
      account: a,
      gameId: 'g',
      stake: a.placeStake(10),
      opponents: 1,
      difficulty: Difficulty.normal,
    );
    t.forfeit();
    t.settle(Outcome.win);
    expect(a.balance, 90);
    expect(a.stats('g').lost, 1);
  });

  test('everything is saved and comes back', () {
    final store = MemoryStore();
    final a = Account(store: store)
      ..name = 'Luca'
      ..avatar = _face
      ..currency = CurrencyChoice.eur
      ..theme = ThemeChoice.dark
      ..sound = false
      ..volume = 0.3
      ..music = Track.tiki
      ..musicVolume = 0.2;
    a.placeStake(10);
    a.settle(gameId: 'gofish', stake: 10, outcome: Outcome.win, opponents: 2, difficulty: Difficulty.hard);
    final b = Account(store: store);
    expect(b.name, 'Luca');
    expect(b.avatar, _face);
    expect(b.currency, CurrencyChoice.eur);
    expect(b.theme, ThemeChoice.dark);
    expect((b.sound, b.volume), (false, 0.3));
    expect(Account().sound, isTrue, reason: 'sound is on by default');
    expect((b.music, b.musicVolume), (Track.tiki, 0.2));
    final c = Account(store: store)..music = null;
    expect(Account(store: store).music, isNull, reason: 'music off is kept');
    expect(c.music, isNull);
    expect(b.balance, 135);
    expect(b.stats('gofish').won, 1);
    expect(b.money(-1240), '−€1,240');
    expect(CurrencyChoice.pips.format(1), '1 pip');
    expect(CurrencyChoice.pips.format(1240), '1,240 pips');
  });

  test('faces saved by older versions come back', () {
    final old = Avatar.fromJson({'color': 'lilac', 'shape': 'egg', 'face': 'cool', 'hat': 'crown'});
    expect(
      old,
      const Avatar(
        color: AvatarColor.lilac,
        shape: HeadShape.egg,
        mouth: Mouth.flat,
        hat: Hat.crown,
        extra: Extra.shades,
      ),
    );
    expect(_face.toJson()['face'], 'smile', reason: 'older apps get the nearest old face');
    expect(Avatar.fromJson(_face.toJson()), _face);
  });

  test('online bots get the same face from their name on every phone', () {
    expect(Avatar.forName('Waffles'), Avatar.forName('Waffles'));
    expect(Avatar.forName('Waffles'), isNot(Avatar.forName('Pickle')));
  });

  test('quick stakes follow your last three: a round number under the average, and double', () {
    final a = Account()..setBalance(100000);
    expect(a.stakeSuggestions, (10, 20));
    for (final s in [200, 300, 250]) {
      a.placeStake(s);
    }
    expect(a.stakeSuggestions, (200, 400));
    for (final s in [10, 12, 9]) {
      a.placeStake(s);
    }
    expect(a.stakeSuggestions, (10, 20));
    for (final s in [40, 30, 20]) {
      a.placeStake(s);
    }
    expect(a.stakeSuggestions, (25, 50));
    expect(Account.roundStake(1700), 2000);
    expect(Account.roundStake(4.1), 5);
  });
}

const _face = Avatar(
  color: AvatarColor.lilac,
  shape: HeadShape.egg,
  eyes: Eyes.hearts,
  nose: Nose.clown,
  mouth: Mouth.laugh,
  hat: Hat.viking,
  extra: Extra.monocle,
);
