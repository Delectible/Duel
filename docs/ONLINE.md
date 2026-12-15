# Online play: plan

How Duel goes online. Priorities, in order: **stability, ease of use, speed**.
Tick items as they land (and log them in `CHANGELOG.md` as usual).

## Decisions (2026-10-11)

- **Live first, async later.** Games are mainly played live (both players in
  the app). Keep the door open to GamePigeon-style play-by-turn: game state
  lives in the database, so a game can wait hours for a move; only timers
  and notifications differ.
- **Money works like bot games.** Free to play; stake pips to win more. Online
  the wallet moves to the server (a phone-only wallet can be faked). The
  pips already on a phone carry over once, on first sign-in.
- **Apple Developer account ($99 USD/yr): likely.** Unlocks iOS push
  notifications ("your turn", invites), TestFlight instead of Sideloadly
  (no 7-day expiry), and the App Store release.
- **Region `us-east4` (2026-10-15).** Luca and friends are mostly in New
  York: ~20-40 ms there, ~250 ms from Australia (fine for turn games).

## Platform

**Firebase** (Google) for accounts, parties and live sync, plus a small
**Dart referee** on Cloud Run that runs the same game engines as the app.

- Accounts: Firebase Auth, anonymous (no sign-up). Later: link Google /
  Apple sign-in to keep a profile across phones.
- Live state: Firestore, region `us-east4` (Northern Virginia, near New York). Clients
  listen; only the referee writes game state. Each player's hand is a
  private document only they can read.
- Referee: Dart on Cloud Run, stateless, one warm instance (no cold
  starts). Checks every move with the shared engine, deals, runs bots,
  settles stakes.
- Push: Firebase Cloud Messaging (iOS needs the Apple account).
- Expected move-to-screen time: ~0.3–0.6 s.

### A move, end to end

1. Your phone sends "play 7♥" to the referee.
2. The referee loads the game, checks the move with the engine, applies it.
3. It writes the new public table, each private hand, and the events (the
   same event lists the animations and commentary use today).
4. Every phone's listener updates; the app animates the events.

### Limitations accepted

- iOS plugins must come as Swift Packages (no Podfile). Recent
  `firebase_core` reportedly supports SPM; not every Firebase plugin did.
  Prove it with a test iOS build before anything else.
- Turn-based only: fine for cards and Four in a Row, not twitch games.
- Anonymous accounts live on the phone until linked to a sign-in.
- Google lock-in for database / sync; the game logic stays plain Dart.
- Cost: about $0–10/month at friends-and-testers scale (pay-as-you-go plan
  with a budget alert).

### Alternatives considered

- Supabase: pure-Dart client, but free projects pause after a week idle and
  server functions are TypeScript (rules written twice).
- Nakama: parties / friends / matchmaking built in, but we'd host it and its
  server logic isn't Dart.
- Own Dart WebSocket server: fastest (~0.1 s) but we'd own reconnects,
  storage and scaling: worse for stability.

## Your steps (Luca)

What only you can do: the accounts and the clicks. About 30 minutes.
Everything after this deploys by itself from `main`.

1. **Firebase project.** console.firebase.google.com > Create a project,
   name it `Duel` (note the project id it gives, e.g. `duel-1a2b3`).
   Google Analytics: off (we don't need it; less in the privacy policy).
2. **Blaze plan** (pay as you go; Cloud Run needs billing). Project
   settings (gear) > Usage and billing > Modify plan > Blaze. Then set a
   budget alert: console.cloud.google.com > Billing > Budgets & alerts >
   Create budget, AUD 10 a month, alerts at 50 / 90 / 100 %. At our size
   it should cost roughly nothing (free tiers), the alert is the safety net.
3. **Sign-in.** Build > Authentication > Get started > Sign-in method >
   Anonymous > Enable.
4. **Database.** Build > Firestore Database > Create database > Standard
   edition, database ID `(default)` (leave it), **location `us-east4` (Northern Virginia, near New York)**: this can never be
   changed. Start in **production mode** (our rules replace the defaults).
5. **The apps.** Project overview > Add app:
   - Android: package name `com.dingo.duel`, nickname Duel. Download
     `google-services.json`. Skip the remaining steps (no Gradle edits:
     I wire it in code).
   - iOS: bundle id `com.dingo.duel`. Download `GoogleService-Info.plist`.
     Skip the rest.
   Send me both files (or paste their contents). They're public
   identifiers, not secrets; I put the values in
   `lib/core/online/firebase_config.dart`.
6. **Server accounts.** console.cloud.google.com with the Duel project
   selected > the `>_` button (Cloud Shell) top right. Run:
   ```
   curl -sL https://raw.githubusercontent.com/Delectible/Duel/ccr-4cb2398f-cb9pdu/tool/online/setup_gcp.sh | bash -s dingo-duel
   ```
   (or paste the script's contents from `tool/online/setup_gcp.sh` if it
   isn't on `main` yet). It ends by printing a key between two lines.
7. **GitHub.** Delectible/Duel > Settings > Secrets and variables >
   Actions:
   - Secrets > New repository secret: `GCP_DEPLOY_KEY` = the key from
     step 6 (everything between the lines, braces included).
   - Variables > New repository variable: `FIREBASE_PROJECT` = the
     project id.
   Then Actions > Online > Run workflow (branch `main`). When it's green,
   its summary shows the referee's address: send it to me.
8. **Later, not now:** the Apple Developer account (USD 99 a year) when we
   get to push notifications ("your turn", invites) and TestFlight. App
   Check (stops fake clients) comes with it.

9. **Friends, notifications, moving phones** (once, after this lands on
   `main`):
   - Cloud Shell, Duel project: run `setup_gcp.sh` again (step 6; it's
     safe to re-run). It turns on the IAM Credentials and FCM APIs, gives
     the referee `roles/firebasecloudmessaging.admin` (sending
     notifications) and lets it sign as itself
     (`roles/iam.serviceAccountTokenCreator` on `duel-referee`: the custom
     sign-in tokens for reinstalls and moved phones). Ignore the new key it
     prints; the GitHub secret stays as it is. Then Actions > Online > Run
     workflow (deploys the referee, rules and the new TTLs: `transfers`,
     `limits`).
   - Android needs nothing more (FCM uses the app already registered).
   - iPhone: developer.apple.com > Certificates, IDs & Profiles >
     Identifiers > `com.dingo.duel` > tick **Push Notifications** > Save.
     Then Keys > + > name "Duel push", tick **Apple Push Notifications
     service (APNs)** > Continue > Register > download the `.p8` (only
     once) and note its **Key ID** and your **Team ID** (top right).
     Firebase console > Project settings > Cloud Messaging > Apple app
     configuration > APNs authentication key > Upload: the `.p8`, Key ID,
     Team ID. One key works for TestFlight and the App Store.
   - Sideloaded builds (Sideloadly) have no push; everything else works.

What's already done on my side: the shared rules package, the referee
(parties, moves, timeouts, rematch) tested against a local Firestore,
the security rules, the deploy pipeline, Firebase in the app (switched
off until step 5's values are in), and the iPhone / Android builds
checked with Firebase.

## Roadmap

### Phase 0: ready the app (no backend)
- [ ] Game states and moves serialise to JSON (engines stay pure Dart).
- [ ] A `GameSession` layer: `LocalSession` (bots, today) and
      `RemoteSession` (online), same events into the existing controllers.
- [ ] Deterministic, seeded deals so the referee and tests agree.
- [x] Shared `duel_engine` package used by both app and referee.

### Phase 1: accounts and parties
- [x] Test iOS build with Firebase via Swift Package Manager (build 9:
      iOS and Android green with firebase_core / auth / cloud_firestore).
- [x] Anonymous sign-in (on first Start / Join); your name and face go
      with you into the party.
- [ ] Server wallet; one-time carry-over of local pips. For now each
      phone settles its own stake (the host sets it, everyone puts it in):
      fine between friends, fakeable by a determined cheat.
- [x] Party: create / join by 6-letter code; who's here; the host (crown)
      picks. Friend mode on home is live. Reopening the app rejoins.
- [ ] Invite link (tap to join) and a QR code that sends people without
      Duel to the store. Code only for now (Luca, 2026-10-16).
- [ ] Vote / first come for picking games (host picks for now).
- [x] Privacy policy updated. [ ] Play Data safety form (Luca).
      [ ] In-app account deletion.

### Phase 2: first online game, Four in a Row
- [x] Referee (`server/`): parties, moves, rematch, tested on the
      Firestore emulator; deploys to Cloud Run (`online.yml`).
- [x] Security rules (`firebase/firestore.rules`): players only read
      their own parties / games, only write their own name and face.
- [x] The game in the app: host's Play! opens it on every phone; your
      disc shows at once, the referee confirms; Rematch (both) / Back to
      party; leaving gives the game up.
- [x] Reconnect / resume: live documents pick up where they were after
      the app is backgrounded.
- [x] Turn timer (45 s, then an auto-move; twice: forfeit): a ring round
      the face of whoever's moving; counted from when the phone heard of
      the turn (`turnAt`), so phone clocks don't matter. Either phone
      claims a turn that ran out.
- [ ] Stakes settled on the server (see the wallet above).

### Phase 3: card games online
- [x] Bots fill seats: the host adds them in the party, each with its own
      difficulty (table of up to 6); the referee plays them (and anyone who
      left) between people's moves, and adds their show time to the clock.
- [x] Texas Hold'em (0.7.0): full state (shuffle seed + moves) secret in
      `secrets/{id}`; `matches/{id}` has each hand's moves, board and shown
      cards; `matches/{id}/hands/{uid}` your two cards. Phones replay the
      moves through the engine (`OnlinePokerController`, `Deck.lazy`).
- [ ] Spades partners: ask the host who their teammate is, fill the rest.
- [ ] Crazy Eights, Go Fish (server deals; private hands).
- [ ] Poker: several humans plus server bots; the 10 s showdown timeout.
- [ ] Spades (once the game itself is built).

### Housekeeping
- [x] Auto-delete (Firestore TTL on `expireAt`): games, secrets and hands
      a day after the last move; parties and codes 30 days after the last
      change. Stats and pips live on the phones, so nothing is lost.

### Moderator dashboard
- [x] Debug menu (hold About in Settings) > Moderator: the password once
      (`POST /v1/mod/register`, PBKDF2 hash in `mod_password.dart`, env
      `MOD_PASSWORD_HASH` may replace it; backoff per player and overall),
      then `mods/{uid}` makes that player a moderator on any phone until
      another moderator revokes it. Tabs: Usage (Firestore and Cloud Run
      against the free tier, projection, how likely we'd need to pay, 14
      days), Server, Live, Players, Tables (lingering / stuck), Admin
      (moderators, log, maintenance notice: a banner on home, and Pause
      refuses new games and seats). Every action asks first, is logged in
      `modlog`, and wallet changes need a reason.
- Numbers come from Cloud Monitoring (exact, a few minutes behind,
  hourly buckets) when the referee may read it; otherwise from the
  referee's own counts since it started, marked "Estimates". Needs, once:
  `gcloud services enable monitoring.googleapis.com --project dingo-duel`
  and `gcloud projects add-iam-policy-binding dingo-duel --member
  serviceAccount:duel-referee@dingo-duel.iam.gserviceaccount.com --role
  roles/monitoring.viewer --condition None` (`setup_gcp.sh` does both for
  new projects). Firestore's outbound data isn't measured.

### Phase 4: the party flow
- [ ] Host pick / vote / first come; coin toss decided on the server.
- [ ] Moving between games together.

### Phase 5: polish
- [ ] Push: invites, "your turn" (needs the Apple account on iOS).
- [ ] Version check and "update to play".
- [ ] Crash reporting; App Check against fake clients.
- [ ] Name filter; preset emotes instead of chat.

### Later
- [ ] Play-by-turn mode (long timers + push).
- [ ] Friends list; Google / Apple sign-in.
- [ ] Matchmaking with strangers (maybe).

## Problems to expect

- **Hidden cards / cheating:** the server deals and checks every move.
- **Phones leaving the app:** connections drop; resume from the database,
  turn timers, auto-move, forfeit.
- **Different app versions:** protocol version check, "update to play".
- **Two-device testing:** Firebase emulator for automated tests; two
  phones for the real thing.
