# Shared strategies (Duel and Darkroom)

Generic habits that work for Luca's apps. The same file lives in both
repos (Duel: `docs/dev/STRATEGIES.md`); when either session learns a new
generic one, it adds it here and sends it to the other session
(`send_message`), which copies it in. App-specific lessons stay in each
repo's own lessons file.

## Working with Luca
- Short, plain replies. Ask clarifying questions before big revisions as
  multiple choice (recommended option first, one line of trade-off each),
  then build without further check-ins.
- Keep changes focused; don't gold-plate. Say plainly what wasn't checked.
- Text he pastes mid-task is a new request: answer it in the same turn.
- He reads on his phone. End a turn with one clear question when a
  decision is his (push / hold), recommendation first.
- Open-ended visual changes: show 2–3 screenshot options before building.
- Keep his photos and personal data out of the public repos; renders go to
  scratch or sent files only.

## The Development Method: ideas live on the roadmap (Luca, 2026-12-22)
Each app has a roadmap artifact that Luca edits and Claude reads. Keeping
it is part of every task, not a separate job. Claude's side:
- **Capture.** Any idea, wish or loose end that comes up (his, yours, an
  agent's report, something noticed in the code) becomes an item the same
  turn, or a line on an existing one. Search first; merge duplicates.
- **Log bugs.** Any problem seen (by him, a test, a screenshot, reading the
  code) goes in the Bugs tab the same turn: severity, nature, where it was
  seen, steps, cause, suggested fix. Say when a cause is a guess. Offer the
  worst open ones with each batch.
- **Develop.** An item holds enough to build from cold: what it is, how to
  do it, limits, what to weigh, when it's done, and a good moment for it.
  Sharpen older items when you learn something that changes them.
- **Suggest.** Be proactive: with each batch, offer 1-3 new ideas that grew
  out of the work, with a recommendation.
- **Lump in.** Before starting a batch, scan for items that touch the same
  screens, code or version gate. Name them and what each adds; include the
  small ones he has already approved.
- **Remind.** When an item's "good moment" arrives, say so in the report
  (one or two lines, not a list). Bring old ideas back; don't let them rot.
- **Keep it true.** Update statuses as work starts, lands and is tried, in
  the same turn. End a batch by checking the whole list.
- **His edits win.** Read `notes`, `answer` and `edited` before building;
  never overwrite his words without telling him.
- "Carry out the roadmap" = everything marked Go ahead. If nothing is, take
  the planned items that are Claude's, soonest first, and say which. Ideas
  wait for his yes.

## Builds: fewer, and never wasted
- Work collects on the session's work branch (pushed as a backup:
  containers are ephemeral). Only Luca's push word (Duel: "push to
  main"; Darkroom: "push") pushes `main`, which makes one build per batch.
- The build workflow ignores docs, `*.md` and server-only paths, so
  changelog, lessons and doc commits never build: push those to `main`
  freely. Know which paths trigger which workflow before pushing.
- One release commit (version + build number + in-app version + What's
  new); unpushed changes share one version. The changelog follows each
  repo's own format.
- Never ship a guess to fix in the next build: prove it here first with a
  test that measures the thing (log rects / sizes frame by frame through
  the gesture), screenshots, the data in hand. (Darkroom: "print grows on
  swipe" was AnimatedSwitcher's loose Stack letting the image take its
  intrinsic size; a 30-line probe test proved it before any build.)
- Before asking for a push, lump in everything pending: fixes, the next
  experiment's switches, extra measurements. One build should answer
  several questions.
- Measure without a build where possible: runtime Debug switches (A/B a
  code path on the phone), data the app fetches from a branch (Darkroom's
  `speed-plan` branch). When a phone report can't pinpoint a problem,
  ship instrumentation that will with the next real change.
- Risky new paths go behind a Debug switch, default off, with a
  self-check and fallback: a failed experiment then costs no extra build.
- A CI job cancelled for want of a runner: rerun only the failed jobs
  (`POST actions/runs/<id>/rerun-failed-jobs`), don't re-push.
- Fast-forward `main` only (check `git merge-base --is-ancestor`).
- While iterating: analyze + the tests for what changed. Right before a
  main push, more (see below): most red builds came from a new overlay or
  a layout breaking on one screen size, not from logic.
- Watch runs with a background Monitor / loop over
  `gh api repos/<o>/<r>/actions/runs/<id>/jobs` (one line per finished
  job, stop when the run completes, cover failures too); never
  foreground sleeps. Only REST `gh api` works (GraphQL is refused).
- After the store upload job: wait ~2 min, then one PushNotification
  (version, build number, one-line what's new); notify failures too.
  Promote to closed testing / TestFlight only once `play` has uploaded.
- Every ~3 main builds, remind Luca if the App Store is behind TestFlight.
- How much to test locally before a main push is each repo's call
  (Darkroom: the full suite, ~5 min; Duel: sweep + desktop tests).

## Working method
- Big independent pieces go to background agents in git worktrees
  (`isolation: worktree`), each with a tight brief: goal, files to read,
  files NOT to touch, tests to run, commit on its branch, report back.
  Merge with `git merge --no-edit`; changelog conflicts are resolved by
  hand. Look at an agent's screenshots before trusting "fixed".
- Visual bugs: reproduce by simulation, not guessing. Widget tests at
  several phone (upright and sideways) and desktop sizes, PNGs every few
  hundred ms, plus a per-frame programmatic check (e.g. overlapping
  rects); then read the images.
- Scripted edits to big files: replace an exact, asserted-unique string;
  when slicing (`s[:a] + s[b:]`), find the end marker from the start
  (`s.index(end, a)`) and assert `a < b`. Check `git diff --stat` before
  committing: a marker that also appeared earlier once duplicated ~200
  lines.
- Browser bugs: Playwright on a local release build (served with the
  site's real headers), screenshots after each step.
- Keep a persistent debug log in the app (kept over restarts, flushed on
  errors and on going to the background, a Copy report button): crashes
  and slow problems are otherwise invisible to a remote session.
- Lazy servers (no scheduler): time-based rules are applied on the next
  call that touches the data, and a returning client's first call must
  see the outcome, not undo it.
- Firestore: queries ordered / filtered on a field silently skip docs
  without it (and TTL never deletes them); when a count and a list
  disagree, suspect that.
- Play's pre-launch robots type names and can slip past Test Lab
  detection: clean up one-visit users server-side too.
- Flutter web (skwasm): text can be mis-measured after a window / DPR
  change; a debounced `reassembleApplication()` after `didChangeMetrics`
  fixes it.

## Flutter gotchas
- Flutter `Image` resets its frame state on a provider change even with
  `gaplessPlayback`: placeholder / frameBuilder logic must track "already
  shown" itself.
- Impeller dithers gradients with a fixed 8x8 pattern that bakes into
  exports as a dot grid; draw soft shading with `drawVertices` meshes.
- Shader tests: `flutter test --enable-impeller` (lavapipe) in CI; the
  Skia test backend rejects some constructs (uniform arrays with a
  computed index): use plain uniforms. What passes only under lavapipe
  stays Debug-only until a phone confirms it.
- Slow frames on a phone with no cause in sight (from Darkroom): ship a
  debug report that times each step and lists the frames over 50 ms with
  the steps they overlapped, before guessing at fixes.
- Dart AOT (from Darkroom): a hot loop inside a big function with many
  live values ran ~3x slower (they spill to the stack). Give each hot
  inner loop its own small function (`@pragma('vm:never-inline')`), and
  keep one kind of typed list per loop (mixing lists and views cost
  30-50%).
- AnimatedSwitcher's default layoutBuilder is a loose Stack: children can
  take their intrinsic size; give it a tight one when size must hold.

## Docs as memory
- Keep CLAUDE.md and the lessons current and lean as you go, not at the
  end: a new strategy, a gotcha, a changed rule goes in the same session
  (docs-only commits need no permission and don't build). Prune what's
  stale or duplicated when you touch a file.
- A problem that has come up twice gets a lessons entry: never make the
  same mistake a third time.
- CLAUDE.md stays short: the rules for every session and a map of the
  docs to read per area.
- Every requested change gets a numbered changelog item, in each repo's
  own format.
