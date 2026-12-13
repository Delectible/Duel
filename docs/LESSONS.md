# Lessons for the next session

Things learned the hard way. Read with CLAUDE.md.

## Working with Luca
- Short, plain replies. He judges sound by ear and says so bluntly
  ("washing machine", "car without tyres"): believe it, don't defend it.
- For sound/music, offer 2–3 short A/B clips (Artifact page or files)
  before committing a direction; it saves rounds.
- "push when done" (or just "push") counts as "push to main" for that batch.
- After a main push: wait for the run, ~2 min after `play`, then
  PushNotification (version, build number, what's new). Notify failures too.

## CI and tests
- The full suite only runs in CI. Before pushing main, run the tests of
  every screen your batch touched, **including `test/sweep_test.dart`
  filtered to those games** (`--plain-name "bs,"`): build 61 failed
  because a new first-time overlay (BS Ghost card) covered the guide button.
- Any new overlay / first-time card: make sure sweep_test can close it
  (it taps `Key('intro ok')` if present).
- No Android SDK locally: CI is the only native compiler. New native
  plugins (just_audio) built fine first try, but treat them as the riskiest
  part of a batch.
- Wait on runs with a background `until gh api .../runs/<id> ...; sleep 60`
  loop, not foreground sleeps. GitHub GraphQL is refused: use `gh api` REST.

## Music
- Real tempos of the CC0 tracks were 1.5x the first estimate (lounge 129,
  tiki 102, lofi 158, tavern 173, arcade 77): check beat detection by ear/grid.
- Gapless loops: mp3 can't loop cleanly; AAC with our edit list can
  (`tool/music/encode_loop.py`, checked by `test/music_test.dart`).
  ffmpeg's AAC alone does not trim end padding.
- ExoPlayer uses an edit list as gapless info only if delay and padding are
  each under 4 frames; keep length a multiple of 1024.
- Loop finding: spectral match first, then onset envelope (beat), then
  waveform; 30 ms crossfade. Low match scores need `--min` lowered.
- Brushes from samples sounded bad every time; recorded soft ride
  (Swirly Drums, gentle layers, low-passed ~4 kHz) was accepted.
  Synthetic ride was "too aggressive".
- Swirly Drums: sparse checkout only (README). Salamander piano needs a
  credit per track that uses it: grep tracks.py, don't guess.
- Tooling: Flutter at /opt/flutter/bin; Python deps in tool/music/README.md.
- Safety checks block `rm -f dir/*`; write to fresh dirs instead.
- No Flutter preinstalled? The pinned 3.47.8 tarball downloads from
  storage.googleapis.com (~1.5 GB, ~10 min) into the scratchpad; the Dart
  SDK zip alone is enough for `server/` tests (`dart test -x emulator`).

## Online
- Google Play's pre-launch report robot used to sit at the shared tables as
  "Player" (no name, default face) and vanish; the app now stays offline on
  Test Lab devices, and the referee's check-ins (`presence.dart`) stop
  quiet phones holding tables up.
