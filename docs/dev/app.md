# App layout: where things are

A map of `lib/` and `packages/duel_engine/`, game by game. Read the parts for what you are changing.

- **Game rules and bots** live in `packages/duel_engine/` (pure Dart path
  package, no Flutter: `cards.dart`, `difficulty.dart`, `<game>/…`), shared
  by the app and the online referee (`server/`). Below, a game's
  `engine/x.dart` means `packages/duel_engine/lib/<game>/x.dart`; import it
  as `package:duel_engine/<game>/x.dart`. Never import Flutter there.

- **Mastery** (`core/recap/mastery.dart`, tasks in each `<game>_notes.dart`):
  ten layers of three tasks per game, counted by `Notebook.write` from the
  `GameRecap` (traits, place, level); only the layer you're on counts.
  Shown by `MasteryTasks` / `MasteryRing` (preview, record, your own player
  card) and `GameGains` (end card). A new game needs its 30 tasks and an
  entry in `rankedGames`; `test/recap/mastery_rating_test.dart` checks both.
- **Ranks** (`core/recap/rating.dart`): Elo per game against everyone at
  the table, always kept, shown once `account.hasRanks`. `Ratings.scales`
  is measured (`tool/balance/ratings.dart`): redo it when bots change.
  Yours goes online inside your face (`Account.shownFace`), for show only.
- **Player card** (`core/recap/player_card.dart`): wrap a seat in
  `PlayerTap`. Poker has its own (`showReadCard`).
- **Gameplay store items** (`core/store/gameplay.dart`) can ask for a
  record (`needs`) and hide what they are (`before`). Debug > Gameplay shop
  meets every condition.
- **Extra Hard** (`Difficulty.extraHard`, bought once: `Account.hasExtraHard`):
  each bot works its move out in a `Thought` (`thought.dart`: small steps,
  `best` so far, `finish()` for the referee), mostly `Playouts` over deals
  that fit what a player could know (`<game>/<game>_think.dart`;
  `tricks.dart` for trick games). A bot's `thought(…)` is what the app
  asks for; controllers wait with `ThinkAhead` (`core/session/think_ahead.dart`),
  which thinks in 4 ms slices during the bot's pause, so no frame is
  missed. Names from newer apps go through `Difficulty.parse` (unknown =
  Hard). Test `d.sharp`, not `== hard`, for "Hard or above". How strong it
  is: `dart run tool/balance/extra.dart <game|all> [games] [me:them] [players]`
  (the duels are in `tool/balance/duels.dart`; small seeded samples run in
  `test/extra_hard_test.dart`). The picker and its lock:
  `features/store/difficulty_pick.dart`.

- `lib/main.dart`: `DuelApp` (loads the `Account`, applies light / dark,
  `AccountScope` + `PlaySetupScope`).
- `lib/core/account/`: `Account` (name, avatar, pips balance (may go
  negative: debt; synced with the server's wallet, see Online), currency display, theme, per-game stats; saved by
  `PrefsStore`), `stake.dart` (`StakeTicket`: the stake is taken at Play!
  and settled once per game; `StakeBadge`, `StakeResult`, `confirmLeave`
  forfeits). Win = stake back + stake x opponents x difficulty rate (0.6 / 1.25 / 1.75 / 2.5).
- `lib/core/avatars/faces.dart`: `Avatar` (skin, head, eyes, nose,
  mouth, hat (hair and hats), extra; all open for now; `withPart` /
  `partValue` by `FacePart`; `Avatar.random`, `Avatar.forName` (online
  bots: same face on every phone); `toJson` keeps the old `face` key for
  older apps, `fromJson` maps it back), `Persona` (`Persona.bots`: random
  names from `botNames`, random faces), `Face` (`Face.part`: one part or
  a close-up, for the profile's tabbed builder). Drawn by `FacePainter`
  in `face_art.dart` (part file: outlines, shading, ears; `_fit` keeps
  tall / wide hats in the box; `_rise` / `_halfWidth` per hat). Offline poker
  deals each bot a random hidden `BotStyle`; online, the referee maps
  party bots' `Look`s to styles.
- `lib/core/table/table_bits.dart`: what every game table shares:
  `GameLayout` (upright: top bar / commentary / table / controls; on its
  side: table left, the rest in a right-hand `SidePanel`;
  `GameLayout.wide(context)` for table code), `GameTopBar`,
  `CommentaryStrip`, `SpeechBubble`, `GameOverCard`, `FlyingCards`,
  `FeltPanel`, `DealIn`, `Pop`, `SuitConfetti`, and the shared card
  motions: `DealCard` (dealt from somewhere, spinning, turns over as it
  lands), `FlipIn`, `TurnOver` (a card already down turning up),
  `FaceRing` (a seat's face in its ring). `felts.dart`: `Felt` (green /
  blue / red / black by stake, `Felt.forLevel`; blackjack and cash
  tables); black tables wrap their cards in `GoldCards` (`card_view.dart`).
- **The same cues at every table** (all in `table_bits.dart`; use them,
  don't make a game's own):
  - Your turn: `CommentaryStrip(yourMove:)` eases to yellow, nudges once
    and ticks the phone (one shot: nothing repeats, `test/idle_test.dart`).
    A long line is set smaller (14 down to 11) before it's cut.
  - The number at the start of the strip: `ScorePill` (rolls, tints green
    / red for a moment; `plain:` for counts like dice left).
  - The end: `GameOverCard` (dims the table in, rises, buzzes once); a
    custom end card wraps itself in `EndScrim` and calls `endBuzz`.
  - A greyed-out action: `WhyNot(reason:)` round the button says why in a
    2 s notice when it's tapped ("Nobody has bid yet").
  - `GameTopBar` on a phone's side: title on one line, the subtitle
    under the row on one line (both shrink to fit, never wrap).
  - Touch: a pick `Haptics.tick()`, a move you make `.tap()` (cards
    played, `SwipeToRoll`), your dice landing `.confirm()`
    (`ThrownDice(buzz:)`), the end `.thud()` / `.confirm()` (`endBuzz`).
  - Keys: every game screen has one `GameKeys` round its controls, each
    key in its button's tooltip (`Desktop.keyTip`; `KeyTip` round a hint
    with no button).
  - Your hand (`core/web/desktop.dart`): the cards sit in a `HandFan`
    (a `Stack`), each tap detector ends `.liftsAt(c.focus, i)` (`.lifts`
    for tiles). A card you can play or pick rises 8 under the mouse and
    is drawn in front (hits stay where the cards rest), sinks 3 while
    pressed (fingers too), on top of the game's own lift; a card you
    can't play doesn't move. `c.focus` (`HandFocus`, on the controller)
    is the keyboard's place: spread `c.focus.keys(taps)` into `GameKeys`
    (← → walk the live cards, Enter / Space click; `enter:` for what
    Enter does otherwise, `keep:` where you pick several). `taps` is one
    list per screen (`_taps(c)`), shared by the hand and the keys.
    `test/card_hover_test.dart`, `test/desktop_input_test.dart`.
  - Small motions go through `Motion.of` (implicit animations, deals,
    flips, pops); timers and anything a controller waits on don't.
  - `CardView` reads out as the card's name; art colours live in one
    named place per game (`Tavern`, `Ember`, `Lounge`, `Casino`…), never
    inline.
- **Consistency across games:** a new game reuses these (deals, reveals,
  faces, speech bubbles, pops, sounds, live scores in the commentary
  strip) so every game feels the same; don't write a new animation for
  something another game already does.
- **Recap (every game's end):** `core/recap/recap.dart`: a game's
  controller makes a `GameRecap` once it's over (players best first, a
  `line` each, `Traits` = counts of what each did; `drawn` for no winner)
  with the game's `GameNotes` (`lib/games/<game>/<game>_notes.dart`:
  `notes` about play, `tips` = Improve your game, `feats` paying pips;
  `standardFeats` too unless `standard` is false, as for Hold'em). End
  cards show it (`GameOverCard(recap:)`; poker passes its own `board:`. Both
  are an `EndCard`: result band, standings, pinned buttons; two columns on
  its side) via `RecapBoard`, which writes it to the
  `Account.notebook` once (`recordGame`: your record and streaks, everyone
  you've met by name with their traits summed, feats). `showLeaderboard`
  (end card and the preview; `GameInfo.notes`). Daily streak:
  `Notebook.checkIn` / `Account.dailyCheckIn`, `features/home/daily_streak.dart`
  (real app only). Hold'em records from `GameSummary` (`RecordGame`,
  `poker_notes.dart` maps `PlayerReads` to traits).
- **Improve your game (all games, one screen):** `core/recap/coaching.dart`
  (`Coaching.of`: the one thing to work on, what went well, your numbers)
  and `coach_view.dart` (`showTips`, `MeasureBar`, the end card's
  `ImproveTeaser`). A game's `GameNotes.measures` gives 3-5 `Measure`s:
  traits over traits, the good range, `least` to say anything, `weight`
  (0 = luck, only shown), and a `Fix` per side (its title = the matching
  tip's, whose text is then the why). Never use `highs` traits in one. The
  thing to try is kept as `PlayRecord.focus` (an `Aim`, key `n`), and the
  next game that can tell says whether you did it.
- **Small touches:** `core/recap/streak.dart` (`RunLine` at the top of a
  recap: 3 / 5 / 10 wins in a row, from `Notebook`; one kind line at four
  and seven losses; the hour after midnight), `core/table/arrival.dart`
  (`Arrivals` + `Arrives`: a friend drops into the party list),
  `core/theme/poke.dart` (`Poke`, `PokeGhost`, `Ripples`),
  `core/table/banter.dart` (`Banter`: a bot's remark at most once every
  `gap` turns, no line twice; each game's `<game>_banter.dart` picks the
  moment from public events only, and the screen leaves it unsaid if it
  can't keep off the cards). Bot games only. Tests: `test/fun/`.
- **Resume (bot games):** a bot game opened by the preview's Play! sits
  under a `BotGameScope` (`games/bot_game_route.dart` `botGameScreen`);
  its screen takes the slot (`BotGameSlot.of`, `take()` = the save to
  pick up) and `follow`s its controller, a `Resumable` (`saveMark`,
  `snapshot()`; `core/session/bot_game_save.dart`), saving to
  `Account.botGame` after every move (device only) until the ticket
  settles (`Account.settle` clears it). Snapshots: the engine's own seed
  (`newSeed`; bots keep their own `Random`) + every move, replayed through
  the engine on `saved:`; Four in a Row its discs, Goofspiel prizes +
  bids, Hold'em `PokerController.snapshot` between hands (`slot.keep`).
  Local Blackjack / cash tables save `{game: blackjack|cash}` (crowd /
  stake; cash chips stay on the table, `Account.cashTableChips`). Launch:
  `_MatchWatcher` calls `reopenBotGame` once (online first). A new bot
  game: its controller takes `saved` and implements `Resumable`, logging
  every move. Tests: `test/resume_bot_games_test.dart`.
- **Background:** `core/session/away.dart`: `Away` (set from main.dart's
  lifecycle); `Sound` and `Music` stay quiet while away; game controllers
  pace with `GameTimer` (holds until back) and online heartbeats use
  `awakeTimer` (skip while away, so shared tables sit you out).
  **Stepping away** (same file): `Absent` = away from the table while the
  app runs: a desktop browser with `Account.keepPlaying` (Settings, on by
  default, `Desktop.browser`) keeps `Away` off when hidden (music, sounds,
  timers carry on) and is `Absent` after 10 s (`Absent.background`, from
  main.dart); `IdleWatch` (taps / keys from the app root; screens say
  `expect(this, waiting)`: `PartyService.waitingOnYou`, online cash /
  Blackjack controllers) puts up "Are you still here?" (`StillHere`,
  `Key('still here')`) after 60 s owed, online only. While `Absent`:
  `PartyService` stands aside (`/away {idle: true}`, rejoins on return),
  table ticks send `away` (sat out at once), hello says away.
  `Absent.tabHidden`: a hidden tab right now (before the 10 s). Back on
  screen, `AwayNote` (`core/table/away_note.dart`, over the table, clear
  of the side panel with `overTable`) says which hands were played for
  you and why (counts from the referee: `docs/dev/online.md`).
  Relaunch / refresh: home's `_backToParty` (party screen via
  `Account.partyScreen`, Friend mode), `_backToTable` (`seatedAt`), and
  the watcher reopens the party's game.
- **First launch:** `FirstRun` (`home/welcome.dart`): age and terms, then a
  name with a random face (`surpriseFace`), then `FirstGameScreen`
  (`home/first_game.dart`: Friends → `PartyScreen(start: true)`, three free
  games against easy bots, or home). Skipped by an invite. The question
  waits through a restart (device note `first game`).
- **The way in:** every push of a table is a `TableRoute`
  (`core/table/entrance.dart`: 0.8 s; `_ways` says how each game covers the
  page; a new game adds itself there). The table is built once the page is
  covered, so tests pump a second after Play!. Reduce motion: a plain page.
- **Auto Skip** (`core/session/auto_skip.dart`, `Account.autoSkip`): each bot
  game's controller runs its waits through `_rush(ms)`, which shortens only
  the bots' part; poker and Blackjack act as if Skip were held. The switch:
  `AutoSkipButton` beside Skip, `StopSkippingCorner` on poker's table,
  `AutoSkipPill` on the strip elsewhere. Never online.
- **Kept games:** leaving a bot game asks (`confirmLeave`): Keep for later
  moves the save from `Account.botGame` to `Account.kept` (one per game, this
  device only, nothing settled); End it is a loss. `openKept` picks it up,
  `dropKept` ends it. Lounge games keep themselves (`canKeep`). Home's
  `JumpBackIn` lists what's open and nothing else.
- **Poker's rooms:** `LoungeRoom` + `LoungeOffer` cards (`lounge_room.dart`)
  for Sit & Go, Tournament, Boss Tables, Cash and the party's two; colours
  from `PokerRoom.mix(blue, red)`, which follow `Account.poker`.
- **First-game tips:** `FirstTips` (`core/help/first_tips.dart`) wraps a
  game's `CommentaryStrip`: each tip once ever, only in your first game of it
  (with friends too, on your own turn), no taps taken, never waited for.
  `game:` is the catalog id. In all but BS, Go Fish, Blitz, Bank!, Farkle and
  Sunk (`test/game_tips_test.dart`, `test/first_game_test.dart`).
- **Accessibility** (Settings): `Sight.fourColours` / `Sight.marks`
  (`core/theme/sight.dart`), so suit colours go through `suitColour(suit)`,
  never `isRed ? …`. Large phone text: pages take all of it (2×), a game's
  `Zoom.game` up to 1.25×; `textRoom`, `TextCap`, `OneLine`
  (`core/theme/desktop.dart`) for rows and boxes that can't grow. A picture
  you can press gets `.named('…')`. `test/large_text_test.dart` and
  `test/named_buttons_test.dart` hold every screen to it: add new ones there.
- **Browser drawing:** a new kind of drawing (odd clip, gradient, hairline)
  may need a place in `DrawAhead`; `tool/web/draws.cjs` says so. Fades of
  small things go in a `FadeRoom`.
- **Page changes:** `PageChange` (`core/theme/page_change.dart`): slide plus a
  paper-coloured veil, one page drawn at a time. Never fade a whole page:
  that's an offscreen layer of the full screen on every frame.
- **Landscape:** every screen must work both ways (tests run each phone
  upright and on its side: `phones` in `test/screens.dart`).
  `core/theme/split_page.dart` (`SplitPage`: two columns on its side) for
  menus; `core/theme/rotation_fade.dart` fades the layout in on a turn.
  `test/sweep_test.dart` renders every screen light / dark, both ways.
- **Desktop windows** (the browser): `core/theme/desktop.dart`. `Zoom.app`
  (main.dart's builder) draws the whole app larger past ~1440 x 900;
  `Zoom.game` wraps every game screen's body (Scaffold body, so end cards
  and overlays scale with the table) for ~1200 x 700 at most. Both keep the
  same widgets at any zoom (resizing never rebuilds the navigator) and do
  nothing on phones. Pages cap their width with `gutter(width, max)` as
  the scroll view's side padding (wheel works anywhere): `SplitPage.maxOne`
  720 upright, `maxTwo` 1160 side by side; `MaxWidth` for non-scrolling
  ones. Never cap below 915 for a layout phones use on their side. A new
  game screen: `body: Zoom.game(child: SafeArea(...))`. Check with
  `test/desktop_test.dart` (`desktops` in `test/screens.dart`, eight
  windows; `DESKTOPS=hd,qhd` for a few, `SHOTS=dir` for pictures).
  **Nothing stretches across a big window:** forms (fields, name lists,
  a setup page) cap at `formMax(width)` (720 from 1000 wide, else 960, so
  a phone on its side keeps its width): `MaxWidth.form`, or
  `gutter(width, formMax(width))` in a scroll view, `ToolPage(form: true)`
  (`ToolPage.formSide` for its list). Dialogs cap at 460 (`Toon.theme`),
  bottom sheets at 640 (Material 3), SnackBars at 560 from 1000 wide
  (`SnackWidth` in main.dart's builder; a floating one spans the window
  otherwise). `test/desktop_test.dart` checks a form and a SnackBar at
  1920 x 1080.
  **Words and icons follow the device:** never "phone" for this one:
  `ScreenKind.here.noun` / `.icon` / `.oneForAll` ("One computer for
  everyone"). Touch words go through `Desktop.words(text)` (tap → click,
  swipe up → click, tap in → enter; only with `Desktop.hints`, so phones
  and tablets keep theirs): `CommentaryStrip`, the guides, `ToolPage`
  subtitles, `SwipeHint` (says Space only with `space: true`, where Space
  rolls) and game previews already do. **Music by Help:** the
  `SoundButton` sits just before the `GuideButton` (`GameTopBar`; poker's
  own bars too), upright, on its side and on a desktop; never in a side
  panel's stats.
- **Back goes up** (`core/session/places.dart`): home is the root; the
  party, Friends and Tabletop sit under it; a Tabletop helper under
  Tabletop. A tap down into a menu is a plain push and back retraces it.
  A sideways jump (a banner's Join / Back to it, a notification, an
  invite, a join link, the friend invite's trip to the party) calls
  `jump(nav, place, open:, over:)`: it pops everything above home, keeps
  `place` if it's already open (nothing opens) and any of `over` (the
  party's helper keeps Tabletop under it), then `open` pushes it. So the
  phone's back, predictive back, the browser's back and Escape (all one
  stack) go up from where you landed. Never closed by a jump: games and
  tables (`DoingMark` bot / cash / bj / match), party games (`pushGame`)
  and the party's open helper (`HelperSessions.push`), via `Jump.keep`;
  the jump opens over them. Screens a jump looks for are pushed with
  `placeRoute(Place.x, ...)` (the place rides in `RouteSettings.arguments`;
  a route name would show in the browser's address bar). A new place: add
  a `Place`, push it with `placeRoute` everywhere, jump to it from banners.
  Tests: `test/back_up_test.dart`, the helper-banner one in
  `test/tabletop/shared_tools_test.dart`.
- `lib/features/profile/`, `lib/features/settings/`, `lib/features/store/`:
  the buttons atop home (Profile, Store, Settings).
- **Home's strip** (`features/home/home_strip.dart`): the lines by priority;
  who's online is refetched at most every 5 min when home shows
  (`FriendsService.freshen`) and believed for 10. `CrewKeeper` remembers
  the last party's people.
- **Buttons ease, 1.18**: `ToonButton` runs its colour over and a changed
  word cross-fades (`FadeWord`, for a plain `Text` or one in a `FittedBox`;
  numbers in it just count). Words never change size on the way: Luca
  refused the first version, whose old word grew. In a test,
  `pumpAndSettle` before looking for the old word to be gone.
- **Store, 1.17**: prices are `shopPrices` in the engine (the referee's too);
  show `Account.priceOf(item)`, never `item.price` (the day's deal; off in
  tests: `Shop.deals`). `DiceStyle` / `ChipStyle` (`cosmetics.dart`) apply
  wherever dice or chips are drawn without a colour of their own. Saved
  looks: `Account.look`. A new item: its enum value and its price.
- **Store** (`core/store/`: `shop.dart` `Shop` prices per face part /
  `CardBack` / `TableFelt` (0 = free), `ShopItem` ids like `hat.crown`,
  `Collection` sets (prize + `SetBadge` on the profile); `cosmetics.dart`
  `CardBack.chosen` (every face-down `CardView`; gold tables keep theirs)
  and `TableFelt.chosen` (`Toon.felt` / `Toon.wood` are getters that
  follow it: the card games' tables; casino tables keep `Felt`);
  `daily.dart` `Challenge.forDay` (three a day from the date, counted in
  `Account.settle` / `settlePrize` / `payout` via `_dailyGame`)). `Account`:
  `owns` / `buy` (no credit; finishes sets) / `wear` / `wearing`,
  `cardBack`, `felt`, `daily*`, `claimDaily`; owned ids are local only;
  an old save owns whatever it wore. Profile: locked parts show a price
  and open `StoreScreen(item:)`; Surprise me uses owned parts only. Prices
  are a first guess Luca may change. Music tab (`ItemKind.music`,
  `Shop.trackPrices`, `ShopItem.ofTrack`; wearing one = `Account.music`):
  each `Track` is a `Record` (`core/theme/record.dart`, label in
  `Track.color`) spinning on the felt; the first five are free, Duel's
  own 1,500. Listen (`_ListenButton`, or tap the record) plays it via
  `Music.preview` for `previewTime` (30 s; a picked track plays while
  Listen is on). Settings' music is a drop-down (`MusicPicker`,
  `showMenuBy`, `Key('music menu')`, items `'music <name>'`); locked
  tracks open the Store.
- `lib/core/sound/sound.dart`: `Sound.play(Sfx.x)` / `later` / `deal(n,
  gapMs)` (match the game's deal animation; each recording has a `_Pool`
  of players loaded once, stopped and replayed: low-latency players never
  hear a sound end)
  (audioplayers, SPM on iOS; mp3s in `assets/sounds/`: Kenney CC0 plus
  our own synthesized wins / losses / turn / tension / clash, made by
  `tool/sounds/synth_round*.py` and `synth_motion.py`, see `CREDITS.txt`). Silent
  until `Sound.start()` in main(), so tests stay quiet; Android: game
  usage on the media volume, no audio focus (mixes with Spotify); iOS:
  ambient (mixes, silent switch); `Account.sound` /
  `volume` in Settings. `ToonButton` ticks by itself; games call it from
  their controllers (wins / losses: small = a hand, medium = a big pot,
  big = the game). `Music` in the same file: one `Track` on a loop
  through just_audio (`LoopMode.one`; ExoPlayer / AVQueuePlayer loop
  gaplessly; it leaves the audio session alone: no interruptions handling,
  no Android attributes, no session activation, so audioplayers' settings
  stand), `Music.asset(t)` = `assets/music/music_<name>.m4a` (the Store's are in
  `shelf/`: only on the site, a phone fetches one the first time it plays,
  `track_files_io.dart`)
  (`CREDITS.txt`), `Account.music` (null = off) / `musicVolume`, paused in
  the background (main.dart). Every file is a seamless loop as gapless AAC:
  `tool/music/encode_loop.py` (length a whole number of 1024-sample
  frames, an edit list that skips the priming and run-up;
  `test/music_test.dart` checks it); the five free CC0 tracks were cut to
  loops by `tool/music/loop_old.py`. The Store's tracks are our own,
  written note by note in `tool/music/tracks.py` and played by
  `engine.py` (fluidsynth + sampled instruments + numpy synths, recorded
  ride / foot hat from Swirly Drums, -20 LUFS); see its README.
- `lib/core/app_info.dart`: version, `latest` (Play's What's new),
  `revisions` (About).
- `lib/core/session/`: `PlaySetup` (the connection bar: Bots / Friend,
  `Difficulty`, bot count; `party` and `partySize`), shared by every screen.
- **Performance:** anything that loops or moves on its own goes inside a
  `RepaintBoundary` (faces, `CardView`, chip piles, felts, `GameLayout`'s
  parts and tile art already are), or it redraws the whole screen every
  frame. `MainActivity.kt` asks Android for the fastest refresh rate
  (mode id + rate, on create and resume; opts out of Android 15's
  power-saving rate cap) and answers `duel/display` `info`; iOS opts in
  via `CADisableMinimumFrameDurationOnPhone`. **Developer** (Settings,
  under About): hold About 5 s, or right-click it twice, unlocks it on
  this device for good (`core/debug/developer.dart`; Android keeps it in
  `duel_device` prefs, outside the backup; not in the account).
  Moderation (moderators only), Performance (`performance_screen.dart`:
  on-time share, late frames by screen, screen info, smoothness test,
  frame-rate badge, graphs, layer checkerboard) and Debug
  (`core/debug/perf.dart`: launch animation, device info, Ping server, Log
  and Copy report from `Diagnostics`, money). Every frame redraws the whole
  screen in the browser (no raster cache), so: loops that run for
  minutes use `SlowTickerProviderStateMixin` (`core/theme/slow_ticker.dart`,
  30 ticks a second); a builder never switches between `child` and a
  wrapped child (it rebuilds the subtree each time; `HoverLift` keeps
  its transforms); no per-second `setState` for something not shown.
  `?perf` in the browser's address logs each frame's build / raster.
  **A screen at rest asks for no frames** (`test/idle_test.dart`: every
  menu and bot game; `test/online/idle_online_test.dart`: an online
  game); a screen meant to move while it waits is named in that test.
  **Home goes quiet when covered:** `AccountScope`, `PartyScope` and
  `PlaySetupScope` are `LiveScope`s (`core/session/live_scope.dart`: an
  `InheritedNotifier` with an off switch); `QuietWhenCovered`
  (`play_setup.dart`) round home's page turns them off under an opaque
  route (it reads `TickerMode`) and home catches up in one rebuild when
  it shows again (`test/quiet_home_test.dart`). So: inside
  `_HomePage` only *draw* from the scopes; anything that must act while
  hidden listens to the notifier itself (`_MatchWatcher` does) or sits
  outside. The debug report (Copy report) also carries start-up step
  times (`Startup.mark` / `timed`, one `startup:` line in the log when
  the curtain lifts), the smoothness report (`core/debug/frames.dart`,
  `Frames`: late frames by the screen's own rate (8.3 ms at 120 Hz), per
  screen and per moment (opening / scrolling / other), split into build,
  draw and waiting for the phone; each frame over 50 ms gets a
  `slow frame` line in the kept log; a new menu gets its name in
  `Frames.names`, main.dart; `?perf` prints the same places) and the server line's counts (`LinkStats`). Audit:
  `docs/dev/audit-app.md`.
- **Game pictures are images** (`lib/games/still_art.dart`, `icon()` in
  `art_kit.dart`): drawn once per size, kept (32 MB at most), drawn afresh
  after the background. The engine works a vector picture out again every
  frame, even behind a `RepaintBoundary`. Home builds its tiles ahead
  (`_Ahead`), a row at a time once the launch is over. Sound effects'
  players have no position updater (`test/sound_idle_test.dart`): with
  one, every player used calls the phone on every frame for good.
- `lib/core/theme/toon.dart`: the cartoon look (`Toon` colours, `ToonBox`,
  `ToonButton` with hold-to-repeat, `chips()` formatting).
  **Money words follow the player's currency** (`Account.money(n)` for
  amounts, `CurrencyChoice.noun` for the word: "pips" or "money"; lounge
  texts write amounts as `{5000}`, `LoungeModeScreen.inCurrency`); the
  referee's messages stay currency-neutral. Use these, not
  stock Material buttons. **Dark mode:** `Toon.ink/fg/paper/card/muted/grey`
  are getters that follow `Toon.dark`, so never put them in `const`;
  `Toon.text` inherits its colour (ToonBox / ToonButton pick a readable
  one); on a bright fill use `Toon.on(color)`. Cards stay white
  (`cardFace`).
- **The design system** (menus use these; no stock Material controls):
  - `core/theme/motion.dart`: `Motion.fast/normal/slow` (120 / 200 /
    280 ms), curves `Motion.ease/spring/exit`. **Every menu animation's
    duration goes through `Motion.of(d)`**: it's zero under Settings >
    Reduce motion or the system's setting. `Appear` eases something in
    once (home's tiles, first show only); `Swap` cross-fades a tab's
    contents (key each child; **the child's builders must use locals
    captured outside, not live state**: the old child rebuilds while it
    fades out). Nothing on a menu animates forever.
  - `core/theme/haptics.dart`: `Haptics.tick()` (a pick), `.tap()`,
    `.confirm()` (bought, done), `.thud()`. Phones only; follows
    Settings > Vibration. Never call `HapticFeedback` directly.
  - `core/theme/controls.dart` (exported by toon.dart): `PageHeader`
    (back, title, one line, trailing), `ToonSwitch`, `ToonSlider`,
    `ToonSegmented` (2-6 short choices, the pick glides), `ToonChoice`
    (wrapping tabs), `SettingsGroup` + `SettingsRow` (icon, label, one
    short note, control; `.toggle` / `.link`), `Fold`, `ToonField`
    (clear button, keyboard action), `ToonMeter`, `ToonSpinner`,
    `Pending` (a button's label while its call is on its way),
    `EmptyState`, `CountDot`, `Tappable` (focus ring, Enter / Space).
  - Menus: always `core/theme/context_menu.dart` (`MoreButton` for a ⋮,
    `showMenuBy` for a drop-down, `ContextMenuRegion` for a right click;
    lines are `ContextItem`s), never `MenuAnchor`, `PopupMenuButton` or
    `showMenu`: those are placed again on every frame they grow, so they
    jump near an edge. What comes and goes under something: `Fold` (what
    was in it stays, fading, while it shuts), not a bare `AnimatedSize`.
  - Questions: `showToonDialog` (takes what `showDialog` takes) with a
    `ToonDialog` or `askToon`; sheets: `showToonSheet`; notices:
    `toonSnack` (`duration:` for a quick one over the buttons it is about). `Toon.theme()` also dresses stock dialogs, text
    buttons, menus, snack bars and spinners, so old code matches.
  - Scale: `Toon.title/heading/label/body/note`, `Toon.gap4..gap24`,
    `Toon.lit` (on), `Toon.picked` (the selected one), `Toon.white`.
    A new colour gets a name in `Toon`, not a `Color(0x…)` on a screen.
  - Device-only menu memory lives in `Account` under `'ui'`: `haptics`,
    `reduceMotion`, `pinned` (home tiles held to the front),
    `autoSkip`, `lastTab(screen)`.
- **Voice** (every word a player reads; keep new text to it):
  - Confident, dry, a little sly: the wit of someone clever who doesn't
    need you to notice. Say the feeling or the tension of the thing, not
    its parts list. Concrete nouns, strong verbs, understatement. Never
    explain the joke; after the line you still know what you'd be doing.
  - Do: "A bid is a promise." (Spades) · "Greed pays. Until a seven."
    (Bank!) · "Deals. Never peeks." (card dealer) · "So nobody has to do
    the maths." (score counter) · "Free game: nothing to lose, nothing to win."
  - Don't: "Bid your tricks, spades trump" (a parts list) · "Asking the
    fish to go fish" (a pun) · "Epic dice fun for everyone!" (hype) ·
    "Simply tap to roll" · "You've got this!" (cheerleading). No emoji, no
    alliteration for its own sake, no exclamation mark as personality (a
    win earns one: "You won!").
  - Plain where plain is kind: errors, money, privacy, moderation and
    anything read under stress stay direct and calm. Trim them, don't
    decorate them. Rules, guides and "Play at home" stay literal.
  - A tagline that is a sentence ends with a full stop; a bare label
    ("Hold'em, every way") doesn't. Sentence case ("Join a party").
  - Lengths (360-wide phone, measured): a tile's line under the name fits
    about 21 characters at 13 px (132 px); a lounge card's tagline about 45
    over two lines; a blurb is one sentence, two at most. If the picture
    or the control already says it, cut the line.
  - Device, touch and money words are computed, never typed
    (`ScreenKind.here.noun`, `Desktop.words`, `Account.money`,
    `CurrencyChoice.noun`); "balance" needs no helper. Australian spelling.
- `lib/core/cards/` (+ `duel_engine/cards.dart`): `PlayingCard` / `Deck` and `CardView` (suits are drawn
  paths; Fredoka has no suit glyphs; under 44 px wide, one suit only). Shared by every card game.
  **Hands always show suits alternating colour** (spades first, then red /
  black taking turns where the cards allow; never black, red, red, black):
  sort your hand with `sortBySuit` / `sortByRank` (`suitOrder`) from
  `duel_engine/cards.dart`, in every game, new ones too.
- **Launch:** `core/startup/launch_curtain.dart` (`LaunchCurtain` over the
  app from `DuelApp(curtain: true)` in main; `Startup.track` the start-up
  work it waits for: going online, 0.9 s at most in the short cut, 3 s in
  the whole one; sounds load after it, `Startup.lifted`). The ghost (`GhostMark` in `core/theme/ghost_mark.dart`,
  same grid as `tool/icon/make_icons.py`) starts where the native launch
  screen shows the icon, jumps, a fan of cards opens behind him, his landing
  pops "Duel" up, then he takes off and pulls the curtain up over home
  (`Appear(wait: LaunchCurtain.covering)` tiles arrive under its hem).
  All of the motion is `core/startup/launch_sim.dart` (`LaunchSim`, pure
  Dart: bodies stepped 240 times a second, blended to the frame's time; no
  easing curves), so change the motion there and keep `test/launch_sim_test.dart`
  green (no teleports, bounces decay, staggered, same at any frame rate).
  The curtain only places pictures built once (a `Flow`): no fades, clips
  or blurs. Two cuts, `LaunchCut.full` (first launch of the day,
  `Account.firstOpenToday`) and `.short`; each stays up its own `length`
  at least and `maximum` at most while start-up finishes. Reduce motion:
  the finished picture, then a 300 ms cross-fade. Debug menu, "Intro":
  play either again. To look at it frame by frame:
  `FRAMES=<dir> flutter test test/launch_frames_test.dart` (`FRAMES_DARK=1`). Native launch screens are Duel's yellow
  (`android/.../res/values*/styles.xml`, `launch_colors.xml`,
  `drawable*/launch_background.xml`; `ios/Runner/Base.lproj/LaunchScreen.storyboard`).
- **Cash games**: engine `duel_engine/poker/cash.dart` (`CashStake`
  (blinds, 50–100 BB buy-ins, unlock = full buy-in, bot difficulty),
  `CashTableState` (six `CashSeat`s, JSON; `simulate` plays bots on in
  quick sums while no person sits), `CashGame` (a `SitAndGo` with fixed
  blinds, empty seats, `nextButton`)). The Kitchen Table plays house
  rules: `CashStake.toPlay` 5 → `PokerHand(toPlay:)` posts no blinds,
  everyone dealt in free, 5 to stay before the flop (or raise), else
  fold; a lone stayer takes it back (`stakeRates` in `cash_screen.dart`
  for its words, `cashGuide(toPlay:)`). Rule changes the old app can't
  replay: `cashRules` (engine) sent as `rules` on sit / move / tick, the
  referee's `_rulesCheck` answers 426 below `CashStake.rulesSince`
  (`showUpdateNeeded` in `version_notice.dart`). Referee `server/lib/src/
  cash_tables.dart` (part of referee.dart, `CashTables` extension:
  `cash/{stake}` docs never expire, `cashSecrets/{stake}` seed,
  `cash/{stake}/hands/{uid}`; lobby / sit / move / tick / leave / topup /
  sitout (`CashSeat.outSince`: dealt out, folded on their turn, stood up
  after `cashAway`, 5 min) / say (an index into `cashChatLines`, kept in the
  doc's `said` without a version bump);
  real hands while a person sits, `_cashStep` / `_cashCatchUp` stand up
  people who've gone; **check-ins** (`server/lib/src/presence.dart`:
  phones at a cash or blackjack table tick with `here` every 5 s, sit with
  `checksIn`; moves count too; `here/{table}` docs, saved every 9 s at most): a phone quiet 20 s
  has its turn played at once and is sat out (`CashSeat.away`, back on
  its next check-in; blackjack: `away`, stands for them, back on a
  check-in), stood up after 5 min (`goneForGood`) whenever the table is
  next touched (lobby, anyone's tick or move, the sweep: `_cashDropGone`,
  `_bjDropQuiet`); their own first call after that (`_sawAt` false, a
  tick's `tooLate`) finds them gone, never re-seated; the table's `idle`
  {uid: {at, chips}} says so (cleared on sitting), and the app shows
  `showLeftTable` (`core/table/left_table.dart`) instead of reopening the
  table on launch (`openSharedTable`), or closes an open one (screens'
  `_leftIdle`); apps
  that never check in keep the 30 s clocks; check-ins between hands send
  `deal: false` (only the phone that has shown the hand deals); `sit` takes the open `seat` the player picked in
  the lobby's `chooseSeat`, a full table bumps a random bot). App: `CashService` (`core/online/cash_service.dart`),
  `CashLobbyScreen` (tries the shared tables, quietly falls back to
  `LocalCashTables`, `CashWhere` Online / Local marker), `CashScreen`
  (local: `CashController`, chips via `Account.cashIn` / `cashChips` /
  `cashOut`, cashed out on next launch if the app closed; online:
  `OnlineCashController`, replays the referee's hands like the online
  Sit & Go; bots talk via `_talkStyle` / `_talkRandom` (seeded, same on
  every phone); `canChat` / `say` (tap your face: `showChatSheet`),
  `preActions` (ActionBar's ticked moves), `sittingOut` /
  `setSittingOut`). Named characters' faces: `core/avatars/characters.dart`
  (`CharacterFaces.byName`: rivals and bosses).
- **Poker Lounge** (`lib/games/poker/lounge/`): home's first tile opens
  (on Bots; with a party, the Sit & Go preview)
  `LoungeScreen` (its own evening colours, `Lounge`; the bar with bots only,
  and home by itself once you're in a party: `WithoutParty`; the
  modes in `LoungeMode`: Sit & Go = the `holdem` game's preview, Cash
  Games = `CashLobbyScreen`, Tournament / Boss Tables = `LoungeModeScreen`
  with a `play` list (`lounge/lounge_play.dart`: `TournamentScreen`,
  `BossTablesScreen`, `openLoungeGame`, `ContinueLoungeGame`,
  `TrophyShelf`); record, trophies, rivals, achievements, tips).
  **Tournament and Boss Tables** (bots only): `ui/lounge_games.dart`
  (`Boss.ladder`: rival + `Quirk` + stake / multiple, quirk strength and
  memory weight rising up the ladder; `TournamentTier`; `memoryLine`),
  played on `PokerScreen.lounge(LoungeGame)`. Bosses: a `PokerController`
  with `boss` (`Boss.seat` 2, across; `Boss.company` quiet styles that
  `defer`; saves from when it was seat 1 are turned by `_moveBoss`). **The Final Table** (`ui/final_table.dart`,
  `LoungeGame.finale`, `PokerController.finale`): all five bosses, hidden
  everywhere (row, trophy, `Achievement.secret`) until
  `FinalTable.open(bossesBeaten)`; a one-time tip (`FinalTable.tip`);
  sharper `FinalTable.bot`s, the truce (`FinalTable.truced`, while three
  bosses are left), scripted talk (`_script`, `_finaleTalk`), `Felt.finale`;
  record in `Account.rivalRecord(FinalTable.record)`. Tournaments: engine `duel_engine/poker/
  tournament.dart` (`Tournament`: 12 / 18 / 27 `Entrant`s, tables of
  six on one clock: `advance(time)` plays every table hand by hand
  (`LiveHand` timelines, bots' moves timed for the screen), blinds by
  time (`levelMs`), tables break / even out between their hands, events
  for the ticker; `act` for a person; `toJson(secret:)`) and
  `TournamentController` (part of `poker_controller.dart`: your table,
  turned round; `TourneyFeed` / `TourneyView` shared with the board).
  `ui/tourney_live.dart`: LIVE board (`openTourneyBoard`: every table, chip
  counts, prizes, news), `WatchTableScreen` (a `LiveTableController`,
  `ui/live_table.dart`, replaying a table from the feed; hole cam once
  you're out, the camera drawn by `CamIcon`, not a font glyph),
  `TourneyTicker`, `SeatDraw`, `FinalTableBanner`. On its side (party,
  watching, offline) the side panel's spare room is `TourneyNews` (the
  news desk: newest first, each line fading over 4 min; a one-line
  ticker when short, nothing under 40 px; `GameLayout.panelExtra`) and the
  clock is two lines (`clockLine(side: true)`). `LiveTableController`
  (party and watching) jumps to the live hand when it opens or comes
  back (`_instant`: no deal / collect animations), takes stacks from the
  hand's `after`, shows you out at once (`outPlace`), sends Next hand
  (`nudge` `{k: next}`) and has table talk for knockouts, blinds up, the
  bubble and the final table (`Talk.knockOut` …, every style). Top seat
  badges go beside the face when the top edge would clip them
  (`_BotSeat.badgeBeside`). In a party: `ui/tourney_party.dart` (see
  `docs/dev/online.md`; `outOf` = where you went out). Saved after every hand
  (`afterHand` → `Account.saveLoungeGame`, `PokerController.snapshot` /
  `saved`); prizes via `StakeTicket.settlePrize`; `Account.bossesBeaten`,
  `tourneyRecord`, `freerollPlayed`. **Memory**: `PokerBot.memory`
  (`ReadMemory` in `reads.dart`, kept per name in `Account.memoryOf` /
  `remember`) is mixed into the table's read of you at `memoryWeight`
  (rivals by difficulty, bosses by rung). The `holdem` `GameInfo` ("Poker Sit & Go") stays
  in `games` (party lookups, online) but isn't on home's grid. Tests open
  games with `openFromHome` (`test/screens.dart`).
- `lib/games/catalog.dart`: the game picker's list (`GameInfo`: player
  range, tile art (`tile_art.dart`: one painted character per game, 72 x 64,
  scaled to the tile; the family's rules and drawing kit are `art_kit.dart`, its
  contact sheets `test/icon_sheets/sheets.dart`), sample `board` (`previews.dart`), `rules`, `minutes`
  per player count, `open`; null `open` = "Soon"; `blocked(setup)` says
  why Play! is off; `partyGameOn` / `playingBadge`: the party's game
  keeps its tile lit, home's `PartyGameCard` names it). Adding a game: its folder in `lib/games/` plus one
  entry here.
- `lib/features/preview/`: every game tile opens `GamePreviewScreen`
  (rules, time, sample board, Play! / Nevermind). Only Play! counts; in a
  party it will be the vote / pick, browsing never is.
- **A poker game left mid-way**: `snapshot()` is the table, `notes()` /
  `takeNotes()` what it has seen (reads by name, history, decisions, story,
  the boss's last lines), kept apart in `Account.tableNotes` (this device
  only, last four tables; the save carries its `id`). Saved by `afterHand`,
  which also runs in `start()` before the first hand. `Account.loungeGame(
  kind)` holds one `bosses` and one `tournament`. Where people come and go,
  `_sitReads(seat, name)` hands each their own read.
- **Bots showing off**: `duel_engine/poker/show_off.dart` (`showOffChance` by
  style, cards, pot). Offline `_showOff`; online the referee decides and
  sends it as `showed`, like a person's.
- **Five-card draw**: `PokerVariant.draw` through the same engine
  (`PokerHand.drawing`, `Move.swap(mask)`, streets preflop → swap → river),
  bots in `draw_bot.dart`, `PokerController.isDraw / yourSwap / yourOrder`,
  your seat `_YourFive`, deck `_DrawDeck`. Picked with a `GameChoice` whose
  `pages` change the preview's words and picture, and what it `sends` online.
- poker engine (`packages/duel_engine/lib/poker/`): `hand_eval.dart`
  (best five of seven, descriptions), `poker_hand.dart` (one no-limit hand:
  blinds, betting rules incl. incomplete all-in raises, side pots, odd
  chips), `sit_and_go.dart` (button, blind levels per table size, places),
  `bot.dart` (13 `BotStyle`s, incl. Nit, Gambler, Copycat (copies seat 0),
  Wildcard (gear every 6 hands); ranges per opponent, position, c-bets /
  barrels / check-raises / traps, `Sizing`, timing `Tell`s via
  `think()` → `Decision.tempo`, tilt, ICM; `classify`, `outs`,
  `preflopRank`), `reads.dart` (`TableReads`: per-player stats from every
  action (call `observe` before `apply`), tilt, sizing tells, the last 20
  hands; bots read it, the app shows it; sizing and limps feed the tips;
  `endHand(mucked:)` skips mucked hands, `reveal` adds a shown one;
  `PokerHand.muckable` / `showable` / `ranOut`),
  `coach.dart` (`coachTips` and the good ranges, `goodHands` etc., shared
  with `PokerNotes.measures`).
  `dart run tool/poker/simulate.dart [n] [easy|normal|hard]` plays bot-only
  Sit & Gos for tuning.
- `lib/games/poker/ui/`: `PokerController` (paces the table: deals, bots
  think 2–10 s from their tempo (`hurry()` = Skip); `styles` hidden and
  random per bot; `reads`; `lineup`), collect, payout; `pace` 0.05 in tests;
  `talk` (bots' lines, `table_talk.dart`), `odds` when all in
  (`duel_engine/poker/odds.dart`), `bigWin`), `chips.dart` (`ChipPile`:
  3D chips by value; `ChipMeld`: chips flying one by one into a pile,
  painted, exactly the still pile at the end), `table_view.dart` (seats
  around the felt, clockwise from you at the bottom; chips fly to the pot
  and winners), `action_bar.dart`, `hand_chart.dart` (the hands cheat sheet, opened from your hand's
  name; `handRanks`), `shuffle_deck.dart` (your deal: the controller's
  `TablePhase.shuffle` waits for a shuffle and Deal; tests use
  `shuffleAndDeal`), `table_stats.dart` (`TableInfo` strip (tournament: overall
  place + prize line; Avg only at cash tables), read cards
  (tap a seat; `readNotes` / `playerType` judged by table size, `readHands`;
  badges for bounty / rival / boss), hand history, `oddsLine` (`Account.pokerOdds`),
  `GameSummary` with `pickQuotes`). Showdown results wait for Next hand
  (`waitingForYou` / `nextHand()`; Show / Muck: `canShowCards`,
  `showCards()` / `muckCards()`); `resultTimeout` (online: 10 s) moves
  on by itself with a countdown. Bot games only: `rivals.dart` (`Rival`:
  recurring named bots in seat 1, the table's level, records in
  `Account.rivalRecord`), `bountySeat` / `bountyBy` (screen pays half the
  stake via `Account.bonus`), `found` achievements
  (`core/account/achievements.dart`, `Account.earn`, toast in the screen,
  list in the profile), `decisions` / `events` → `story` and `handOfGame`
  (`duel_engine/poker/story.dart`, `equityVsRandom` in `odds.dart`), shown
  in `GameSummary`.
- `lib/games/crazy_eights/`: `engine/crazy_eights.dart` (rules + an event
  list the commentary and animations read), `engine/eights_bot.dart`;
  `ui/eights_controller.dart` (pacing, `commentary()`), `ui/eights_screen.dart`
  (table, hand, piles, flights, suit burst, `eightsGuide`).
- `lib/games/go_fish/`: `engine/go_fish.dart` (rules + events),
  `engine/fish_bot.dart` (memory of asks by difficulty);
  `ui/fish_controller.dart` (pacing, speech bubbles, flights, commentary),
  `ui/fish_screen.dart` (`fishGuide`).
- `lib/games/four_in_a_row/`: `engine/four_in_a_row.dart` (board +
  `RowBot`: negamax with alpha-beta, depth 2 / 4 / 7), `ui/row_controller.dart`
  (bot thinks in an isolate), `ui/row_screen.dart` (drop animation, no
  hints about threats or wins on purpose, `rowGuide`).
- `lib/games/spades/`: `engine/spades.dart` (two-handed or partners,
  bids incl. Nil, tricks, scoring with bags, events), `engine/spades_bot.dart`
  (`estimate` / `suggest` calibrated by `tool/spades/simulate.dart`);
  `ui/spades_controller.dart` (pacing, trick pause + sweep, commentary),
  `ui/spades_screen.dart` (`spadesGuide`). `GameInfo.choice` (play to
  150/250/500), `playerCounts` {2, 4}, `opponentsFor` (team stakes).
- `lib/games/hearts/` (3 or 4 players): engine `hearts/hearts.dart`
  (phase `pass` starts every hand, one `swap` moves everyone's three at
  once, empty on a hold hand; 26 points, the moon; lowest wins, ties
  share), `hearts_bot.dart` (`tool/balance/hearts.dart`). Built on
  Spades' table (`SlidingCard` is shared); extra stages `passing` and
  `swapping` (your new cards stay up a moment). Four cards of a trick
  sit side by side where a phone on its side has no room for a cross.
- `lib/games/blitz/`: a house game (castles of cards). `engine/blitz.dart`
  (moves: `Strike`, `Scout`, `Fortify`, `Pair`, `BlitzAttack`, `PassTurn`;
  `moves(p)` lists what's legal; events; wars; `decksFor(players)`),
  `engine/blitz_bot.dart` (scores moves; `tool/blitz/simulate.dart`),
  `ui/blitz_controller.dart` (pick up a card, `moveAt` lights its targets),
  `ui/blitz_screen.dart` (a strip per player: face + castle; two columns on
  its side with 4+ players; your hand + Pair / BLITZ in the controls,
  `blitzGuide`, `blitzWarsInfo`, `WarScene`: a war's clash over the felt
  while the controller is `fighting`). `GameChoice` Wars (on / off, `info` (i),
  `showValues: false`), `GameInfo.note` (decks chip).
- `lib/games/goofspiel/` (shown as Goofspiel, id `gops`): engine
  `goofspiel/goofspiel.dart` (`Goofspiel`: 2–3 players, `gopsValue` Ace
  = 1, ties carry the pot, `GopsRound` history) + `gops_bot.dart`;
  `ui/gops_controller.dart` (bots bid in their own time, reveal pause,
  talk), `ui/gops_screen.dart` (`goofspielGuide`; leaderboard in the
  commentary strip; nothing shows what anyone has left).
- `lib/games/blackjack/` (shown as Blackjack Tables): engine
  `blackjack/blackjack.dart` (`BjRules` house rules: decks, H17, 6:5,
  surrender, insurance, DAS; `Shoe(decks:)` + cut card + Hi-Lo count,
  `BjRound(rules:)` (deal, `insuring` → `insure(seats)`, peek, hit / stand
  / double / split / surrender, dealer, settle, events), `bjTotal`) +
  `bj_bot.dart` (`basicStrategy`, `BjStyle`s, Hard bots count, `insure`).
  No stake: `GameInfo.staked: false`; bets go straight off the balance
  (`Account.wager` / `payout`, stats 'blackjack'; `bjRules`, `bjRound`
  record). `ui/bj_lobby.dart` (`BjLobby`: the Poker Lounge's skeleton in
  `Casino` colours: `LoungePage` / `LoungeHeader` / `LoungeHeading` /
  `LoungeNumber` / `LoungeAchievement` / `LoungeTip` from
  `games/poker/lounge/lounge_kit.dart` with a `LoungeSkin`; party bar,
  table cards (casino chip, who's sitting from `LocalBjTables`), house
  rules sheet `showHouseRules`, the home table card, a corner (tip, how
  to play, leaderboard, at home); right: record, trophies, achievements).
  **Home table** (`HomeSetup` in engine `bj_tables.dart`: stack 500 /
  1,000 / 5,000, limits that fit it, house rules; `BjTable.stack` set =
  play chips, `playChips`): kitchen-table look (`Kitchen` palette, the
  `_kitchen` cloth: baize, oak rail, stitched hem, chalk band, mug
  ring; Pops deals), set up in `showHomeSetup`. Local: `HomeBjController`
  (part `ui/bj_home.dart`: chips in the controller, `_take` / `_paid`
  hooks, `topUp` back to the stack between hands; saves `home` + `chips`
  for resume). Online: the party's `home-<partyId>` table (no bots;
  whoever sits at an empty one sets it up; chips in the doc's `stacks`,
  `/v1/bj/<id>/refill`); neither touches pips or the 'blackjack' stats.
  Leaving mid-hand (local too): the dealer stands for you and the round
  is paid (`_finishForYou`). `ui/bj_tables.dart`
  (`bjTables` limits + bot `difficulty`, open at the max bet, first on
  credit; `BjSitter`, `LocalBjTables`),
  Online (like cash tables): engine `blackjack/bj_tables.dart`
  (`BjTable` limits, bot difficulty and `onlineRules` per table (all pay
  3:2); shoes cut at 80–88%; `second_chance.dart`: after 4 losses in a row,
  half the time a deal that would lose by the book is burnt (local; online
  when you're the only person, `bjSecrets` `lost` per uid);
  `bjSeatCount`), referee `server/lib/src/bj_tables.dart` (`BjTables`
  extension: casino `bj/{table}` docs never expire (home ones do, via
  `_put`), `bjSecrets/{table}` shoe
  seed + pos; lobby / sit / bet / insure / move / tick / leave; bets off
  the wallet at the deal, the rest at settle; bots play there; cards
  public but the hole card until it turns), app `core/online/
  bj_service.dart` (`BjService`) and `OnlineBjController` (part
  `ui/bj_online.dart`: rebuilds the round from the doc's cards (a stand-in
  hole card while down) and plays it back through `BjController`'s hooks
  `_decide` / `_insuranceOffered` / `_paid` (stats only:
  `Account.payoutStats`) / `_afterRound` / `leaveTable`; `youSeat` is your
  seat, the screen turns the table so you're in the middle).
  `BjScreen.online`. **Showdown** (the party game, id `blackjack`):
  engine `blackjack/showdown.dart` (`Showdown`: same chips for all, set
  rounds, most chips wins; `showdownTable` limits, no insurance), referee
  `server/lib/src/bj_showdown.dart` (`BjShowdown`: `log` of rounds
  {bets, moves}, `wants` hidden until all bet; bets `unversioned` /
  `aside`), app `ShowdownController` (part `ui/bj_showdown.dart`: plays
  each round back from its public cards, `BjScreen.party`; side by side
  against the dealer, so no player-vs-player wording; `stillToBet` /
  `waitLine` say who's being waited on, seats show "Betting…"; the end is
  a recap by chips with `ShowdownNotes` style lines (bet traits via
  `BjSession.betMade`); only the host has Rematch (`startsRematch`;
  `link.hostStarts`: it starts the next game for the whole party at once),
  guests get `GameOverCard(showAgain: false)` and "Waiting for Luca…",
  or "Ask for a rematch" if the host left; `showdownGuide`). It looks
  like the home table (`homeLook`: the `_kitchen` cloth, Pops "Deals
  tonight", "Home table · Round x of y" in the top bar); in Friend
  mode the tile opens the preview (stake, Rounds choice). New games for
  old apps: `PartyPresence.gameSince` (x.y.z) refuses with "update".
  The floor and Cash Games have an Online / Local
  `WhereSwitch` (`core/online/where_switch.dart`); the tile opens the
  floor directly (`GameInfo.direct`).
  `ui/bj_controller.dart` (five fixed seats, you in the middle; bots
  join and leave between rounds; shuffles between rounds when the cut
  card's out (`shuffles`); plays the round's events back one at a time), `ui/bj_talk.dart`,
  `ui/bj_screen.dart` (`BjLobby`, `BjScreen`, `blackjackGuide`).
- `lib/games/bank/`: engine `bank/bank.dart` (`BankGame`: rounds, safe
  rolls, doubles double, 7 busts, `bankFor`, roller skips the banked) +
  `bank_bot.dart` (`BankStyle`s); `dice.dart` (`Die`: a cube drawn in 3D,
  `CubePainter` + `Turn` rotations, `faceUp`), `ui/bank_bits.dart`
  (`RollingDice` tumbling in 3D, `SwipeToRoll` (swipe up / tap; no Roll
  button), `BankTotal`, `rollReaction`, `RollPop`, `Flash`,
  `safetyChip`), `ui/bank_controller.dart` + `ui/bank_screen.dart`
  (`bankGuide`; rounds = the preview's choice), `ui/bank_companion.dart`
  (`BankCompanionSetup` / `BankCompanion`: playing in person, dice on the
  screen or scores only, undo by replaying steps; the game is a
  `BankTable` (`duel_engine/bank/bank_table.dart`: names, uids, steps,
  ops with rights) run by `ui/bank_table_controller.dart`
  (`BankTableController`: local, or the party's in `tools/{party}`'s
  `bank`, moves at once and queued like the chip bank); in a party each
  player banks their own entry from their own screen, the host any; live
  leaderboard; "That's me"). `GameInfo.companion` (a helper id) makes
  Play at home ask: helper or rules.
- **Tabletop** (`lib/features/tabletop/`, the button beside the Store;
  helpers and party sessions in detail: `docs/dev/helpers.md`):
  `TabletopScreen` (tiles from the registry in `helpers.dart`, every one
  opened by `openHelper` inside a `HelperFrame` (`helper_session.dart`);
  `HelperBanner` on home, the party screen and Friends; `HelperWatcher`
  round home) (Tools: Score counter, then the tools in
  `tools/` (`TurnPicker`, `TeamPicker`, `DiceTray`, `FlipSpin` (`Coin3D`:
  layered faces + edge slices with perspective; `CoinToss`; `SpinWheel`),
  `CardDealer` (a real deck's stand-in: engine `duel_engine/deck_table/`
  `deck_table.dart` (`DeckTable`: deck, pile, muck ("Away"), board,
  hands, shown groups, tricks; `apply(op, by:, host:)` with rights, a
  snapshot undo (12 deep) and op ids; `public()` / `handDoc()`;
  `DeckView` for phones) + `deck_games.dart` (`DeckSpec`: 1–2 decks,
  jokers, short decks from 6/7/9; `DeckGame` presets: Hold'em (steps:
  flop/turn/river with burns), five-card draw, Rummy, Go Fish, Crazy
  Eights, Hearts (pass 3, held until everyone's passed), Spades, Euchre
  (24 cards), Blackjack (the house, one card down), War, your own deal;
  each with counts by players, its moves, front-row picks and a tip).
  App in `tools/card_dealer.dart` (`ToolPage`; felt + seats + guide
  strip + hand + moves; portrait stacked, sideways/desktop the hand
  panel beside the felt) and `tools/cards/`: `dealer_controller.dart`
  (`DealerController.local` saved in `Account.toolState('cards')`, or
  `.shared` on the referee), `deck_setup.dart` (who's playing, game
  tiles, deck options, "Shuffle and deal"), `deck_moves.dart` (move
  list, `frontMoves`, `deckHint` "what now", `dealerGuide`),
  `card_bits.dart` (`TableCardView` incl. jokers, `FannedHand`,
  `RiffleDeck` via poker's `riffleCard`, `CardRow`). One phone: hands
  covered, hold to peek or Open, Next (bottom right) hides and passes on;
  party: referee `deck/{party}` + `deck/{party}/hands/{uid}`,
  `server/lib/src/decks.dart`, `POST /v1/deck/<party>`, see online.md.
  Tests: `test/tabletop/deck_table_test.dart`, `card_dealer_test.dart`),
  `ChipBank` (engine
  `duel_engine/chip_table/chip_table.dart`: seats, bets, pot, split, undo;
  `tools/chip_table_view.dart`: seat panels round the felt, chip piles via
  poker's `paintChip`; `ChipsController` local or party: referee
  `chips/{party}`, `server/lib/src/chips.dart`, `POST /v1/chips/<party>`;
  `settleUp`; `chipsPanel`: everyone's screen or one in the middle)),
  Bank!'s helper; in a party (`PartyButton` on every helper) only the
  host opens a helper (one per party) and every member's app follows;
  dice, coin, spinner and teams: the host drives, the others watch
  (`SharedTool`, referee `tools/{party}`, see online.md); `ToolPage` adds
  the music button for game-like helpers; tools keep
  state in `Account.toolState`; any `GameInfo.tabletop`
  game is kept off home's grid (none now); Play at home: every guide). Score counter (`scorer/`): engine
  `duel_engine/scoreboard/scoreboard.dart` (`ScoreBoard`: players, a log
  of changes, settings; `apply(op, by:, host:)` checks rights: add
  yourself once; players their own with `selfScores` (the party board's
  default; off = host only), anyone's with `anyoneScores`; `seat` gives
  everyone in the party an entry, `adopt` claims a typed one, `roll` and
  `timer` are shared), `presets.dart` (`ScorePreset`s, `QuickScore`s,
  `spadesRound`), `ScorerController` (local: saved in
  `Account.scoreBoards`; shared: referee `boards/{party}` via
  `POST /v1/boards/<party>`, `server/lib/src/boards.dart`),
  `scorer_screen.dart` (`ScorerEntry`: the party's board or `ScorerHome`;
  `ScorerSetup`, `ScorerScreen`: tiles or rounds table, settings and Add
  a player on the main screen, ⋮ for dice / timer / history / sort, "Add
  me" picks a typed entry or adds you, others' rolls pop up over the
  board), `scorer_tools.dart` (keypad, dice and timer (shared on the
  party's board: `rollText`, `TimerChip`), history, round entry, Spades
  calculator).
- `lib/games/liars/` (Liar's Dice): engine `liars/liars.dart`
  (`LiarsGame`, `LiarsRules`: dice, wild ones, spot on; odds helpers) +
  `liars_bot.dart` (`LiarsBot`: believes bids by reads (`LiarsReads`),
  calls by comparing risks, bluffs by style, tempo tells); referee
  `LiarsOnline` in `party_games.dart` (cups rolled from the secret seed,
  your cup in `hands`, finished rounds' `cups` public);
  `ui/liars_controller.dart` (bots here or the link; a phone behind uses
  the public cups) and `ui/liars_screen.dart` (`Tavern` colours, cups,
  plaque, reveal count, `FlatDie`).
- `lib/games/farkle/`: engine `farkle/farkle.dart` (`farkleScore`,
  `farkleBestKeep`, `FarkleGame`: keep, hot dice, last round) +
  `farkle_bot.dart`; `ui/farkle_controller.dart`, `ui/farkle_screen.dart`
  (`Tray` colours); dice thrown by `games/bank/thrown_dice.dart`
  (`ThrownDice`: any number, tappable).
- `lib/games/sunk/` (Sunk, our own push-your-luck game; rules v2 since
  1.10.0, `sunkRules`): engine `sunk/sunk.dart` (`SunkGame`: the sea
  (1×1 … 8×8 treasures, 3 Spare Air, 3 Captain Boo), one face-up drift
  card, dive = keep the new card or the drift (`offer` / `pick`), twins
  sink, six different = +15 haul, fixed rounds (`sunkRoundChoices`),
  `left` = the public sea tracker, `views` snapshots for playback;
  `begin()` flips the first drift; `source` lets a phone replay from the
  referee's drawn cards) + `sunk_bot.dart` (`SunkBot`: Hard counts twins
  left and what it leaves the next diver; `SunkChoice` dive / surface /
  pick; balance numbers in `tool/sunk/simulate.dart` and
  `test/sunk/sunk_test.dart`); referee `SunkOnline` in `party_games.dart`
  (public `taken` incl. the first drift, `rules`; an older state ends as
  a draw); `ui/sunk_controller.dart` (bots here or the link; saves
  without `rules: 2` start fresh; `GhostMood`; the first-game `intro`),
  `ui/sunk_art.dart` (`Deep` colours, `SeaPainter`, `BubblesPainter`,
  `CaptainBoo`, `SunkCardView`, `TreasureToken`, `SeaPile`),
  `ui/sunk_screen.dart` (`sunkGuide`, `SunkIntro`: tip `sunk.intro`, the
  sea tracker strip).
- `lib/games/mahjong/` (American Mahjong; online: `online.md`,
  "Mahjong online"). Always four at the table. Engine, all in
  `packages/duel_engine/lib/mahjong/`:
  - `tiles.dart`: 152 tiles. A tile is 0–42 (dots, bams, craks, winds
    E S W N, dragons Red Green Soap, eight flowers 34–41, joker 42); its
    *kind* (`kindOf`, 0–35) is what the card counts (all flowers are one
    kind). `parseTiles('12f 555d 0j')`, `sortTiles`, `tileName`.
  - `card.dart`: **Duel's own card** (`duelCard`, 50 lines in the ten
    sections of `CardSection`; never copy a League card) and its
    **pattern language**: groups split by spaces (`FF 2222a 4444b 6666c`);
    `1`–`9`, `0` Soap, `x y z u v w` = n … n+5 for any n that fits, `F`,
    `N E W S`, `D`; the letter ending a group is its colour (`a b c` =
    three different suits; on `D` the dragon of that suit; `D…?` any
    dragon). `CardLine(id, pattern, value, {concealed, only, note})`
    expands into every `CardInstance` (plain counts per kind). **The
    matcher**: `instance.distance(counts, exposed)` = tiles still needed
    with jokers filling groups of 3+ (`mjNever` when what's exposed can't
    fit), `completes`, `card.winning`, `card.closest(line, …)`.
    `card.problems()` is the card's own lint; values are set from
    `tool/mahjong/simulate.dart` (how often each line wins).
  - `mahjong.dart`: `Mahjong` (seed + moves replay). Phases `passing`
    (the Charleston, `passNo` 0–5, blind on 2 and 5) → `voting` →
    `courtesy` → `courtesyPass` → `turn` / `claims` → `handOver` → `over`.
    `MahjongRules(hands, charleston: full / quick / none)`; a later hand
    may change it (`nextHand(charleston:)`). Calls only for pung, kong,
    quint or sextet of an exposed line, or Mahjong (`claimOptions`,
    `winningClaim`: Mahjong first, then next in turn); joker exchange
    (`exchangeOptions`); a call is only allowed while what's exposed
    still fits a line, so no hand goes dead.
    Paying is in `HandResult.payments`.
  - `mahjong_bot.dart`: `rankTargets` (lines by distance and what's still
    live), `keepValues`, `MahjongBot` (passes, votes, calls only for a
    viable exposed line, swaps jokers; Hard holds back what others
    want).
  UI, in `ui/`:
  - `mahjong_tiles.dart`: `MjTileView` / `paintTile` (pictures cached in
    `MjPictures`), and the card's little tiles: `MjLineView`, `paintMini`
    (ring = Dots, stick = Bams, diamond = Craks, so suits read without
    colour; `MiniLook` have / joker / want).
  - `mahjong_controller.dart`: stages `opening` (`MjOpen` walls → dice →
    breaking → dealing, `speedUp`, `skipStart`) → `charleston` →
    `playing` / `calling` → `handOver` → `over`. Your rack keeps your own
    order (`RackTile` ids, `moveTile`, saved). **Options** (`MjOptions`,
    kept in `Account.toolState('mahjong')`): `MjStart` full / quick /
    skip, `MjHints` off / light / more. **Hints**: `pins` (≤ 3 lines),
    `pinViews` ("N away"), `marks` (rack tiles a pinned line wants),
    `nudge` and `suggestion` (More only), `_yourCalls` (a call is offered
    only when it fits a pinned line or leaves you no further from one).
  - `mahjong_card.dart`: the card browser (`MahjongCard`: "Closest" and a
    chip per section; `showMahjongCard`; embedded beside the table on a
    desktop), `MjPins` (by the rack), `MjOptionsPicker`, `mahjongGuide`
    (stages `card start charleston turn call jokers win`, with
    pictures), `MahjongIntro` (tip `mahjong.intro`).
  - `mahjong_screen.dart`: `_Geo` (felt, three seats along the top, the
    wall ring round the discard pool, your exposed groups on the rack's
    ledge, the rack in two rows of seven upright). Walls, pool and
    opponents' tiles are single `CustomPaint`s; only your rack is
    widgets (`_Rack`: drag to rearrange, drag or flick out to discard).
  - `mahjong_art.dart` (home tile, preview), `at_home.dart`,
    `mahjong_notes.dart`. Tile sounds: `Sfx.tile`
    (`tool/sounds/synth_tiles.py`).
- `lib/games/bs/` (BS, the bluffing game): engine `bs/bs.dart` (`BsGame`:
  claims Aces → Kings and round, answers secret until all are in (first
  caller round from the player counts), the Ghost: cards not dealt
  (`bsGhostSize`) plus fours of a kind (`booked`), whose rank is then a
  Ghost turn (`ghostTurn`: feed one card, no call); events; `settle` for a
  phone) + `bs_bot.dart` (`BsBot`: `lieOdds` from what it saw (`BsMemory`,
  by difficulty) and reads, `call`, bluffs with `_junk`, `tempo` tells;
  `tool/bs/simulate.dart`), `bs_talk.dart` (`bsClaimLine`: bots' words,
  protesting more when lying on Easy; online the referee sends the index),
  `bs_phone.dart` (`BsPhone`: a phone's table from the public log + your
  `dealt` / `played` / `got`); referee `BsOnline` in `party_games.dart`
  (plays show only their count, calls the cards; answers `unversioned` /
  `aside`, 15 s via `turnTime`); `ui/bs_controller.dart` (bots here or the
  link; answer window `answerTime`, auto Let it go; reveal: stamp, cards
  turn, verdict, pile flies; `awards`; first-time cards `intro` 'ghost'
  after the deal / 'feed' on the first Ghost turn, asked via `wantsIntro`:
  bot games wait for `closeIntro`, online carries on), `ui/bs_screen.dart`
  (`bsGuide`; pile, rank badge, next turns (side panel on its side),
  `_Ghost`, `_GhostIntro`; seen once per account: `Account.sawTip` /
  `tipShown('bs.ghost')`, for any one-time tip).
- `lib/core/help/home_guide.dart`: "Play at home" (preview button):
  `HomeGuide` (what you need, setup, gameplay, winning) per game in
  `lib/games/<game>/at_home.dart`, `GameInfo.atHome`. Written for someone
  who has never played cards; every game needs one. Its `helpers`
  (`HomeHelper`: cards, chips, dice, scores, first, teams, coin, bank)
  show as "Handy helpers" in the needs box (`home_helpers.dart`,
  `HandyHelpers`), each opening that table helper as it is (no per-game
  presets yet).
- `lib/core/help/game_guide.dart`: the mid-game "How to play" sheet
  (`GuideStage`s, `GuideButton` in every game's top bar, "You are here").
  Every game needs one; keep players told what's happening (commentary,
  bubbles, status lines).
- `lib/features/home/`: home (connection bar + game grid, About),
  `lib/features/party/`: party screen, `vote.dart` (`tallyVotes`,
  `tossCoin`) and `coin_toss.dart` (tie-break animation; takes the
  result), kept for when Vote / First come arrive (host picks for now).
- Tests: engine rules in `test/<game>/`; screens at Pixel 9 Pro and 360 dp
  with the real fonts (`test/flutter_test_config.dart`); `SHOTS=dir flutter
  test` saves PNGs of the screens (`test/screens.dart`) to check layouts
  without a phone.

## Mastery, ranks and the study (1.18)

- Every seat's face is a `PlayerTap` (`core/recap/player_card.dart`); pass
  `on: false` while a tap on it is a move, and wrap a plate that cards are
  dealt over in `OnceDealt`.
- A game's thirty tasks are its `GameNotes.mastery`, worded with `Tasks`.
  A game in a party counts by who was in it: people always, bots by their
  own level (`RecapPlayer.level`, `OnlineLink.levelOf`).
- After changing a bot or a task, measure again: `tool/balance/ratings.dart`
  (the rank table, `Ratings.scales`), `tool/poker/rank.dart`,
  `tool/balance/blackjack_rating.dart`, `tool/balance/mastery.dart` and
  `mastery_cards.dart` (games per task; `WALK=1` climbs all ten layers).
- Extra Hard in BS, Liar's Dice and Goofspiel studies you (`StudyNotes`,
  `Account.study`); a kept game carries its own copy. Measure with
  `tool/balance/study.dart`.
- After Hours: `Boss.lateLadder` (`lounge_games.dart`), habits are `Quirk`s
  in the engine's `poker/bot.dart`; measure with `tool/poker/after_hours.dart`
  (`duel` shows what a habit is worth).
- Poker cash moves the rank every 50 hands (`Notebook.cashHand`), Blackjack
  by what your decisions give away (`BjTally`, move values in the engine's
  `bj_value.dart`).
