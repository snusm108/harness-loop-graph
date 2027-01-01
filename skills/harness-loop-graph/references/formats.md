# File formats checked by `check.sh`

`scripts/check.sh` reads these files with plain `grep`/`awk`. Keep the
keys and markers exactly as shown; everything else in the files is free text.
All paths are relative to `.agent/`.

## `tasks/<T-###>/contract.md`

```markdown
# T-003 · Expired sessions go to the login page
goal: Fix the login redirect loop for expired sessions
kind: invisible
phase: build
inputs: issue #142, src/auth/, logs/2026-11-17.log
output: PR on branch fix/login-loop
constraints: do not touch migrations/
assumptions: "expired" means the session cookie is past maxAge (D-0011)
done_when:
- [DW1] `npm test -- auth.redirect.spec.ts` exits 0
- [DW2] `npm run lint` exits 0
- [DW3] after.png shows /login, not /dashboard, for an expired cookie
undo_tier: T2
unverified:
- [R1] SSO provider redirect on the real tenant · how: log in on staging · status: open
- [R2] Safari keeps the cookie after restart · how: real device · status: accepted A-0005
```

- `kind:` is `visible` (users will see the change: it passes through plan,
  design and build) or `invisible` (it enters build directly).
- `phase:` is `plan`, `design`, `build` or `done`. It is the task's state: a
  fresh agent resumes from it. Change it only when the phase's exit gate is
  met. `kind:` and `phase:` are written together; one without the other fails.
- The header (`# T-### · title`, `goal:`, `kind:`, `phase:`, `inputs:`) exists
  from the start. `done_when`, `constraints`, `undo_tier` and `unverified` are
  written on entering build; a task in `build` or `done` needs at least one
  `- [DW<n>]` item whose text is not a `<placeholder>`.
- Each done_when item starts with `- [DW<n>]`. IDs are unique per task.
- `unverified` items start with `- [R<n>]`, then the item, `how:` the check to
  run in the real environment, and `status:` one of `open`,
  `verified (<date>)` or `accepted A-####` (an approved approval).
- `waiver: A-####` cites an approved approval of the same task with
  `Gate: waiver`, in which the owner skipped a phase (see `APPROVALS.md`).
  The task then starts in the first phase that is left: `build` when both are
  waived (the one-line visible change), `design` when only plan is, `plan`
  when only design is. `new-task.sh --visible --waive plan,design A-####`
  writes the line.
- `kind:` and `phase:` start their line. Written as list items
  (`- kind: visible`) or left as the template's placeholders they count as
  missing, and the task fails `phase-order`.
- The `# T-### · <title>` line gives the dashboard a title; the checker
  ignores it.
- **Older records.** Only tasks numbered at or below `legacy_through:` in
  `check.conf` may lack `kind:` and `phase:`. For them `track: product` reads
  as `kind: visible`, `track: code` (or nothing) as `kind: invisible`,
  `stage_waiver:` as `waiver:`, and `brief.md` as `plan.md`; a waiver without
  `Waives:` covers both phases; the gates are checked when code starts or the
  task finishes. Any other `track:` value fails. A task above the cutoff
  without a contract, or without valid `kind:` and `phase:`, fails
  `phase-order`.

## `tasks/<T-###>/plan.md` (Phase 1, visible change)

```markdown
# T-015 plan · One book at a time on the scripture tab
proposal: "the scripture tab is too busy, show me what I was reading" (2027-01-02)
problem: the scripture tab shows ~50 covers at once and people leave
who: 456 readers in 4 weeks · source: evidence/T-015/opens.tsv
evidence:
- [E1] the top 2 of 1,509 titles get 38% of opens · source: evidence/T-015/opens.tsv
success: opens per tab visit rise from 0.9 to 1.2 · read on: 2 weeks after release · how: evidence/T-015/query.sql
non_goals: the reader itself
adds: nothing; one screen loses three shelves
options:
- A) one current book, two next — removes 45 covers · mockup: evidence/T-015/mock-a.png
- B) a "continue" row above the shelves — adds one row · mockup: evidence/T-015/mock-b.png
- 0) do nothing — the tab stays busy
recommend: A — the evidence says people return to one book
review: evidence/T-015/plan-review.md
direction: A (A-0008)
```

- `proposal:` is the owner's request, verbatim, with its date.
- The checker needs a `success:` line with a value once the task is in
  `design` or later. Everything else is for the reviewer and the owner.
- `direction:` is filled when the owner answers the `Gate: direction` approval.
- An older task may carry the same content as `brief.md`.

## `tasks/<T-###>/design.md` (Phase 2, visible change)

```markdown
# T-015 design
file: https://www.figma.com/design/<key>/<name>
direction: A (A-0008)
work_area: page "Work" · section T-015
library:
- none
frames:
- [F1] scripture tab · reading · frame: 412:88 · states: default, dark, long title
- [F2] scripture tab · nothing read yet · frame: 412:120 · states: empty
motion: none
copy: final in the frames
deviations: none
review: evidence/T-015/design-review.md
Integrated: 2027-01-04 · page "Screens · Scripture" (replaces 301:12, 301:40) · flows: "Scripture" updated · maps: design/SCREENS.md · work area removed
```

- Each frame line starts with `- [F<n>]`. IDs are unique per task. From
  `build` on, every frame must be named on the `Frames:` line of an approved
  `Gate: design` approval.
- `Integrated:` starts with the date (`YYYY-MM-DD`) on which the approved
  frames were merged into the canonical pages of the design file, then says
  where they went and which maps were updated. A visible task with `phase:`
  cannot be in `build` or `done` without it.
- `deviations:` lists where the build had to differ, with the frame updated
  to match.
- summary.md carries one line per frame, in the same form as a done_when
  line: `- [x] F1 — evidence: evidence/T-015/f1-parity.png`.

## `tasks/<T-###>/ui-base.txt` (written by `new-task.sh`)

One line per file under the UI paths that was already changed in the working
tree when the task opened: `<git blob hash> <path>`. While the task is in
`plan` or `design`, the checker compares the working tree with this list and
fails on anything new or different, unless a finished task recorded the same
change in its `ui-done.txt`.

Do not edit it by hand. When the tree holds a UI change that belongs to no
task (a typo fixed without a task, a merge from the main branch), rebase:

```sh
.agent/bin/check.sh --rebase-ui T-### --reason "<whose change it was and why it is not this task's>"
```

It appends a `# rebased <date> (<n> file(s)): <reason>` line and the current
state. The reason is the record; a rebase without one is refused. It is never
the way to get this task's own UI edit past the guard.

## `tasks/<T-###>/ui-done.txt` (written when the task reaches `done`)

The same format, written with `.agent/bin/check.sh -u >
.agent/tasks/T-###/ui-done.txt` just before `summary.md`: the UI changes in
the working tree when the task finished. A plan/design task is not blamed for
a change listed in any task's `ui-done.txt`; once the file changes again, it
is. With UI paths configured, a task with `phase: done` without the file
fails `stage-gate`. An empty file is fine.

## `check.conf` (optional, in `.agent/`)

```
ui_paths: src/screens src/components
legacy_through: T-017
```

- `ui_paths:` lists the path prefixes that hold screen code, separated by
  spaces. `HLG_UI_PATHS` in the environment overrides it. Without either, the
  UI-path part of `stage-gate` is skipped.
- `legacy_through:` is the number of the last task written before phases.
  Tasks up to it are older records (see the contract section). Leave the key
  out in a new install: then every task needs `kind:` and `phase:`.

## `tasks/<T-###>/graph.md`

```markdown
mode: graph            # or: single-loop

| id | job | input | output | done_when | role | tier | status |
|----|-----|-------|--------|-----------|------|------|--------|
| N1 | reproduce bug as a test | issue | failing test | red on main | implementer | T1 | frozen |
| N2 | fix redirect | N1 test | diff | DW1 | implementer | T2 | frozen |
| N3 | deploy to prod | PR | release | smoke ok | human | T3 | pending |

edges: N1→N2, N2→N3
```

- Node rows start with `| N<n> |`. The **last** column is the status.
- Status values: `pending`, `running`, `frozen` (done, read-only), `blocked`.
- `mode: single-loop` still needs one node row (`| N1 | … | T1 | running |`),
  so the node can be marked `blocked` when the loop gives up.
- The **second to last** column is the undo tier: `T1`, `T2` or `T3`.
- The **third from last** column is the role. For a visible change the checker
  treats `implementer` and `builder` nodes as code: before both gates are
  approved, and while the phase is `plan` or `design`, they may only be
  `pending` or `blocked`. A graph is a Phase 3 file; if plan or design work
  is split into nodes, use the roles `scout`, `planner`, `designer`,
  `reviewer` or `human`. A role that starts with `implementer` or `builder`
  counts as code whatever follows it.

## `tasks/<T-###>/runs.md`

```markdown
### N2 · attempt 1
changed: moved the session check before the redirect middleware
EXPECTED: 302 → /login
SAW: 302 → /dashboard
evidence: evidence/T-003/n2-a1.log
```

- One block per attempt. Header: `### N<n> · attempt <k>`.
- A review is its own block, `### N<n> · review <k>`, with `VERDICT: approve|changes`.
  The checker does not count reviews as attempts.
- `SAW:` is compared verbatim across attempts of the same node, so write it as
  one normalized line (no timestamps, PIDs or temp paths).
- Other lines (`changed:`, `tools:`, `evidence:`) are free text to the checker.

## `tasks/<T-###>/summary.md`

```markdown
## Done-when checks
- [x] DW1 — evidence: evidence/T-003/n2-a2.log
- [x] DW2 — evidence: evidence/T-003/lint.log
- [ ] DW3 — screenshot not taken (see A-0004)

## Unverified
- R1 open — log in on staging (A-0006 asks for the test tenant)
- R2 accepted A-0005

Final check: evidence/T-003/final.log
```

- One line per done_when ID. `[x]` means passed; it must name an
  `evidence:` path that exists under `.agent/`.
- Every `R<n>` id from the contract appears in summary.md with its state.

## `DECISIONS.md` (append-only, all tasks)

```markdown
## D-0012 · 2026-11-17 · T-003/N2 · T2
Decision: move refresh-token validation from middleware to service
Options: A) keep in middleware, reorder  B) move to service  C) swap library
Why: A is a dead end (runs.md a1); C is out of scope; B matches user.service
Evidence: evidence/T-003/n2-a2.log
Decided by: agent(implementer) + reviewer approve
Undo: revert commit abc123
```

- Header: `## D-<####> · <date> · <T-###>[/N<n>] · <T1|T2>`.
- A `T2` entry must have a `Decided by:` line that contains both
  `reviewer` and `approve`.

## `APPROVALS.md` (human gate queue, all tasks)

```markdown
## A-0003 · T-003 · status: pending
Request: run migration 0042 on the production DB
Recommend: approve. Adds a nullable column, no lock (dry run: evidence/T-003/migrate-dry.log)
Alternative: wait for the next deploy window
Undo: 0042_down (dry run verified)
Nodes: N5
Continuing meanwhile: N3, N4
Unverified: R1
```

- Header: `## A-<####> · <T-###> · status: <pending|approved|rejected|blocked>`.
- `Nodes:` lists the graph nodes that wait on this decision.
- `Gate:` is `direction` (end of Phase 1), `design` (end of Phase 2) or
  `waiver`. Direction and design are the owner's two gates before code; a
  design approval also has a `Frames: F1, F2` line naming the frames it
  confirms. Attach the images under `Request:`. The line holds gate words only
  (`Gate: direction, design` is allowed); anything else on it fails the check.
  The status may carry a date or a note after the word:
  `status: approved (2027-01-02)`. Every rule reads the first word.
- The heading holds exactly three parts separated by ` · `: the id, the task
  id alone (`T-003`, not `T-003/N1` or `T-003 (home)`), the status. An
  approval written otherwise is not counted for the task.
- `Waives:` (with `Gate: waiver`) names the phase the owner skips for this
  task: `plan`, `design`, or both (`plan, design` or `all`). Without the line
  the waiver waives nothing and the task fails `phase-order` (an older record
  is the exception: there it covers both). The contract cites the approval as
  `waiver: A-####`.
- `Answer:` holds the owner's words, verbatim, with the date. An approved
  approval with a `Gate:` line needs it (`phase-order`). It is a record, not
  proof: the checker cannot tell who wrote it. Only the orchestrator changes a
  status, and only after the owner answered.
- `Unverified:` (optional) names the contract's `R<n>` items this decision
  depends on, so the human sees what is still unchecked.

## `SESSIONS.md` (optional, one per repo)

Used when each repo has its own long-lived worker session per feature.
Not read by `check.sh`; the dashboard reads it.

```markdown
| feature | branch | dispatch id | workspace | stage | open checks | status |
|---|---|---|---|---|---|---|
| checkout-v2 | feat/checkout-v2 | ctx_a1b2c3d4e5f6 | /abs/path | dev | 1 | 2026-12-09 16:20 dev 3c9e1a7 deployed |
```

- One row per feature. Look here before starting a new session; reuse the one listed.
- `stage`: `impl`, `review`, `dev`, `master` or `done`. After the merge, `done`.
- `open checks`: how many real-environment checks are left (a number).
- `status`: one short line that starts with `YYYY-MM-DD HH:MM`, newest state only.
  Put longer history under the table as `### <feature> history`.
- A read-only worker on another provider (review, diagnosis) gets its own row:
  put the role and provider in `feature`, e.g. `checkout-v2 · review (codex)`.

## What `check.sh` enforces

| Rule | Fails when |
|---|---|
| evidence | a done_when ID is missing from summary.md, is `[ ]`, has no `evidence:` path, or the path does not exist |
| t2-review | a `T2` decision for the task lacks `Decided by: … reviewer … approve` |
| t3-gate | a `T3` node is `frozen` without an `approved` approval listing it in `Nodes:` |
| pending-gate | a node is `frozen` while a `pending`/`blocked` approval still lists it |
| loop-budget | a node that is not `blocked` has more attempts than `HLG_MAX_ATTEMPTS` (default 3), or repeats the same `SAW:` 3+ times |
| unverified | a contract `- [R<n>]` id is missing from summary.md, or an item is `accepted` under an approval that is not `approved` |
| phase-order | a task above `legacy_through` has no contract.md, or no valid `kind:` and `phase:` at the start of a line; `kind:` or `phase:` has an unknown value, or only one of them is set, or `kind:` contradicts `track:`; an approved approval of a task with `phase:` has `Gate:` but no filled `Answer:`; the cited waiver has no `Waives:` line; a visible task is in `design` without an approved `Gate: direction`, or in `build`/`done` without an approved `Gate: design` as well; an invisible task is in `plan` or `design`; a task in `build`/`done` has no real `- [DW<n>]` item; summary.md exists while the phase is not `done`, or the phase is `done` and summary.md is missing |
| stage-gate | a visible task has an `implementer`/`builder` node that is not `pending` or `blocked`, or a summary.md, without the approved gates or while its phase is `plan` or `design`; cites a `waiver:` that is not an approved `Gate: waiver` approval of the task, or one whose `Waives:` line holds anything but `plan`, `design`, `all`; has a `track:` value other than `code` or `product`; has an approval whose `Gate:` line holds anything but gate words; or, with UI paths configured, is in `plan` or `design` while a file under those paths differs from its `ui-base.txt` and from every task's `ui-done.txt` and no other task is in build; or is `done` without `ui-done.txt` |
| design-record | a visible task: in `design` or later without `plan.md` (or `brief.md`) carrying `success:`; in `build` or later without a `- [F<n>]` frame in `design.md`, or with a frame missing from the `Frames:` line of an approved design approval; finished without a `- [R<n>]` item in the contract, or with a frame that is not `[x]` in summary.md with an existing `evidence:` path (the plan parts are skipped when the plan phase is waived, the frame parts when the design phase is) |
| design-integrated | a visible task with `phase: build` or `done` whose `design.md` has no `Integrated: <YYYY-MM-DD> …` line (skipped when the design phase is waived, and for older records without `phase:`) |

"In build" for the UI-path check means `phase: build`, or an older record
(at or below `legacy_through`) without `phase:` that has no summary.md yet.
The UI-path check guards against accidents; it is not a security boundary
(the files it reads are written by agents).
