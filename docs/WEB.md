# Duel in the browser, and one player on many devices

Decided with Luca on 2026-12-15. The user story (docs/VISION.md) holds:
join a friend in one tap, no install, no sign-up.

## Decisions

- **Address:** https://duel.darkroomcamera.app (Cloudflare Pages on the
  Darkroom Cloudflare account; free, no bandwidth cap). Join links:
  `/j/CODE`.
- **Scope:** everything the app has (bot games, parties, cash and
  Blackjack tables, store, Tabletop). Same Flutter code.
- **Pips:** the same as the app. A browser is an anonymous player like a
  phone.
- **Deploy:** CI on every push to `main`, beside the app build (secrets
  `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`; without them the job
  says so).
- **One player, many devices:** a phone, a tablet and a laptop browser
  can be the same player. Link once: Settings > Link a device shows a code
  / QR; the other device enters it (the welcome screen offers it too). A
  browser can't see the app's ID on the same phone (sandboxed), so linking
  is never automatic. Linked devices are listed in Settings, with Remove.
  This replaces "Move to a new phone" (the old phone just stays linked
  until removed); 1.7's move codes keep working.
- **Your stuff on the server:** `profiles/{uid}` (owner reads, referee
  writes) holds the account (purchases, notebook, stats, name, face,
  choices). Saved after changes (debounced), read on launch and followed
  live. Merge: purchases = union; name, face and choices = newest wins;
  counters (games, wins, streaks) = the higher wins (two devices playing
  offline at once can lose a few games' counts). Per-device settings
  (sound, volumes, debug switches, the table you sit at) stay local. Pips
  stay in `wallets/{uid}` as before.
- **Two devices in one online game:** both show the same seat; a move
  from either counts.
- **Order:** linking + sync first, then the browser, in one batch.

## Compromises

- First visit downloads about 4-5 MB (cached after). Music (29 MB) only
  downloads if played; music is off by default in the browser; sound
  starts after the first tap (browsers block autoplay).
- No notifications in the browser (phones still get them).
- Clearing site data or a private tab is a new player, unless linked.
- A background tab is sat out like a locked phone.
- The site is always the newest version; phones behind see "Update Duel?".
- iPhone join links open the browser until Apple's setup (Associated
  Domains) is done; Android opens the app once Play's app signing SHA-256
  is in `assetlinks.json`.

## Phases

1. Linked devices + profile sync (server `players.devices`, link codes,
   `profiles/{uid}`; app merge, Settings, welcome).
2. The browser build: Firebase web app, referee CORS, phone-only calls
   guarded, Four in a Row's bot thinks in slices (no isolates on the web),
   sound / music, "Get the app", `web/` (index, icons, manifest), CI deploy.
3. One link to join: party Share (link + QR), `/j/CODE` in the browser,
   Android App Links; iOS Universal Links later.
4. Desktop polish: hover, keyboard shortcuts, wide layout, install as an
   app.

## Luca's steps

1. Firebase console > Project settings > Add app > Web: paste the config
   (public, not a secret).
2. Firebase > Authentication > Settings > Authorized domains: add
   `duel.darkroomcamera.app`.
3. Cloudflare: an API token with Cloudflare Pages: Edit; repo secrets
   `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.
4. Play Console > App integrity: the app signing SHA-256 (for App Links).
5. Play Data safety and docs/PRIVACY.md: the profile on the server and
   the browser version.
