---
name: harness-loop-graph
description: Use when installing or running an agent workflow in a new or existing repo where product work moves through three phases (plan, design, build), subagents decide and verify on their own, only the owner's choices and irreversible actions go to a human, and every decision and attempt is logged with evidence.
license: MIT
---

# Harness · Loop · Graph

Three ideas.
- **Harness** defines what an agent can do: environment, tools, memory, walls, traces. For a product with screens, the design system is part of it.
- **Loop** judges done by evidence, not by confidence.
- **Graph** splits work into nodes that agents with separate contexts run in parallel.

Two operating goals.
1. **Minimal human involvement.** Agents make every decision that can be undone. A human is involved only in what cannot be undone, and in the two choices no test can make: which direction, and whether the design is right.
2. **Everything on record.** Decisions, attempts, failures and evidence (logs, screenshots) live in files. If it is only in the chat, it does not exist.

Three phases. Every task is in exactly one of them, and the contract says which (`phase:`).

| Phase | Entry | Output | Exit gate |
|---|---|---|---|
| **1 · Plan** | the owner's proposal | `plan.md`: problem, evidence, success measure, 2–3 mockups, a recommendation | the owner picks a direction (`Gate: direction`) |
| **2 · Design** | an approved direction | `design.md`: the frames in the design file, every state drawn | the owner confirms the design (`Gate: design`), and it is **integrated** into the design file (`Integrated:`) |
| **3 · Build** | an integrated design, or a change nobody will see | contract → graph → loop → evidence → review → `summary.md` | `check.sh` exits 0; T3 actions go to the owner |

**Which phase a task enters** (`kind:` in the contract):
- `kind: visible` — a screen, a flow, wording, a behavior users notice. Starts at Phase 1 and passes through all three.
- `kind: invisible` — a fix that restores the designed behavior, a refactor, a test, infrastructure. Enters Phase 3 directly.
- Only the owner can skip a phase (`Gate: waiver`, naming the phase). When in doubt, it is visible.
- **A one-line visible change is still visible.** A changed label, one sentence of copy, one small part: users see it, so it is `kind: visible` and an agent may not decide it is too small for the phases. Ask the owner once; if the owner says to skip, record the answer as an approval with `Gate: waiver`, `Waives: plan, design` and `Answer:`, open the task with `new-task.sh --visible --waive plan,design A-####` (it writes `waiver: A-####` and `phase: build` into the contract), and go to Phase 3. A typo in a comment or a one-line fix nobody sees needs no task at all (see "Opening a task").

No `.agent/` directory: start at **A. Bootstrap**. Otherwise open a task (`.agent/bin/new-task.sh`) and go to the phase it enters. To resume, read `.agent/PROGRESS.md`, then the task's `contract.md` (`phase:`), then that phase's "Read first" list below.

Run project commands and write records in the target repository. Treat the installed skill directory as read-only. Paths such as `templates/…`, `scripts/…` and `references/…` are relative to the directory that contains this file. File formats are fixed: `references/formats.md`. The checker reads them with grep and awk, and the dashboard (`dashboard/build.py`) reads the same files, so keep keys and markers exactly as shown there.

---

## 0. Decision policy (applies in every phase)

### Undo tiers
Every decision and action gets one tier. The gate is **the cost of undoing**, not the model's confidence.

| Tier | Examples | Who decides |
|---|---|---|
| **T1 one-click undo** | docs, tests, functions and refactors inside one module, new files, commits on a local branch | The agent. Apply as soon as the checks are green |
| **T2 needs cleanup** | shared helpers, auth/permission logic, schema definition code, public API signatures, adding or major-upgrading a dependency, config and CI changes, choice of architecture pattern, a new token or component in the design library | Agents among themselves. Green + trace + **independent reviewer approve** |
| **T3 cannot undo** | running a migration on a production or shared DB, deleting data, production deploy, merge or push to main, outbound messages (email, Slack, issue comments), payments and anything that costs money, secret and permission changes, force push, license and legal calls | **A human only** |

Copy this table into the `Gate policy` section of the project's `AGENTS.md`. If the user edits that section, their version wins.

### The owner's two gates
Undo tiers price the cost of undoing. A change to what users see has a second cost that no test prices: whether it is the right thing, and whether it looks right. A wrong screen is cheap to revert and expensive to ship.
- Two decisions go to the owner whatever their tier: the **direction** at the end of Phase 1 and the **design** at the end of Phase 2. Both are `APPROVALS.md` entries with a `Gate:` line.
- Everything else in those phases stays with agents: gathering evidence, drawing options, building frames from the library, reviewing them, integrating them.
- Ask with pictures, never with prose alone. Each request carries the images, a recommendation, and what each option adds and removes.
- The owner may skip a phase for one task (a copy fix, a one-component change) with a `Gate: waiver` approval that names the phase (`Waives: plan`, `Waives: design` or both). An agent may not. The contract cites the approval (`waiver: A-####`) and starts in the first phase that is left: `build` when both are waived, `design` when only plan is, `plan` when only design is. A waiver without a `Waives:` line waives nothing.
- Later phases do not start early. Code written before the design is approved is a sunk cost that argues for itself, so the checker refuses it (`phase-order`, `stage-gate`).

### How an agent decides (T1, T2)
1. Write down 2–3 options. Only one option means there is nothing to decide: proceed.
2. Compare briefly on: correctness, consistency with existing code, simplicity, reversibility, cost and performance.
3. Choose, and record it in `DECISIONS.md`. For T2, get a reviewer subagent's approval in a separate context first, then record it.
4. When a requirement can be read two ways, take the most reasonable reading, **record it as an assumption**, and proceed. Raise it to the owner only if the wrong reading would cost more than a day of rework or visibly change behavior for users.

### Running the human gate
- Write the request in `APPROVALS.md`: options, recommendation, impact, how to undo, and the related real-environment items from the contract's `unverified` list. Then **stop only the work that depends on it.** Independent nodes and independent tasks keep going.
- Do not ask one at a time. **Batch** the requests and attach a recommendation to each, so the owner can answer "all as recommended".
- If nobody is there (unattended run), prepare everything up to the gate and stop. Never run a T3 action, pick a direction or confirm a design on the owner's behalf.
- Record the owner's answer verbatim with its date in the approval, on an `Answer:` line. One approval covers one task. The checker refuses an approved `Gate:` approval without it.
- **Only the owner's answer makes a status `approved`.** The orchestrator changes the status after the owner answered, never before and never for the owner. `status: approved` is a record: the checker cannot tell who wrote it, so writing one the owner did not give defeats every gate silently. A subagent never edits a status.

### When stuck
The same result (`SAW:`) twice means the loop has stopped learning.
1. Ask a **diagnostician** subagent in a fresh context to restate the problem. Once.
2. Same result again: set the node to `blocked`, file an `APPROVALS.md` entry with `status: blocked`, attach everything tried and every dead end, and hand it to a human.

### Roles
One agent leads each phase; an independent reviewer judges its output in a separate context. The lead of the main session (the **orchestrator**) owns the task's state and is the only writer of the log files.

| Phase | Lead | Reviewed by | The owner decides |
|---|---|---|---|
| 1 Plan | **planner** | reviewer (does the evidence support the problem?) | the direction |
| 2 Design | **designer** | reviewer (frames against plan, library and layout principles) | the design |
| 3 Build | **builder** (with implementer, verifier, scout, diagnostician nodes) | reviewer (contract, diff, evidence; parity against frames) | T3 actions |

The reviewer never receives the lead's reasoning. Full prompts and return formats: `references/roles.md`.

---

## A. Bootstrap: install the harness

### A1. Scout (existing project)
Use a read-only subagent to find:
- stack, package manager, monorepo or not
- commands for test, lint, typecheck, build, dev server (from package scripts, Makefile, CI config)
- existing agent docs (`AGENTS.md`, `CLAUDE.md`, `.cursorrules`, `.claude/`)
- danger zones: migrations, infra, payments, auth, secret files, deploy scripts
- directory layout and main entry points, and which paths hold the screens (the **UI paths**)
- whether a design file exists, and how it is organized

New project: instead of scouting, write a **project contract** first (Phase 3, step 3.1 format). If the user did not pick a stack, the agent picks one and records the decision (T2: early, so still cheap to undo). Then set up **the test runner, lint and a minimal CI before any code**. Without them the loop has no evidence.

### A2. Baseline
Run test, lint and build once. Save the results in `.agent/BASELINE.md` (`templates/BASELINE.md`) and the raw logs in `.agent/evidence/baseline/`. The point: failures that were already there are not blamed on new work.

### A3. Create the directory
```
AGENTS.md                  # root map, ≤ 80 lines. A map, not a manual
.agent/
  README.md                # how to use this directory        ← templates/agent-README.md
  BASELINE.md              # state at install                 ← templates/BASELINE.md
  PROGRESS.md              # task in flight, and its phase    ← templates/PROGRESS.md
  DECISIONS.md             # decision log, append-only        ← templates/DECISIONS.md
  APPROVALS.md             # human gate queue                 ← templates/APPROVALS.md
  LESSONS.md               # failure → lesson → layer         ← templates/LESSONS.md
  check.conf               # ui_paths: <paths that hold screens>  (projects with a UI)
                           # legacy_through: T-###  (only when updating a repo with older records)
  tasks/<T-###>/           # contract.md (kind, phase) from the start     ← templates/task/
                           #   Phase 1: plan.md · Phase 2: design.md
                           #   Phase 3: graph.md runs.md summary.md
  evidence/<T-###>/        # mockups, frame exports, test logs, screenshots, diffs
  traces/YYYY-MM-DD.jsonl  # tool-call trace written by the hook
  bin/check.sh             # ← scripts/check.sh      (chmod +x)
  bin/new-task.sh          # ← scripts/new-task.sh   (chmod +x)
  bin/trace.sh             # Claude Code only ← scripts/trace.sh (chmod +x)
```
Add only `.agent/traces/` and `.agent/dashboard.html` to `.gitignore`: traces can contain secrets, and the dashboard is a generated copy of the record with local paths. Commit everything else so the record lives in git history. Large binary evidence (video) is ignored too; put its path and hash in `summary.md`.

### A4. AGENTS.md (the map)
Start from `templates/AGENTS.md`: sections Map, Commands, Never, Phases, Gate policy, Rules (write it twice). Merge missing sections into an existing `AGENTS.md` without overwriting project instructions. Only on Claude Code, add this line once to `CLAUDE.md`: "Read AGENTS.md first."

### A5. Walls and traces

**Codex:** Keep the active sandbox, approval policy and project instructions. Leave `.claude/`, `CLAUDE.md` and Codex configuration untouched. Put project restrictions in the Never section of `AGENTS.md`. These are instructions, so omit any claim that permission rules enforce them. This plugin installs no hook. Record tools and commands without secrets on the `tools:` line of every attempt in `runs.md`, including on subsequent tasks. Report this logging mode at installation.

**Claude Code:** Merge `templates/settings.json` into `.claude/settings.json`. Keep every existing value.
- `permissions.deny` and `permissions.ask` are the walls. `hooks.PostToolUse` runs `.agent/bin/trace.sh`, which appends one JSON line per tool call (uses `jq`, falls back to raw).
- The lists in the template are examples. Rewrite them for the danger zones found in A1, using the project's real commands.
- **Verify the rule syntax against the current Claude Code permissions docs before relying on it.** Prefer prefix rules such as `Bash(git push:*)`. Avoid a wildcard in the middle of a pattern unless you have verified how it matches. Rules that try to constrain arguments are easy to slip past; they are a wall against accidents, not a security boundary.
- Rules are evaluated deny, then ask, then allow. A deny cannot be narrowed by an allow.

**Other agents:** no hooks or permission rules? The orchestrator writes the tools and commands used into each `runs.md` block (`tools:` line), and the Never list in `AGENTS.md` is the only wall. Say so in the install report.

### A6. Role subagents
If the runtime supports role files (Claude Code: `.claude/agents/`), create the four phase roles from `references/roles.md`: **planner**, **designer**, **builder** and **reviewer**. Each file says what the role reads first, what it may touch, what it returns and where it stops for the owner. The node roles of Phase 3 (implementer, verifier, scout, diagnostician) may be role files too, or prompts pasted into a general-purpose subagent. A library or a service with no screens needs only builder and reviewer.

On Codex, use the role prompts from `references/roles.md` when delegation is permitted. If unavailable, scout and run independent nodes sequentially. Never self-approve T2 work. Leave affected nodes pending until a separate reviewer has assessed the contract, diff and evidence.

If role files accept a model setting (Claude Code: `model:` in the frontmatter), set the tier from step 3.3 "Provider and model selection": planner, designer, builder, implementer, reviewer and diagnostician on the top model, scout on a mid model, verifier on the cheapest.

### A7. Design harness (projects with a UI)
Skip this for a library or a service. For a product with screens, install the design side of the harness before the first visible task. Phase 2 cannot run without it.
- **Inventory** (read-only scout): the tokens in code (color, type, spacing, radius, motion, elevation), the shared components and their states, every screen with its route and source file, and the values in screens that bypass tokens.
- **One library, written twice.** Tokens and components exist in code and in the design file (Figma or whatever the team uses) under the same names. Pick one side as the source for each kind and record it as a decision. A check compares the two and fails on drift: that is the second copy of the rule.
- **The design file has four places**, and the project's `AGENTS.md` names them:
  1. the **library** (tokens, styles, components),
  2. the **canonical screens** (one frame per screen and state: the spec),
  3. the **flows** (how screens connect, and the motion),
  4. the **work area** (one section per task: proposals that are not the spec yet).
  Phase 2 draws in the work area and, once the owner confirms, integrates into the other three.
- **Maps in the repo**, because the design tool is not the record: `design/TOKENS.md` (or a generated `tokens.json`), `design/COMPONENTS.md` (component ↔ code symbol ↔ library node), `design/SCREENS.md` (screen ↔ route ↔ source file ↔ frame link ↔ states drawn), and the written layout principles the reviewer checks against (`design/PRINCIPLES.md`). Agents read these before they open the design file.
- **UI paths.** Write the paths that hold screen and component code in `.agent/check.conf` (`ui_paths: src/screens src/components`). Leave the token definitions out: Phase 2 may add a token. The checker then refuses changes under these paths while a visible task is still in plan or design. It is a guard against accidents (an agent that starts coding early), not a lock: see "UI changes that are not this task's" under "Opening a task".
- **Baseline the debt.** Screens that break the system go in a list that may only shrink. New work never adds to it.
- If there is no design file yet, building the library and drawing the existing screens into it is the first visible task. Draw what ships today, not what it should be: the file must be true before it can lead.

### A8. Record and report
- Record the install in `DECISIONS.md` under `T-000` (template entry `D-0001`): gate policy, deny list, UI paths, how the commands were inferred. It changes config, so it is T2: have a reviewer look at the gate policy and deny list before recording.
- Report briefly: what was installed, how many baseline failures, what the default gate policy is. Do not wait for confirmation of the gate policy. Proceed on the default and tell the user it can be edited in `AGENTS.md` at any time.

---

## Opening a task

```sh
.agent/bin/new-task.sh --visible   "<title>"   # kind: visible,   phase: plan  → contract.md header, plan.md
.agent/bin/new-task.sh --invisible "<title>"   # kind: invisible, phase: build → contract.md, graph.md
.agent/bin/new-task.sh --visible --waive plan,design A-#### "<title>"   # the owner waived both phases: phase: build
```
It takes the next `T-###`, writes the files for the entry phase and prints the id. The contract header exists from the first minute:

```
# T-### · <title>
goal: one sentence
kind: visible | invisible
phase: plan | design | build | done
inputs: the request verbatim, with its date (for a visible task: plan.md)
```

- **The phase line is the state.** Change it only when the exit gate of the phase is met, in the same edit that records the gate. Run `.agent/bin/check.sh T-###` after each change: it fails if the record does not support the phase.
- `done_when`, `constraints`, `undo_tier` and `unverified` are written on entering Phase 3. Phases 1 and 2 have no test command yet: their checks are the reviewer's verdict and the owner's gate.
- Keep `.agent/PROGRESS.md` to a few lines: task, phase, what is waiting on whom, what comes next.
- A typo, a one-line fix, a docs-only change, a question and its answer need no task. Anything T2 or T3 does, whatever its size.
- A typo and an invisible one-liner need no task; a visible one-liner (a label, a sentence users read) needs the owner's waiver and a task. The difference is who sees it, not how long the diff is.
- **Every task has a contract with `kind:` and `phase:`.** A task folder without one, or with the template's placeholders still in place, fails `phase-order`. The exception is older records: when updating a repo that already has tasks, write `legacy_through: T-###` (the last task written before phases) in `.agent/check.conf`. Tasks up to that number are read by the older rules (`track: product`, `track: code`, `brief.md`, no `phase:`) and stay valid; do not rewrite them. Without the key, no task is an older record. Raising the number later is a T2 decision: it takes tasks out of the phase rules.
- **UI changes that are not this task's.** While a visible task waits in plan or design, other work goes on, and not every change is committed at once. Three records keep the guard from blaming the waiting task:
  - `ui-base.txt`, written by `new-task.sh`: what was already changed when the task opened.
  - `ui-done.txt`, written by a task when it reaches `phase: done` (`.agent/bin/check.sh -u > .agent/tasks/T-###/ui-done.txt`): the UI changes in the tree at that moment. Every task that finishes writes it when UI paths are configured, also an invisible one; the checker asks for it.
  - a rebase, for changes that belong to no task (a typo fixed without a task, a merge from the main branch): `.agent/bin/check.sh --rebase-ui T-### --reason "<whose change it was and why it is not this task's>"`. It appends the current state and the reason to the waiting task's `ui-base.txt`. Never use it to get the waiting task's own UI edit past the guard: that edit waits for Phase 3. The reviewer of the task reads the reasons.

---

## Phase 1 · Plan

**Entry:** the owner's proposal. **Lead:** planner. **Output:** `tasks/T-###/plan.md`. **Exit:** the owner picks a direction.

**Read first:** `AGENTS.md`; the proposal; the product's direction and metrics docs; the design maps (`design/SCREENS.md`, `design/COMPONENTS.md`); `LESSONS.md` entries with layer `product`.

**May touch:** `.agent/` and mockup files. Nothing under the UI paths; throwaway mockup code lives outside the repository.

### Steps
1. **Record the proposal** verbatim, with its date, on the `proposal:` line. Do not paraphrase: later readers need to see what was actually asked.
2. **Evidence and problem.** State the problem in one sentence from the user's side, who has it and how many. Every claim has a source: a query, a quote, a recording. "Users find it confusing" without one is an opinion: label it as one. Save the queries and their results in `evidence/T-###/`.
3. **Success measure.** Write `success:` as a number or a behavior that can be observed, with the date it will be read and how. If it cannot be written, the problem is not understood yet.
4. **Smallest addition.** Count what each option adds: screens, choices, settings, words. Each one is a cost the evidence must pay for. Prefer a change inside an existing screen to a new one, and always include "do nothing".
5. **Mockups.** Draw 2–3 directions that differ in idea, not in color, and include the cheapest. Use the library's real components and tokens, so an option that looks good is also buildable. Save the images in `evidence/T-###/`. A rough sketch is fine for a first conversation; it is not evidence for the gate.
6. **Review.** A reviewer in a separate context checks the plan against its evidence (`evidence/T-###/plan-review.md`) before the owner is asked.
7. **Ask.** File one approval: `Gate: direction`, the images, a recommendation, and for each option what it adds and what it removes. Independent work continues meanwhile.

### Exit
- `approved`: write the chosen option on the `direction:` line of `plan.md`, set `phase: design`.
- `rejected` is an outcome, not a failure. Record why in `DECISIONS.md`, then close the task or return to step 2.
- The owner may answer with changes. Redraw, and ask again under the same approval.

### Checklist
- [ ] the proposal is recorded verbatim with its date
- [ ] every claim in `plan.md` names a source, and `success:` is observable *(check.sh: design-record, from the next phase on)*
- [ ] "do nothing" and the cheapest option are among the options; each says what it adds and removes
- [ ] the mockups use library components and are saved under `evidence/T-###/`
- [ ] a reviewer approved the plan against its evidence *(judgment)*
- [ ] one approval with `Gate: direction`, the images and a recommendation is filed; no file under the UI paths changed *(check.sh: stage-gate)*

---

## Phase 2 · Design

**Entry:** an approved direction. **Lead:** designer. **Output:** `tasks/T-###/design.md`. **Exit:** the owner confirms the design **and** it is integrated into the design file.

**Read first:** `plan.md` (the `direction:` line and the approval it cites); the design maps and the written layout principles; the project's design rules; the library page of the design file; the canonical frames of the screens being changed.

**May touch:** the task's section in the work area of the design file; the library, when something is missing (step 2); the token definitions in code, for a new token; `.agent/`; the design maps in the repo. Still nothing under the UI paths.

The design file is the spec. What is not in it does not get built.

### Steps
1. **Build the proposal in the work area**, in a section named after the task. Use library components, variables and styles only. A one-off value in a screen is a defect. Words are final: the copy in the frames is the copy that ships.
2. **Library first.** When the design needs a token or a component the library lacks, add it to the library before a frame uses it, and to the maps in the repo. A new token is added to the code tokens in the same step, so the drift check stays green. A new component is drawn in the library now and listed under `library:` in `design.md`; its code is the first node of Phase 3, before any screen uses it. Either is a T2 decision: reviewer approval, recorded.
3. **Every state is drawn:** default, empty, loading, error, disabled, long text, the smallest and largest supported device, large text, light and dark where both exist, and each step of an interaction with the transition named (duration and curve tokens).
4. **Self-review** against the project's written layout principles, frame by frame. Then an independent **reviewer** checks the frames against the plan, the library and the checklist in `references/roles.md` (`evidence/T-###/design-review.md`). It never sees the designer's reasoning.
5. **List the frames** in `design.md`, one line each: `- [F1] <screen · state> · frame: <link or node id> · states: <what it shows>`. Export one image per frame into `evidence/T-###/`.
6. **Ask.** File one approval: `Gate: design`, a `Frames: F1, F2` line naming what is being confirmed, the exports and the reviewer's verdict. A frame added or redrawn after approval needs a new approval that names it.
7. **Integrate** once the owner confirms. The work area is a proposal; the canonical pages are the spec.
   - Move or merge the confirmed frames into the canonical screen pages, replacing the frames they supersede.
   - Update the flows and prototype notes that pass through the changed screens.
   - Update the maps in the repo: the screen index, the component map, the tokens. Mark the changed screens as designed but not yet built (with the task id).
   - Remove the task's copy from the work area, so there is one source.
   - Record it in `design.md`: `Integrated: <YYYY-MM-DD> · <pages the frames went to> · maps: <files updated>`, and correct the frame links if they changed.

### Exit
- Design `approved` and `Integrated:` written: set `phase: build`.
- The owner may confirm some frames and return others. Integrate nothing until every frame the build needs is confirmed.

### Checklist
- [ ] every frame is built from library components, variables and styles; nothing detached, no raw value
- [ ] anything new was added to the library and the code tokens first, with reviewer approval *(check.sh: t2-review)*
- [ ] every state is drawn, copy is final, transitions are named
- [ ] the self-review against the layout principles and the independent review are in `evidence/T-###/` *(judgment)*
- [ ] `design.md` lists every frame, and an approved `Gate: design` approval names each on its `Frames:` line *(check.sh: design-record)*
- [ ] the frames are in the canonical pages, flows and maps are updated, the work-area copy is gone, and `Integrated:` says when and where *(check.sh: design-integrated; that it really happened: judgment)*

---

## Phase 3 · Build

**Entry:** an integrated design (`kind: visible`), or the contract itself (`kind: invisible`). **Lead:** builder. **Output:** the change, `summary.md` and its evidence. **Exit:** `check.sh` exits 0.

**Read first:** `AGENTS.md` (Commands, Never, Gate policy); `contract.md`; for a visible task `plan.md`, `design.md` and the frames it lists; `PROGRESS.md`; `runs.md` and the dead ends so far; `LESSONS.md`.

**May touch:** the fence written in the contract.

### 3.1 Contract (`tasks/T-###/contract.md`)
Complete the header written when the task was opened:
```
goal: one sentence
kind: visible | invisible
phase: build
inputs: the issue or request verbatim, related files, logs (visible: plan.md, design.md)
output: a reviewable artifact (PR, document, script)
constraints: what is forbidden; fence = paths that may be edited
assumptions: where the reading split and which reading was taken (D-####)
done_when:
- [DW1] deterministic check: test name, `command` exits 0, screenshot condition
undo_tier: highest tier in the task
unverified:
- [R1] what only the real environment can show · how: the check to run there · status: open
```
The test: if `done_when` cannot be written as deterministic checks, the task is not understood yet. Scout more, or fix a reading as an assumption and write it again.

A check this environment cannot run (a real device, a production account or production data) moves to `unverified`. Keep a deterministic stand-in for it in `done_when` (a local double, a staging copy) and record why it moved as a D-####. An `unverified` item closes only when it is `verified` (with evidence) or the user accepts the risk (`accepted A-####`, an approved approval).

**For a visible task, the design is the spec:**
- `done_when` names the frames: one parity check per frame (`F1` built screen matches the frame at the same size and data), the project's token and component lint, and the update of the design maps.
- The plan's `success:` becomes an `unverified` item (`how:` the query, and the date to read it).

### 3.2 Design the graph (`graph.md`)
- **First ask whether a single loop is enough.** If folding everything into one node loses nothing, do not build a graph. Record that too: `mode: single-loop`.
- How to cut nodes:
  - Different failure cause, different node.
  - Work with one right answer (merge, sort, dedupe, aggregate) is a **code node**, not a model node.
  - Nodes that need review (T2 and up, document and research nodes) are reviewed by a different node from the one that did the work.
- Apply the **early-start test** to every edge: "What breaks if B starts before A?" If nothing breaks, delete the edge and run them in parallel.
- Node table (tier, then status, are the last two columns):
```
mode: graph

| id | job | input | output | done_when | role | tier | status |
|----|-----|-------|--------|-----------|------|------|--------|
| N1 | write a test that reproduces the bug | issue | failing test | red on current code | implementer | T1 | frozen |
| N2 | make N1's test pass | N1 test | diff | DW1 | implementer | T2 | running |

edges: N1→N2 (N2 turns N1's test green), N3 ∥ N2
```
Status is one of `pending`, `running`, `frozen` (done, read-only), `blocked`.

### 3.3 Roles and context separation
The **builder** is the orchestrator of this phase: it owns the contract, the graph, the state and every log file. **Only the orchestrator writes log files** (single writer). Subagents return structured results and nothing else.

| Role | Does | Receives | Returns |
|---|---|---|---|
| scout | read-only exploration | a question | facts + file paths |
| implementer | the node's work | contract excerpt, node spec, fence, dead ends, last feedback | diff summary, decisions made (options, reason), self-assessed risks |
| verifier | runs deterministic checks, fixes nothing | done_when, commands | pass/fail + log path + EXPECTED/SAW/WHERE |
| reviewer | independent review, second opinion on T2, verdict on document and research nodes, parity of built screens against frames | contract, diff, evidence, frames. **Never the implementer's reasoning** | approve / changes (exact location, reason) |
| diagnostician | restates the problem when stuck | contract, all of runs.md, evidence | new hypothesis, a different framing, or "needs a human" |

- Full prompts with exact return formats: `references/roles.md`.
- Isolate parallel implementers with **git worktrees** where possible.
- Every subagent prompt includes: node id, fence (paths it may edit), the Never list, the return format, and "return every decision with its options and reason".

**Worker sessions across repos (optional).** When one feature spans several repos and each repo has its own long-lived worker session, keep one session per feature per repo and reuse it. Register them in each repo's `.agent/SESSIONS.md` (format in `references/formats.md`) and look there before starting a new one.

**Provider and model selection.** Start from the workspace default: the provider and model already configured for this workspace (session, orchestrator, role files). Bring in a different provider only when **both** hold:
1. **More than one provider is available.** Its CLI is installed and logged in (for example `command -v codex` succeeds).
2. **The orchestrator can coordinate it.** It can start a worker on that provider and collect the result in the role's return format (for example an orchestrator whose worker-start accepts an agent choice).

If either fails, use the default provider everywhere and write `fallback: default provider` in `runs.md` or the decision entry.

Where a second provider earns its cost (work where one model's blind spots repeat):

| Work | Why another provider | Default-only fallback |
|---|---|---|
| reviewer (independent review, T2 second opinion, plan and design review) | its reasoning does not overlap with the lead's | fresh-context default provider, top model |
| diagnostician (same `SAW:` twice) | the same failure is not re-read by the same eyes | default provider, top model |
| several independent evaluations of one plan or design | mix in some so the verdicts do not lean one way | default only |
| a job the default model handles poorly (a language, a tool) | a better model exists for it | default, and record the limit |

Every other role stays on the default provider and only picks a tier: planner, designer, builder and implementer on the top model, scout on a mid model, verifier on the cheapest. Leave another provider's model unset unless there is a reason to pin it.

- Other-provider workers used for review, diagnosis or evaluation are **read-only** (they edit nothing), so they may run alongside the feature's implementer session. Reuse the same one for the same feature.
- Results come back in the same format as any role (`references/roles.md`). Record which provider and model gave each verdict in `runs.md` and in the `Decided by:` line of `DECISIONS.md`.
- Sessions on another provider may not show up in the runtime's own session list; track them through the orchestrator's status and `SESSIONS.md`.

### 3.4 Node loop
```
1. Check first: write a failing test/check → verifier confirms red → save evidence
   (a check that is already green proves nothing)
2. implementer attempt
3. verifier run → evidence/<T>/<node>-a<n>.log
4. pass → (T2 and up, or a document/research node) reviewer → on approve the node is frozen (output read-only)
5. fail → write feedback, retry (max 3 attempts)
     FAILED / EXPECTED / SAW / WHERE / FENCE / DEAD ENDS
6. same SAW twice → diagnostician once → same again → blocked, escalate
```
- One block in `runs.md` per attempt: `### N2 · attempt 1`, then `changed:`, `EXPECTED:`, `SAW:`, `evidence:`.
- Write `SAW:` as one normalized line (no timestamps, pids, temp paths). It is compared verbatim across attempts.
- Frozen nodes are not rerun. Only the failed node is rerun, with feedback.
- Budget: 3 attempts per node, 1 diagnostician call. At the limit, stop and record.
- A T3 node becomes `frozen` only after its `APPROVALS.md` entry is `approved` by a human and the action has run.
- Format nits (a file name, a missing template field) are not fails. The verifier lists them separately and the orchestrator puts only their count in `summary.md`. A missing evidence file or missing raw output is not a nit: it is a fail.
- **Visible task:** build from shared components. If the screen needs something the library lacks, stop and go back to Phase 2, step 2: add it there first. The design file and the code never disagree silently: when the code must differ, the frame is updated in the same task and the difference goes back through the design gate.

### 3.5 Evidence
Every claim has an evidence file. "It should pass" is not evidence.
- **Backend / library:** raw test output, typecheck and lint results, output of a repro script, API request and response (curl or httpie output).
- **UI:** **screenshots** before and after. Use a Playwright script, a simulator or any available browser tool: `evidence/<T>/<node>-before.png`, `-after.png`. For an interaction flow, one screenshot per step or a GIF.
- **Frame parity (visible task):** per frame, the built screen next to the frame at the same size and data: `evidence/<T>/f1-parity.png`. Differences are either fixed or written down in `design.md` (`deviations:`) with the frame updated to match.
- **Performance:** the measuring command, the environment, numbers before and after.
- **Document / research nodes:** the reviewer's verdict against a checklist.
- Passing against a mock or a local stand-in is not passing in the real environment. Put whatever only the real environment has (permissions, config, data volume, network) in the contract's `unverified` list.
- Quoting another session's record without its raw output is not evidence. Run it again.
- Commit per node, with trailers `Task: T-###`, `Node: N#`, `Decision: D-####`. The git history itself becomes the audit log. (A project may reserve commits for the owner in its `AGENTS.md`; then commit when asked, with the same trailers.)

### 3.6 Final check and wrap up
1. **Final check.** In a graph task, once every node is frozen, a verifier in a fresh context runs the whole `done_when` once and saves it as `evidence/T-###/final.log`. Green nodes one by one do not prove the combined result. Gather the failures into one fix node: it gets the related frozen outputs as its fence (only this node may unfreeze them), runs the 3.4 loop, and checks the whole `done_when` on every attempt. In a single loop the last verifier run is the final check.
2. With UI paths configured, record the UI changes the task leaves in the working tree: `.agent/bin/check.sh -u > .agent/tasks/T-###/ui-done.txt`. Then write `tasks/T-###/summary.md` from `templates/task/summary.md`. One line per done_when ID: `- [x] DW1 — evidence: evidence/T-###/n2-a2.log`. A visible task also carries one line per frame: `- [x] F1 — evidence: evidence/T-###/f1-parity.png`. Leave an item `[ ]` if it did not pass; do not round up. Name every `unverified` item with its state: verified (evidence), accepted (A-####) or still open.
3. Set `phase: done` in the contract, clear the "designed, not yet built" marks in the design maps, then run the checker and keep its output as evidence:
   ```sh
   .agent/bin/check.sh T-### > .agent/evidence/T-###/check.log 2>&1; echo "exit=$?" >> .agent/evidence/T-###/check.log
   ```
4. **Exit 0 is required before the final report.** On exit 1, fix the work or the record, never the checker, and run it again. A task that cannot reach exit 0 is reported as not done, with the `FAIL` lines.
5. Report to the user, short: the result, the items that need approval (batched, each with a recommendation), the path to `summary.md`. Do not replay the steps. While `unverified` items are open, report "done (N unverified in the real environment)", not "done", and list each item with how to check it.
6. **Ask before building a dashboard.** People want different things, so do not build one unasked. End the report with "Build a dashboard? one HTML file / live local server / no". Then run `python3 <this skill>/dashboard/build.py --root <project>` (writes `.agent/dashboard.html`) or `--serve <port>`. If the user already answered once, follow that answer.

### Measure (after release)
The plan's success measure is read on its date: the query and its result close the `unverified` item. A change that missed its measure is a lesson for the product layer (section L) and a candidate to remove. Removing it, or trying again, is a new proposal: it starts at Phase 1.

### Checklist (before closing a task)
- [ ] done_when was written before any work, and each check was red at least once *(judgment)*
- [ ] every done_when item has an evidence file, and no mock-only pass or quoted record counts as a real-environment pass *(check.sh: evidence; the rest: judgment)*
- [ ] (graph task) the final check ran once in a fresh context after every node was frozen *(judgment)*
- [ ] every `unverified` item is named in summary.md as verified, accepted or open *(check.sh: unverified)*
- [ ] every T2 decision records reviewer approval *(check.sh: t2-review)*
- [ ] no T3 action was run without approval; only approved ones ran *(check.sh: t3-gate, pending-gate; actions outside the graph: judgment)*
- [ ] no loop kept running after the same result twice *(check.sh: loop-budget catches the third)*
- [ ] only the orchestrator wrote log files *(judgment)*
- [ ] every failure has a LESSONS entry with layer and fix *(judgment)*
- [ ] (visible task) direction and design were approved and the design integrated before code, every frame has parity evidence, the design file matches what was built, and the success measure is an `unverified` item *(check.sh: phase-order, stage-gate, design-record, design-integrated; the match and the measure: judgment)*
- [ ] `phase: done`, `.agent/bin/check.sh T-###` exited 0 and its output is in `evidence/T-###/check.log`
- [ ] summary.md exists, and the user report batches the pending approvals with recommendations and the open `unverified` items with how to check them

---

## L. Learn: every failure upgrades the system
Do not stop at fixing the output. Record the **kind** of failure against the layer that owns it, and fix that layer.

| Failure | The lesson takes the form of | Layer |
|---|---|---|
| Could not see needed information (logs, production state) | a read-only tool or command | harness |
| Repeated a previous dead end | Never list, or dead ends in PROGRESS | harness |
| Edited a file it should not touch | settings deny rule, or fence | harness |
| A screen was built from raw values or one-off parts | token or component lint, library entry | harness (design) |
| "Fixed" without a reproducing test | required CI check | loop |
| Same error over and over | exit condition, stronger feedback format | loop |
| The built screen drifted from the design | parity check in `done_when` | loop |
| Parallel nodes overlapped | scope-splitting rule | graph |
| Trivial and risky changes got the same review | re-tier the undo tiers | graph |
| A feature shipped and was not used | the plan needs evidence and a success measure | product (Phase 1) |
| The owner rejected a finished screen | the gate moved earlier: mockup before design, design before code | product (Phase 1, 2) |
| The design file and the app drifted apart | integrate before code; update the frame when the code must differ | product (Phase 2) |

- `LESSONS.md` entry: `L-#### · date · symptom · cause · fix (file or check) · layer` (layer: harness, loop, graph or product)
- **Write it twice.** A new rule goes into `AGENTS.md` with its reason, and the same rule is enforced by one of: lint, CI, a hook, a permission rule. Only one of the two means not finished.
- "Tell the agent to be careful in the prompt" does not go in the fix column. Allowed only when no structural fix exists, and then the reason is written next to it.

### This skill writes its own rules twice
The rules above are prose. `scripts/check.sh` (installed as `.agent/bin/check.sh`) is the second copy. It exits 1 when:

| Rule | Fails when |
|---|---|
| evidence | a done_when ID is missing from summary.md, is `[ ]`, names no `evidence:` path, or the path does not exist |
| t2-review | a T2 decision of the task lacks `Decided by: … reviewer … approve` |
| t3-gate | a T3 node is `frozen` with no `approved` approval listing it in `Nodes:` |
| pending-gate | a node is `frozen` while a `pending` or `blocked` approval still lists it |
| loop-budget | a non-blocked node has more than 3 attempts (`HLG_MAX_ATTEMPTS`), or the same `SAW:` 3+ times |
| unverified | a contract `- [R<n>]` item is not named in summary.md, or is `accepted` under an approval that is not `approved` |
| phase-order | a task above `legacy_through` has no `contract.md`, or its `kind:` or `phase:` is missing, still a placeholder or not at the start of a line; `kind:` is not `visible` or `invisible`, or `phase:` is not `plan`, `design`, `build` or `done`, or only one of the two is set; an approved approval of a task with `phase:` has a `Gate:` line but no `Answer:`; a cited waiver has no `Waives:` line; a visible task is in `design` without an approved `Gate: direction`, or in `build`/`done` without an approved `Gate: design` too; an invisible task is in `plan` or `design`; a task in `build`/`done` has no `- [DW<n>]` item; `summary.md` exists while the phase is not `done`, or the phase is `done` without it |
| stage-gate | a visible task has an `implementer` (or `builder`) node started, or a summary.md, without the approved gates, or while its phase is `plan` or `design`; a `waiver:` that is not an approved `Gate: waiver` approval of the task, or whose `Waives:` line names something other than `plan`, `design` or `all`; a `track:` value other than `code` or `product`; a `Gate:` line with anything but gate words; with UI paths configured, a file under them changed while the task is in `plan` or `design` and no other task is in `build`, unless the change is listed in the task's `ui-base.txt` or in some task's `ui-done.txt`; with UI paths configured, a task is `done` without `ui-done.txt` |
| design-record | a visible task in `design` or later has no `plan.md` with `success:`; in `build` or later has no `- [F<n>]` frame in `design.md`, or a frame the approved design approval does not name in `Frames:`; when finished has no `- [R<n>]` item for the measure, or a frame not checked in summary.md with existing evidence (each part is skipped for a waived phase) |
| design-integrated | a visible task in `build` or `done` whose `design.md` has no `Integrated: <YYYY-MM-DD> …` line (skipped when the design phase is waived) |

"Started" means any status other than `pending` or `blocked`. A task numbered at or below `legacy_through` in `check.conf` is an older record: without `phase:`, `track: product` reads as `kind: visible`, `brief.md` stands in for `plan.md`, a waiver without `Waives:` covers both phases, and `stage-gate` and `design-record` apply when it finishes, as they did before phases. A status may carry a date or a note after the word (`status: approved (2027-01-02)`); every rule reads the first word.

It reads the record, not the world. **Not enforced by the script, still on the orchestrator:**
- the check was red at least once before the fix
- the evidence file shows what the summary says it shows (the script only tests that the path exists)
- the reviewer had a separate context and never saw the lead's reasoning
- the tier was assigned honestly (a T2 decision logged as T1 passes)
- the final check ran in a fresh context after every node was frozen
- a mock-only pass or a quoted record was not counted as real-environment evidence
- no T3 action was run outside the graph
- single writer; a LESSONS entry for each failure; the early-start test on edges
- the task was given the right kind (a visible change logged as `kind: invisible` passes)
- the plan was reviewed against its evidence, and the reviewer approved the frames before the owner was asked
- the frames really were moved into the canonical pages and the work-area copy removed (the script only reads the `Integrated:` line)
- the parity evidence really shows the built screen matching the frame, and the frame was updated when the code had to differ
- the success measure was actually read on its date (the script only requires the `R` item to exist)
- the token drift check and the maps in `design/` are kept current
- UI changes made while another task is in build belong to that task (the script cannot tell whose they are)
- **an approval was the owner's.** `status: approved` and the `Answer:` line are text in a file an agent can write. The script checks that the record is complete, not who wrote it. Only the orchestrator changes a status, only after the owner's answer, quoted with its date
- **the UI-path guard is not a security boundary.** It catches an agent that starts coding early by accident. `ui-base.txt`, `ui-done.txt` and the rebase are written by agents, and the guard is off while any task is in build; a reviewer reads the rebase reasons
