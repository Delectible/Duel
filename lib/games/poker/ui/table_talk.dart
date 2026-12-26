import 'dart:math';

import 'package:duel_engine/poker/bot.dart';

/// What a bot might pipe up about.
enum Talk {
  /// It just shoved.
  allIn,

  /// A big raise.
  bigRaise,

  /// It folded to your bet.
  fold,

  /// Won a big pot.
  winBig,

  /// Won a little one.
  winSmall,

  /// Won an all-in it was behind in.
  lucky,

  /// Lost a big pot at the showdown.
  lose,

  /// You just won a big one off it.
  niceHand,

  /// Knocked out.
  bust,

  /// You showed the bluff it folded to.
  bluffed,

  /// You showed the strong hand it folded to.
  shownStrong,

  /// You lost a showdown with a strong hand and showed it anyway.
  badBeat,

  /// You showed the bluff it just caught.
  caughtBluff,

  /// Its own bluff was called, and the cards are on the table.
  caught,

  /// Everyone folded to it and it shows them: it had nothing.
  showBluff,

  /// The same, with a big hand.
  showStrong,

  /// You were down to your last few blinds, and look at you now.
  comeback,

  // A tournament's moments (the live tables):

  /// It just knocked someone out.
  knockOut,

  /// The blinds went up.
  blindsUp,

  /// One more out and the rest are in the money.
  bubble,

  /// The final table's first hand.
  finalTable,

  /// A word between hands, about nothing much.
  chatter,
}

/// Each bot has a voice (lines on a move never just name it: the seat's
/// badge already says All-in!, Raise or Fold): the rookie is nervous and polite, the rock says
/// as little as possible, the shark is smug, the maniac is loud, and so
/// on: what they say hints at how they play.
const _lines = <BotStyle, Map<Talk, List<String>>>{
  BotStyle.rookie: {
    Talk.allIn: ['Oh no. Okay. Here I go!', 'I think this is right?', 'Here goes nothing…'],
    Talk.bigRaise: ['Is this a lot?', 'More? Okay, more!'],
    Talk.fold: ['Nope, too scary.', 'You can have it!', 'Was that right?'],
    Talk.winBig: ['Wait, I won?!', 'Mum is going to be so proud!', 'I did it!!'],
    Talk.winSmall: ['Ooh, chips!', 'Yay!'],
    Talk.lucky: ['Sorry! Sorry!', 'I closed my eyes and it worked!'],
    Talk.lose: ['Aw, shucks.', 'I really liked that hand…'],
    Talk.niceHand: ['Nice hand!', 'How did you know?!'],
    Talk.bust: ['Good game, everyone!', 'That was fun anyway!'],
    Talk.bluffed: ['You were bluffing?!', 'That is so mean! …Teach me?'],
    Talk.shownStrong: ['Phew, glad I folded!', 'Oh wow, good fold by me.'],
    Talk.badBeat: ["Oh no, that's so unlucky!", 'Ouch, sorry!'],
    Talk.caughtBluff: ['I caught you? Really?', 'I called and it worked!'],
  },
  BotStyle.rock: {
    Talk.allIn: ['I have it.', 'Mm. Yes.'],
    Talk.bigRaise: ['More.', 'Mm.'],
    Talk.fold: ['Not today.', 'No.'],
    Talk.winBig: ['As expected.', 'Patience pays.'],
    Talk.winSmall: ['Mm.', 'Fine.'],
    Talk.lucky: ["…I'll take it.", 'Variance.'],
    Talk.lose: ['Hm.', 'Noted.'],
    Talk.niceHand: ['Well played.', 'Hm. Good hand.'],
    Talk.bust: ['GG.', 'Back to the library.'],
    Talk.bluffed: ['Noted.', 'Hm. Noted.'],
    Talk.shownStrong: ['Good fold.', 'As I thought.'],
    Talk.badBeat: ['Unlucky.', 'Cooler.'],
    Talk.caughtBluff: ['Thought so.', 'Expected.'],
  },
  BotStyle.shark: {
    Talk.allIn: ['Your move.', 'Dare you.', "Let's see your nerve."],
    Talk.bigRaise: ['Make it bigger.', 'Pay to play.', 'Too rich for you?'],
    Talk.fold: ["I'll get you next time.", 'Enjoy it while it lasts.'],
    Talk.winBig: ['Thanks for the donation.', 'Ship it!', 'Too easy.'],
    Talk.winSmall: ['Mine.', 'Thank you very much.'],
    Talk.lucky: ['Skill.', 'Calculated.'],
    Talk.lose: ['Lucky.', "Enjoy it. It won't last."],
    Talk.niceHand: ['Lucky river.', 'Hmph. Nice hand.'],
    Talk.bust: ['Rigged.', "I'll be back."],
    Talk.bluffed: ['Cute. Do it again.', 'I let you have that one.'],
    Talk.shownStrong: ['Obviously. I folded.', 'Saw it coming.'],
    Talk.badBeat: ['Cry me a river.', 'Should have folded.'],
    Talk.caughtBluff: ['Nice try, rookie.', 'I own you.'],
  },
  BotStyle.maniac: {
    Talk.allIn: ["LET'S GOOO!", 'YOLO!', 'Who wants to gamble?!'],
    Talk.bigRaise: ['WOO! Bigger!', 'More chips! MORE!', "Let's make it spicy!"],
    Talk.fold: ['Boring! Fine.', 'Ugh, okay, okay.'],
    Talk.winBig: ['WOOOO!', 'MONSTER POT!', "Can't stop, won't stop!"],
    Talk.winSmall: ['Easy money!', 'Gimme gimme!'],
    Talk.lucky: ['Never in doubt!!', 'The poker gods love me!'],
    Talk.lose: ['NOOO!', 'I was SO close!', 'Again! Again!'],
    Talk.niceHand: ['Ooh, sneaky!', 'Okay okay, nice one!'],
    Talk.bust: ['Rebuy! Can I rebuy?', 'Worth it!'],
    Talk.bluffed: ['NO WAY! Respect!', 'Ha! You bluffed me! Love it!'],
    Talk.shownStrong: ['Boring! Bluff next time!', 'Yeah yeah, you had it.'],
    Talk.badBeat: ['OOF! Brutal!', 'That hurts to look at!'],
    Talk.caughtBluff: ['GOTCHA!', 'Hahaha, caught ya!'],
  },
  BotStyle.grinder: {
    Talk.allIn: ['Standard.', 'Easy shove, by the chart.'],
    Talk.bigRaise: ['For value.', 'By the numbers.'],
    Talk.fold: ['Not worth it.', 'Not with that price.'],
    Talk.winBig: ['Good spot.', 'Plus EV.'],
    Talk.winSmall: ['Small ball.', 'Every chip counts.'],
    Talk.lucky: ['Had the odds. Barely.', 'That evens it out.'],
    Talk.lose: ['Cooler.', 'Played it right. Long run.'],
    Talk.niceHand: ['Good call.', 'Well played, sir or madam.'],
    Talk.bust: ['GG. Variance.', 'Next session.'],
    Talk.bluffed: ['Interesting. Adjusting.', 'Logged.'],
    Talk.shownStrong: ['Standard fold.', 'Correct fold, then.'],
    Talk.badBeat: ['Cooler. Nothing to do.', 'Variance. Standard.'],
    Talk.caughtBluff: ['Bluff-catcher works.', 'Priced in.'],
  },
  BotStyle.fish: {
    Talk.allIn: ['Something tells me…', 'I feel it! I really do!'],
    Talk.bigRaise: ['Sure, why not!', 'Ooh, I like this one.'],
    Talk.fold: ['Fine, fine.', "I'd have hit it, you know."],
    Talk.winBig: ['Rivered you! Ha!', 'Knew it was coming!', 'Gutshot, baby!'],
    Talk.winSmall: ['Had to see it!', 'Worth the call!'],
    Talk.lucky: ['Never fold a draw!', 'One outer! Did you see that?'],
    Talk.lose: ['So close!', 'It was one card off!'],
    Talk.niceHand: ['I had to see it!', 'Ah, what did you have?'],
    Talk.bust: ['Who needs chips anyway?', 'Fun while it lasted!'],
    Talk.bluffed: ['I knew it! I should have called!', 'Next time I call!'],
    Talk.shownStrong: ['See, I can fold!', 'Good thing I folded!'],
    Talk.badBeat: ['Ha, the river loves me!', 'Gotta play the odds, friend.'],
    Talk.caughtBluff: ['Told you I had to see it!', 'See? Always call!'],
  },
  BotStyle.trapper: {
    Talk.allIn: ['Oh dear. I suppose I must.', 'I think I have to…'],
    Talk.bigRaise: ['Hm, maybe a little more.', 'Just a little bump.'],
    Talk.fold: ['Too rich.', "You've got me."],
    Talk.winBig: ['Oh, did I not mention?', 'Snap.', 'Gotcha.'],
    Talk.winSmall: ['Little by little.', 'Mm, thank you.'],
    Talk.lucky: ['Oh my.', 'Sometimes the deck is kind.'],
    Talk.lose: ['Didn’t see that coming.', 'Well. Well, well.'],
    Talk.niceHand: ['Sneaky! I like it.', 'You got me there.'],
    Talk.bust: ['Caught in my own trap.', 'Good game, all.'],
    Talk.bluffed: ["Oh, you'll pay for that.", "I'll remember that."],
    Talk.shownStrong: ['Mm, I believe it.', 'Nice. Patience.'],
    Talk.badBeat: ['Oh dear, poor thing.', 'That was cruel of the deck.'],
    Talk.caughtBluff: ['Mm, I wondered.', 'Patience, dear.'],
  },
  BotStyle.bully: {
    Talk.allIn: ['You gonna call that?', 'Go on. Try me.', 'Pay up or get out.'],
    Talk.bigRaise: ['Bigger.', 'Pay to see it.', 'Too much for you?'],
    Talk.fold: ['Take it. Crumbs.', 'Fine. Next one’s mine.'],
    Talk.winBig: ['Who’s next?', 'Stack ’em up!', 'Don’t mind me.'],
    Talk.winSmall: ['Mine.', 'Keep folding.'],
    Talk.lucky: ['Told you, my table.', 'Never in doubt.'],
    Talk.lose: ['You won’t do that twice.', 'Huh. Lucky.'],
    Talk.niceHand: ['Enjoy it.', 'Okay, okay.'],
    Talk.bust: ['This table’s rigged.', 'Whatever.'],
    Talk.bluffed: ['Try that again. I dare you.', 'Lucky I let it go.'],
    Talk.shownStrong: ['Whatever.', 'Big deal.'],
    Talk.badBeat: ['Shoulda folded.', 'Too bad, so sad.'],
    Talk.caughtBluff: ['Nice try. Not on me.', 'Bluff me? Ha.'],
  },
  BotStyle.sheriff: {
    Talk.allIn: ['Nobody pushes me around.', "I'm not buying it."],
    Talk.bigRaise: ["Let's see who's lying.", 'I smell a bluff.'],
    Talk.fold: ["Fine. But I'm watching you.", 'This once.'],
    Talk.winBig: ['Knew you had nothing!', 'Caught ya!', 'Justice!'],
    Talk.winSmall: ['Called it.', 'Nice try.'],
    Talk.lucky: ['Still a good call.', 'Had to keep you honest.'],
    Talk.lose: ['You actually had it?', 'Huh. Didn’t see that.'],
    Talk.niceHand: ['Fair enough, you had it.', 'Okay, you had it.'],
    Talk.bust: ['Someone had to keep you honest.', 'I regret nothing.'],
    Talk.bluffed: ['I KNEW it! Never again.', "Next time I'm calling you down."],
    Talk.shownStrong: ['Fine, you had it this time.', 'Hm. Honest, for once.'],
    Talk.badBeat: ['Rough one. You had it.', 'Honest hand, bad luck.'],
    Talk.caughtBluff: ['CAUGHT YOU!', 'Knew you were lying!'],
  },
  BotStyle.nit: {
    Talk.allIn: ["I've waited all night for this.", 'Finally. A real hand.'],
    Talk.bigRaise: ['I mean it.', 'This one I like.'],
    Talk.fold: ['Not good enough.', 'Again, no.', 'Patience.'],
    Talk.winBig: ['Told you I had it.', 'Worth the wait.'],
    Talk.winSmall: ['Mm.', 'Small but safe.'],
    Talk.lucky: ['Unusual for me.', 'Hm. Fortunate.'],
    Talk.lose: ['I had the best hand!', 'That never happens to me.'],
    Talk.niceHand: ['Well. Fine.', 'Good hand.'],
    Talk.bust: ['I played it right.', 'Too careful, maybe.'],
    Talk.bluffed: ['I folded the best hand?!', 'Ugh. Never again.'],
    Talk.shownStrong: ['Correct fold.', 'Knew it.'],
    Talk.badBeat: ['Unlucky. I know the feeling.', 'Cold.'],
    Talk.caughtBluff: ['Bluffing me never works.', 'I only call with the goods.'],
  },
  BotStyle.gambler: {
    Talk.allIn: ["Let's gamble!", "Big pot? I'm in."],
    Talk.bigRaise: ['Make it worth it.', 'Bigger pots, better stories.'],
    Talk.fold: ['Too small to bother.', 'Wake me when it gets big.'],
    Talk.winBig: ['THAT is why I play!', 'Jackpot!'],
    Talk.winSmall: ['Peanuts.', 'Small change.'],
    Talk.lucky: ['Fortune favours the bold!', 'Never in doubt!'],
    Talk.lose: ['Easy come, easy go.', 'Next one I double up.'],
    Talk.niceHand: ['Big hand, respect.', 'Now that was a pot.'],
    Talk.bust: ['Went down swinging!', 'All or nothing, baby.'],
    Talk.bluffed: ['You bluffed me in a big one? Respect.', 'Gutsy!'],
    Talk.shownStrong: ['Should have gambled.', 'Bah, you had it.'],
    Talk.badBeat: ["That's gambling!", 'The deck giveth…'],
    Talk.caughtBluff: ['Bold. Wrong, but bold.', 'Ha! Not this time.'],
  },
  BotStyle.copycat: {
    Talk.allIn: ['Your move, my move.', 'Monkey see, monkey shove.'],
    Talk.bigRaise: ['Just like you.', 'Learned that from you.'],
    Talk.fold: ['Not copying that one.', 'You first, next time.'],
    Talk.winBig: ['Your style, my chips.', 'Thanks for the lesson.'],
    Talk.winSmall: ['Like you would.', 'Copied and pasted.'],
    Talk.lucky: ['You do that too!', 'Learned from the best.'],
    Talk.lose: ['Hm, should have copied better.', 'Not quite like you.'],
    Talk.niceHand: ['Teach me that one.', 'Noted. Copying it.'],
    Talk.bust: ['Copied the wrong move.', 'Back to studying you.'],
    Talk.bluffed: ['Ooh, adding that to my list.', 'So THAT is how you do it.'],
    Talk.shownStrong: ['Copying that fold.', 'Good one. Mine now.'],
    Talk.badBeat: ['Even you lose those.', 'Ouch, that looked familiar.'],
    Talk.caughtBluff: ['I saw that coming. Saw it from you.', 'My move, really.'],
  },
  BotStyle.wildcard: {
    Talk.allIn: ['Feeling it! Or not!', 'Why not?'],
    Talk.bigRaise: ['Surprise!', 'Guess what I have.'],
    Talk.fold: ['Not in the mood.', 'Meh.'],
    Talk.winBig: ['Did not see that coming, did you?', 'Chaos pays!'],
    Talk.winSmall: ['Whatever works.', 'Tiny win, big smile.'],
    Talk.lucky: ['The universe agrees!', 'Random is my friend.'],
    Talk.lose: ['New plan!', 'Changing everything.'],
    Talk.niceHand: ['Huh, nice.', 'Unexpected!'],
    Talk.bust: ['Plot twist!', 'That was a ride.'],
    Talk.bluffed: ['Ha! Wild! I like it.', 'Nice, totally random?'],
    Talk.shownStrong: ['Boring! But fine.', 'Sure, sure.'],
    Talk.badBeat: ['Weird game, eh?', 'Chaos strikes!'],
    Talk.caughtBluff: ['Gotcha, maybe.', 'Wild guess paid off!'],
  },
};

/// A tournament's moments, in each voice.
const _tourneyLines = <BotStyle, Map<Talk, List<String>>>{
  BotStyle.rookie: {
    Talk.knockOut: ['Oh! Sorry! Good game!', 'Did I just knock you out? Sorry!'],
    Talk.blindsUp: ['The blinds went up? Already?', 'Wait, they get bigger?'],
    Talk.bubble: ["What's a bubble? Is it bad?", 'I just want to make the money!'],
    Talk.finalTable: ['The final table! Me!', 'Somebody pinch me!'],
    Talk.chatter: ['Is it my turn? No? Okay.', "I'm having so much fun!", "Which one's the big blind again?"],
  },
  BotStyle.rock: {
    Talk.knockOut: ['Next.', 'GG.'],
    Talk.blindsUp: ['Blinds up. Fine.', 'Mm. Bigger.'],
    Talk.bubble: ['Patience.', 'I can wait.'],
    Talk.finalTable: ['As planned.', 'Mm. Final table.'],
    Talk.chatter: ['Mm.', '…', 'Deal.'],
  },
  BotStyle.shark: {
    Talk.knockOut: ['Next victim?', 'Thanks for the chips.'],
    Talk.blindsUp: ['Blinds up. Feeding time.', 'Now it gets interesting.'],
    Talk.bubble: ["Bubble time. Who's scared?", 'I smell fear.'],
    Talk.finalTable: ['Final table. My table.', 'Saved the best for last.'],
    Talk.chatter: ["Who's next?", 'Shuffle faster.', 'I can smell weakness.'],
  },
  BotStyle.maniac: {
    Talk.knockOut: ['BOOM! Next!', 'GET OUT OF HERE! Hahaha!'],
    Talk.blindsUp: ['BIGGER BLINDS! YES!', "Now we're talking!"],
    Talk.bubble: ['Bubble? POP IT!', 'Who wants to gamble on the bubble?!'],
    Talk.finalTable: ["FINAL TABLE! LET'S GOOO!", 'Party at the final table!'],
    Talk.chatter: ['Deal faster!', 'Somebody raise!', 'Is everyone asleep?!'],
  },
  BotStyle.grinder: {
    Talk.knockOut: ['Chip EV, realised.', 'Good spot to get it in.'],
    Talk.blindsUp: ['New level. Adjusting ranges.', 'Shove range widens.'],
    Talk.bubble: ['ICM says tighten up.', 'Bubble. Pressure the short stacks.'],
    Talk.finalTable: ['Final table. Pay jumps matter now.', 'Laddering up.'],
    Talk.chatter: ['M of twelve. Fine.', "Folding's a skill too.", 'Grinding.'],
  },
  BotStyle.fish: {
    Talk.knockOut: ["Told you I'd hit!", 'Never give up a draw!'],
    Talk.blindsUp: ['Bigger blinds, bigger pots!', 'More to win now!'],
    Talk.bubble: ["The bubble? I'll call anyway.", 'Money is close! I can feel it!'],
    Talk.finalTable: ["Final table! Every hand's a winner!", 'Look at me now!'],
    Talk.chatter: ['Any two cards can win!', "I'll see a flop with anything.", 'Ooh, pretty chips.'],
  },
  BotStyle.trapper: {
    Talk.knockOut: ['Oh dear. Did that hurt?', "Snap, I'm afraid."],
    Talk.blindsUp: ['Mm, the blinds are up.', 'Time to get busy, I suppose.'],
    Talk.bubble: ['The bubble. How exciting.', 'Someone will have to go.'],
    Talk.finalTable: ['Well, well. Final table.', 'Just little old me.'],
    Talk.chatter: ['Mm, lovely table.', "Don't mind me.", "I'm just happy to be here."],
  },
  BotStyle.bully: {
    Talk.knockOut: ["Who's next?", 'Out of my way.'],
    Talk.blindsUp: ['Blinds up. Pay up.', 'Good. Bigger pots to take.'],
    Talk.bubble: ['Bubble. Fold, all of you.', 'Nobody calls me on the bubble.'],
    Talk.finalTable: ['My table now.', 'Final table. Bow down.'],
    Talk.chatter: ['Keep folding.', 'Who wants it?', "This table's mine."],
  },
  BotStyle.sheriff: {
    Talk.knockOut: ["Law's the law.", 'Run you out of town.'],
    Talk.blindsUp: ['Blinds up. Bluffs up too.', 'Higher stakes, more liars.'],
    Talk.bubble: ['Bubble bluffers, beware.', 'Everyone gets honest on the bubble.'],
    Talk.finalTable: ['Final table. Keep it honest.', 'New town, same rules.'],
    Talk.chatter: ["I'm watching you.", "Somebody's lying.", 'Nobody pulls a fast one on me.'],
  },
  BotStyle.nit: {
    Talk.knockOut: ['Waited for that one.', 'Had it, of course.'],
    Talk.blindsUp: ['The blinds are up. Hm.', "Can't wait forever now."],
    Talk.bubble: ["I'm folding till the money.", 'Tight is right.'],
    Talk.finalTable: ['Made it. Carefully.', 'Slow and steady.'],
    Talk.chatter: ['Fold. Fold. Fold.', 'Waiting for aces.', 'Not this one either.'],
  },
  BotStyle.gambler: {
    Talk.knockOut: ['All or nothing! Nothing for you!', "That's the game!"],
    Talk.blindsUp: ['Bigger blinds, bigger thrills!', 'Now the fun starts.'],
    Talk.bubble: ["Bubble? Let's flip for it!", 'Who wants to gamble?'],
    Talk.finalTable: ['Final table! Double or nothing!', 'Biggest pots yet!'],
    Talk.chatter: ["Let's make it big.", 'Fortune favours the bold!', 'Anyone up for a coin flip?'],
  },
  BotStyle.copycat: {
    Talk.knockOut: ['Did that just like you would.', 'Learned that one from you.'],
    Talk.blindsUp: ['Blinds up. What would you do?', 'Copying the big stack now.'],
    Talk.bubble: ['Doing what the leader does.', 'Bubble. Copying the careful ones.'],
    Talk.finalTable: ['Final table. Copied my way here.', 'Following the best.'],
    Talk.chatter: ["What are you doing? I'll do that.", 'Taking notes.', 'Same as you.'],
  },
  BotStyle.wildcard: {
    Talk.knockOut: ["Plot twist! You're out!", "Didn't see that coming, eh?"],
    Talk.blindsUp: ['Blinds up! Chaos up!', 'New level, new me.'],
    Talk.bubble: ['Bubbles are fun! Pop!', "Who knows what I'll do?"],
    Talk.finalTable: ['Final table! What a ride!', 'Surprise! Still here!'],
    Talk.chatter: ['Anything could happen.', 'I like the green chips.', "Guess what I'm thinking."],
  },
};

/// The rarer moments, in each voice.
const _rareLines = <BotStyle, Map<Talk, List<String>>>{
  BotStyle.rookie: {
    Talk.caught: ['I panicked.', 'Was it that obvious?'],
    Talk.comeback: ['You were nearly out! How?', 'Can you show me how you did that?'],
  },
  BotStyle.rock: {
    Talk.caught: ['Hm. Once.', 'Never again.'],
    Talk.comeback: ['Noted.', 'You waited. Good.'],
  },
  BotStyle.shark: {
    Talk.caught: ['An investment.', 'You were meant to fold.'],
    Talk.comeback: ['I should have finished you.', 'So you do have teeth.'],
  },
  BotStyle.maniac: {
    Talk.caught: ['Worth it!', 'And I would do it again!'],
    Talk.comeback: ['Back from the dead! I love it!', 'You were GONE!'],
  },
  BotStyle.grinder: {
    Talk.caught: ['It works often enough.', 'Right play. Wrong caller.'],
    Talk.comeback: ['That was a long way back.', 'Three blinds to this. Tidy.'],
  },
  BotStyle.fish: {
    Talk.caught: ['I thought I had something!', 'It looked better a minute ago.'],
    Talk.comeback: ['See? Never fold!', 'Told you chips come back.'],
  },
  BotStyle.trapper: {
    Talk.caught: ['Well. You weren’t meant to see those.', 'How embarrassing.'],
    Talk.comeback: ['I did wonder where you’d gone.', 'Playing dead, were we?'],
  },
  BotStyle.bully: {
    Talk.caught: ['You called THAT?', 'Nobody calls that.'],
    Talk.comeback: ['I had you.', 'Don’t get used to it.'],
  },
  BotStyle.sheriff: {
    Talk.caught: ['Undercover work.', 'Tell no one.'],
    Talk.comeback: ['Where did those chips come from?', 'I’ll need to see some paperwork.'],
  },
  BotStyle.nit: {
    Talk.caught: ['This is why I don’t.', 'One time. One.'],
    Talk.comeback: ['I’d have given up.', 'Patience does work, then.'],
  },
  BotStyle.gambler: {
    Talk.caught: ['Can’t win them all.', 'It was a good price.'],
    Talk.comeback: ['I’d have paid good odds on that.', 'Now that is a heater.'],
  },
  BotStyle.copycat: {
    Talk.caught: ['It works when you do it.', 'I had a good teacher.'],
    Talk.comeback: ['I’ll be needing the recipe.', 'My turn to do that next.'],
  },
  BotStyle.wildcard: {
    Talk.caught: ['I forgot what I had.', 'That was a guess.'],
    Talk.comeback: ['Even I didn’t see that coming.', 'You were out, surely?'],
  },
};

/// Turning their cards up when they didn't have to, in each voice.
const _showLines = <BotStyle, Map<Talk, List<String>>>{
  BotStyle.rookie: {
    Talk.showBluff: ["I had nothing! Is that allowed?", "I can't believe that worked!"],
    Talk.showStrong: ["See? I really had it!", "I just wanted you to see them."],
  },
  BotStyle.rock: {
    Talk.showBluff: ["Once a year.", "Don't get used to it."],
    Talk.showStrong: ["I had it.", "As always."],
  },
  BotStyle.shark: {
    Talk.showBluff: ["You folded to this.", "Read it and weep."],
    Talk.showStrong: ["You got off lightly.", "Good fold. For once."],
  },
  BotStyle.maniac: {
    Talk.showBluff: ["HAHA! NOTHING! I had NOTHING!", "Look at this garbage! I WON!"],
    Talk.showStrong: ["And you thought I was kidding!", "BOOM! Real ones!"],
  },
  BotStyle.grinder: {
    Talk.showBluff: ["The numbers liked it.", "It only has to work one time in three."],
    Talk.showStrong: ["For your notes.", "Standard."],
  },
  BotStyle.fish: {
    Talk.showBluff: ["Oops, wrong hand!", "I thought that was a flush."],
    Talk.showStrong: ["Look, pretty ones!", "Why did you all go?"],
  },
  BotStyle.trapper: {
    Talk.showBluff: ["Did I look nervous?", "The other kind of trap."],
    Talk.showStrong: ["You nearly walked in.", "Next time, stay a while."],
  },
  BotStyle.bully: {
    Talk.showBluff: ["That's all it took. Pathetic.", "I didn't even look at them."],
    Talk.showStrong: ["Smart. Stay scared.", "You don't want any of this."],
  },
  BotStyle.sheriff: {
    Talk.showBluff: ["Case closed. No evidence.", "I'd have arrested me for that."],
    Talk.showStrong: ["The evidence.", "All above board, folks."],
  },
  BotStyle.nit: {
    Talk.showBluff: ["I need to lie down.", "Please forget you saw that."],
    Talk.showStrong: ["I waited two hours for these.", "And nobody paid me."],
  },
  BotStyle.gambler: {
    Talk.showBluff: ["The house always bluffs!", "Double or nothing? I had nothing!"],
    Talk.showStrong: ["Jackpot, and no customers!", "You'd have lost the farm."],
  },
  BotStyle.copycat: {
    Talk.showBluff: ["Learned that one from you.", "Your trick. Works nicely."],
    Talk.showStrong: ["Even I get my own cards sometimes.", "You'd have shown them too."],
  },
  BotStyle.wildcard: {
    Talk.showBluff: ["Huh. So that's what I had.", "Surprise! To me as well."],
    Talk.showStrong: ["Oh, these are good, aren't they?", "Didn't see that coming, did you?"],
  },
};

String talkLine(BotStyle style, Talk talk, Random rng) {
  final options =
      _lines[style]?[talk] ??
      _rareLines[style]?[talk] ??
      _showLines[style]?[talk] ??
      _tourneyLines[style]![talk]!;
  return options[rng.nextInt(options.length)];
}
