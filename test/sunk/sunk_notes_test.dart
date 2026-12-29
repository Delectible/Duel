import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/sunk/sunk_notes.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:flutter_test/flutter_test.dart';

SunkCard t(int v) => SunkCard(SunkKind.treasure, v);

/// [top] first off the sea (the first is the drift).
SunkGame game(List<SunkCard> top) => SunkGame(players: 2, sea: [...top.reversed])..begin();

void main() {
  test('a sinking, an early surface, Spare Air and a full haul', () {
    final g = game([t(5), t(5), t(3), t(5)]);
    g.dive(0); // a 5 (the drift's a 5 too): kept
    g.dive(1); // a 3, or the drift's 5: the 3
    g.pick(1, fromDrift: false);
    g.dive(0); // a 5, drift a 5: sunk
    g.surface(1); // up with the 3
    final tr = sunkTraits(g);
    expect(tr[0], containsPair('busts', 1));
    expect(tr[0], containsPair('lost', 5));
    expect(tr[0], containsPair('draws', 2));
    expect(tr[0], containsPair('dives', 1));
    expect(tr[1], containsPair('surfaced', 1));
    expect(tr[1], containsPair('banked', 3));
    expect(tr[1], containsPair('early', 1));
    expect(tr[1], containsPair('choices', 1));

    // Player 0 comes straight up; player 1 keeps Spare Air, is saved by it,
    // then six different treasures bring them up with a haul.
    final h = game([t(1), const SunkCard(SunkKind.air), t(1), t(2), t(3), t(4), t(5), t(6)]);
    h.surface(0);
    for (var k = 0; k < 7 && h.diving(1); k++) {
      h.dive(1);
      if (h.offer != null) h.pick(1, fromDrift: h.offer!.kind != SunkKind.air);
    }
    final hr = sunkTraits(h);
    expect(hr[1], containsPair('hauls', 1));
    expect(hr[1]['busts'], isNull);
    expect(hr[1]['bestBank'], h.scores[1]);
    expect(hr[1]['score'], h.scores[1]);
    expect(hr[1]['goodBanks'], 1);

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
    expect(feats, contains('sunk.haul'));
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
      containsAll(['Keep the card with fewer twins', 'Don\'t gamble a big bag', 'Count the sea']),
    );
    expect(notes.notes(reckless, players: 3), containsAll(['Sinks a lot', 'Dives deep']));
    final timid = {'games': 1, 'dives': 5, 'early': 4, 'surfaced': 5, 'banked': 30, 'draws': 8};
    expect(
      notes.tips(timid, players: 3, won: false).map((c) => c.title),
      contains('Dive while the drift fits'),
    );
    expect(notes.notes(timid, players: 3), contains('Surfaces early'));
  });
}
