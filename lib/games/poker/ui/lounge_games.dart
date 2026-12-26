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
    required this.achievement,
    this.stack = 1500,
    this.deference = 1,
  });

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
  final Difficulty difficulty;

  /// To sit down; beating them pays [multiple] times it (all of it back).
  final int stake;
  final int multiple;

  /// How often the habit shows (1 every time).
  final double quirkStrength;

  /// How much of what they remember of you they use (0..1).
  final double memoryWeight;
  final Achievement achievement;

  String get name => rival.name;

  /// What beating them pays back (the stake included).
  int get prize => stake * multiple;

  /// Winning the whole table too: another stake on top.
  int get tableBonus => stake;

  /// The three bots alongside: beginners, whatever the boss.
  Difficulty get tableDifficulty => Difficulty.easy;

  bool get last => rung == ladder.length - 1;

  static Boss? byName(String name) => ladder.where((b) => b.name == name).firstOrNull;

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
