# Duel 2.0: what a public release needs

Read on 22 December 2026 against branch `ccr-8f28d6d4-9ghvzz` (app 1.12.1+67).
Every policy link below was read that day unless it says otherwise. L = Luca
(a console or a phone), C = Claude (the repo). Size: S = under a day, M = a few
days, L = a week or more. "Not verified" means I could not confirm it from an
official page or from the code today.

The short version: the app is in better shape than the paperwork around it.
The things that will actually stop or hurt the launch are (1) Google's 14-day
closed test, which only the calendar can finish, (2) the age rating that poker
and blackjack bring (18+ on Apple), (3) no way to delete your data or block a
player in the app, (4) iPhone invite links that open Safari instead of the
app, (5) a wallet a modified app can top up, and (6) store listings and
privacy answers that describe the app as it was in October.

---

## 1. Release checklist, most important first

### Blockers (a store will reject, or the launch will hurt, without these)

1. **Get 12 testers opted in to the closed test and keep them in for 14 days
   running. Start today.**
   Why: Google's rule for personal developer accounts created after 13 Nov
   2023: "a minimum of 12 testers who have been opted in continuously for at
   least 14 days"; a tester who leaves and comes back restarts their count.
   Only then can you apply for production. `docs/RELEASE.md` still shows closed
   testing as "waiting on Play's review" from 23 October: check in Play Console
   how many are opted in right now. Whether the rule binds this account
   depends on when the account was made (not verified).
   https://support.google.com/googleplay/android-developer/answer/14151465
   Who: L. Size: S of work, 2+ weeks of waiting. Nothing else is on the
   critical path the way this is.

2. **Decide the age rating, then make every form say the same thing: 18+.**
   Why: Apple's questionnaire now gives "Frequent simulated gambling" 18+
   ("Infrequent" gives 13+, and R 18+ in Australia). Simulated gambling is
   defined as "Betting or wagering without using real money", which covers
   pip stakes on any game, not just poker. With a Poker Lounge, cash tables
   and a Blackjack floor, "infrequent" is not an honest answer, and a
   mis-rated app is a guideline 2.3.6 problem. Zynga Poker and Plato (50+
   games, with Hold'em) are both listed 18+ with "Frequent: Simulated
   Gambling" today, so this is the normal outcome for the genre.
   On Play, the target audience is currently set to 13-15, 16-17 and 18+
   (RELEASE.md 1.6). Google's Families page lists "Apps that include real or
   simulated gambling" as a common violation where children are in the
   audience, and says cartoon imagery "may impact Google Play's assessment"
   of who the app targets. A cartoon ghost plus poker is exactly the mix that
   draws that look. Set the Play target audience to 18+ only.
   https://developer.apple.com/help/app-store-connect/reference/age-ratings-values-and-definitions
   https://developer.apple.com/app-store/review/guidelines/ (2.3.6; last updated 16 Oct 2026)
   https://support.google.com/googleplay/android-developer/answer/9893335
   https://apps.apple.com/us/app/zynga-poker-texas-holdem-game/id354902315
   https://apps.apple.com/us/app/plato-fun-multiplayer-games/id1054747306
   Who: L (both consoles), C (wording). Size: S. See Decisions 1.

3. **"Delete my data" in the app (Settings), plus a web page for the same
   request.**
   Why: Apple: "People should have the option to delete automatically
   generated accounts (sometimes called 'guest' accounts) and the data
   associated with those accounts", and apps "should not require people to...
   send an email... or go through other support flows". Duel's anonymous
   player is exactly that. Google asks every app for a deletion answer in
   Data safety and wants a web link that works without the app. Today there
   is no in-app path (I found no delete call in `lib/` or `server/`; the
   moderator-only `forgetPlayer` already does the server half) and
   `docs/PRIVACY.md` says "Settings > Delete account, once accounts arrive"
   or "open an issue" on GitHub, a public tracker.
   https://developer.apple.com/support/offering-account-deletion-in-your-app/
   https://support.google.com/googleplay/android-developer/answer/13327111
   Who: C (a `/v1/forget` route reusing `forgetPlayer`, the Settings button,
   wiping the device, a `/delete` web page). Size: M.

4. **Block a player, a terms / community-rules line you agree to, and a real
   contact address.**
   Why: Apple 1.2 requires, for apps where users contribute content: a filter
   (have: name screening), "a mechanism to report offensive content and timely
   responses to concerns" (have: Report), "the ability to block abusive users
   from the service" (missing), and "Published contact information" (missing:
   only a GitHub issues link). Google's UGC policy wants users to "accept the
   app's terms of use and/or user policy" first, and for publicly visible UGC
   "in-app functionality to report users and content, and to block users".
   Duel's user content is small (a 14-letter name, a preset face, preset
   speech bubbles), which helps the argument, but names are shown to strangers
   at the shared tables and reviewers apply 1.2 to that routinely (my
   judgement from how the rule reads, not a quoted ruling). Canned-only speech
   removes the worst of it; it does not remove the block requirement.
   Block can be cheap here: a blocked player shows as "Player", their bubbles
   never show to you, and you are not seated together at a shared table.
   https://developer.apple.com/app-store/review/guidelines/ (1.2)
   https://support.google.com/googleplay/android-developer/answer/9876937
   Who: C (block list on the player doc, UI next to Report, the welcome
   screen's "By playing you agree to..." line, Terms + Community rules pages),
   L (a support email address; approve the wording). Size: M.

5. **Bring the privacy answers up to date: policy, Play Data safety, Apple
   privacy labels.**
   Why: the Data safety answers recorded in RELEASE.md (23 Oct) say device IDs
   are not collected. Since 1.7 / 1.8 the app sends a push token, a
   per-install ID and a device list, and Google's form names "Firebase
   installation ID" as an example of "Device or other IDs". Pseudonymous data
   "that can reasonably be re-associated with a user must be disclosed". A
   form that understates collection is itself a violation. Also to add: the
   server wallet (App activity > Other actions, already in open-threads.md)
   and the synced profile. Apple needs the same story as labels: Identifiers
   (User ID, Device ID), Usage Data (Product Interaction), User Content
   (Gameplay Content), all "linked to you", no tracking.
   The policy itself needs: who runs Duel and how to reach them, the
   processors by name (Google Firebase / Cloud Run in the US, Cloudflare for
   the website), the delete route from item 3, a retention rule for idle
   players, and the "no accounts" / "your account" contradiction ironed out.
   Apple also wants the policy "within the app in an easily accessible
   manner": today the only link is on the welcome screen
   (`lib/features/home/welcome.dart`), so add it to Settings > About.
   https://support.google.com/googleplay/android-developer/answer/10787469
   https://developer.apple.com/app-store/review/guidelines/ (5.1.1 i)
   Who: C (policy text, in-app links), L (the two forms). Size: S-M.

6. **Host privacy, terms, support and delete pages on the site, not on
   GitHub.**
   Why: both stores need a privacy URL; Apple needs a Support URL; Google
   needs a deletion URL. A GitHub file view works but looks unfinished and
   its "contact" is a public issue tracker. Static pages in `web/` are served
   before the app's catch-all, so `/privacy`, `/terms`, `/support`, `/delete`
   cost little. Also gives link previews and search something to read.
   Who: C. Size: S. See Decisions 5 (which domain).

7. **iPhone: invite links must open the app (Universal Links).**
   Why: this is the heart of VISION.md ("tapping it opens Duel and joins the
   party"). Android has it (`assetlinks.json` with both key fingerprints, the
   intent filter). iOS has nothing: `Runner.entitlements` holds only push, and
   there is no `apple-app-site-association` under `web/.well-known/`. So on
   an iPhone with Duel installed, a `/j/CODE` link opens Safari, where the
   person is a different anonymous player from the one in their app.
   Needs: Associated Domains ticked on the App ID (L, plus the Team ID),
   `applinks:duel.darkroomcamera.app` in the entitlements, the association
   file served as JSON for `/j/*` and `/f/*`, a check on a real phone.
   Who: C + L. Size: S-M.

8. **Stop a modified app from giving itself pips, before strangers share
   tables.**
   Why: the wallet lives on the server, but bot-game results are reported by
   the phone and applied as sent: `Referee.wallet` (`server/lib/src/referee.dart`,
   about line 948) adds any `delta` up to `maxCarry` = 10,000,000 per call,
   and the first sync accepts a `carry` of the same size. Any signed-in
   (anonymous) client can post that. Online stakes and pots are settled
   server-side and are fine. Pips are worth nothing, so this is not fraud,
   but it lets one person sit at The Penthouse on day one and spoil shared
   tables and anything ranked. Cheap fix: cap what one report and one day can
   add (the bot games' real maximum payouts are known), reject a `carry` from
   any player made after 2.0, and log outliers to the mod desk.
   Who: C. Size: S-M.

9. **Shared tables: more of them as they fill, or keep them out of 2.0.**
   Why: there is exactly one cash table per stake (`CashStake`: 4 tables x 6
   seats = 24 seats) and four blackjack tables of 5 (20 seats), for everyone
   in the world. A launch-day bump fills them and the next person gets "The
   table is full". Either open a second table of a stake when the first is
   nearly full, or launch 2.0 with parties and friends only and bring the
   shared tables back when they scale. See Decisions 2.
   Who: C. Size: M (more tables) or S (switch off).

10. **Store listings that describe the app that exists.**
    Why: the Play description still says "Duel is new and in early testing:
    the first games are on the way", with three bullets. The seven
    screenshots predate Mahjong, Blackjack tables, Liar's Dice, the browser,
    Tabletop. There is no iOS listing at all (`fastlane/metadata` has only
    `android/en-AU`). Apple 2.1 rejects "placeholder text... and other
    temporary content".
    Play: short description up to 80 characters (yours is 73), at least 2
    phone screenshots, a 1024 x 500 feature graphic (have). For large-screen
    and "featured" placements: at least 4 tablet screenshots at 1080 px or
    more, and for games at least three 16:9 or 9:16 shots of play. A preview
    video is optional (a YouTube link).
    Apple: iPhone screenshots at 1179 x 2556 or 1206 x 2622 (or landscape),
    and because the build runs on iPad, 13-inch iPad shots at 2064 x 2752 or
    2048 x 2732; 1 to 10 each, no transparency. Also name, subtitle, keywords,
    description, Support URL, privacy URL, category, copyright.
    Every listing should carry one plain sentence, as Zynga's does ("does not
    offer real money gambling or an opportunity to win real money or
    prizes"): play money only, nothing to buy, no prizes, for adults.
    Screenshots must suit a 4+ audience even on an 18+ app (2.3.8) and must
    not suggest the app is for children (5.1.4).
    https://support.google.com/googleplay/android-developer/answer/9866151
    https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications
    Who: C (text, `store_shots_test.dart` extended to iPhone, iPad and tablet
    sizes, an `ios` metadata folder), L (uploads, category, contact). Size: M.

11. **The App Store name.**
    Why: App Store names must be unique per storefront language; a bare
    "Duel" is very likely taken, and it is hard to search for on either store
    (other "Duel" games rank first). Whatever name the App Store Connect
    record holds now is what ships (not verified: I can't see the record).
    A name with its job in it fits in 30 characters, for example
    "Duel: Card Games with Friends" (29).
    Who: L. Size: S. See Decisions 6.

12. **Apple review notes that let one reviewer see online play alone.**
    Why: 2.1 asks for a working back end and a way to see every feature. The
    reviewer has one device and no friend. Write it for them: no login; pips
    are free play money with nothing to buy; how to start a party and add
    bots; where the shared tables are (bots sit there); where Report, Block
    and Delete are; that speech is preset phrases only; how moderation works
    and how fast; a contact phone and email. Keep the referee warm that week
    (item 16). `ITSAppUsesNonExemptEncryption` is already false, so the
    export question is answered.
    Who: C drafts, L submits. Size: S.

13. **Rename Bank!, and make sure Mahjong's card is your own.**
    Why: "BANK!" is a dice game sold today by ThunderHive Games (it has its
    own App Store app), and Duel's Bank! has the same name, the same
    exclamation mark and the same rules (7 worth 70 in the first three rolls,
    doubles double the bank). Rules cannot be owned; a name and its look can.
    I found no registration in a quick search (not verified either way), but
    a store takedown needs only a complaint. Give it Duel's own name.
    American Mahjong: the National Mah Jongg League's yearly card is
    copyrighted. I Love Mahj says "we are not allowed to show the National Mah
    Jongg League's card in the game" and ships its own card instead; the
    League's own app requires buying the paper card. The rebuild must use
    hands written for Duel (same families of hands, different card), and say
    it is not affiliated with the League.
    Farkle: registered marks exist (Farkle, Pocket Farkel), yet the word is
    used by many publishers and Wikipedia treats it as a folk game. Lower
    risk; "Zilch", "Hot Dice" or "10,000" are the safe names if it matters.
    https://apps.apple.com/us/app/id6670350700 (Bank: Family Dice Game)
    https://ilovemahj.com/kb/67000729557
    https://www.lernerdavid.com/news-successes/unscripted/copyright-issues-in-america-s-fast-growing-mah-jongg-craze
    Who: L (pick names), C (rename; old ids can stay). Size: S.

### Should fix before launch

14. **Countries: leave South Korea out, launch where English is read.**
    Why: Apple: "Apps and games with Frequent or Intense simulated gambling
    content are only available on the App Store in Korea if you provide a
    Rating Classification Number" (from Korea's games board). Brazil shows
    A18, Vietnam 18+, Australia R 18+ for the same content; those need
    nothing from you. There are no translations (item 30). Whether other
    countries bar 18+ simulated gambling outright I could not verify; App
    Store Connect flags it when you pick countries. See Decisions 3.
    Who: L. Size: S.

15. **Know when a report comes in, and say how fast you act.**
    Why: Apple asks for "timely responses"; reviewers commonly expect a
    stated 24 hours (not verified as a written number). Reports land in the
    moderator desk, which only shows them when someone opens it. Send
    moderators a push (the FCM path exists) when a report arrives, and write
    "we act on reports within 24 hours" into the community rules only if you
    can keep it. One moderator is a single point of failure: add a second.
    Who: C (push), L (second moderator). Size: S.

16. **Keep one referee instance warm.**
    Why: `online.yml` deploys with `--min-instances 0`. The first call after a
    quiet spell waits 1-2 s for the container (audit-server.md, "Cold start").
    That is one of the "wait periods" you asked about, and it is what a
    reviewer or a first-time player meets at 3 am. One idle instance costs
    roughly US$7-10 a month (my estimate from Cloud Run's idle rates, not
    checked today).
    Who: C (one flag), L (agree to the cost). Size: S.

17. **A minimum-version gate.**
    Why: today a newer version in your party only suggests updating
    ("Update Duel?", nothing blocked) and only the cash tables refuse an old
    app (426). Once the public has it, a protocol bug needs a way to say
    "update to play online" to everyone below x.y. `config/notice` is already
    readable by every app; add a `minVersion` to it. Bot games keep working.
    Also fix `openStore()` (`version_notice.dart`): on iPhone it opens
    `itms-beta://` (TestFlight). It must open the App Store page.
    Who: C. Size: S.

18. **Crash and error reports from real phones.**
    Why: there is no crash reporting. `Diagnostics` keeps the log on the
    phone and it leaves only if someone copies it. Play's Android vitals and
    Xcode's crash organiser cover native crashes without any SDK, but a Dart
    exception does not crash a Flutter app, it just breaks the screen, and
    those never reach you. Smallest honest fix: post uncaught errors (the
    error, the screen, the version; no names) to the referee, sampled, and
    show counts in the mod desk. It keeps "no trackers" true; the privacy
    policy's crash paragraph and the two forms change (Diagnostics).
    Who: C. Size: S-M.

19. **Numbers for the first week, without an analytics SDK.**
    Why: there is no analytics (a good promise to keep). But at launch you
    need: new players a day, how many finish a first game, how many reach a
    party, who comes back next day and next week, which games get played. The
    referee already has `players/` (first seen, last seen, version, platform)
    and every match. A daily roll-up in the mod desk answers all of it.
    Who: C. Size: M.

20. **Close the open doors on the server.**
    Why, each small:
    - `firebase/firestore.rules` still lets any signed-in user create and
      update `users/{uid}` (a name up to 14 letters, unscreened) and lets
      every signed-in user read all of them. Nothing in `lib/` or `server/`
      uses that collection any more. Delete the rule.
    - `POST /v1/sweep` needs no sign-in (audit-server.md).
    - No per-player rate limit: any anonymous account can call anything as
      fast as it likes, and each call costs reads. A small in-memory limit
      per uid per instance is enough to start.
    - App Check (Play Integrity / App Attest) was planned in ONLINE.md
      ("Phase 5") and is not there. It is the cheap way to make scripted
      clients harder. It can ship in "monitor" mode first.
    Who: C. Size: S each; App Check M and needs L in the Firebase console.

21. **Text the host types in the helpers goes to the party unscreened.**
    Why: spinner options, team names, extra names on the scoreboard and chip
    bank are sent as the host wrote them (`tools.dart` checks only the size,
    20 KB). It is friends-by-code only, so the risk is low, but it is typed
    user content shown to others. Run those strings through `NameScreen`, or
    say in the review notes that it only reaches people the host invited.
    Who: C. Size: S.

22. **Web join links: a proper preview, and an App Store banner.**
    Why: an invite pasted into Messages or WhatsApp is Duel's shop window.
    `web/index.html` has `og:title`, `og:description` and a 512 px square
    icon as `og:image`; no `og:url`, `og:type`, `twitter:card`, and no wide
    (1200 x 630) picture, so the card is a small icon with "Duel". Add the
    tags and a real card image. Next step (M): a Cloudflare Pages Function on
    `/j/*` that fills in "Sam invited you to Goofspiel" from the referee.
    Add `<meta name="apple-itunes-app" content="app-id=...">` once the App
    Store ID exists, so Safari offers the app; `GetTheApp` on home knows only
    Google Play today.
    Who: C. Size: S, then M.

23. **Ship less music in the download.**
    Why: `assets/music` is 29 MB of a download that is otherwise small; 16
    of the 22 tracks are things you unlock in the Store. Ship the few a new
    player hears and fetch the rest when they are bought or first played
    (the browser already fetches a track at a time). First-install size is a
    known drop-off point on mobile data.
    Who: C. Size: M. A product call (music offline): see audit-app.md.

24. **Ask for a rating at a good moment, with the system's own prompt.**
    Why: there is none. Apple: "Use the provided API to prompt users to
    review your app... we will disallow custom review prompts" (5.6.1). After
    a win in the third session or so, never mid-game. New apps live or die
    on their first fifty ratings.
    Who: C (`in_app_review`, a Swift Package on iOS: check before adding).
    Size: S.

25. **Screens a reviewer will poke: iPad windows, big text, VoiceOver
    basics.**
    Why: the iPad build allows all four orientations and does not ask for
    full screen, so it must survive Split View and Stage Manager sizes. The
    desktop work (`Zoom.game`, `gutter`) should carry it; test it on a real
    iPad. System text size is passed straight through (only `table_bits.dart`
    mentions the text scaler): try the largest setting on home, a party and
    one game. `Semantics` appears 21 times in 95,000 lines and cards are
    painted, so a screen reader can't play; that is not a rejection reason,
    but labelling the menus and buttons is cheap and Play's pre-launch report
    scores it.
    Who: L (an iPad, a phone at max text size), C (fixes, labels). Size: M.

26. **Play housekeeping to confirm in the console (all likely fine).**
    - Target API: from 31 Aug 2026 new apps and updates must target Android
      16 (API 36). `build.gradle.kts` uses Flutter's default; I could not
      read 3.47.8's number here, but Play has been taking uploads since, so
      it passes. Confirm in the bundle explorer.
      https://developer.android.com/google/play/requirements/target-sdk
    - 16 KB pages: "Starting February 1, 2027, if your app updates don't
      support 16 KB memory page sizes, you won't be able to release these
      updates." Current Flutter builds are aligned; the bundle explorer shows
      a badge. https://developer.android.com/guide/practices/page-sizes
    - Read the pre-launch report on the newest closed-track build.
    - Play App Signing is on (assetlinks has both fingerprints).
    - Notifications: `POST_NOTIFICATIONS` is declared and asked for at the
      first party or friend, not at launch. Good as it is.
    - First production release: use a staged rollout (20%, then 100%).
    Who: L. Size: S.

27. **Apple housekeeping.**
    - Privacy manifests: Apple lists Flutter, FirebaseCore, FirebaseAuth,
      FirebaseFirestore, FirebaseMessaging, url_launcher, share_plus and
      others as SDKs that must carry one. The plugins ship theirs; there is no
      app-level `PrivacyInfo.xcprivacy` in `ios/Runner/`. Check the email
      after the next TestFlight upload for ITMS-91053 / 91061 warnings; add
      an app manifest if any appear. (What happens at upload is from memory,
      not from the page.)
      https://developer.apple.com/support/third-party-SDK-requirements/
    - Do not pick the Kids category. Category Games > Card.
    - EU: App Store Connect asks whether you are a "trader" under the
      Digital Services Act before it will distribute in the EU; a trader's
      address and phone are published. With no sales you may be able to say
      non-trader. (From memory; the console will ask.)
    - Push: used for invites and turns only, off-able in system settings,
      not marketing: fine under 4.5.4. Keep it that way.
    - Game Center and Sign in with Apple are not required (4.8 applies only
      if you add a third-party login).
    - First App Store release has no percentage rollout; later updates can
      use the 7-day phased release.
    - Before April 2027: builds must use the iOS 27 SDK (already in
      RELEASE.md).
    Who: L, C. Size: S.

### Soon after launch

28. **Move from the browser into the app as the same player, in one tap.**
    The case you raised: invited without the app, played in Safari, then
    installed. Today that is a second player unless you find Settings > Link
    a device. Put "Continue in the app" on the browser's home and end-of-game
    card: it makes a link-device code and opens a universal link
    (`/l/CODE`); the app, opened by it, becomes the browser's player. On
    Android the Play link can carry the code through install (install
    referrer); on iPhone the link has to be tapped again after installing.
    C, M.
29. **Play by turn for two-player games** (Goofspiel, Four in a Row, Sunk):
    a move, a push, an answer hours later. ONLINE.md planned it; state
    already lives in the database. This is GamePigeon's whole appeal. C, L.
30. **Translations.** None today: no `flutter_localizations`, no `.arb`
    files, and roughly 4,000 English phrases in `lib/` plus commentary in the
    engine (a rough count of string literals with spaces). Pulling strings
    out is an L job; do it once the wording has settled. C, L.
31. **A recovery code.** A lost phone with no linked device is a lost
    player (no email on purpose). Offer a code to write down, or later an
    optional Apple / Google sign-in (if Google, Apple's 4.8 then requires
    Sign in with Apple too). C, M.
32. **Idle players expire.** Wallets and players never expire. Delete
    players unseen for, say, 18 months and say so in the policy. C, S.
33. **A slower heartbeat and listener-carried table check-ins** (already
    yours for this batch; audit-server.md "Left"). C, M.
34. **Seeds out of the public match document** for Crazy Eights, Go Fish,
    Spades and Blitz. The match holds the shuffle seed and every seated
    phone can read it (`firestore.rules` says so in its comment), so a
    modified app can work out every hand. Fine among friends, which is all
    these games are today; VISION.md says to fix it before strangers play
    them. Hold'em and the cash tables already keep cards private. C, M-L.
35. **Budget alert.** AUD 10 a month trips at roughly 1,000 daily players
    (below). Raise it and add a second alert, so the first email is not a
    surprise. The mod desk's Pause is the kill switch; it exists. L, S.

### Later

36. An iMessage app and SharePlay (start a party from a FaceTime call). L.
37. Duel as a Discord Activity (the web build inside a voice channel). L.
38. A lazy grid in the Store, narrower rebuilds in Settings (audit-app.md).
39. A second region or a warm instance near Australia if players there grow.
40. US state app-store age laws (Texas SB 2420 and others) put duties on
    developers to use the stores' age signals. The Texas law has been in and
    out of court all year; its state today is not verified. An 18+ rating and
    no purchases keep Duel's exposure small. Watch, don't build.

---

## 2. Decisions for Luca

**1. Age rating.**
- (a) Recommended: 18+ everywhere. Apple "Frequent simulated gambling", Play
  target audience 18+ only, listings say "for adults". Honest, matches the
  competition, ends the kids question. Cost: under-18s with family controls
  can't install.
- (b) Two apps: Duel without stakes or casino games (lower rating) and the
  full one. Reaches teens; doubles the listings, reviews and builds.
- (c) Answer "infrequent" (13+). Not defensible with a Poker Lounge on the
  home screen; risks removal later, when it costs more.

**2. Shared tables with strangers in 2.0?**
- (a) Recommended: parties and friends only at launch; shared cash and
  blackjack tables switched off (or bots only) until block, the wallet cap,
  more tables and the report alert are in. Smaller review surface, nothing to
  moderate on day one.
- (b) In 2.0, with checklist items 4, 8, 9 and 15 done first. More to do in
  the app the day people arrive; about two more weeks.
- (c) As they are. One full table or one cheat is the first review you get.

**3. Countries.**
- (a) Recommended: Australia, New Zealand, US, Canada, UK, Ireland first;
  widen once it is steady. English only, one time zone of support, no Korea.
- (b) Everywhere except South Korea. More players sooner; English-only
  reviews from non-English markets pull the rating down.

**4. Money.**
- (a) Recommended for 2.0: stay free, no ads, nothing to buy. Keeps the
  rating answers, the privacy labels and review simple, and it is a selling
  line ("No ads. Nothing to buy.").
- (b) Later: a one-off supporter pack or cosmetics (faces, felts, card
  backs) for real money. Never pips: selling chips is the social-casino
  model, and Apple 5.3.3 and the loot-box rating start to matter.
- (c) Ads. Against the policy you've published and poor in a party game.

**5. Where the legal pages and links live.**
- (a) Recommended: static pages on the game's own site, on a domain of its
  own, decided before launch. Invite links, App Links, the iOS association
  file, Firebase's allowed domains and CORS all hang off the domain, and
  links people have shared break if it moves later.
- (b) Stay on `duel.darkroomcamera.app`. Nothing to move; a card game living
  under a camera app's name looks odd in a shared link, for good.
- (c) Keep GitHub for the policy. Works; looks unfinished; contact stays a
  public tracker.

**6. Store name.**
- (a) Recommended: "Duel: Card Games with Friends" (or similar) on both
  stores; "Duel" stays the icon label. Findable, says what it is.
- (b) "Duel" alone where a store allows it. Clean; invisible in search.

**7. Support contact.**
- (a) Recommended: one address used for support, privacy and deletion,
  shown in the app, the policy and both listings.
- (b) A web form on the site that emails you. Hides the address; one more
  thing to break.

**8. Real-currency symbols.** Settings can show pips as $, €, £ or ¥.
- (a) Recommended: keep the option, take every store screenshot in pips,
  and say in review notes that the symbol is a skin. Or drop the option for
  2.0 if you'd rather not explain it.
- (b) Leave it and say nothing. A "$" on a poker table in a screenshot is
  the quickest way to a real-money-gambling question from a reviewer.

**9. Bank!'s new name**, and whether Farkle keeps its name (item 13).

**10. An age question on first run?** ("Are you 18 or over?", kept on the
phone.)
- (a) Recommended if you choose 18+: yes, once, before online play. Cheap
  evidence that the app is not aimed at children (the US children's privacy
  rule looks at cartoon characters when deciding who an app is "directed
  to"; that is general knowledge, not checked today).
- (b) No. The store rating does the gating. One fewer screen.

---

## 3. Competitor notes

What I could check on their store pages or sites today. "nv" = not verified
today (from general knowledge; treat as a lead).

| App | What it is | Observations |
|---|---|---|
| GamePigeon | Games inside iMessage (iPhone, iPad, Mac only) | The invite is a picture in the chat thread; you take your turn when you like (reviews say so). No login or profile (a blog; low confidence). Free with ads now and then; GamePigeon+ at US$4.99 removes them and sells skins and cues. |
| Plato | 50+ games with chat | Rated 18+ on the App Store (Frequent: Simulated Gambling) with Hold'em and Ocho (Crazy Eights). "Say goodbye to annoying ads". Group chats, public rooms, voice, ranked games, player-run tournaments, leaderboards. Sells Coins and a second currency called **Pips** (10 Pips US$0.99). |
| Board Game Arena | Browser board games | Nothing but a browser needed. Real-time and turn-based on the same tables. Karma score; leaving early costs reputation, and hosts can filter by karma. Arena seasons of three months. Step-by-step tutorials with replay controls. Free; Premium adds extras. |
| Trickster Cards | Spades, Euchre, 500, Bridge... | Host makes a game, friends get a link. "Use your favorite house rules". Video and voice in friends' games only. Runs on phones, tablets and desktops; an account is optional and carries friends, stats and chips across devices. |
| Zynga Poker | Social casino | 18+. Listing says: "intended for an adult audience", "does not offer real money gambling or an opportunity to win real money or prizes". Daily bonus, seasons and leagues, buddy gifts. Chip packs up to US$99.99. Privacy label: tracks you across apps for advertising. |
| WSOP (Playtika) | Social casino | Free chips every few hours, clubs, leagues, ads. (Rating seen as 17+ on an older listing; nv under the new scale.) |
| Jackbox | Party games on a shared screen | Join at jackbox.tv with a 4-letter code and a name, on anything with a browser; no app. Extended timers for remote play. |
| Discord Activities | Games in a voice channel | Launch from the call's app launcher; "no external window or separate download"; friends in the channel join in place; a link invites others. |
| Tabletopia / Tabletop Simulator | Sandboxes for real board games | No rules enforced, players run the game. Tabletopia: guests join by a room link with no account; only the host needs one. |
| Real Mah Jongg | American Mahjong | Live players, bots or a mix. Plays the League's card and alternates (The Big Card, Mah Jongg Press). |
| I Love Mahj | American Mahjong | Cannot show the League's card, so ships its own card viewable in the game. Two-week trial, then about US$6 a month. Tournaments with a 10-second auto-ignore timer. |
| Mahjong 4 Friends | American and Hong Kong | Free to play; hints as "little yellow bubbles" during play; paid tiers for the League card. |
| NMJL Online | The League's own | You must buy the paper card and a membership. Seven AI players. |
| Spades Plus / VIP Spades | Spades with a social layer | Private invite-only tables; subscriptions that unlock emoji and table colours (Spades Plus); clubs with shared experience, gifts, global chat, tournaments, daily bonus (VIP Spades, VIP at US$9.99 a month). |
| Yahtzee with Buddies | Dice | Tournaments, leaderboards, a "Prize Pass" that becomes a subscription. |
| Pogo | Web casual games | 1,000+ challenges with badges; weekly badge challenges; Club Pogo subscription removes ads; chat needs an account. |
| CardGames.io | Web card games | nv: I could not reach a current description of its friends' tables. |
| Houseparty, Piccolo, Mafia hosts | Party apps | nv. (Houseparty closed in 2021.) |

Sources: the App Store pages above for Zynga Poker and Plato;
https://apps.apple.com/app/gamepigeon/id1124197642 ;
https://boardgamearena.com/faq ;
https://www.trickstercards.com/help/play-practice-join ;
https://support.jackboxgames.com/hc/en-us/articles/15794759479959-How-do-I-join-a-game ;
https://docs.discord.com/developers/platform/activities ;
https://help.tabletopia.com/?p=90 ;
https://apps.apple.com/us/app/real-mah-jongg/id1249840399 ;
https://ilovemahj.com/kb/67000729557 ;
https://apps.apple.com/us/app/mahjong-4-friends/id1552704332 ;
https://apps.apple.com/us/app/nmjl-online/id6476651173 ;
https://apps.apple.com/app/id834185106 (Spades Plus) ;
https://apps.apple.com/app/id1119164669 (VIP Spades) ;
https://ea.com/pogo . Several of these came to me as search summaries of
those pages, not the full page.

### The most valuable ideas for Duel, best first

1. **The invite is the product: make the link perfect everywhere.**
   (Jackbox, Discord, Tabletopia: no download, no account, one code.) Duel
   already has the browser. Missing: iPhone links opening the app, a rich
   preview that names the person and the game, and the browser-to-app
   handoff as the same player (items 7, 22, 28). Vision: "connect once".
2. **Play by turn.** (GamePigeon, Board Game Arena.) The two-player games
   become something you keep going all day in a chat. It also removes the
   worst wait there is: waiting for a friend to be free at the same time.
3. **A tally for the night.** After each game the party sees one running
   board across games ("Sam 3, Ana 2, bots 1") and "Next?" with the vote
   already open. I found per-game leaderboards but no party-wide one. It
   turns moving between games into the point. Vision: "the party is the
   unit, not the match".
4. **Saved crews.** One tap re-invites the same group (push to all, party
   forms as they tap). Spades clubs and Plato groups are heavy versions;
   Duel needs only the list and the button.
5. **A league among friends.** (Zynga's seasons, BGA's three-month Arena.)
   Weekly, friends list only: who won most, biggest pot, longest streak. No
   strangers, nothing to moderate, a reason to come back on Monday.
6. **House rules per party.** (Trickster: "use your favorite house rules".)
   Jokers in Crazy Eights, nil bids in Spades, target scores: set once,
   remembered for that crew.
7. **Guided first hand.** (BGA tutorials, Mahjong 4 Friends' bubbles.) The
   first time you open Hold'em, Spades or Mahjong, the table itself walks
   one round with the existing `SpeechBubble`s. Guides exist; nobody reads
   guides in a party while friends wait.
8. **American Mahjong: Duel's own card, built into the table.** Tap the
   card to see every hand; hands you can still make stay lit and the rest
   dim (help, not answers); a hint level in settings; the Charleston with a
   "deal me in after it" skip. No rival shows the League's card for free, so
   a good free card is a real draw.
9. **Join a friend from their dot.** Presence already shows which game a
   friend is in; add Join / Watch on it, and an opt-in push "Sam started a
   party". Zynga's "join friend's table" without the casino.
10. **Reliability at shared tables.** (BGA karma.) If strangers stay: a
    quiet "left mid-hand" count per player; habitual leavers sit out a
    while. Cheap, and no chat is needed to enforce it.
11. **More to say without typing.** (Spades Plus sells emoji.) Tap a seat
    to throw a reaction at it; a few more preset lines per game. Still
    nothing to moderate.
12. **Sit beside a call, don't build one.** (Trickster and Plato built
    voice.) Friends are already on FaceTime or Discord. SharePlay and a
    Discord Activity put Duel inside the call they have (items 36, 37).
13. **"No ads. Nothing to buy. No sign-up." as the headline.** Zynga's label
    lists tracking for advertising and US$99.99 chip packs; Plato sells
    Pips. Duel's plainness is the difference: say it first in the listing.
14. **Cosmetics only, if money ever comes.** (GamePigeon+, Plato.) Sell
    looks, never chips.
15. **Rename nothing, but know: Plato's paid currency is also "Pips".** No
    legal issue that I can see; expect the comparison.

---

## 4. Ten new games, best fit first

Party size today is up to 6 (`maxPartySize`). Names below are public-domain
or generic. Avoid these registered names and their look: Yahtzee, Uno,
Phase 10, Skip-Bo, Rummikub, Scrabble, Boggle, Battleship, Connect 4,
Sorry!, Monopoly, Parcheesi, Othello, Perudo, Trouble.

1. **Hearts.** 3-5 players, bots easy. Everyone knows it; it is the obvious
   gap beside Spades. Online: passing cards and shooting the moon are both
   moments for bubbles. Build: S-M, on Spades' trick table.
2. **Yacht** (the public-domain game Yahtzee was built on; also "Generala").
   2-6, bots trivial. Online: everyone rolls their own turn at the same time
   and the sheets fill side by side, so nobody waits. Build: S-M, on Farkle's
   dice.
3. **President** (Scum). 3-6. The winner becomes President and the loser
   hands over their best cards next round: ranks carry between rounds, which
   suits a party that stays together. Fast, loud, no stakes needed.
   Build: M.
4. **Gin Rummy** (2), with **Rummy 500** for 3-4. A card platform without a
   rummy feels incomplete, and Gin is the classic head-to-head: it suits the
   name Duel. Good for play by turn. Build: M (melds are new table code).
5. **Backgammon.** 2. Dice and a doubling cube map straight onto pip
   stakes (and the counters are called pips). Deep, quick, known worldwide.
   Build: M-L; a decent bot is the work.
6. **Golf** (six-card). 2-6, nine short "holes". Flip, swap, lowest score
   wins: explained in one screen, light on hidden information, so it is safe
   to play with anyone. Build: S-M.
7. **Ludo.** 2-4. Huge audience outside the US, dice already there, bots
   trivial. ("Ludo" is generic; Parcheesi, Sorry! and Trouble are not.)
   Online: sending a friend's piece home is the whole joke. Build: S-M.
8. **Dominoes** (Draw, then All Fives). 2-4. Tiles and racks can share
   Mahjong's drawing. Another worldwide classic with almost no good no-ads
   version. Build: M.
9. **Word Grid** (a letter grid, everyone hunts words for 90 seconds, then
   compare; words others found score nothing). 2-6. Everyone plays at once,
   so there is no waiting at all, and it is unlike anything in the list.
   Needs a word list: ENABLE is public domain; avoid the Scrabble lists.
   English only. Typed words are checked against the list, so no free text
   reaches anyone. ("Boggle" is Hasbro's: don't use the name, the timer
   dome or the cube tray look.) Build: M.
10. **500 or Euchre.** 4, partners. 500 is Australia's own card game,
    Euchre the American Midwest's; both reuse Spades' partners, bidding and
    tricks. Pick by where the players are. Build: M.

Runners-up: Oh Hell (S, on Spades), Palace / Shithead (M, 2-5, a student
classic), Thirty-One (S), Mancala (S, 2), Dots and Boxes (S), Cribbage (M),
Checkers (S-M), Durak (M), Spite and Malice (the folk game behind Skip-Bo),
Contract Rummy (behind Phase 10), Tile Rummy / Okey (behind Rummikub).
For Tabletop rather than the games list: a Werewolf / Mafia night dealer
(roles dealt to phones, a host's script). "Werewolf" and "Mafia" are
generic; "Ultimate Werewolf" and "One Night" are not.

Not recommended: reaction games (Speed, Slapjack). A move takes 0.3-0.6 s to
reach the other phone; these need under 0.1 s.

---

## 5. My own observations, most important first

1. **Cost and scale, roughly.** From the audit's per-call numbers: a player
   who spends half an hour in a party (three games) or twenty minutes at a
   shared table costs about 600-1,000 Firestore reads and 200-300 writes a
   day, and 150-400 calls to the referee. A bots-only player with the app
   open half an hour still costs about 40 reads and 25 writes (the two-minute
   hello, wallet reports, profile saves). If half of daily players go online:

   | Daily players | Reads / day | Writes / day | Firestore | Cloud Run | About, a month |
   |---|---|---|---|---|---|
   | 100 | 42,000 | 14,000 | inside the free 50,000 / 20,000, just | free | US$0 (+ a warm instance if chosen) |
   | 1,000 | 420,000 | 140,000 | US$8-15 | about US$5 | US$15-20 |
   | 10,000 | 4.2 m | 1.4 m | US$80-150 | US$80-140 (1-2 instances busy all day, 37 m calls) | US$150-300 |

   Prices assumed, not checked today: US$0.03-0.06 per 100,000 reads,
   US$0.09-0.18 per 100,000 writes, Cloud Run US$0.000024 per vCPU-second
   and US$0.40 per million requests. Free quotas are as the code's
   `FreeTier` has them and as Firebase's page says (50,000 reads, 20,000
   writes a day, one free database).
   https://firebase.google.com/docs/firestore/quotas
   Where it gives first, in order: (1) seats at the shared tables, 44 in
   the world (checklist 9); (2) the free tier, at about 60-80 online players
   a day, after which it simply costs cents; (3) the AUD 10 budget alert, at
   about 1,000 daily players; (4) one moderator. The referee itself (4
   instances x 80 calls at once) is good well past 10,000 daily players.
   Writes, not reads, are the tight side: the heartbeat and table check-ins
   you are already changing are the biggest lever.

2. **The wallet trusts the phone for bot games** (checklist 8). Worth
   repeating because it is the one integrity hole that strangers make
   matter.

3. **What a phone can know about other hands** differs by game (checklist
   34). Decide which games may ever be played with strangers and keep the
   list in `docs/dev/online.md`, so a future "quick match" does not open
   Spades to people who can read the seed.

4. **The privacy paperwork has drifted behind the code** (checklist 5).
   RELEASE.md 1.6 records answers from before push, devices, the synced
   profile and the browser. Make "update PRIVACY.md and both forms" a line in
   the batch routine whenever a new field goes to the server; CLAUDE.md
   already says so for Play.

5. **`docs/ONLINE.md`'s roadmap is stale** (it still shows the server
   wallet, invite links and voting as not done). Harmless, but it is the
   file a new session reads to learn what exists.

6. **Hangups: the ones I can see from the code.** Cold starts (item 16).
   The launch curtain's 2.6 s minimum on every launch (audit-app.md; a
   shorter one after the first run is already on your list). The sound pool
   loading 27 files into 62 players one after another on phones, which may
   hold the curtain up to 4 s: the `startup:` line in a debug report from a
   real phone answers it. Shared-table check-ins as separate calls every 3-5
   s. A move's answer carrying the whole match (14 KB for late Spades), then
   the listener delivering it again. Australia is about 250 ms from
   `us-east4` on every call: fine for turns, felt on rapid taps at
   blackjack.

7. **Recovery is good on one platform and thin on the others.** Android's
   backup carries the restore key and iPhone keeps the player in the
   keychain, so a reinstall is the same player. A browser that clears its
   data, or a lost phone, is not, unless a second device was linked. A code
   to write down closes it (item 31).

8. **No way to see errors from the field** (item 18) is the gap that will
   cost the most time in the first month, because every public bug report
   will be "it froze" with nothing behind it. The debug report (hold About)
   is excellent; almost nobody outside the testers will find it. Consider a
   "Send a report" button in Settings that posts it to the referee with the
   player's say-so.

9. **The site has one page.** Flutter draws to a canvas, so search engines
   and link scrapers see only the head of `index.html`. A small static
   landing page (what Duel is, screenshots, store badges, the legal pages)
   is also what both stores want as marketing and support URLs. The PWA
   manifest is sound (maskable icons, id, categories); adding `screenshots`
   gives Chrome's richer install sheet.

10. **Colour is carrying meaning in places.** Hands sort by alternating suit
    colour, which is good; there is no four-colour deck or pattern option,
    and Four in a Row's discs differ by colour alone. A "colour-blind
    friendly" switch (four-colour suits, a mark on one player's discs) is S
    and reads well in a listing.

11. **Store text should be written once in en-AU and copied to en-US and
    en-GB** listings, so US and UK searches match local spelling
    ("practice" / "practise", "color").

12. **Seven-day reminders.** There is a daily streak and daily challenges,
    but no opt-in "your streak ends tonight" push. Under Apple 4.5.4 a
    promotional push needs an explicit in-app opt-in and an off switch; build
    it that way or not at all.

13. **A second moderator and a written routine** (what gets a name reset,
    what gets a pause, how long) before strangers arrive. The tools are
    there; the policy for using them is not written down.

---

### Not verified, in one place

- Whether the 12-tester rule binds this developer account, and how many
  testers are opted in now.
- The IARC ratings Play has already issued for Duel per region (Play
  Console > App content > Content rating shows them). Australia's
  classification site timed out; Apple's page and a University of Sydney
  note say simulated gambling means R 18+ there. PEGI 18 for games that
  teach gambling is from secondary sources.
- Flutter 3.47.8's target API number (no SDK in this session).
- The App Store Connect record's current name, and whether "Duel" is free.
- Firestore and Cloud Run prices; the warm-instance cost.
- What Apple does at upload for a missing privacy manifest; the EU trader
  question; a written "24 hours" for report handling.
- Whether any country other than South Korea restricts 18+ simulated
  gambling apps on either store; Google Play's own rule for Korea.
- Any trademark registration for BANK! (the product and its app exist).
- CardGames.io, Houseparty, Piccolo, Mafia-host apps; Discord's game list.
- The state of Texas SB 2420 and similar laws this month.
