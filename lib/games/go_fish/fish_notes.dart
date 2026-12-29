import 'dart:math';

import 'package:duel_engine/go_fish/go_fish.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Go Fish, all from what the table saw:
/// asks, catches (asks that got cards) and cards caught, misses ("go
/// fish"), lucky draws, books, asks of the player holding the most cards
/// ('bigAsks'), asks for a rank the target had asked for themselves
/// ('reads', caught: 'readHits'), and asks for a rank the target had just
/// said they lacked and hadn't drawn since ('deadAsks'). Also the most
/// catches in a row in one turn ('catchRun'), three cards caught at once
/// ('threes'), and how many books clear of the next best ('ahead').
List<Traits> fishTraits(GoFish g) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  // Hand sizes as dealt: the ones now, less everything since.
  final size = [for (final h in g.hands) h.length];
  for (final e in g.events) {
    switch (e) {
      case Asked(:final player, :final target, :final given):
        size[player] -= given;
        size[target] += given;
      case Fished(:final player):
        size[player]--;
      case Booked(:final player):
        size[player] += 4;
      case SatOut() || GameEnded():
        break;
    }
  }
  // Ranks each player showed they hold (by asking) / said they lack.
  final holds = [for (var p = 0; p < n; p++) <int>{}];
  final lacks = [for (var p = 0; p < n; p++) <int>{}];
  var run = 0;
  for (final e in g.events) {
    switch (e) {
      case Asked(:final player, :final target, :final rank, :final given):
        add(player, 'asks');
        run = given > 0 ? run + 1 : 0;
        t[player]['catchRun'] = max(t[player]['catchRun'] ?? 0, run);
        if (given == 3) add(player, 'threes');
        final most = [
          for (var q = 0; q < n; q++)
            if (q != player) size[q],
        ].fold(0, (a, b) => a > b ? a : b);
        if (size[target] == most) add(player, 'bigAsks');
        if (holds[target].contains(rank)) {
          add(player, 'reads');
          if (given > 0) add(player, 'readHits');
        }
        if (lacks[target].contains(rank)) add(player, 'deadAsks');
        if (given > 0) {
          add(player, 'catches');
          add(player, 'caught', given);
          add(target, 'gave', given);
          holds[target].remove(rank);
        } else {
          add(player, 'misses');
          lacks[target].add(rank);
        }
        holds[player].add(rank);
        lacks[player].remove(rank);
        size[player] += given;
        size[target] -= given;
      case Fished(:final player, :final lucky):
        run = 0;
        if (lucky) add(player, 'lucky');
        size[player]++;
        lacks[player].clear();
      case Booked(:final player, :final rank):
        size[player] -= 4;
        holds[player].remove(rank);
      case SatOut() || GameEnded():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['books'] = g.books[p].length;
    t[p]['games'] = 1;
    final next = [
      for (var q = 0; q < n; q++)
        if (q != p) g.books[q].length,
    ].reduce(max);
    t[p]['ahead'] = max(0, g.books[p].length - next);
    if (g.winners?.contains(p) ?? false) t[p]['wins'] = 1;
  }
  return t;
}

class FishNotes extends GameNotes {
  const FishNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final asks = t['asks'] ?? 0;
    if (asks < 4) return const [];
    final games = t['games'] ?? 1, catches = t['catches'] ?? 0, misses = t['misses'] ?? 0;
    final reads = t['reads'] ?? 0, dead = t['deadAsks'] ?? 0, lucky = t['lucky'] ?? 0;
    final books = t['books'] ?? 0;
    return [
      if (reads >= games && reads >= asks * 0.25) 'Remembers who asked for what',
      if (dead >= games && dead >= asks * 0.15) 'Forgets who said go fish',
      if (books >= games * 13 * 1.4 / players) 'Makes a lot of books',
      if (catches >= asks * 0.55) 'Lands a lot of asks',
      if (misses >= asks * 0.7) 'Goes fishing a lot',
      if (lucky >= 2 && lucky >= misses * 0.3) 'Lucky in the pond',
      if ((t['bigAsks'] ?? 0) >= asks * 0.8 && players > 2) 'Asks whoever holds the most',
      if (games >= 3 && (t['wins'] ?? 0) * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final asks = t['asks'] ?? 0;
    if (asks < 3) return const [];
    final reads = t['reads'] ?? 0, readHits = t['readHits'] ?? 0, dead = t['deadAsks'] ?? 0;
    final catches = t['catches'] ?? 0, games = t['games'] ?? 1;
    return [
      if (readHits > 0)
        CoachTip(
          'Good memory',
          'You caught cards $readHits ${readHits == 1 ? 'time' : 'times'} by asking for a rank the other '
              'player had asked for. That\'s the surest ask there is.',
          good: true,
        )
      else if (reads == 0)
        const CoachTip(
          'Remember the asks',
          'Someone who asks for 7s holds at least one 7. If you hold a 7 too, ask them for it on your '
              'turn: it\'s the surest catch in the game.',
        ),
      if (dead > 0)
        CoachTip(
          'Don\'t ask twice',
          'You asked $dead ${dead == 1 ? 'time' : 'times'} for a rank that player had just said they didn\'t '
              'have. Until they draw a card it still isn\'t there: ask someone else.',
        ),
      if (players > 2 && (t['bigAsks'] ?? 0) < asks * 0.5)
        const CoachTip(
          'Ask the big hands',
          'With nothing else to go on, ask whoever holds the most cards: more cards, more chance they '
              'have yours.',
        ),
      if (catches < asks * 0.3 && asks >= 6)
        const CoachTip(
          'Your asks tell',
          'Every ask shows the table a rank you hold, and they\'ll come for it. Ask for the ranks you hold '
              'two or three of: one catch makes a book before anyone can take them.',
        ),
      if (won && games == 1) const CoachTip('Most books', 'More books than anyone: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => [
    const Measure(
      'catch',
      'Asks that got cards',
      of: ['catches'],
      per: ['asks'],
      low: 0.3,
      least: 6,
      tooLow: Fix('Your asks tell', 'Ask for a rank you already hold two or three of.'),
    ),
    const Measure(
      'reads',
      'Asks from memory',
      of: ['reads'],
      per: ['asks'],
      low: 0.1,
      least: 6,
      weight: 1.2,
      tooLow: Fix('Remember the asks', 'Pick one player and remember every rank they ask for.'),
    ),
    const Measure(
      'dead',
      'Asks you knew would miss',
      of: ['deadAsks'],
      per: ['asks'],
      high: 0.05,
      least: 5,
      tooHigh: Fix('Don\'t ask twice', 'After a "go fish", ask someone else for that rank next time.'),
    ),
    if (players > 2)
      const Measure(
        'most',
        'Asks to the biggest hand',
        of: ['bigAsks'],
        per: ['asks'],
        low: 0.5,
        least: 5,
        weight: 0.5,
        tooLow: Fix('Ask the big hands', 'With no better idea, ask whoever holds the most cards.'),
      ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.total('Make 3 books', 'books', 3),
      Tasks.total('Get cards from 5 asks', 'catches', 5),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Get three cards from one ask', 'threes', 1),
      Tasks.total('Get a card by asking for what they asked for, 3 times', 'readHits', 3),
    ],
    [
      Tasks.win('Win 2 games', 2),
      Tasks.inOne('Make 4 books in one game', 'books', 4),
      Tasks.inOne('Get cards from three asks in a row', 'catchRun', 3),
    ],
    [
      Tasks.winAt('Win 2 games against Normal bots or better', 1, 2),
      Tasks.games(
        'Get cards from half your asks in one game',
        (g, t) => (t['catches'] ?? 0) * 2 >= (t['asks'] ?? 0),
      ),
      Tasks.inOne('Three times in one game, get what they had asked for', 'readHits', 3, times: 2),
    ],
    [
      Tasks.winAt('Win 4 games against Normal bots or better', 1, 4),
      Tasks.total('Get three cards from one ask, 8 times', 'threes', 8),
      Tasks.games(
        'Win 3 games without asking again for what they just didn\'t have',
        (g, t) => g.youWon && (t['deadAsks'] ?? 0) == 0,
        n: 3,
      ),
    ],
    [
      Tasks.winAt('Win 3 games against Hard bots or better', 2, 3),
      Tasks.inOne('Make 5 books in one game', 'books', 5, times: 2),
      Tasks.inOne('Five times in one game, get what they had asked for', 'readHits', 5, times: 2),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Normal bots or better', 2, level: 1),
      Tasks.inOne('Get cards from four asks in a row', 'catchRun', 4),
      Tasks.games('Win a game by 2 books or more', (g, t) => g.youWon && (t['ahead'] ?? 0) >= 2),
    ],
    [
      Tasks.winAt('Win 6 games against Hard bots or better', 2, 6),
      Tasks.games(
        'Make 6 books in one game against Hard bots or better',
        (g, t) => Tasks.against(g, 2) && (t['books'] ?? 0) >= 6,
      ),
      Tasks.games(
        'Win 2 games with cards from more than half your asks',
        (g, t) => g.youWon && (t['catches'] ?? 0) * 2 > (t['asks'] ?? 0),
        n: 2,
      ),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Hard bots or better', 2, level: 2),
      Tasks.games(
        'Win by 3 books against Hard bots or better',
        (g, t) => Tasks.beat(g, 2) && (t['ahead'] ?? 0) >= 3,
      ),
      Tasks.inOne('Seven times in one game, get what they had asked for', 'readHits', 7, times: 2),
    ],
    [
      Tasks.winsInARow('Win three games in a row against Hard bots or better', 3, level: 2),
      Tasks.games(
        'Make 7 books in one game against three or more',
        (g, t) => g.size >= 4 && (t['books'] ?? 0) >= 7,
      ),
      Tasks.inOne('Get cards from five asks in a row', 'catchRun', 5),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.memory',
      'Elephant memory',
      'Catch cards three times in one game by asking for a rank the other player asked for.',
      75,
      (g, _) => (g.you!.traits['readHits'] ?? 0) >= 3,
    ),
    GameFeat(
      '$gameId.seven',
      'Lion\'s share',
      'Make seven books in one game.',
      100,
      (g, _) => (g.you!.traits['books'] ?? 0) >= 7,
    ),
    GameFeat(
      '$gameId.lucky',
      'Lucky fisher',
      'Draw the card you asked for three times in one game.',
      50,
      (g, _) => (g.you!.traits['lucky'] ?? 0) >= 3,
    ),
  ];
}
