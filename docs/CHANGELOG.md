# Duel change log

Running list of requested changes and when each one landed.

**How to read it**

- `[ ]` planned · `[~]` in progress · `[x]` done · `[-]` dropped
- Done items end with `→ version · date · commit`.
- Item numbers (e.g. **1.2**) stay fixed, so you can say "do 1.2 next".
- New requests go at the bottom of the current revision, or into a new
  revision section.

---

## Revision v0.1 (requested 2026-10-10)

### 1. Setup

- [x] **1.1 Pipeline:** the same build and release pipeline as Darkroom:
  APK, AAB and ad-hoc signed IPA under Releases (`build-N`), `main` builds
  to Play internal testing, promote-to-closed workflow, store listing from
  `fastlane/`, release signing from repo secrets. → 0.1.0 · 2026-10-10
- [x] **1.2 Placeholder app:** home screen with Play online / Play vs bot
  (coming soon) and About. → 0.1.0 · 2026-10-10
- [x] **1.3 Privacy policy:** `docs/PRIVACY.md`, written for online play
  (accounts, usernames, match data) with the backend still to be chosen.
  → 0.1.0 · 2026-10-10
- [ ] **1.4 Play Console setup:** Luca's one-time steps in
  `docs/RELEASE.md` section 1.

### 2. Games

- [x] **2.0 User story:** recorded in `docs/VISION.md` (party model,
  shared menus, games as plug-ins, GamePigeon-easy invites, phases).

- [x] **2.1 Pick the backend and sign-in** for online play, then update
  `docs/PRIVACY.md` and the Data safety form to match. Done in 11.1 / 11.2
  (Firebase, anonymous sign-in; the Data safety form is still Luca's, see
  CLAUDE.md's open threads). → 0.6.0 · 2026-10-16
- [x] **2.2 First card game** vs a bot: Texas Hold'em (see 3.4).
  → 0.2.0 · 2026-10-10
- [x] **2.3 First card game** online: Texas Hold'em (11.5).
  → 0.7.0 · 2026-10-16

## Revision v0.2 (requested 2026-10-10)

Ships as app version **0.2.0**.

### 3. Platform and poker

- [x] **3.1 Connection bar** at the top: Bots | Friend. Bots: difficulty
  (Easy / Normal / Hard, mixed personalities) and bot count 1-5. Friend:
  Party button. → 0.2.0 · 2026-10-10
- [x] **3.2 Game picker** greys out games that don't fit the player count
  (you + bots, or your party). Hold'em, plus Crazy Eights, Go Fish and
  Four in a Row as "Soon". → 0.2.0 · 2026-10-10
- [x] **3.3 Party screen** (online later): you as host, Invite a friend,
  "Who picks the game": Host decides / Vote / First come.
  → 0.2.0 · 2026-10-10
- [x] **3.4 Texas Hold'em Sit & Go vs bots**, 2-6 players, no-limit:
  1,500 chips; blinds up every 6 hands heads-up, 8 at 3-4 players, 10 at
  5-6. Side pots, all-ins, splits, proper heads-up blinds. Fold / Check or
  Call / Raise with - and + in big blinds (hold to repeat), Min, 1/2 Pot,
  Pot, All-in. Bots: Rookie, Rock, Shark, Maniac. → 0.2.0 · 2026-10-10
- [x] **3.5 Cartoon look:** Fredoka font, thick outlines, chunky buttons,
  drawn suits, card backs and bot faces. → 0.2.0 · 2026-10-10
- [x] **3.6 Later:** progressive currency across games (replaces the
  fixed buy-in). → pips, see 6.3 · 0.4.0

## Revision v0.3 (requested 2026-10-10)

Ships as app version **0.3.0**.

### 4. Poker feel

- [x] **4.1 Hand cheat sheet:** the hand name under your cards is bigger
  and tappable; it opens all ten hands, best first, with examples, your
  row outlined ("You") and scrolled to, your best five on top.
  → 0.3.0 · 2026-10-10
- [x] **4.2 Your deal:** when the button reaches you, tap or swipe the
  deck to riffle-shuffle (animation + haptics), then Deal (after at least
  one shuffle). → 0.3.0 · 2026-10-10
- [x] **4.3 Fix:** "Blinds up!" notice never showed. → 0.3.0 · 2026-10-10
- [x] **4.4 Read the result:** after a showdown the table waits for **Next
  hand** (bot games: no time limit; `resultTimeout` 10 s for online games,
  with a countdown on the button). Hands won by folds move on by
  themselves. → 0.3.0 · 2026-10-10
- [x] **4.5 Vote ties → coin toss:** in an online party with Vote on, a
  tie is settled by a coin toss: a gold coin with a tied game on each face
  flips, spins and lands on the winner ("Crazy Eights it is!"). Decided
  before the toss (server-side online) so every phone shows the same
  result. `tallyVotes` / `tossCoin` in `features/party/vote.dart`; party
  screen has "Try the coin toss" until online play exists.
  → 0.3.0 · 2026-10-10
- [x] **4.6 Game previews:** tapping any game opens a preview first: the
  basic rules, an estimated time for your player count, a sample board,
  and Play! / Nevermind. Only Play! counts (in a party it will be your
  vote / pick; previews never vote or start a coin toss). Games that can't
  start yet still preview, with the reason over a greyed Play!.
  → 0.3.0 · 2026-10-10

### 5. Crazy Eights and help

- [x] **5.1 Crazy Eights vs bots** (you + 1-3 bots): classic rules (match
  suit or number, eights wild + name a suit, draw one if stuck and play it
  if it fits, first out wins; 7 cards heads-up, 5 with 3-4; reshuffle when
  the deck runs out; blocked game: fewest cards wins). Bots: Easy (any
  card), Normal (saves eights, steers to its long suit), Hard (also plays
  into suits a nearly-out player lacks). → 0.3.0 · 2026-10-10
- [x] **5.2 Animations:** deal, cards fly to the pile from whoever played,
  draws fly from the deck, the named suit pops up after an eight, "Last
  card!", suit confetti when you win. → 0.3.0 · 2026-10-10
- [x] **5.3 Commentary:** a line under the top bar says what just happened
  and what you can do ("Your turn: play a heart or a 7, or an 8 (wild)"),
  with the suit to follow; playable cards lift and glow. → 0.3.0 · 2026-10-10
- [x] **5.4 How to play in every game:** a ? button in the top bar opens
  the game's guide by stage, "You are here" on the current one (poker:
  deal, preflop, board, betting tools, showdown, winning). → 0.3.0 · 2026-10-10

## Revision v0.4 (requested 2026-10-10)

Ships as app version **0.4.0**.

### 6. Two more games, money, profile, settings

- [x] **6.1 Go Fish vs bots** (you + 1-5 bots): ask a player for a rank
  you hold, take all they have and go again, else fish from the pond (go
  again if you fish what you asked for); four of a kind is a book; most
  books wins. Speech bubbles, cards fly between hands and from the pond,
  book pops, commentary, guide. Bots: Easy (random asks), Normal (recent
  memory), Hard (remembers every ask). → 0.4.0 · 2026-10-10
- [x] **6.2 Four in a Row vs a bot:** 7 x 6 board, discs drop and
  bounce, the winning four glow; hints mark a column you can win in (star)
  or must block (arrow). Bot looks ahead with minimax: Easy 2 moves (and
  slips), Normal 4, Hard 7. First move alternates. → 0.4.0 · 2026-10-10
- [x] **6.3 Pips (universal currency):** start with 100. Free games win
  nothing; stake on a game (picked in the preview) and a win pays the
  stake back plus stake x opponents (Easy x0.5, Normal x1, Hard x1.5); a
  loss or leaving early costs the stake; a tie returns it. Out of money:
  stake 1 anyway and go into debt, paid back from winnings (no time
  limit). → 0.4.0 · 2026-10-10
- [x] **6.4 Profile:** name, face (8 to pick), wallet, and your record
  per game. Button top-left on home. → 0.4.0 · 2026-10-10
- [x] **6.5 Settings** (gear next to the profile): Match phone / Light /
  Dark, every screen and game follows; money shown as pips (Duel's own),
  US dollar, euro, pound, yen or Australian dollar (display only).
  → 0.4.0 · 2026-10-10
- [x] **6.6 Harder bots:** Hard plays tight in every game (see 6.1, 6.2).
  → 0.4.0 · 2026-10-10

### 7. Faces and landscape

- [x] **7.1 Build your face:** in the profile pick a colour, head shape,
  face and hat, four of each (more to unlock later). Bots keep their own
  looks. → 0.4.0 · 2026-10-11
- [x] **7.2 Landscape:** every screen and game works with the phone on its
  side and follows the phone's auto-rotate setting (Android
  `screenOrientation="user"`; iOS honours the rotation lock). Games put
  the table on the left and the top bar, commentary and buttons in a
  panel on the right; menus split into two columns. → 0.4.0 · 2026-10-11
- [x] **7.3 Rotation fade:** turning the phone fades the new layout in.
  → 0.4.0 · 2026-10-11
- [~] **7.4 Glitch sweep:** `test/sweep_test.dart` renders every screen
  and game light / dark, upright / on its side, with the How to play
  sheet. More testing to come.

## Revision v0.4.1 (requested 2026-10-11)

Ships as app version **0.4.1**.

### 8. Staking fixes

- [x] **8.1 Fix:** holding the stake − down to Free left the button stuck
  down and + / − dead. A button switched off while held now lets go
  (`ToonButton`; also covers the poker raise ±). → 0.4.1 · 2026-10-11
- [x] **8.2 Stake row labelled:** "Your stake" with what you have (or your
  debt) and an (i) that opens "How staking works" (`stakeRules`, shared
  with Settings). → 0.4.1 · 2026-10-11
- [x] **8.3 Dark mode suits:** black suits off the cards (Crazy Eights
  suit picker, suit burst, confetti) get a light outline in dark mode;
  on cards and light chips they stay plain (`SuitIcon(onLight:)`).
  → 0.4.1 · 2026-10-11

### 9. Spades

- [x] **9.1 Blank template:** Spades on the picker as "Soon" (2–4
  players, rules, time, sample board in the preview). `lib/games/spades/`:
  `engine/spades.dart` (deals 13 each, two-handed or partners; bids and
  tricks to come), `ui/spades_screen.dart` (`SpadesScreen` on the shared
  `GameLayout`, shows your hand; `spadesGuide`). Switch it on with an
  `open` in its catalog entry. → 0.4.1 · 2026-10-11
- [x] **9.2 Spades vs bots** (v0.5): two-handed (draw your 13: keep the
  top card or pass for the next) or four players in teams (bot partner
  opposite). Bids with Nil (+/-100), spades break, bags (10 cost 100),
  -200 loses; play to 150 / 250 / 500, picked in the preview
  (`GameChoice`). Spades only takes 2 or 4 players (`playerCounts`);
  stakes count the other team only (`opponentsFor`). Bots: Easy (rough
  bids, some random cards), Normal (calibrated bids, cheap wins, lets a
  winning partner have it), Hard (card memory, knows who's out of a suit,
  covers a partner's Nil and busts opponents', ducks bags).
  `tool/spades/simulate.dart` for tuning. → 0.5.0 · 2026-10-12

### 10. Play at home

- [x] **10.1 Play at home:** a yellow "Play at home" button in every
  game's preview opens a follow-along guide for playing with your own
  cards (or board): What you need (which deck and how many, how many
  players, extras like chips or paper), then Setup / Gameplay / Winning as
  numbered steps, written for someone who has never played. Next walks
  through the parts. `HomeGuide` / `HomeGuideScreen` in
  `core/help/home_guide.dart`; each game's text in its folder
  (`at_home.dart`), `GameInfo.atHome`. → 0.4.1 · 2026-10-11

### 11. Online

- [~] **11.1 Online plan:** platform, roadmap, problems and limitations in
  `docs/ONLINE.md`. Decided: live first (play-by-turn later), money works
  like bot games (free, optional stakes; server wallet), Apple Developer
  account likely.
- [x] **11.2 Online foundations** (requested 2026-10-15: "do whatever you
  can on your end, then tell me what I have to do"): shared rules package
  (`packages/duel_engine`), Firebase in the app (off until configured;
  iOS + Android builds checked), the referee (`server/`: parties, Four in a
  Row moves, turn timer, rematch; tested on the Firestore emulator),
  security rules, deploy pipeline (`online.yml`, `setup_gcp.sh`). Luca's
  steps: `docs/ONLINE.md`, "Your steps".

- [x] **11.3 Play with a friend** (requested 2026-10-16): Friend mode
  goes live. Start a party (6-letter code, Copy invite) or join with a
  code; who's here, a crown on the host. The host picks games from home
  (only Four in a Row online so far; the others say "Online soon"); Play!
  opens it on both phones. Four in a Row online: your disc drops at once,
  45 s turns with a ring round the face, auto-move / forfeit on time,
  Rematch (both tap) or Back to party; leaving mid-game gives it up.
  Stakes: the host sets one, each phone puts it in and settles it (server
  wallet later). Reopening the app goes back to your party. Later: invite
  links, QR code, vote / first come. → 0.6.0 · 2026-10-16
- [x] **11.4 Face builder, simpler** (2026-10-16): your face on top, then
  a 2x2 of Colour / Shape / Face / Hat, each showing just that part with
  ‹ › arrows (was a grid of whole faces). → 0.6.0 · 2026-10-16

- [x] **11.5 Bots in online games + Texas Hold'em online** (2026-10-16):
  the host adds bots on the party screen (each with its own Easy / Normal
  / Hard, up to a table of 6); the server plays them. Hold'em goes online
  first: the server keeps the deck, each phone gets only its own two
  cards, everyone else's show at a showdown. Same table and animations as
  against bots, a 45 s turn clock, leaving folds you out while the rest
  play on, Rematch when the table's done. Decided for later: Spades
  partners: the host is asked who their teammate is. → 0.7.0 · 2026-10-16
- [x] **11.6 Everyone's out but the bots** (2026-10-16): when the last
  person busts, the bots aren't played out: they're ranked by their
  chances (each place drawn with odds by stack), so the game ends with a
  real 1st-to-last lineup. The game-over card shows the lineup (filling in
  while others still play) and says when bots were placed that way.
  → 0.7.0 · 2026-10-16

- [x] **11.7 Old games clean themselves up** (2026-10-16): every server
  document carries `expireAt`; Firestore's auto-delete (TTL, switched on
  by `online.yml`) removes games, their secret deck and private hands a
  day after the last move, and parties (with their codes) 30 days after
  the last change. Server only.

### 13. Blitz (a house game by a friend of Luca's)

- [x] **13.1 Blitz vs bots** (requested 2026-10-18): castles of 7 (face
  down, top face up), hands of 4; draw, then strike / scout / fortify /
  pair (once a turn, then go again) / BLITZ (five of a colour knocks down
  every face-up card in a castle, then another whole turn). Aces wild
  values (and hit face-down cards), own colour for a Blitz. Wars as an
  on / off choice with an (i): the smallest castle keeps its card, ties
  all lose, never your last card. 2–4 players one deck, 5–6 two (shown
  in the preview and the game). Bots by difficulty (`tool/blitz/
  simulate.dart`: Hard wins most, 30–60 turns a game, no stalls). Liberties
  taken: you must act (Pass only when nothing is possible); a pair needs
  two real values (Aces don't pair anything); a fortify puts the face-down
  card on, then the face-up one on top; Aces don't fight in wars; a Blitz
  spends your lowest five of the colour (keeping Aces and pairs); over 400
  turns the biggest castle wins. Online next. → 0.8.0 · 2026-10-18
- [x] **13.2 Aces only wild from your hand** (2026-10-18; undone by 13.5): an Ace in a
  castle is just an Ace, so only another Ace can strike (or fortify) it;
  an Ace from your hand still matches anything, face down too. Guides
  updated. → 0.8.2 · 2026-10-18
- [x] **13.3 Bubbles don't hide cards** (2026-10-18): Blitz's speech
  bubbles ("Strike!", "-1"…) sit over the player's face instead of their
  castle, and fade out after 2.5 s. → 0.8.2 · 2026-10-18
- [x] **13.4 War scene** (2026-10-18): a war covers the felt: "WAR! over
  7s", the fighters' faces with crossed swords that swing in and clash
  (two face off; three to six stand in a ring round the swords), then
  whoever lost a card tumbles off the bottom (-1) while the rest hold
  their ground (shield), with a line saying who lost what. "Nobody
  falls" when it's everyone's last card; several wars play one after
  another. The game waits for it (`fighting`). `WarScene`,
  `war_scene_test.dart`. → 0.8.2 · 2026-10-18
- [x] **13.5 Aces wild in castles again** (2026-10-18): 13.2 was a
  misremembered rule; back to the original: any card strikes (or
  fortifies onto) an Ace, and an Ace from your hand matches anything.
  → 0.8.3 · 2026-10-18
- [x] **13.6 Castle cards move, not pop** (2026-10-18): a card that goes
  lifts off and fades while the row slides together; a new card drops in;
  a card turning over flips. A war's result waits for its scene: the
  table shows the castles as they stood before the fight (`War.before`,
  `BlitzController.castle`) until it's over. → 0.8.3 · 2026-10-18
- [x] **13.7 New game pictures** (2026-10-18): the home tiles get little
  scenes (`lib/games/tile_art.dart`): Blitz a fighter plane firing cards,
  Hold'em pocket Aces with a chip stack, Crazy Eights an 8 with the four
  suits whirling round it, Go Fish a fish that's caught a card, Four in a
  Row a disc dropping into the board, Spades a garden spade whose blade is
  a spade. The picture now grows to fill its tile. → 0.8.3 · 2026-10-18
- [x] **13.8 Face builder: only the changed box swaps** (2026-10-18):
  each part box was keyed by the whole face, so changing one part popped
  all four; now each is keyed by its own part. → 0.8.3 · 2026-10-18
- [x] **13.9 Never more than 5 in hand** (2026-10-18): every turn uses one
  card (draw to 5, end on 4). With nothing to hit, scout or fortify you
  used to pass and keep all five (then draw a sixth); now you throw a card
  of your choice away (`Discard`; bots pick their least useful). A test
  checks the hand sizes through 60 bot games. → 0.8.3 · 2026-10-18

### 14. Texas Hold'em, more fun with bots (requested 2026-10-18)

- [x] **14.1 Chips**: stacks of round chips with depth, edge stripes
  and a shine, coloured by value (yellow 1,000, purple 500, black 100,
  green 25, red 5, white 1; `ui/chips.dart`); bets slide out from the
  player each time they put more in; the pot is up to three stacks.
- [x] **14.2 The deal**: cards spin out from the dealer one at a time,
  round the table from the dealer's left, twice; yours flip over as they
  land (`PokerController.dealGap`).
- [x] **14.3 Bots take their time**: 2–10 s a move, mostly 2–4, longer
  when there's a lot to call; a "…" bubble while they think; **Skip**
  hurries them until it's your move or the next hand (offline only).
- [x] **14.4 Table talk**: each bot look has a voice (rookie nervous, rock
  terse, shark smug, maniac loud) and now and then says something after
  an all-in, a big raise, folding to you, winning, losing, a lucky
  win or being knocked out (`ui/table_talk.dart`).
- [x] **14.5 All-in drama**: when it's all in the cards turn up with each
  hand's chance to win (`duel_engine/poker/odds.dart`), an ALL IN!
  banner, and the board deals slowly with the chances updating.
- [x] **14.6 Big pots**: "BIG WIN!" / "HUGE POT!" slams in, chips rain,
  and stacks count up to their new size.
- [x] **14.7 Shuffle quips**: past 10 shuffles "Not random enough for
  you?", past 20 "The cards are getting dizzy…", past 30 "They're
  shuffled. Promise."
- [x] **14.8 Fixes**: money under names was black on dark grey in dark
  mode (now white like the name; checked every game, two icons fixed
  too); the yellow outline on winning cards is a ring with rounded corners
  that fits the card; folded cards slide off to the middle; the seats
  keep their animations when the pot or a banner appears.
  → 0.8.3 · 2026-10-18

### 15. Party games: leaving and coming back (requested 2026-10-19)

- [x] **15.1 Leaving ends or pauses, never limps on**: with only one
  person left (among bots) the game ends: whoever left loses their stake,
  the rest get theirs back. A one-on-one with no bots: the one who stays
  wins. Two or more still in: the game pauses (nobody can move) and the
  host chooses **Bring in a bot** (it plays the seat from where it is) or
  **End the game**; after 30 s any phone brings in the bot. If the host
  left, the next person still playing becomes host and decides.
- [x] **15.2 Game In Progress**: whoever left sees it on that game's Play
  button (and Rejoin on the party screen): they take their seat back as it
  stands (from the bot, or straight back during the pause), and the stake
  they lost by leaving comes back (`Account.leftGame` / `takeBack`). The
  game no longer pulls a leaver back in by itself.
- [x] **15.3 One game at a time**: no new game while one is live (the
  others say "In progress"); the host can end it for everyone from the
  party screen (**End game**, stakes back); one untouched for 10 minutes
  is ended when a new one starts. Leaving the party leaves its game too.
  A rematch is for those who stayed.
- [x] **15.4 Every phone sees the same**: it's all on the server's match
  (`left`, `standIns`, `paused`), the phones only show it. Referee:
  `decide`, `rejoin`, `endMatch` (+ routes); tests: `server/test/
  lobby_test.dart` (incl. random leaving / rejoining / deciding), the
  Firestore emulator, and `test/online/lobby_flow_test.dart` (three
  phones). → 0.8.5 · 2026-10-19

### 16. Hold'em like a real table (requested 2026-10-20)

- [x] **16.1 Bots that think like players** (`duel_engine/poker/bot.dart`):
  they put each opponent on a range of hands (from position, raises,
  calls, and what they've seen them do this game) and weigh their cards
  against it; open wider late, steal blinds, 3-bet, defend; c-bet,
  double-barrel, check-raise, slow-play, semi-bluff draws; bet sizes in
  their own way; tighten up near the money and push / fold when short.
  Hard reads you fully, Easy plays loose and doesn't read at all (Hard
  beats Easy about 2 games in 3 in `tool/poker/simulate.dart`).
- [x] **16.2 They study you** (`poker/reads.dart`, `TableReads`): every
  action is noted (hands played, raises, aggression, folds to bets,
  showdowns, bluffs caught, big-bet sizing honesty); bots exploit what
  they see (bluff the folders, call the bluffers, believe honest bettors).
- [x] **16.3 Tells and tilt**: each bot's thinking time follows its own
  pattern (some tank with a bluff, some with a monster, some are
  unreadable); losing a big pot puts them on tilt for a while.
- [x] **16.4 Nine personalities, hidden**: Rookie, Rock, Shark, Maniac,
  plus Grinder, Fish, Trapper, Bully, Sheriff, each with its own voice.
  Bots get random names (120) and random faces; you work out who's who
  from play. The summary reveals them.
- [x] **16.5 Read cards**: tap any player (or yourself) for their numbers
  and notes in plain words ("Folds to bets often: a good one to bluff").
- [x] **16.6 Table info**: your place, your stack in big blinds, the
  average stack, a trophy on the chip leader, and **Hands**: the last 20
  hands, action by action, with the cards that were shown.
- [x] **16.7 Pot odds and outs** by your buttons ("Pot odds 3.0 : 1 · you
  need 25%", "9 outs · 35% to hit by the river"); Settings can hide it.
- [x] **16.8 Game summary**: your hands won, biggest pot, best bluff and
  hands played, then the whole lineup in finishing order, each with a line
  picked from their most stand-out stat ("Caught bluffing 3 times, never
  blushed.") and what each bot really was. → 0.8.6 · 2026-10-20
- [x] **16.9 Online bots on the new brain** (2026-10-20): the referee
  rebuilds the table's memory (`TableReads`) as it replays each hand, so
  party bots read everyone like offline. Every seat gets a hidden random
  style at the start (no two alike; matches started earlier still play by
  look), revealed in the summary once it's over. Each bot move carries
  its thinking time (`[kind, amount, tempo%]`, only for bots); phones
  show it (1–4 s, `onlineThinkMs`) while you're in the hand, and the next
  person's clock allows for it. → 0.8.7 · 2026-10-20

### 17. Faces, redrawn (requested 2026-10-20)

- [x] **17.1 More parts, all open**: skin (16 tones), head (6 shapes),
  eyes (14), nose (7), mouth (14), hair & hats (28: afro, bob, bun,
  mohawk, beanie, cowboy, top hat, wizard, party hat, chef, viking, halo,
  horns, bunny and cat ears, pirate, headphones…) and extras (15:
  glasses, shades, monocle, eyepatch, beard, goatee, mustache, scar,
  earrings…). Unlocks can come later; everything is open for now.
- [x] **17.2 Polished look**: same thick outlines, now with ears, soft
  shading and highlights; each face is fitted so tall hats and wide hair
  stay in the circle (`core/avatars/face_art.dart`).
- [x] **17.3 Face builder**: a tab per part and a grid of every option
  drawn on your own face (close-ups for eyes, nose and mouth), plus
  **Surprise me**.
- [x] **17.4 Bots wear them too**: random faces offline; online bots get a
  face from their name, the same on every phone. Faces saved by older
  versions come back as the nearest new ones, and older apps still see a
  sensible face. → 0.8.6 · 2026-10-20

### 18. More games online; how a party picks (requested 2026-10-21)

- [x] **18.1 Crazy Eights, Go Fish and Spades online** with the party and
  its bots. The referee keeps a seeded deal and the log of moves
  (`server/lib/src/card_games.dart`, `SeededCardGame`); each phone
  rebuilds the same table, turned so you sit at the bottom, and plays the
  others' moves through it (`core/online/online_link.dart`: `OnlineLink`,
  `OnlineGameFrame`). Same 45 s turn clock, leaving / bot or end /
  rejoin, stakes and rematch as the other online games. Trade-off for
  now: phones get the shuffle seed, so a hacked app could see other
  hands (the app never shows them); Hold'em keeps its private deck.
- [x] **18.2 Spades partners**: four players each pick a partner in turn
  (secretly, or no preference); two who pick each other always play
  together, the rest is the best fit, a coin toss between equals. Then the
  deal. Spades online is for 2 or 4.
- [x] **18.3 Who picks the games**, chosen when the party is made: **the
  host**, **a vote** (everyone votes from the game's preview; when all
  have, the most votes wins, a coin toss on a tie, at the smallest stake
  voted for it) or **first come** (anyone can start a game).
- [x] **18.4 Blitz online**: done in 28.2. → 0.10.0 · 2026-10-24

### 19. Sound effects (requested 2026-10-21)

- [x] **19.1 Sounds**, free CC0 sounds from Kenney.nl (`assets/sounds`,
  `core/sound/sound.dart`, audioplayers): a soft tick on buttons and game
  tiles, shuffle and deal, cards played, chips bet and pots pushed, your
  turn, Four in a Row's disc landing, a Go Fish book. → 0.9.1 · 2026-10-21
- [x] **19.2 Wins and losses by size**: Hold'em a small pot / a big pot
  (the big-win splash: 30% of the chips in play
  and at least 20 big blinds) / the tournament; other games a
  hand, trick or knockout / the whole game. → 0.9.1 · 2026-10-21
- [x] **19.3 Tense moments**: a drum when an all-in runs out, Blitz wars
  get the drum, a clash and the fall. → 0.9.1 · 2026-10-21
- [x] **19.4 Settings**: Sound on / off and volume (on by default); mixes
  with music and follows the iPhone's silent switch. → 0.9.1 · 2026-10-21

### 20. Cards and coaching (requested 2026-10-21)

- [x] **20.1 Small cards show one suit**: under 44 px wide the little suit
  under the rank goes (it read as a smudge); the big one stays.
  → 0.9.1 · 2026-10-21
- [x] **20.2 Improve your game** (Hold'em, on the end-of-game board): up
  to four tips from how you played (`duel_engine/poker/coach.dart` over
  your `TableReads`): too many / too few hands for the table size,
  limping, raise and bet sizes, calling vs betting, folding to bets,
  c-bets, all-ins; then what went well. Needs 8+ hands. Other games
  later. → 0.9.1 · 2026-10-21

### 21. Music (requested 2026-10-21)

- [x] **21.1 Background music**, five CC0 tracks from OpenGameArt
  (`assets/music`, credits in `CREDITS.txt`): Lounge (8-bit bossa nova),
  Lo-fi, Tavern (medieval inn), Tiki (island exotica), Arcade (chiptune).
  Settings: pick one or Off, and a music volume of its own (default
  Lounge at half). Loops under everything, stops while the app is in the
  background. → 0.9.1 · 2026-10-21

### 22. Playing blind (requested 2026-10-21)

- [x] **22.1 Odds, outs and your hand** (the Hold'em setting): off now also
  hides what your hand is (the chart button just says "Hands" and outlines
  nothing) and the all-in chance badge. → 0.9.1 · 2026-10-21

### 23. Show or muck (requested 2026-10-21)

- [x] **23.1 Show or muck, every hand** (Hold'em, bots and online): lose a
  showdown and your cards stay down (Muck, the default) unless you tap
  Show; win with everyone folding and you can Show them too (a few
  seconds before the next deal). Mucked hands never reach the bots'
  memory or the other phones' tables; a shown bluff does, so the bots
  call you lighter (and say so). Not after an all-in runout (the cards
  are already up). Online: a `show` move the referee takes out of turn
  (`OnlineGame.aside`, the clock keeps running); the match carries
  `mucked` / `showed` per hand. Bots still always show. → 0.9.1 · 2026-10-21

### 24. Hold'em overlaps (requested 2026-10-22)

- [x] **24.1 Nothing on faces or names**: pots won land in front of the
  winner (where their bets sit), not on their avatar; seats low down the
  sides show their cards above them, out towards the edge (they ran into
  your hand; a full table's board is a touch smaller to make room); your
  Call / Raise badge sits beside your avatar (it covered the next seat's
  name). On its side: your bet sits just above your cards (it was on
  them), and the top middle seat's bet beside it (it was on its name).
  Checked on both phones, both ways, 2 to 6 players. → 0.9.1 · 2026-10-22

### 26. Frame rate (requested 2026-10-22)

- [x] **26.1 Full refresh rate**: Android now asks for the display's
  fastest mode at its resolution (`MainActivity.kt`; many phones held
  Flutter at 60 Hz). iOS already opted into ProMotion
  (`CADisableMinimumFrameDurationOnPhone`). → 0.9.2 · 2026-10-22
- [x] **26.2 Less redrawing** (older tablets): no screen had a repaint
  boundary, so any small animation (thinking dots, a pulse, a card
  sliding) redrew the whole table every frame. Now faces, cards, chip
  piles, the felt, game tiles, each part of a game screen and every
  looping animation draw on their own layer. In 20 s of a 6-player
  Hold'em hand: felt redrawn 1,217 → 1 times, faces 2,535 → 21, chip
  piles 172 → 7. → 0.9.2 · 2026-10-22

- [x] **26.3 Music switches fast** (took ~10 s on the tablet): an asset
  track was copied to a temp file before it could play, slow on old
  storage. Android now plays it straight from memory (falls back to the
  file if that fails); the old track stops at once; quick taps only play
  the last pick. Sound effects are copied out once in the background at
  launch instead of on their first play. → 0.9.2 · 2026-10-22

- [x] **26.4 Media volume, not the ringer** (Android): the sounds were
  set up as "respect silence", which Android files under ringtones (the
  ringer volume). Now they're game audio on the media volume, with no
  audio focus, so Spotify and the like keep playing underneath. iOS
  unchanged: mixes with other audio, follows the silent switch.
  → 0.9.2 · 2026-10-22

- [x] **26.5 Sounds in step, every time**: a shuffle is now one riffle
  (Kenney's card-fan-1, 0.76 s, the length of the shuffle animation)
  instead of a 3 s run of shuffles, and plays on every shuffle. Repeats
  used to drop out: on Android a low-latency player never hears its
  sound end, so asking it to play the same clip again did nothing, and
  each play loaded its file first (the lag). Now every recording has its
  own few players, loaded once at launch, stopped and replayed. Deal
  sounds follow each game's deal animation (Hold'em's ran 0.5 s late;
  the other games played a shuffle and then started 0.7 s late, with no
  shuffle on screen). → 0.9.2 · 2026-10-22

### 27. Newer version in the party (requested 2026-10-24)

- [x] **27.1 Update prompt**: every phone tells the referee its version
  when it makes or joins a party (`versions` per member). If someone has a
  newer x.Y than you, you're told once per version: "Update Duel?" with
  Update (Google Play / TestFlight) or Ignore. Nothing is blocked.
  → 0.9.3 · 2026-10-24
- [x] **27.2 The rule**: bump the middle number (x.Y.0) when old and new
  apps may not play well together online; the last number for anything
  else (CLAUDE.md). → 0.9.3 · 2026-10-24

### 28. Online: Blitz, pips, continuity (requested 2026-10-24)

- [x] **28.1 Never stranded on an old game**: when the party starts a new
  game while you're still on the last one's screen (someone left, it
  ended), the old screen closes and the new game opens; screens say which
  game they show (`showing` / `hidden`). Tested: a forfeit, then Crazy
  Eights, the host ending it, Hold'em, the host leaving the party.
  → 0.10.0 · 2026-10-24
- [x] **28.2 Blitz online**, 2–6 with bots, Wars on or off: the referee
  deals and checks every move; each phone turns the table round so you
  sit at the bottom (the engine's `origin`, so deals and wars come out the
  same). → 0.10.0 · 2026-10-24
- [x] **28.3 Pips online**: the referee keeps your balance
  (`wallets/{uid}`). The phone's balance (debt too) carries over the first
  time; bot games are reported as they settle (kept until the server has
  them, so offline play counts). Online stakes come out of everyone's
  pips at the start and the winner takes the pot (partners split it;
  bots put theirs in from the bank; ended early: stakes back for those
  still in, leavers lose theirs). You need the pips to play for them.
  → 0.10.0 · 2026-10-24

### 29. Hand order (requested 2026-10-25)

- [x] **29.1 Spades: suits alternate colour** in your hand: spades first,
  then red and black take turns wherever your cards allow (was black,
  red, red, black). → 0.10.1 · 2026-10-25

### 30. Frame rate on a 90 Hz Pixel (requested 2026-11-12)

- [x] **30.1 Full refresh rate, again**: Android 15+ may hold an app below
  the screen's rate to save power (Pixels with Smooth Display); Duel now
  opts out (`setFrameRatePowerSavingsBalanced(false)`), asks for the
  fastest mode by id and by rate, and asks again on every resume.
  → 0.10.2 · 2026-11-12
- [x] **30.2 Debug menu** (hold About in Settings): frame-rate counter
  (fps, slowest UI / GPU frame, slow frames), Flutter's frame graphs, a
  checkerboard of offscreen layers, what the screen runs at (from Android:
  current rate, the rates on offer, what Duel asked for, battery saver),
  and a 5-second smoothness test. → 0.10.2 · 2026-11-12

### 31. More fun against bots (requested 2026-11-13)

- [x] **31.1 Bounty bot**: one bot each game has a price on its head
  (target icon); knock it out for half your stake in bonus pips.
  → 0.10.3 · 2026-11-13
- [x] **31.2 Rivals**: Vinnie (Shark), Roxy (Maniac) and The Professor
  (Rock) take turns sitting in, play a level harder, greet you with your
  record, gloat or sulk; records in the profile. → 0.10.3 · 2026-11-13
- [x] **31.3 Achievements**: 11 to earn (7-2 win, bluffing the Rock,
  underdog all-in, comeback, bounty, rival, quads, royal, first / full /
  Hard wins); pop-up when earned, list in the profile. → 0.10.3 · 2026-11-13
- [x] **31.4 The story** of each game at the end (winner, biggest pot, bad
  beat, knockouts, comeback, best bluff, tilts). → 0.10.3 · 2026-11-13
- [x] **31.5 Hand of the game**: your best and worst decision, judged by
  your chances, the price and how it turned out. → 0.10.3 · 2026-11-13
- [x] **31.6 Boss tables and mini-tournaments**: built in 38.
  → 0.11.4 · 2026-11-17

### 32. Launch screen, suits, Poker Lounge (requested 2026-11-13)

- [x] **32.1 Launch screen**: Android and iOS open on Duel's yellow (no
  white flash), then the app's curtain: five cards fan out (red / black
  taking turns), "Duel" bounces in, a loading line ("Teaching the bots to
  bluff"); taps wait until start-up is done (sound, online; at least
  1.3 s, at most 5 s). → 0.10.3 · 2026-11-13
- [x] **32.2 Suits alternate in every game**: Crazy Eights, Go Fish (within
  a rank), Blitz and Spades sort with `sortBySuit` / `sortByRank`; noted in
  CLAUDE.md for future games. Blitz used to group reds then blacks.
  → 0.10.3 · 2026-11-13
- [x] **32.3 Poker Lounge**: the Hold'em tile becomes the Poker Lounge (an
  evening look: navy, felt, gold). Inside: the connection bar, Sit & Go
  (the game we have), Cash Games, Tournament and Boss Tables (explanation
  screens for now), your poker record, the rivals' board, achievements,
  tip of the day, the hands, Play at home. → 0.10.3 · 2026-11-13
- [x] **32.4 Cash Games** (25), **Tournament** (18 players, 3 tables,
  top 3 paid), **Boss Tables** (5 bosses, a ladder): cash games in 33,
  the other two in 38. → 0.11.4 · 2026-11-17

### 33. Cash games (requested 2026-11-13)

- [x] **33.1 Shared tables online**: one table per stake (Kitchen Table,
  Back Room, High Rollers, Penthouse), shared by everyone with the app;
  sit in an open seat or a bot's, see who's at each table (your party
  starred), buy in with 50–100 big blinds of your pips, top up, cash out
  any time (mid-hand: what you've bet stays). The referee deals and plays
  the bots; with nobody seated the bots "play on" in quick sums, so the
  tables have moved on when you come back. Two missed turns and you're
  stood up (chips back); a table everyone abandoned is tidied up when
  someone opens the lobby. → 0.11.0 · 2026-11-13
- [x] **33.2 Local tables**: no connection (or the server down), the same
  four tables run on the phone, their bots playing on by the clock; a
  small Local / Online marker in the lobby and at the table. Local chips
  are kept, so closing the app cashes you out next launch.
  → 0.11.0 · 2026-11-13
- [x] **33.3 Unlocks and bots**: a table unlocks once your balance covers
  its full buy-in; easy bots at the Kitchen Table, normal in the Back
  Room, hard above. → 0.11.0 · 2026-11-13

### 34. Say the right currency (requested 2026-11-13)

- [x] **34.1** Every description follows the currency picked in Settings:
  amounts in it ("$5,000"), and "money" where pips was a word ("Not
  enough money to buy back in", "Your money"); the staking rules, the
  cash lobby (locked tables now say what unlocks them), the lounge's
  explanations and the referee's messages (now currency-neutral).
  → 0.11.0 · 2026-11-13

### 35. Faces, money, a smoother lobby (requested 2026-11-13)

- [x] **35.1 Debug menu: set money** to any amount (or 0 / 1k / 10k /
  100k / 1M); it goes to the server like a bot game's result, so it
  sticks online. → 0.11.1 · 2026-11-13
- [x] **35.2 Faces for the characters** (`CharacterFaces`): Vinnie (top
  hat, mustache), Roxy (pink, mohawk), The Professor (monocle, tuft);
  bosses Lucky Lou (cowboy, wink), Granny Gold (bun, glasses), Captain
  Chaos (pirate, eyepatch), The Mime (pale, beanie, tear), Madame Nine
  (wizard hat, earrings); shown at the table, on the rivals' board and
  the Boss Tables screen. → 0.11.1 · 2026-11-13
- [x] **35.3 Cash lobby waits for the shared tables** ("Finding the
  tables…", up to 4 s) instead of flashing the local ones first.
  → 0.11.1 · 2026-11-13

### 36. Pick your seat (requested 2026-11-14)

- [x] **36.1** Sitting at a cash table, you tap an open seat first (the
  table from above); online the referee seats you there if it's still
  open, else in another open seat. A full table: a bot gets up for you,
  never one you pick. → 0.11.2 · 2026-11-14

### 37. Cash tables never stall (reported 2026-11-17)

- [x] **37.1 Fix: bots hung up online** (mostly after a while at the
  table): the phone was still showing the bots think when the server
  dealt the next hand, lost the rest of the hand and waited for ever.
  Now it keeps the hand it's showing until it's done, asks for the next
  one only once it's caught up, skips a hand it missed, retries a lost
  timeout claim, picks the live updates up again if they drop, and
  fetches the table itself when nothing's moved for 10 s. Also: your own
  turn running out (the server folds for you) froze the table, in cash
  games and online Sit & Go. → 0.11.3 · 2026-11-17 · 0757fa5

### 38. Tournament and Boss Tables (requested 2026-11-17)

Bots only for now (with friends later). Decided with Luca: 20–30 minute
tournaments, a game left mid-way picks up where it was, a rising boss
ladder, a 1,000 Freeroll, boss + 3 bots (finish ahead of the boss),
habits clear at the bottom and subtler up the ladder, and rivals and
bosses remember how you play.

- [x] **38.1 Tournament**: you and 17 bots (the three rivals among them)
  at three tables of six; the blinds go up every 6 hands at every table;
  the other tables play on between your hands; as players go out tables
  break up and the rest are moved to keep them even ("Rex joins your
  table", "Final table!"); you never move. Top three paid 50 / 30 / 20%.
  Daily Freeroll (free, pool 1,000, once a day, easy bots), Regular
  (500, pool 9,000, normal), Main Event (5,000, pool 90,000, hard;
  unlocks after a top-three Regular). Leave and you're out. → 0.11.4 · 2026-11-17 · 300e8ae
- [x] **38.2 Boss Tables**: a ladder of five, each a Sit & Go of the boss
  and three bots: Lucky Lou (calls every river, never folds a draw;
  stake 200), Granny Gold (never bluffs, traps; 500), Captain Chaos
  (raises almost everything; 1,000), The Mime (no timing tells; 2,500),
  Madame Nine (studies you and plays against your habits; 5,000). Finish
  ahead of the boss: 3x the stake back (Madame Nine 5x), win the whole
  table for one stake more; beating one unlocks the next. Up the ladder:
  harder play, the habit shows less often, more of their memory used.
  Bosses greet you with your record and taunt or sulk. → 0.11.4 · 2026-11-17 · 300e8ae
- [x] **38.3 They remember you**: rivals (Sit & Go, tournaments) and
  bosses keep a read of how you play from game to game (hands played,
  folds to bets, bluffs shown, sizes), older games fading; how much they
  use it rises with difficulty, and they say so ("Still folding when
  someone bets? I remember."). → 0.11.4 · 2026-11-17 · 300e8ae
- [x] **38.4 Saved as you go**: a boss or tournament game is saved after
  every hand; the lounge offers Continue (one lounge game at a time). → 0.11.4 · 2026-11-17 · 300e8ae
- [x] **38.5 Trophy shelf** in the lounge (a trophy per boss beaten; gold,
  silver or bronze per tournament, your best) and **9 achievements**
  (each boss, the whole ladder, in the money, champion, Main Event). → 0.11.4 · 2026-11-17 · 300e8ae
- [x] **38.6 Change log tidied**: 2.1, 2.3, 18.4 and 25.x marked done
  with the items that did them. → 0.11.4 · 2026-11-17 · 300e8ae
- [x] **38.7 Fix**: a "Blinds up!" notice could pop up twice in one hand
  (at speed it tripped an error); it shows once, as the hand is dealt. → 0.11.4 · 2026-11-17 · 300e8ae

### 39. A new app icon (requested 2026-11-18)

- [x] **39.1 The Duel ghost**: picked from four rounds of ideas (the
  ideas page: https://claude.ai/artifact/5dxUSff229DUukcXZBHvoe, ghosts:
  https://claude.ai/artifact/NBy436ND8j9hmGtpcDSuX2). A ghost glancing
  sideways with a tiny spade for the glint in each eye, drawn like
  Darkroom's rabbit (white with scanlines, red / blue colour split, on
  near-black). Every Android size (adaptive, themed, legacy), iOS, and the
  Play icon and feature graphic, from `tool/icon/make_icons.py`; Android
  12+'s splash puts it on a dark circle over Duel's yellow.
  → 0.11.5 · 2026-11-18 · f248814

### 40. Cash tables, quicker (reported 2026-11-18)

- [x] **40.1 Next hand sooner**: after a hand it could take 10 s or more
  to move on. The phone asks for the next hand once it has shown the
  result; if that was before the referee's 5 s pause it was told "not
  yet" and only asked again 5 s later. The pause is now 2 s (phones keep
  showing a hand the table has moved past, so it isn't needed longer)
  and a phone asks again every second. → 0.11.5 · 2026-11-18 · 2ab7862
- [x] **40.2 No clock under a bot**: the countdown shown while a bot
  "thinks" was really your own 30 s ticking (the referee plays bots at
  once). It now shows only on the person whose turn it is, once the
  phone has got there; and the referee allows for the deal and the new
  cards too, so your 30 s start when your turn shows.
  → 0.11.5 · 2026-11-18 · 2ab7862

### 41. iOS SDK deadline (Apple's warning on build 41, 2026-11-18)

- [x] **41.1** Apple's ITMS-90725: build 41 was made with the iOS 26.5
  SDK; from April 2027 uploads need the iOS 27 SDK (Xcode 27). The ios
  job now picks the newest Xcode release on the runner itself (not the
  default) and puts a warning on the run while the SDK is under 27;
  deadline noted in CLAUDE.md and `docs/RELEASE.md`. CI only.
  → (no app change) · 2026-11-18 · b1cd824

### 42. Showing your cards (requested 2026-11-18)

- [x] **42.1** After a hand you could show, the choice was a Muck / Show
  toggle beside Next hand (or, when everyone folded to you, with no Next
  hand at all). Now: **Next hand** is always there and keeps your cards
  down; **Show cards** throws them face up onto the felt (a lob and a
  spin, a thud) and moves on to the next hand after a beat. Everyone
  folded to you: the same two buttons, and after 5 s it moves on, cards
  down. → 0.11.6 · 2026-11-18 · 3aa9bd2
- [x] **42.2 The bots react and remember**: a compelling show gets a line
  (a bluff they folded to, a monster they folded to, a strong hand that
  lost, a bluff they caught; each bot in its own voice). A shown bluff
  goes into their read of you (they call you lighter, and rivals and
  bosses keep it between games) and stings whoever folded to it (tilt:
  they play looser for a while). Online, the server's bots don't talk.
  → 0.11.6 · 2026-11-18 · 3aa9bd2

### 43. Reads, styles, tournaments, cash table features (requested 2026-11-18)

- [x] **43.1 Marks explained**: tapping a bot with the target (bounty) or
  flame (rival / boss) shows the same icon on its read card with what it
  means (the rival with your record, the boss with its habit). → 0.11.6 · 2026-11-18 · 9dbe6fd
- [x] **43.2 Fair reads**: "Plays most hands" came after just 6 hands
  with fixed cut-offs (3 of 6 = "most"). How many hands someone plays is
  now judged against the table size (heads-up you play most) and on the
  rate pulled towards a normal player's, so a few hands can't swing it:
  from the 3rd hand the plain count ("Played 3 of 5 hands so far"), from
  the 4th a label marked "Early:" until there's a real read (15 hands),
  and then a player type (loose / tight × aggressive / passive). The read
  card  says how many more hands until a read. → 0.11.6 · 2026-11-18 · 9dbe6fd
- [x] **43.3 Four new styles**: Nit (folds almost everything), Gambler
  (small pots tight, big pots can't let go), Copycat (plays like the
  player in seat 0: you, at your table), Wildcard (a new gear every six
  hands). Each has its own lines. → 0.11.6 · 2026-11-18 · 9dbe6fd
- [x] **43.4 Tournament strip**: your place among everyone left in the
  tournament and the prize line (Top 3 paid / Bubble / In the money!)
  instead of Avg; Sit & Go and bosses show your place (Avg stays at cash
  tables). → 0.11.6 · 2026-11-18 · 9dbe6fd
- [x] **43.5 Shared cash tables**: Sit out (pause button; seat and chips
  kept, dealt out, folded if it was your turn; I'm back; stood up after
  30 min away), pre-moves (tick Check / Fold, Call or Call any while
  others act; it goes the moment it's your turn), and chat: tap your face
  for a list of lines everyone at the table sees by your face (no typing;
  one every 2 s; doesn't disturb anyone's move). The bots talk as they do
  offline, the same lines on every phone. → 0.11.6 · 2026-11-18 · 8412852

- [x] **43.6 Traits one at a time** (2026-11-18): the read card no longer
  gives a combined profile ("Loose and aggressive: …"); every trait is a
  separate line, judged on its own sample, the most marked first (at most
  7). Limping now counts real limps (it fired on anyone who called a lot).
  New ones: re-raises before the flop, opening size (big / min-raise),
  bet size after the flop (big / small), gives up the flop after raising,
  goes to showdown a lot, wins / loses showdowns, winning a lot of pots.
  → 0.11.6 · 2026-11-18 · be21a7c

### 44. Three new games: Goofspiel, Blackjack, Bank! (requested 2026-11-20)

Bots first; online with a party comes later (each needs the referee).

- [x] **44.1 Previews** for all three (rules, sample board, tile art, Play
  at home guide). GOPS shows as **Goofspiel** (its proper name).
- [x] **44.2 Goofspiel**: 2–3 players; diamonds are the prizes, each player
  bids with a full suit; bids turn over together; a tie carries the prize
  over to the next winner (a tie on the last one is thrown away). Normal
  stake. Remembering what's been played is up to you (nothing shows
  what's left). Tap a card then Bid (no misplays). Bots: Easy guesses,
  Normal matches the prize's rank, Hard watches what you have left, takes
  big prizes as cheaply as it can and dumps its lowest on small ones.
- [x] **44.3 Blackjack**: casino rules, play until you leave; bets come
  straight off your balance (no stake). Four tables (10–100, 50–500,
  250–2,500, 1,000–10,000) open once your balance covers the max bet; the
  first lets you bet on credit. Rules: 6-deck shoe with a cut card,
  dealer stands on all 17s and peeks for blackjack, 3:2, double on any two
  (after splits too), split to four hands, split Aces one card each; no
  insurance or surrender. Up to five bots with their own chips and
  styles (by the book / timid / cowboy / gut; Hard ones count cards and
  bet up on a rich shoe); a broke bot leaves and someone new sits down.
  Drama: cards dealt one by one, a pause before the hole card turns,
  slower dealer draws when it's close, sounds and pops for blackjack and
  big wins / losses, confetti, a dealer (Dot) and bots who talk.
- [x] **44.4 Bank!**: 10 / 15 / 20 rounds, normal stake. Bots roll by
  themselves; you tap Roll on your turn and BANK! any time you're in;
  bots decide one by one after each roll (styles: chicken / steady /
  daredevil; they push harder when behind, Hard ones bank the moment it
  wins the game). Tumbling dice, Safe / Danger chip, the table warms red
  when the bank is big, pops for a lucky 7, doubles and a seven (with a
  red flash and shake at high stakes); bots shout Bank! and groan.
  Liberty: the dice pass to the next player still in.
- [x] **44.5 Bank! at the table**: Play at home asks: start a game or read
  the rules. Names (2–12), rounds, and either **Roll on the phone** (huge
  dice, tap to roll, the same reactions) or **Our own dice** (tap in the
  total: 2–12 in the safe rolls, then 3–11 and one Doubles button).
  Faces in rings at every table; Blackjack's felt stays clean (rules in
  the guide); checked in dark mode. Tap a name to bank them, hold a name
  to fix a score by hand, Undo for anything, standings after each round.

### 45. New games, second pass (requested 2026-11-21)

- [x] **45.1 Bank!**: the bank only moves once the dice are down (bots and
  at home). A new throw: the dice fly in on an arc, tumbling, shadows
  shrinking as they rise, slam down with a squash and a puff of dust,
  bounce and settle; doubles glow. Rules checked: in the first three
  rolls doubles just add and a 7 adds 70 (engine + tests).
- [x] **45.2 Goofspiel**: bot lines sit under their name, clear of the bids;
  bids go down and turn over with the same motions as poker (shared
  `DealCard` / `TurnOver`); a live leaderboard in the commentary strip.
- [x] **45.3 Blackjack**: cards dealt from the shoe like poker's deal
  (spinning across face down, turning over as they land; the hole card
  turns the same way); the controls keep one height so the table never
  resizes; a proper table (rail, lamp-lit felt, dealer's arc) with your
  betting circle painted on it; bigger totals.
- [x] **45.4 Consistency**: shared card motions in `table_bits.dart`
  (poker uses them too), noted in CLAUDE.md for every new game.

### 92. A long way up: mastery, ranks, After Hours (requested 2026-12-29)

- [x] **92.1 Mastery**: every game has ten layers of three tasks, from first
  games to truly hard (30 a game); clearing a layer pays pips and earns a
  title (Novice … Grandmaster). The three you're on: on the game's page, on
  your own face at the table, and on the end card when a game moved them.
  Replaces the feats list (feats are still recorded, for Play Games and
  Game Center). `lib/core/recap/mastery.dart`, `mastery_view.dart`.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.2 Rankings** (store, 15,000 and a win over Hard bots at every
  game): an Elo number per game, kept from now on and shown once bought.
  Bots' numbers and each game's luck are measured by playing them against
  each other; poker cash goes by big blinds won, Blackjack by how close to
  the book you play. Leaving a game counts as losing it.
  `lib/core/recap/rating.dart`.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.3 Tap a face, in every game**: who they are, how it stands
  between you, how they play, and their rank. `player_card.dart`.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.4 Your games, reworked**: the profile's list shows the mastery
  ring, title, record and rank of each game; a tap opens the whole record.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.5 After Hours** (store, 100,000 and the Final Table won): a second
  ladder with the five bosses, their old habit mended, a smaller one left.
  What it is stays a mystery until the Final Table has been found.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.6 They study you** (Extra Hard; BS, Liar's Dice, Goofspiel): the
  bots remember how you've played before and use it; after a game you see
  what they've picked up.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.7 From memory** (Extra Hard poker): no reads, no odds, no hand
  history; a quiet line says so where they were.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.8 Debug**: "Meet every condition" for the store's Gameplay shelf,
  and putting a bought item back.
  → 1.18.0 · 2026-12-29 · c1bd890

- 92.9 went out by itself, as 93.1.

- [x] **92.10 Extra Hard for a whole party**: a host who owns it can set the
  bots to it and everyone faces them; nobody else needs it. It belongs to
  the host: if the crown moves on, those bots drop to Hard (rematches too),
  on the referee and in the app.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.11 The level button rolls** to its new word and colour with a
  small give, the same height for one line or two.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.12 Home, tidied at its busiest**: open games share one line and
  say Continue; the strip says "Daily challenge" and what it pays; no boss
  line while a game waits; the player count sits beside "Pick a game".
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.13 Prices and rewards to a new scale**: cosmetics 150 to 5,000,
  records 2,500, Rankings 15,000, Extra Hard 25,000, After Hours 100,000;
  daily challenges, the streak, sets, poker achievements and mastery pay
  about two and a half times what they did.
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.14 No Friend button in the Poker Lounge or at the Blackjack
  tables**: neither is for a party. Come into a party while in one and it
  takes you home, once the table or dialog you're at is closed
  (`lib/features/party/without_party.dart`).
  → 1.18.0 · 2026-12-29 · c1bd890
- [x] **92.15 Every button that changes its word or colour rolls to it**,
  like the level button (Luca: "see if any other buttons need the same
  treatment to be consistent"). Debug's pips stay for anyone who knows the
  hold: family and friends use them.
  → 1.18.0 · 2026-12-29 · c1bd890

### 96. A party that never gets stuck (the planner's deep dive, 2027-01-01)

Made-up evenings on bad connections, the real app against the real referee:
8 of the first 75 went wrong.

- [x] **96.1 In two parties at once** (the answer to a join got lost): the
  first one kept dealing you into its games. One party at a time now.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.2 A move that landed was refused when sent again**, and the table
  rebuilt: every move has a number now. Nor is one refused because somebody
  locked their phone or came back just then.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.3 Left out of the next game** after coming back on a bad line
  ("I'm back" got lost, for up to ten minutes): said again within seconds.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.4 Opened without a connection**: back in the party within 15 s of
  the line's return (was up to 60); a party left offline stays left.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.5 The lobby didn't hear the game had started** when its listener
  had died without a word: it checks now. A long pause doesn't start its half
  minute again for whoever comes back.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.6 Spades: picking partners failed for everyone** while someone's
  phone was locked.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.7 Cash poker: chips stayed on the table** (till the hourly sweep)
  when the last ones got up in the same hand.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.8 Blackjack: sitting down in the seat of someone who'd just got
  up** mid-round, you were asked to play their hand.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.9 Rematch**: one pressed late could replace the game the party had
  already started (and take the stake twice); someone who'd left the party
  was still dealt in and charged, or was waited for for ever.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.10 Votes**: the last one to vote leaving (or a phone gone for
  hours) left the vote waiting for ever.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.11 Dice, coin, spinner, teams and the score counter** in a party:
  a phone that opened them before they'd been used (or right after joining)
  never saw anything change. A point whose answer got lost was put back on
  screen, so tapped again, and counted twice.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.12 Cash poker and Blackjack on a bad line**: a top-up could be
  taken twice; getting up that never arrived kept your seat, and no other
  table let you sit down.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.13 A balance could jump back** to an older one when a slow answer
  came in late.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.14 The hourly tidying** could end a party in the middle of using
  the chip bank, scores or cards.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.15 Invites** didn't show on a phone whose clock runs ahead.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.16 Back after ten minutes**: still counted as gone, so left out of
  the next game, till the next hello got through.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.17 A vote for a game that no longer fits** (somebody joined since,
  or hasn't the stake) failed each time: now the best-voted game that can
  start does, for what everyone has.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.18 Blackjack**: the cards wait for nobody who has just got up, and
  a home table left for a day closes instead of "Reconnecting…" for ever.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.19 Somebody already out** (no chips, no dice, no hearts) goes home:
  the game plays on. It used to stop for half a minute, or end for everyone.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.20 A new round on your own turn** starts with the whole clock (BS,
  Goofspiel, Blackjack Showdown gave you what was left of the last one, a few
  seconds), and "two turns missed in a row" means in a row.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.21 Pips made or lost at the edges**: a tournament ended before the
  money gives the buy-ins back (it paid prizes by seat order); blocking your
  opponent calls the game off instead of winning it; your opponent quits while
  your phone is locked: you win the pot; a day's visit or challenge collected
  on two devices, or a present resent at midnight, counts once.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.22 Linking a device** leaves its old player's party, and a report on
  its way never lands in the other player's pips.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.23 Spades rematch with three left** asks the host (it was an error);
  alone at a tournament table with the other full, somebody comes over.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.34 A game that ended without you counts too**: knocked out of a
  tournament and back at the party, the app closed, or the next game already
  started, even when Duel was closed through all of it (looked up once when
  you're back); once over all your devices. Hold'em: out and still at the table when the host ends it, the
  card says your stake is back. (`uncounted_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.33 Every online game counts once**: left and rejoined (also on
  another device, with an answer lost, or a free game), knocked out and
  watched again after closing the app, left for another table, or left just
  before the last call was shown; the end card's pips are right in each; the
  score counter keeps what others tapped when yours fails. (`record_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.32 What the screens say is true** (a second evening by hand; nobody
  stuck, no pips wrong): knocked out of Hold'em, Liar's Dice or Blitz and back at the
  party, you're offered to watch, not "your seat", and the game counts once; a
  tournament the host ends closes the LIVE board and names no champion;
  the note after being away says calls and raises too; Blackjack tables: a
  round you sat out, or the bot in your old chair, isn't on your record, no
  talk of a bet you don't have, Double only lit when it can be paid, and your
  pips go up when the dealer has played. (`honest_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.31 Three small ones** (seventh reader, only the changes): someone
  knocked out of a staked game who left isn't put in the rematch by any road; a
  Blitz card the referee played for you isn't still "picked up"; a score that
  never arrived goes off your board too. (`knocked_out_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.30 An evening played by hand** (sixth reader, real taps): Crazy
  Eights, Go Fish, Blitz and Spades go on when the clock ran out and the
  referee played for you (the table stayed at "Your turn"); "Cash out?" while
  sitting out says your chips, not 0; home says who picks (a vote, anyone, the
  host); a tied vote says what the coin chose; a win by the bot in the seat you
  left isn't yours tonight; Spades of four friends is "Teams of two"; "I'm
  here" brings the table up to date at once. (`evening_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.29 What those fixes broke** (fifth reader, only the changes): the
  referee's own "new games are paused" reads as its words again, not as a bad
  connection; someone knocked out is only put in the next game when it has no
  stake; the first answer on coming back into a party counts. (`own_fixes2_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.28 The casino tables and the party screen** (fourth reader, twelve
  faults): a poker move tapped as the line drops is sent again, and the hand
  rebuilt if it never landed (the table could freeze); sat down with the
  answer lost is your seat, not a second buy-in; "Leave and join" leaves only
  once you're in; leave tapped twice closes one screen; an old "leave" no
  longer stands you up once you're back; Blackjack's buttons wake with the
  table; the balance is listened to again after its line broke; Join from a
  table waits 2 s at most; the party counts its changes (`v`), so an older
  answer never hides a friend who just came in; hold'em, tournaments and
  Four in a Row say so when the party has moved on; a removed device's table
  closes. (`test/online/tables_stuck_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.27 This batch's own mistakes** (a reader that saw only the
  changes): a rematch or vote that needs someone whose phone has gone waits
  for their yes (it took their stake); knocked out and back at the party
  you're in the next game; a score or top-up sent again late counts once
  (the last eight numbers are kept, `Referee._landed`); a gateway's 503 is
  no answer (`NoAnswer`), so what must be heard is said again. (`own_fixes_test.dart`, app and
  server)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.26 The screens of a game that stops under you** (third reader, nine
  faults): the party closed or the game ended while you were away is said,
  with a way out, in every game; Leave works with the line down (out at
  once, the referee told when it can be) and never touches the rematch that
  started while it asked; out of hold'em or picking Spades partners, leaving
  really leaves; an ended Four in a Row has no winner; a buy-in whose answer
  was lost seats you; a lost party dice roll is sent again.
  (`test/online/screens_stuck_test.dart`)
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.25 From one party straight into another**: the first one's game no
  longer stays on the phone, and a slow answer never puts older party news
  over newer. Left on one device and joined again on the other: both follow.
  → 1.18.3 · 2027-01-02 · 3d4baa6
- [x] **96.24 A month of pips, simulated** (`tool/balance/week.dart`): the
  planner's pip numbers have a question for Luca.
  → 1.18.3 · 2027-01-02 · 3d4baa6

### 95. After 1.18.1 (requested 2026-12-31)

- [x] **95.1 Real player confidence, measured** (Luca: "false negatives
  because of daily reward pips counting as earning"; "one or two smoking
  guns"): right, opening Duel pays 50, so every robot passed. The score now
  goes by games won and finished (from the synced account), and by anything
  done with another person. Made-up store robots measured, weights set on them;
  Four in a Row counts for a quarter. Server only: works for older apps and past
  players.
  → 1.18.2 · 2026-12-31 · c615413
- [x] **95.3 Touched by a hand?** ("99.5% accuracy if possible… captcha-style
  tap reading… the simpler solution"): Android says whether a tap came from
  the touchscreen or a program; an iPhone how big it was. One word is sent.
  → 1.18.2 · 2026-12-31 · c615413
- [x] **95.2 Reduce motion broke resizing boxes** (found by a test robot):
  an `AnimatedSize` can't take no time; `Motion.size` at all of them.
  → 1.18.2 · 2026-12-31 · c615413

### 94. After 1.18.0 (requested 2026-12-30)

- [x] **94.1 Buttons fade into their next word** (Luca: "i dont actually
  like the new difficulty button animation at all. the text weirdly expands
  way too much. it should be much more subtle and fade gently and lively"):
  the leaving word was stretched to fill the button. Now it fades out at its
  own size, the new one fades in with a hair of lift; `FadeWord`.
  → 1.18.1 · 2026-12-30 · ddbc41a
- [x] **94.2 The record player's needle rests on the record** (Luca: "the
  needle doesn't actually go over the vinyl at all"): the arm was too short
  and hung from the deck's edge. It's placed from the record now, at any
  width (`Turntable`).
  → 1.18.1 · 2026-12-30 · ddbc41a
- [x] **94.3 Farkle's Extra Hard is harder than Hard again**: with three or
  more it weighed each opponent apart; now it plays the whole race out turn
  by turn (`FarkleField`). Four players, 14,000 games: 27.5% against three
  Hard bots, from 26.2% (25% is even). About as quick
  as before.
  Measure: `tool/balance/farkle_extra.dart`.
  → 1.18.1 · 2026-12-30 · ddbc41a
- [x] **94.4 Two loose ends from the planner check**: "How staking works"
  gave old numbers for what each bot level pays (it now says 0.6, 1.25, 1.75
  and 2.5, checked against `Account` by a test); the spin wheel made a card
  shuffle's sound (now only its ticks).
  → 1.18.1 · 2026-12-30 · ddbc41a
- [x] **94.5 Real players scored as robots** (Luca: "The Baugh", 355 pips,
  0.02): with no other sign, the number came only from how long a visit
  lasted, and pips weren't looked at. Ever earning one now says 0.95 by
  itself (`Who.earned`, kept on the wallet for good). The weekly clean-up
  could have deleted such a player: it now spares anyone whose pips moved.
  → 1.18.1 · 2026-12-30 · ddbc41a

### 93. Full speed for everyone in the browser (requested 2026-12-29)

- [x] **93.1 The screen's own rate by default** (Luca, through the hub:
  "default to the 120hz screen rate and implement fallbacks, the same way
  TONIGHT does"): the trial of 83.1 is on by default in Chrome on Android.
  New fallbacks: a phone that keeps coming late goes back to 60 on the spot
  and tries again after two weeks; a browser that can't store anything no
  longer risks starting over and over. `web/frames.js`.
  → 1.17.1 · 2026-12-29 · e80d11e

### 91. The big polish: poker rooms, store, tips, a fourth level (requested 2026-12-26)

- [x] **91.1 Improve your game, overhauled**: one screen for all 15 games
  (`lib/core/recap/coaching.dart`, `coach_view.dart`): one thing to work on
  next, with your number on a bar and the good range, what to try next game,
  what went well, your key numbers. The next game says whether you did it.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.2 End of every game**: one card (`EndCard`): the result, places
  with medals, your highlight, achievements, the tip by name. Play again is
  always on screen, both ways round. Also: the tournament story names who
  you knocked out (seats change hands; it left blanks and repeats).
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.3 Fix: a fold sent their bet to the middle and back**: a bet that
  wins with nothing in the middle goes straight to its winner.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.4 Five-card draw is one switch in the lounge**: the whole lounge
  eases from blue to red, stays so on every poker screen, is remembered, and
  all four modes and Play at home follow it. Cash tables have their five-card
  twins (rules 2 on the referee).
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.5 Cash games**: Local / Online is a small switch by the title;
  what to expect in a line; each table drawn whole, its facts under it.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.6 The four rooms alike** ("all 4 screens should be unified"):
  `LoungeRoom` for Sit & Go, Tournament, Boss Tables and Cash; short words;
  Sit & Go with a party too.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.7 A way in to every table** ("very short but clean animation"):
  `TableRoute`, 0.8 s: the game's colour covers the page its own way (a
  spade grows, water rises, discs drop, tile walls shut), its art lands, it
  opens on the table. The table is built once covered. Off with Reduce motion.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.8 Auto Skip**: red, beside Skip in poker and Blackjack; on, it
  takes its place as "Stop Skipping". Other games against bots have it on the
  commentary strip. Kept per device. Your turns, deals and results keep their
  time; in Bank! it waits until you've banked.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.9 The store**: a record shop with drawn covers and a turntable;
  face parts combine, bought together; a face page with Undo and Surprise;
  the part buttons no longer flash on other tabs and Buy all has its own line.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.10 Extra Hard** (purple, 10,000 pips, Gameplay tab): a fourth
  level in every game with bots, wins pay 2.5×. Measured against Hard: clearly
  tougher in ten games; a small edge at poker; none shown at Farkle (Hard is
  already 98% of perfect), Mahjong and Crazy Eights with four (numbers:
  `dart run tool/balance/extra.dart all`). The level button is a menu now.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.11 Jump back in only when there's a game to go back to**: leaving
  a bot game offers "Keep for later" (stake still riding); home names that
  game with Continue, and so do lounge games. Its page offers it too; a new
  one ends it, after asking.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.12 Home's status strip** ("add the home screen status strip"):
  one line for what matters most now: a present, an invite, a finished
  challenge, the people from your last party, a friend who's on, a
  challenge under way, your next boss. Swipe or tap the dots for the rest;
  it never turns by itself. It took the "Last table" row's place. In a
  party: presents and finished challenges only.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.13 Presents for friends** ("gifts for friends"): Give, beside Buy
  in the Store or from a friend's menu. The giver pays the full price at
  once; it waits, wrapped, on the friend's home. Had it already: the pips
  go back to the giver. Friends only, ten a day.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.14 Dice colours and chip designs**: eight dice, six chips, on every
  table (chips keep the colours that say what they're worth). The Store's
  Felts shelf is now Table: Felts, Dice, Chips. A new set, High roller.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **91.15 Saved looks and a daily deal**: three faces kept beside yours on
  the Face page; one thing you don't have 40% off, a new one every day.
  → 1.17.0 · 2026-12-27 · 27a96ab

### 90. Coming back to a poker game (requested 2026-12-26)

- [x] **90.1 Fix: your reads came back at 0 hands** ("opponent read is reset
  back to 0 hands seen and stats are reset"): what the table has seen
  (everyone's read, the last hands, your decisions, the story) is now kept
  after every hand and comes back with the game: Sit & Go, bosses, the
  Final Table, tournaments, cash tables, the party tournament. It also goes
  into what a boss or rival remembers of you, which had been losing it too.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **90.2 The boss has something new to say when you're back** ("always
  the same"): seven lines each, by who has more chips, never one of the last
  few. New hellos too once you've met, and more ways to say what they
  remember of you. A boss already out no longer greets you.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **90.3 Each page offers its own game** ("when going into tournament
  mode it is recommending I continue my boss table game"): Tournament shows
  only a tournament left mid-way, Boss Tables only a boss. They're saved
  apart, so one waiting no longer locks the other.
  → 1.17.0 · 2026-12-27 · 27a96ab
- [x] **90.4 Bots show their cards now and then** ("the more aggressive cocky
  players should do it more often"): when everybody folded to them. The
  Maniac and the Bully about 1 in 4 or 5 times, often a bluff; the quiet
  ones 1 in 20 to 1 in 90, and only to prove they had it. Each says a line,
  and it counts in your read of them. Bot games, party Sit & Go, shared cash
  tables; not in the party tournament (its clock leaves no time).
  → 1.17.0 · 2026-12-27 · 27a96ab

### 89. More games with friends, and no silent waits (requested 2026-12-25)

- [x] **89.1 Mahjong with friends** ("get mahjong online while we're
  here"): two to four people, bots in the empty seats. The passes are
  picked by everyone at once and in secret; discards wait only for people
  who could use the tile; the next hand comes once everyone's ready or
  after 30 seconds. No phone is told a tile its owner shouldn't see.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.2 Hearts** ("follow principles of spades"): bots and online.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.3 Five-card draw in the poker lounge** ("lets put it all
  together. build 5 card now"): one switch, Hold'em / Five-card draw, on the
  Sit & Go (now "Poker Sit & Go") and the tournament, against bots and with
  friends. Same tables, stakes, blinds, bots, record. Your five lie high to
  low; tap the ones to swap. Everyone sees how many you swap, nobody which
  cards came. Boss Tables and the shared cash tables stay Hold'em: the
  bosses' habits are Hold'em habits, and splitting the cash tables would
  leave both halves emptier.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.4 Nobody waits without knowing why** ("when one player hits
  next hand while the other doesn't, what happens?"): names instead of
  "the others" (Blackjack, Goofspiel); "Sam may still be reading the last
  hand" in Hold'em and Spades; Spades' scores go by themselves after 15
  seconds and say who bids first; the "Waiting for Sam… 23" note after 5
  seconds instead of 10, without its yellow underline.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.5 The moderator log folds repeats**: a run of sweeps is one line
  ("12 sweeps", what they tidied between them, when); a tap shows each.
  Filtered to Upkeep, or searching, every one shows as before.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.6 "Likely a bot"** (moderator, Players; "there's a ton of weird
  players"; Luca: real is the norm, so tag only the others, let the
  device rate itself, and show a "real player confidence" of 0 to 1): under
  0.6 two days after they first came is tagged "likely a bot"; nobody else
  is. It's made of the device's own number (`Humanity`: minutes played,
  days, games finished, how far into bot games, stakes, settings, buys;
  only the total, in tens, is sent) and what the referee knows (another
  day, friends, party games, a backup, a second device). In the player's
  info with the reasons. Filters: Players / New / Likely a bot, and
  Android / iPhone / Browser. "Remove these" checks each again first; the
  sweep takes the under-an-hour ones after a week (was a day). The "away"
  tag is gone: it only meant the app had said it was put away.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.7 Fix: vanished robots stayed for good**: the hourly sweep kept
  any one-visit player whose record still said "in a party" or "at a
  table", which nobody clears for a phone that just vanishes. It now looks
  whether they're really there, and goes over everyone once more.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.8 Dice sound like dice**: Farkle and the other dice rolls played a
  card shuffle.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.9 Fix: stuck between Friend and Bots** (seen on a phone browser:
  the switch did nothing, every game grey, until a reload): while a saved
  party was still being looked up, the switch waited for it. Bots now always
  works straight away.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.10 The boss is the show** ("I want the boss to be the highlight of
  the round"): the boss sits across from you, always. The other three are
  quiet beginners who seldom raise and mostly get out of the boss's way, and
  Lucky Lou brings 2,000 chips. Outlasting an extra: from 30-68% of the time
  to about 57-82% in test games.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **89.11 Chips that melt together** ("can the chip movement and combining
  animations be a little smoother?"): bets go into the pot chip by chip,
  each landing in its own place in the bigger stack and changing colour where
  small chips become a big one, while the amount counts up. Winnings the same
  way, then into the winner's stack.
  → 1.16.0 · 2026-12-25 · 3c5a993

### 88. Down the planner (requested 2026-12-25: "go down the planner")

- [x] **88.1 "Started" and "Rematch?" reach a closed phone sooner**: an app
  that died without a goodbye counted as open for up to 12 minutes; for these
  two it's now 4. "Your turn" stays as it was (a phone would buzz through a
  game played on another device), and a missed turn still gets through.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **88.2 The stores' own rating window** instead of our card: on home,
  after a win with friends, three times at most, four months apart.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **88.3 A smaller download**: the phone apps carry only the five free
  tracks (4.4 MB, was 29). A Store track comes from Duel's site the first time
  it plays, then stays. The browser is as before.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **88.4 The App Store page in words** (`fastlane/metadata/ios/`), with
  notes for the reviewer.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **88.5 A page about Duel** at duel.dingodigital.app/about, for search
  engines and both stores.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **88.6 Store pictures**: Luca picked A, bold colour. Seven pictures for
  Play (phone, both tablet sizes, a new banner) and the App Store (iPhone
  6.9 inch, iPad 13 inch), made by `tool/store/pictures.cjs` from the app.
  → 1.16.0 · 2026-12-25 · 3c5a993
- [x] **88.7 No link to a Play page only testers can see** in the browser,
  until the public release (`Legal.playPublic`).
  → 1.16.0 · 2026-12-25 · 3c5a993

### 87. Duel at full speed inside Dingo Digital (requested 2026-12-25, through the hub)

- [x] **87.1 Its own drawing thread there** ("yes, ask the sessions to include
  it, then update the site"): Duel's pages also say
  `Cross-Origin-Resource-Policy: same-site`, so dingodigital.app can hand its
  isolation on. First Duel's release, then the hub's change: the other way
  round Duel wouldn't open there. Checked by `tool/web/framed.cjs`.
  → 1.16.0 · 2026-12-25 · 3c5a993

### 86. A quicker start in Safari (requested 2026-12-24)

Luca: "fix the slow safari start while we wait" (their report: first frame
2.6 s, curtain 4.8 s, frames of 0.6 s on home)

- [x] **86.1 No pictures made on the side**: Safari and Firefox get Flutter's
  older engine, where `toImageSync` draws on a hidden canvas and copies the
  pixels back: 11 of them held the first frame for 2.5 s. There, home's
  pictures are now drawn as they are (`plainWebEngine`).
  → 1.15.1 · 2026-12-25 · 9fd78af
- [x] **86.2 Warmed up on the canvas you see**: the shaders built ahead were
  the hidden canvas's, so all were built again as the curtain lifted. Now two
  frames draw them, and home, under the curtain. Measured in Chromium drawing
  Safari's way: first frame 2.8 → 0.3 s, the start's freeze 2.6 → 1.6 s, the
  lift's 0.42 → under 0.1 s. Check: `tool/web/js_start.cjs`.
  → 1.15.1 · 2026-12-25 · 9fd78af

- [x] **86.3 The daily bonus as you arrive** ("seems to pop up at random
  times, not even shortly after when the page is opened"): it came 4 s after
  opening, whatever you were doing, and away from home it looked again every
  10 s. Now as the intro lifts, or the moment you're back on home.
  → 1.15.1 · 2026-12-25 · 56422ca

### 85. Spades for two, dealt (requested 2026-12-24)

Luca: "I don't like the spades intro sequence, with passing out the cards.
I don't think I've ever played like that before. it also takes way too long"

- [x] **85.1 13 cards each, at once**: with two players the hand was built
  card by card (keep, or take the next: 26 turns). Now both are dealt 13, the
  other 26 sit the hand out, and bidding starts about a second later (the
  four-player deal is as quick). The suggested bid and the bots are fitted
  to dealt hands (Normal beats Easy 63%, Hard beats Normal 62%). Guide,
  rules, Play at home and tips follow. Games begun the old way finish by
  themselves (`Spades.picked`; online, a match without `dealt`).
  → 1.15.0 · 2026-12-24 · 55eb713

### 84. Notifications with the app closed (requested 2026-12-24)

Luca: "are notifications working on Android while the app is closed?
doesn't seem like it"

- [x] **84.1 Asked again after a reinstall**: "already asked" was kept with
  the account, which Android's backup brings back, while the permission
  starts over: Duel stayed silent for good. Now kept in the phone's own file
  (never backed up); an iPhone says itself whether it was asked.
  → 1.15.0 · 2026-12-24 · 55eb713
- [x] **84.2 Settings > Notifications** (phones): says when they're off and
  turns them on (or opens the phone's page for it).
  → 1.15.0 · 2026-12-24 · 55eb713
- [x] **84.3 Send a test**: arrives about 8 seconds later, with Duel closed
  (`/v1/push/test`, to that device alone).
  → 1.15.0 · 2026-12-24 · 55eb713

- [x] **84.4 Invites show on a first visit** ("I got an invite notification
  from him but my invite notification didn't go through even though they are
  on the main game screen", a friend in Safari): an open app hears invites
  through `inbox/{uid}`, followed once as it opened, before a new player has
  signed in (or offline): never followed at all until a reload. Now followed
  after any hello, for whoever the player is, and again if the feed breaks.
  → 1.15.0 · 2026-12-24 · 55eb713

### 83. 120 in the browser (requested 2026-12-23)

Luca, with a Performance copy from the Pixel ("2 late of 445, 0 over 50 ms",
at 60 Hz): "can we get this to 120?"

- [x] **83.1 Faster frames, a trial** → 1.14.7 · 2026-12-23 · 72920c6: Chrome on Android holds websites to
  60 frames a second on any screen. With the switch on (Developer >
  Performance, Chrome on Android only, off by default) a worker, which isn't
  held, times the frames and shows Flutter's pictures (`web/frames.js`,
  checked by `tool/web/frames.cjs`). Falls back by itself. If the Pixel says
  it works, it becomes the default there.
- [x] **83.2 The report says the measured rate** → 1.14.7 · 2026-12-23 · 72920c6: in a browser "Flutter sees
  60 Hz" was a fixed answer, not a measurement.

- [x] **83.3 Even steps at 120** → 1.14.8 · 2026-12-24 · f38b2c5 ("I'm getting a weird stutter every now and
  then, not lag but more of like a position calculation thing"): the Pixel
  runs at 120 with the trial on (11 late of 2,728; the first try said 60
  because battery saver was on). Pictures now show a fixed number of beats
  after they were asked for, and a finger's moves are worked out for each
  beat. The report counts pictures a beat late. (`tool/web/frames_sim.cjs`)

- [x] **83.4 The page no longer hops when a finger lands or lifts** →
  1.14.9 · 2026-12-24 · ba513e6 (Luca's
  screen video of 1.14.8: "it's actually way worse now"): every drag was
  drawn 152 video pixels too low and snapped back at the end. Chrome's early
  finger event is measured from the top of the whole tab when Duel sits
  inside another page. The difference is now learnt and taken off. How far
  back a finger's place is worked out follows the phone's own timing.
  (`tool/web/frames_nested.cjs`)

### 82. The first five minutes (requested 2026-12-23)

Luca: "1 sounds good. 2 is great too, put it under accessibility in settings.
lets go down the rabbit hole for 3".

- [x] **82.1 Tips that teach as you play** → 1.14.6 · 2026-12-23 · a53ffc6: Hold'em, Spades, Liar's Dice,
  Goofspiel and Mahjong too, and in the first game with friends.
- [x] **82.2 Accessibility in Settings** → 1.14.6 · 2026-12-23 · a53ffc6: the largest text everywhere, a
  four-colour deck, a mark on one side's discs, names for screen readers.
- [x] **82.3 Smoother home in the browser** → 1.14.6 · 2026-12-23 · a53ffc6: the launch
  builds the graphics programs Duel uses ahead of time (`DrawAhead`), counted
  by `tool/web/draws.cjs`. Measured on the Pixel (1.14.6): 2 late of 445, none
  over 50 ms, none late on home (was 28 of 460).
- [x] **82.4 The strips round Duel match the page** → 1.14.6 · 2026-12-23 · a53ffc6 ("I don't like that it's
  not the same colour as the bottom bar. can we get rid of the bottom bar or
  at least make them the same?"): in the installed Dingo Digital app both
  strips were the hub's (goop yellow, sky blue). Duel now says its colour
  (`duelColour`, `web/moved.js`) and the hub paints both with it.

### 81. From dingodigital.app straight into Duel (requested 2026-12-23)

Luca, through the hub: "a rain shower of yellow goop that fills the screen
with the same yellow as the duel page, and then seamlessly starts the ghost
intro with no gaps or anything, so it feels like the same app."

- [x] **81.1 No "Loading Duel" in between** → 1.14.4 · 2026-12-23 · b519b51 (the goop is the hub's): coming
  from dingodigital.app, the wait stays plain yellow for 2 seconds after
  arriving, and only then shows, so a slow phone never looks stuck.
  (`web/index.html`, tested by `tool/web/moved.cjs`)
- [x] **81.2 Duel inside the installed Dingo Digital app** → 1.14.5 · 2026-12-23 · 733c336 ("the main dingo
  Digital site has no browser interface buttons (on chrome, installed as
  app), which looks good, but then going to duel or darkroom it does show the
  browser navigation stuff. can we make sure it stays gone?"): the hub's app
  opens Duel in a full-window frame. `_headers` lets only dingodigital.app do
  that; a browser that hasn't fetched its old player yet gets one Play button
  that opens Duel whole first (`moved.js`); notifications, which no browser
  allows in a frame, open Duel in the browser to turn them on.

### 80. A new address: duel.dingodigital.app (requested 2026-12-22)

Luca: "change our domain to the new dingodigital.app for Duel without a
significant overhaul". Two steps, so no shared link and no browser player is
lost (a browser keeps its player per address):

- [x] **80.1 Both addresses work** → 1.14.3 · 2026-12-23 · 4189c84: app links, the referee and the site
  accept duel.dingodigital.app beside duel.darkroomcamera.app. (The address
  is live since 2026-12-22, the referee since 2026-12-23.)
- [x] **80.2 Moved for good** → 1.14.3 · 2026-12-23 · 4189c84 (2026-12-23: "the old one can be made obsolete.
  lets fully migrate to the new"): invites, friend and device links,
  notifications, legal pages and the share picture use the new address. The
  old one only forwards, and a browser's player comes along by itself, with
  its half-played games (`web/moved.js`, tested by `tool/web/moved.cjs`).
  Kept on purpose: the old name in the app's link lists (links already sent)
  and in the hidden "Continue in the app" link (1.14.2 knows no other).
  Also `robots.txt` and `sitemap.xml`.

### 79. A starter for new projects (requested 2026-12-22)

- [~] **79.1 From one prompt to a live website, app builds ready** (docs
  only): `docs/method/starter/`, web or Flutter; `START.md` is the recipe.
  First real publish: dingodigital.app. Not run yet: the builds on
  GitHub, the stores.

### 78. Play Games and Game Center (requested 2026-12-22)

Luca: "can we incorporate into Google play games?", then "yes start building
backup and achievements, then friends". Hidden until both services are
switched on (docs/RELEASE.md section 6).

- [~] **78.1 Back up my player**: a switch in Settings (and one offer on home
  after five games) ties your player to Play Games or Game Center. A new phone
  says "Welcome back, Luca?" and one tap brings back balance, friends and
  progress. If there are two players, you pick one; pips are never added up.
- [~] **78.2 Achievements** in your Play Games / Game Center profile: 33 of
  them, from every game, several within the first hour. Earlier ones count.
- [~] **78.3 Find friends from Play Games** (Android): one tap shows the ones
  who play Duel too.
- [~] **78.4 Switching it on**: Luca's steps, the achievements file for Play,
  the privacy policy.

Then "do 1-4" (four extras) and a performance report from his Pixel:

- [x] **78.5 Bets clear of the cards** → 1.14.2 · 2026-12-22 · 15bedd2: in Hold'em a bet moves to the nearest
  spot that covers no card in the middle, on every phone, either way round.
- [x] **78.6 "We checked for you"** → 1.14.2 · 2026-12-22 · 15bedd2: back from away in online poker, the note
  counts turns checked for you as well as hands folded.
- [x] **78.7 iPhone builds that retry** → 1.14.2 · 2026-12-22 · 15bedd2: when GitHub has no Mac free, the
  build starts again by itself, up to three times (`ios-retry.yml`).
- [x] **78.8 A first launch that ends in a game** → 1.14.2 · 2026-12-22 · 15bedd2: a face is already there
  (tap for another) and you type a name. Then one question: Friends (a party
  starts, invite ready), or Crazy Eights, Four in a Row or Blackjack at once,
  with a few small tips the first time. From an invite: "Join Sam's party",
  and nothing after.
- [x] **78.9 Smoother screen openings** → 1.14.2 · 2026-12-22 · 15bedd2: his numbers put the late frames on
  screens opening. Android's page change blended two whole screens on every
  frame; the old page now goes before the new one shows.
- [x] **78.10 Promoting like Darkroom** → 2026-12-22, first used for 1.14.2 (build 80): every push to `main` also goes to
  Play's closed testing once it's uploaded. TestFlight's Friends get x.y.0
  versions by themselves; for the rest Luca is asked.

### 77. Menus that open cleanly (requested 2026-12-22)

For 1.14.1. Luca: the music menu shifts as it opens, and on No music the
old song's part shows for a moment before the box shrinks.

- [x] **77.1 One menu for the whole app** → 1.14.1 · 2026-12-22 · dbaf644, placed once and then uncovered:
  the music picker, every ⋮ menu and right-click menus, with the same look,
  speed and sound. It opens with what's on in view, on whichever side of
  its button has room.
- [x] **77.2 Boxes that fold never close empty** → 1.14.1 · 2026-12-22 · dbaf644: what was inside fades as
  the box shuts (volumes, notes, home's cards, the moderator's lists).

### 76. The Development Method, shared (requested 2026-12-22)

- [x] **76.1 Every project carries the whole method** (2026-12-22, docs
  only): `docs/method/`, from Darkroom, with no master copy; each tells the
  others what it learns. Duel's `STRATEGIES.md` is merged into it.

### 75. Smooth at 120 Hz (requested 2026-12-22)

For 1.14.1. Luca: the Pixel runs at 120 Hz but stutters a bit, even in
the menus; and the short intro sits on the ghost for about a second.

- [x] **75.1 A smoothness report** → 1.14.1 · 2026-12-22 · dbaf644, app and browser: late frames by the
  screen's own rate, per screen and moment, and whether it was building,
  drawing or waiting. In the debug menu and Copy report.
- [x] **75.2 Sounds no longer keep the phone busy** → 1.14.1 · 2026-12-22 · dbaf644: every sound player
  used went on calling Android on every frame for good.
- [x] **75.3 Home and menus draw less** → 1.14.1 · 2026-12-22 · dbaf644: the games' pictures are kept as
  images, home's tiles are built before you scroll to them, and the log
  is saved less often.
- [x] **75.4 The short intro doesn't wait for sounds** → 1.14.1 · 2026-12-22 · dbaf644 to load, and waits
  0.9 s at most for anything else.
- [x] **75.5 Developer in Settings** → 1.14.1 · 2026-12-22 · dbaf644, under About: Moderation (for a
  moderator), Performance (a page of its own) and Debug.
- [x] **75.6 Hold About 5 s to unlock Developer** → 1.14.1 · 2026-12-22 · dbaf644, for good on this device
  only, like Android's Build number; clearing the app's data locks it.

### 74. Carry out the roadmap (requested 2026-12-22)

For 1.14.0, from the roadmap's planned items.

- [x] **74.1 Hands a changed app can't read** → 1.14.0 · 2026-12-22 · 83dc369: Crazy Eights, Go Fish,
  Spades and Blitz dealt by the referee, each phone sent only its own
  cards.
- [x] **74.2 Know how launch is going** → 1.14.0 · 2026-12-22 · 83dc369: a page of counts on the moderator
  desk (new players, who comes back, invites that end in a game).
- [x] **74.3 Hear about trouble first** → 1.14.0 · 2026-12-22 · 83dc369: moderators told when an error
  spikes; steps for the cloud alerts.
- [x] **74.4 Shuffles too big to guess** → 1.14.0 · 2026-12-22 · 83dc369: 62-bit seeds for every online
  game and shared table, not only the four in 74.1.
- [x] **74.5 Hold'em on a small phone held sideways** → 1.14.0 · 2026-12-22 · 83dc369: the odds stay on
  one line, so Fold is never pushed off the screen.
- [x] **74.6 A place for bugs on the roadmap** (2026-12-22): a Bugs tab with
  severity, nature, where seen, steps, cause and suggested fix.

### 73. Road to 2.0, the public release (requested 2026-12-22)

Duel 2.0 goes live on the App Store and Google Play. Luca: do as much
as possible, then ask thoroughly where direction is needed. Later: ship
it as 1.13; 2.0 comes after testing.

- [~] **73.1 A phone's performance read**: needs a Copy report from
  Luca's phone (the report records start-up steps and slow frames).
- [x] **73.2 Intro animation remade** → 1.13.0 · 2026-12-22 · ecdc1d0: real physics, studio standards;
  the full cut on the first launch of the day, a short cut after.
- [x] **73.3 Moves show at once everywhere** → 1.13.0 · 2026-12-22 · ecdc1d0, shared tables and Bank!
  included.
- [x] **73.4 The server is awake before your first move** → 1.13.0 · 2026-12-22 · ecdc1d0 (woken when
  you open the party or a lobby).
- [x] **73.5 "Your turn" reaches people** → 1.13.0 · 2026-12-22 · ecdc1d0: pushes arrive fast and open
  the table on Android, iOS and the browser.
- [x] **73.6 Sounds for the new motion** → 1.13.0 · 2026-12-22 · ecdc1d0 (A/B clips for Luca's ear).
- [x] **73.7 First-time experience** → 1.13.0 · 2026-12-22 · ecdc1d0: a new player joining by link,
  cut to the fewest steps.
- [x] **73.8 Fun touches** → 1.13.0 · 2026-12-22 · ecdc1d0: streaks, a friend joining, bots reacting,
  one-tap play again with the same people.
- [x] **73.9 Ban evasion and cheating** → 1.13.0 · 2026-12-22 · ecdc1d0: a device-level hold; hands
  that a changed app can't work out moved to 74.1.
- [x] **73.10 Errors we hear about** → 1.13.0 · 2026-12-22 · ecdc1d0: a private report when something
  breaks.
- [x] **73.11 Online journeys** → 1.13.0 · 2026-12-22 · ecdc1d0: walk real scenarios as a player
  (invited without the app, browser first then install, what next after
  a game) and smooth each one.
- [x] **73.12 Game icons redrawn** → 1.13.0 · 2026-12-22 · ecdc1d0 as one family with ideas of their own.
- [x] **73.13 American Mahjong** → 1.13.0 · 2026-12-22 · ecdc1d0: the card of hands easy to browse,
  light hints, a short start you can skip, tiles that feel physical.
- [x] **73.14 Release list** → 1.13.0 · 2026-12-22 · ecdc1d0: ten new game ideas; what to tighten for
  the stores; ideas from other apps, most important first.
- [x] **73.15 Words** → 1.13.0 · 2026-12-22 · ecdc1d0: every tagline and blurb checked: makes sense, is
  needed, is short, and has some style (dry and clever, no puns).
- [x] **73.16 Safety and store rules** → 1.13.0 · 2026-12-22 · ecdc1d0: delete my data, block a player,
  terms and 18-or-over, moderators' switches, limits on reported pips.
- [x] **73.17 The roadmap** → 1.13.0 · 2026-12-22 · ecdc1d0: the checklist remade as a page Luca edits and
  Claude reads; keeping it is part of the Development Method.
- [x] **73.18 Asked again** → 1.13.0 · 2026-12-22 · ecdc1d0: the last party's people, one tap from home.

### 72. Studio polish: server, moderation, design (requested 2026-12-21)

Luca gave wide creative liberty: audit the server and its link to the
app, re-evaluate moderation, and raise the look and feel throughout.

- [x] **72.1 Server audit** → 1.13.0 · 2026-12-22 · ecdc1d0: storage, data handling and the link to the
  app; fixes for speed, cost and reconnecting (docs/dev/audit-server.md).
- [x] **72.2 Moderation** → 1.13.0 · 2026-12-22 · ecdc1d0: review the moderator desk; suspend, name
  screening, player reports, a clearer log and other mod tools.
- [x] **72.3 Design system and motion** → 1.13.0 · 2026-12-22 · ecdc1d0: one set of controls, gliding
  selections, subtle animations, reduce motion, haptics.
- [x] **72.4 Settings** → 1.13.0 · 2026-12-22 · ecdc1d0: redesigned so nothing needs explaining.
- [x] **72.5 Quality of life** → 1.13.0 · 2026-12-22 · ecdc1d0: small helpful touches in the menus and
  at the tables.
- [x] **72.6 No hang-ups online** → 1.13.0 · 2026-12-22 · ecdc1d0: find every wait where an online game
  can stall (bots' turns, clocks, next hand, waking the server, quiet
  live updates), measure it, fix it, keep the limits as tests.
- [x] **72.7 Cards lift on hover** → 1.13.0 · 2026-12-22 · ecdc1d0, and pick cards from the keyboard in
  Go Fish, BS and Goofspiel.
- [x] **72.8 Fewer check-ins** → 1.13.0 · 2026-12-22 · ecdc1d0: the 2-minute heartbeat and the shared
  tables' check-ins cost less.

### 71. Helpers as party sessions, tournaments, party polish (requested 2026-12-21)

Luca's answers: only the host starts a shared helper (members leave the
party to use one alone); in a party the score counter lets everyone enter
their own score by default (the host anything; host-only is a setting).

- [x] **71.1 Chip colour** → 1.12.0 · 2026-12-21 · 006e75b ·: tapping a chip to change its colour shows at
  once (it waited for the next change).
- [x] **71.2 A helper in use, for the whole party** → 1.12.0 · 2026-12-21 · 006e75b ·: one at a time, only
  the host starts it; a banner on home and the friends / party screens
  ("Bank! is open · Join"), a quick way back in while doing other things.
- [x] **71.3 Sensible widths on desktop** → 1.12.0 · 2026-12-21 · 006e75b ·: buttons and fields no longer
  stretch across a wide window (Bank! at the table and everywhere alike).
- [x] **71.4 Bank! helper, live** → 1.12.0 · 2026-12-21 · 006e75b ·: the leaderboard updates while it's
  open; a player banks themselves (not others); the host leaving ends it
  for everyone (nobody stuck); everyone follows the host into a panel.
- [x] **71.5 Score counter in a party** → 1.12.0 · 2026-12-21 · 006e75b ·: each entry belongs to a device
  (no duplicate from "Add me"); own score by default; a simpler menu with
  icons, settings and Add a player on the screen itself; dice rolls show
  everyone the result (a small pop-up), a running timer shows subtly.
- [x] **71.6 Game-like helpers** (Bank!, chip bank) → 1.12.0 · 2026-12-21 · 006e75b ·: a music button, and
  the host leaving ends them for everyone, as a game does.
- [x] **71.7 Friends screen** → 1.12.0 · 2026-12-21 · 006e75b ·: a purple friend code box; in a party,
  quick invites to the friends you invite most, then Others / Friends.
- [x] **71.8 Back goes up, not just back** → 1.12.0 · 2026-12-21 · 006e75b ·: after digging through menus,
  the back button takes you to the natural parent screen.
- [x] **71.9 Card dealer rethought** → 1.12.0 · 2026-12-21 · 006e75b ·: a real deck's jobs done well, on
  one device and with the party.
- [x] **71.10 One link into the helper** → 1.12.0 · 2026-12-21 · 006e75b ·: a shared party link takes a
  phone browser through the name screen straight into the running helper
  or game; members are nudged back if they wander off; an entry with your
  name can be adopted (then it's yours to act for); watchers are fine;
  everyone in the party gets an entry in a new session (removable), shown
  with a phone / tablet / desktop icon.
- [x] **71.11 Desktop wording and icons** → 1.12.0 · 2026-12-21 · 006e75b ·: no "phone" on a desktop, no
  missing icons (chip bank's one-device choice, Hole cam tab); helpers
  use a desktop's room where it helps.
- [x] **71.12 Music button placement** → 1.12.0 · 2026-12-21 · 006e75b ·: on desktop and on its side, up by
  Help as on an upright phone, not among the stats.
- [x] **71.13 Folded while away** → 1.12.0 · 2026-12-21 · 006e75b ·: back at the table, a note says your
  hand was folded because Duel was in the background.
- [x] **71.14 Tournament news desk** → 1.12.0 · 2026-12-21 · 006e75b ·: on its side and on desktop, the
  other tables' news on the right under the stats, newest on top, fading
  as it ages; more live-tournament touches; busting out shows at once (no
  wait, no balance going up first); Next hand only where it helps.
- [x] **71.15 Tournament on its side** → 1.12.0 · 2026-12-21 · 006e75b ·: the table name and bubbles stay
  on screen; table talk; back to a table from the overview jumps to now.
- [x] **71.16 Leaving a live tournament** → 1.12.0 · 2026-12-21 · 006e75b ·: the others play on, you can
  get back in, it ends once no people are left; home says which game is
  on instead of greying everything "In Progress" (scenarios worked out).
- [x] **71.17 Faster tournament start** → 1.12.0 · 2026-12-21 · 006e75b ·: hands dealt soon after it's made.
- [x] **71.18 Ask for a rematch** → 1.12.0 · 2026-12-21 · 006e75b ·: after the host ends a game, Rematch
  asks the host (a notice naming everyone who asked; "Everyone is asking
  for a rematch").
- [x] **71.19 Blackjack home table and party mode** → 1.12.0 · 2026-12-21 · 006e75b ·: the party's table
  looks like the home table, not the casino's; choosing Bots in an active
  party offers to leave or end it, with no way round into a mixed state.
- [x] **71.20 Play at Home suggests helpers** → 1.12.0 · 2026-12-21 · 006e75b ·: poker the cards and chip
  bank, Bank! its helper, others the score counter.
- [x] **71.21 Your Party, tidier** → 1.12.0 · 2026-12-21 · 006e75b ·: "Join a Party" for the code; "Quick
  Invite" with your most-invited friends and Others.
- [x] **71.22 Change how games are picked** → 1.12.0 · 2026-12-21 · 006e75b ·: after the party has started (the host, between games).
- [x] **71.23 Helper principles written down** → 1.12.0 · 2026-12-21 · 006e75b ·: so new helpers follow them (docs/dev/helpers.md).
- Also in 1.12.0: someone who joins the party while a game is on can
  watch it live (cards down; BS, Blackjack Showdown and Hold'em show a
  live card instead) and is seated in the next game, a rematch included.

### 70. Online poker: shows, bubbles, coming back (requested 2026-12-20)

- [x] **70.1 Shown cards reach the table** → 1.11.0 · 2026-12-21 · a06e30c ·: online, when everyone folds
  to a person, the other phones wait for them to show (a few seconds)
  and keep the cards up a while to look; a show that comes late is said
  by their seat. Cash tables: Show now goes to the referee at all, and a
  losing hand you keep down stays down on everyone's phone (it used to be
  turned up for the others).
- [x] **70.2 Time to read bubbles** → 1.11.0 · 2026-12-21 · a06e30c ·: long lines stay up longer, a bot
  doesn't talk over its own line, and scripted chats wait for the last
  line to be read.
- [x] **70.3 Back to the app: the current hand** → 1.11.0 · 2026-12-21 · a06e30c ·: hands that finished
  while Duel was in the background aren't played through; a hand or more
  behind and the table jumps to the one being played, whose moves so far
  play at once (party poker and the cash tables).

- [x] **70.4 Catch-up in every online game** → 1.12.0 · 2026-12-21 · 006e75b ·: back to the app well
  behind (three moves or more; a round in Goofspiel and Blackjack
  Showdown), the table is rebuilt at the current position instead of
  playing the missed moves through.

### 69. Parties in the table helper (requested 2026-12-20)

- [x] **69.1 Party button in the table helper** → 1.11.0 · 2026-12-21 · a06e30c ·: on the helper's home,
  every tool and the scorer; make or change a party without leaving.
- [x] **69.2 The host runs each helper** → 1.11.0 · 2026-12-21 · a06e30c ·: Bank! helper, dice, coin,
  spinner and team picker are the host's, everyone else's phone shows
  the same thing live. The scorer is the host's unless they switch on
  "Players enter their own score" (or "Anyone"). Chip bank and cards:
  your own chips and cards stay yours; setup, dealing, the pot, top-ups,
  edits and resets are the host's. Who goes first stays on one phone.

### 68. The big batch after 1.9.2 (requested 2026-12-20)

Luca's answers to the questions are folded into each item.

- [x] **68.1 Blackjack lobby like the Poker Lounge** → 1.10.0 · 2026-12-20 · e2286cd ·: the same skeleton
  (header and balance, party bar, Tables cards, record in the Lounge's
  stat style, trophies, achievements, a corner to read) in Blackjack's
  own casino skin, with decoration.
- [x] **68.2 Blackjack home table** → 1.10.0 · 2026-12-20 · e2286cd ·: play chips, not pips. The host picks
  a starting stack and the limits, refills any time; bots or a party.
  Clearly distinct from the casino tables.
- [x] **68.3 Blackjack scenario audit** → 1.10.0 · 2026-12-20 · e2286cd ·: every way a game can go (splits,
  doubles, insurance, busts, leaving, top-ups, online drop-outs) makes
  sense.
- [x] **68.4 Visual audit** → 1.10.0 · 2026-12-20 · e2286cd ·: fix and refine with the same identity
  (Toon, Fredoka, ink outlines); bigger ideas written up.
- [x] **68.5 Mahjong** → 1.10.0 · 2026-12-20 · e2286cd ·: simple Hong Kong style, you and 3 bots, claims as
  quick buttons, a few named scoring hands, East round or a single hand.
  Real tile faces in a toon finish.
- [x] **68.6 Predictive back** → 1.10.0 · 2026-12-20 · e2286cd ·: Android's hold-to-peek back gesture in
  menus.
- [x] **68.7 Debug menu** → 1.10.0 · 2026-12-20 · e2286cd ·: hold 3 s, not 5.
- [x] **68.8 Back to home is slow** → 1.10.0 · 2026-12-20 · e2286cd ·: half a second when touches don't
  register.
- [x] **68.9 Team picker order mode** → 1.10.0 · 2026-12-20 · e2286cd ·: the numbers stay until Again.
- [x] **68.10 Chip bank rework** → 1.10.0 · 2026-12-20 · e2286cd ·: named hands with real chips, a pot,
  drag to bet, sweep or split the pot, top-ups, edits, presets, chip
  colour values; one phone on the table by default, synced phones in a
  party too.
- [x] **68.11 Liar's Dice cup** → 1.10.0 · 2026-12-20 · e2286cd ·: a stitched leather cup.
- [x] **68.12 Sunk rethink** → 1.10.0 · 2026-12-20 · e2286cd ·: simpler to start, deeper to master,
  balanced by simulation, a clearer explanation, less cheesy art.
- [x] **68.13 Boss tables** → 1.10.0 · 2026-12-20 · e2286cd ·: polish; a secret final table with all five
  bosses (last one standing, big stake and prize) that only appears once
  Madame Nine is beaten, with an ominous tip; "Worth knowing" goes.
- [x] **68.14 Tournaments live** → 1.10.0 · 2026-12-20 · e2286cd ·: a live board (tables, players left,
  leaderboard, payouts, blinds); the other tables play out live and can
  be watched (hole cards once you're out); party tournaments online, the
  host picks the size (12 / 18 / 27), the seating (random or together)
  and the buy-in (a pip tier or for fun).
- [x] **68.15 Sound sheet** → 1.10.0 · 2026-12-20 · e2286cd ·: only as tall as it needs.
- [x] **68.16 Animations and quality of life** → 1.10.0 · 2026-12-20 · e2286cd ·: rolling balances, press squish, toon chips, faded list ends, a clearer offline party screen.
- [x] **68.17 Kitchen Table without blinds** → 1.10.0 · 2026-12-20 · e2286cd ·: everyone is dealt in; to
  stay before the flop you put in 5 (or raise); no 5 is a fold. A lone
  stayer takes the 5 back. Solo and online.
- [x] **68.18 New game ideas** → in chat · 2026-12-20: suggested in the 1.10.0 report.

### 67. After 1.9.0 (requested 2026-12-16)

- [x] **67.1 15 parties always open** → server · 2026-12-16 · 23fcde5 ·: the mod desk counted 15 parties but
  listed none. Parties with no `expireAt` are invisible to the list, the
  idle count and the sweep (all sort or filter on it), and Firestore's
  auto-delete skips them, so they never went. The list now adds them
  (unordered) and the sweep closes them when nobody's using them.
- [x] **67.2 Fake players go by themselves** → 1.9.1 · 2026-12-17 · 3c8ba65 ·: Play's pre-launch robots
  now type a name (Alex, PlayerOne), one per build. The sweep forgets
  one-visit players (a visit under an hour, then nothing for a day) with
  no friends, party, seat or moderator role; `sweeps/visitors` keeps how
  far it got, so each player is read once.

- [x] **67.3 Mod desk: live or last** → 1.9.1 · 2026-12-17 · 3c8ba65 ·: players on the app now (seen < 4
  min, not away) get a green "live" tag and what they're doing; the rest
  say what they last did ("Last played gops with bots · seen 15h ago").

- [x] **67.4 Cashing out says "Cashed out."** → 1.9.1 · 2026-12-17 · 3c8ba65 ·: online too, not "Cashing out
  after this hand".

- [x] **67.5 Cash seat held for days after closing the app** → 1.9.1 · 2026-12-17 · 3c8ba65 ·: nothing runs
  on the referee while nobody calls, and the first look after a long gap
  only sat you out (your turn folded); the stand-up waited for the next
  deal, so the lobby still said you were seated, the app reopened the
  table and its check-in brought you back. Now anyone not checked in from
  any device for 5 minutes (or sitting out 5 minutes, was 30) is stood up
  the moment the table is touched (the lobby, anyone's check-in or move,
  the hourly sweep), chips back; your own first call after that finds you
  gone, never re-seated (`Presence.goneForGood` 5 min, `_cashDropGone`,
  `_cashTooLate` / `_bjTooLate`, `tidyCashTables` / `tidyBjTables`).
  The table notes it (`idle`: uid → {at, chips}, cleared when you sit), so
  the app doesn't reopen the table on launch and says "You left the cash
  table" / "You left the Blackjack table: you were away for over 5
  minutes…" (`showLeftTable`, `core/table/left_table.dart`); coming back
  to the open table after 5+ minutes in the background closes it with the
  same note. Another of your devices still at the table keeps the seat.

- [x] **67.6 Top up says "Next hand"** → 1.9.1 · 2026-12-17 · 3c8ba65 ·: a top-up made mid-hand turns the
  button green, "Next hand" (an hourglass in the side panel), until the
  chips come in.

- [x] **67.8 Speech bubbles stay clear** → 1.9.1 · 2026-12-17 · 3c8ba65 ·: one placement helper
  (`bubbleSpot`, `BubbleAt` in `table_bits.dart`) tries the sides round
  the speaker and takes the first spot clear of faces, plates, action
  badges, cards, chips and notices (or skips the line on a crowded table).
  Poker and cash tables, Go Fish, BS, Farkle, the Blackjack dealer. Poker
  bots no longer say their move (the badge does): ~20 lines rewritten,
  `test/poker/table_talk_test.dart`. "You's turn" → "Your turn". Liar's
  Dice on its side still needs a layout rework.

- [x] **67.7 Chips sit in the betting circle** → 1.9.1 · 2026-12-17 · 3c8ba65 ·: `ChipPile(centered: true)`
  centres the pile itself on its spot (the amount hangs beside it), for
  Blackjack's painted circles, yours and the bots'.

- [x] **67.9 Fix Liar's Dice** → 1.9.2 · 2026-12-18 · 75fd4d5 ·: four or more bots
  sit in two staggered rows on its side too (one arc overlapped cups,
  names and speech); cups lift less and the rows start lower, so a
  reveal isn't cut off at the top; the bid plaque sits below the seats
  and their speech; names get the room between seats; "You call X a
  liar", not "You calls". The commentary strip (every game) fades the
  old line out before the new one comes in, so two lines never overlap.

### 66. After 1.8.2 (requested 2026-12-16)

- [x] **66.1 Browser music: every track the same** → 1.9.0 · 2026-12-16 · b5d7aba ·: on a desktop browser
  every pick (Settings or the Store's Listen) played the same song until
  a reload. The browser's player now starts fresh for each track, streams
  it from its address (no more reading the whole file into memory) and
  gives up on a load after 20 s, so one stuck load can't hold every later
  pick (`Music._sync`, `_source`). Checked in a browser build.
- [x] **66.2 Store: Buy all** → 1.9.0 · 2026-12-16 · b5d7aba ·: each shelf (a face part, card backs, felts,
  music) has "Buy all N · price" for what you don't own yet, after a "Buy
  all …?" prompt; what you wear and the music playing stay as they are
  (`Account.buy(wear: false)`); off when you can't afford the lot.
- [x] **66.3 Desktop: keep playing when hidden; Are you still here?** → 1.9.0 · 2026-12-16 · b5d7aba ·: in
  a desktop browser Duel keeps going while its tab is hidden or minimised
  (music, sounds, bot games; Settings' "Keep playing in the background",
  on by default, this device only; phones unchanged). Hidden 10 s: away
  from the table (`Absent`): in a party game a bot holds your seat
  (`/v1/matches/<id>/away {idle}`), at cash / Blackjack tables you're sat
  out at once (`tick {away}`), friends see you away; back: the seat is
  yours again, no question. Online games only: a minute of the game
  waiting on you (your turn, bet, insurance; counted across turns since
  your last tap or key, never while waiting on others) asks "Are you
  still here?" and a bot takes over at once until "I'm here"
  (`IdleWatch`, `StillHere`).
- [x] **66.4 Smoother in the browser (and phones)** → 1.9.0 · 2026-12-16 · b5d7aba ·: dropped frames on
  a laptop in Chrome. Measured the browser build (skwasm, 1440 x 900):
  - Hovering a tile or card rebuilt the whole thing on the way in and
    out (`HoverLift` swapped between the bare child and a transformed
    one): now always the same transforms; hover frames went from ~9 to
    ~5 ms of Dart each on home, the Store ~34 to ~11.
  - Slow loops that run for minutes (Sunk's sea, poker's your-turn pulse
    and thinking dots, Four in a Row's glow, Liar's Dice / BS thinking,
    the party's waiting dots) tick at 30 a second
    (`SlowTickerProviderStateMixin`, `core/theme/slow_ticker.dart`): half
    the redraws, same look.
  - Online games redrew the pause card every second while nobody had
    left (`PausedCard`): now only while it shows.
  - `?perf` on the browser's address logs every frame's build / raster
    time to the console.
- [x] **66.5 Music and sound in every game** → 1.9.0 · 2026-12-16 · b5d7aba ·: a note button beside the ?
  in every game's top bar (poker and cash tables too) opens a sheet with
  Settings' controls: sound effects on / off and volume, the track and
  the music's volume; the game carries on underneath (`SoundButton`,
  `SoundControls`, `features/settings/sound_controls.dart`). On a small
  phone Hold'em's hand number moves into the subtitle to make room.
- [x] **66.6 Two devices, one player: they follow each other** → 1.9.0 · 2026-12-16 · b5d7aba ·: a cash
  game on the phone froze when the laptop's browser (the same player)
  came along: the referee kept one check-in per player, so the browser
  stepping away (its tab hidden, or "Are you still here?" while the phone
  played) sat the phone out over and over. Check-ins are now per device:
  one stepping away never sits you out while another is here (cash,
  Blackjack, and party games' bot stand-ins). And the devices follow each
  other: sit at a cash or Blackjack table, or start / join a party game,
  on one and it opens on the other; leave on one and the other goes back
  too; open the app while another device has a game going and it says so
  and joins it (`players/{uid}.at`, `MyDevices`, `DeviceFollower`). Bot
  games stay on their own device. Home says "1 other device playing"
  (phone / browser / tablet icons; tap for what each is doing); games'
  top bars show the icons small.
- [x] **66.7 The log is kept over restarts** → 1.9.0 · 2026-12-16 · b5d7aba ·: the debug menu's log keeps
  the last 1,500 lines across restarts and crashes (each run starts with a
  "started" line with the version; errors are saved at once, the rest a
  few seconds later and on going to the background), plus a line per
  screen and per trip to the background; Clear log empties it
  (`Diagnostics.restore` / `flush`, `PrefsLogStore`).
- [x] **66.8 Browser: text measured wrong after a window change** → 1.9.0 · 2026-12-16 · b5d7aba ·: in
  Chrome on a desktop, an online Hold'em table showed its title cut to
  "T", name plates as bars across the window and "1, 960" for a stack:
  text laid out while the window's scale changed (moved to another
  screen, resized, Ctrl + wheel) came out measured wrong and text that
  never changes kept it. Seen once in a test browser after a zoom change.
  Now, 0.7 s after the browser window settles, the app lays everything out
  again once (`didChangeMetrics` in main.dart).
  Also on coming back to the tab (Go Fish's "0 books" came out as "b o o
  ks").
- [x] **66.9 Blackjack with the party reads right** → 1.9.0 · 2026-12-16 · b5d7aba ·: it's everyone side by
  side against the dealer, so no "won" / "lost to" between players. While
  you wait for bets, the table says whose (their seats say "Betting…"),
  and who's waiting on yours; during the hands, whose turn it is and
  whether you're still to play. Each round ends with how everyone did
  against the dealer. The end shows everyone's final chips (most first)
  with a line on how each played (bet sizes, doubles, busts…), plus
  Improve your game and the leaderboard. Only the host gets Rematch;
  other phones say they're waiting for the host (and go along by
  themselves). Bots no longer put words in people's mouths. Its own How
  to play.
- [x] **66.10 Farkle online** → 1.9.0 · 2026-12-16 · b5d7aba ·: Farkle plays with your party. The server
  rolls the dice, so nobody can pick theirs; turns go in order with the
  usual clock (run out and it keeps your best dice and banks), stand-ins
  and leaving rules; party bots play on the server and every phone shows
  their throws and keeps like a bot game. Stakes, recap and rematch as in
  the other party games. Needs 1.9.0 on every phone in the party (older
  apps are told to update).
- [x] **66.11 Poker Lounge is the Sit & Go in a party** → 1.9.0 · 2026-12-16 · b5d7aba ·: in Friend mode the
  Poker Lounge tile opens the Hold'em Sit & Go preview directly (as the
  Blackjack tile opens the Showdown); on Bots it's the lounge as before.
- [x] **66.12 Guests see the games** → 1.9.0 · 2026-12-16 · b5d7aba ·: a guest's game grid isn't greyed
  for "Host picks" any more; they open previews freely, and only Play! in
  the preview is off ("Luca picks the game"). "Online soon", "In progress"
  and player counts still show on the tiles.
- [x] **66.13 A game without your party leaves it** → 1.9.0 · 2026-12-16 · b5d7aba ·: starting a bot game
  (preview Play! on Bots, a lounge tournament or boss, a local cash or
  Blackjack table) while in a party asks "Start a game without your
  party?"; Start leaves the party (and its game; a host's crown goes on),
  Cancel changes nothing. Bots / Friend stays a free switch for browsing;
  the question comes at Play!. Online shared tables don't ask (the party
  still calls you from them).
- [x] **66.14 Host stuck on the preview** → 1.9.0 · 2026-12-16 · b5d7aba ·: the start call's answer could
  come after the live update had already opened the game, and the
  preview's close then closed the game instead. Within a frame or two the
  game was closed before it was built, so the app thought it was on
  screen and nothing opened it again (Back to the game did nothing). The
  preview now closes only itself, and a game closed before it was built
  no longer counts as showing. The guest's Bots mode wasn't the cause.
- [x] **66.15 Big windows: roomier margins, narrower questions** → 1.9.0 · 2026-12-16 · b5d7aba ·: pages
  get more margin as the window grows (none extra up to 900 wide, up to 96
  more: `roomy` in core/theme/desktop.dart, used by `gutter` and home), and
  every dialog (Stay / Leave and the rest) stops at 460 wide unless it
  asks for more (`dialogTheme` in `Toon.theme`).

### 65. Polish after 1.8.1 (requested 2026-12-15)

- [x] **65.1 Your devices on one screen** → 1.8.2 · 2026-12-15 · c4dd0cd ·: Settings has one "Your devices"
  button; its screen lists your devices (Remove), shows a link code on
  "Show a code" (with Copy and the QR) and takes another device's code.
- [x] **65.2 Debug menu in the browser** → 1.8.2 · 2026-12-15 · c4dd0cd ·: hold About works on the web too;
  new device info (engine, browser, own thread, sound, online, ids,
  errors), Ping server, Log, Copy report, Reload page (web).
- [x] **65.3 Remove a player** → 1.8.2 · 2026-12-15 · c4dd0cd · (moderator): Remove player in each
  player's sheet (refused for moderators and people playing right now);
  the sheet lists their devices (added, last seen, push).

- [x] **65.4 Friends in the profile, friend links** → 1.8.2 · 2026-12-15 · c4dd0cd ·: the profile's
  friends corner is one Friends button (code and Share on the Friends
  screen); Share / Copy send a link (`/f/CODE`) that opens Duel and adds
  you as a friend (Android app or the browser; iPhone opens the browser).

- [x] **65.5 Browser on iPhone: "not signed in"** → 1.8.2 · 2026-12-15 · c4dd0cd · (no friend code, can't
  add friends): a call refused for want of a sign-in signs in again as
  the same player (`IdentityBackend.call`, restore key) and retries; the
  browser keeps its sign-in in local storage, not IndexedDB (which
  iPhone Safari can lose in the background).

- [x] **65.6 Playing across a browser and a phone** → 1.8.2 · 2026-12-15 · c4dd0cd · (Luca's test,
  Pixel app + friend's iPhone browser):
  - Moves arriving 20 s+ late: a live game that's gone quiet is fetched
    after 4 s (`PartyService.quietFetch`, then less often), and the
    browser uses Firestore long polling.
  - Invites didn't arrive in the browser: the latest invite / new friend
    also goes to `inbox/{uid}` (a day, TTL), shown as a banner by any
    open app (`Social._watchInbox`, deduped with push by `note`).
  - Web push: `web/firebase-messaging-sw.js`, a token once allowed,
    Settings' Notifications button (`WebPushButton`; iPhone: Add to Home
    Screen first); a tap opens the invite's join link.
  - Refresh / relaunch picks up where you were: the party screen
    (`Account.partyScreen`), Friend mode, the party's game (as before),
    the cash / Blackjack table (as before). A refresh or closed tab
    isn't leaving: the seat is held (as before); only Leave leaves.
  - One player on two devices: the other device finds the party
    (`players/{uid}.party`, hello's answer → `PartyService.adopt`), can
    move in the game; Not now there doesn't hand the seat to a bot while
    one device plays (`_playingElsewhere`, per-device `doing`).
  - Two browser tabs: the newest is Duel; older ones stop saving and
    say so (`WebPage.guardTabs`, `OtherTab`).
- [x] **65.7 Bot games resume** → 1.8.2 · 2026-12-15 · c4dd0cd ·: refresh the browser or reopen the app and
  a bot game picks up where it was, its stake still riding; leaving it
  (Leave, with its question) settles the stake as before. Saved after
  every move in `Account.botGame` (this device only, not synced:
  `BotGameSlot` in `core/session/bot_game_save.dart`, opened by
  `games/bot_game_route.dart`; home's `_MatchWatcher` reopens it on
  launch unless an online table or party game comes first). Most games
  save the engine's seed and every move and replay them (Crazy Eights,
  Go Fish, Spades, Blitz, Bank!, Farkle, Liar's Dice, Sunk, BS; Four in a
  Row its discs; Goofspiel the prize order and bids); Hold'em Sit & Go
  saves between hands (like the lounge: a hand cut off starts again);
  local Blackjack reopens your table with its crowd (a round cut off is
  lost, as when you leave mid-hand); a local cash table keeps your chips
  (after the last hand) and reopens instead of cashing out.
- [x] **65.8 Blackjack Showdown (party)** → 1.8.2 · 2026-12-15 · c4dd0cd ·: Blackjack no longer says
  "Online soon" with friends. In a party the tile opens its preview
  (stake + Rounds 5 / 10 / 15); everyone stakes in, starts with 1,000
  chips at one table (bets 10–200, all in when short; 6 decks, S17, 3:2,
  DAS, no insurance or surrender) and plays the rounds against the
  dealer; most chips at the end takes the pot (ties share it). Bets go
  in together, hidden until all are in (bots first; the clock runs on the
  first person still to bet, 20 s: run out and you bet the least); then
  seat by seat (25 s: run out and you stand). Out of chips: out,
  watching; everyone else out ends it early. Party bots play their own
  style and race (behind on the last round: max bet). Leaving, pausing,
  stand-ins, rematch and the recap as in the other party games. Engine
  `blackjack/showdown.dart` (`Showdown`), referee `bj_showdown.dart`
  (`BjShowdown`), app `ShowdownController` (`ui/bj_showdown.dart`,
  `BjScreen.party`). Apps older than 1.8.2 are asked to update
  (`PartyPresence.gameSince`); version bumped to 1.8.2.
- [x] **65.9 Online robustness** → 1.8.2 · 2026-12-15 · c4dd0cd ·: a live game never goes out of step
  (tests in `test/online/robust_test.dart`, `left_elsewhere_test.dart`
  for Four in a Row, Crazy Eights and Hold'em; `FakeServer` gained
  per-phone `cut` / `stalled` and `loseAnswers`):
  - A move made while the network is down is resent for about a minute
    and a half (was ~12 s) while the game hasn't moved on; never twice
    (the referee's version check).
  - Leaving on one device is leaving: the referee refuses moves from a
    seat that was left ("You left this game"), and your other device
    shows "You left this game" (`LeftCard`: Rejoin / Back to party)
    instead of playing on; a one-on-one left that way says "You left the
    game", not "You ran out of time".
  - The party moved on while a phone was offline and its listeners stay
    quiet: fetching the finished game asks the party (hello), which
    follows its new game (and fetches it); a finished game on screen asks
    the party every 30 s while its listener is quiet; the watchdog runs
    every second while any party game is on screen
    (`PartyService.showing`).
- [x] **65.10 Screen stays on in live games** → 1.8.2 · 2026-12-15 · c4dd0cd ·: while an online party game
  is live and you're in it, or you're at a shared online cash or
  Blackjack table, the screen doesn't dim or lock; normal again once it's
  over or you leave (`core/session/screen_awake.dart`: `ScreenAwake`,
  `KeepAwake`; wakelock_plus: Android, iOS (Swift Package) and the
  browser's wake lock).

- [x] **65.11 Friend invites that hold up** → 1.8.2 · 2026-12-15 · c4dd0cd ·: an invite waits in the
  invitee's Friends screen (Invites, with Join; the profile's button says
  "Friends · 1 invite") for five minutes, then runs out (an old
  notification says so). Asking the same friend again into the same party
  only reminds them in the app (the inbox banner), never a second
  notification. Referee: `invites/{uid}` (kept an hour, TTL), `friendsOf`
  answers `invites`, `Push.inboxOnly`. Works for the browser (inbox) and
  the app alike.
- [x] **65.12 iPhone browser: Add to Home Screen** → 1.8.2 · 2026-12-15 · c4dd0cd ·: until Duel is in the
  App Store, the browser's Get the app line on an iPhone / iPad offers
  "Put Duel on your Home Screen" with the steps (How); gone once it's
  opened from there.
- [x] **65.13 Join links in one go** → 1.8.2 · 2026-12-15 · c4dd0cd ·: checked (and tested) that a first
  open from a join link asks the name, then goes straight into the party
  with nothing to confirm.
- [x] **65.14 Desktop browser layout** → 1.8.2 · 2026-12-15 · c4dd0cd ·: big browser windows no longer
  stretch the phone layout thin. The whole app is drawn larger past about
  1440 x 900 (`Zoom.app` in main.dart: a 1920 x 1080 window is laid out
  at 1600 x 900, 2560 x 1440 at 1600 x 900 too), and game tables more
  (`Zoom.game` around each game screen: about 1200 x 700 at most, so cards
  and faces grow with the window instead of a mile of felt). Menus and
  pages keep a readable width, centred (`SplitPage` one column 720, two
  1160; preview, store, lounge, Play at home, Tabletop, score counter,
  welcome), and home shows more, smaller tiles on wide windows. Phones
  and their tests are unchanged. `test/desktop_test.dart` renders every
  screen and game at eight window sizes (1024 x 640 to 2560 x 1440, a tall
  half screen, an ultrawide, a short 1280 x 600), light and dark, with no
  overflow; `SHOTS=dir` saves them.
- [x] **65.15 Desktop browser: mouse, right click, keys** → 1.8.2 · 2026-12-15 · c4dd0cd ·: a pointing hand
  on everything clickable (`.clickable` on tap detectors), cards in your
  hand and home's / the lounge's / the tables' tiles lift under the mouse
  (`HoverLift`; touch never hovers, phones unchanged). Right click: the
  browser's menu is off (`BrowserContextMenu`), Duel's own menu
  (`ContextMenuRegion`, `showContextMenuAt`) on friends (Invite / Remove),
  party members (Add as a friend) and bots (host: difficulty, Remove),
  Store items (Look / Buy / Wear); a poker seat's read card; anything
  held on a phone (`ToonButton.onLongPress`, the score counter, Bank's
  helper). Keys (`GameKeys`, only on top, never while typing or with
  Ctrl / Cmd / Alt): Hold'em F / C / R / A, ↑ ↓ Enter Esc in the raise,
  Enter for the next hand and the deal; Blackjack H / S / D / P / G, ↑ ↓
  Enter, Y / N; Bank! Space / B; Four in a Row 1–7; Crazy Eights 1–9 and
  D; shown in the buttons' tooltips on a desktop (`Desktop.keyTip`). Tab
  reaches every Toon button (blue ring), Enter / Space press it. Sideways
  strips scroll by dragging with a mouse (`MouseDragScroll`; shift +
  wheel too); the wheel nudges the poker raise (`WheelStep`). Browser:
  Ctrl + wheel zooms the page again, no rubber-band or back-swipe, no
  selecting or dragging the page, the tab's title follows the game
  ("Spades · Duel"), Chrome / Edge's Install offer becomes an "Install
  Duel" line on home (`WebPage.installable`), Toon tooltips.
  Debug menu: hold About in Settings 5 s (touch), or right-click it
  twice within a second (`DebugDoor`); the old long-press is gone.

### 64. Smoother browser, robots off the books (requested 2026-12-15)

- [x] **64.1 The browser runs smoother** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: the site is built with
  WebAssembly (`--wasm`: the skwasm renderer, drawing on its own thread
  with cross-origin isolation, `_headers` COOP / COEP credentialless);
  browsers without WebAssembly GC get the JavaScript build as before.

- [x] **64.2 No hello before a name** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: the referee hears nothing from a
  first open until the welcome screen is done (`Account.newPlayer`), so
  Play's pre-launch robots (which got past the Test Lab check as
  "Player") and unfinished installs don't count as players. The robot
  check also asks Android whether it's a test harness or an automated
  tapper (`isRunningInUserTestHarness`, `isUserAMonkey`).

- [x] **64.3 A new player's first day** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: the daily streak says "Welcome to
  Duel!" instead of "Welcome back!".

- [x] **64.4 Remove unnamed players** → 1.8.1 · 2026-12-15 · 4f42cd1 · (moderator, Players tab): forgets
  everyone still called "Player" (player, friend code, wallet, profile),
  keeping anyone seen in the last 30 minutes, in a game or with friends
  (`forgetUnnamed`, logged).

- [x] **64.5 Idle parties close after an hour** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: the sweep
  (`ModDesk.sweep`, at most hourly, no scheduler: it rides on phones'
  background hello and the moderator's desk) ends live games with no move
  for an hour (stakes back) and closes parties untouched for an hour,
  unless a member is on the party's screen or in its game right now;
  their scoreboards and shared decks go with them, and ones left by a
  party that's gone. Logged as "sweep".

- [x] **64.6 Nothing left lying around** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: the last one out of a party takes
  its scoreboard and deck with them; cash-table cards go when you stand up
  (and the sweep clears old ones); Firestore auto-deletes scoreboards,
  decks and the moderators' log (after 90 days) too.

- [x] **64.7 Leaner app: no leaks** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: nothing keeps running or asking the
  server after its screen is gone. The cash and Blackjack lobbies and the
  friends list refresh only while you're looking at them (not from under
  a table, not in the background); a party, match or profile listener that
  keeps breaking waits longer each time (party and match up to a minute,
  the profile up to 5 minutes) instead of asking the referee every few
  seconds; a party whose host has gone is asked at most once a minute, not
  on every account change. Fix: the pause card's countdown never ticked
  (so no phone asked for the bot when it ran out). Games left mid-way let
  go of everything (Farkle's bot picks, timers waiting for the app to come
  back); a local cash table keeps the newest 1,000 decisions and 300 big
  moments for its story; the turn picker only pulses while fingers are
  down; the scorer's timer stops ticking when paused; in-app banners and
  the party call are disposed; a burst of account changes (a volume
  slider) is saved once, a moment later (at once in the background).

- [x] **64.8 Moderator desk: overview first** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: the desk opens on Overview:
  one coloured line ("All good", or what needs a look: stuck games or
  tables, new games paused, over or near the free tier, server errors),
  big numbers (online now, in a game, parties open, live games, played
  today, players), the free tier in a line each, the last sweep and what
  it did, and who's online; versions and platforms folded under More.
  Parties get their own tab: a card each with the host crowned, the live
  game (End game), every member (here / away, what they're doing) with
  Kick, and End party; Clear idle at the top. Tables keeps the cash and
  blackjack tables (check-ins, dealers and scoreboards under More); the
  server's details sit folded at the bottom of Usage. Live and Server
  tabs gone (their calls still answer older apps). Cheap on reads: counts
  by aggregation, lists shared and cached 30 s.

- [x] **64.9 Settings follow you** → 1.8.1 · 2026-12-15 · 4f42cd1 ·: the server keeps your sound and music
  (on / off, the track, both volumes), recent stakes and a Tournament or
  Boss Tables game in progress with the rest of your account, so every
  linked device and a reinstall get them; the newest change wins
  (`ProfileMerge.settings`; a profile from before keeps each device's own
  until one changes).

### 63. Browser version, linked devices (requested 2026-12-15)

Decisions and phases: `docs/WEB.md`.

- [x] **63.1 Linked devices**: one player on a phone, a tablet and a
  browser. Settings > Link a device shows a code (and QR) for 10 minutes;
  the other device enters it (Settings > Have a code?, or "Link it" on the
  welcome screen). Settings > Your devices lists them (last seen, this
  one marked) with Remove (confirmed); a removed device starts afresh and
  says so. Replaces Move to a new phone; 1.7's move codes still work in
  the code box. Referee: `players/{uid}.devices` (at most 8), presence
  away only when every device is, notifications to every device. → 1.8.0 · 2026-12-15 · 7f4e219

- [x] **63.2 Your account on the server**: `profiles/{uid}` keeps your
  account (purchases, notebook, stats, name, face, choices) so linked
  devices share it: read on launch, followed live, saved a few seconds
  after changes (and on going to the background). Merged: purchases and
  anything earned add up, the newest name / face / choices win, counters
  keep the higher. Sound, volumes, music on or off and the table you sit
  at stay on each device; pips stay in the wallet. → 1.8.0 · 2026-12-15 · 7f4e219

- [x] **63.3 Duel in the browser** (https://duel.darkroomcamera.app):
  the same Flutter app built for the web (`web/`: index with Duel's yellow
  loading screen, manifest, icons from `tool/icon/make_icons.py`,
  Cloudflare `_headers` / `_redirects`, no service worker so a stale build
  can't stick); CI's `web` job deploys it to Cloudflare Pages from `main`.
  Phone-only calls guarded (`kIsWeb`), debug menu hidden; Four in a Row's
  bot thinks in slices (same move as the phone's isolate); web-safe
  numbers (`1 << 40` is 0 in JavaScript: Four in a Row and Bank! bots,
  payouts; online bots' faces and the daily challenges now hash the same
  in the browser); sound through Web Audio, starting at the first tap;
  music off for new players there; "Get the app" line on home; Escape
  goes back, a pointing hand over buttons. Referee answers the site
  (CORS), signed in with Firebase's web app. → 1.8.0 · 2026-12-15 · 7f4e219

- [x] **63.4 Join links and Share**: the party screen's Share sends
  https://duel.darkroomcamera.app/j/CODE (and a QR of it while you wait
  for someone); opening it (browser, or the app on Android via App
  Links) joins that party after the welcome screen, asking first if
  you're in another. → 1.8.0 · 2026-12-15 · 7f4e219

### 62. Fair starts, Sunk's Hard, online solidity (requested 2026-12-15)

- [x] **62.1 Farkle: going first goes round the table**: the first game's
  starter is random, then it moves one seat on each game (the starter
  won 52.6%). → 1.7.0 · 2026-12-15 · 6a5b27d

- [x] **62.2 Sunk: Hard counts, Normal goes by feel**: Normal judges the
  sea roughly (as if it were fuller than it is, give or take), as most
  people do; Hard counts every card and dives bolder at bigger tables.
  Normal vs Hard heads-up 0.98x -> 0.90x; at 6 players Sunk stays mostly
  luck (about 1.0x). → 1.7.0 · 2026-12-15 · 6a5b27d

- [x] **62.3 Online never freezes or drops you**: claims retried, a
  watchdog refetches a quiet game, "Reconnecting…" instead of errors,
  moves resent, a locked phone gets a bot until it's back, Blackjack sits
  you out instead of standing you up, reopening the app takes you back to
  your table, one seat at a time, a party game starting while you're
  elsewhere asks first, versions checked at start, away members left out
  and the crown handed on, "Now playing" for joiners, ended codes say so. → 1.7.0 · 2026-12-15 · 6a5b27d

- [x] **62.4 Keep your player; move to a new phone**: a reinstall signs
  you back in as the same player (restore key); Settings > Move to a new
  phone gives a code that brings pips, purchases, notebook and stats. → 1.7.0 · 2026-12-15 · 6a5b27d

- [x] **62.5 Friends, invites, notifications**: friend codes, one tap on
  people you've played, mutual; invite a friend: a push they tap to join;
  pushes when your party starts a game or it's your turn while away. → 1.7.0 · 2026-12-15 · 6a5b27d

- [x] **62.6 Moderator dashboard** (debug menu, password once): usage vs
  the free tier, server health, who's online, devices, parties and
  tables, actions (logged). → 1.7.0 · 2026-12-15 · 6a5b27d

- [x] **62.7 Welcome screen**: the first open asks for a name, offers to
  move from another phone, and says pips are play money. → 1.7.0 · 2026-12-15 · 6a5b27d

### 61. Balance, fair odds, game recaps, background pause (requested 2026-12-14)

- [x] **61.1 Quiet in the background**: swiped away, nothing plays: no
  music, no sounds, and games' timers hold until you're back (`Away`,
  `GameTimer`, `awakeTimer` in `core/session/away.dart`). Online heartbeats
  stop, so shared tables sit you out after 15 s; party games' clocks keep
  running (Luca's pick). → 1.6.0 · 2026-12-14 · 2af6569

- [x] **61.2 Sitting out at a cash table doesn't speed it up**: online cash
  bots keep their pace when you've folded or sat out; only a phone that's
  fallen behind hurries. → 1.6.0 · 2026-12-14 · 2af6569

- [x] **61.3 Poker UI**: the dark circle on Next hand was the online
  countdown drawn dark-on-dark in dark mode; now a white disc with a red
  ring. Your online turn shows a clock bar over the buttons on every phone
  (it was only in the top bar, and not on narrow phones). Table talk goes
  under the seats while the showdown odds are up. → 1.6.0 · 2026-12-14 · 2af6569

- [x] **61.4 Blackjack odds for the player**: the Corner table pays 3:2 (was
  6:5); shoes are dealt deeper (cut card at 80–88%) so counting pays; a
  hidden second chance: after four losses in a row, half the time a deal
  that would lose by the book is passed over (local tables; online when
  you're the only person at the table). → 1.6.0 · 2026-12-14 · 2af6569

- [x] **61.5 Bots rebalanced in every game**: aiming for an average player
  to win about 1.4x their share against Easy, even against Normal and
  0.75x against Hard (tool/balance/*.dart). Fixes: Spades games with both
  sides under -200 never ended; Go Fish's memory wiped itself; Liar's Dice
  spot-on calls. Heads-up Sit & Go: 2,000 chips, blinds up every 8 hands;
  rivals play at the table's level. Sunk is mostly luck: Hard plays about
  like Normal there. → 1.6.0 · 2026-12-14 · 2af6569

- [x] **61.6 Wins pay more**: bot games pay the stake x opponents x 0.6 /
  1.25 / 1.75 (Easy / Normal / Hard; was 0.5 / 1 / 1.5), so an average
  player comes out ahead on Normal. First guesses. → 1.6.0 · 2026-12-14 · 2af6569

- [x] **61.7 Every game ends like the Poker Lounge**: a board with
  everyone's place and a note on how they played, Improve your game tips,
  and the game's leaderboard (also in the preview): your record and
  streaks, everyone you've played with your record against them and what
  they tend to do, remembered across games (`core/recap/`). → 1.6.0 · 2026-12-14 · 2af6569

- [x] **61.8 Achievements pay, daily streak**: every game has feats paying
  pips once (first win, beat Hard, three in a row, ten wins, full table,
  plus its own); Hold'em's achievements now pay too. Opening the app each
  day pays a streak bonus: 25, 50, 75, 100, 150, 200, then 300 a day;
  miss a day and it starts again. First guesses. → 1.6.0 · 2026-12-14 · 2af6569

### 60. Touches (requested 2026-12-08)

- [x] **60.1 Music menu opens with a motion**: Settings' music list fades
  in and unrolls down from the button, like the app's other drop-downs
  (Tabletop's ⋮ menus: 300 ms, fading in over the first third). → 1.5.2 · 2026-12-13 · 8538562

- [x] **60.2 Fix: buying back in online put you in a second seat**: broke at
  an online cash table, the server cashes you out at the next deal; buying
  back in then sat you down again, often in another seat, while the phone
  kept treating your old seat as you (stuck, nothing to press). Now you
  ask for your old seat back, and if it's gone the table turns round to
  the new one. Also: cashed out while your phone waited for the next hand,
  it sat on the last result forever; now it shows Buy back in. → 1.5.2 · 2026-12-13 · 8538562

- [x] **60.3 Online cash: a 15 s wait before the next deal** (reported
  2026-12-12): the phone's 15 s fallback asked for the deal, not the
  usual 2 s after the hand. Cause not pinned down; hardened: phones now
  check in (and fetch the table) every 5 s, and a phone dealt in whose
  cards haven't come listens afresh after 3 s. → 1.5.2 · 2026-12-13 · 8538562

- [x] **60.4 "Player" at the shared tables**: Google Play's pre-launch
  report runs each build on test phones with a robot tapping at random; it
  sat down at cash tables (no name: "Player", default face) and vanished,
  and the table waited out its 30 s clocks. Now (a) the app stays offline
  on those robots (Firebase Test Lab flag, Android), and (b) phones at a
  cash or blackjack table check in every 5 s: one quiet for 15 s has its
  turn played at once and is sat out (blackjack: stood up), back as soon
  as it checks in again, stood up after 2 min. Apps too old to check in
  keep the old clocks. → 1.5.2 · 2026-12-13 · 8538562

### 59. The Ghost explained, more music, seamless loops (requested 2026-12-06)

- [x] **59.1 Meet the Ghost**: the first BS game (per account) stops after
  the deal for a short card: a picture of the deal split three ways (you,
  the others, the Ghost) with the counts, and why the hidden pile makes
  bluffing work. The first Ghost turn gets its own card (four of the rank
  going to the Ghost, what to do). Bot games wait for Got it; online the
  game carries on underneath. Guide texts made plainer. On its side the
  picture sits beside the words. → 1.5.1 · 2026-12-06 · ac9cb7d
- [x] **59.2 Sixteen new tracks**, written for Duel (`tool/music/`: sampled
  piano, sax, guitar through fluidsynth plus our own synths, mixed and
  looped seamlessly), over two rounds of Luca's picks: Late Deal, Nylon
  Sunday, Ghost Light, Small Blind, Riverboat, Golden Hour, Smoke Rings,
  Cool Hand, Night Owl, Velvet Room, Blue Felt, Second Hand, Pocket Aces,
  City Lights, Soft Shuffle, Penthouse. Brushes tried three ways (General
  MIDI, our own, recorded) and dropped: the jazz tracks play a soft
  recorded ride (Karoryfer's Swirly Drums, CC0), cross-stick and foot hat.
  → 1.5.1 · 2026-12-06 · ac9cb7d
- [x] **59.3 Music in the Store**, 1,500 each: a Music tab, each track a
  record with its own label colour on the felt; Listen plays a 30 s
  preview (the record turns, a ring counts down; picking another track
  while listening plays that one); buy, then Play makes it the music.
  → 1.5.1 · 2026-12-06 · ac9cb7d
- [x] **59.4 Settings: music as a menu**: one button showing what's on
  opens the list of tracks; locked ones show their price and open the
  Store on them. → 1.5.1 · 2026-12-06 · ac9cb7d
- [x] **59.5 Seamless loops**: every track loops with no gap, stutter or
  fade. The five CC0 tracks are cut to loops where the music repeats
  (`tool/music/loop_old.py`: matched by sound, lined up on the beat, a
  30 ms crossfade); all 21 are gapless AAC (`tool/music/encode_loop.py`:
  encoded with a run-up and run-out of their own loop, the edit list
  trims to the sample, a whole number of frames long); music plays
  through just_audio (ExoPlayer on Android loops gaplessly), effects stay
  on audioplayers. → 1.5.1 · 2026-12-06 · ac9cb7d

### 58. BS (requested 2026-12-06)

- [x] **58.1 The game**: put 1 to 4 cards down face down claiming the rank
  whose turn it is (Aces, 2s … Kings, round again); anyone can call BS;
  whoever's wrong takes the pile; first out (and not caught) wins. Engine
  `duel_engine/bs/` (`BsGame`, events for the table to play back).
- [x] **58.2 One on one that still works**: the Ghost keeps the cards not
  dealt (18 with 2 players, 13 with 3, 8 with 4), never seen, so nobody can
  work out the other hands. Fours of a kind go to the Ghost too; when that
  rank comes round you feed the Ghost any one card (nobody can call it).
  Keeps games from dragging.
- [x] **58.3 Bots**: Easy / Normal / Hard. They read a claim from what they
  can see (their own cards, cards turned up, Hard remembers whole piles it
  picked up) and how often that player has lied, call when the odds beat
  what the pile would cost, bluff with cards they won't need soon, now and
  then slip an extra card into an honest play, and three styles (honest,
  bold, sheriff). Easy bots give tells: a long think and protesting a bit
  much when lying. Tuned with `tool/bs/simulate.dart`: about a third of
  plays called; Hard beats Easy about three games in four.
- [x] **58.4 The table**: pick cards (yours of the rank start picked; with
  none, a good bluff card), Play / Bluff / Feed the Ghost; a 6 s window to
  call BS or let it go (says how many of that rank you hold, and when it
  can't be true); "BS!" stamps down, the cards turn over with ticks and
  crosses, the verdict, the pile flies to whoever was wrong; the Ghost bobs
  over the pile and gulps what it's fed; bots talk; the next turns and
  ranks under the pile; end-of-game awards (smoothest liar, sharpest eye,
  biggest pickup). How to play, Play at home, tile art and preview.
- [x] **58.5 Online**: referee `BsOnline` (hands secret: each phone gets
  its own cards; plays show only how many; calls show the cards; answers
  in any order, secret until all are in, 15 s clock; bots answer at once,
  their words chosen on the referee so tells work online). New referee
  hook `turnTime`. Version 1.5 (new online game).
  → 1.5.0 · 2026-12-06

### 57. Bank! at the table (requested 2026-11-29)

- [x] **57.1 Drama by stages**: the table warms from purple through red to
  near black as the bank climbs (150 / 300 / 600 / 1000 / 2000 / 4000); from
  600 the edges glow and pulse, faster each stage, a heartbeat and rising
  embers from 2000; the bank grows, glows and beats, with a name under it
  (Getting hot, On fire, Inferno, MELTDOWN). Bots' Bank! too.
- [x] **57.2 Sounds like the poker table**: chips for each number, a pot and
  a win sound by size when someone banks, collect / wins for doubles,
  crash plus a loss by what was lost for a 7, tension on a new stage.
- [x] **57.3 Leaderboard**: a trophy button lists everyone by points, with
  what they'd have if they banked now (tap a name to fix a score); a
  trophy beside the leader's name.
- [x] **57.4 Roller**: banked players are skipped; after a round the next
  one along from the last roll starts; hold a name to give them the dice.
- [x] **57.5 Fixes**: 2 and 12 in the safe rolls no longer say Doubles; the
  7 is blue there (+70).
  → 1.4.1 · 2026-11-29

### 56. Sunk (requested 2026-11-27)

- [x] **56.1 Sunk**, our own push-your-luck card game (not a copy of any
  commercial game): dive Captain Boo's haunted wreck; treasures 1–8, a
  duplicate sinks your bag (Spare Air saves you), a run of three +10, six
  different +20 and up you come; Boo! (the others draw), Hook, Cut Line,
  Map. Bots by style and level, tuned by `tool/sunk/simulate.dart` (about
  6½ rounds to 120, hauls 13% of surfaces, Hard clearly beats Easy).
  Online with the party: the referee keeps the sea secret and publishes
  only the cards drawn (`taken`); the Map's card goes to its reader alone.
  Underwater table, light rays, bubbles, the wreck, Captain Boo's moods.
  → 1.4.0 · 2026-11-27

### 55. Tabletop tools (requested 2026-11-27)

- [x] **55.1 Who's first**: fingers on the screen, held still, one picked
  (or all numbered for the order).
- [x] **55.2 Team picker**: names (the party's, kept), 2–6 teams, shuffled.
- [x] **55.3 Dice tray**: up to 8 dice thrown like Bank!'s, tap to set
  aside, total and recent rolls.
- [x] **55.4 Card dealer**: a deck on the table; with the party each phone
  holds its own hand (referee `deck/{party}`, hands per uid); on one
  phone, hold Peek. Deal, draw, play face up, take, gather.
- [x] **55.5 Chip bank**: buy-ins / rebuys, cash-outs, a check that the
  chips add up, and who pays whom (fewest payments).
- [x] **55.7 Tabletop wording**: the tab is "Tools", the line under the
  title "Tools and instructions for playing at home.", and the home
  button shows a table.
- [x] **55.6 Coin flip and spinner**: a real 3D coin (faces, milled edge
  in slices, perspective, lighting) thumbed up on an arc, tumbling, rocking
  to rest; a wheel of your own choices with a clicking pointer.
  → 1.3.0 · 2026-11-27

### 54. Betting touches (requested 2026-11-27)

- [x] **54.1 Your pips in view** at Blackjack (`BalancePill` in the
  commentary strip) and cash tables ("Bank …" under the blinds).
- [x] **54.2 Blackjack + / −** beside the chips: ones at a tap; held, the
  step grows (5, 10, 50, … up to a tenth of the table max), landing on
  round numbers (`BjController.nudge`).
- [x] **54.3 Skip** moved to the table's bottom-right corner, away from
  Hit / Stand / Double.
- [x] **54.4 Farkle and Liar's Dice on home** (after Bank!); Tabletop
  keeps the Score counter, Bank!'s helper and the guides. → 1.3.0 · 2026-11-27

### 53. Tabletop, score counter, Liar's Dice, Farkle (requested 2026-11-26)

- [x] **53.1 Tabletop** (button beside the Store; icons only when
  narrow): Dice & tools (Score counter, Liar's Dice, Farkle, Bank!'s
  table helper) and every Play at home guide in one list.
  `GameInfo.tabletop` keeps those games off home's grid.
- [x] **53.2 Score counter** (after napps' "Score Counter: Count
  Anything"): coloured tiles (tap top +step, bottom −step, hold for a
  number pad), steps, round-by-round tables, history, undo, target,
  lowest-wins, starting score, sort, dice roller (coin to d100), turn
  timer, boards saved on the phone. Presets: Counter, Round by round,
  Life, Hearts (shoot the moon), Spades (bid / tricks / nil / bags
  calculator), Euchre, Cribbage, Rummy, Crazy Eights, Go Fish, Golf,
  Farkle, Bank!, Yacht. Not done: keeping the screen awake (needs a
  plugin).
- [x] **53.3 Party scoreboard**: one board per party on the referee
  (`boards/{party}`); everyone adds themselves once and changes their
  own score; the host adds anyone and changes anything, and can let
  anyone score anyone.
- [x] **53.4 Liar's Dice**: bots (probability, reads of who bluffs,
  spot on, tells) or online with the party (cups secret on the referee);
  a candle-lit tavern table, leather cups that shake and lift, the bid on
  a brass plaque, dice counted one by one at the reveal; odds hints.
- [x] **53.5 Farkle**: bots; six thrown 3D dice (`ThrownDice`), a felt
  tray, kept dice on a shelf, hot dice, FARKLE! stamp; to 5,000 or 10,000.
  → 1.2.0 · 2026-11-26

### 52. Debug sweep, Goofspiel and Bank! online (requested 2026-11-26)

- [x] **52.1 Bank! Play at home: a tie says so** (it named the first
  player the winner).
- [x] **52.2 Blackjack move buttons** get side room; bot bets sit under
  the name plates.
- [x] **52.3 Bank!**: the swipe hint sits under the bank instead of over
  the roll count; banked totals are bigger.
- [x] **52.4 Sweep covers every screen**: Blackjack, Bank!, Goofspiel,
  Blitz, the Lounge and both lobbies, light / dark, both ways.
- [x] **52.5 Goofspiel online**: bids any order, hidden until all are in
  (`GopsGame`; no version check on bids).
- [x] **52.6 Bank! online**: the referee rolls; anyone in banks at any
  time (a bank names its roll; one that crosses the next roll is
  refused); bots bank right after a roll; a bot's roll waits 1.2 s for
  the others (`OnlineGame.botWait`). → 1.1.0 · 2026-11-26

### 51. Fixes and touches (requested 2026-11-24)

- [x] **51.1 Intro cards turn over** in 3D instead of snapping face up.
- [x] **51.2 Online Blackjack: leaving frees the seat at once** (it stayed
  taken while the round sat unfinished); the dealer stands for you and
  the round still pays you (`gone`).
- [x] **51.3 Music fades in** from a second after launch, over a second.
- [x] **51.4 Badges explain themselves**: tap one on the profile.
- [x] **51.5 Quick stakes follow you**: Free, a round number a little
  under the average of your last three stakes, double that, Max; and a
  box to type any amount (`Account.stakeSuggestions`).
- [x] **51.6 Blackjack online: stale seats clear** (a table nobody's
  moved for two minutes stands its people up; sitting elsewhere gets you
  up from your old table).
- [x] **51.7 Blackjack names and bubbles**: wider seats so names show in
  full; the dealer's bubble sits on the open left side.
  → 1.0.3 / 1.0.4 · 2026-11-25

### 50. Blackjack online, Online / Local, sounds (requested 2026-11-22)

- [x] **50.1 Bots leave quietly**: every table element is keyed by seat
  and who sits there, so a bot getting up doesn't redeal the others.
- [x] **50.2 Straight to the tables**: the Blackjack tile opens the floor
  (`GameInfo.direct`), with How to play and Play at home buttons there.
- [x] **50.3 Online / Local switch** (`WhereSwitch`) on the Blackjack
  floor and Cash Games. Local Blackjack plays your house rules; online
  tables each have their own (`BjTable.onlineRules`: Corner 6:5 H17 8
  decks, Main standard, High limit 2 decks + surrender, Vault 1 deck +
  surrender, no DAS).
- [x] **50.4 Blackjack online** like the cash tables: referee
  `bj_tables.dart` (shared tables, bots, bets off the wallet, insurance,
  turns and timeouts; hole card in `bjSecrets` until it turns), app
  `BjService` + `OnlineBjController` (rebuilds each round from the dealt
  cards and plays it back on the same screen, your seat turned to the
  middle).
- [x] **50.5 New sounds** (picked from the samples artifact
  https://claude.ai/artifact/7qkGReaZUkhEotHQ8q3JeD): kalimba for small
  and medium wins, warm keys for the big win and the clash, felt & taps
  for losses and tension (a soft heartbeat), chip taps for your turn;
  chips and pot unchanged. Made with `tool/sounds/synth_round*.py`.
- [x] **50.6 Blackjack Skip**: hurries the bots and dealer along until
  your move (as in poker); online, bots' cards go by quicker.
  → 1.0.2 · 2026-11-22

### 49. Promote to TestFlight too (requested 2026-11-22)

- [x] **49.1 One promote for both stores**: `promote-closed.yml` also adds
  the build to TestFlight's external group "Friends", sets What to test
  from `AppInfo.latest` and submits it for beta review.
- [x] **49.2 Store wording**: felts and card backs say Use / In use.
  → 1.0.1 · 2026-11-22

### 48. Store, dice, Blackjack floor (requested 2026-11-22)

- [x] **48.1 Ghost intro**: the deck riffles, the app icon's ghost
  (plain eyes) peeks out from behind it, looks about, crouches and springs
  into a quick swoosh round the deck, scooping it up; the cards trail
  from under him into a bobbing fan as he leaves, then "Duel"
  (`GhostMark`, `core/theme/ghost_mark.dart`; timed like Pixar's lamp).
- [x] **48.2 Game order**: Poker Lounge, Blackjack Tables (renamed),
  Spades, Go Fish, Crazy Eights, Goofspiel, Blitz, Bank!, Four in a Row.
- [x] **48.3 Blackjack Tables tile**: a half-moon table from above, the
  dealer's chip tray, an Ace up and the hole card, a gold 21 chip.
- [x] **48.4 Real dice, swipe to roll** (Bank!): cubes drawn in 3D
  (top, front and side, lit, pips on every face; `CubePainter`) that
  tumble end over end and settle on the roll; swipe up on the table (or
  tap) instead of a Roll button (`SwipeToRoll`); at home too.
- [x] **48.5 Store** (next to Profile): fancy face parts cost pips (every
  day ones stay free; whatever you wore before is yours), card backs
  (every face-down card) and table felts (the card games' tables); try on
  before you buy; locked parts in the profile open the store. Prices are
  a first guess. Owned items are kept on the phone for now.
- [x] **48.6 Sets**: six themed sets (Pirate, Party animal, Wild West,
  Spooky, Night sky, Royalty); own all four pieces for a prize and a
  badge on your profile.
- [x] **48.7 Daily challenges**: three small goals a day that pay pips
  (play / win a game, beat Hard bots, play three games…); no streaks,
  nothing lost; a badge on the Store button when one's ready.
- [x] **48.8 One bot by default** (was three).
- [x] **48.9 Blackjack floor**: a lobby like the cash games: every table
  with its limits, bot level and who's sitting there (bots now; built so
  shared online tables can slot in), your record (hands, win rate, net,
  blackjacks, best win). Local only for now.
- [x] **48.10 House rules**: dealer on soft 17 (stands / hits), blackjack
  pays 3:2 / 6:5, decks (1 / 2 / 6 / 8), double after split, insurance
  (offered on an Ace), late surrender; usual rules by default.
- [x] **48.11 Four in a Row: no hints**: no arrows, stars or warnings about
  threats or wins; you spot them yourself.
  → 1.0.0 · 2026-11-22

### 47. Blackjack tables and cash table colours (requested 2026-11-21)

- [x] **47.1 Dealer first**: a real table's shape (straight edge for the
  dealer, gentle curve round the players), Dot big at the head; decals:
  card frames, a band of suits, betting circles; no rules printed.
- [x] **47.2 Colours by stake**: green, blue, red, black (`Felt`), black
  tables deal gold-trimmed cards (`GoldCards`); cash tables too.
- [x] **47.3 Five fixed seats**: nothing overlaps; bots join and leave
  between rounds.
- [x] **47.4 For counting**: the shoe shows its decks and how much is
  left; shuffles happen between rounds with "New shoe!" and a line.
  → 0.11.10 · 2026-11-21

### 46. Consistency pass and sounds (requested 2026-11-21)

- [x] **46.1 Same pieces everywhere**: Blackjack uses the shared top bar
  (`GameTopBar`, now with an optional stake); Bank! at the table has the
  same back button; leaving / ending asks in the app's own dialog
  (`askToon`, used by `confirmLeave` too) instead of a stock one; the
  score editor is a Toon dialog; every seat is a `FaceRing` with a
  `NamePlate` (Goofspiel, Blackjack incl. the dealer, Bank!).
- [x] **46.2 Sounds** as poker does them: a pot / hand won or lost is
  small or medium, the game itself big. Goofspiel: prize up (your turn),
  bids down, the turn-over, wins / losses by pot size, tie clash, game
  win / tie / loss. Bank!: throw, dice clack on landing, lucky 7, doubles
  (medium when big), a seven taking your bank (small / medium), your bank
  (pot + small / medium win), bots banking, your roll, the end. At home:
  the same plus a win for the final standings. Blackjack: your-turn
  chime softer, no double tick on the move buttons.

### 25. Hold'em cash tables (requested 2026-10-22; built in 33)

- [x] **25.1 Online cash tables, open to everyone**: a set of public
  Hold'em tables at different stakes, always running with bots; any
  player can sit down at any time and takes a bot's seat (the bot comes
  back when they leave), so any number of people can play. Leave any
  time (mid-hand: fold, then cash out).
- [x] **25.2 Pips are the chips**: buy in from your balance, cash out to
  it. You need the pips (no credit); earn them in the other games first.
  No cut: it's among friends, not a casino.
- [x] **25.3 Unlocks**: bigger tables open up as you go (e.g. by balance
  or by what you've won).
- All three done in 33 (shared tables, buy in from your balance, tables
  unlock by balance). → 0.11.0 · 2026-11-13

### 12. Fixes

- [x] **12.9 System buttons hide on its side** (requested 2026-10-21, on a
  tablet): with the phone or tablet on its side, Android's navigation
  buttons and status bar hide (immersive sticky): a swipe in from the edge
  shows them for a moment, then they slide away. Upright, they show as
  before (`core/theme/system_bars.dart`). → 0.8.9 · 2026-10-21

- [x] **12.8 Four in a Row: the disc really drops** (reported 2026-10-21):
  the falling disc was drawn inside its own hole, under the empty holes
  above it, so it flickered in and out, and it used a bounce curve that
  started fast. The board is now layered like the real one (discs behind
  a blue front with holes cut out): the disc enters from above, speeds up
  as it falls, shows through each hole it passes and settles with a small
  bounce. → 0.8.8 · 2026-10-21

- [x] **12.7 Layout sweep** (requested 2026-10-21, after chips covered a
  showdown): went through every screen's screenshots, both phones, both
  ways round. Hold'em: the pot now flies into the winner's face and fades
  as their stack counts up (it used to sit on their cards or name plate);
  bots up the sides show turned-up cards beside them on a phone on its side
  (they went off the top of the screen); side players' bets sit further in,
  clear of their name plates; the stake badge wraps under the title instead
  of squeezing it to "T…". Everything else checked out (cards caught mid-
  flight aside). → 0.8.8 · 2026-10-21

- [x] **12.6 Fix: sheets stuck half closed** (reported 2026-10-20): the
  poker hands chart (and How to play, read cards, hand history) were
  resizable sheets with a 40% minimum: a quick swipe down shrank them to
  that and stopped, squashing the chart. Now they're a fixed height that
  slides away whole (`core/theme/sheet.dart`, `showToonSheet`): drag or
  flick the top, or pull the list down past its top, and it closes in one
  go. → 0.8.7 · 2026-10-20

- [x] **12.5 Fix: online Hold'em could stall** (found 2026-10-20 by the
  fuzz test): a hand can finish with no moves at all (a short stack all in
  on the blinds against one other player), and the referee only dealt the
  next hand after a move, so nobody was to act. It now keeps dealing until
  someone has to act. → 0.8.7 · 2026-10-20

- [x] **12.4 Fix: Blitz buttons hidden behind your hand** (found
  2026-10-20 by a test): on a small phone on its side, with Pair and
  BLITZ both on offer, the second button wrapped onto a new line under
  your cards and couldn't be tapped. They now stay on one line, shrunk to
  fit. → 0.8.6 · 2026-10-20

- [x] **12.3 Fix: online Hold'em "Something went wrong"** (reported
  2026-10-19): Firestore can't store a list directly inside a list, and
  Hold'em keeps its moves as `[kind, amount]` pairs in per-hand lists, so
  the referee's first write of a Hold'em game failed (Four in a Row, the
  only game tested on the emulator, has none). `FirestoreStore` now stores
  an inner list as `{_list: [...]}` and unwraps it on reading; the app
  unwraps it too (`unnestLists`). The emulator test now plays a whole
  Hold'em game with two people and two bots, and a fuzz test plays 40
  random ones on the referee. → 0.8.4 · 2026-10-19

- [x] **12.2 Fix: stuck on the splash screen** (reported 2026-10-18,
  0.8.0). Cause (found on an emulator, `android-smoke.yml`): CI's
  `flutter create .` re-resolves packages and ignored `pubspec.lock`, so
  build 13 shipped shared_preferences_android 2.5.0 (out the day before,
  now JNI-based), whose `getAll` call fails in release builds; reading the
  saved account threw before the app drew anything. Now CI puts the
  committed lockfile back after `flutter create` (`pub get
  --enforce-lockfile`), a failed account read falls back to an unsaved
  one, and the app no longer waits for Firebase either (starts in the
  background, 15 s limit; Friend mode switches on when it's up).
  → 0.8.1 · 2026-10-18
- [x] **12.1 Fix: Four in a Row bot never moved** (Normal / Hard, real
  speed): its background look-ahead sent a closure that dragged the
  controller (and its timer) into the isolate, which can't be sent, so the
  bot sat on "Thinking…" forever. Now only plain data crosses, with a
  fallback to thinking on the main thread; `row_isolate_test.dart` runs it
  at real speed. → 0.5.0 · 2026-10-12
