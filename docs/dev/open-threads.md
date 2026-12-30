# Open threads

First guesses and loose ends. Update a line when Luca settles it.

- Store prices, set prizes, daily challenge rewards, the streak ladder and
  mastery's rewards, all rescaled in 1.18: a day of light play pays some 700
  pips (something small a day, a showpiece in a week); the Gameplay shelf is
  15,000 / 25,000 / 100,000 (the Final Table itself pays 500,000).
- Bot-game payout rates (`Account.winnings` 0.6 / 1.25 / 1.75 / 2.5).
- What an app says it owns (Extra Hard, ranks) is believed: the referee has
  no list of what's bought, so a changed app could claim it.
- Cash stakes / unlocks, Blackjack table limits and online tables' rules,
  boss stakes / quirks, tournament buy-ins, Blackjack Showdown numbers.
- The Launch tab's colours (`NumbersTab`): green from half of invited
  people finishing a game, yellow from a quarter, no colour under 5 people.
  The server alerts' marks (RELEASE.md section 5): 5 errors in 5 minutes,
  95th percentile over 3 s, AUD 50.
- Tournament and Boss Tables are bots only (friends later).
- Play's Data safety form still needs the online pips balance (App
  activity > Other actions) and User IDs as required.
- 1.18's measured limits: a rank is right to about 95 after 30 two-player
  games of skill, 150 at the luckiest full tables. Farkle's Extra Hard
  beats Hard only a little (27.5% of four-player games): mostly luck. The study clearly beats players with a
  strong habit (never call, overbid), barely a steady one. Blitz and Crazy
  Eights' last mastery layers are the longest (some 80 games a task).
- `test/online/idle_online_test.dart` now and then (1 in 14) sees some 20 to
  40 frames asked for in 5 s of waiting: something short moves; not found yet.
- After Hours, a Hard bot in your chair: winning the table fell from 30-54%
  to 22-26%; outlasting the boss is clearly harder only at Lou's. Not
  measured in five-card. Blackjack ranks: perfect book play is 1290, a casual
  player may sit near 600; oddly styled bots show their level's number but
  play below it.
