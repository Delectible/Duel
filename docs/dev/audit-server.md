# Server audit (December 2026, against 1.12.0)

What the referee costs per call, how it talks to Firestore and to the
app, what was fixed, and what was left. The numbers come from
`server/test/cost_test.dart` (run it to print the table again); the
ceilings in that test fail the build when a call gets dearer.

## What was checked

- Every hot call's Firestore cost: documents read, documents written,
  round trips. Free tier: 50,000 reads and 20,000 writes a day.
- Growth: document sizes over a full game, collections with no end date.
- The process: token checks, HTTP clients, compression, retries, what
  lives in memory, more than one instance at once.
- The app's side: listeners, timers, what stops in the background,
  retries, time-outs.
- The data path's security, briefly: rules, rate limits.

## Findings, worst first

**1. Every call paid for round trips it didn't need** (fixed).
`FirestoreStore` (`server/lib/src/firestore_store.dart`) made one
`beginTransaction`, then one `batchGet` per document, one after another,
then a `commit`. Starting a four-player Hold'em game was 15 trips to
Firestore in a row; a cash-table sit 14. Each is 10-30 ms from Cloud Run,
so the player waited 150-400 ms for nothing. A document read twice in
one call was fetched (and billed) twice. A read turned away by another
call's lock (409 at read time) wasn't retried: twenty people changing
one document at once lost some of their calls.

**2. Shared tables wrote a check-in every tick** (fixed).
`Presence._checkIn` saved `here/{table}` on every check-in: 12 writes a
minute per person at a cash table, 20 at blackjack. Two friends at
blackjack for an hour: 2,400 writes, an eighth of the day's allowance.

**3. The cash lobby re-saved all four tables every 15 s** (fixed).
`cashLobby` (`cash_tables.dart`) caught the bots' tables up to "now" and
saved them on every look: 4 writes per poll, 960 an hour per open lobby
screen. The blackjack lobby read the shoe of every table, empty or not.

**4. Private hands rewritten on every move** (fixed).
`Referee._commit` wrote `matches/{id}/hands/{uid}` for every person on
every move: 4 extra writes a move in four-player Hold'em or Liar's Dice,
where most moves change nobody's cards. Each was also a listener
delivery (a billed read) on every phone.

**5. `codes/{CODE}` rewritten with every party change** (fixed).
`_put` wrote the code next to the party each time, doubling every party
write (settings, votes, joins, the check on opening the party screen).

**6. Answers weren't compressed** (fixed). Cloud Run doesn't gzip. A
move's answer is the whole match: Spades late on is 14 KB, 1.5 KB
gzipped; Hold'em 6.2 KB, 0.6 KB.

**7. `here/{table}` had no end date** (fixed). Every other kind of
document expires or is swept; a party's home blackjack table left its
check-in list behind for good.

**8. Signing keys: one bad refresh locked everyone out** (fixed).
`FirebaseTokenVerifier` (`auth.dart`) threw away working keys when
Google's key endpoint failed, so every call answered "Sign in first"
until it came back; and several calls arriving on a cold start each
fetched the keys.

**9. Turn pushes waited in line** (fixed). `Outbox` (`push.dart`)
answers only after pushes are sent (Cloud Run stops the CPU after the
answer, so it has to). The "is their screen on?" read came after the
commit; it now overlaps it.

**10. Connections to Google closed after 15 s idle** (fixed). dart:io's
default; a slow game paid a TLS handshake on most moves. Now 3 min.

Smaller, looked at and fine: token verification is 0.18 ms (no cache
needed); a move is 0-5 ms of CPU, a 27-player tournament step 36 ms;
nothing gets near Firestore's 1 MiB (largest seen: Spades, 14 KB; logs
are bounded by the game's length); nothing in memory grows without end;
the app's timers skip while it's in the background (`awakeTimer`),
lobbies poll only while on screen, listeners reconnect with backoff, one
shared HTTP client, 20 s time-out; rules let only owners read wallets,
hands and `players/`, only members read parties and matches, nobody
write.

## Before and after

Documents read / written / round trips (before: plus the
`beginTransaction`, counted in).

| Call | Before | After |
|---|---|---|
| Hello, in a party (every 2 min) | 2 / 1 / 4 | 2 / 1 / 3 |
| Party check, nothing new (4 people) | 5 / 2 / 7 | 5 / 0 / 3 |
| Start Four in a Row | 6 / 4 / 8 | 6 / 3 / 5 |
| Move, Four in a Row | 3 / 2 / 5 | 3 / 2 / 3 |
| Fetch the match | 2 / 0 / 4 | 2 / 0 / 2 |
| Start Hold'em (4, a stake) | 13 / 12 / 15 | 13 / 11 / 4 |
| Move, Hold'em (4) | 3 / 6 / 5 | 3 / 2 / 3 |
| Start Crazy Eights (4) | 11 / 4 / 13 | 11 / 3 / 5 |
| Move, Liar's Dice (4) | 3 / 6 / 5 | 3 / 2 / 3 |
| Cash lobby, each 15 s | 9 / 4 / 11 | 9 / 0 / 3 |
| Cash: sit down | 12 / 6 / 14 | 12 / 6 / 6 |
| Cash: a minute at the table | 25 / 16 / 49 | 25 / 10 / 25 |
| Blackjack lobby, each 15 s | 13 / 0 / 15 | 9 / 0 / 3 |
| Blackjack: sit down | 13 / 4 / 15 | 13 / 4 / 7 |
| Blackjack: a minute at the table | 59 / 22 / 99 | 48 / 15 / 48 |

Since 1.14 the referee keeps the deck in Crazy Eights, Go Fish, Spades
and Blitz (`online.md`, "Hidden cards"), so hands are written: one each
at the start, then only the hand of whoever was given a card. Read /
written / round trips, from `cost_test`:

| Call | Before 1.14 | 1.14 |
|---|---|---|
| Start Crazy Eights (4) | 11 / 3 / 5 | 11 / 7 / 5 |
| Move; a move that draws, Crazy Eights | 3 / 2 / 3 | 3 / 2 / 3; 3 / 3 / 3 |
| Start; ask; fish, Go Fish (4) | hands not written | 10 / 7 / 4; 2 / 2 / 2; 3 / 3 / 3 |
| Start; draw; move, Spades (2) | hands not written | 6 / 5 / 4; 3 / 4 / 3; 3 / 2 / 3 |
| Start; move, Blitz (4) | hands not written | 10 / 7 / 4; 3 / 3 / 3 |

(The minute at a table includes the hands played in it; the check-ins
alone went from 12 to 6-7 writes at cash, 20 to 7 at blackjack.)

In a move's 3 trips, the last (the turn push's lookup) now runs beside
the commit, so a move waits for two steps where it waited for five.

## How the fixes work

- `FirestoreStore`: the first `batchGet` carries `newTransaction`, so
  there's no begin call; reads asked for in the same turn go as one
  `batchGet`; what's read is kept for the call. `Referee._warm(tx,
  paths)` asks for a call's documents together at the top. A body that
  read nothing commits as a plain batched write; one that wrote nothing
  still commits, to let its locks go. 409 retries up to 5 times with a
  jittered pause, at read time too; second tries go one at a time per
  instance, so calls that collided don't collide again side by side.
- Check-ins are saved when the one kept is 9 s old (`Presence.saveEvery`);
  sitting down and stepping away always save. So the stamp can be 14 s
  behind a phone that's there, and `goneAfter` went from 15 s to 20 s to
  keep room for two lost check-ins.
- The cash lobby saves a bots' table when it's 2 min behind
  (`lobbyStep`); sitting down still catches it up to the second.
  `bjTick` reads the shoe only when something is due.
- `_commit` keeps a mark (16 hex of SHA-256) of each hand it sent in
  `secrets/{id}.hands` and writes a hand only when its mark changes. A
  game from before the change has no marks: its next move writes
  everyone's.
- A party notes `codeAt`; `_put` writes the code when that's a day old.
  The code's end date is the party's plus two days, so it can't go first.
- `gzipAnswers` (`api.dart`), inside the stats middleware so the
  dashboard counts what was sent.

All of it is additive for the 1.12.0 app: same calls, same answers
(plus `codeAt` on a party, which old apps ignore).

## Fewer check-ins (2.0)

How it works: `docs/dev/online.md`, "Check-ins at shared tables, and the
heartbeat". Additive: a 1.12 app sends no `beat` and is judged as
before, at the same table and in the same party.

| | 1.12 app | 2.0 app |
|---|---|---|
| An open app doing nothing, an hour (hellos) | 30 calls, 30-60 reads, 30 writes | 6 calls, 6-12 reads, 6 writes |
| Cash, a minute of check-ins alone with bots (`cost_test`) | 12 calls: 25 / 10 | 3 calls: 7 / 5 |
| Blackjack, the same | 20 calls: 48 / 16 | 3 calls: 9 / 6 |
| Cash, two people taking 6 s a turn: ticks per player-minute (`stall_test`) | 12.8 | 5.2 |
| Blackjack, two people: ticks per player-minute | 21.8 | 6.8 |
| Writes to `here/{table}` per player-minute | 6-7 | about 1, plus one per turn that takes over 5 s |

(A tick is 2 reads when nothing's due. The writes in the `cost_test`
minutes are mostly the hands the bots played in it, which cost the same
either way.)

## Daily counts and the error alert (1.14)

| Call (`cost_test`) | Reads / writes / trips |
|---|---|
| Hello, a brand-new player | 3 / 2 / 4 |
| Join a party (new player) | 5 / 2 / 5 |
| Hello, back the next day, in a party | 2 / 1 / 3 |
| Saving the counts (at most every 5 min an instance) | 1 / 1 / 2 |
| An error report | 1 / 1 / 2 |
| … the one that tells one moderator (+ the mods list) | 3 / 3 / 5 |

The marker and the party's note ride on existing writes, so moves, hellos
and joins cost what they did. Saving: at most 288 writes a day an
instance, 1,152 with all four busy round the clock (6% of the free
writes); in practice a few dozen. The referee's own errors: up to 40
writes an hour an instance (was 6), but one repeated error is about ten
however often it happens.

## Left, and why

- ~~Hello every 2 min writes `players/{uid}`~~ and ~~table check-ins
  are still calls~~: done in 2.0, below.
- **Moves answer with the whole match** and the listener then delivers
  it again. Answering `{version}` only would halve a move's bytes, but
  1.12.0 reads the answer.
- **Listener reads are the bulk of reads at scale**: each match write is
  one read per phone watching. Nothing wrong; it's the model. Fewer hand
  writes (above) took the avoidable part out.
- **Rate limits** exist only for party-code guesses and the moderator
  password. Any signed-in (anonymous) account can call anything as fast
  as it likes; each call costs reads. Cloud Run's 4 instances cap the
  damage. A per-uid limit in memory would be cheap, but wants numbers
  from real traffic first.
- **`POST /v1/sweep` needs no sign-in.** Harmless today (the sweep runs
  at most hourly whoever asks), but it's a free call for anyone.
- **Cold start**: `--min-instances 0` means the first call after a quiet
  spell waits for the container (1-2 s). One warm instance costs money;
  Luca's call.
- **`newTransaction` on real Firestore** is tested on the emulator only
  (`firestore_emulator_test.dart`, group "round trips"). The deploy's
  live check (`tool/online/smoke.py`) exercises it on the way out.

- **Home's strip (1.17)** asks `/v1/friends` when home shows, at most every
  5 min and only outside a party: 3 reads plus one per friend. Presents add
  no reads for anyone who doesn't give one (they ride on the player's own
  document); giving is 4 reads, 2 writes, plus the notification.

## In files this audit didn't own

- `mod_password.dart`: `AttemptLimiter` counts in memory, per instance
  (its comment says so, and the 125-bit password is the real guard). Its
  map of who guessed wrong is never trimmed; small, but it only grows.
- `mod_desk.dart` `_inUse`: reads each member's `players/` doc one by
  one, outside a transaction (a party of 8: 9 trips per party swept).
  `Future.wait` would do it in one step.
- `mod_desk.dart` `tablesTab`: lists `here/` and keeps only whole-number
  fields, so the new `expireAt` doesn't show (checked).
