# Duel lessons

Things learned the hard way on this repo. Generic habits (shared with
Darkroom) are in `STRATEGIES.md`; read both at the start of a session.

## Working with Luca
- He judges sound by ear and says so bluntly ("washing machine", "car
  without tyres"): believe it, don't defend it. For sound / music, offer
  2–3 short A/B clips before committing a direction.
- "push" or "push when done" counts as "push to main" for that batch.
  "promote" = run `promote-closed.yml` once the build is on internal
  testing.
- He tests on a phone and in a desktop browser at once (same player on
  both): anything online gets tried on two devices.

- The Darkroom session: find it with `list_sessions` (title starts
  "Darkroom"); share new generic strategies with it there
  (`send_message`), as `STRATEGIES.md` says.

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
- **Late frames hide in packages** (75): audioplayers asked Android for
  every used player's position on every frame, for good (low-latency mode
  never says a sound ended). Count what crosses to the phone while a
  screen rests, not only rebuilds.
- Measuring the browser build (75): serve it locally with every other
  host but gstatic blocked, or each run makes a player on the live
  server. Frame times arrive in late batches: match them by frame
  number, not by when they come. No graphics chip here: compare old with
  new, never read the milliseconds as a phone's.
