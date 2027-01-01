---
name: deep-dive
description: One long session on one goal, layer after layer, checked at every step, until looking further stops paying off. Use when Luca says "deep dive" (with or without a goal), or asks for something to be gone through thoroughly while Luca is away ("I'll be asleep, make it fast"), or asks again for a check that was already done and still finds problems. For many new ideas use brainstorm; for one open question argued out by opposed agents use spar.
---
# Deep dive

`deep dive performance`, `deep dive the notes screen until 7:00`, or only `deep dive`.
The test of a good one: **Luca asks the same thing again the next day, and
there's nothing worth finding.** So a first list of fixes is the beginning, not the
result. Luca doesn't have to say "thorough", "keep going" or "take your time": that's
what the words mean.

## 1. The goal, while Luca is still here
Read the product's CLAUDE.md, state, planner and changelog first, and what was
found the last times. Then say in a few lines, before Luca goes: **the goal as you
understand it, how you'll know it's better, what's in and what's out.** Speak up if it's:

- **too wide** ("make it better"): name the part that would gain most, and take it.
- **too narrow** ("make this button faster" when the whole screen is slow): take the
  cause, not only the spot.
- **unclear**: give your reading of it, and what else it could have meant.
- **not worth a night**: say it's a ten-minute job, do it, and offer a better goal.
- **aimed at the wrong thing**: say what's really behind it, with what you've seen.
- **not possible to check here** (a real phone, an account): say what you can do instead.

Without a goal, take the planner's suggested deep dive (`meta/deepdive`), and name two others.
Ask only what would send the whole night the wrong way: one message, each question
with your pick, and "I'll start with that". **Then start at once; don't wait for the
answer.** An answer that comes later is worked in. Anything that must be allowed,
signed in or answered by Luca is found and asked for **now**, not at 3 am.

## 2. A ledger
One file outside the repo (the scratchpad), and its short form where the project
keeps its state, committed. It holds the goal, the map, every measurement, every
finding (found, cause, fixed, proven, or left and why), what was tried and didn't
help, and which pass you're in. Write it as you go: a long session gets summarized
and containers end. After either, the ledger is read first.

## 3. The map
List **everything** the goal touches before fixing anything: each screen, path,
file kind, size, device, state (empty, one, thousands; first start; offline; dark;
turned; big letters; an old version's data). That list is what "all of it" means
here. A part that's left out is written down as left out.

Then a **baseline**: a way to measure or prove it that can be run again, in
numbers or in tests, with life-sized (made-up) data. "It feels faster" isn't one.
Where nothing can measure it yet, building that is the first job.

## 4. Passes
Each pass goes over the map once, in this order:
1. **Look**: measure, run, read, take pictures and really look at them. Collect; don't fix yet.
2. **Ask why** until the cause is one that explains all of it. The same mistake is then
   looked for **everywhere** in the project, not only where it showed.
3. **Fix** the biggest first, one at a time, the simplest way that lasts. A bug gets a
   test that fails without the fix.
4. **Prove** it with the same measurement, and check that nothing beside it got worse.
   What didn't help is taken out again, not left in.
5. **Write it down**, commit to the working branch. Every commit works by itself.

**No two passes in a row look the same way.** The second search with the same eyes
finds nothing, and that proves nothing. Change the glasses each time, for example:
- the ordinary day of the person using it, tap by tap, on the slowest device
- the worst case: huge, empty, broken, interrupted, twice at once, no connection
- the code from below: every caller, every timer, every place that holds on to something
- what the last fixes may have broken, and what they made visible
- a layer down: the framework, the package, the build, the system it runs on
- fresh eyes: one agent that gets the goal and the map but **not** your findings or
  conclusions. Check what it says before believing it. One or two in a dive, not a crowd.
- the other way round: assume that it's still bad, and prove it

## 5. When to stop
**Diminishing returns** means all of these, not a feeling:
- Every part of the map was looked at, by at least two different ways of looking.
- **Two passes in a row**, with different glasses, one of them fresh eyes, found
  nothing that Luca would notice or that could lose something.
- What's left is written down, each with why it isn't worth it, or what it needs.

Before that, "the big things are done" is the sign to go a layer deeper. After that,
stop, even if hours are left: no fixes for the sake of fixing, no change of taste
that nobody asked for. Then take what's left of the time only for something Luca named.
A time Luca gives is the latest end, not a target. Leave its last part for the whole
test run and the report. Usage running low ends it properly too: commit, ledger, report.

## 6. Going on alone
- Don't end the turn to report progress or to ask "shall I go on?". The answer is yes.
  A short line now and then says where you are.
- Something is stuck: try two other ways, write it down, go on with the next part.
  One blocked thing never stops the dive.
- Something runs long (a build, a test): work on another part meanwhile.
- A choice that's Luca's (how it looks or behaves, dropping a feature): take the one
  that's easy to undo, or leave it, with a question on the planner and your pick.
- Where sessions can be put to sleep, one reminder to yourself (`send_later`) picks the
  work up from the ledger. Remove it at the end.
- **More time isn't more permission.** Nothing is pushed, published, sent, bought
  or deleted because Luca is away. The project's rules and limits hold: never loosen a
  test or a limit to get a better number.
- Something found outside the goal goes on the planner. Fix it only if it's dangerous.

## 7. Tell Luca
Short, for a phone, most important first:
- **Before and after** in numbers, or what works now that didn't.
- The three findings that mattered most, in plain words.
- What was left and why, what couldn't be checked here, what to try on the phone.
- How it ended: "two passes found nothing more", or honestly "time ran out, this
  part of the map wasn't reached".
- The one question or word that's needed from Luca, if any.

Then put the next suggestion in the planner's one slot (`planner/README.md`, "The suggested
deep dive"): what you now know would gain most.

A lesson that's true for other projects goes into the method (`LESSONS.md`). If a deep
dive on the same goal still finds something big later, add the glasses that would have
seen it to the list above.
