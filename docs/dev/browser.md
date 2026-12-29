# The browser version: how the code works

Decisions: `docs/WEB.md`. Read this before touching web or desktop code.

- https://duel.dingodigital.app (Cloudflare Pages, project `duel`): the
  same app built for the web. `web/` holds only our files (index with the
  yellow loading screen, `flutter_bootstrap.js` without a service worker,
  manifest, icons from `make_icons.py`, `_headers`, `_redirects`,
  `.well-known/assetlinks.json`); CI's `web` job (build-apk.yml, main only,
  after `check`, the release doesn't wait) builds it with `--wasm` (skwasm;
  `_headers` sets COOP / COEP credentialless so it gets its own thread;
  the JS build is the fallback, for Safari and Firefox: `plainWebEngine`) and deploys it with
  wrangler when `CLOUDFLARE_API_TOKEN` / `CLOUDFLARE_ACCOUNT_ID` exist.
  The build cuts `MaterialIcons-Regular.otf` to the icons it uses and
  `_headers` caches `/assets/*` for a week, so CI renames the font by its
  content (`MaterialIcons-<hash>.otf`, FontManifest.json to match): a new
  icon never meets last week's font.
- The first address, duel.darkroomcamera.app, only forwards (`web/moved.js`,
  first thing in `index.html` and the legal pages): a browser keeps its
  player per address, so the new one asks the old one for it once, before
  Duel starts. Keep the old address on the Pages project, or players who
  haven't been back yet lose theirs. Test: `node tool/web/moved.cjs` after a
  web build.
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
  cursor, hover lift; always wrapped, so toggling `onTap` keeps the tree;
  cards in a hand: `HandFan` + `.liftsAt`, keys via `HandFocus`, app.md),
  `ContextMenuRegion` for right-click menus (the browser's is off on the
  web), `GameKeys` per game screen (one per screen: it autofocuses; plain
  keys only, not while typing), `Desktop.keyTip` (key hints in tooltips,
  desktop browsers only), `MouseDragScroll` for sideways lists,
  `WheelStep`. `ToonButton`: Tab / Enter / Space, right click = its
  `onLongPress`. Touch words: `Desktop.words` (click, not tap; app.md);
  Who's first (`TurnPicker`) takes clicks: each player clicks a spot,
  a click on one takes it back, then wait. Debug menu: Settings, Developer (hold About 5 s to unlock), or right-click
  it twice on desktop (`DebugDoor`). index.html: Ctrl + wheel zooms the
  page, no overscroll / selection, `beforeinstallprompt` kept for
  `WebPage.install`; the tab title follows `Doing` (`tabTitle`).
- Join links `/j/CODE`: `JoinLink` (`core/online/join_link.dart`; Share +
  QR on the party screen), `JoinLinkWatcher` under the welcome screen joins
  via `openInvite`; Android App Links in `AndroidManifest.xml` (Flutter
  deep linking hands the path over as a route); `assetlinks.json` needs
  Play's app signing SHA-256 (in). Referee CORS: `server/lib/src/cors.dart`.

## Full speed in Chrome on Android (a trial in 1.14.7, for everyone since 1.17.1)

Chrome on Android sends a page 60 frames a second at most, on any screen
(`kThrottleMainFrameTo60Hz` in Chromium's `cc/base/features.cc`, on by
default there); a worker's `requestAnimationFrame` isn't held
(`kThrottleOffscreenCanvasTo60Hz`, off). `web/frames.js` stands in for the page's
`requestAnimationFrame` and for Flutter's on-screen canvas context, so
Flutter itself is unchanged; look at both again when Flutter moves
(`frame_service.dart`, `render_canvas.dart`). It relies on how Chrome
behaves today. Measured on the Pixel: 120, unless battery saver is on (then
the screen itself is at 60). Frames on time can still step unevenly, so
pictures are shown a fixed two beats after they were asked for (one at 60),
and touch moves, which come on Chrome's rhythm, are held back and worked out
for each beat (a few ms before it, learnt from each drag). They come early
through `pointerrawupdate`, whose `clientY` is measured from the outer page's
top when Duel is in an iframe (a Chrome bug, reproduced in 143; the Dingo
Digital app shows Duel that way): `frames.js` learns the difference from the
`pointermove` of the same moment. `tool/web/frames_nested.cjs` checks it.
`tool/web/frames_sim.cjs` runs the real script on a pretend 120 Hz clock,
measures how even the steps are, and plays a minute on phones that can and
can't keep up. It's on wherever Chrome holds pages, unless
`localStorage['duel.frames']` is `off` (the switch in Performance). A worker
that breaks, or a phone that stays late for about ten seconds of moving, goes
back to 60 and is noted (`rest <ms>`) for two weeks; `on` (chosen by hand) is
never undone for lateness. Check: `tool/web/frames.cjs`; the real rate only shows on a
phone (Performance > Copy: "Faster frames" and "drawn at N Hz").

**Inside dingodigital.app** (its installed app shows Duel in an iframe):
isolation, and with it skwasm's own drawing thread, only comes if the hub's
page is isolated too, its iframe says `allow="cross-origin-isolated"`, and
Duel sends `Cross-Origin-Resource-Policy: same-site` (`web/_headers`; not on
`/icons/` and `share.png`, which other sites show). An isolated hub without
that header can't show Duel at all, so Duel goes live first. After touching
`_headers` or `web/frames.js`: `node tool/web/framed.cjs player.json`.
