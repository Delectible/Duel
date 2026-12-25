# App audit: performance and the phone's side of the connection (December 2026, against 1.12.0)

What the app does at start-up, at rest, when something changes, and
when the line to the referee drops; what was fixed, and what was left.
The server's side is in `audit-server.md`. Numbers are from widget
tests (debug build: compare them with each other, not with a phone) and
from a local `flutter build web --wasm --release` driven by Playwright.

## What was checked

- **At rest:** does a screen ask for frames while nothing happens? Every
  menu and every bot game waiting for your move, and an online game.
- **Rebuild scope:** how many widgets one change rebuilds (an account
  change, a party update), with home on show and under another screen.
- **Start-up:** what runs before the first frame and before the curtain
  lifts, timed in the browser build.
- **Assets and painting:** sizes, what's decoded, `shouldRepaint`,
  `RepaintBoundary`s, eager lists.
- **The browser build:** size, time to first frame, frames and CPU at
  rest.
- **The line:** listeners and their cancelling, timers in the
  background, time-outs, retries, and what the player sees meanwhile on
  each online screen.

## Findings, worst first

**1. Every online game redrew at full rate, all game long** (fixed).
`Reconnecting` (`core/online/reconnecting.dart`) kept a
`CircularProgressIndicator` in the tree at opacity 0. Its ticker never
stopped, so an online game at rest asked for a frame every 16 ms (8 ms
on a 120 Hz phone) for a spinner nobody could see: battery and heat on
phones, a full-window redraw each time in the browser. Every party game,
tournaments and online blackjack had it. Measured: the old chip alone,
switched off, always had a frame pending; an online Four in a Row at
rest now asks for a frame in fewer than 15 of 100 looks 50 ms apart
(its once-a-second clock), which `idle_online_test.dart` holds.

**2. Home was rebuilt under every other screen** (fixed). Home depends
on the account and the party; both change constantly (every move of an
online game notifies the party; every tick of a Settings slider, every
settled stake, the account). Under another screen it's still in the
tree, so each change rebuilt all of it: ~400 widgets per online move,
unseen.

| One change, home covered by another screen | Before | After |
|---|---|---|
| Party update (a move, a check-in answered) | 406 widgets | 14 |
| Account change with Settings open | 881 | 491 (Settings alone) |
| Account change with the Store open | 833 | 443 (the Store alone) |

**3. One dropped call was an error** (fixed). `FirebaseBackend.call`
sent each call once. The first call after a phone changes network (or
comes back from a long pause) usually goes out on a socket that has
died; it fails at once, and the player saw "Couldn't reach the server"
for a hiccup. Party moves had their own slow retry (0.8 s and up);
nothing else did.

**4. The connection status differed by screen, and half of them had
none** (fixed). Games showed a stock spinner chip the instant anything
failed (flicker on a hiccup) and removed it without a word; the party
and friends screens showed nothing, only a snackbar if you'd pressed
something; `party.trouble` was set by the party's own calls only (a
table tick or a friends refresh failing never showed), and after a
failed press on a menu it stayed set until the next live update.

**5. A pressed button gave no sign its call was on its way** (fixed for
the party's Start / Join / Leave and Friends' Add). Every button greyed
together (`party.busy`), so a slow call looked like a tap that hadn't
registered.

**6. The app didn't compile after the last merge** (fixed by the
coordinator while this ran): two widgets named `Appear`. Noted because
`flutter analyze` on the merged branch is the check that catches it.

**7. The debug log sheet built every line at once** (fixed): up to 1,500
`SelectableText`s in a `ListView(children:)`. Lazy now.

Smaller, looked at and fine:
- Every menu and every bot game asks for **no frames at rest** (26
  screens; now a test). The browser build's home: 0 frames and 0 ms of
  main-thread work over 5 s.
- Painters say when to repaint (`FacePainter`, suits, the ghost);
  faces and cards sit in `RepaintBoundary`s; there are no bitmaps to
  decode (everything is drawn), three font files (150 KB).
- Home's grid is a sliver (tiles are built as they scroll in); the
  store's shelves are a `Wrap` per tab inside one list item, ~1,200
  elements a tab: fine at this size, worth a lazy grid if the shop
  grows several times over.
- Timers: lobbies and friends poll only while on screen and in front
  (`awakeTimer`, `ModalRoute.isCurrentOf`); the hello beat skips while
  away; listeners are cancelled on dispose and reconnect with backoff
  (`test/online/lean_test.dart`).
- `MediaQuery.of` is used once (the zoom wrapper, which needs all of
  it); no blurs or backdrop filters anywhere.

## What was done

- **The chip** (`Reconnecting`, `ReconnectingBar`, `LineStatus`): out of
  the tree while all is well; waits 0.9 s before showing; "Reconnecting…"
  with `ToonSpinner`, eased by `Motion`; "Back online" for 1.6 s; takes
  no taps. Same widget API, so every game got it without being touched.
  The party and friends screens show it at the end of their header
  row, and while it's up on a menu the screen asks the referee again every 6 s until an answer
  comes (a game already asks every few seconds).
- **Quick second tries** (`RefereeHttp`): see `online.md`, "The line and
  its chip". Only for calls where twice does nothing twice; the list is
  in `RefereeHttp.repeatable` and its test names every route on both
  sides. Old and new apps and servers are unaffected: nothing sent or
  answered changed.
- **Every call's fate reaches `party.trouble`** (`_Heard` round the
  backend): tables, friends, helpers, the wallet. A refusal from the
  referee counts as an answer; a gateway's 502-504 doesn't.
- **`Pending`**: the dots hop on the button that sent the call; the
  label keeps its room.
- **One wording** for a call that never got through:
  `OnlineError.unreachable` (was the same sentence typed in five places).
- **Home goes quiet when covered** (`LiveScope`, `QuietWhenCovered`):
  see `app.md`, Performance.
- **The debug report** (Settings, hold About, Copy report) gained three
  lines so a real phone can be judged from a pasted report:
  `Start-up` (each step, ms after `main()`), `Frames` (drawn, over
  16 ms, over 50 ms, worst build / draw) and `Server line` (calls,
  second tries, failures, answer times, live documents open). Frames
  over 50 ms also get a `slow frame` line in the kept log, next to the
  `screen:` lines that say where.
- **Server leftovers** from `audit-server.md`: the sweep's `_inUse`
  reads a party's game and members together (9 waits in a row for a
  party of 8, now 1); `AttemptLimiter` trims day-old entries past 200
  and never holds more than 5,000.

Tests that hold these: `test/idle_test.dart`,
`test/online/idle_online_test.dart`, `test/online/reconnecting_test.dart`,
`test/online/referee_http_test.dart`, `test/quiet_home_test.dart`,
`test/perf_report_test.dart`, `server/test/moderation_test.dart`.

## Start-up, measured

Browser build, local server, desktop Chromium (software drawing), three
loads: the page's first frame 0.5-1.0 s after navigation. From the new
log line, counted from `main()`:

`startup: account 8 ms · first frame 129 ms · sounds 230 ms · online 480 ms · curtain lifts 2654 ms`

So in the browser everything start-up waits for is done within half a
second and the remaining two seconds are the curtain's own minimum
(2.6 s: its animation). That's a choice, not a cost; if it should be
shorter on later launches it's `LaunchCurtain.minimum`. (Since 2.0: the
whole cut, about 2.7 s, only on the day's first launch; about 1.1 s after
that. `LaunchCut.length` in `core/startup/launch_sim.dart`.)

On phones the numbers will differ: the sounds are 27 files loaded into
62 players one after another (`Sound.start`), each a few round trips to
the platform. Whether that outlasts the 2.6 s (and so holds the curtain,
up to 4 s) can't be measured here. **The `startup:` line in a report
from Luca's phone answers it**; if `sounds` is past ~2600, load the
pools side by side or let the curtain wait only for the first few.

Browser bundle: `main.dart.wasm` 4.97 MB (1.86 MB gzipped), the renderer
3.6 MB (1.5 MB), fonts 150 KB, sounds 272 KB; music (29 MB, 22 tracks)
is fetched a track at a time when played. Unchanged by this work
(+7 KB).

## Left, and why

- **The curtain's 2.6 s minimum** (above): Luca's call.
- **Sound loading order** on phones: needs the phone's numbers first.
- **Settings and the Store rebuild whole on any account change** (491 /
  443 widgets per slider tick or balance change). Not measured on a
  phone; narrowing them means threading selectors through screens
  another change has just restyled. If the `Frames`
  line shows late frames while dragging a slider, that's where to look.
- **The music is in the app** (29 MB of the download; 1.16: only the free
  five, 5 MB). Streaming it
  would shrink the install but break music offline; a product decision.
- **Games' own code** (not this audit's to change): the tables with
  their own trouble flag (`BjOnline`, `OnlineCash`) show the shared
  chip (blackjack) or their own "Reconnecting…" words in the header
  (cash); cash could use `Reconnecting` too. "Couldn't reach the table.
  Try again." is typed in three places there. Fish, BS and Spades build
  180-260 layers a table (a `RepaintBoundary` per card): fine at rest
  (no frames), worth a look with the debug menu's layer checkerboard if
  an old phone stutters during a deal. `OnlineLink` and
  `PartyService.showing` both call the watchdog each second (harmless,
  it's idempotent).
- **Cash and blackjack moves** rely on the table's own retry plus the
  new second try; a move whose answer is lost is turned down as out of
  date on the second try and the table refetches (as before, sooner).
- **`awakeTimer` still wakes once a second in the background** and
  returns at once. Android and iOS suspend the app there anyway; a
  desktop tab pays a few microseconds.
