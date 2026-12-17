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

## Builds: fewer, and never wasted
- Work collects on the session's work branch (pushed as a backup:
  containers are ephemeral). Only Luca's "push to main" pushes `main`,
  which makes one build per batch.
- The build workflow ignores docs, `*.md` and server-only paths, so
  changelog, lessons and doc commits never build: push those to `main`
  freely. Know which paths trigger which workflow before pushing.
- One release commit (version + build number + What's new), then a
  docs-only "Changelog: x.y.z" commit with the hash.
- Never run the full test suite locally; CI's check job does. Run
  analyze + the tests for what changed, plus the screen sweep / layout
  tests right before a main push: most red builds came from a new
  overlay or a layout breaking on one screen size, not from logic.
- Watch runs with a background Monitor / loop over
  `gh api repos/<o>/<r>/actions/runs/<id>/jobs` (one line per finished
  job, stop when the run completes, cover failures too); never
  foreground sleeps. Only REST `gh api` works (GraphQL is refused).
- After the store upload job: wait ~2 min, then one PushNotification
  (version, build number, one-line what's new); notify failures too.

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

## Docs as memory
- CLAUDE.md stays short: the rules for every session and a map of
  `docs/dev/*.md` to read when a task touches that area.
- Every requested change gets a numbered CHANGELOG item (`[~]` while in
  progress, `[x] → version · date · commit` once landed).
