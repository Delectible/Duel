import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';

import 'lounge_games.dart';

/// The Final Table: the secret last rung of the Boss Tables. It shows
/// nowhere until Madame Nine is beaten. Then all five bosses sit down
/// together against you, a little sharper than at their own tables. You
/// have to be the last one standing.
///
/// What makes it hard: every boss plays Hard with its leaks showing less,
/// they all use what they remember of you, and they sit down with more
/// chips than you ([bossStack]). On top of that they keep a truce. While three or more of them are left, they don't fight
/// each other: with you out of the hand (or all in) they check it down
/// together and save their chips for you. With two left, the truce is off.
abstract final class FinalTable {
  static const name = 'The Final Table';

  /// The record's name ([Account.rivalRecord]: your wins and losses here).
  static const record = 'Final Table';

  /// To sit down; winning pays [multiple] times it (all of it back).
  static const stake = 50000;
  static const multiple = 10;
  static int get prize => stake * multiple;

  /// The title a win earns (shown in the lounge).
  static const title = 'Boss of Bosses';

  /// The one-time tip once it unlocks ([Account.sawTip]).
  static const tip = 'poker.finale';

  /// Open once the whole ladder is beaten.
  static bool open(int bossesBeaten) => bossesBeaten >= Boss.ladder.length;

  /// The boss in [seat] (1 to 5, up the ladder).
  static Boss at(int seat) => Boss.ladder[seat - 1];

  /// How often each boss's habit shows here: the leaks (Lou's calls,
  /// Granny's never bluffing, the Captain's raises) much less than at
  /// their own tables, the strengths (the Mime's poker face, Madame's
  /// studying) more.
  static const _habit = [0.35, 0.3, 0.25, 0.8, 0.9];

  /// The chips each boss sits down with (you get the usual 1,500): the
  /// table is stacked against you, literally.
  static const bossStack = 2000;

  /// A boss as it plays here: Hard, whatever its rung (each still plays
  /// its own way), its habit subtler, and everything it remembers of you
  /// put to use.
  static PokerBot bot(Boss b, Random rng, ReadMemory? memory) => PokerBot(
    style: b.rival.style,
    difficulty: Difficulty.hard,
    rng: rng,
    quirk: b.quirk,
    quirkStrength: _habit[b.rung],
    memory: memory,
    memoryWeight: 1,
  );

  /// The truce holds while this many bosses (or more) are left.
  static const truceUntil = 3;

  /// A boss's [move] under the truce. With you out of the hand ([youIn]
  /// false) a bet or raise into another boss mostly becomes a check or
  /// call ([roll] 0..1); with you all in ([youAllIn]) always: they check
  /// it down. Going all in itself ([shove]) is never held back, and with
  /// you in the hand with chips behind it's poker as usual.
  static Move truced(
    Move move, {
    required bool youIn,
    required bool youAllIn,
    required bool shove,
    required int toCall,
    required double roll,
  }) {
    if (move.kind != MoveKind.raise || shove || (youIn && !youAllIn)) return move;
    if (!youAllIn && roll > 0.85) return move;
    return toCall == 0 ? const Move.check() : const Move.call();
  }

  /// The ominous note once it unlocks.
  static const unlocked =
      "You've beaten all the bosses! This has never happened before. They aren't too happy about it…";

  // --- What they say. Lines are (seat, words): seat 1 Lou .. 5 Madame. ----

  static const lou = 1, granny = 2, chaos = 3, mime = 4, madame = 5;

  /// The opening, by how it's gone here before ([wins], [losses]).
  static List<(int, String)> intro(int wins, int losses, {String? remembered}) {
    if (wins > 0) {
      return [
        (madame, 'The champion returns. We have not forgotten.'),
        (lou, 'Lady Luck owes us one, partner.'),
        (granny, 'No biscuits for you this time, dear.'),
        (chaos, 'REVENGE! SWEET, SALTY REVENGE!'),
        (mime, '… (draws a target on the felt, points at you)'),
        (madame, ['Deal.', ?remembered].join(' ')),
      ];
    }
    if (losses > 0) {
      final tries = losses + 1;
      return [
        (madame, 'Back again. Attempt number $tries. We keep notes.'),
        (lou, losses == 1 ? "Couldn't stay away, huh?" : 'Here we go again, partner!'),
        (granny, 'I saved you a biscuit, dear. Same as last time.'),
        (chaos, 'THE CHALLENGER RETURNS! TO THE PLANK!'),
        (mime, '… (counts on fingers: $losses, then shakes head)'),
        (madame, ['Sit. We know how this ends.', ?remembered].join(' ')),
      ];
    }
    return [
      (madame, 'So. The one who beat all five of us.'),
      (lou, 'Never happened before, partner. Not once.'),
      (granny, 'We had a little meeting about you, dear. Over biscuits.'),
      (chaos, 'ALL HANDS ON DECK! ARRR!'),
      (mime, '… (cracks knuckles, one by one)'),
      (madame, ['We have agreed a truce. Between us. Not with you.', ?remembered].join(' ')),
    ];
  }

  /// A game picked up again (the app closed).
  static const resumed = [
    (madame, 'Where were we? Ah, yes. You were losing.'),
    (chaos, 'BACK TO YOUR STATIONS!'),
  ];

  /// Two bosses chatting between hands: (first, line, second, answer).
  static const banter = [
    (chaos, 'Raise it, Granny! Live a little!', granny, "I'm 83, dear. I live exactly as much as I like."),
    (lou, 'Feelin\' lucky tonight, Madame?', madame, 'I do not need luck, Lou. I have foresight.'),
    (chaos, 'MIME! SAY SOMETHING!', mime, '… (mimes a very, very loud shout)'),
    (granny, 'Who wants a biscuit?', lou, "Don't mind if I do, ma'am."),
    (madame, 'I foresee one of us winning tonight.', chaos, 'IS IT ME? IT\'S ME, ISN\'T IT?'),
    (mime, '… (pretends to peek at Lou\'s cards)', lou, 'Hey! Quit peekin\'!'),
    (
      lou,
      'Remember when we each thought we were the toughest table?',
      granny,
      'And then this one came along.',
    ),
    (chaos, "When this is over, I'm raising YOU, Madame.", madame, 'I know. I have seen it.'),
    (granny, 'Mind your manners at my table, Captain.', chaos, '…Aye, Granny.'),
    (madame, 'Mime. Your tell is that you have none.', mime, '… (bows deeply)'),
    (lou, 'Check it down, y\'all. Truce is a truce.', chaos, 'Truce. TRUCE. I hate it.'),
    (granny, 'Isn\'t this nice? All of us together.', mime, '… (wipes away a tiny tear)'),
  ];

  /// What a boss says to you between hands, now and then.
  static const atYou = {
    lou: ["Ain't nobody beat all five of us. Ain't nobody gonna.", 'Your luck can\'t last forever, partner.'],
    granny: ['You were such a nice young thing at my table.', 'Five of us, dear. Do the arithmetic.'],
    chaos: ['YOU! Yes, YOU! Fold already!', 'Five ships, one landlubber!'],
    mime: ['… (points at you, then at the door)', '… (mimes a ladder, then sawing it in half)'],
    madame: ['I have watched every hand you ever played against us.', 'Your next move? I already know it.'],
  };

  /// A boss knocked out.
  static const out = {
    lou: "Well, shoot. Lady Luck's switched sides.",
    granny: 'Oh! Well, I never. Good luck, dears… you\'ll need it.',
    chaos: 'ABANDON SHIP! AVENGE ME, MATES!',
    mime: '… (climbs into an invisible box and closes the lid)',
    madame: 'I saw this ending. I hoped I was wrong.',
  };

  /// The others, when you knock one of them out.
  static const youGotOne = {
    lou: "Partner, you're makin' this personal.",
    granny: "Now that wasn't very nice, dear.",
    chaos: 'MAN OVERBOARD! GET \'EM!',
    mime: '… (salutes the fallen)',
    madame: 'Interesting. One fewer.',
  };

  /// A boss who knocked out another boss (the truce is off by then).
  static const gotABoss = {
    lou: 'Sorry, friend. Cards is cards.',
    granny: 'Sorry, dear. A truce is a truce until it isn\'t.',
    chaos: 'NOTHING PERSONAL! …A LITTLE PERSONAL!',
    mime: '… (shrugs, sweeps in the chips)',
    madame: 'Nothing personal. Only inevitable.',
  };

  /// A boss who knocked you out.
  static const gotYou = {
    lou: "That's how the cookie crumbles, partner.",
    granny: 'There, there, dear. Next time.',
    chaos: 'WALK THE PLANK!',
    mime: '… (waves a tiny handkerchief)',
    madame: 'As foreseen. The ladder is ours again.',
  };

  /// Down to two bosses: the truce is off.
  static const truceOff = {
    lou: 'Truce is off, y\'all!',
    granny: 'Gloves off, dears.',
    chaos: 'TRUCE IS OFF! EVERY PIRATE FOR HIMSELF!',
    mime: '… (tears up an invisible contract)',
    madame: 'The truce ends here.',
  };

  /// The last boss, heads-up with you.
  static const headsUp = {
    lou: "Just you and me, partner. Lady Luck's choosin' sides.",
    granny: 'Just the two of us, dear. Shall I pour the tea?',
    chaos: 'ONE ON ONE! THE WAY THE SEA INTENDED!',
    mime: '… (rolls up both sleeves)',
    madame: 'And so it comes to this. I have seen this hand before.',
  };

  /// Checking it down while you're all in.
  static const checkItDown = [
    (granny, 'Check it down, dears.'),
    (lou, 'Nice and easy now.'),
    (madame, 'We check.'),
    (chaos, 'Check. CHECK! I hate checking.'),
    (mime, '… (knocks on the table, twice)'),
  ];
}
