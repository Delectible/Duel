# Duel — notes for Claude

Read this first. Duel is a platform for card games: mostly online against
another player on the app, sometimes against a bot. Built on the same
build and release pipeline as Luca's other app, Darkroom
(github.com/Delectible/Darkroom).

**Online plan: `docs/ONLINE.md`** (Firebase + a Dart referee on Cloud Run;
decisions and phased roadmap). **The user story is in `docs/VISION.md`**: one-on-one card / table games
with a friend (or a bot), connect once into a party and move between games
together, GamePigeon-easy. Let it guide design and development choices.
**Lessons from past sessions: `docs/LESSONS.md`** (read it too).

## The person and how we work

- Owner: Luca. Keep replies short and plain.
- For big revisions, ask clarifying questions first, then implement.
- Keep changes focused, don't gold-plate.
- **Batch workflow (differs from Darkroom):** we work out the details
  together, Claude writes the code, and changes collect until Luca says
  **"push to main"**. Only then does it all go to `main` together, which
  makes one build. Never push to `main` without that.
  - Meanwhile commit to the session's work branch (not `main`) and push it
    as a backup: containers are ephemeral, and only `main` pushes build.
  - **Testing happens on push** (as in Darkroom), to save time: while
    working, run `flutter analyze` and only the tests for what you're
    changing (or none); don't run the full `flutter test` suite locally.
    The full suite runs in CI on every push to `main` (the `check` job);
    if it fails, fix it and push again. Screenshots (`SHOTS=dir`) of the
    screens you changed are still worth a look, light and dark.
  - On "push to main": fast-forward or merge the work branch into `main`,
    push, and report what went in.
- After every push to `main` that builds, wait for the run; once its `play` job has
  uploaded, wait ~2 more minutes, then send Luca a push notification
  (PushNotification) that the build is on Google Play: version, build
  number, one-line what's new. If the build or the upload fails, notify
  that instead.
- **Versions:** bump the middle number (x.**Y**.0) when a change would
  hinder playing online between the old and new app (rules, online
  protocol, what phones replay); the last number for anything else. A
  newer x.Y in your party makes the app say "Update Duel?" (Update /
  Ignore; never blocks): `AppInfo.behind`, the party's `versions`,
  `PartyService.newerVersion`, `features/party/version_notice.dart`
  (shown from home's `_MatchWatcher`).
- Every batch with user-visible changes: bump `version` in `pubspec.yaml`
  once per batch (raise the `+build` number too) and `AppInfo.version` to
  match (a test checks), set `AppInfo.latest` in `lib/core/app_info.dart`
  to the batch's changes in plain words (it's Play's "What's new"), and when a main idea lands add a
  few-word bullet to the newest `AppInfo.revisions` entry (About shows
  them as bullets; keep them short).
- **Open threads** (see `docs/CHANGELOG.md` for detail): store prices,
  set prizes and daily challenge rewards are first guesses (owned items
  are on the phone only, not synced); Tournament and
  Boss Tables are bots only (friends later); Blackjack table limits are a
  first guess; Blackjack online tables' rules are a first guess; cash stakes / unlocks, boss
  stakes / quirks and tournament buy-ins are first guesses Luca may
  change; bot-game payout rates (`Account.winnings` 0.6 / 1.25 / 1.75),
  feat rewards and the daily streak ladder (`streakRewards`) are first
  guesses; Play's Data safety form still needs the online pips balance
  (App activity > Other actions) and User IDs as required; the release
  checklist artifact is https://claude.ai/artifact/7PNefZJjcrAfAidT5CV1c1
  (db collection `items`; Luca's standing OK: tick, add and update items
  whenever work lands or new to-dos come up, no need to ask).
- **Release roadmap:** `docs/RELEASE.md` is the checklist to the public
  Play / App Store release, including the one-time Play Console setup;
  tick items as they land.
- **Change log:** `docs/CHANGELOG.md` tracks every requested change by item
  number. Mark items `[~]` when starting and `[x] → version · date · commit`
  when they land; add new requests there.

## Build & release pipeline

- Pushes to `main` only on Luca's "push to main" (see the batch workflow
  above). Don't push half-done work to `main`.
- Push to `main` → `.github/workflows/build-apk.yml` runs `flutter analyze` + `flutter
  test`, builds `Duel-N.apk`, `Duel-N.aab` and an unsigned `Duel-N.ipa`, and
  publishes them under **Releases** (`build-N`). Other branches don't
  build on push; started by hand from the Actions tab they build as a
  pre-release (no Play upload). Nothing is published unless the checks pass
  and the `launch` job has opened the release APK on an emulator ("Duel:
  first frame" in its log; keep that line in `main.dart`).
- iOS build runs on a macOS runner. The repo is public, so it runs on every
  build (on a private repo it would only run with `[ios]` in the commit
  message or when started by hand: Mac minutes cost 10x). The .ipa is
  unsigned apart from an ad-hoc signature (Sideloadly's signer fails on
  never-signed binaries); Luca signs and installs it with Sideloadly + a
  free Apple ID (expires every 7 days). On `main`, once the App Store
  Connect secrets exist (APPSTORE_KEY_ID, APPSTORE_ISSUER_ID, APPSTORE_KEY =
  the .p8 text, Admin role; APPLE_TEAM_ID), the same job archives unsigned
  and the export signs for the App Store (`-allowProvisioningUpdates` + the
  API key, cloud-managed cert; iPhone and iPad) and uploads to TestFlight;
  CFBundleVersion = run number. Without the secrets it just says so.
  Firebase's prebuilt frameworks arrive signed by Google: their signatures
  are stripped from the archive before the export, or Apple rejects the
  upload (90035); frameworks without a dSYM get one from `dsymutil` (so
  the symbol upload has no gaps). Started by hand with `testflight` ticked, a branch build
  uploads to TestFlight too.
- **iOS SDK deadline: April 2027.** App Store Connect will only take builds
  made with the iOS 27 SDK (Xcode 27) or later (Apple's ITMS-90725 warning
  on build 41, made with iOS 26.5). The `ios` job picks the newest Xcode
  release on the runner on purpose (step "Pick Xcode") and warns while the
  SDK is under 27; once a runner image with Xcode 27 exists, make sure the
  job runs on it (change `runs-on` if `macos-latest` lags).
- iOS: deployment target 15.0 (patched into the generated Xcode project by
  CI). **No Podfile**: plugins must be Swift Packages; adding a Podfile
  makes Flutter run CocoaPods and the build dies with "sandbox is not in
  sync with the Podfile.lock". `ios/` holds only Info.plist and the AppIcon
  set; CI generates the rest (AppDelegate, SceneDelegate, Xcode project).
- `android/` and `ios/` only contain the files we customised. CI runs
  `flutter create --org com.dingo --project-name duel --platforms android .`
  (and `ios`) to fill in the rest (it never overwrites existing files),
  then restores `pubspec.lock` (`flutter create` upgrades packages; that
  once shipped a broken plugin) and runs `flutter pub get
  --enforce-lockfile`. `android-smoke.yml` (by hand) launches main's and a
  branch's release APK on an emulator and saves the logs.
  Don't delete `AndroidManifest.xml`, `android/app/build.gradle.kts` or
  `MainActivity.kt`. Locally, run the same command (`--platforms
  android,ios`) before `flutter run`; don't commit what it generates.
- `applicationId` / `namespace` = `com.dingo.duel` (the id registered on
  Google Play; can never change); must match the package of
  `MainActivity.kt`. iOS bundle id is the same.
- **Google Play**: the `play` job in the workflow uploads every `main`
  build's .aab to **internal testing** (secret `PLAY_SERVICE_ACCOUNT_JSON`,
  Darkroom's service account; repo variable `PLAY_RELEASE_STATUS`, default
  `completed`). Play's "What's new" = version + **`AppInfo.latest`**
  (`tool/play/whats_new.py`). Without the secret the job just says so.
  **Closed testing** (other testers, Google Group
  darkroom-closed-testing@googlegroups.com, opt-in at
  https://play.google.com/apps/testing/com.dingo.duel) is the slow path:
  the `promote-closed.yml` workflow (Actions tab, run by hand, optional
  build number) promotes a build already on internal testing to the closed
  track (`alpha`), which Play reviews. The same run sends that build to
  TestFlight's external group "Friends" and submits it for Apple's beta
  review (`tool/testflight/external.py`, App Store Connect API key).
  The store listing (title, descriptions, icon, feature graphic) lives in
  `fastlane/metadata/android/en-AU/`; `play-listing.yml` publishes it when
  it changes (fastlane supply, same service account). Icon and feature
  graphic come from `tool/icon/make_icons.py` (the ghost: white, scanlines,
  RGB split on near-black, Darkroom's treatment; spade glints in its eyes). Privacy
  policy for the listing: `docs/PRIVACY.md` — update it (and Play's Data
  safety form) whenever what the app collects changes.
- Release builds are signed with Luca's **private upload key** (alias
  `upload`), which CI decodes from the repo secrets `ANDROID_KEYSTORE_BASE64`
  and `ANDROID_KEYSTORE_PASSWORD`. **Never commit it.** Without the secrets
  (local builds) they fall back to the public test key
  (`android/app/duel-test.jks`, password `duel-test`), which won't install over
  a private-key build. versionCode = CI run number (the `+N` in pubspec is
  only for local builds). Play App Signing: once installed from Play, the
  phone only takes updates from Play.
- CI pins Flutter to 3.47.8 (`flutter-version` in every workflow): 3.50
  deprecates `package:flutter/material.dart` and won't resolve our
  lockfile, so moving up is its own change (bump the pin, `pub get`,
  migrate imports).
- Checks: `flutter analyze` and `flutter test`. If the session has no
  Flutter SDK, just push and read the GitHub Actions result.
  `pubspec.lock` is committed.

## Stack

Flutter stable (≥ 3.47, Dart ≥ 3.12), Material 3. Packages: `shared_preferences`
(saves the account), `audioplayers` (sounds), `just_audio` +
`audio_session` (music), `url_launcher` (the store), `wakelock_plus`
(`ScreenAwake` / `KeepAwake` in `core/session/screen_awake.dart`: the
screen stays on in live online games and at shared tables; started in
main, a no-op in tests) and Firebase (`firebase_core`, `firebase_auth`, `cloud_firestore`), all SPM on iOS.
State is ChangeNotifier + InheritedNotifier. Font: Fredoka (assets/fonts, OFL), static
weights cut from the variable font.

## Online (plan and Luca's setup steps: `docs/ONLINE.md`)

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
- Friend mode: `features/party/party_screen.dart` (start / join by code,
  members, crown on the host). The host's Play! in the preview calls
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
  (`PausedCard`; any phone brings in the bot after 30 s). Leavers see Game
  In Progress (preview) / Rejoin (`NowPlaying` on the party screen); the
  stake they lost comes back (`Account.leftGame` / `takeBack`). One live
  game per party; the host can end it (`endMatch`). The watcher only opens
  a game for `party.inGame`.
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
  when overdue, rejoin an away seat; a finished game whose party has gone
  quiet asks the party, which follows its next game); moves resent on
  network drops (~90 s) while the version stands; a left seat can't move
  (your other device shows `LeftCard`: Rejoin); background calls are
  `quiet`; `party.trouble` shows `ReconnectingBar`. Tests:
  `test/online/robust_test.dart` (`FakeServer.cut` / `stalled` /
  `loseAnswers`).
- One seat at a time (`core/session/seats.dart` `Seats` / `SeatHolder`,
  `features/party/party_call.dart`): a party game starting while you're at
  a table or a bot game rings `PartyCall` (Join gets up properly; Not now
  or 20 s = `POST /v1/matches/<id>/away`, a bot keeps your seat);
  `takeSeat` / `leaveOtherTable` ask "Leave X to play Y?" (online shared
  tables); a game without the party (bot games, lounge tournament / boss,
  local cash / Blackjack tables) asks "Start a game without your party?"
  and leaves it (`playWithoutParty`; Bots / Friend is only the bar's
  view); the referee
  refuses a second table seat (`_oneSeat`); lobbies return `elsewhere`.
  `Account.seatedAt` reopens your cash / Blackjack table on launch.
- Card games online (Crazy Eights, Go Fish, Spades, Blitz): server
  `card_games.dart` (`SeededCardGame`: seed + dealer + `order` + move log
  `{p, kind, …}`, replayed through the engine; Spades: `wants` → `pairUp`
  → `order`, next hand dealt by itself; Blitz: `blitzMoveToJson` /
  `FromJson`, and the phone's engine gets `origin` (its turned-round
  seat 0) so deals, wars and knockouts run in the server's seat order). App: `core/online/online_link.dart`
  (`OnlineLink`: rotation `local`/`pos`, `next()` / `send()`, clock claim;
  `OnlineGameFrame`: stake, pause card, ended card, fresh table per match)
  and each controller's `link` (plays the next logged move where a bot
  would decide). Party `mode` (`host` / `vote` / `first`), `Referee.vote`.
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
  Matches are written with `_save` (pays out the pot); wallets never
  expire.
  **The sweep** (`ModDesk.sweep`, at most hourly via `sweeps/last`; no
  scheduler: `maybeSweep` rides on phones' `/v1/hello` and the mod desk,
  `POST /v1/sweep` too): games with no move for an hour end, parties
  untouched for an hour close (kept while a member is on its screen or in
  its game: `_inUse`), with their `boards/` and `deck/`; shared tables
  with people caught up (`tidyCashTables` / `tidyBjTables`: those gone
  5 min stood up); cash-table cards
  of people who've gone (`forgetCashHands`; leaving deletes them too). TTL
  groups (online.yml): matches, secrets, hands, parties, codes, transfers,
  links, limits, boards, deck, deckSecrets, inbox, modlog (90 days).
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
  shared by overview and parties); `ModMore` folds the less-used bits;
  lists through `Browser` (`browse.dart`, 50 a page, counts by
  aggregation); usage (`usage.dart`) from Cloud Monitoring, else the
  referee's own counts (`ServerStats` + `CountingStore`, "Estimates") vs
  `FreeTier`. Actions in `moderation.dart` (part of the referee): end
  party / match, kick, stand up, reset table, wallet, forget unnamed
  players (`ModDesk._forgetUnnamed`), remove one player (`forgetPlayer`;
  the player sheet also lists their devices), notice
  (`config/notice`, public read: `NoticeBanner` on home; `paused` makes
  `_modGate` refuse new matches and seats). App: `ModController` over a
  `ModApi` (tests: a fake), refresh every 30 s while open.
- Players, friends, push (no accounts, ever: anonymous uids). Referee
  `players.dart` / `friends.dart` (parts of referee.dart), routes in
  `social_api.dart`: `POST /v1/hello` (never before the welcome screen is done:
  `Account.newPlayer`; name, face, version, platform,
  label, doing, away, installId, fcm, restoreKey once) updates this
  install's entry in `players/{uid}.devices` (writes only on a change or
  when its `seen` is ≥ 100 s old; present = any device not away and seen
  < 4 min: `Outbox.present`), answers `friendCode` and `owner` (false:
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
  (`PendingInvite`, Join); `openInvite` refuses one older than 5 min. `players/{uid}.party` (set on create / join, checked by hello)
  lets a player's other devices `adopt` their party; devices keep their
  own `doing` (`standAside` skips when another device plays the match). App: `identity.dart`
  (`IdentityBackend`: restore on a changed uid, `PrefsIdentityStore`;
  Android Auto Backup keeps `FlutterSharedPreferences.xml`), `social.dart`
  (`Social.of(party)`: hello on launch / away / `Doing` changes /
  2 min heartbeat, `linkOut` / `linkIn` / `devices` / `removeDevice`,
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
  = the installId; `here/{table}` keeps `uid:device` too), so one device
  stepping away (`tick {away}`, `/away {idle, device}`) never sits you out
  or brings in a bot while another is still there. The referee notes
  where you sit on `players/{uid}.at` {kind: cash|bj, id, name}, only when
  it changes (`_putCash` / `_bjPut` → `Presence._noteSeats`; a cash seat
  `leaving` counts as gone, and doesn't block sitting elsewhere), and
  clears `players/{uid}.party` on leaving the party. App: `MyDevices`
  (`core/online/devices.dart`, `Social.mine`: follows `players/{uid}`;
  `others` = your other devices in the app (seen < 4 min, not away) with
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
- `firebase/`: `firestore.rules` (+ emulator config). Test locally from
  `firebase/`: `firebase emulators:exec --only firestore --project
  demo-duel "cd ../server && dart test"`.
- `.github/workflows/online.yml`: checks server/ (analyze, format, tests on
  the emulator, image build) on every push touching it; on `main` also
  deploys the rules and the referee (Cloud Run, us-east4) if
  secret `GCP_DEPLOY_KEY` and variable `FIREBASE_PROJECT` exist (made by
  `tool/online/setup_gcp.sh`). Server-only changes don't build the app.

## Browser version (`docs/WEB.md`)

- https://duel.darkroomcamera.app (Cloudflare Pages, project `duel`): the
  same app built for the web. `web/` holds only our files (index with the
  yellow loading screen, `flutter_bootstrap.js` without a service worker,
  manifest, icons from `make_icons.py`, `_headers`, `_redirects`,
  `.well-known/assetlinks.json`); CI's `web` job (build-apk.yml, main only,
  after `check`, the release doesn't wait) builds it with `--wasm` (skwasm;
  `_headers` sets COOP / COEP credentialless so it gets its own thread;
  the JS build is the fallback) and deploys it with
  wrangler when `CLOUDFLARE_API_TOKEN` / `CLOUDFLARE_ACCOUNT_ID` exist.
- `kIsWeb` guards the phone-only bits: method channels, push (`NoPush`);
  the debug menu works there too (`WebInfo`: user agent, isolation,
  reload); `FirebaseConfig.web` null =
  offline in the browser. No isolates there: Four in a Row's bot uses
  `RowBot.decideSliced` (the same move, yielding every few ms). **JS ints:**
  shifts and `&` are 32-bit on the web (`1 << 40` is 0): write big
  constants as literals and hash seeds with `fnv1a32`
  (`duel_engine/hash.dart`). Sound: Web Audio (`web_sfx_web.dart`),
  unlocked by the first tap or key; music off for new players there.
  Home shows `GetTheApp` in the browser; Escape goes back (main.dart).
- Friend links `/f/CODE` (`FriendLink`, same file as `JoinLink`; friend
  code Share / Copy send it): `JoinLinkWatcher` adds them (`addByCode`).
- Browser specifics: Firestore long polling and sign-in in local storage
  (`Online.start`); one tab at a time (`WebPage.guardTabs` /
  `elsewhere`: older tabs show `OtherTab`, `PrefsStore` stops saving);
  web push (`web/firebase-messaging-sw.js`, Firebase JS 13.0.0 like the
  plugins; `FcmPush.token` only once allowed; `WebPushButton` in
  Settings; FCM `webpush.fcm_options.link` = the join link).
- Desktop (`core/web/desktop.dart`, `core/theme/context_menu.dart`):
  `.clickable` / `.lifts` / `.tileLift` on tap `GestureDetector`s (hand
  cursor, hover lift; always wrapped, so toggling `onTap` keeps the tree),
  `ContextMenuRegion` for right-click menus (the browser's is off on the
  web), `GameKeys` per game screen (one per screen: it autofocuses; plain
  keys only, not while typing), `Desktop.keyTip` (key hints in tooltips,
  desktop browsers only), `MouseDragScroll` for sideways lists,
  `WheelStep`. `ToonButton`: Tab / Enter / Space, right click = its
  `onLongPress`. Debug menu: hold About in Settings 5 s, or right-click
  it twice on desktop (`DebugDoor`). index.html: Ctrl + wheel zooms the
  page, no overscroll / selection, `beforeinstallprompt` kept for
  `WebPage.install`; the tab title follows `Doing` (`tabTitle`).
- Join links `/j/CODE`: `JoinLink` (`core/online/join_link.dart`; Share +
  QR on the party screen), `JoinLinkWatcher` under the welcome screen joins
  via `openInvite`; Android App Links in `AndroidManifest.xml` (Flutter
  deep linking hands the path over as a route); `assetlinks.json` needs
  Play's app signing SHA-256 (in). Referee CORS: `server/lib/src/cors.dart`.

## App layout

- **Game rules and bots** live in `packages/duel_engine/` (pure Dart path
  package, no Flutter: `cards.dart`, `difficulty.dart`, `<game>/…`), shared
  by the app and the online referee (`server/`). Below, a game's
  `engine/x.dart` means `packages/duel_engine/lib/<game>/x.dart`; import it
  as `package:duel_engine/<game>/x.dart`. Never import Flutter there.

- `lib/main.dart`: `DuelApp` (loads the `Account`, applies light / dark,
  `AccountScope` + `PlaySetupScope`).
- `lib/core/account/`: `Account` (name, avatar, pips balance (may go
  negative: debt; synced with the server's wallet, see Online), currency display, theme, per-game stats; saved by
  `PrefsStore`), `stake.dart` (`StakeTicket`: the stake is taken at Play!
  and settled once per game; `StakeBadge`, `StakeResult`, `confirmLeave`
  forfeits). Win = stake back + stake x opponents x difficulty rate (0.6 / 1.25 / 1.75).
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
  cards show it (`GameOverCard(recap:)`, or `EndCardBody` in a custom card:
  beside the result on its side) via `RecapBoard`, which writes it to the
  `Account.notebook` once (`recordGame`: your record and streaks, everyone
  you've met by name with their traits summed, feats). `showLeaderboard`
  (end card and the preview; `GameInfo.notes`). Daily streak:
  `Notebook.checkIn` / `Account.dailyCheckIn`, `features/home/daily_streak.dart`
  (real app only). Hold'em records from `GameSummary` (`RecordGame`,
  `poker_notes.dart` maps `PlayerReads` to traits).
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
  Relaunch / refresh: home's `_backToParty` (party screen via
  `Account.partyScreen`, Friend mode), `_backToTable` (`seatedAt`), and
  the watcher reopens the party's game.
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
- `lib/features/profile/`, `lib/features/settings/`, `lib/features/store/`:
  the buttons atop home (Profile, Store, Settings).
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
  Listen is on). Settings' music is a drop-down (`_MusicPicker`, a
  `MenuAnchor`, `Key('music menu')`, items `'music <name>'`); locked
  tracks open the Store.
- `lib/core/sound/sound.dart`: `Sound.play(Sfx.x)` / `later` / `deal(n,
  gapMs)` (match the game's deal animation; each recording has a `_Pool`
  of players loaded once, stopped and replayed: low-latency players never
  hear a sound end)
  (audioplayers, SPM on iOS; mp3s in `assets/sounds/`: Kenney CC0 plus
  our own synthesized wins / losses / turn / tension / clash, made by
  `tool/sounds/synth_round*.py`, see `CREDITS.txt`). Silent
  until `Sound.start()` in main(), so tests stay quiet; Android: game
  usage on the media volume, no audio focus (mixes with Spotify); iOS:
  ambient (mixes, silent switch); `Account.sound` /
  `volume` in Settings. `ToonButton` ticks by itself; games call it from
  their controllers (wins / losses: small = a hand, medium = a big pot,
  big = the game). `Music` in the same file: one `Track` on a loop
  through just_audio (`LoopMode.one`; ExoPlayer / AVQueuePlayer loop
  gaplessly; it leaves the audio session alone: no interruptions handling,
  no Android attributes, no session activation, so audioplayers' settings
  stand), `Music.asset(t)` = `assets/music/music_<name>.m4a`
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
  via `CADisableMinimumFrameDurationOnPhone`. Debug menu: hold About in
  Settings 5 s, or right-click it twice on desktop (`core/debug/perf.dart`:
  `DebugDoor`, `Perf` switches, `PerfOverlay`
  frame-rate badge, frame graphs, offscreen-layer checkerboard, screen
  info, smoothness test; device info, Ping server, Log and Copy report
  from `core/debug/diagnostics.dart` (`Diagnostics`: recent debugPrint
  lines and errors, started in main)). Every frame redraws the whole
  screen in the browser (no raster cache), so: loops that run for
  minutes use `SlowTickerProviderStateMixin` (`core/theme/slow_ticker.dart`,
  30 ticks a second); a builder never switches between `child` and a
  wrapped child (it rebuilds the subtree each time; `HoverLift` keeps
  its transforms); no per-second `setState` for something not shown.
  `?perf` in the browser's address logs each frame's build / raster.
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
- `lib/core/cards/` (+ `duel_engine/cards.dart`): `PlayingCard` / `Deck` and `CardView` (suits are drawn
  paths; Fredoka has no suit glyphs; under 44 px wide, one suit only). Shared by every card game.
  **Hands always show suits alternating colour** (spades first, then red /
  black taking turns where the cards allow; never black, red, red, black):
  sort your hand with `sortBySuit` / `sortByRank` (`suitOrder`) from
  `duel_engine/cards.dart`, in every game, new ones too.
- **Launch:** `core/startup/launch_curtain.dart` (`LaunchCurtain` over the
  app from `DuelApp(curtain: true)` in main; `Startup.track` the start-up
  work it waits for; a deck riffles, the icon's ghost peeks out, then swooshes off leaving a fan of cards:
  `GhostMark` in `core/theme/ghost_mark.dart`, same grid as
  `tool/icon/make_icons.py`). Native launch screens are Duel's yellow
  (`android/.../res/values*/styles.xml`, `launch_colors.xml`,
  `drawable*/launch_background.xml`; `ios/Runner/Base.lproj/LaunchScreen.storyboard`).
- **Cash games**: engine `duel_engine/poker/cash.dart` (`CashStake`
  (blinds, 50–100 BB buy-ins, unlock = full buy-in, bot difficulty),
  `CashTableState` (six `CashSeat`s, JSON; `simulate` plays bots on in
  quick sums while no person sits), `CashGame` (a `SitAndGo` with fixed
  blinds, empty seats, `nextButton`)). Referee `server/lib/src/
  cash_tables.dart` (part of referee.dart, `CashTables` extension:
  `cash/{stake}` docs never expire, `cashSecrets/{stake}` seed,
  `cash/{stake}/hands/{uid}`; lobby / sit / move / tick / leave / topup /
  sitout (`CashSeat.outSince`: dealt out, folded on their turn, stood up
  after `cashAway`, 5 min) / say (an index into `cashChatLines`, kept in the
  doc's `said` without a version bump);
  real hands while a person sits, `_cashStep` / `_cashCatchUp` stand up
  people who've gone; **check-ins** (`server/lib/src/presence.dart`:
  phones at a cash or blackjack table tick with `here` every 5 s, sit with
  `checksIn`; moves count too; `here/{table}` docs): a phone quiet 15 s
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
  `LoungeScreen` (its own evening colours, `Lounge`; connection bar; the
  modes in `LoungeMode`: Sit & Go = the `holdem` game's preview, Cash
  Games = `CashLobbyScreen`, Tournament / Boss Tables = `LoungeModeScreen`
  with a `play` list (`lounge/lounge_play.dart`: `TournamentScreen`,
  `BossTablesScreen`, `openLoungeGame`, `ContinueLoungeGame`,
  `TrophyShelf`); record, trophies, rivals, achievements, tips).
  **Tournament and Boss Tables** (bots only): `ui/lounge_games.dart`
  (`Boss.ladder`: rival + `Quirk` + stake / multiple, quirk strength and
  memory weight rising up the ladder; `TournamentTier`; `memoryLine`),
  played on `PokerScreen.lounge(LoungeGame)`. Bosses: a `PokerController`
  with `boss` (seat 1). Tournaments: engine `duel_engine/poker/
  tournament.dart` (`Tournament`: 18 `Entrant`s, three tables,
  `playHand` for the other tables, `endRound` places, `balance` breaks /
  evens tables, you never move; `TournamentTable`) and
  `TournamentController` (part of `poker_controller.dart`: your table,
  turned round, reseated between hands). Saved after every hand
  (`afterHand` → `Account.saveLoungeGame`, `PokerController.snapshot` /
  `saved`); prizes via `StakeTicket.settlePrize`; `Account.bossesBeaten`,
  `tourneyRecord`, `freerollPlayed`. **Memory**: `PokerBot.memory`
  (`ReadMemory` in `reads.dart`, kept per name in `Account.memoryOf` /
  `remember`) is mixed into the table's read of you at `memoryWeight`
  (rivals by difficulty, bosses by rung). The `holdem` `GameInfo` ("Hold'em Sit & Go") stays
  in `games` (party lookups, online) but isn't on home's grid. Tests open
  games with `openFromHome` (`test/screens.dart`).
- `lib/games/catalog.dart`: the game picker's list (`GameInfo`: player
  range, tile art (`tile_art.dart`: a small painted scene per game, about
  84 x 64, scaled to the tile), sample `board` (`previews.dart`), `rules`, `minutes`
  per player count, `open`; null `open` = "Soon"; `blocked(setup)` says
  why Play! is off). Adding a game: its folder in `lib/games/` plus one
  entry here.
- `lib/features/preview/`: every game tile opens `GamePreviewScreen`
  (rules, time, sample board, Play! / Nevermind). Only Play! counts; in a
  party it will be the vote / pick, browsing never is.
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
  `coach.dart` (`coachTips`: "Improve your game" on the end-of-game board,
  `showCoach` in `table_stats.dart`).
  `dart run tool/poker/simulate.dart [n] [easy|normal|hard]` plays bot-only
  Sit & Gos for tuning.
- `lib/games/poker/ui/`: `PokerController` (paces the table: deals, bots
  think 2–10 s from their tempo (`hurry()` = Skip); `styles` hidden and
  random per bot; `reads`; `lineup`), collect, payout; `pace` 0.05 in tests;
  `talk` (bots' lines, `table_talk.dart`), `odds` when all in
  (`duel_engine/poker/odds.dart`), `bigWin`), `chips.dart` (`ChipPile`:
  3D chips by value), `table_view.dart` (seats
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
- `lib/games/spades/`: `engine/spades.dart` (two-handed draw or partners,
  bids incl. Nil, tricks, scoring with bags, events), `engine/spades_bot.dart`
  (`estimate` / `suggest` calibrated by `tool/spades/simulate.dart`);
  `ui/spades_controller.dart` (pacing, trick pause + sweep, commentary),
  `ui/spades_screen.dart` (`spadesGuide`). `GameInfo.choice` (play to
  150/250/500), `playerCounts` {2, 4}, `opponentsFor` (team stakes).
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
  record). `ui/bj_lobby.dart` (`BjLobby`: the casino floor in `Casino`
  colours, like the cash lobby: record, house rules sheet
  `showHouseRules`, table cards with who's sitting from `LocalBjTables`;
  bots only, built for shared tables later). `ui/bj_tables.dart`
  (`bjTables` limits + bot `difficulty`, open at the max bet, first on
  credit; `BjSitter`, `LocalBjTables`),
  Online (like cash tables): engine `blackjack/bj_tables.dart`
  (`BjTable` limits, bot difficulty and `onlineRules` per table (all pay
  3:2); shoes cut at 80–88%; `second_chance.dart`: after 4 losses in a row,
  half the time a deal that would lose by the book is burnt (local; online
  when you're the only person, `bjSecrets` `lost` per uid);
  `bjSeatCount`), referee `server/lib/src/bj_tables.dart` (`BjTables`
  extension: `bj/{table}` docs never expire, `bjSecrets/{table}` shoe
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
  `BjSession.betMade`); only the host has Rematch (`startsRematch`), guests'
  phones vote by themselves (`_goAlong`) and `GameOverCard(showAgain:
  false)`; `showdownGuide`); in Friend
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
  phone or scores only, undo by replaying steps). `GameInfo.companion`
  makes Play at home ask: helper or rules.
- **Tabletop** (`lib/features/tabletop/`, the button beside the Store):
  `TabletopScreen` (Tools: Score counter, then the tools in
  `tools/` (`TurnPicker`, `TeamPicker`, `DiceTray`, `FlipSpin` (`Coin3D`:
  layered faces + edge slices with perspective; `CoinToss`; `SpinWheel`),
  `CardDealer` (engine `duel_engine/deck_table/deck_table.dart`; party:
  referee `deck/{party}` + `deck/{party}/hands/{uid}`, `server/lib/src/
  decks.dart`, `POST /v1/deck/<party>`), `ChipBank` (`settleUp`)), Bank!'s
  helper; tools keep state in `Account.toolState`; any `GameInfo.tabletop`
  game is kept off home's grid (none now); Play at home: every guide). Score counter (`scorer/`): engine
  `duel_engine/scoreboard/scoreboard.dart` (`ScoreBoard`: players, a log
  of changes, settings; `apply(op, by:, host:)` checks rights: add
  yourself once, score your own (anyone's with `anyoneScores`), the host
  anything), `presets.dart` (`ScorePreset`s, `QuickScore`s,
  `spadesRound`), `ScorerController` (local: saved in
  `Account.scoreBoards`; shared: referee `boards/{party}` via
  `POST /v1/boards/<party>`, `server/lib/src/boards.dart`),
  `scorer_screen.dart` (`ScorerHome`, `ScorerSetup`, `ScorerScreen`:
  tiles or rounds table), `scorer_tools.dart` (keypad, dice, timer,
  history, round entry, Spades calculator).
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
- `lib/games/sunk/` (Sunk, our own push-your-luck game): engine
  `sunk/sunk.dart` (`SunkGame`: the sea, bags, Spare Air, Boo! / Hook /
  Cut Line / Map, run and haul bonuses, rounds to the target; `source` /
  `peekAt` let a phone replay from the referee's drawn cards) +
  `sunk_bot.dart` (`SunkBot`: risk vs gain, styles, aims, maps;
  `tool/sunk/simulate.dart`); referee `SunkOnline` in `party_games.dart`
  (public `taken`, the Map's card in `hands`); `ui/sunk_controller.dart`
  (bots here or the link; `GhostMood`), `ui/sunk_art.dart` (`Deep`
  colours, `SeaPainter`, `BubblesPainter`, `CaptainBoo`, `SunkCardView`,
  `TreasureToken`), `ui/sunk_screen.dart` (`sunkGuide`).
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
  who has never played cards; every game needs one.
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
