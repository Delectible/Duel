import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';

import '../../../core/account/achievements.dart';
import '../../../core/avatars/faces.dart';
import 'rivals.dart';

/// One rung of the Boss Tables ladder: a named shark with a habit you can
/// learn to beat. Each boss table is a Sit & Go: the boss and three bots.
/// Finish ahead of the boss to beat them (and unlock the next).
///
/// The boss is the show: it sits across from you ([seat]), and the three
/// others are company ([company]: quiet styles, a level or more below it)
/// who leave the fighting to the boss and you ([defer]).
///
/// Up the ladder the bosses get harder: tougher play, their habit showing
/// less often, and more of what they remember of you put to use.
///
/// [lateLadder]: the same five After Hours (from the store), each cured of
/// the old habit and left with a smaller one, among better company.
class Boss {
  const Boss({
    required this.rung,
    required this.rival,
    required this.quirk,
    required this.habit,
    required this.difficulty,
    required this.stake,
    required this.multiple,
    required this.quirkStrength,
    required this.memoryWeight,
    this.achievement,
    this.stack = 1500,
    this.deference = 1,
    this.late = false,
  });

  /// One of the After Hours ladder's.
  final bool late;

  /// Across the table from you, at the top.
  static const seat = 2;

  /// The ways the other bots play: quiet ones, so nobody's louder (or
  /// better) than the boss.
  static const company = [BotStyle.nit, BotStyle.rookie, BotStyle.fish, BotStyle.sheriff];

  /// What the boss sits down with; the other bots share what's left of
  /// theirs, so there are as many chips as ever.
  final int stack;

  /// How much the other bots keep out of the boss's way (0..1).
  final double deference;

  /// The company's chips, given what the boss brought.
  int get companyStack => 1500 - (stack - 1500) ~/ 2;

  /// A bot in the boss's company would play [m]: they seldom raise while
  /// somebody else is in, least of all the boss, and mostly get out of the
  /// way of the boss's big bets. ([boss]: its place in the hand, null: not
  /// in it.) Without this the boss was gone before two of the three others
  /// more often than not.
  Move defer(Move m, PokerHand h, int? boss, Random rng) {
    final bossIn = boss != null && !h.players[boss].folded;
    if (!bossIn && h.players.where((p) => !p.folded).length <= 2) return m;
    final legal = h.legalMoves();
    if (m.kind == MoveKind.raise && rng.nextDouble() < (bossIn ? 0.8 : 0.4) * deference) {
      m = legal.canCheck ? const Move.check() : const Move.call();
    }
    final me = h.players[h.toAct!];
    if (bossIn &&
        m.kind == MoveKind.call &&
        h.players[boss].bet == h.currentBet &&
        legal.callAmount * 3 >= me.stack &&
        rng.nextDouble() < 0.65 * deference) {
      return const Move.fold();
    }
    return m;
  }

  /// 0 = the first boss.
  final int rung;

  /// Name, face, style and lines.
  final Rival rival;
  final Quirk quirk;

  /// The habit in a few words.
  final String habit;

  /// The habit at a five-card draw table, where there's no river.
  String get drawHabit => habit.replaceAll('every river', 'every last bet');

  /// What your record against them is kept under: each ladder its own.
  String get record => late ? '$name after hours' : name;
  final Difficulty difficulty;

  /// To sit down; beating them pays [multiple] times it (all of it back).
  final int stake;
  final int multiple;

  /// How often the habit shows (1 every time).
  final double quirkStrength;

  /// How much of what they remember of you they use (0..1).
  final double memoryWeight;

  /// (After Hours: none of its own.)
  final Achievement? achievement;

  String get name => rival.name;

  /// What beating them pays back (the stake included).
  int get prize => stake * multiple;

  /// Winning the whole table too: another stake on top.
  int get tableBonus => stake;

  /// The three bots alongside: beginners, whatever the boss. After Hours
  /// only people who can play are still up.
  Difficulty get tableDifficulty => late ? Difficulty.hard : Difficulty.easy;

  /// Everyone on the same ladder, bottom up.
  List<Boss> get all => late ? lateLadder : ladder;

  bool get last => rung == all.length - 1;

  static Boss? byName(String name, {bool late = false}) =>
      (late ? lateLadder : ladder).where((b) => b.name == name).firstOrNull;

  static final ladder = [
    Boss(
      rung: 0,
      rival: Rival(
        'Lucky Lou',
        Look.cap,
        BotStyle.fish,
        hello: (t, y) => t + y == 0
            ? "Howdy! Lady Luck's sittin' right here on my shoulder."
            : "Back for more? ${y > 0 ? 'You got me $y time${y == 1 ? '' : 's'}, but luck turns.' : 'Luck stays with Lou.'}",
        beatYou: ['Yee-haw! Luck never lies!', 'Told ya, Lady Luck loves Lou.', 'One more card, every time!'],
        lostToYou: [
          'Well, shoot. My luck ran dry.',
          'Dang. Should\'ve folded that one.',
          'Next time, partner.',
        ],
        again: [
          "Well look who it is! Lady Luck asked about you.",
          "Pull up a chair, partner. I'm feelin' it tonight.",
        ],
        back: [
          "There you are! I didn't peek. Much.",
          "Lady Luck held your seat, partner.",
          "Deal 'em! I've been sittin' on a feelin'.",
        ],
        backAhead: [
          "Look at this pile! And I ain't folded once.",
          "Luck kept my chips warm while you were out.",
        ],
        backBehind: [
          "You left with my chips, partner. I noticed.",
          "I'm behind, but my card's comin'. Always is.",
        ],
      ),
      quirk: Quirk.callsRivers,
      habit: 'Calls every river. Never folds a draw.',
      difficulty: Difficulty.easy,
      stake: 200,
      multiple: 3,
      quirkStrength: 1,
      memoryWeight: 0.3,
      achievement: Achievement.bossLou,
      // Lou gives chips away: he brings more.
      stack: 2000,
    ),
    Boss(
      rung: 1,
      rival: Rival(
        'Granny Gold',
        Look.headband,
        BotStyle.rock,
        hello: (t, y) => t + y == 0
            ? 'Hello, dear. Sit down, have a biscuit. I never bluff, you know.'
            : 'Hello again, dear. ${y > 0 ? 'You surprised me last time.' : 'Still hungry?'}',
        beatYou: ['Oh dear, was that too strong?', 'Patience, dear. Always patience.', 'Another biscuit?'],
        lostToYou: [
          'Well I never! Well played, dear.',
          'You remind me of my late husband.',
          'Oh my. Good for you.',
        ],
        again: ["There you are, dear. The kettle's on.", "Sit, sit. You look thin. Have a biscuit."],
        back: [
          "Welcome back, dear. Your tea went cold.",
          "I knitted a whole sleeve while you were gone.",
          "Now then, where were we, dear?",
        ],
        backAhead: [
          "I tidied my chips, dear. There are rather a lot.",
          "No hurry, dear. I'm quite comfortable.",
        ],
        backBehind: [
          "My, what a lot of chips you have, dear.",
          "You're doing well, dear. Don't get careless.",
        ],
      ),
      quirk: Quirk.trapsNeverBluffs,
      habit: 'Never bluffs, but traps with monsters.',
      difficulty: Difficulty.normal,
      stake: 500,
      multiple: 3,
      quirkStrength: 0.9,
      memoryWeight: 0.5,
      achievement: Achievement.bossGranny,
      deference: 0.5,
    ),
    Boss(
      rung: 2,
      rival: Rival(
        'Captain Chaos',
        Look.spiky,
        BotStyle.maniac,
        hello: (t, y) => t + y == 0
            ? 'ARRR! Raise! Raise everything! Who are you? RAISE!'
            : 'YOU! ${y > 0 ? 'You sank me last time. Revenge!' : 'Back to walk the plank?'}',
        beatYou: ['Overboard with ye!', 'CHAOS REIGNS!', 'Raise, raise, and RAISE!'],
        lostToYou: ['Blast! Sunk by a landlubber!', 'Mutiny! Rematch!', 'Arr... fair winds.'],
        again: ["ALL HANDS! The landlubber's back!", "I smell chips! YOUR chips! RAISE!"],
        back: [
          "BACK TO YER STATION!",
          "I raised FOUR times while ye were gone!",
          "Man overboard, and back aboard! DEAL!",
        ],
        backAhead: ["The treasure's MINE! Come and get it!", "Me hold is full o' yer chips! HAR!"],
        backBehind: ["That's MY treasure ye're sittin' on!", "I be sinkin'? NEVER! RAISE!"],
      ),
      quirk: Quirk.raisesEverything,
      habit: 'Raises almost every hand.',
      difficulty: Difficulty.normal,
      stake: 1000,
      multiple: 3,
      quirkStrength: 0.8,
      memoryWeight: 0.6,
      achievement: Achievement.bossChaos,
    ),
    Boss(
      rung: 3,
      rival: Rival(
        'The Mime',
        Look.shades,
        BotStyle.shark,
        hello: (t, y) => t + y == 0 ? '…' : '… (tips an invisible hat)',
        beatYou: ['… (waves goodbye)', '… (bows deeply)', '… (mimes a tiny violin)'],
        lostToYou: ['… (wipes away a tear)', '… (claps silently)', '… (mimes a wall, then walks into it)'],
        again: ["… (pulls out an invisible chair for you)", "… (polishes an invisible coin)"],
        back: ["… (taps an invisible watch)", "… (unfreezes)", "… (mimes dusting off your seat)"],
        backAhead: ["… (hugs a very large, real pile of chips)", "… (strains to lift an invisible trophy)"],
        backBehind: ["… (peers at your chips through invisible binoculars)", "… (turns out empty pockets)"],
      ),
      quirk: Quirk.noTells,
      habit: 'No tells at all: always takes the same time.',
      difficulty: Difficulty.hard,
      stake: 2500,
      multiple: 3,
      quirkStrength: 0.75,
      memoryWeight: 0.8,
      achievement: Achievement.bossMime,
    ),
    Boss(
      rung: 4,
      rival: Rival(
        'Madame Nine',
        Look.fin,
        BotStyle.shark,
        hello: (t, y) => t + y == 0
            ? 'I have been expecting you. I see everything you do.'
            : 'Welcome back. ${y > 0 ? 'You won once. I have studied that game.' : 'I know you better every time.'}',
        beatYou: ['As I foresaw.', 'Your cards told me everything.', 'The cards never lie to me.'],
        lostToYou: ['This… I did not foresee.', 'Remarkable. You have changed.', 'The student surpasses me.'],
        again: ["You are four minutes late. As I foresaw.", "Sit. I have dreamt of this hand."],
        back: [
          "I knew you would return. At this very moment.",
          "I went over your last hands. Twice.",
          "Where were we? Do not tell me. I know.",
        ],
        backAhead: [
          "Your chips are still with me. They like it here.",
          "I have seen how this ends. You may still play.",
        ],
        backBehind: ["You lead. The cards say it will not last.", "Enjoy those chips. I am only waiting."],
      ),
      quirk: Quirk.studiesYou,
      habit: 'Studies how you play and adapts mid-game.',
      difficulty: Difficulty.hard,
      stake: 5000,
      multiple: 5,
      quirkStrength: 0.65,
      memoryWeight: 1,
      achievement: Achievement.bossMadame,
    ),
  ];

  /// After Hours: the lounge is shut and the five play on. Higher stakes,
  /// nobody below Hard, and the habit you beat each of them by is mended.
  /// What's left of it comes of the mending (measured by
  /// tool/poker/after_hours.dart).
  static final lateLadder = [
    Boss(
      late: true,
      rung: 0,
      rival: Rival(
        'Lucky Lou',
        Look.cap,
        BotStyle.gambler,
        hello: (t, y) => t + y == 0
            ? "Evenin', partner. Luck went home. Just me now."
            : (y > 0
                  ? "You again. I been countin' my chips slower since."
                  : "Sit down. I fold now, you know."),
        beatYou: [
          "That weren't luck, partner.",
          'I learned that one from you.',
          'Used to be I needed a card for that.',
        ],
        lostToYou: [
          'Folded myself right out of it.',
          "Well. I'd have won that the old way.",
          "Fair and square. I hate those.",
        ],
        again: ['Lights are low. Stakes ain\'t.', "Pull up a chair. Quiet, folks are losin'."],
        back: [
          "Took your time. I didn't mind.",
          'Still my table. Still your seat.',
          'I folded twice while you were out. Felt good.',
        ],
        backAhead: ["I'm ahead, and I know why this time.", 'Look at that. Kept every one of them.'],
        backBehind: ["You're ahead. I can wait now.", "I've been further down than this."],
      ),
      quirk: Quirk.foldsToBigBets,
      habit: 'Has learned to fold. He is still working out when.',
      difficulty: Difficulty.hard,
      stake: 1000,
      multiple: 3,
      quirkStrength: 0.95,
      memoryWeight: 0.6,
      deference: 0.6,
    ),
    Boss(
      late: true,
      rung: 1,
      rival: Rival(
        'Granny Gold',
        Look.headband,
        BotStyle.rock,
        hello: (t, y) => t + y == 0
            ? 'You are up late, dear. So am I. I have taken up a new hobby.'
            : (y > 0 ? 'Hello, dear. I practised.' : 'Hello, dear. The biscuits are finished.'),
        beatYou: [
          'You believed me, dear. They all do.',
          'One should always learn new things.',
          'Do take a coat, dear. It is cold out.',
        ],
        lostToYou: [
          'You looked straight through me, dear.',
          'I shall have to think of another one.',
          'Quite right. I had nothing.',
        ],
        again: ['Come in, dear. Mind the step.', 'There you are. I had just stopped telling the truth.'],
        back: [
          'I kept your place, dear. And your chips.',
          'Nothing happened while you were gone. Probably.',
          'Sit, dear. I have finished the sleeve.',
        ],
        backAhead: ['I seem to be winning, dear.', 'Do not hurry. It is all quite safe with me.'],
        backBehind: ['You are ahead, dear. How nice for you.', 'I have been behind before, dear. Briefly.'],
      ),
      quirk: Quirk.bluffsQuietPots,
      habit: 'Bluffs these days. She likes things done just so.',
      difficulty: Difficulty.hard,
      stake: 2500,
      multiple: 3,
      quirkStrength: 0.9,
      memoryWeight: 0.7,
      deference: 0.6,
    ),
    Boss(
      late: true,
      rung: 2,
      rival: Rival(
        'Captain Chaos',
        Look.spiky,
        BotStyle.grinder,
        hello: (t, y) => t + y == 0
            ? 'Evening. I am told I used to shout.'
            : (y > 0 ? 'Ye again. I have thought about ye a good deal.' : 'Back aboard. Mind the calm.'),
        beatYou: [
          'The sea is patient. So am I, now.',
          'No shouting. Just the chips.',
          'Down ye go. Quietly.',
        ],
        lostToYou: [
          'Hm. I should have raised.',
          'I waited all night for that hand.',
          'Sunk in calm water. Arr.',
        ],
        again: ['Sit. Speak low. I be concentrating.', 'A fine still night for it.'],
        back: [
          'I have not raised once since ye left. Nearly.',
          'Back to yer station. If ye please.',
          'The tide waited for ye. Only just.',
        ],
        backAhead: ['The hold is full. I did it by waiting.', 'I be ahead, and I never raised my voice.'],
        backBehind: ['I be behind. I can sit here all night.', 'Keep it dry for me, that treasure.'],
      ),
      quirk: Quirk.raisesLimpers,
      habit: 'Waits for his hands now. Most of the time.',
      difficulty: Difficulty.hard,
      stake: 5000,
      multiple: 3,
      quirkStrength: 0.9,
      memoryWeight: 0.8,
      stack: 1800,
    ),
    Boss(
      late: true,
      rung: 3,
      rival: Rival(
        'The Mime',
        Look.shades,
        BotStyle.shark,
        hello: (t, y) => t + y == 0
            ? '… (bows, as if to a full house)'
            : (y > 0 ? '… (points at you, then at his heart)' : '… (raises an invisible curtain)'),
        beatYou: ['… (takes a second bow)', '… (lowers the curtain)', '… (accepts invisible flowers)'],
        lostToYou: ['… (dies, at some length)', '… (looks for his lines)', '… (removes an invisible mask)'],
        again: ['… (dims an invisible lamp)', '… (shows you to the front row)'],
        back: ['… (resumes his pose)', '… (holds up a card reading: Act Two)', '… (had not moved at all)'],
        backAhead: ['… (counts his chips, very slowly)', '… (fans himself with an invisible fortune)'],
        backBehind: ['… (searches both sleeves)', '… (weighs one last chip in his hand)'],
      ),
      quirk: Quirk.overActs,
      habit: 'Has taken up acting. He gives it his time.',
      difficulty: Difficulty.extraHard,
      stake: 10000,
      multiple: 3,
      quirkStrength: 0.85,
      memoryWeight: 0.9,
      stack: 1800,
    ),
    Boss(
      late: true,
      rung: 4,
      rival: Rival(
        'Madame Nine',
        Look.fin,
        BotStyle.shark,
        hello: (t, y) => t + y == 0
            ? 'You came after all. I had stopped looking ahead. Now I look at you.'
            : (y > 0 ? 'You won. I have thought of little else.' : 'Sit where I can see your hands.'),
        beatYou: [
          'You did it again. I knew you would.',
          'Three hands. It is all I ever need.',
          'You are a habit, my dear. So am I.',
        ],
        lostToYou: [
          'You let me watch. I see that now.',
          'I knew you too well.',
          'There is nothing left to teach you.',
        ],
        again: ['I have kept a page for you.', 'You played your last hand at eleven. Oddly.'],
        back: [
          'I remember exactly where you stopped.',
          'You paused before you left. I noted it.',
          'Go on. As you were.',
        ],
        backAhead: ['I am ahead because you repeat yourself.', 'Your chips say a good deal about you.'],
        backBehind: ['You lead. I am reading faster.', 'You have changed again. Give me a hand or two.'],
      ),
      quirk: Quirk.overAdjusts,
      habit: 'Takes your last few hands very seriously.',
      difficulty: Difficulty.extraHard,
      stake: 25000,
      multiple: 5,
      quirkStrength: 0.8,
      memoryWeight: 1,
      stack: 2100,
    ),
  ];
}

/// The tournaments: 18 players, three tables, the top three paid 50 / 30
/// / 20% of the prize pool (the bots' buy-ins come from the bank).
enum TournamentTier {
  freeroll('Daily Freeroll', buyIn: 0, pool: 1000, difficulty: Difficulty.easy),
  regular('Regular', buyIn: 500, pool: 9000, difficulty: Difficulty.normal),
  main('Main Event', buyIn: 5000, pool: 90000, difficulty: Difficulty.hard);

  const TournamentTier(this.label, {required this.buyIn, required this.pool, required this.difficulty});

  final String label;
  final int buyIn;
  final int pool;
  final Difficulty difficulty;

  static TournamentTier? byName(String? name) => values.asNameMap()[name];
}

/// How much a rival uses what it remembers of you: more the harder it is.
double rivalMemoryWeight(Difficulty d) => switch (d) {
  Difficulty.easy => 0.3,
  Difficulty.normal => 0.6,
  Difficulty.hard || Difficulty.extraHard => 1,
};

/// What a rival or boss says about how it remembers you playing (null:
/// it hasn't seen enough of you yet).
/// [rng] picks one of a few ways to say it (null: the first).
String? memoryLine(ReadMemory memory, [Random? rng]) {
  String say(List<String> ways) => ways[rng?.nextInt(ways.length) ?? 0];
  if (memory.hands < 12) return null;
  final r = memory.reads;
  if (r.facedBets >= 8 && r.foldToBetRate > 0.6) {
    return say(const [
      'Still folding when someone bets? I remember.',
      'One good bet and you run. I remember.',
      'You fold too easily, you know.',
    ]);
  }
  if (r.aggressiveShowdowns >= 3 && r.bluffRate > 0.35) {
    return say(const [
      "I haven't forgotten your bluffs.",
      "I won't believe every bet this time.",
      'You bluff more than you think.',
    ]);
  }
  if (r.vpipRate > 0.45) {
    return say(const [
      'Still playing every hand, I see.',
      'Any two cards will do for you, right?',
      'You never could sit a hand out.',
    ]);
  }
  if (r.vpipRate < 0.18) {
    return say(const [
      'Waiting for aces again? I know your game.',
      'When you play, I run. I know you.',
      'So patient. It gives you away.',
    ]);
  }
  if (r.aggression > 2.5) {
    return say(const [
      'You like to push people around. Not me.',
      'Bet, bet, bet. I know how you work.',
      "Push all you like. I'll push back.",
    ]);
  }
  return say(const [
    "I've been studying how you play.",
    "You're hard to read. I'm working on it.",
    'I took notes last time.',
  ]);
}
