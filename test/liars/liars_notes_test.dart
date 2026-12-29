import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/liars/liars_notes.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('traits from the cups as they came up: bluffs, bold bids, calls, spot on', () {
    final g = LiarsGame(players: 2, rules: const LiarsRules(dice: 2));
    g.roll([
      [2, 2],
      [3, 5],
    ]);
    g.raise(0, const LiarsBid(2, 2));
    g.raise(1, const LiarsBid(3, 2)); // no 2s, and more than it could expect
    g.challenge(0, LiarsCall.liar); // right: only two
    g.roll([
      [4, 6],
      [2],
    ]);
    g.raise(1, const LiarsBid(1, 6)); // no 6s
    g.challenge(0, LiarsCall.spotOn); // exactly one
    g.roll([
      [1, 1],
      [3],
    ]);
    g.raise(0, const LiarsBid(3, 3)); // two wild ones in hand
    g.challenge(1, LiarsCall.liar); // wrong: out
    expect(g.winner, 0);
    final t = liarsTraits(g);
    expect([t[0]['rounds'], t[0]['bids'], t[0]['bluffs'], t[0]['bold']], [3, 2, null, null]);
    expect(
      [t[0]['calls'], t[0]['callsRight'], t[0]['spotOns'], t[0]['spotOnsRight'], t[0]['lost']],
      [1, 1, 1, 1, null],
    );
    expect(
      [t[1]['bids'], t[1]['bluffs'], t[1]['bold'], t[1]['calledOn'], t[1]['caught'], t[1]['lost']],
      [2, 2, 1, 2, 1, 2],
    );
    expect(t[1]['callsRight'], isNull);
    // Both of theirs were called.
    expect(t[1]['bluffsSafe'], isNull);
    expect([t[0]['outs'], t[1]['outs'], t[0]['left'], t[0]['lastDie']], [1, null, 2, null]);
    expect(t[0]['wins'], 1);

    final recap = GameRecap(
      gameId: 'liars',
      title: 'Liar\'s Dice',
      notes: const LiarsNotes(),
      players: [
        RecapPlayer(who: const Persona.you(), place: 1, traits: t[0], you: true, bot: false),
        RecapPlayer(who: Persona.bot('Crumpet', Look.cap), place: 2, traits: t[1]),
      ],
    );
    final feats = {for (final f in const LiarsNotes().feats('liars')) f.id: f.check(recap, PlayRecord())};
    expect(feats, {'liars.spotOn': false, 'liars.flawless': true, 'liars.detector': false});
    expect(recap.notesOn(recap.players[1]), isEmpty, reason: 'two bids are too few to say');
    final twice = {for (final e in t[1].entries) e.key: e.value * 2};
    expect(
      const LiarsNotes().notes(twice, players: 2),
      containsAll(['Bluffs often', 'Pushes the count high']),
    );
    expect(recap.tips.map((c) => c.title), containsAll(['Spot on!', 'Last cup']));
  });
}
