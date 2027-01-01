# Tabletop helpers: how they work, how to add one

Helpers are the Tabletop's tools for playing in person: the score counter,
who goes first, teams, dice, coin, spinner, the card dealer, the chip bank
and Bank! at the table. Alone they run on one screen. In a party they
become the party's: one at a time, opened by the host, followed by
everyone's app.

## Principles
- **The host opens, everyone follows.** Only the host starts a helper for
  the party. A member's app opens it by itself (once per session, not over
  a game or a table), and closes it when the host closes it, leaves the
  party or starts a game, with a word ("Luca closed the chip bank.").
- **One at a time.** The party doc's `helper` is the one open. Opening
  another replaces it (the host is asked first when the one open is
  game-like). A party game starting closes it.
- **A member asks, doesn't open.** Tapping a helper in a party where the
  host has nothing open says "Only the host opens helpers", with **Ask the
  host** (the host gets a snack and a banner) and **Leave the party** (use
  it alone). If the host has something open, the member is taken to that.
- **What's yours is yours.** Each person's entry (score, chips, Bank!
  player) belongs to their app (`uid`): they change their own, the host
  can change anyone's. Entries for the whole party are made when the
  session starts (removable); one typed in for someone without the app can
  be claimed ("That's me"). Names show a phone / tablet / computer icon
  (`ScreenIcon`) for whose screen it's on.
- **Easy to get back to.** While a session is open and not on screen,
  home, the party screen and Friends show a banner (`HelperBanner`):
  "Luca has Bank! open · Join" (the host: "… is open for your party ·
  Back to it", with a close for everyone). A join link lands straight in
  the running helper after the name. Following one (`openPartyHelper`) is
  a jump: the menus you were in close, so back goes to Tabletop if that's
  where you were, else home (app.md, Back goes up).
- **Game-like helpers** (Bank!, the chip bank, the card dealer) have the
  music button and end for everyone when the host leaves them; the host is
  asked "Close X for everyone?" first.
- **Watchers are fine.** Anyone in the party can follow without an entry.
- **Words follow the device:** "phone" / "tablet" / "computer" from
  `ScreenKind.here`, never a hard-coded "phone" (`oneForAll`: "One phone
  in the middle" / "One computer for everyone"); hints through
  `Desktop.words` (click, not tap, with a mouse).
- **A big window's room:** helpers grow into it (the dice tray's dice, the
  coin, the score counter's tiles) instead of floating small mid-screen;
  forms keep a form's width (`ToolPage(form: true)`).

## The pieces
- `lib/features/tabletop/helpers.dart`: the registry (`helpers`, a
  `HelperInfo` each: id, title, called, line, icon, colour, tile key, page,
  `gameLike`, `party`, `panel`), `openHelper` (every tile goes through it:
  alone, member, host), `helperRoute`, `openPartyHelper`, `HelperWatcher`
  (around home: members auto-follow, the host hears asks), `HelperBanner`.
- `lib/features/tabletop/helper_session.dart`: `HelperKind`,
  `HelperSessions` (which sessions this app shows / has opened, kept per
  `PartyService`), `HelperFrame` (wraps every helper page: closes a
  member's page when the session ends, closes the session when the host's
  page goes, asks first for game-like ones, `HelperFrame.leave` for back
  buttons, `HelperFrame.onBack` for an inner panel such as Bank!'s game →
  setup, `HelperFrame.kindOf`).
- `tools/shared_tool.dart`: `sharedParty(p)` (a party with a session or
  2+ members: the tool is the party's), `SharedTool` for watch-the-host
  tools, `WatchingNote`, `PartyButton`. `tools/tool_page.dart`: `ToolPage`
  (back = `HelperFrame.leave`, music for game-like helpers).
- `core/online/screen_kind.dart`: `ScreenKind` (phone / tablet / desktop,
  `here`, `noun`, `icon`) and `ScreenIcon`. Each app sends its kind with
  every hello; the party keeps `screens {uid: kind}`.
- `PartyService` (`core/online/party.dart`): `helper` (`PartyHelper`:
  kind, id, panel, by), `helperEnded`, `helperAsk`, `helperCall({kind,
  panel, id, ask})`.
- Referee: `server/lib/src/party_helper.dart` (`POST
  /v1/parties/<id>/helper`; see online.md), plus each helper's own doc:
  `tools/{party}` (dice, coin, wheel, teams, Bank!'s `bank` table),
  `boards/{party}` (score counter), `chips/{party}`, `deck/{party}`.

## The session protocol
- Host opens: `helperCall(kind:, panel:)` → party `helper {kind, panel,
  id, by, at}` (a new `id` when the kind changes; same kind: only the
  panel moves).
- Host moves panels (Bank!'s `setup` → `game`, the chip bank's `party` /
  `middle`): `helperCall(kind:, panel:)` again; members follow the panel.
- Host closes: `helperCall(id:)` → `helper` null, `helperEnded {kind, id,
  by (name), why: closed}`. Leaving the party: `why: left`; a game
  starting: `why: game` (no word: the game shows).
- Member asks: `helperCall(ask: kind)` → `helperAsk {by, kind, at}`
  (cleared when the host opens something, or by `helperCall()` "not now").
- A helper's own state carries the session id where it matters (Bank!'s
  table `session`), so an old game left in the doc never pulls members
  into a new session.

## Adding a helper
1. The page: a widget that works alone (one screen) and, when
   `sharedParty(PlaySetupScope.maybeOf(context)?.party)` is non-null, as
   the party's: the host drives, everyone else follows or plays their own
   part. Build on `ToolPage` (or call `HelperFrame.leave` from your own
   back button), `Zoom.game` + `SafeArea` for a full-screen table, page
   widths through `gutter`; upright and on its side.
2. Its party state: reuse `tools/{party}` via `SharedTool` for a
   watch-the-host tool; a helper where everyone acts needs its own referee
   doc and route (like `chips.dart`): ops checked by an engine class in
   `packages/duel_engine/` (rights: own entry or host), `id` on each op
   (resends count once), entries with `uid`, an `adopt` op for "That's
   me", members seated on the session's start.
3. Register it in `helpers` (`helpers.dart`): id (lower case, ≤16, the
   referee checks the shape), title, called (as in a sentence), line,
   icon, colour, `tileKey`, `page`, `gameLike` if it's a game in progress
   (music, "Close for everyone?"), `party: false` if it's never shared,
   `panel` if it starts on one.
4. A game's in-person helper: `GameInfo.companion: '<id>'` in
   `lib/games/catalog.dart` (Play at home offers it).
5. Tests: alone on each phone both ways round; two apps side by side in
   `test/tabletop/shared_tools_test.dart` (`both(..., app: true)` gives
   each its own party, `HelperWatcher` and size); the referee's ops in
   `server/test/`; the desktop sizes in `test/desktop_test.dart`.

A helper's document is followed with `PartyDoc` (`core/online/party_doc.dart`),
never with a bare `watch`: the rules refuse one that isn't there yet, which ends
the listener for good. Changes that mustn't count twice go through
`PartyService.callOnce`.
