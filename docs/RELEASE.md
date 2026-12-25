# Release roadmap

Where Duel stands on the way to a public release on Google Play and the
App Store. Tick items as they land (`[x]`), note who does what (L = Luca in
a console / on a phone, C = Claude in the repo).

## 1. One-time Google Play setup

Do these in this order: the first .aab has to be signed with the real
upload key, because whatever key signs the first upload becomes the app's
upload key on Play.

- [x] **1.1 Repo secrets and variable** (L). GitHub > Delectible/Duel >
  Settings > Secrets and variables > Actions.
  - Secrets tab > New repository secret:
    - `ANDROID_KEYSTORE_BASE64`: the whole contents of
      `ANDROID_KEYSTORE_BASE64.txt` (one long line).
    - `ANDROID_KEYSTORE_PASSWORD`: the password Claude gave you.
  - Variables tab > New repository variable: `PLAY_RELEASE_STATUS` =
    `completed`.
  - Keep `duel-upload.jks` and its password somewhere safe (password
    manager / Drive). Never put it in the repo. If it's ever lost, Play
    Console > Test and release > App integrity > "Request upload key
    reset" fixes it (Play App Signing holds the real signing key).
  - Then tell Claude, who starts a build signed with that key.
- [ ] **1.2 Create the app** (L). Play Console > Home > Create app: name
  **Duel**, default language English (Australia) – en-AU, **App**, **Free**,
  tick the declarations > Create app. The package name is set by the
  first upload (`com.dingo.duel`; it can never change).
- [x] **1.3 First .aab by hand** (L). Test and release > Testing >
  Internal testing > Create new release > (accept Play App Signing if
  asked) > upload `Duel-N.aab` from the signed build in 1.1 > release
  name/notes are filled in > Next > Save and publish (or "Roll out").
  Testers tab: add an email list with your own Google account and open the
  "Join on the web" link once on your phone. If Play won't roll out yet,
  it lists what's missing under Dashboard > "Set up your app" (usually
  items from 1.6).
- [x] **1.4 Give the service account the app** (L). Play Console (account
  level, not inside the app) > Users and permissions > find Darkroom's
  service account (`…@….iam.gserviceaccount.com`) > Manage > App
  permissions > Add app > **Duel** > tick: View app information;
  Release apps to testing tracks; Manage testing tracks and edit tester
  lists; Edit store listing, pricing & distribution > Apply > Save changes.
  (If it already has account-wide permissions it covers Duel too.)
- [x] **1.5 Secret `PLAY_SERVICE_ACCOUNT_JSON`** (L): same place as 1.1,
  paste the full JSON key file of that service account (the one used for
  Darkroom; GitHub can't show Darkroom's copy back, so if you don't have
  the file: Google Cloud Console > IAM & Admin > Service accounts > that
  account > Keys > Add key > Create new key > JSON). From now on every
  `main` build goes to internal testing by itself. If the `play` job says
  "Only releases with status draft may be created on draft app", set
  `PLAY_RELEASE_STATUS` to `draft` until 1.3 is rolled out, then back to
  `completed`.
- [x] **1.6 App content** (L; 2026-10-23). Play Console > Duel > Policy and programs >
  App content. Answers for Duel as planned (online play, accounts):
  - **Privacy policy:**
    `https://github.com/Delectible/Duel/blob/main/docs/PRIVACY.md`
  - **Ads:** No.
  - **App access:** All functionality is available without special
    access (until sign-in exists; then add a test account here).
  - **Content rating:** start questionnaire > email > category **Game** >
    violence, sex, language, drugs, crude humour: No. Simulated gambling:
    **Yes** (Hold'em with chips and pip stakes). Users can interact or
    exchange content: **Yes** (online play). Shares location: No. Digital
    purchases: No. Save > Submit.
  - **Target audience:** 13–15, 16–17, 18 and over (not under 13: that
    brings in the Families policy). Appeals to children: No.
  - **Data safety** (what the app sends today, 2026-10-23): collects data:
    Yes; encrypted in transit: Yes; account creation: **No** (online play
    signs in anonymously: no sign-up, email or password); deletion
    requests: Yes,
    `https://github.com/Delectible/Duel/blob/main/docs/PRIVACY.md#deleting-your-account`.
    Data types, each collected (not shared, not ephemeral), **optional**
    (bot games send nothing), purpose App functionality:
    - Personal info > **Name** (the profile name, shown to your party).
    - Personal info > **User IDs** (the anonymous account ID).
    - App activity > **App interactions** (parties, moves, results).
    Not collected: email, device or other IDs, location, contacts, photos,
    financial info, crash logs, diagnostics. Revisit when email sign-in,
    notifications or the server wallet arrive.
  - **Government apps / Financial features / Health / News:** No / none.
- [x] **1.7 Store listing** (L, C; 2026-10-23: 7 phone screenshots from
  `test/store_shots_test.dart`). Run Actions > "Play Store listing" >
  Run workflow: it uploads the title, descriptions, icon and feature
  graphic from `fastlane/metadata/android/en-AU/`. Store settings: category
  **Games > Card**, contact email. Play needs at least 2 phone screenshots
  before closed testing / production: upload them in Main store listing
  (C can stage them from screen tests later).
- [~] **1.8 Closed testing** (L). Build 28 promoted 2026-10-23; waiting on
  Play's review. Test and release > Testing > Closed
  testing > the "Closed testing - Alpha" track > Manage track:
  - Testers > Google Groups: `darkroom-closed-testing@googlegroups.com`;
    feedback email or URL > Save.
  - Countries / regions: add Australia (or all) > Save.
  - Then Actions > "Promote to closed testing" > Run workflow (empty build
    number = newest internal build), and Publishing overview > Send for
    review. Testers join at
    https://play.google.com/apps/testing/com.dingo.duel.

## 2. Google Play, towards production

- [ ] **12+ testers opted in to closed testing for 14 days in a row**
  (Google's rule for new personal developer accounts, per app). Then
  Dashboard > "Apply for production access". (L)
- [ ] Real screenshots and art. (C / L)
- [ ] Production release with a staged rollout. (L)

## 3. App Store (iPhone)

- [ ] First run of the sideloaded .ipa on an iPhone. (L)
- [x] Apple Developer Program membership. (L)
- [x] TestFlight from CI, as Darkroom does it (first upload: build 27,
  2026-10-23; Firebase's Google-signed frameworks have their signatures
  stripped before the export): on `main` the ios job
  archives unsigned and the export signs with Apple's cloud-managed
  certificate (`-allowProvisioningUpdates` + an App Store Connect API key)
  and uploads; CFBundleVersion = run number; iPhone and iPad. (C: done in
  build-apk.yml.) L: App ID `com.dingo.duel`, the app in App Store
  Connect, and the repo secrets APPSTORE_KEY_ID / APPSTORE_ISSUER_ID /
  APPSTORE_KEY (the .p8 text, Admin role) / APPLE_TEAM_ID (the same key
  as Darkroom's works).
- [ ] **Before April 2027: build with the iOS 27 SDK (Xcode 27).** Apple
  warned on build 41 (ITMS-90725, made with iOS 26.5) that uploads after
  that need it. The ios job already picks the newest Xcode on the runner
  and warns while the SDK is under 27; check the warning is gone (move
  `runs-on` to an image with Xcode 27 if `macos-latest` lags). (C)
- [ ] TestFlight testers: internal first, then external (needs a light
  beta review). (L)
- [ ] App Store Connect listing, privacy labels (section 4), App Review.
  The words are in `fastlane/metadata/ios/` (name, subtitle, keywords,
  description, review notes): paste them in.
- [ ] `Legal.playPublic = true` (the browser's Google Play line).
- [ ] `web/about/index.html`: uncomment the Android button, and say so for
  iPhone once its page exists.
  (L / C)

## 4. Store rules and safety (1.13 for testers, then 2.0)

Built in 1.13 (details and switches: `docs/dev/online.md`, Store and
safety):

- [x] Delete my data in the app (Settings > Your data) and a web page for
  it (`/delete`). (C)
- [x] Block a player; blocked list in Settings. (C)
- [x] Terms (`docs/TERMS.md`, `/terms`), privacy page (`/privacy`),
  support page (`/support`), links in Settings and on the first screen. (C)
- [x] 18 or over, asked once. (C)
- [x] Moderators' switches: shared tables, minimum and latest version. (C)
- [x] Pips can't be minted from a device; suspensions follow the device;
  error reports reach the desk; call-speed limit; helper text screened;
  moderators notified of reports. (C)
- [ ] Seed-dealt hands (Crazy Eights, Go Fish, Spades, Blitz) moved to
  referee-dealt hands: its own batch. (C)

For Luca, before 2.0 goes public:

- [ ] **A support address.** Put it in `Legal.supportEmail`
  (`lib/core/legal.dart`) and at the `OWNER:` comments in
  `web/support/index.html`, `web/delete/index.html`, `docs/TERMS.md`
  (then `python3 tool/legal_pages.py`). Until then Contact opens the
  support page, which points at GitHub issues.
- [ ] **App Store id** in `Legal.appStoreId`, and `Legal.testFlight` to
  false, once the App Store page exists (until then Update opens
  TestFlight and the rating card never shows on iPhone).
- [ ] **Read `docs/TERMS.md`** (a plain first draft, not legal advice):
  who "we" is, the governing law, the address.
- [ ] **IAM:** give the referee's service account
  `roles/firebaseauth.admin` so Delete my data can erase the anonymous
  sign-in too (without it everything else is still deleted and the app
  forgets the sign-in on the device).
- [ ] **Deploy order:** rules and the TTL policies (`deleted`, `oops`)
  ride the `online` workflow; nothing by hand.
- [ ] **Play > App content > Privacy policy:**
  `https://duel.dingodigital.app/privacy`.
- [ ] **Play > App content > Data safety.** Collects data: Yes. Encrypted
  in transit: Yes. Account creation: No (anonymous sign-in). Deletion:
  Yes, in the app, and `https://duel.dingodigital.app/delete`. Each
  type: collected, not shared, processed on the server (not ephemeral):
  - Personal info > **Name**: optional; App functionality.
  - Personal info > **User IDs** (the anonymous account ID): optional;
    App functionality, Fraud prevention and security (suspensions, wallet
    flags).
  - Device or other IDs > **Device or other IDs** (the install ID, the
    notification token): optional; App functionality, Fraud prevention
    and security (a suspension follows the device).
  - App activity > **App interactions** (parties, moves, results, what
    you're doing for friends to see; since 1.14 a new player's first steps,
    for the daily totals on the Launch tab): optional; App functionality,
    **Analytics**.
  - App activity > **Other user-generated content** (names typed into
    helpers; the face you built): optional; App functionality.
  - App info and performance > **Crash logs** and **Diagnostics** (error
    reports): optional (the Settings switch); Analytics (fixing bugs).
    Not tied to the user.
  - Not collected: email, phone, address, location, contacts, photos,
    files, messages, audio, financial info, purchases, health, web
    history, advertising ID.
- [ ] **Play > Content rating:** as 1.6 (simulated gambling: Yes; users
  interact: Yes). New answers if asked: users can block and report;
  no chat or shared media.
- [ ] **Play > Target audience:** 18 and over only (the app asks).
- [ ] **Play > UGC policy check:** terms accepted before play (first
  screen), report and block in the app, moderators with a desk: all in.
- [ ] **App Store Connect > App Privacy.** Tracking: No. Purpose for all:
  App Functionality (diagnostics and, since 1.14, Product Interaction:
  also Analytics).
  - Data linked to you: Contact Info > **Name** (the display name);
    Identifiers > **User ID**, **Device ID** (install ID, push token);
    User Content > **Gameplay Content**, **Other User Content** (names
    typed into helpers); Usage Data > **Product Interaction**.
  - Data not linked to you: Diagnostics > **Crash Data**, **Other
    Diagnostic Data**.
- [ ] **App Store Connect > Age rating:** Simulated gambling: Frequent
  (the top band); unrestricted web access: No; user-generated content:
  Yes, with the block / report / moderation answers above.
- [ ] **App Review notes:** no sign-in needed; "Delete my data" is in
  Settings > Your data; pips can't be bought or cashed out.
- [ ] **For 2.0:** decide the shared tables (Admin > Switches closes
  them), set `latestVersion` after each release, and `minVersion` only
  when old apps must stop.

## 5. Hear about trouble first

The code half is in (1.14): when one error passes 20 in an hour, the
moderators' devices get a notification (once per error every six hours,
three a day at most). Turn notifications on for Duel on your phone, or it
can't reach you. The three below cover what the code can't say about
itself: the server being down, slow or expensive. All are Luca's, at
console.cloud.google.com with the project the referee runs in picked at
the top. (Button names were written from memory in December 2026: if one
has moved, look for the nearest match.)

- [ ] **5.1 Where alerts go** (once). Menu > Monitoring > Alerting > **Edit
  notification channels** > Email > **Add new** > your email address, name
  "Luca" > Save. For a buzz on the phone too: install Google's "Google
  Cloud" app, sign in with the same account, and it appears under Mobile
  devices on the same page.
- [ ] **5.2 Alert: server errors.** Monitoring > Alerting > **Create policy**.
  1. **Select a metric** > untick "Active" if the list looks empty > Cloud
     Run Revision > Request_count > **Request Count** > Apply.
  2. **Add filter**: `service_name` = `duel-referee`. Add another filter:
     `response_code_class` = `5xx`.
  3. Transform data: Rolling window **5 min**, Rolling window function
     **delta**. Under "Across time series": Time series aggregation **sum**.
  4. Next. Condition type **Threshold**; Alert trigger **Any time series
     violates**; Threshold position **Above threshold**; value **5**.
     Condition name "Server errors".
  5. Next. Notification channels: Luca (and the phone). Incident
     autoclose duration: **1 hour**. Documentation: "Desk > Admin >
     Errors says which; Desk > Usage > Server details has the routes."
  6. Name "Duel: server errors" > **Create policy**.
- [ ] **5.3 Alert: slow answers.** Create policy again.
  1. Metric: Cloud Run Revision > Request_latencies > **Request Latency** >
     Apply.
  2. Filter `service_name` = `duel-referee`.
  3. Rolling window **5 min**, Rolling window function **delta**; Time
     series aggregation **95th percentile**.
  4. Next. Threshold, Any time series violates, Above threshold, value
     **3000** (milliseconds). Open **Advanced options** > Retest window
     **10 min**, so one cold start in a quiet hour doesn't set it off.
     Condition name "Slow answers".
  5. Next. Same channels, autoclose 1 hour. Name "Duel: slow answers" >
     **Create policy**.
- [ ] **5.4 A second budget alert.** Menu > Billing > the account that pays >
  **Budgets & alerts**. The AUD 10 one stays. **Create budget**:
  1. Name "Duel: act now". Time range Monthly. Projects: only this one.
     Services: all. Leave the credits boxes as they are. Next.
  2. Budget type **Specified amount**, **AUD 50**. Next.
  3. Thresholds: 50 % **Actual**, 100 % **Actual**, and 100 %
     **Forecasted**. Tick **Email alerts to billing admins and users**. If
     "Link Monitoring email notification channels" is offered, tick it and
     pick Luca.
  4. **Finish**.
  - A budget only sends email: it doesn't stop anything or cap the bill,
    and costs show up some hours late.
- [ ] **5.5 See one arrive.** On 5.2, change the filter to
  `response_code_class` = `2xx` and the value to **0**, play a game, wait
  for the email (up to ten minutes), then put `5xx` and **5** back.

## 6. Play Games and Game Center

Everything is built and stays hidden until these are done (backing up a
player, achievements, friends from Play Games). Best on a computer. Android
and iPhone don't depend on each other: do 6.1 to 6.6 for Android, 6.7 for
iPhone.

**Android (Google Play Games)**

- [ ] **6.1 Make the project** (L). Play Console > Duel > Grow users > Play
  Games Services > Setup and management > Configuration > "Yes, my game
  already uses Google APIs" > pick Duel's Firebase project > Use. If it asks
  to enable the Google Play Game Services API, do. The number under the
  game's name is the **Project ID**.
- [ ] **6.2 Consent screen** (L), if it says one is needed: Configure > open
  Google Cloud > app name Duel, your email twice, External > add the scopes
  `games` and `games_lite` > **Publish app** (no Google review for these).
- [ ] **6.3 Two credentials** (L), on the same Configuration page:
  - Add credential > **Android** > Create OAuth client > Android, package
    `com.dingo.duel`, SHA-1 from Play Console > Test and release > App
    integrity > App signing > **App signing key** certificate (not the
    upload key's) > Create > Done > pick it > Save.
  - Add credential > **Game server** > Create OAuth client > **Web
    application**, name "Duel referee" > Create. Keep the **client ID** and
    **client secret** it shows > Done > pick it > Save.
- [ ] **6.4 Give them to the referee** (L). GitHub > Delectible/Duel >
  Settings > Secrets and variables > Actions:
  - Secrets > New: `PLAY_GAMES_CLIENT_SECRET` = the client secret. **Only
    there**, never in chat or the repo.
  - Variables > New: `PLAY_GAMES_CLIENT_ID` = the client ID;
    `PLAY_GAMES_APP_ID` = the Project ID.
- [ ] **6.5 Achievements and testers** (L). Play Games Services > Setup and
  management > Achievements > Import > `duel-achievements.zip` (Claude makes
  it: `tool/games/play_zip.sh`). Then Testers > Release tracks > Add tracks >
  Internal and Closed testing, and add your own Google account under
  Testers.
- [ ] **6.6 Tell Claude** (L): the Project ID, the client ID, and the text
  from Achievements > **Get resources** (all fine to paste in chat). Claude
  then fills in `GamesConfig` and `res/values/games.xml`, bumps the version
  and builds. After you've tried it: Play Games Services > Publishing >
  publish. It must be published before the public release.

**iPhone (Game Center)**

- [ ] **6.7 Switch it on** (L). developer.apple.com > Identifiers >
  `com.dingo.duel` > tick **Game Center** (it may be on already) > Save. App
  Store Connect > Duel > the app version's page > Game Center: on. GitHub
  variable `GAME_CENTER` = `on`. Then tell Claude, who turns on
  `GamesConfig.gameCenterOn`, adds `com.apple.developer.game-center` to
  `Runner.entitlements`, and works out the quickest way to get the
  achievements in (ids `duel.<id>`).

**The store forms, when it goes live** (L):

- Play > Data safety: add **Contacts** (the Play Games friends list): optional,
  processed ephemerally, App functionality. The rest is covered by section 4.
- App Store Connect > App Privacy: nothing new.

## Log

- 2026-10-10: repo, placeholder app and pipeline set up (build 1).
- 2026-10-10: build 1 (public test key) was the first upload, so Play
  registered the test key as upload key (SHA1 9C:9E:EA…). Upload key reset
  to the private key (SHA1 43:F2:1B…) requested 2026-10-11; valid from
  2026-10-12 14:00 UTC. `play` uploads fail until then; afterwards re-run
  build 2's `play` job.
- 2026-10-12: upload key reset done. Build 8 (0.5.0) re-run at 14:17 UTC:
  `play` uploaded to internal testing. Automatic uploads work from here
  (builds 3–7 never reached Play; 8 includes everything).
