# Build and release pipeline (details)

The rules that matter every session are in CLAUDE.md; this is the detail.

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
- No Mac free: the `ios` job is cancelled without starting ("not acquired
  by Runner"). `ios-retry.yml` runs after every Build and starts it again,
  up to three times (2, 10 and 20 minutes later). It only works from
  `main`; for a branch build, rerun the failed jobs by hand.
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
  the `promote-closed.yml` workflow (Claude runs it after every push to
  `main`; `to`: play, testflight or both) promotes the newest build on
  internal testing to the closed track (`alpha`), which Play reviews. Leave
  the build number empty for Play (Darkroom: with one, fastlane once said
  internal had no releases). Its testflight half (x.y.0 builds, others when
  Luca says so; give it the build number) sends a build to TestFlight's external group "Friends" and submits it for Apple's beta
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
