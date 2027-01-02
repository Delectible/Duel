# Duel lessons

Things learned the hard way on this repo. Generic habits (shared with
Darkroom) are in `docs/method/LESSONS.md`.

## Working with Luca
- He judges sound by ear and says so bluntly ("washing machine", "car
  without tyres"): believe it, don't defend it. For sound / music, offer
  2–3 short A/B clips before committing a direction.
- "push" or "push when done" counts as "push to main" for that batch.
  "promote" = run `promote-closed.yml` once the build is on internal
  testing.
- He tests on a phone and in a desktop browser at once (same player on
  both): anything online gets tried on two devices.

- Lessons go to the hub's session: find it with `list_sessions` (title
  "Dingo Digital site management hub") and tell it (`send_message`) about new
  entries in `docs/method/CHANGES.md`.

## CI and tests
- Before a main push run `test/sweep_test.dart` and `test/desktop_test.dart`
  (~1 min each) besides the batch's own tests: build 61 failed because a
  new first-time overlay (BS Ghost card) covered the guide button. Any new
  overlay must be closable by the sweep (it taps `Key('intro ok')`).
- Landscape phones (`phones` in `test/screens.dart`, `small_land`) are
  where new top-bar buttons overflow; give side-panel buttons a compact
  form.
- No Android SDK locally: CI is the only native compiler; treat new native
  plugins as the riskiest part of a batch.
- Tooling: Flutter 3.47.8 and a Dart SDK live in the scratchpad (download
  the pinned tarball from storage.googleapis.com if missing, ~10 min; the
  Dart SDK alone runs `server/` tests: `dart test -x emulator`). Format
  with `dart format -l 110`.
- Overlap hunting that worked: a scratch widget test plays bot games at
  each phone / desktop size with bots forced to talk, saves PNGs every few
  hundred ms (`SHOTS=dir`) and checks every frame's `SpeechBubble` rects
  against faces, plates, badges and cards. Bubbles go through
  `bubbleSpot` / `BubbleAt` (table_bits.dart) now: use them for any new
  game.
- Layout clashes came up three times (poker bubbles, Liar's Dice seats,
  Blackjack chips) and tests passed each time: they only show in
  screenshots. For any table change, look at the `small` and `small_land`
  PNGs mid-reveal (cups lifted, everyone talking), and give anything that
  pops up (bubbles, lifted cups) its own room: a fixed slot smaller than
  the bubble lets it spill under the next widget.
- `Toon.on(colour)` once gave dark text on dark tiles in light mode (it
  fell back to `fg`); it now picks ink above luminance 0.2, light text
  below, the same in both modes. Check new tile colours in light mode.
- Page changes: Flutter's Android default (predictive back with a
  FadeForwards fallback) takes 450 ms and the home slides under your
  finger meanwhile, which read as "touches don't register". `Toon.theme`
  sets a quicker builder; keep `enableOnBackInvokedCallback` in the
  manifest so the hold-to-peek back works.
- A `MouseRegion` between a `Draggable` and its `GestureDetector` swallowed
  drags in widget tests (chip bank, 68.10): wrap the Draggable from
  outside instead.
- Agent worktrees start from `main`, not the work branch: tell each to
  merge the work branch first when it builds on unreleased work. Two
  agents each added a widget with the same name (`Appear`): analyze
  right after every merge.
- Parallel agents in worktrees: give each its own files; the clashes on
  merge were always the shared lists (`api.dart` routes, the TTL line in
  `online.yml`, `docs/dev/app.md`). Keep both sides, then re-run the
  version-gated online tests (a new `gameSince` needs the version bump).
- Browser checks: Playwright against a local `flutter build web --wasm`
  served with COOP / COEP headers; change the DPR through CDP
  (`Emulation.setDeviceMetricsOverride`) to reproduce zoom glitches.
- Blank icons on the live site only (the chip bank's one-device choice,
  poker's Hole cam, 71.11): Flutter web cuts the icon font to each build's
  icons but keeps its file name, and Cloudflare served a week-old font
  without the new ones. CI now names the font by its content. A blank icon
  in the browser: check the served font's age before the code.
- A `setUp` inside a `for` loop but outside a `group` runs before every
  test, so the last value wins: the sweep and desktop tests ran dark only
  until each look got its own `group` (71.3).
- `find.descendant(..., skipOffstage: false)` still skips offstage pages
  unless the inner finder says so too (`find.text(t, skipOffstage: false)`);
  a "menus are gone" check passed with the menus there until it did.

- Widget tests run games at pace 0 with a frozen `DateTime.now`: a rule
  keyed on wall-clock time ("away 5 s") never fires there, and a check
  that passes either way proves nothing. Key rules on state (hands
  behind), and break the fix once to see the new test fail (70.3).

## Music
- Real tempos of the CC0 tracks were 1.5x the first estimate (lounge 129,
  tiki 102, lofi 158, tavern 173, arcade 77): check beats by ear / grid.
- Gapless loops: mp3 can't loop cleanly; AAC with our edit list can
  (`tool/music/encode_loop.py`, checked by `test/music_test.dart`);
  ffmpeg's AAC alone does not trim end padding. ExoPlayer uses the edit
  list only if delay and padding are each under 4 frames; keep length a
  multiple of 1024.
- Loop finding: spectral match first, then onset envelope, then waveform;
  30 ms crossfade. Low match scores need `--min` lowered.
- Brushes from samples sounded bad every time; recorded soft ride (Swirly
  Drums, gentle layers, low-passed ~4 kHz) was accepted; synthetic ride
  was "too aggressive". Swirly Drums: sparse checkout only. Salamander
  piano needs a credit per track that uses it: grep tracks.py.
- On the web every pick played the same song until a reload: one stuck
  load held every later one. The browser's player now starts fresh per
  track, streams it from its address and gives up on a load after 20 s
  (66.1).

## Online
- The referee has no scheduler: tables and parties only move when a phone
  calls. Anything "after N minutes" must be applied lazily on the next
  call (lobby, tick, the hourly sweep riding on hellos), and the caller's
  own first call after a long absence must see the result, not undo it
  (67.5: a relaunch's check-in re-seated a player gone for days).
- Play's pre-launch robots: offline on Test Lab devices, no hello before
  a name, and the sweep forgets one-visit players a day later; robots now
  type names (Alex, PlayerOne), one per build.
- Firestore queries ordered or filtered on a field skip docs without it,
  and TTL never deletes them: the mod desk's count said 15 parties while
  the list was empty (67.1). Compare counts with lists.
- A move made "aside" after a hand (poker's Show) reaches other phones
  after they've moved on unless they wait for it: hold the table while
  someone may still act, and say it late rather than drop it (70.1).
- Two devices, one player: check-ins are per device; a hidden laptop must
  never sit out the phone's seat (66.6).
- Flutter web (skwasm): text can be measured wrong after a window / DPR
  change or on returning to the tab; main.dart reassembles 0.7 s after
  `didChangeMetrics` (66.8).
- An entrance animation moves what tests scroll to: `scrollUntilVisible`
  on the first frame aimed at a home tile 10 px low and the tap missed.
  Settle first (`openFromHome` does). And an `AnimatedSwitcher`'s old
  child rebuilds while it leaves: its builders must not read live state
  (profile's part grid threw a type error) (72).
- An automatic re-run of an old build cancels a newer one (same
  `concurrency` group, `cancel-in-progress`): 1.14.4's iPhone retry knocked
  out 1.14.5. `ios-retry.yml` now stops once a newer build exists.
- A first visit's detour through the old address uses up time: a delay
  counted from arrival is mostly gone when the page is back (`index.html`).
- Late frames in the browser were not our code but the graphics driver:
  each kind of drawing builds a shader the first time it's asked for, and
  what's hidden under an opaque curtain is never drawn, so nothing had been
  built when it lifted. `DrawAhead` asks for the kinds Duel uses in the
  launch's first frames (the very first is dropped by the browser: do it for
  a few). Warm only what's needed: a full cross of kinds and clips tripled
  the first frame. Check with `tool/web/draws.cjs` (82.3).
- Flutter web gives every half-faded thing a layer as big as the screen
  unless a clip bounds it: `FadeRoom` round anything that fades in numbers.
- A first-time tip is filed under the game's catalog id: `goofspiel` for
  `gops` would have shown forever. Tests compare ids with the catalog.

- **Safari has another engine: measure in it too** (1.15.1). What saves work
  in Chrome (`toImageSync`, a warm-up sheet) cost Safari 2.5 s.
  `tool/web/js_start.cjs` runs that engine in Chromium. And Skia leaves out
  whatever lies under one opaque box as big as the screen.
- **Nothing is set up "once at start" if it needs a player** (1.15.0). A new
  player signs in after the app opened, a launch can be offline, a linked
  device changes who you are: follow documents from `Social._listen` (after
  every hello). And a fake that signs in at once hid it: `Phone(signInTakes:)`.
- **Test Duel inside another page too** (1.14.8). The Dingo Digital app shows
  Duel in an iframe under a strip. Anything about positions, storage or focus
  that passes on its own can fail there. A phone's screen video settles what
  "stutter" means: measure the shift between frames (a wide search window, or
  big jumps come out wrong).

- **Online, "no answer" is not "no"** (1.18.3, the never-stuck deep dive). A
  call that got no answer may have landed: give it a number, ask the referee
  where you are, and send it again until it's heard. Nearly every stuck party
  came from the phone and the referee each being sure of something else.
- **Made-up evenings find what tests for one thing don't**, and every fix made
  the next kind of fault visible. What found the most: storms with seeds
  (`storm.dart`), then somebody reading it all without knowing the findings.
  Keep the tester as complete as the app: twice it reported a fault that was a
  service it didn't imitate.
- **Ask of every rule: and if they're already out?** Out of chips, out of the
  party, away with a bot in the seat: three different things, and most bugs
  were one being taken for another.
- **Services that hold don't mean screens that hold.** Ten thousand evenings
  were clean while the real screens had twenty faults: tap the app itself too.
- **A reader who gets only the changes finds what they broke**: seven in one
  batch, one worse than what it fixed.
- **Anything paid once needs one name on all your devices**: a flag on each
  device pays twice.
- **A phone hears its own old copy first.** A Firestore listener gives the
  copy kept on the device, perhaps hours old, then the real one; and a deleted
  document is refused, not "missing". For one look at something, ask the
  referee.
- **Who counts a finished game? Only a table that was open did**, so games
  that ended while the app was closed were never in the record. Ask of each
  thing a screen does at the end: and if no screen is there?
- **Tests that hang on the day or on a fast machine** fail the release, not
  the change: a challenge drawn from the date, a stopped clock with a limit
  that never refills.
