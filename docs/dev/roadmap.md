# The roadmap artifact

https://claude.ai/artifact/7PNefZJjcrAfAidT5CV1c1 (slug
`33b6896c-8695-4c06-95dd-1df6424a49fe`), db collection `items`. Luca reads
and edits it on his phone, presses "Go ahead", then says "carry out the
roadmap" (or pastes the copied list of ids).

## One item
- `title`, `summary`, `area`, `size` (S / M / L / ""), `who` (Claude / Luca /
  Both), `when` (Now / Before 2.0 / After 2.0 / Later), `order` (a number,
  required: the page sorts by it).
- `status`: idea, planned, go (Luca said yes), doing, test (his to try),
  done, dropped.
- `plan`, `limits`, `consider`, `cue` (the good moment for it, and what it
  pairs with), `finish`, `notes` (Luca's own words): plain
  text, one point per line.
- Decisions add `question`, `options` (one per line) and `answer`.
- Luca's edits stamp `editedBy`, `editedAt`, `edited` (field names).
- Old finished items still have `group`, `detail`, `done`; the page reads both.

## Carrying items out
1. Query `status == go` (none: Claude's `planned` ones); read every field, `notes` and `edited` first. The
   answers to decisions they lean on are in the `d-*` items.
2. Set `doing`, build, then `test` with steps to try in `plan`. `done` once
   Luca says it works.
3. Never overwrite a field in `edited` without telling him.
4. New idea: fill in all the fields, so it could be built from the item
   alone. Existing docs need `ifVersion` (read just before writing).
