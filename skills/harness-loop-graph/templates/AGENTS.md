# AGENTS.md

A map, not a manual. Keep it under 100 lines; link out for detail.

## Map
- Architecture: <docs/architecture.md>
- Testing rules: <docs/testing.md>
- Commands: see Commands below
- Agent work records: .agent/README.md
- Design system and screen maps: <design/ — tokens, components, screens ↔ design file, layout principles>

## Commands
- test: `<command>`
- lint: `<command>`
- typecheck: `<command>`
- build: `<command>`
- dev: `<command>`
- open a task: `.agent/bin/new-task.sh --visible|--invisible "<title>"`
- task check: `.agent/bin/check.sh T-###` (must exit 0 before a task is reported done, and after every phase change)

## Never
- <path or action, e.g. edit migrations/ directly>
- <path or action, e.g. read .env*>

## Phases
Every task is in one phase, written as `phase:` in its contract. A change
users will see (`kind: visible`) passes through all three; anything else
(`kind: invisible`) enters build directly. Only the owner skips a phase: a
one-line change of wording is still visible, and needs the owner's waiver
(`Gate: waiver`, `Waives:`, cited in the contract as `waiver: A-####`). A typo
or a one-line fix nobody sees needs no task.

| Phase | Lead | Output | Exit gate |
|---|---|---|---|
| 1 Plan | planner | `plan.md`: proposal, evidence, success measure, 2–3 mockups | the owner picks a direction (`Gate: direction`) |
| 2 Design | designer | `design.md`: frames in <design file link>, every state | the owner confirms (`Gate: design`), then the frames are integrated (`Integrated:`) |
| 3 Build | builder | contract → graph → loop → evidence → review → `summary.md` | `check.sh` exits 0; T3 goes to the owner |

- Design file: <link> · library: <page> · canonical screens: <pages> · flows: <page> · work area: <page>
- UI paths (no change before build): <paths, as in .agent/check.conf>

## Gate policy
The gate is the cost of undoing, not the agent's confidence. Edit this table
to fit the project; what is written here wins over the skill's defaults.

| Tier | Examples | Who decides |
|---|---|---|
| T1 one-click undo | docs, tests, functions inside one module, new files, commits on a local branch | agent; apply when checks are green |
| T2 needs cleanup | shared helpers, auth logic, schema code, public API signatures, new or major-upgraded dependencies, config and CI, architecture patterns | agents; green + trace + independent reviewer approve |
| The owner's two gates (visible change) | which direction to take (end of plan), the finished design before code (end of design) | the owner, with pictures and a recommendation, through .agent/APPROVALS.md (`Gate: direction`, `Gate: design`) |
| T3 cannot undo | running migrations on a shared or production DB, deleting data, production deploys, merge or push to main, outbound messages, spending money, secrets and permissions, force push, license and legal calls | a human only, through .agent/APPROVALS.md |

## Rules (write it twice)
Every rule is written here with its reason and enforced by a check. A rule
with only one of the two is not finished.

| Rule | Why | Enforced by |
|---|---|---|
| A task is done only when every done_when item has evidence | "should pass" is not evidence | `.agent/bin/check.sh` (evidence) |
| T2 decisions need an independent reviewer | the author cannot review their own reasoning | `.agent/bin/check.sh` (t2-review) |
| T3 actions wait for a human | they cannot be undone | `.agent/bin/check.sh` (t3-gate, pending-gate) + permission rules where configured |
| Stop a loop that has stopped learning | the same result twice teaches nothing | `.agent/bin/check.sh` (loop-budget) |
| A visible change goes plan → design → build, each phase closed by its gate | a wrong screen is cheap to revert and expensive to ship | `.agent/bin/check.sh` (phase-order, stage-gate, design-record) |
| A confirmed design is integrated into the design file before code | two copies of a screen drift; the build needs one spec | `.agent/bin/check.sh` (design-integrated) |
| Screens use only library tokens and components | one-off values are how a product starts to look unfinished | <e.g. a design-rules test, a token lint> |
| <project rule, e.g. UI must not import the DB layer> | <reason> | <e.g. eslint no-restricted-imports> |
