# Duel — notes for Claude

Duel is a platform for card and table games: mostly online with friends
in a party, sometimes against bots. Flutter app (Android, iOS, browser)
plus a Dart referee on Cloud Run over Firestore. Same build and release
pipeline as Luca's other app, Darkroom (github.com/Delectible/Darkroom).

## Read first, every session
- The **Development Method**, `docs/method/`, shared by all of Luca's
  projects, each with a whole copy: run `docs/method/catch_up.sh`, weigh
  and add what's missing; read `METHOD.md` and the matching topic in
  `LESSONS.md`. The main copy is the hub's (DingoDigital/dingodigital-site,
  which also looks after dingodigital.app): send what you learn there only
  (its README). This page wins where they differ. `docs/dev/lessons.md`: Duel's own lessons.
- `docs/VISION.md`: the user story (GamePigeon-easy: connect once into a
  party, move between games together). Let it guide design choices.

## Read when the task touches it
| Area | File |
|---|---|
| Where things are in `lib/` and the engine, game by game | `docs/dev/app.md` |
| Online code: parties, matches, wallet, tables, friends, devices, moderators, the referee | `docs/dev/online.md` (plan: `docs/ONLINE.md`) |
| Tabletop helpers (score counter, dice, chip bank, Bank! at the table…): party sessions, adding one | `docs/dev/helpers.md` |
| The browser version and desktop input | `docs/dev/browser.md` (decisions: `docs/WEB.md`) |
| CI, signing, Play / TestFlight, store listing | `docs/dev/pipeline.md` |
| Play Games and Game Center (backup, achievements, friends) | end of `docs/dev/online.md`; switching on: `docs/RELEASE.md` section 6 |
| First-guess numbers and loose ends | `docs/dev/open-threads.md` |
| Road to the public release | `docs/RELEASE.md` |
| Privacy policy (update with Play's Data safety form when data changes) | `docs/PRIVACY.md` |
| Audits (Dec 2026): Firestore cost per call and its test ceilings; app rebuilds, idle frames, the connection chip | `docs/dev/audit-server.md`, `docs/dev/audit-app.md` |
| Every requested change, by number | `docs/CHANGELOG.md` |

## The person and how we work
- Owner: Luca. Short, plain replies. Ask before big revisions, then build.
  Keep changes focused.
- **Batch workflow:** changes collect on the session's work branch
  (committed and pushed as a backup) until Luca says **"push to main"**
  ("push" counts). Then merge into `main`, push, report what went in.
  Never push app changes to `main` without that. Docs-only commits
  (`*.md`, `docs/**`) never build and may go to `main` any time.
- **Testing happens in CI** on the push to `main` (`check` job). While
  working: `flutter analyze` and the tests for what changed. Before a
  main push also `test/sweep_test.dart` and `test/desktop_test.dart`.
  If CI fails, fix and push again.
- After a push to `main` that builds: wait for the run (background
  Monitor); ~2 min after the `play` job uploads, run `promote-closed.yml`
  (`to: play`, build number empty: closed testing gets every push, as in
  Darkroom), then PushNotification: version, build number, one-line what's
  new. Notify failures too. TestFlight's "Friends": an x.y.0 goes by
  itself (`to: testflight` once the `ios` job has uploaded); for any other
  build ask Luca after the push.
- **Versions:** the middle number (x.**Y**.0) when old and new apps can't
  play online together (rules, protocol, what phones replay; a newer x.Y
  in your party shows "Update Duel?"), the last number otherwise. Each
  batch with user-visible changes: `pubspec.yaml` version and `+build`,
  `AppInfo.version` to match (a test checks), `AppInfo.latest` = Play's
  What's new in plain words, a few-word bullet in the newest
  `AppInfo.revisions` entry when a main idea lands.
- **Changelog:** every request gets a numbered item in `docs/CHANGELOG.md`:
  `[~]` when started, `[x] → version · date · commit` when landed (a
  docs-only "Changelog: x.y.z" commit after the release).
- **Roadmap artifact** (Luca edits it; you read it):
  https://claude.ai/artifact/7PNefZJjcrAfAidT5CV1c1, db collection `items`
  (fields: `docs/dev/roadmap.md`). Part of every task (it's the
  Method's "planner" here): add ideas and loose ends as they
  come up, keep statuses true in the same turn, suggest what to lump in
  and say when an older idea's good moment has come. "Carry out the
  roadmap" = build what's marked `go` (none: Claude's `planned` ones).

## Never
- Commit the upload keystore or any secret (`ANDROID_KEYSTORE_*`,
  `PLAY_SERVICE_ACCOUNT_JSON`, App Store / Cloudflare / GCP keys).
- Change `applicationId` / bundle id `com.dingo.duel`.
- Add a Podfile (plugins must be Swift Packages), or delete
  `AndroidManifest.xml`, `android/app/build.gradle.kts`, `MainActivity.kt`.
- Remove the "Duel: first frame" log line in `main.dart` (CI's launch
  check waits for it).
- Commit what `flutter create` generates; move off Flutter 3.47.8
  (CI's pin) except as its own change.
- Import Flutter in `packages/duel_engine/` (shared with the referee).

## Stack
Flutter 3.47.8 (Dart ≥ 3.12), Material 3, ChangeNotifier +
InheritedNotifier. `shared_preferences`, `audioplayers` (sounds),
`just_audio` + `audio_session` (music), `url_launcher`, `wakelock_plus`,
Firebase (`firebase_core`, `firebase_auth`, `cloud_firestore`); all SPM on
iOS. Font: Fredoka. Game rules and bots: `packages/duel_engine/`. The
referee: `server/` (its own Dart package; `dart test -x emulator`).

## Rules for every screen and game (details in `docs/dev/app.md`)
- **Consistency:** reuse `core/table/table_bits.dart` (deals, reveals,
  faces, `SpeechBubble` placed with `bubbleSpot` / `BubbleAt`, pops,
  sounds, scores in the commentary strip); no new animation for
  something another game already does.
- **Every game needs:** a recap at the end (`GameRecap` + `GameNotes`), a
  mid-game guide (`GuideButton`), a "Play at home" guide (`at_home.dart`),
  bot-game resume (`Resumable`), an entry in `lib/games/catalog.dart`.
- **Both ways round:** every screen works upright and on its side
  (`GameLayout`, `SplitPage`); tests run each phone both ways.
- **Desktop:** `body: Zoom.game(child: SafeArea(...))` on game screens;
  page widths through `gutter`, forms through `formMax`; never cap below
  915 for a layout phones use on their side. Say the device
  (`ScreenKind.here.noun`), not "phone"; touch words via `Desktop.words`.
- **Back goes up:** a tap into a menu is a push; a sideways move (banner,
  notice, link) is a `jump` (`core/session/places.dart`).
- **Look:** `Toon` colours and the design system's controls and motion
  (`core/theme/controls.dart`, `Motion`, `Haptics`; list in `docs/dev/app.md`),
  not stock Material widgets or hand-typed durations.
  `Toon.ink/fg/paper/card/muted/grey` follow dark mode, so never `const`.
  Money words follow the player's currency (`Account.money`,
  `CurrencyChoice.noun`). Hands sort with alternating suit colours
  (`sortBySuit` / `sortByRank`).
- **Performance:** anything that moves on its own sits in a
  `RepaintBoundary`; loops that run for minutes use
  `SlowTickerProviderStateMixin`; no per-second `setState` for something
  not shown. The browser redraws the whole screen every frame.
- **Online:** players only read Firestore; only the referee writes, via
  `_put` (stamps `expireAt`). The referee has no scheduler: time rules
  apply on the next call.
