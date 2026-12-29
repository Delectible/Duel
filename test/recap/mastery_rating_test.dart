import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/debug/developer.dart';
import 'package:duel/core/recap/mastery.dart';
import 'package:duel/core/recap/rating.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/core/store/gameplay.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

class _Notes extends GameNotes {
  const _Notes();

  @override
  List<String> notes(Traits t, {required int players}) => const [];

  @override
  List<CoachTip> tips(Traits you, {required int players, required bool won}) => const [];

  @override
  List<List<MasteryTask>> get mastery => [
    for (var i = 0; i < 10; i++)
      [Tasks.play('Play 2', 2), Tasks.win('Win 1', 1), Tasks.winsInARow('Win 2 in a row', 2)],
  ];
}

GameRecap _game({bool won = true, Difficulty d = Difficulty.hard}) => GameRecap(
  gameId: 'hearts',
  title: 'Hearts',
  difficulty: d,
  notes: const _Notes(),
  players: [
    RecapPlayer(who: const Persona.you(), place: won ? 1 : 4, line: '', you: true, bot: false),
    for (var i = 0; i < 3; i++)
      RecapPlayer(who: Persona.bot('B$i', Look.cap), place: won ? i + 2 : i + 1, line: ''),
  ],
);

void main() {
  final played = [
    for (final g in games)
      if (g.available && g.id != 'tourney') g,
  ];

  test('every game with a rank is in the catalog, and the other way round', () {
    expect(rankedGames.keys.toSet(), {for (final g in played) g.id});
  });

  test('mastery: ten layers of three tasks in every game, none twice', () {
    for (final g in played) {
      final all = g.notes!.mastery;
      expect(all.length, Mastery.layers, reason: g.id);
      for (final (i, l) in all.indexed) {
        expect(l.length, Mastery.tasks, reason: '${g.id} layer ${i + 1}');
        for (final t in l) {
          expect(t.text.length, lessThanOrEqualTo(64), reason: '${g.id}: ${t.text}');
          expect(t.need, greaterThan(0));
        }
      }
      final texts = [
        for (final l in all)
          for (final t in l) t.text,
      ];
      expect(texts.toSet().length, texts.length, reason: '${g.id}: the same task twice');
    }
  });

  test('a layer clears once its three are done, pays, and the next starts from nothing', () {
    final a = Account();
    final before = a.balance;
    final first = _game();
    a.recordGame(first);
    expect(first.mastery!.after, [1, 1, 1]);
    expect(first.mastery!.cleared, isFalse);
    // A loss starts the run over; what's done stays done.
    final lost = _game(won: false);
    a.recordGame(lost);
    expect(lost.mastery!.after, [2, 1, 0]);
    a.recordGame(_game());
    final last = _game();
    a.recordGame(last);
    expect(last.mastery!.cleared, isTrue);
    expect(a.balance, before + Mastery.rewards[0]);
    final m = a.notebook.record('hearts').mastery;
    expect(m.layer, 1);
    expect(m.done, [0, 0, 0]);
    // Written down once.
    a.recordGame(last);
    expect(a.notebook.record('hearts').played, 4);
  });

  test('beating strong bots climbs more than weak ones; losing to them costs less', () {
    int after({required bool won, required Difficulty d}) {
      final a = Account()..recordGame(_game(won: won, d: d));
      return a.notebook.record('hearts').rating.shown;
    }

    expect(after(won: true, d: Difficulty.hard), greaterThan(after(won: true, d: Difficulty.easy)));
    expect(after(won: false, d: Difficulty.hard), greaterThan(after(won: false, d: Difficulty.easy)));
    expect(after(won: true, d: Difficulty.easy), greaterThan(1000));
    expect(after(won: false, d: Difficulty.hard), lessThan(1000));
  });

  test('playing as well as a level settles at that level, in every game', () {
    for (final id in rankedGames.keys) {
      for (final d in Difficulty.values) {
        final r = Rating(), theirs = Ratings.bot(id, d).toDouble();
        for (var i = 0; i < 800; i++) {
          // Four as good as each other: every place as often.
          final place = (i * 7) % 4;
          Ratings.played(id, r, [for (var o = 0; o < 3; o++) (rating: theirs, score: o < place ? 0.0 : 1.0)]);
        }
        expect((r.value - theirs).abs(), lessThan(45), reason: '$id ${d.name}');
      }
    }
  });

  test('leaving a game that had got going costs rank; one that had not does not', () {
    final a = Account()..walkOut('hearts');
    final r = a.notebook.record('hearts').rating;
    expect(r.games, 0);
    a.saveBotGame({'game': 'hearts', 'opponents': 3, 'difficulty': 'easy', 'stake': 0});
    a.walkOut('hearts');
    expect(r.games, 1);
    expect(r.value, lessThan(1000));
  });

  test('rank and mastery are saved with the record', () {
    final a = Account();
    for (var i = 0; i < 5; i++) {
      a.recordGame(_game());
    }
    final was = a.notebook.record('hearts');
    final back = PlayRecord.fromJson(was.toJson());
    expect(back.rating.shown, was.rating.shown);
    expect(back.rating.past, was.rating.past);
    expect(back.mastery.layer, was.mastery.layer);
    expect(back.mastery.done, was.mastery.done);
    expect(was.mastery.layer, 2);
  });

  test('the store: conditions before pips, a secret until found, and the debug switch', () {
    final a = Account()..setBalance(150000);
    expect(a.meets(extraHard), isTrue);
    expect(a.buyGameplay(afterHours), isFalse);
    expect(a.buyGameplay(rankings), isFalse);
    expect(afterHours.before!(a), isNotNull);
    for (final id in rankedGames.keys) {
      a.notebook.record(id).hardWins = 1;
    }
    expect(a.buyGameplay(rankings), isTrue);
    expect(a.shownFace.containsKey('ranks'), isTrue);
    Developer.grantAll.value = true;
    addTearDown(() => Developer.grantAll.value = false);
    expect(a.buyGameplay(afterHours), isTrue);
    a.giveBack(afterHours);
    expect(a.hasAfterHours, isFalse);
  });

  test('ranks travel with the face, and nonsense is dropped', () {
    final f = Avatar.fromJson({
      ...const Avatar().toJson(),
      'ranks': {'hearts': 1240, 'bs': 'x', 'gops': 99999},
    });
    expect(f.ranks, {'hearts': 1240});
    expect(f, const Avatar());
    expect(f.toJson().containsKey('ranks'), isFalse);
  });
}
