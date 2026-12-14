import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/sunk/sunk_notes.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:flutter_test/flutter_test.dart';

SunkCard t(int v) => SunkCard(SunkKind.treasure, v);

void main() {
  test('a bust, an early surface, Spare Air and a full haul', () {
    // The top of the sea is the last card.
    final draws = [t(5), t(3), t(5)];
    final g = SunkGame(players: 2, sea: draws.reversed.toList(), first: 0);
    g.draw(0); // a 5
    g.draw(1); // a 3
    g.draw(0); // another 5: sunk
    g.surface(1); // up with the 3
    final tr = sunkTraits(g);
    expect(tr[0], containsPair('busts', 1));
    expect(tr[0], containsPair('lost', 5));
    expect(tr[0], containsPair('draws', 2));
    expect(tr[0], containsPair('dives', 1));
    expect(tr[1], containsPair('surfaced', 1));
    expect(tr[1], containsPair('banked', 3));
    expect(tr[1], containsPair('early', 1));

    // Player 0 comes straight up; Spare Air saves player 1, then six
    // different treasures bring them up with a haul.
    final sea = [const SunkCard(SunkKind.air), t(1), t(1), t(2), t(3), t(4), t(5), t(6)];
    final h = SunkGame(players: 2, sea: sea.reversed.toList(), first: 0);
    h.surface(0);
    for (var k = 0; k < sea.length; k++) {
      h.draw(1);
    }
    final hr = sunkTraits(h);
    expect(hr[1], containsPair('saved', 1));
    expect(hr[1], containsPair('hauls', 1));
    expect(hr[1], containsPair('deep', 2), reason: 'draws with 4+ in the bag, the Spare Air gone');
    expect(hr[1]['busts'], isNull);

    // Rejoined online: events before catching up count too.
    final before = [...h.events];
    h.events.clear();
    expect(sunkTraits(h, before: before)[1], hr[1]);

    const notes = SunkNotes();
    final recap = GameRecap(
      gameId: 'sunk',
      title: 'Sunk',
      notes: notes,
      players: [RecapPlayer(who: const Persona.you(), place: 1, traits: hr[1], you: true, bot: false)],
    );
    final feats = {
      for (final f in notes.feats('sunk'))
        if (f.check(recap, PlayRecord())) f.id,
    };
    expect(feats, containsAll(['sunk.haul', 'sunk.dry']));
  });

  test('tips from a reckless diver and a timid one', () {
    const notes = SunkNotes();
    final reckless = {
      'games': 1,
      'dives': 4,
      'busts': 3,
      'bigBusts': 1,
      'lost': 50,
      'banked': 20,
      'draws': 20,
    };
    expect(
      notes.tips(reckless, players: 3, won: false).map((c) => c.title),
      containsAll(['Bank when the risk passes the haul', 'Don\'t gamble a big bag', 'Count the sea']),
    );
    expect(notes.notes(reckless, players: 3), containsAll(['Sinks a lot', 'Dives deep']));
    final timid = {'games': 1, 'dives': 5, 'early': 4, 'surfaced': 5, 'banked': 30, 'draws': 8};
    expect(notes.tips(timid, players: 3, won: false).map((c) => c.title), contains('Dive a little deeper'));
    expect(notes.notes(timid, players: 3), contains('Surfaces early'));
  });
}
