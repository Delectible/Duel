# Online: how the code works

Plan and decisions: `docs/ONLINE.md`. Read this before touching `lib/core/online/`, `lib/features/party/`, `lib/features/friends/` or `server/`.

- App: `lib/core/online/`: `FirebaseConfig` (Android / iOS options and
  the referee's URL), `Online.start()` in `main.dart` (never blocks the
  app if Firebase fails; stays offline on Play's pre-launch robots:
  `duel/device` `testLab` in `MainActivity.kt`; then `PartyScope` is null and Friend mode says
  so). `party.dart`: `PartyService` (sign-in, create / join / leave /
  start, match calls; follows the live party + match docs, keeps the
  newest `version`; `Account.partyId` rejoins on launch) over an
  `OnlineBackend` (`firebase_backend.dart`; tests: `test/online/
  fake_server.dart` = the real referee + routes in memory, run on the
  test clock, never in `runAsync`).
- Friend mode: `features/party/party_screen.dart` (start; "Join a party"
  by code; members, crown on the host; "Who picks the games?"). Quick
  Invite (`quick_invite.dart`, on the party screen with or without a
  party): friends as faces, most invited first (`Account.invitedCount` /
  `invitedAt`, this phone only, never synced; then online, then seen), as
  many as fit, then Others (or Friends when all fit) opens
  `FriendsScreen`. The host's Play! in the preview calls
  `party.start`; home's `_MatchWatcher` opens `GameInfo.openOnline` on
  every phone (`pushGame`: a screen closed before it built doesn't stay
  `onScreen`; the preview closes only itself, `closePreview`, as the game
  can open before `start` answers). `blocked()` greys games without
  `openOnline` ("Online soon"); for guests only the preview's Play! says
  the host picks (`blocked(setup, tile: true)` on the grid). In Friend
  mode the Poker Lounge tile opens the Sit & Go preview. Online screens say
  `party.showing(this, gameId)` / `hidden(this)`; when the party moves on
  to another game the watcher closes a stale screen and opens the new one
  (`test/online/continuity_test.dart`).
- Pips (wallet): the referee keeps each balance in `wallets/{uid}`
  (`Referee.wallet`, `POST /v1/wallet {carry, id, delta}`; only the owner
  reads it). `PartyService` signs in at launch, carries the phone's
  balance over once, then reports bot games (`Account.walletReport` /
  `walletHeard`: `_base` = the server's, `_unsynced` = changes since, one
  report in flight resent by id) and follows the live wallet. Online
  stakes: `_newMatch` takes them (refuses if someone lacks the pips or
  never synced); `_save` pays the pot once the match is over (`payouts` in
  the result: winner takes all, partners split via `Result.winners`, bots'
  shares are the bank's, `ended` / draw = stakes back for those in).
  Online tickets come from `party.ticket(account, match)` (`paid`: stats
  only; the pips move on the server).
- Leaving and coming back (`features/party/lobby.dart`, all from the
  server's match: `left`, `standIns`, `paused`): one person left among
  bots → the game ends (`reason: ended`, stakes back for those in); a
  one-on-one with no bots → the other wins; 2+ still in → `paused` until
  the host (or the next person playing, made host) picks bot / end
  (`PausedCard`; any phone brings in the bot after 30 s). One live game
  per party; the host can end it (`endMatch`, seated or not). Home's
  `PartyGameCard` (`features/home/party_game_card.dart`) says which game
  the party is playing (`partyGameOn` in `catalog.dart`: the match if
  you're seated, else the party doc's `playing` note) with Back to it /
  Rejoin / Watch (joined after it started, or out of the tournament)
  and the host's End it; that game's tile stays lit with
  `GameInfo.playingBadge` (Playing now / You left / You're out / On now),
  the rest say "After the game" (`blocked`). The preview's button is Back
  to the game / Rejoin; `NowPlaying` on the party screen. The stake a
  leaver lost comes back on rejoin (`Account.leftGame` / `takeBack`). The
  watcher only opens a game for `party.inGame`. Every case, with a chart:
  "Leaving a party game" at the end.
- Watching a live game (joined the party after it started): the party's
  members may read the live match doc (`firestore.rules`: seated or in
  `parties/{party}.members`; hands, secrets and wallets stay owner-only)
  and the referee's `/get` answers them (`mine: null`); every write still
  needs a seat. `PartyService.watching` (playing, no seat) follows the
  match; `viewSeat` is the host's chair (else the first person's) and
  `move()` does nothing. `OnlineLink.watching`: the table turns round to
  `viewSeat`, nobody is "you", every seat's move comes from the log via
  `next()`, `send` is never called, no clock claims, no rematch;
  `caughtUp` when the log is played out. `OnlineGameFrame(watchable:)`
  wraps the game in `WatchingScope` (`core/online/watching.dart`; the top
  bar says Watching (`WatchingLine`), no stake; its back button is the way
  out) over a sandbox `Account` (`Account.sandbox()`: nothing recorded,
  no pips, no tickets) and, once
  it's over and caught up, `WatchOverCard` (who won, Back to party)
  instead of `GameOverCard`; the next game seats them like anyone.
  Controllers: `watching`, `isYou(p)`, inputs off, every hand face down
  (the host's too: a `NamePlate` with the count). Watchable: Four in a
  Row, Farkle, Bank!, Crazy Eights, Go Fish, Goofspiel, Sunk, Liar's
  Dice, Blitz, Hearts, Spades (partner picking says Watching; the scores move on
  by themselves); the tournament shows its board (`TourneyFeed.watcher`:
  cards down, no hole cam). The rest (`watchable: false`: BS, whose
  phone view needs your own hand doc, and Blackjack Showdown; Hold'em via
  `WatchGate`) show `WatchCard`, a live
  card: who's playing, seat by seat, and Back to party; the real screen
  opens once they're seated. Home's `PartyGameCard` ("X and Y are
  playing: watch it live. You're in the next one." + Watch), the party's
  `NowPlaying` and the preview offer Watch. Tests:
  `test/online/watch_test.dart` (each game watched to the end with no
  hidden card face up and no call but `/get`), `party_game_card_test`,
  `server/test/presence_test.dart`, `server/test/rules_emulator_test.dart`.
- Staying connected (`server/lib/src/party_presence.dart`, `PartyService`):
  `POST /v1/parties/<id>/check` = hello (launch, resume, name / face /
  version changes; writes only what changed; 404 = party over, forgotten);
  members not seen for 10 min are `away` (dimmed, left out of new games,
  the crown handed on); `start` refuses naming who must update; the party
  doc's `playing` = {match, game, names}. A turn missed by a phone seen
  lately gets an `away` stand-in (bot) instead of a forfeit, cleared by its
  next move / `rejoin`. Listeners: cache-only "missing" ignored, errors
  re-listen after 3 s and fetch (`/v1/matches/<id>/get`); the watchdog
  runs each second while a party game is on screen (`showing`; refetch
  when overdue or quiet, claim what's due, rejoin an away seat: "Waits
  and who moves them along" below; a finished game whose party has gone
  quiet asks the party, which follows its next game); moves resent on
  network drops (~90 s) while the version stands; a left seat can't move
  (your other device shows `LeftCard`: Rejoin); background calls are
  `quiet`; `party.trouble` shows `ReconnectingBar`. Tests:
  `test/online/robust_test.dart` (`FakeServer.cut` / `stalled` /
  `loseAnswers`).
- **Never stuck** (1.18.3, a deep dive with made-up evenings):
  - *One party at a time.* `joinParty` / `createParty` leave the party you
    were in (`_leaveLast`, on the referee). A join or create without an
    answer, and any "You're not in this party", ask the referee which party
    is yours (`PartyService.onUnsure` → `Social` says hello in 3 s, and its
    answer's `party` is followed). A party left without a line is left once
    there is one (`_forgetParty`).
  - *Every move has a number* (`once`): the match or table keeps each
    person's last eight (`sent`), so a move sent again is answered as the
    first, also after the next one has landed.
    `late`: the phone has seen the game move on, and only asks whether it
    landed. A move counts as long as the **game** is the one the phone saw
    (`same` = the first version with this game), whoever locked their phone
    or came back since.
  - *A hello that didn't get through* is said again after 3 s, 6 s… (`Social
    ._missed`): until then the referee may have you away.
  - *The lobby has a watchdog too* (`_lobbyWatchdog`: nothing heard for 20 s,
    then at most once a minute; off in widget tests, `watchesLobby`).
  - The pause clock is the service's (`pauseMsLeft`).
  - *Who counts* for a vote or a rematch: whoever is in the party and not
    `away` (`_outOfIt`, `vote`). If someone's leaving is what completes it,
    the first phone still here says its own again (`PartyService._nudge`):
    the referee only counts on a call. But nobody is dealt in, or staked,
    without their own yes: a game that needs the one who's away waits.
  - *The party counts its changes* (`v`, in `_put`): of an answer and live news
    the higher is the newer (`_before`). Without it (an older referee): live
    news that came meanwhile.
  - *Leaving a game always works*: `forfeit(of:)` with no line has you out at
    once (`_walkedOut`) and tells the referee when it can be; `of` is the game
    asked about, never the one that started while the question was up.
  - *A game screen whose match isn't the party's any more* shows `GameGone`
    (over, and the way back). Every new online screen needs it.
  - *`link.waiting` is set on your own turn too*: when your clock runs out the
    referee's move for you must be heard.
  - *One ticket a game* (`PartyService.ticket`): a table opened again doesn't
    count twice; only a real rejoin starts it anew. A loss is also kept by
    match id (`Account.leftGame`), so a restart or another device knows too.
    A match you had a table of that ends with no table showing it is counted
    by `PartyService._countUnseen`; one that ended while the app was closed is
    asked about once (`_countMissed`: a listener gives a phone its own old copy first). Device notes: `uncounted` (with the record's
    count when the table opened: more now = another device counted it, the
    profiles merge to the higher), `counted` (the last one and its net). `wentOut`: knocked out,
    then left (the match's `outFirst`).
  - *502 / 503 / 504 is no answer* (`NoAnswer`), not the referee's no.
  - *A call that mustn't count twice* (top-ups, score changes) goes through
    `PartyService.callOnce`; sitting down and getting up at a shared table
    through `sitDown` / `getUp` (said again until heard, and before the next
    sit).
  - *Helper documents* are followed with `PartyDoc`: the rules refuse one
    that isn't there or doesn't name you, which ends the listener.
  - Ages of things the referee wrote go by its clock (`FriendsService
    .serverNow`), never the phone's.
  - *Out of a game* (`OnlineGame.isOut`: no chips, dice or lives left) is not
    someone to wait for: leaving then never pauses or ends it.
  - *A new round is a new clock*, whoever moved last (`_commit`: `show` > 0).
  - *Pips two devices could both claim* go under a name both make up alike
    (`Account._claims`: `visit-<day>`, `daily-<day>-<n>`), each its own report.
  - Testers: `test/online/storm.dart` (whole evenings on bad connections:
    real `PartyService`s, several devices a player, older apps, the real
    referee, a made-up clock; `STORM=500`, `STORM_SEED=n` tells one evening),
    `server/test/tables_storm_test.dart` (the casino; `TABLES_STORM`),
    `server/test/free_storm_test.dart` (a few people doing anything at all;
    after each step, on a copy: can they get out, can the host go on?;
    `FREE_STORM`, `FREE_SEED`), `server/test/race_emulator_test.dart` (everyone at once on Firestore;
    `RACES`), `test/online/cut_test.dart` (one game of each, the line cut at every
    step; `CUT_STEP=3` takes 16 minutes). Real screens with real taps on the same
    clock: `test/online/rig.dart` (`screens_stuck_test.dart`,
    `tables_stuck_test.dart`). Small ones: `never_stuck_test.dart` and
    `own_fixes_test.dart` in both.
- **The line and its chip** (one way for every online screen):
  - `core/online/referee_http.dart` `RefereeHttp`: the HTTPS call itself
    (20 s a try; `FirebaseBackend.call` adds the sign-in). A call that
    fails **on the way** (dropped connection, a stale socket after a
    network change, Cloud Run's 502 / 503 / 504) is sent again at once,
    twice at most (200 ms, then 600 ms, each ±50 %), only within 5 s of
    the first try and only if `RefereeHttp.repeatable(path)`: asking
    (match get, lobbies, friends, devices, profile get), check-ins
    (hello, party check, table ticks), what the referee guards (moves
    carry their own number, the wallet report its id), joining a party,
    and timeout / rejoin / away. Everything else goes once. **A new route is not repeated until
    it's added to that list: add it only if twice does nothing twice.**
    A time-out isn't repeated. Tests: `test/online/referee_http_test.dart`
    (a fake `http.Client`).
  - `PartyService.backend` wraps the real backend (`_Heard`): any call
    from any screen or service that doesn't get through sets
    `party.trouble`; the next answer (a refusal is an answer) or live
    update clears it. Tables keep their own flag as well (`BjOnline`,
    `OnlineCash`).
  - `core/online/reconnecting.dart`: `Reconnecting(on:)` is the chip:
    nothing for the first 0.9 s (most trouble mends itself), then
    "Reconnecting…" with `ToonSpinner`, then "Back online" for 1.6 s. It
    takes no taps and is out of the tree while all is well (the old one
    kept a spinner turning unseen: a frame every 16 ms all game long).
    `ReconnectingBar` places it under a game's top bar; `LineStatus`
    puts it at the end of a menu's header row (party, friends), and asks
    the referee again every 6 s while it's up. A new online screen uses one
    of the two with `party.trouble`; never its own spinner or wording.
  - A press whose call is on its way shows on the button that sent it:
    `Pending(on:, child: label)` (`controls.dart`; party Start / Join /
    Leave, friends Add); the other buttons just wait (`party.busy`).
  - A call that never got through says `OnlineError.unreachable`
    everywhere (tables say "Couldn't reach the table. Try again.").
  - `LinkStats` counts calls, second tries, failures, answer times and
    open live documents for the debug report.
- One seat at a time (`core/session/seats.dart` `Seats` / `SeatHolder`,
  `features/party/party_call.dart`): a party game starting while you're at
  a table or a bot game rings `PartyCall` (Join gets up properly; Not now
  or 20 s = `POST /v1/matches/<id>/away`, a bot keeps your seat);
  `takeSeat` / `leaveOtherTable` ask "Leave X to play Y?" (online shared
  tables); a game without the party (bot games, lounge tournament / boss,
  local cash / Blackjack tables) asks "Start a game without your party?"
  and leaves it (`playWithoutParty`); the referee
  refuses a second table seat (`_oneSeat`); lobbies return `elsewhere`.
  `Account.seatedAt` reopens your cash / Blackjack table on launch.
- In a party it's always Friend: `PlaySetup.mode` reads `friends` while
  `inParty` (a party doc or a saved `Account.partyId`), so the Blackjack
  lobby, the Lounge and bot previews can't open. The bar's Bots
  (`Key('bar bots')`) asks first (`leavePartyForBots`, `party_call.dart`):
  a member Leave the party, the host End the party (`endParty`) or Leave
  (the crown passes on); Cancel stays Friend. Cash tables and casino
  Blackjack tables always `playWithoutParty` (the party's own home table
  still `takeSeat`s). Home doesn't reopen a saved bot game while in a
  party. An invite or join link while seated (`Seats.current`) asks
  "Join X?" ("You leave Y…") and gets up (`Seats.leaveAll`) before
  joining.
- Rematch (`Referee.rematch`; `PartyService.rematchButton` gives every
  end card its label and press): a game that finished normally with the
  host still seated is the usual vote (all who stayed press Rematch;
  `mode` picks the game). A game the host ended or that stopped early
  (`reason` not won / draw), too few left, or the host not playing
  (`_asksHost` / `asksHost`) asks the host instead: the others' button is
  "Ask for a rematch" (then "Asked Sam"; leavers can't ask); the host's
  Rematch (`{start: true}`) starts the same game, stake and options for
  the whole party at once (`next`). `hostStarts` (Blackjack Showdown)
  lets the host start without the vote any time. The host hears it twice:
  `RematchWatcher` (`features/party/rematch_notice.dart`, inside
  `SocialWatcher`) shows a notice over every screen (`party.rematchAsks`:
  "Sam is asking for a rematch", "Everyone is asking for a rematch" once
  2+ asked and all did; Rematch / ✕, which hides it until someone else
  asks), and a push when away (`_rematchPush`: kind `rematch`, `tag`
  `rematch-<id>` so later asks replace it; `Push.tag` = FCM android tag,
  `apns-collapse-id`, webpush tag). Tests: `server/test/referee_test.dart`,
  `lobby_test.dart`, `social_test.dart`, `test/online/rematch_ask_test.dart`.
- The host also has `POST /v1/parties/<id>/end` (`endParty`: ends a live
  game with stakes back, deletes the party, its code and helpers, clears
  `players/{uid}.party`, inbox note kind `ended` to the rest) and
  `/v1/parties/<id>/mode {mode}` (`setMode`: `host` / `vote` / `first`,
  clears votes; the party screen's "Who picks the games?", greyed while a
  game is on). `/v1/invite {mode}` sets the mode of the party an invite
  makes.
- Card games online (Crazy Eights, Go Fish, Spades, Blitz): server
  `card_games.dart` (`SeededCardGame`: seed (secret, see "Hidden cards")
  + dealer + `order` + move log `{p, kind, …}`, replayed through the engine; Spades: `wants` → `pairUp`
  → `order`, next hand dealt by itself; Blitz: `blitzMoveToJson` /
  `FromJson`, and the phone's engine gets `origin` (its turned-round
  seat 0) so deals, wars and knockouts run in the server's seat order). App: `core/online/online_link.dart`
  (`OnlineLink`: rotation `local`/`pos`, `next()` / `send()`, clock claim;
  `OnlineGameFrame`: stake, pause card, ended card, fresh table per match)
  and each controller's `link` (plays the next logged move where a bot
  would decide). Party `mode` (`host` / `vote` / `first`), `Referee.vote`.
- Mahjong online (`server/lib/src/mahjong_game.dart`, `MahjongOnline`):
  2–4 people, bots to four (`OnlineGame.fillTo`: for that match only,
  never in the party). The referee's engine is the only one with the wall.
  Public state: a `log` of short tokens (`mahjong_phone.dart` in the
  engine: `mjTell` writes them, `MjPhone` plays them with `mjHidden` tiles
  in the others' racks) and `waiting` (seats still choosing; never said
  while a discard may be called, that would tell). Yours only: `gets` /
  `gave`, `ask` (a discard you may call), `chose`. Everyone chooses at
  once in the passes, votes, claims and between hands: a move carries
  `at` (the log's length it answers), a choice is kept in `pend` until
  all are in, and `sameWait` keeps the one clock running as they come.
  App: `ui/mahjong_online.dart`. Not watchable. Needs 1.16.
- Hearts online (`HeartsGame`, since 1.16.0): `{kind: 'pass', cards,
  hand}` in any order (`unversioned` + `sameWait`), kept in the secret's
  `picks`; public `ready` says whose are in. The last one appends
  `{kind: 'swap'}` to the log (no cards in public; a hold hand gets one by
  itself); each hand document has `passed`, a line a hand, and the cards
  that came in `cards`. Once the last pass is in, whoever
  leads gets a full turn, even if the clock was theirs already. The next hand
  comes by itself 15 s after the scores (`nextIn`, as Spades).
- Online Goofspiel and Bank! (`server/lib/src/party_games.dart`):
  moves any seat makes at any time skip the version check
  (`OnlineGame.unversioned`). Goofspiel (`GopsGame`): bids hidden until
  all are in (public: `prizes` turned up, finished rounds' `bids`,
  `ready`; your own in `hands`); bots bid first, the clock runs on the
  first person still to bid. Bank! (`BankOnline`): the referee rolls
  (seed secret), a bank names its roll (`at`, `round`), bots bank right
  after a roll (`withBots` gives their levels), and bots' / leavers'
  rolls wait `botWait` before any phone claims them, so people can bank
  between rolls. App: `GopsController` / `BankController` take a `link`
  (`GopsScreen.online`, `BankScreen.online`).
- Online BS (`BsOnline`): hands stay secret (each phone rebuilds its view
  with `BsPhone` from the public log and its own `hands/{uid}` doc);
  `OnlineGame.turnTime(state)` gives a game's own (shorter) clock.
- Online Farkle (`FarkleOnline`, `party_games.dart`): the referee rolls
  from the secret seed; log `{p, k: roll, dice}` / `keep, i, tempo` /
  `bank` / `pass` (written right after a roll that scores nothing). A
  phone sends `{k: roll}`, `{k: keep, i, then: roll | bank}` or `{k:
  bank}`; timeouts keep the best and bank. `FarkleController` takes a
  `link` (`FarkleScreen.online`) and plays the log back (bots' picks one
  by one). `gameSince` 1.9.0.
- Online Sunk (`SunkOnline`): public `taken` (every card drawn, the
  first drift too) and `round`; moves `{kind: dive | surface | pick,
  drift}`; timeouts keep the card with fewer twins left, or surface.
  State carries `rules: 2` (1.10.0 rules); a match from older rules ends
  as a draw, stakes back. `gameSince` 1.10.0.
- Online Four in a Row: `RowScreen.online` with `OnlineRowController`
  (implements `RowTable`, like the bot's `RowController`): you're always
  red (seats remapped), your drop shows at once, turn ring counted from
  `turnAt`, either phone claims a turn that ran out, Rematch / Back to
  party.
- Bots online: the host sets `party.bots` (`PartyBot`: name, look,
  difficulty; party screen), they take seats (`bot:N`) and the referee
  plays them. Online Hold'em: `PokerScreen.online` +
  `OnlinePokerController` (part of `poker_controller.dart`; replays the
  server's moves through the same table via the controller's hooks:
  `_canDeal`, `_nextDeck` (`Deck.lazy`), `_canAdvance`, `_actFor`; you at
  seat 0, seats turned round). Your cards: `party.mine`.
- Poker Tournament in a party (game id `tourney`, since 1.10.0 via
  `PartyPresence.gameSince`; older apps are told to update): Poker
  Lounge tile (in a party) → `party poker` chooser → `PartyTourneyScreen`
  (`games/poker/ui/tourney_party.dart`; host picks field 12/18/27, the
  draw or together, buy-in 0/500/5000 = bot level easy/normal/hard; bots
  fill the field). Not a turn game: server `ClockedGame` (`games.dart`)
  with `TourneyGame` (`tourney_game.dart`) wraps the engine `Tournament`
  (`toJson(secret: false)` public; seed + holes only in `secrets/{id}`).
  The referee has no scheduler: every call (moves, `claimTimeout` from
  any phone once `deadline` = `Tournament.nextDue` has passed) runs
  `atTime` to now (`_commitClocked`): bots' moves, 30 s clocks, blinds,
  breaking tables. Moves `{k: act, table, no, kind, amount}`, `{k: back}`
  (stop sitting out), `{k: tick}`, `{k: next, table, no}` (Next hand:
  you've seen it; once every person still in at that table has, its
  `ends` is now: `LiveHand.ready` = `rd`); the referee stamps `at`. The
  seat draw is `TourneyGame.drawMs` (4 s) and the first hands are dealt
  with the match, timed at `startedAt`. Clock out or `away` / left /
  stand-in = sitting out (auto check/fold, blinded; each hand folded for
  someone not there counts in `Entrant.autoFolds` = `af`); leaving
  (`forfeit`) is sitting out for good, still paid by place; no person
  still in (all out of chips or left: `_deserted`) = `finishFast`, over
  at once; host's End = places by chips. Rejoin clears it.
  Private `hands/{uid}`: `me` (table, hand no, your two cards) and `cam`
  (busted: every live hand's cards; tables with someone still in only once
  their hand's over), written only when they change. Payouts
  `TourneyGame.payouts` (`prizeFor(stake × field, place)`, people only).
  App: `TourneyLink` (feed from the match; server time = `turnAt` + the
  phone's elapsed `party.clockNow`; claims what's due 0.1 s past it, again
  every 1.5 s while it stands),
  `LiveTableController.seated` (your table from the feed, your seat at
  the bottom, `send` = `party.move`; moves shown at once, a refused one
  resets the table). `partyGames` / `gameById` in `catalog.dart` hold
  games only a party plays. Tests: `server/test/tourney_test.dart`,
  `test/online/tourney_online_test.dart`.
- Five-card draw (option `game: draw` on `holdem` and `tourney`; gate
  `gameSince['draw']` 1.16.0, for watchers via `playing.poker`): the state
  keeps `game`, a swap is the move `{kind: swap, amount: mask}` (bit = place
  in the hand; places are public, cards aren't), the new five come in the
  private `drawn` (by hand; `me.drawn` / `cam[n].drawn` in a tournament). A
  phone shows card backs until they do. Tests: `server/test/
  draw_poker_test.dart` (secrecy over random games), `test/online`.
- Referee: `server/` (own Dart package, excluded from the app's analyze):
  `Referee` (parties, matches, moves with a `version` check, timeouts,
  forfeit, rematch, wallets) over a `Store` (`MemoryStore` in tests,
  `FirestoreStore` on Firestore REST), `api.dart` (shelf routes, Firebase
  ID token check), `games.dart` (`OnlineGame` per game: Four in a Row,
  `poker_game.dart` Hold'em: `replay` rebuilds the hand and `TableReads`;
  hidden `styles` per seat (public once over); bot moves logged as
  `[kind, amount, tempo%]`, phones wait `onlineThinkMs`, `show` adds it to
  the next clock; `{kind: show, hand}` turns a person's cards up after a
  hand (out of turn: `OnlineGame.aside` keeps the clock; state `shows`,
  public `mucked` / `showed`; mucked cards still go out so phones settle
  the pot, but aren't shown or read); full state in `secrets/{id}`, public in the
  match, `private` per player in `matches/{id}/hands/{uid}`). Players only
  read Firestore; only the referee writes.
  Every write goes through `_put`, which stamps `expireAt` (games a day
  after the last move, parties 30 days); Firestore TTL deletes them.
  **Cost** (measured: `docs/dev/audit-server.md`; ceilings per call in
  `server/test/cost_test.dart`, so a change that costs more fails there):
  `FirestoreStore` starts the transaction with its first read
  (`newTransaction`), sends reads asked for in the same turn as one
  `batchGet` (`Referee._warm(tx, paths)` asks for a call's documents up
  front) and keeps what it read, so a call is 2-3 round trips whatever
  it reads. `_commit` writes a person's `hands/{uid}` only when it
  changed (marks in `secrets/{id}.hands`: `_mark`; kept across a pause
  with `_keepMarks`; a secret with none writes everyone's). `_put` writes
  `codes/{CODE}` only when the party's `codeAt` is a day old (the code
  outlives the party by 2 days: `codeEvery`). Answers are gzipped
  (`gzipAnswers` in `api.dart`). `Outbox` looks up "is the screen on?"
  for a turn push while the commit is on its way. Tests:
  `server/test/lean_test.dart`, `serve_test.dart`,
  `firestore_emulator_test.dart` ("round trips").
  Matches are written with `_save` (pays out the pot); wallets never
  expire.
  **The sweep** (`ModDesk.sweep`, at most hourly via `sweeps/last`; no
  scheduler: `maybeSweep` rides on phones' `/v1/hello` and the mod desk,
  `POST /v1/sweep` too): games with no move for an hour end, parties
  untouched for an hour close (kept while a member is on its screen or in
  its game: `_inUse`), with their `boards/`, `chips/` and `deck/`; shared tables
  with people caught up (`tidyCashTables` / `tidyBjTables`: those gone
  5 min stood up); cash-table cards
  of people who've gone (`forgetCashHands`; leaving deletes them too). TTL
  groups (online.yml): matches, secrets, hands, parties, codes, transfers,
  links, limits, boards, chips, deck, deckSecrets, inbox, modlog (90 days),
  reports (30 days), here (a table's check-ins, 30 days after the last).
- Moderators (`lib/features/moderator/`, debug menu > Moderator): the
  password once (`ModLoginScreen` → `POST /v1/mod/register`; server
  `mod_password.dart`: PBKDF2, constant-time, `AttemptLimiter`), then
  `mods/{uid}` (checked on every `/v1/mod/<what>`, cached 3 min;
  `Account.moderator` only skips the password screen). `ModDesk`
  (`server/lib/src/mod_desk.dart`): tabs overview (default: the
  `attention` status line, main counts, free tier a line each, last sweep
  from `sweeps/last` {at, result}, who's online; More: versions,
  platforms) / parties (a `PartyCard` each: members with Kick, live game
  with End game, End party, Clear idle) / players / tables (lean: cash
  and blackjack; More: check-ins, dealers, scoreboards) / usage (Server
  details folded at the bottom) / admin, and `action` (logged in
  `modlog`); `live` / `server` and full `tables` still answer older apps;
  answers cached per instance (`_games`, `_sharedTables`, `liveTab`
  shared by overview and parties); also reports / log {after | about} /
  search {q} / names {test}; `ModMore` folds the less-used bits;
  lists through `Browser` (`browse.dart`, 50 a page, counts by
  aggregation); usage (`usage.dart`) from Cloud Monitoring, else the
  referee's own counts (`ServerStats` + `CountingStore`, "Estimates") vs
  `FreeTier`. Actions in `moderation.dart` (part of the referee): end
  party / match, kick, stand up, reset table, wallet, forget unnamed
  players (`ModDesk._forgetUnnamed`), remove one player (`forgetPlayer`;
  the player sheet also lists their devices), notice
  (`config/notice`, public read: `NoticeBanner` on home; `paused` makes
  `_modGate` refuse new matches and seats; `minutes` stamps `until` and
  it clears itself, lazily in `notice()`, and the banner stops at `until`).
  App: `ModController` over a `ModApi` (tests: a fake), refresh every 30 s
  while open; tabs overview, numbers ("Launch"), reports, parties, players, tables, log,
  usage, admin. `mod_bits.dart`: `askAction` / `confirmAction` (the Toon
  dialog: choices, tick, reason), `runAction` (a toast over everything,
  with Undo: undo is the reverse action sent from the app).
- Person or robot (`server/lib/src/mod_who.dart`, `Who`): judged when
  read, never stored, from `players/{uid}`, their friends list and what
  their synced account says they `Played` (`profiles/{uid}` `stats`: games
  won and finished, Blackjack hands, days with a daily reward). Under
  `Who.likely` (0.6) after `newFor` (2 days) is "likely a bot".
  **Best sign, from 1.18.2:** `players/{uid}.touch`, `hand` (kept for
  good) or `sent`, from hello. Android's `MainActivity.byHand` looks at
  each tap's device and size, an iPhone at fingertip sizes
  (`lib/core/session/hand.dart`); the browser can't tell. By hand: 0.97.
  Only sent by a program: a robot even if it wins, unless it has a friend
  or finished a party game (some accessibility aids send taps too).
  Checked on emulators by hand: `android-smoke.yml`.
  **What else tells them apart** (robots through the real app, 5 to 20
  minutes, Dec 2026): winning a proper game (about 1 in 100; two: none) and
  anything with another person (needs a code). **What doesn't**: pips
  (opening Duel pays 50; every robot had them), one finished game (a
  third; Four in a Row, on the first screen, counts for a quarter), a few
  Blackjack hands, the device's own `human` number (a tenth
  pass 60 after ten minutes; it counts for half).
  The sweep forgets nobody who finished a game or came back. Weights
  changed? `ROBOTS=100 flutter test test/online/who_test.dart`: its
  crawlers read labels and tap like Google's; each number is printed.
  Tests leave the daily reward off (`DailyStreak.on`): give it by hand.
- People (moderation of players). One private doc `config/moderation`
  {words, allow, players: {uid: {sus, name}}}, read by `Sanctions.modConfig`
  (`mod_sanctions.dart`) and cached per instance 2 min, so the checks cost
  no read per call (another instance learns of a change within 2 min).
  `api.dart` `call` runs every player call through `Referee.screened`:
  a **suspended** player gets 403 "A moderator has paused your games with
  other people for N more hours. You can still play the bots." (extra
  `suspended: {until}`) on the routes with other people (`_withOthers`:
  make / join a party, invite, add a friend, report, sit at a shared
  table); bots, wallet, hello and devices carry on. Suspending also kicks
  them from their party and seat (`_takeAway`, from `players/{uid}.party`
  / `.at`). A **name reset** forces `NameScreen.neutral(uid)` ("Player
  4821") over whatever the phone sends, for 1 / 7 / 30 days or until
  lifted. Both are lazy (`until` checked on use, 0 = until lifted),
  logged, and mirrored to `players/{uid}.held` {play, name, nameUntil}
  for the app's own banner (`NoticeBanner`). **Names**: `Referee.cleanName`
  goes through `NameScreen` (`name_screen.dart`: built-in list + the
  moderators' `words` / `allow`; leetspeak, spacing and repeats folded;
  strong words caught inside names, ambiguous ones only as whole words;
  a caught name shows as "Player ####"). **Reports**
  (`mod_reports.dart`, `POST /v1/report {uid, reason: name|play|other,
  where: {kind, id}}`): the referee checks the two are together (party,
  match or table: one read), one per reporter per player per day (the doc
  id), 6 an hour per reporter per instance; `reports/` is closed to
  players. App: `features/moderator/report.dart` (`showPlayerCard`: a tap
  on a party member, a blackjack seat's name, the poker read card's
  `ReportLink`). Notes are `modlog` entries (kind `note`); a player's
  history is `modlog` where `about == uid`.
- Players, friends, push (no accounts, ever: anonymous uids). Referee
  `players.dart` / `friends.dart` (parts of referee.dart), routes in
  `social_api.dart`: `POST /v1/hello` (never before the welcome screen is done:
  `Account.newPlayer`; name, face, version, platform,
  label, doing, away, installId, fcm, restoreKey once) updates this
  install's entry in `players/{uid}.devices` (writes only on a change or
  when its `seen` is ≥ 100 s old; present = any device not away and seen
  < 4 min: `Outbox.present`; a device that sends `beat` (seconds between
  its heartbeats, 2.0: 600) gets that much longer in every "seen
  lately" window, `Outbox.slackOf`: 12 min here), answers `beats: 1`, `friendCode` and `owner` (false:
  this install was removed). `/v1/restore` (saved uid + any device's key
  → custom token, `TokenMinter`: `IamTokenMinter` signs with the
  referee's own SA, tests `FakeMinter`), `/v1/transfer/start|claim`
  (1.7's move: 8-char code, 10 min, data as JSON text; the claim makes
  the new install the only device), wrong codes limited (`limits/{uid}`,
  5 per 10 min). `friends/{uid}` (mutual at once; by
  code via `friendCodes/{CODE}` or by uid if in the same party / match),
  `/v1/invite` (friends only; makes a party). Push: `push.dart`
  (`Outbox` wraps the Store, queues `Push`es per transaction, sends
  after commit through `FcmPusher` (FCM v1), drops dead tokens;
  `onlyIfAway`): invite, friend added, game started (away members), your
  turn while away (once per turn, never bots). Invites and new friends
  also land in `inbox/{uid}` (latest only, a day; `note` id in both),
  which an open app shows as a banner (`Social._watchInbox`), push or
  not. Invites also wait in `invites/{uid}` (5 min standing, kept an hour:
  a second invite into the same party is `Push.inboxOnly`, no second
  notification); `/v1/friends` answers `invites`, shown in Friends
  (`PendingInvite`, Join). **Presents** (`gifts.dart`, `/v1/gift`,
  `/v1/gift/take`): on the receiver's `players/{uid}.gifts`, which
  `Social._watchGone` follows already; prices in the engine's
  `shop_prices.dart`; the giver's `wallets/{uid}.gave` holds the day's ids
  (sent twice, paid once); app: `FriendsService.give` / `open`,
  `Account.receive`, `features/store/gifts.dart`. `openInvite` refuses one older than 5 min. `players/{uid}.party` (set on create / join, checked by hello)
  lets a player's other devices `adopt` their party; devices keep their
  own `doing` (`standAside` skips when another device plays the match). App: `identity.dart`
  (`IdentityBackend`: restore on a changed uid, `PrefsIdentityStore`;
  Android Auto Backup keeps `FlutterSharedPreferences.xml`), `social.dart`
  (`Social.of(party)`: hello on launch / away / `Doing` changes /
  heartbeat (every 10 min, `slowBeats`; every 2 if the referee's hello
  doesn't answer `beats`; never while away), `linkOut` / `linkIn` / `devices` / `removeDevice`,
  removed notice, `profile`),
  `doing.dart` (`DoingMark` per screen, `Doing.observer`), `push.dart`
  (`FcmPush`, `NoPush`), `friends_service.dart`; UI in
  `features/friends/` (`FriendsScreen`, `AddFriendButton` on party
  members and recaps, `SocialWatcher` around home: taps, banners,
  `openInvite`; `link_device.dart`). Tests: `test/online/social_fakes.dart`
  (`Phone`, `FakeAuth`, `FakePush`), `server/test/social_test.dart`.
  iOS push: `ios/Runner/Runner.entitlements`, signed in by the
  TestFlight export (falls back to an export without push).
- Linked devices and your account on the server (`docs/WEB.md`): one
  player (uid) on several devices. Referee: `players/{uid}.devices`
  (installId → platform, label, fcm, restoreHash, seen, added, away; at
  most 8, the one seen longest ago dropped; old single-install fields
  turned into one device on the next hello; removed ones in
  `formerInstalls`), `/v1/link/start` (8-char code in `links/{CODE}`,
  10 min, TTL) and `/v1/link/claim` (adds the device, keeps the others;
  a 1.7 move code works too), `/v1/devices`, `/v1/devices/remove`;
  pushes go to every device's token. `profiles.dart`: `profiles/{uid}`
  {data (JSON text), version, at}, `POST /v1/profile {data, version}`
  compare-and-set (409 carries the current), `/v1/profile/get`, never
  expires. App: `core/account/profile_merge.dart` (`ProfileMerge`: which
  saved keys are synced, `merge` (unions, the higher count, newest wins
  by the `at` stamps `Account` keeps per choice; ties to the server's),
  `apply`), `Account.profile` / `applyProfile` / `linkedIn` (settings
  follow you too: `ProfileMerge.settings` = sound, volumes, music, recent
  stakes, the lounge game, mod; a profile without them keeps the device's), `core/online/profile_sync.dart`
  (`ProfileSync`, `Social.profile`: follows the doc, merges, saves 5 s
  after changes and on going away, re-merges on 409); UI
  `features/friends/link_device.dart` (`DeviceButtons` in Settings,
  `LinkOutScreen`, `LinkInScreen`, `DevicesScreen`, `LinkOffer` on home,
  the welcome screen's "Link it"). Tests: `server/test/social_test.dart`,
  `test/account/profile_merge_test.dart`, `test/online/identity_test.dart`,
  `test/friends/friends_test.dart`.
- Devices follow each other (one player on a phone and a browser, say):
  check-ins at cash / Blackjack tables carry `device` (`PartyService.device`
  = the installId; `here/{table}` keeps `uid:device` too; a check-in is
  saved only when the one kept is `Presence.saveEvery` = 9 s old, sitting
  down and stepping away always, and a phone counts as gone after
  `goneAfter` = 20 s: 9 + 5 + 5 leaves room for two lost check-ins; apps
  that say their `beat` check in every 20 s instead: "Check-ins at shared
  tables" below), so one device
  stepping away (`tick {away}`, `/away {idle, device}`) never sits you out
  or brings in a bot while another is still there. The referee notes
  where you sit on `players/{uid}.at` {kind: cash|bj, id, name}, only when
  it changes (`_putCash` / `_bjPut` → `Presence._noteSeats`; a cash seat
  `leaving` counts as gone, and doesn't block sitting elsewhere), and
  clears `players/{uid}.party` on leaving the party. App: `MyDevices`
  (`core/online/devices.dart`, `Social.mine`: follows `players/{uid}`;
  `others` = your other devices in the app (seen < 4 min, or what their
  `beat` allows; not away) with
  their `doing`; `at`; adopts a new `party` at once), `DeviceFollower`
  (`features/home/device_follow.dart`, around home: `at` set → the table
  opens here via `openSharedTable` (also `_backToTable`'s; never twice:
  `Seats.table` / `Seats.opening`, which the lobbies set before sitting);
  cleared while another device is on → `Seats.closeTable` (`HeldSeat.where`
  / `close`: closes without getting up); a launch note `showDeviceNote`
  when another device is already there; never over a bot game).
  `_MatchWatcher`: a party game left on another device
  (`PartyService.leftElsewhere`, others on) goes home here; opening a game
  another device plays shows the note. `IdleWatch.elsewhere`: no "Are you
  still here?" while another device is at the same game / table. UI:
  `features/friends/other_devices.dart` (`OtherDevicesBanner` on home,
  `OtherDevicesChip` in `GameTopBar` and the cash HUD, `showOtherDevices`).
  Followers only read: opening or closing a screen this way never sits
  down or gets up. debugPrint lines start `devices:`. Tests:
  `server/test/devices_test.dart`, `test/online/devices_follow_test.dart`.
- Hands played for you while you were away (1.12): the referee marks a
  stand-in's or a clock's move `auto: true` (`Referee._botMove`; a phone's
  own `auto` is stripped in `move`). Sit & Go: state `af` (per seat, folds
  by `auto` for people; turns checked are `ac`, likewise below); cash: `CashSeat.autoFolds` (`af`: folds by the
  clock, or for an `away` / timed-out seat); Blackjack tables: seat `as`
  (stands for a quiet, timed-out or away seat); tournament: `Entrant.af`.
  App: `AwayNote` (`core/table/away_note.dart`) on the party poker,
  tournament, cash and Blackjack screens: back on screen (`Away`,
  `Absent`, a hidden tab) within 15 s of being away, a count that rose
  shows "We folded N hands for you: Duel wasn't on screen | you didn't
  answer “Are you still here?”" (Blackjack: "The dealer stood for you").
  Tests: `test/away_note_test.dart`, server `poker_test`, `cash_test`,
  `bj_test`.
- Poker shows online: party Sit & Go `{'kind':'show','hand':k}` (aside
  move, state `shows`); cash tables `POST /v1/cash/<stake>/show {no}`
  (`cashShow`: a person's losing showdown hand is `mucked` till shown;
  the winner everyone folded to adds their cards to `shown`; `showed`
  lists both; version unchanged). Phones: `_othersMayShow` holds the
  payout `showWindow` for a person who may show, `_othersShowed` keeps
  shown cards up `seeShown`; too late, a bubble by their seat
  (`shownLine`). Back from the background (`Away`), a hand or more
  behind: party poker rebuilds (`onReset`), cash `_resync`s; the current
  hand's moves so far play at once (`_rushTo`). Every other online game:
  `OnlineLink` watches `Away`; back and `farBehind` (3+ log moves, or the
  game's own rule: Goofspiel, Blackjack Showdown) it calls `onReset`, and
  `OnlineGameFrame` rebuilds the table from the server's state.
- The party's helper session (`server/lib/src/party_helper.dart`, `POST
  /v1/parties/<id>/helper`; app side in `docs/dev/helpers.md`): the
  party doc's `helper` {kind, panel, id, by, at} is the one Tabletop
  helper open. Only the host opens one (`{kind, panel}`; same kind keeps
  the id and moves the panel), or closes it (`{kind: null, id}`; no id
  also clears a member's ask); a member sends `{ask: kind}` →
  `helperAsk` {by, kind, at}. It ends by itself when the host leaves the
  party or a game starts (`_start`); `helperEnded` {kind, id, by (name),
  why: closed | left | game, at}. Refused while the party's game is live.
  Every hello carries the app's `screen` (phone / tablet / desktop) →
  `screens {uid: kind}` (dropped on leaving). Tests:
  `server/test/party_helper_test.dart`.
- Tabletop's watch-the-host helpers (`server/lib/src/tools.dart`,
  `POST /v1/tools/<party> {tool, state}`; `{}` just reads): one doc
  `tools/{party}` {members, host, version, and per tool (dice, coin,
  wheel, teams) `{state, n}`, `n` bumped on each change}. Only the
  host writes (403 otherwise), state ≤ 20000 JSON chars; members read;
  `_put` (party life), dropped with the party. Bank! at the table is the
  exception: `{tool: bank, op}` runs a `BankTable` op
  (`duel_engine/bank/bank_table.dart`; `bank: {table, n}`): the host sets
  up (`new` with names, uids, session), rolls, adjusts, undoes; anyone
  banks their own entry (`bank {p, round, at}`, checked against the
  round and roll so a late tap can't bank the next one), claims an
  unowned one (`adopt`) or leaves; op ids dedupe resends; 409 with the
  reason when refused. App: `SharedTool`
  (`features/tabletop/tools/shared_tool.dart`): watches the doc,
  `send()` for the host, `watching` for everyone else; `sharedParty`
  says when a tool is the party's; `PartyButton` opens the party screen
  from any helper; Bank!: `BankTableController`. Tests:
  `server/test/tools_test.dart`, `test/tabletop/shared_tools_test.dart`
  (two apps side by side).
- Tabletop's card dealer on everyone's phones (`server/lib/src/decks.dart`,
  `POST /v1/deck/<party> {op…, id}`; `{}` just reads): three docs, all
  `_put` (party life), dropped with the party. `deck/{party}` (members
  read): `DeckTable.public()` (game, spec, seats with card counts and
  shown/won cards, deck count, pile, muck count, board with face-down
  cards blank, stage, dealer, log, `last` {by, what}) + members, host,
  version. `deck/{party}/hands/{uid}` (its owner reads): {cards, passing,
  passTo, version}, written only when that hand changed. `deckSecrets/
  {party}` (nobody reads): the whole table (deck order, hands, seed,
  undo, seen ids; format `v: 2`, an older one starts afresh). Seats
  follow the members on every call (`syncMembers`): leavers keep a
  `gone` seat with their cards (hands doc deleted) and get it back on
  return. Rights in `DeckTable.apply`: the host deals, steps (flop,
  turn, river, the house), burns, turns, collects, shuffles; everyone
  else moves only their own cards (draw, take, play, discard, show,
  muck/fold, swap, give, pass, tricks); face-down board cards flip for
  the host or their owner; Hearts' passes wait until everyone's chosen.
  Undo (the mover or the host, `last` = moves, refused if someone moved
  since) restores a snapshot. Op ids (`seen`) make a resend count once.
  Version goes up only when something changed. App:
  `DealerController.shared` (`features/tabletop/tools/cards/
  dealer_controller.dart`): queues moves (3 tries, same id), follows
  both docs (re-listens 3 s after an error), ignores older versions,
  re-reads when the party's members change. Tests: `server/test/
  decks_test.dart`, `test/tabletop/card_dealer_test.dart` (two phones).
- The party's score counter (`server/lib/src/boards.dart`, `POST
  /v1/boards/<party> {op…}`; `{}` reads): `boards/{party}` {board
  (`ScoreBoard` JSON), version}; a new board has `selfScores` on (each
  their own; the host anyone's). `{op: seat}` (the host opening it) gives
  every member an entry with their uid (a typed name that matches is
  theirs); `adopt` claims a typed entry; `roll` {dice, sides} and `timer`
  {from, run, reset} are anyone's and shown on every phone; answers carry
  the referee's `now` (the timer runs on it). Tests:
  `server/test/boards_test.dart`, `server/test/party_helper_test.dart`.
- Tabletop's chip bank on everyone's phones (`server/lib/src/chips.dart`,
  `POST /v1/chips/<party> {op…, id}`; `{}` just reads, and seats anyone
  new): one public doc `chips/{party}` {table (engine
  `duel_engine/chip_table/chip_table.dart` `ChipTable` JSON, null until
  set up), members, host, version}. Same rules as the card dealer: members
  read, only the referee writes (`_put`, party life). Seats follow the
  members on every call (`syncMembers`: newcomers sit down with the
  starting stack; leavers' seats stay, `gone`, chips and all, until they
  rejoin or the host removes them; a seat typed in by name becomes the
  member's who joins with that name, and `adopt` claims one). Rights in
  `ChipTable.apply`: your own
  chips (a seat with no phone is the host's); the host is the banker:
  setup, antes, paying / splitting the pot, top-ups, fixing stacks,
  resets, the button (`host:` from `party['host']`); undo
  is the mover's or the host's and carries `last` (refused if someone
  moved since). Each op's `id` is remembered (`seen`), so a resend after a
  lost answer counts once. App: `ChipsController.shared`
  (`features/tabletop/tools/chip_bank.dart`): moves show at once, queue,
  go one at a time (3 tries with the same id), are replayed on top of each
  newer doc, and are put back with "Lost the connection" if the network
  stays down; follows the doc (re-listens 3 s after an error) and re-reads
  when the party's members change. The one-phone mode never touches the
  referee (`Account.toolState('chips')`). Tests: `server/test/chips_test.dart`,
  `test/tabletop/chip_bank_test.dart`.
- `firebase/`: `firestore.rules` (+ emulator config). Test locally from
  `firebase/`: `firebase emulators:exec --only firestore --project
  demo-duel "cd ../server && dart test"`.
- `.github/workflows/online.yml`: checks server/ (analyze, format, tests on
  the emulator, image build) on every push touching it; on `main` also
  deploys the rules and the referee (Cloud Run, us-east4) if
  secret `GCP_DEPLOY_KEY` and variable `FIREBASE_PROJECT` exist (made by
  `tool/online/setup_gcp.sh`). Server-only changes don't build the app.

## Waits and who moves them along

The referee has no scheduler, so everything timed happens when a phone
asks. `test/online/stall_harness.dart` plays whole games on the test
clock with slow calls (0.8 s there and back), late live documents
(0.3 s), dead listeners and a sleeping referee; `stall_test.dart` holds
the ceilings (`--dart-define=STALL_REPORT=true` prints the numbers).
"Late" is from the moment something is due to the referee having done it;
every phone then shows it one live document later (0.3 s in the tests).

| Wait | Who asks, and when | Late, before | Now | Ceiling (test) |
|---|---|---|---|---|
| A person's turn clock (45 s; poker, card games, Four in a Row) | `PartyService._claimIfDue`: a timer for 1.5 s past the clock (`claimGrace`: a move sent in the last second wins), each person further round the table 0.7 s later (`claimStep`, `claimRank`); again every 4 s if nothing came of it | 2.3-7.8 s | 2.3 s | 3 s ("never moves") |
| The same, table rebuilt or app reopened mid-turn | the turn's clock is the party's (`turnMsLeft`, from when the phone first heard of the turn, or the referee's `now` on a fetch), not each table's | up to a whole turn (22.5 s measured) | 3 s | 4.5 s ("mid-turn") |
| A bot's roll in Bank! (`botWait`) | the same claim, 0.15 s past the wait (`botGrace`) | 3.8 s | 0.95 s | 1.5 s ("Bank!") |
| Bots in other turn games | nobody: played in the mover's own call | 0 | 0 | |
| Tournament: deals, bots, clocks, blinds | `TourneyLink`: a timer 0.1 s past `deadline`, 0.7 s more per person down the seats; its clock is the party's too | 0.8 s (2.9 s for a table opened late) | 0.8-1.1 s | 1.5 s ("tournament") |
| Host deciding about a leaver (30 s) | `PausedCard`: any phone asks for the bot 1.5 s past it, every 4 s | 1.5-2.5 s | same | `lobby_test` |
| Blackjack table: bets close (15 s), insurance (12 s), a turn (25 s), next round (4 s after the last) | `OnlineBjController._armDue`: a timer 0.15 s past it, 0.7 s more per person round the table; asked again every 3 s while it's overdue (`_beatNow`) | 2.7 s (up to 3 s) | 0.85 s | 1.5 s ("blackjack table") |
| Cash table: a turn (30 s), next hand (2 s after this phone showed the last) | `OnlineCashController._second`, each second: the first person round the table asks, each next one a second later (`_rank`); again every 5 s while it's due | 1.5-2.5 s | same (1.3-1.7 s measured for the next hand) | 6 s ("cash table") |
| A phone that has gone from a shared table (battery, no signal) | the referee, on anyone's call: no word from it 15 s into a wait on it (`Presence.showUp`; apps without `beat`: 20 s after its last check-in) and its turn is played, it's sat out | 0-20 s | 15 s | "a phone that dies", `server/test/beat_test.dart` |
| A move by someone else | the match's listener; the mover's own phone takes the call's answer | 0.3 s | same | 0.7 s |
| The same, listener dead without a word (browsers) | the watchdog fetches after 4 s quiet, then at most 10 s apart (`quietMost`); once a fetch finds what the listener never brought (`listenerDead`) it fetches every 2.5 s while it isn't your turn and listens afresh every 30 s, until the listener brings something first | 16.8 s | 3.4 s | 5 s ("listener has died") |
| A call that gets no answer (a connection gone stale) | `RefereeHttp.patience`: a repeatable call is asked again beside the first after 8 s; first answer counts | 20 s, then the resend | 8 s | `referee_http_test` |
| The referee asleep (Cloud Run cold start) | calls wait for it; claims repeat every 4 s and the extra ones are told "there is still time" | the wake | the wake + 1.5 s | 10 s for a 6 s wake ("asleep") |
| Waiting on a person, anything over 5 s | `WaitingOn` (in `OnlineGameFrame`): "Waiting for Sam… 23", then "Sam’s time is up…"; several at once by name (`OnlineLink.waitingFor`) | no word | the chip | "says whose" |

**Nobody waits without knowing why (1.16).** Never write "the others":
name them (`namesOf`). Between hands: Hold'em deals the next at once and
nobody waits on a tap, but the first to act may still have the last result
up (10 s at most): `stillReading` says so. Spades: the scores go by
themselves after 15 s (`scoresFor`), and say who bids first. Mahjong: all
choose at once, the table names who hasn't. Tournaments: 4 s, or sooner
once everyone has tapped. Blackjack: who hasn't bet or answered.

Costs: a claim that loses the race is told "there is still time" and
fetches the match (2 reads), which the stagger mostly avoids (Bank!, two
phones, two minutes: 20 fetches before, 6 after). A dead listener costs
one fetch (2 reads) every 2.5 s while it lasts and it isn't your turn. A
long wait on a person costs one fetch more than before (5, 10, 20, 30,
40 s instead of 5, 10, 20, 40 s).

## A tap shows at once (1.13)

Your own action must change the screen in the frame of the tap, settle
on the referee's answer without going back first, and be taken back if
the referee says no. Others' moves come by the live document (0.3 s on
the test line) with no fetch. Measured on the stall harness's line (0.8 s
a call): `test/online/instant_test.dart` (`STALL_REPORT` prints it).
"Round trip" below is that 0.8 s; "0" is the same frame.

| Surface | Tap to reaction, before | Now | How |
|---|---|---|---|
| Card games: Crazy Eights, Spades (bid, play, keep), Blitz (when nothing turns up); Goofspiel's bid; Liar's Dice bid | 0 | 0 | `OnlineLink.send`: counted as shown (`cursor++`), the controller plays it through the engine; refused → `onReset` rebuilds the table from the referee's state |
| A card only the referee knows (1.14): Crazy Eights' draw; Go Fish's ask and fish; Spades' pass on a card; Blitz's scout, fortify, pair, BLITZ, or a strike that turns a card up | 0 | 0: "Drawing…", the question, "Scouting…"; the card comes with the answer (round trip) | `OnlineLink.ask`; the controllers' `drawing`, `fishing`, `passing`, `sent` |
| Four in a Row | 0 | 0 | `_pending` disc; refused → taken out quietly |
| Hold'em (party Sit & Go), the tournament | 0 | 0 | the move is played on the table, then sent; refused → `onReset` |
| Cash table: a move | 0, but a refusal showed "Reconnecting…" and left the wrong move up until the next hand | 0; refused → the hand again as the referee has it, within one call | `OnlineCashController.act` checks the answer's log (`_tookMove`), `_redo` |
| Cash table: Sit out / I'm back | round trip | 0 | `_sitOutAsked` over the table's own; cleared by the answer |
| Cash table: chat line, show cards | 0 | 0 | bubble / cards up at once |
| Cash table: top-up, rebuy, sitting down; lobbies' Sit | round trip, behind a dialog's own busy state | same | the result is the referee's (wallet, seat): the pressed button waits |
| Blackjack table and Showdown: Hit / Stand / Double / Split | round trip with nothing shown (table), buttons gone (Showdown) | 0: the tapped button hops (`Pending`), the row keeps its shape; the card is the referee's (round trip) | `BjController.sent` |
| Blackjack table: Deal, insurance | button greyed | 0: "Bet in…", the question goes | commentary reads `_sending`; `canInsure` |
| Bank!: Roll | round trip (the swipe hint faded) | 0: the throw sounds and "You roll…"; the dice are the referee's and tumble on its answer (0.7 s here) | `_threw` |
| Bank!: Bank; Farkle: roll / keep / bank; Sunk: dive / surface / keep; Liar's Dice: Liar! / Spot on; BS: BS! / pass, a play | 0: "Rolling…", "Diving…", "Calling…", `_sent` greys the controls | same | the outcome (dice, the card turned, the cups) is the referee's secret; the line says the tap was heard |
| Spades: picking a partner | round trip (buttons greyed by `party.busy` one frame later) | 0: the pick lights up and hops | `PartnerPicker._picked` |
| Party: who picks the games, bots, a vote | round trip | 0 | `PartyService._hoping`: the change is laid over the party (`_hopes` over `_partyTruth`), kept through live documents that still show the old party, dropped on the answer or a refusal |
| Rematch / Ask for a rematch / the host's Rematch | round trip | 0: "Waiting…" / "Asked Sam" / "Starting…" | `_rematchAsked` |
| Party: Start, Join, Leave; Play! in the preview; friends: Add | 0: `Pending` on the button | same | the answer makes the party / game |
| Pause card: Bring in a bot / End; End it | greyed next frame (`party.busy`) | same | |
| Tabletop: chip bank, score counter, Bank! at the table, dice / coin / wheel / teams (host) | 0 | 0 | each plays the op on its own copy, queues it, replays it over newer docs |
| Tabletop: card dealer | controls wait (`busy`) for the round trip | same | hands are secret: the deal is the referee's |
| Someone else's move | 0.3 s (the live document), no fetch | same | "needs no fetch" test: a minute of Crazy Eights, 37 moves, 0 `get` |

Left as they are, on purpose: anything whose result only the referee
knows (a hit's card, a roll, a dive) shows that the tap was heard and
waits for the answer; nothing is guessed and corrected.

**A deaf listener at a cash table** (your two cards come by their own
live document): a tick may ask for them (`cards: true` → `mine` in the
answer, read after the step so a hand that very tick dealt is the one
answered; the caller's own path only). The app asks with every tick
while the table's listener is deaf (`TableBeat.deaf`), and otherwise only
when it has been dealt in for a second without cards (again every 3 s).
One read more per asking tick (`cost_test`: "deaf, with its cards");
nothing for anyone else. Before: no cards, every turn ran out. Now: 14
of his own moves in 3 minutes, cards 2.4 s at worst after the deal. A
1.12 referee ignores `cards`; a 1.12 app never sends it.

## The referee awake before the first move (1.13)

Cloud Run runs the referee with `--min-instances 0`: after a quiet spell
(up to 15 minutes, no promise) the next request starts an instance, which
takes seconds. So the app sends one request that asks nothing before the
first that matters: `GET /health` (no sign-in, no Firestore), through the
same client as every call (`RefereeHttp.ping`), so the TLS handshake is
done too. Phones keep that connection open 50 s between calls
(`referee_client_io.dart`; dart:io's 15 s dropped it between 20 s
check-ins).

`PartyService.warm()` pings only if the referee hasn't answered anything
(a call, a refusal, a ping) for `warmFor` (5 min), one at a time. Called:

| When | Where |
|---|---|
| The app opens (before Firebase has started and signed in) | `main.dart` `_goOnline`, and the service's constructor |
| Back in front | `PartyService._awayChanged` |
| The party screen, a shared table, the Poker Lounge opens; in a party, any menu | `_doingChanged` (`Doing`), `WakesReferee` |
| A join or friend link, a tapped notification, an invite arriving | `_linkArrived`, `Social._tap` / `_note` |
| A party game's screen opens | `showing` |
| Every 2 min while a party / table / game screen is in front | `keepWarm`, on `Social`'s heartbeat timer (no timer of its own) |

Never in the background (`Away`), never for someone still on the welcome
screen (`account.newPlayer`) unless they tapped a link, never while
check-ins or moves are being answered anyway. The lobbies and the cash
and blackjack tables call the referee the moment they open and every
15-20 s after, so they need none.

"Waking the tables…" (both lobbies) shows once the first look has taken
`PartyService.wakeSaid` (1.5 s; it was 3 s): a quicker wake says nothing.
`PartyService.waking` is the same for any other screen that wants it
(true from 1.5 s into a ping until it answers); the party screen doesn't
use it yet.

Measured (`test/online/warm_test.dart`, a 6 s wake, 0.8 s a call, both
phones left open 20 min first):

| Party screen opened → first move landed | Before | With the ping |
|---|---|---|
| Start tapped 3 s after opening | 11.3 s | 8.3 s |
| Start tapped 8 s after opening | 16.3 s | 10.3 s (no wake left to wait for) |
| Party screen in front 40 min, then Start (call only) | 6.8 s | 0.8 s |

The wake itself is no shorter: it starts earlier, by however long the
player looks before tapping. The last row overstates the real app, where
the hello every ten minutes mostly kept an instance up already; the ping
closes that gap to six minutes at most. At launch the ping leads the
hello only by Firebase starting and signing in. The first live document
needs nothing: the wallet's listener opens Firestore's channel at sign-in.

**Cost** (Cloud Run, request billing; prices as remembered, check the
pricing page): a ping is a request billed at the 100 ms minimum of CPU
and memory, and idle time between requests isn't billed. At about ten
pings a player a day: 100 daily players ≈ 30,000 requests and 3,000
vCPU-seconds a month; 1,000 ≈ 300,000 and 30,000. Both sit inside the
free 2 million requests and 180,000 vCPU-seconds; past the free tier
that would be about $0.12 + $0.75 a month for 1,000 players. A ping that
wakes an instance nobody then uses costs its start-up (a few
vCPU-seconds). No Firestore reads or writes.

`--min-instances 1` would bill one idle instance around the clock: about
$10 a month at 1 vCPU / 512 MiB. It removes the wake altogether (the
waits above and "Waking the tables…" go, apart from a scale-up to a
second instance) and makes the ping matter only for the handshake.
`--cpu-boost` shortens a cold start at no standing cost. Not changed
here: see `online.yml`.

## Notifications: when, how fast, where a tap lands (1.13)

Every notification is queued in the transaction that caused it and sent
right after its commit, in the same call (`Outbox`): the referee has no
scheduler, so nothing is sent "later". What FCM is told:
`FcmPusher.message` (Android `HIGH`, APNs priority 10, web push
`Urgency: high`; `Push.ttl` → Android `ttl`, `apns-expiration`, web push
`TTL`; `Push.tag` → Android tag + `collapse_key`, `apns-collapse-id`,
web push tag).

| Kind | Sent when | To | Kept for a phone out of reach | Replaces |
|---|---|---|---|---|
| `turn` "Your turn" | the move (or timeout claim) that made it your turn | you, if no device of yours is in the app; or whatever your app says, if your last turn ran out (the nudge) | the turn's own clock (45 s; at least 20 s) | the party's last `turn` / `start` (`game-<party>`) |
| `start` "Your party started…" | the host's Start / rematch | each person away | 5 min | same tag |
| `rematch` | someone asks, the host is away | the host | 10 min | `rematch-<match>` |
| `invite` | a friend invites you | always (plus `inbox/{uid}` for an open app: the banner) | 5 min (`inviteLife`: after that the invite has run out anyway) | no |
| `friend` "New friend" | someone adds you | always (+ inbox) | a day | no |
| `ended` "Party over" | the host ends the party | inbox only: no notification | | |

Not sent at all: shared tables (a cash or blackjack turn is 20-odd
seconds and a bot plays it), a friend request
(adding is mutual at once: the `friend` push is it), moderator notices
(a report's outcome, a ban: the app says so on its next call), "you were
removed from the party", your turn in a paused game resuming.

**In the app** nothing is a system notification: `invite` / `friend`
show the banner (`SocialWatcher._show`), `turn` / `start` are the game
itself opening (`_MatchWatcher`), `rematch` its own notice. "In the app"
is `Outbox.present`: a device that said hello within 4 minutes (plus its
`beat` slack: up to 12 minutes for a 1.13 app) and didn't say it went
away. An app says "away" the moment it's backgrounded; one that's killed
or loses its network while in front counts as present until that runs
out. That was the one way a turn push could be missing for minutes; now
the first turn that runs out on such a device makes the next "your turn"
go regardless (`_turnPush`: `timeouts[seat] > 0`), and playing a move
makes it quiet again. A nudge at 20 s isn't possible without a caller:
during your turn nobody calls the referee until your clock runs out
(the others' watchdogs claim it), and that claim is where the nudge
rides.

**How late can one be?** After commit the send is awaited (5 s cap) in
the call that caused it: the referee's side is one FCM request, about
0.1-0.3 s. The player's read (`players/{uid}`) for an away-only push
starts while the move is being saved. After that it's FCM / APNs: HIGH
priority is immediate on a reachable phone; a phone out of reach gets it
when it's back only if the lifetime above hasn't passed (before 1.13:
up to four weeks later, each one stacking up). An iPhone in Low Power
Mode or with Focus on may hold it; a browser only gets one while it's
running (a closed desktop browser: when it next starts, within the TTL).

**A tap** (`Social._tap` → `SocialWatcher._open`; from a closed app
`push.initial()` → `pendingTap`): `invite` → `openInvite` (joins, then
the party screen, a `jump`: back goes home); `friend` → Friends (a
`jump`); `turn` / `start` / `rematch` → nothing to route: in that party
the game opens by itself on top of home as soon as the party's match is
heard (`_MatchWatcher`, the same on a cold start), so back from the
table goes home; not in that party any more → the party screen. In the
browser the notification's link is the site (an invite: its join link).
A tap also starts the referee waking (`warm(asked: true)`).

**Clearing.** One notification per party at most (the tag). Android
clears Duel's notifications when the app comes to the front
(`MainActivity.clearNotifications`). iOS and the browser leave a tapped
one cleared and others in place until replaced; there is no badge count
(`aps` carries none). Clearing on iOS needs native code or a plugin:
not done.

**Is it allowed?** (1.15.0) `PushChannel.asked` / `allowed`: "asked before"
is the phone's own (Android: `duel_device` in MainActivity, left out of
backups; iOS: the permission's status), never the account's alone, because a
reinstall restores the account but not the permission. Settings >
Notifications (`NotificationsGroup`) says when they're off, asks or opens the
system page, and sends a test (`POST /v1/push/test`, 8 s later, to this
device whatever it says about being open). It goes through the same FCM
message as the rest, so a test that arrives rules out the phone, the token
and the channel; what's left is the `onlyIfAway` rule above.

**Settings.** "Your turn" (Settings, online only): `Account.turnPush`,
per device, sent as `mute: ['turn']` in the hello and kept on the
device's entry; `Outbox.tokens(kind:)` skips it. Only `turn` may be muted
(`Outbox.mutable`). A 1.12 referee ignores `mute`; a 1.12 app never
sends it. Tests: `server/test/social_test.dart` ("game notifications"),
`test/online/turn_push_test.dart`.

## Check-ins at shared tables, and the heartbeat (2.0)

Presence used to be most of the calls and writes: a check-in every 5 s
(cash) or 3 s (Blackjack) from each phone, a hello every 2 min from each
open app. All the referee needs is whether the phone it's waiting on is
there. So:

- **Tables** (`Presence`, `core/online/table_beat.dart`): a phone checks
  in every 20 s (`TableBeat.slow`) and says so (`beat` on the tick). The
  referee keeps `uid+` in `here/{table}` (how long that person may stay
  quiet: 105 s) and saves a check-in only every 45 s (`saveSlow`).
  Instead it asks the phone to show up: 15 s into a wait on someone
  (their turn, their bet) with no check-in since the wait began, they're
  gone (`_gone`, `showUp`). The phone ticks 5 s into such a wait if the
  person hasn't moved yet (`TableBeat.showUp`; a move counts). What's due
  is asked for when it's due, as before, and again every few seconds
  until it happens.
- **Old and new together**: a tick without `beat` (1.12) is judged the
  old way, per person, at the same table. One player on an old and a new
  device at one table keeps the new device's `beat` while it's there
  (`uid:device+`). The tick's answer says `beats: 1` (not saved on the
  table); without it (an older referee) the app keeps the old cadence.
- **A deaf listener** (`TableBeat.deaf`: two ticks running brought news
  the listener hadn't): back to every 5 s / 3 s without `beat`, until the
  listener brings something again.
- **Hello**: every 10 min, with `beat: 600` on the hello; the referee
  keeps it on the device and adds the difference to every "seen lately"
  window (`Outbox.slackOf`: friends' online, turn pushes, "playing on
  your other device", the mod desk's online list and the sweep's "in
  use"). Going away and coming back are still said at once, so only an
  app that dies without a word looks online for longer (12 min, was 4).
  A 1.12 app watching its own other device (`MyDevices`) still uses
  4 min: it may think a 2.0 device has left when it has only been idle.

Measured (`stall_test`, two people at a table, three minutes, ticks from
both phones): Blackjack 131 → 41; cash, people taking 6 s a turn, 77 →
31; steps as on time as before. Ceilings: `server/test/cost_test.dart`
("the slow way"), `server/test/beat_test.dart`, `test/online/beat_test.dart`.

## Leaving a party game

The referee's rules (`Referee._leave`, `decide`, `rejoin`, `endMatch`,
`claimTimeout`, `TourneyGame._deserted`) and what home shows
(`PartyGameCard`). Turn games are everything but the tournament.

```mermaid
flowchart TD
  A[Someone leaves a live party game] --> T{Tournament?}
  T -- yes --> S[They sit out for good: hands fold, blinds eat the chips, still paid by place]
  S --> D{Any person still in with chips?}
  D -- no --> F[Plays itself out at once: places, prizes, over]
  D -- yes --> P[Plays on; Rejoin any time deals them in again]
  T -- no --> O{One on one, no bots?}
  O -- yes --> W[The other wins]
  O -- no --> L{People still playing}
  L -- "1 or 0" --> E[Game ends: stakes back for those still in]
  L -- "2 or more" --> H[Paused: the host picks Bring in a bot or End]
  H -- "host left" --> N[Next person playing becomes host and picks]
  H -- "30 s, no answer" --> B[Any phone brings in the bot]
  H -- bot --> B
  H -- end --> E
  B --> R[Leaver can Rejoin any time while live: the bot gets up]
  X[Host taps End it, any time, seated or not] --> E
```

| Case | What happens | Home for the leaver | Test |
|---|---|---|---|
| One on one, no bots, one leaves | The other wins | Card gone | `referee_test` forfeit |
| Leaves, one person (or none) still in | Ends, stakes back for those in | Card gone | `lobby_test` two leave |
| Leaves, 2+ people still in | Paused 30 s for the host: bot or end | You left: Rejoin | `lobby_test` pause, bot, 30 s |
| The host leaves | Next person playing is host and decides | You left: Rejoin | `lobby_test` crown |
| Leaver comes back | Seat as it stands, bot gets up, stake back in | Back to it | `lobby_test` rejoin ×3 |
| Host ends it (seated or not) | Over for everyone, stakes back for those in | Card gone | `lobby_test` end ×2 |
| Phone quiet 2 turns, seen lately | Away stand-in bot until its next move | Back to it | `presence_test` |
| Phone quiet 2 turns, not seen lately | Counts as leaving (the rows above) | You left: Rejoin | `referee_test` time runs out |
| Not now / hidden tab / idle | Stand-in bot (`away`) until back | Back to it | `presence_test` |
| Tournament: leaves | Sits out for good, paid by place; Rejoin deals in | You left: Rejoin | `tourney_test` leaving |
| Tournament: out of chips (left or not) | Watches with the hole cam | You're out: Watch | `tourney_online_test` |
| Tournament: no person still in | `finishFast`, over at once | Card gone | `tourney_test` nobody still playing |
| Tournament: host ends it (even sitting out) | In the money: places as the chips stand; before it: buy-ins back | Card gone | `tourney_test` host ends |
| Joined the party after it started | Watches it live (hands face down), plays the next one | "X and Y are playing: watch it live": Watch | `watch_test`, `party_game_card_test` |
| Nobody moves for an hour | The sweep ends it (a new start replaces one 30 min stale) | Card gone | `lobby_test` abandoned |

## Store and safety (1.13)

What the stores ask for, and the gaps the release research found. Each
has a switch; the ones in `config/features` flip from the moderator desk
(Admin > Switches) without a build.

| What | Where | Switch | Cost |
|---|---|---|---|
| Delete my data: `POST /v1/me/delete` wipes the player, wallet, friends (both ways), profile, devices, reports sent, the sign-in; a tombstone `deleted/{uid}` (30 days) stops another device recreating them (hello / restore / wallet answer 410, the device starts afresh) | `me_delete.dart`, `auth_eraser.dart`; app `your_data.dart`, `Social.deleteMe` | none (a store rule) | one-off: ~10 reads, ~10 writes + a query for reports |
| Block: `POST /v1/block {uid, on}` on the blocker's `players/{uid}.blocked`; a blocked player can't join their party or add them; shared tables mask them (`Blocks.masked`) | `blocks.dart`; app `core/online/blocks.dart`, `report.dart`, `blocked_players.dart` | none | join: members' player docs (one read each, new joins only) |
| 18 or over + terms, one tap, once a device (answer never leaves it) | `home/first_step.dart`, `core/legal.dart` | `Legal.askAge`, `Legal.ageRetry` | none |
| Shared tables switch (`config/features.sharedTables`, default open): closed, lobbies show your own tables and sits answer 403 | `features.dart`; app `core/online/features.dart` | desk | lobby closed: 1 read; config re-read every 60 s an instance |
| Update gate: `minVersion` (blocking "Update Duel"), `latestVersion` (a nudge a day); both unset by default; apps hear in hello's answer | `features.dart`; app `home/update_gate.dart` | desk | none |
| Wallet bounds: first carry <= 100,000; a report gains <= max(100,000, 10x the day's high); a day <= max(500,000, 50x); 30 reports a minute; over: cut and flagged (`wallets/{uid}.flag`), never refused | `wallet_caps.dart` | `WalletCaps.enforce` | none (same read and write) |
| A suspension follows the device: `sus.devices` (install ids); a new uid's hello from one inherits it (`from`); lifting lifts the family | `device_hold.dart` | `DeviceHold.on` | hello: none; inheriting: 2 reads, 2 writes once |
| Error beacon: `POST /v1/oops` -> `oops/{hash}` (count, versions, 14 days, no uid); the referee's own 500s too; desk Admin > Errors | `oops.dart`; app `core/debug/oops.dart`, `mod_oops.dart` | Settings > Send error reports | a report: 1 read, 1 write; the desk: up to 30 reads an Admin refresh |
| Call speed: 240 at once, 4 a second a player, per instance; over: 429 | `rate_limit.dart` (`api(rate:)`) | `RateLimit.on` | none |
| Helper text past the name screen (score names, notes, spinner choices, teams) | `text_screen.dart` | `TextScreen.on` | none |
| A new report notifies moderators' devices (once per 10 min an instance) | `mod_ping.dart` | `ModPing.on` | mods list: 1 query per 10 min at most; an inbox write a moderator |
| One error past 20 in an hour (1.14) notifies moderators' devices: once per error per 6 h, 3 a day (`oops/{hash}.recent` / `told`, `sweeps/oops`); the referee's own errors are all counted, written at the 1st, 2nd, 4th, 8th… | `ErrorPing` in `mod_ping.dart`, `Oopses._ownDue` | `ErrorPing.on` | none until it passes; the one that tells: 2 reads, 2 writes more + mods list + an inbox write a moderator |
| `POST /v1/sweep` needs a sign-in; the client-writable `users/{uid}` rule is gone | `api.dart`, `firestore.rules` | | |
| The store's own rating window after a win with friends (5th game on; three times at most, 120 days apart); never on web | `account/rate_moment.dart`, `home/rate_window.dart` | `RateMoment.on` | none |

### How launch is going (1.14)

The desk's Launch tab (`features/moderator/mod_numbers.dart`; `POST
/v1/mod/numbers`) over `numbers/days`: plain daily counts, 90 days in one
document, no ids. `server/lib/src/numbers.dart` defines every count.

- A new player's `players/{uid}.steps` (a bit per step, two weeks) makes
  each step count once, on the day they were new. It only changes in
  writes that happen anyway: `hello`, `_inParty`, `leaveParty`, `endParty`
  (all through `_follow`).
- A finished game reaches the marker through `parties/{id}.finished`
  (written with the tally when a game ends, read by the next hello), so a
  game's end never touches `players/`. An app that dies between the game
  and its next hello, with the party closed meanwhile, is missed.
- An invited newcomer joins **before** their first hello: that hello finds
  the party from this instance's memory (`_joinedEarly`) or its own
  `doing`.
- Counts are added after the commit (`Outbox.after`; without an `Outbox`
  nothing is counted), wait in memory and are saved on the first call
  after 5 minutes (`saveNumbers`, 1 read + 1 write), on SIGTERM
  (`bin/server.dart`), and before the desk reads them. A crash loses what
  was waiting.
- The deploy's live check plays one Four in a Row, which is counted as a
  game (its players never say hello, so not as people).

**Seed-dealt hands** are gone (1.14): see "Hidden cards" below.

## Hidden cards (1.14)

Crazy Eights, Go Fish, Spades, Hearts and Blitz: no phone is told a card its
player may not see. (Before, `state.seed` was in the match doc and every
phone replayed the whole deck.) Poker, blackjack, BS and the dice games
already worked that way; `server/test/veil_test.dart` checks that no
online game's seed can be read.

| Where | What | Who reads it |
|---|---|---|
| `secrets/{id}` | the whole state with the `seed` (`wideSeed`, 62 bits, as for every game since 1.14) | the referee |
| `matches/{id}.state` | `v: 2`, dealer, order, `open` (the deal's notes), the move log with each move's notes | the party |
| `matches/{id}/hands/{uid}` | `cards`: every card you were ever given face down, in order; two-handed Spades begun before 1.15: `offer`, the card you're being shown (since then 13 are dealt, `dealt: true` in the state) | you |

- **Notes** on a logged move (`packages/duel_engine/lib/veil.dart`,
  only the referee writes them; a client's are dropped): `up`: cards it
  turned face up, in order; `say`: numbers everyone may know (how many
  were handed over in Go Fish…); `to`: `{seat: count}` given face down.
- **One engine, two uses.** With `Veil.referee()` it deals from the seed
  and writes the notes; with `Veil.phone(me:)` it plays the same moves
  from the notes and your `cards`, everything else is
  `PlayingCard.hidden`. No veil (bot games): as ever.
- **On the phone** `OnlineLink`: `newVeil()`, `took(m)`, `next()` holds a
  move back until your cards for it are here, `ask(move)` sends a move
  only the referee can finish (it comes back in the log), `dealt` keeps
  the table's spinner until your first hand has come. A call's answer
  carries your own cards when they changed (`mine`), so a dead listener
  doesn't stop you; still short after 2 s, it asks again.
- **The seed never comes out**, the end included: recaps use what was
  played.
- **Versions**: `PartyPresence.gameSince` has the four at 1.14.0: an older
  app can't start, join a rematch of, or join a party in the middle of
  one (409, "update from the store"). A match without `v` (dealt before
  the deploy) is played on the old way to its end, by old and new apps.
- **Tests**: `server/test/veil_test.dart` (whole games: everything each
  person and a watcher could read is searched for every hidden card),
  `veil_gate_test.dart`, `test/online/hidden_cards_online_test.dart`.

## Play Games and Game Center

Backing a player up, achievements, friends who play there too. Hidden until
`GamesConfig` (`lib/core/games/games_config.dart`) and
`res/values/games.xml` are filled in and the referee has its settings
(docs/RELEASE.md section 6). The browser has neither service.

- **Who's asking.** `POST /v1/games/look {proof}`: the referee checks the
  proof (`games_proof.dart`: Google's one-time server auth code, or Apple's
  signature) and answers a **ticket** (`tickets/{id}`, 10 minutes, only for
  the uid that asked) plus the player backed up there, if any. Google's code
  works once, so everything after goes by the ticket: `keep` (tie this
  player), `claim` (have the other back: a device joins it, as `linkClaim`),
  `friends/add {uid, ticket}`.
- **What's kept** (`backup.dart`): `backups/{link}` {uid} and
  `players/{uid}.games` {service: link}; `link` = a hash of service + id,
  never the id. One person there, one player here. Never merge two players or
  add up their pips. Gone with `me/delete` and `_forget`; a backed-up player
  isn't swept as a one-time visitor.
- **App:** `Social.gamer` (`GamerLink`) over a `GamesHub` (`PluginHub`: the
  `games_services` plugin; `NoHub`; tests: `FakeHub`). On or off is the
  player document's word (`MyDevices.backedUpWith`), so every device agrees.
  Screens: `lib/features/friends/backup.dart` (Settings, the welcome screen's
  "Welcome back", home's one-time offer after five games, Friends).
- **Quiet on Android, asked on iPhone:** Play Games signs in by itself as the
  app starts, so the welcome screen can look unasked; Game Center's first ask
  puts up its own screen, so only on a tap (`GamesHub.quiet`).
- **Achievements** (`store_achievements.dart`): Duel to the service, never
  back, worked out from the account; only to the person who backed up this
  player on this device (`GamerMemory.who`), each once; earlier ones go the
  first time. A change to the list is a change in both stores; a published one
  can't be deleted there. The icons are drawn by
  `test/friends/store_achievements_test.dart`.
- **Friends** (Android): the referee reads the Play Games list itself with the
  person's code (so nobody can send in a made-up list) and never stores it.
  Google allows 30 days at most, and only for finding friends.
- **Google's terms:** the switch has to say results show in the Play Games
  profile; never show a Google name or id to other players.
