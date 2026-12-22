# Journeys: the online paths, walked as a player

Walked on 22 Dec 2026 (1.13 work branch) in `test/journeys_test.dart` (a
real referee in memory, three devices; `SHOTS=dir` saves every step) and by
reading the code. A "tap" is a tap or click; typing a name counts as one
step more. "Before" is 1.12; "Now" is what this batch built. Designs that
were not built are under **Next**, precise enough to build from.

Status marks: **[built]** in this batch · **[was fine]** · **[next]**.

## The numbers

| Journey | Before | Now |
|---|---|---|
| 1. Link → at the lobby, first time, phone browser | 3 taps + a name, no word of whose party it is | 3 taps + a name; the first screen says whose party and what's on; lands with "You're in Sam's party" |
| 1b. Same, game already running | 4 taps (Watch) | 3 taps: straight to the table, watching; dealt into the next |
| 3. Link, app installed, named | 1 tap | 1 tap (same) |
| 4. Browser → app, same player | ~9 taps over two devices' settings, 8 characters typed | 2 taps (Android: Continue in the app → the app opens as you, in the party); iPhone 2 taps once Universal Links are live; a QR from a laptop |
| 6. Same people again, later | 1 + N taps (party, then each face) and only friends | 1 tap: the crew row |
| 6. Rematch | 1 tap each | 1 tap each (same) |

## 1. Invited to Goofspiel, no app, on a phone

| Step | What I see | What I want | Friction | Fix |
|---|---|---|---|---|
| The link in a chat | A grey card: a small square icon, "Duel", one line | To know who and what at a glance: it should look like an invitation | 512 px icon, no `og:url` / `og:type` / `twitter:card`, nothing wide | **[built]** 1200×630 card from the app's own art (`web/share.png`, rendered by `test/share_image_test.dart`), full Open Graph / Twitter tags. **[next]** per-party text (N1) |
| Tap | Yellow page, the icon, "Loading Duel…" for the first download (about 4-5 MB: a few seconds on Wi-Fi, 10+ on a poor signal) | Proof the tap worked and that I'm headed to a party, not a home page | The wait says nothing about the invite | **[built]** on `/j/` links the loading line reads "Finding your seat…" |
| Who am I? | "Welcome to Duel", an empty name box, a greyed button | One step. To see that Sam is waiting | No mention of the invite; I must invent a name before anything happens | **[built]** `InviteHello` on the welcome screen: the host's face, "Sam dealt you in", what's on. **[next]** a suggested name and face pre-filled (N2: the first-run screen is being rebuilt by the age / terms work) |
| Let's play | The party screen: a huge party code, Copy, Share, then one line "Sam picks the game" | "You're in. Here's what happens next." | The screen is the host's (code first); nothing says I arrived | **[built]** `ArrivalCard` first for a guest who just came in: "You're in Sam's party", who else is here, what happens next. The code card drops below it |
| Game already on | The same screen with "Now playing: Goofspiel" and a Watch button | To be at the table | One more tap, and it reads like a menu | **[built]** straight to the table, watching (`WatchingLine` says so); games that can't be watched show their live card |
| Host starts Goofspiel | The table opens by itself | Rules, if I've never played, without holding anyone up | The guide is a small "?" I don't know is there | **[built]** `FirstGameHint`: a slim line for a first game of that kind, "New to Goofspiel? The rules are under ?", gone in 8 s or on a tap; never blocks |
| Game ends | Recap, Rematch, Back to party | One tap to go again; to see how the night stands | Nothing carries from game to game | **[built]** the night's tally (journey 6) |
| I'm done | Back to party → Leave party | To leave without ceremony, and be findable later | None | **[was fine]**; the crew is remembered (journey 6) |

Taps, link to lobby: 3 + a name before and now (link, name box, Let's
play). With N2 (a suggested name) it is 2.

## 2. The same on a laptop, and on an iPhone

| Step | What I see | Friction | Fix |
|---|---|---|---|
| Laptop: link from a chat | The same path as the phone; first-run splits in two columns, the party screen too | None new. The share card matters more here (desktop chat apps show it big) | **[built]** the card. Checked at `laptop` (1366×768) |
| Laptop: I'd rather play on my phone | Nothing offers it | Typing an 8-character code found in Settings | **[built]** "Continue on your phone" on home and the party screen: a QR the phone's camera opens (journey 4) |
| iPhone, no app | Safari, as Android | "Get the app" says "iPhone soon" and offers Add to Home Screen | **[was fine]** until the App Store listing exists; then `apple-itunes-app` (N3) |
| iPhone, app installed | The link opens Safari: a second, different player | The worst case in the whole app: my friends, pips and name are in the app | **[built]** `apple-app-site-association` (Team ID placeholder, filled by CI from `APPLE_TEAM_ID`), the entitlement prepared and tried first by CI with the old signing as fallback; the app side is the same code as Android's. Luca: tick Associated Domains on the App ID |

## 3. App already installed (Android)

| Case | What happens | Friction | Fix |
|---|---|---|---|
| Cold start by the link | Launch curtain (short cut), then the party screen | None: 1 tap | **[built]** the arrival card says whose party |
| App open | Joins, jumps to the party | None | — |
| In another party | "Join Sam? Leave your party…" Stay / Leave and join | Right to ask | **[was fine]** |
| Mid bot game or at a table | "Join Sam? You leave X…" | Right to ask | **[was fine]** |
| Link opened in Chrome while on the site | Chrome keeps same-site links in the browser | The handoff can't be a plain link there | **[built]** the handoff uses an `intent://` address on Android browsers |

## 4. I played in the browser; now I install the app

| Step | Before | Friction | Fix |
|---|---|---|---|
| Finding out the app exists | A line on home: "Duel is an app too" → Google Play | It installs a stranger: new name, no pips, not in my party | **[built]** the line reads "Continue in the app" and carries me over |
| Becoming the same player | Browser: Settings → Your devices → Show a code. App: first open → Link it → type 8 characters → Link this device | ~9 taps, two devices' menus, a code typed; nobody finds it | **[built]** `/l/CODE` handoff links (`HandoffLink`, `HandoffWatcher`). Android browser: one button; it opens the app as me, or the Play Store if it isn't there. After installing, the same button again. A laptop shows the link as a QR. The code is the referee's link code: one use, ten minutes |
| App opened from the store, not the link | Welcome screen | I don't know to go back to the tab | **[built]** the welcome's link line names the browser; Link it takes a pasted handoff link as well as a typed code |
| Where I land | Home, as a member of nothing until the next hello | I was in a party | **[built]** the app adopts the party from the first hello and opens the party screen (or the game, through the usual watcher) |
| The browser tab | Keeps playing | Two screens, one seat: already safe (`MyDevices`, moves from either count) | **[built]** the tab shows "You're in the app now" with a way back; nothing is lost if both stay open |

## 5. The host's side

| Step | What I see | Friction | Fix |
|---|---|---|---|
| Make a party | Friends → Start a party (2 taps), mode picker first | Fine | **[was fine]** |
| Invite | Copy invite, Share, a QR while alone, Quick Invite faces | The message was "Play Duel with me! Tap to join…": now "I'm dealing. Join my party on Duel: …" (the wording pass) | **[was fine]** |
| A friend in the same room arrives second | The QR vanished when the first friend joined | The third person has to be sent a link | **[built]** "Show QR" stays available with 2+ in the party |
| Who's arriving | Members pop in | Good | **[was fine]** |
| Friend with the app | A push, or a banner with Join if the app is open; waits 5 min in Friends | Good | **[was fine]** |
| Friend without it | The link | The preview card | **[built]** |

## 6. After the game

| Step | Before | Friction | Fix |
|---|---|---|---|
| Rematch | Each presses Rematch; starts when all have | One tap each: right | **[was fine]** (checked: guests too; an early end asks the host) |
| Next game | Host picks from home; or a vote; or first come | Good; a guest can't nudge the host | **[next]** N4 suggest a game |
| The night's score | Nothing across games | "Who's winning tonight?" is the point of a party | **[built]** `tally` on the party doc, written with the end-of-game write it already made (no new write): wins per person and bots, games played; a trophy line in the lobby, on home's party line and under the end card |
| Someone joins mid-evening | Watches, then is dealt in | Good | **[was fine]** |
| Host leaves | The crown passes to the next member; a live game asks the new host | Good | **[was fine]** |
| Same people, another day | Party → each friend's face; non-friends need the link again | N + 1 taps, and the group isn't remembered | **[built]** the crew row on home: "Sam, Mia and Jo" + Deal them in: one tap makes the party, invites every friend in it, and opens the party with the link ready for the rest |

## 7. Coming back tomorrow

| Case | Before | Friction | Fix |
|---|---|---|---|
| Open the app | Home; Jump back in (bot games) | Nothing points at people | **[built]** the crew row. **[next]** N5 "Sam's party is open" |
| Still in yesterday's party | Rejoins it by itself (30 days) | Fine | **[was fine]** |
| Browser, by bookmark | The same player (sign-in in local storage) | Fine | **[was fine]** |
| Browser, storage cleared | A new player; the old one is unreachable unless another device is linked | Honest limit of no accounts | **[next]** N6 a nudge to link a second device after a few games |

## 8. Things going wrong

| Case | What it says | Verdict |
|---|---|---|
| Old link, party over | "That party has ended" / "No party with that code" on home | Plain. **[built]** the first-run hello says it before the name, with "Play anyway" as the same button |
| Party full | "That party is full" | Plain. **[was fine]** |
| Game needs fewer players | The tile is greyed for the host | **[was fine]** |
| App too old | "Update Duel?" notice; `start` names who must update | **[was fine]** |
| Offline | Link waits; party screen says it needs the internet | **[was fine]** |
| Suspended | The referee's 403 text, shown as it is | Neutral path kept: every new call here goes through `screened` like the rest |
| Blocked (being built elsewhere) | — | The crew row and invites call the same `/v1/invite`; a refusal shows as its message |
| Landscape, tablet | Both halves side by side | Checked at `small_land`, `laptop` |

## 9. Two more

**A. Two friends on one sofa, one phone has the app.** The host holds up
the QR (party screen); the other scans with the camera → browser → name →
in. Works; the QR used to vanish after the first guest (**[built]**, above).

**B. I closed the tab mid-game and reopened the link from the chat.** The
address is `/j/CODE` again: joining twice is fine (`joinParty`), the
watcher reopens the game with my seat (a bot kept it). No taps beyond the
link. **[was fine]**

## Next (designed, not built)

- **N1. A preview that names the party.** A Pages Function (or
  `_worker.js`) on `/j/*`: fetch `GET <referee>/v1/peek/CODE` (new, no
  sign-in, answers only {host name, game name, size}; rate-limited per IP;
  cached 60 s at the edge), rewrite `og:title` to "Sam dealt you in" and
  `og:description` to "Goofspiel on Duel. No install, no sign-up.", pass
  everything else to `env.ASSETS`. The deploy (`wrangler pages deploy
  build/web`) has no functions today and `_headers` (COOP / COEP, which
  the WebAssembly build needs) must be proven to survive a worker in
  front, so it wants a preview deploy and a look, not a blind commit.
  Screened names only (`NameScreen` already cleans them).
- **N2. One-tap first run.** The first-run screen pre-fills a name
  (`Persona`-style: "Quiet Fox") and a random face, both editable; the
  button reads "Join Sam's party". With the age / terms tick on the same
  screen it stays one step. The hook is there: `InviteHello.peek`.
- **N3. Safari's app banner:** `<meta name="apple-itunes-app"
  content="app-id=ID, app-argument=<the page's address>">` once the App
  Store ID exists; `GetTheApp.store` gets the App Store address.
- **N4. Suggest a game.** A guest's Play on a preview in host mode sends
  `POST /v1/parties/<id>/suggest {game}` → `party.suggest {by, game,
  at}` (one write, replaced by the next); the host sees a notice like the
  rematch one: "Ana wants Spades" · Play · ✕.
- **N5. "Sam's party is open."** `friendsOf` already reads each friend's
  `players` doc: add `party: true` when they're in one. Home shows the
  first such friend ("Sam has a party going" · Knock). Knock =
  `POST /v1/friends/knock {uid}`: a push / banner to them, "Ana wants in"
  · Let them in (their phone sends the normal invite). No drop-ins without
  a yes; no new polling (the list is fetched on launch, resume and when
  Friends opens).
- **N6. Link a second device, gently:** after the third online game in a
  browser, once: "This browser is the only place you exist. Add your
  phone." → the handoff sheet.
- **N7. Install referrer:** Play's referrer would carry the handoff code
  through the install itself; needs a plugin, so not now.
