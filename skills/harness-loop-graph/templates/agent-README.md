# .agent/

The working record of every agent task in this repo. If it is only in the
chat, it does not exist. Formats: see the skill's `references/formats.md`.

## Layout
| Path | What it is | How it is written |
|---|---|---|
| BASELINE.md | test/lint/build state when the harness was installed | once, at install |
| PROGRESS.md | current state of the task in flight | overwritten, kept short |
| DECISIONS.md | decision log, all tasks | append-only |
| APPROVALS.md | human gate queue, all tasks | append; only the status changes |
| LESSONS.md | failure → lesson → layer | append-only |
| tasks/T-###/contract.md | goal, kind, phase; then fence and done_when | header when the task opens; the rest on entering build |
| tasks/T-###/plan.md | Phase 1: proposal, evidence, success measure, options, direction | visible change only |
| tasks/T-###/design.md | Phase 2: frames, library additions, `Integrated:` | visible change only |
| tasks/T-###/ui-base.txt | UI files already changed when the task opened | by new-task.sh; extended only with `check.sh --rebase-ui T-### --reason "…"` |
| tasks/T-###/ui-done.txt | UI files changed in the tree when the task finished | `check.sh -u > …/ui-done.txt` on reaching `phase: done` |
| tasks/T-###/graph.md | Phase 3: nodes, edges, tier, status | status updated as nodes move |
| tasks/T-###/runs.md | Phase 3: one block per attempt, EXPECTED/SAW | append-only |
| tasks/T-###/summary.md | final report with evidence per done_when item and frame | at wrap-up, with `phase: done` |
| evidence/T-###/ | mockups, frame exports, reviews, test logs, screenshots, diffs | by the phase lead and verifier runs |
| evidence/baseline/ | raw logs behind BASELINE.md | once, at install |
| traces/YYYY-MM-DD.jsonl | tool-call trace written by the hook | Claude Code only, git-ignored |
| check.conf | `ui_paths:` the paths that hold screen code; `legacy_through:` the last task written before phases | once, at install |
| bin/check.sh, bin/new-task.sh, bin/trace.sh | the checker, the task starter and the trace hook | trace.sh only on Claude Code |

## Phases
A task is in one phase: `phase: plan | design | build | done` in its contract.
`kind: visible` passes through all three; `kind: invisible` starts at build.

```sh
.agent/bin/new-task.sh --visible   "<title>"   # starts in plan:  contract.md, plan.md
.agent/bin/new-task.sh --invisible "<title>"   # starts in build: contract.md, graph.md
```

| Phase | Ends when | Then |
|---|---|---|
| plan | an approval with `Gate: direction` is approved | write `direction:` in plan.md, set `phase: design` |
| design | an approval with `Gate: design` (`Frames:`) is approved and design.md has `Integrated:` | set `phase: build`, write done_when |
| build | every done_when item and frame has evidence in summary.md | set `phase: done`, run the checker |

To resume: PROGRESS.md, then the task's contract.md (`phase:`), then the file of that phase.

## Rules
- **Single writer.** Only the orchestrator (the main session) writes the log
  files: DECISIONS, APPROVALS, LESSONS, PROGRESS and everything under `tasks/`.
  A verifier writes only the evidence file it is given. Subagents return
  structured results; the orchestrator logs them.
- **Append-only logs.** Never rewrite a DECISIONS, LESSONS or runs entry. Add a new one that supersedes it.
- **Evidence paths are relative to `.agent/`**, e.g. `evidence/T-003/n2-a2.log`.
- **Frozen is read-only.** A frozen node's output is not touched again.
- **Commit everything except `traces/`** (may contain secrets). Large binaries
  are ignored too; record their path and hash in summary.md.

## Before calling a task done
```sh
.agent/bin/check.sh T-003 > .agent/evidence/T-003/check.log 2>&1; echo "exit=$?" >> .agent/evidence/T-003/check.log
```
Exit 0 is required. Fix the record or the work, never the checker.

### check.sh enforces
| Rule | Fails when |
|---|---|
| evidence | a done_when ID is missing from summary.md, unchecked, has no `evidence:` path, or the path does not exist |
| t2-review | a T2 decision of the task lacks `Decided by: … reviewer … approve` |
| t3-gate | a T3 node is frozen without an approved approval listing it in `Nodes:` |
| pending-gate | a node is frozen while a pending/blocked approval still lists it |
| loop-budget | a non-blocked node has more than 3 attempts, or the same `SAW:` 3+ times |
| unverified | a contract `- [R<n>]` item is not named in summary.md, or is accepted under an approval that is not approved |
| phase-order | a task has no contract, or `kind:`/`phase:` are missing or malformed (older records up to `legacy_through` excepted); an approved `Gate:` approval has no `Answer:`; a waiver has no `Waives:`; or the phase is ahead of its gates: design without an approved direction, build without an approved design, build without done_when, done without summary.md |
| stage-gate | code started (an implementer node, a summary, a changed file under the UI paths) while a visible task is in plan or design or lacks its gates; a waiver that the owner did not approve; a finished task without `ui-done.txt` (with UI paths configured) |
| design-record | plan.md lacks `success:`, a frame in design.md is not named by the approved design approval, or a finished task lacks the measure item or parity evidence per frame |
| design-integrated | a visible task is in build or done and design.md has no `Integrated: <date>` line |

### check.sh does not enforce (judgment, on the orchestrator)
- the check was red at least once before the fix
- the evidence file actually shows what the summary claims
- the reviewer ran in a separate context and never saw the implementer's reasoning
- a decision was tiered honestly (a T2 logged as T1 passes the script)
- no T3 action was run outside the graph
- only the orchestrator wrote these files
- a failure produced a LESSONS entry
- the task has the right kind (a visible change logged as invisible passes the script)
- the frames really were moved into the design file's canonical pages, and the parity pictures really match
- an approval was the owner's: `status: approved` and `Answer:` are text an agent can write. Only the orchestrator changes a status, after the owner's answer, quoted with its date
- the UI-path guard is a guard against accidents, not a security boundary: `ui-base.txt`, `ui-done.txt` and the rebase are written by agents, and the guard is off while any task is in build

### When the checker is red for a reason that is not the work
- A visible task in plan or design fails `stage-gate` on a UI file it did not touch: a finished task forgot `ui-done.txt` (write it from that task), or the change belongs to no task (`check.sh --rebase-ui T-### --reason "…"`). A UI edit made for the waiting task itself is not such a case: it waits for build.
- A task opened with `new-task.sh --invisible` fails `phase-order` until its first `- [DW1]` is written. Write it before committing, or the whole-repo run in CI is red.
