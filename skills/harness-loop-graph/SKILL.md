---
name: harness-loop-graph
description: Use when installing or running an agent workflow in a new or existing repo where subagents decide and verify on their own, only irreversible actions go to a human, and every decision and attempt is logged with evidence.
license: MIT
---

# Harness · Loop · Graph

Three ideas.
- **Harness** defines what an agent can do: environment, tools, memory, walls, traces.
- **Loop** judges done by evidence, not by confidence.
- **Graph** splits work into nodes that agents with separate contexts run in parallel.

Two operating goals.
1. **Minimal human involvement.** Agents make every decision that can be undone. A human is involved only in decisions that cannot.
2. **Everything on record.** Decisions, attempts, failures and evidence (logs, screenshots) live in files. If it is only in the chat, it does not exist.

Two modes. **A. Bootstrap** installs the harness in a project. **B. Run a task** handles one task on an installed harness. No `.agent/` directory: start at A. Otherwise go straight to B.

One track on top of B. A change that users will see (a screen, a flow, wording, a feature) runs on the **product track** (section P): brief, mockup, design file, then code, then a measurement. The design system is the harness of that track: tokens and components do for a screen what tests and lint do for a function.

Run project commands and write records in the target repository. Treat the installed skill directory as read-only. Paths such as `templates/…`, `scripts/…` and `references/…` are relative to the directory that contains this file.

---

## 0. Decision policy (applies everywhere)

### Undo tiers
Every decision and action gets one tier. The gate is **the cost of undoing**, not the model's confidence.

| Tier | Examples | Who decides |
|---|---|---|
| **T1 one-click undo** | docs, tests, functions and refactors inside one module, new files, commits on a local branch | The agent. Apply as soon as the checks are green |
| **T2 needs cleanup** | shared helpers, auth/permission logic, schema definition code, public API signatures, adding or major-upgrading a dependency, config and CI changes, choice of architecture pattern | Agents among themselves. Green + trace + **independent reviewer approve** |
| **T3 cannot undo** | running a migration on a production or shared DB, deleting data, production deploy, merge or push to main, outbound messages (email, Slack, issue comments), payments and anything that costs money, secret and permission changes, force push, license and legal calls | **A human only** |

Copy this table into the `Gate policy` section of the project's `AGENTS.md`. If the user edits that section, their version wins.

### How an agent decides (T1, T2)
1. Write down 2–3 options. Only one option means there is nothing to decide: proceed.
2. Compare briefly on: correctness, consistency with existing code, simplicity, reversibility, cost and performance.
3. Choose, and record it in `DECISIONS.md`. For T2, get a reviewer subagent's approval in a separate context first, then record it.
4. When a requirement can be read two ways, take the most reasonable reading, **record it as an assumption**, and proceed. Raise it to T3 only if the wrong reading would cost more than a day of rework or visibly change behavior for users.

### Running the human gate (T3)
- Write the request in `APPROVALS.md`: options, recommendation, impact, how to undo, and the related real-environment items from the contract's `unverified` list. Then **stop only the nodes that depend on it.** Independent nodes keep going.
- Do not ask one at a time. **Batch** the requests and attach a recommendation to each, so the user can answer "all as recommended".
- If nobody is there (unattended run), prepare everything up to the T3 action and stop. Never run a T3 action on the human's behalf.

### The eye gate (product work)
Undo tiers price the cost of undoing. A change to what users see has a second cost that no test prices: whether it is the right thing, and whether it looks right. A wrong screen is cheap to revert and expensive to ship.
- Two decisions go to a human whatever their tier: the **direction** (which mockup, or none) and the **design** (the finished design file, before code). Both are `APPROVALS.md` entries with a `Gate:` line.
- Everything else on the track stays with agents: gathering evidence for the brief, drawing options, building the design file from the library, checking code against the design.
- Ask with pictures, never with prose alone. Each request carries the images, a recommendation, and what each option costs.
- A human may take one task off the track (a copy fix, a one-component change) with a `Gate: waiver` approval. An agent may not.

### When stuck
The same result (`SAW:`) twice means the loop has stopped learning.
1. Ask a **diagnostician** subagent in a fresh context to restate the problem. Once.
2. Same result again: set the node to `blocked`, file an `APPROVALS.md` entry with `status: blocked`, attach everything tried and every dead end, and hand it to a human.

---

## A. Bootstrap: install the harness

### A1. Scout (existing project)
Use a read-only subagent to find:
- stack, package manager, monorepo or not
- commands for test, lint, typecheck, build, dev server (from package scripts, Makefile, CI config)
- existing agent docs (`AGENTS.md`, `CLAUDE.md`, `.cursorrules`, `.claude/`)
- danger zones: migrations, infra, payments, auth, secret files, deploy scripts
- directory layout and main entry points

New project: instead of scouting, write a **project contract** first (B1 format). If the user did not pick a stack, the agent picks one and records the decision (T2: early, so still cheap to undo). Then set up **the test runner, lint and a minimal CI before any code**. Without them the loop has no evidence.

### A2. Baseline
Run test, lint and build once. Save the results in `.agent/BASELINE.md` (`templates/BASELINE.md`) and the raw logs in `.agent/evidence/baseline/`. The point: failures that were already there are not blamed on new work.

### A3. Create the directory
```
AGENTS.md                  # root map, ≤ 80 lines. A map, not a manual
.agent/
  README.md                # how to use this directory        ← templates/agent-README.md
  BASELINE.md              # state at install                 ← templates/BASELINE.md
  PROGRESS.md              # state of the task in flight      ← templates/PROGRESS.md
  DECISIONS.md             # decision log, append-only        ← templates/DECISIONS.md
  APPROVALS.md             # human gate queue                 ← templates/APPROVALS.md
  LESSONS.md               # failure → lesson → layer         ← templates/LESSONS.md
  tasks/<T-###>/           # contract.md graph.md runs.md summary.md  ← templates/task/
                           # product track adds brief.md design.md
  evidence/<T-###>/        # test logs, screenshots, API responses, diffs
  traces/YYYY-MM-DD.jsonl  # tool-call trace written by the hook
  bin/check.sh             # ← scripts/check.sh   (chmod +x)
  bin/trace.sh             # Claude Code only ← scripts/trace.sh (chmod +x)
```
Add only `.agent/traces/` and `.agent/dashboard.html` to `.gitignore`: traces can contain secrets, and the dashboard is a generated copy of the record with local paths. Commit everything else so the record lives in git history. Large binary evidence (video) is ignored too; put its path and hash in `summary.md`.

### A4. AGENTS.md (the map)
Start from `templates/AGENTS.md`: sections Map, Commands, Never, Gate policy, Rules (write it twice). Merge missing sections into an existing `AGENTS.md` without overwriting project instructions. Only on Claude Code, add this line once to `CLAUDE.md`: "Read AGENTS.md first."

### A5. Walls and traces

**Codex:** Keep the active sandbox, approval policy and project instructions. Leave `.claude/`, `CLAUDE.md` and Codex configuration untouched. Put project restrictions in the Never section of `AGENTS.md`. These are instructions, so omit any claim that permission rules enforce them. This plugin installs no hook. Record tools and commands without secrets on the `tools:` line of every attempt in `runs.md`, including on subsequent tasks. Report this logging mode at installation.

**Claude Code:** Merge `templates/settings.json` into `.claude/settings.json`. Keep every existing value.
- `permissions.deny` and `permissions.ask` are the walls. `hooks.PostToolUse` runs `.agent/bin/trace.sh`, which appends one JSON line per tool call (uses `jq`, falls back to raw).
- The lists in the template are examples. Rewrite them for the danger zones found in A1, using the project's real commands.
- **Verify the rule syntax against the current Claude Code permissions docs before relying on it.** Prefer prefix rules such as `Bash(git push:*)`. Avoid a wildcard in the middle of a pattern unless you have verified how it matches. Rules that try to constrain arguments are easy to slip past; they are a wall against accidents, not a security boundary.
- Rules are evaluated deny, then ask, then allow. A deny cannot be narrowed by an allow.

**Other agents:** no hooks or permission rules? The orchestrator writes the tools and commands used into each `runs.md` block (`tools:` line), and the Never list in `AGENTS.md` is the only wall. Say so in the install report.

### A6. Role subagents (optional)
On Codex, use the role prompts from `references/roles.md` when delegation is permitted. If unavailable, scout and run independent nodes sequentially. Never self-approve T2 work. Leave affected nodes pending until a separate reviewer has assessed the contract, diff and evidence.

If the runtime supports role files (Claude Code: `.claude/agents/`), create implementer, verifier, reviewer and diagnostician (and, for the product track, designer and design reviewer) from `references/roles.md`. If not, paste the role prompt into a general-purpose subagent.

If role files accept a model setting (Claude Code: `model:` in the frontmatter), set the tier from B3 "Provider and model selection": implementer, reviewer and diagnostician on the top model, scout on a mid model, verifier on the cheapest.

### A7. Design harness (projects with a UI)
Skip this for a library or a service. For a product with screens, install the design side of the harness before the first product task.
- **Inventory** (read-only scout): the tokens in code (color, type, spacing, radius, motion, elevation), the shared components and their states, every screen with its route and source file, and the values in screens that bypass tokens.
- **One library, written twice.** Tokens and components exist in code and in the design file (Figma or whatever the team uses) under the same names. Pick one side as the source for each kind and record it as a decision. A check compares the two and fails on drift: that is the second copy of the rule.
- **Maps in the repo**, because the design tool is not the record: `design/TOKENS.md` (or a generated `tokens.json`), `design/COMPONENTS.md` (component ↔ code symbol ↔ library node), `design/SCREENS.md` (screen ↔ route ↔ source file ↔ frame link ↔ states drawn). Agents read these before they open the design file.
- **Baseline the debt.** Screens that break the system go in a list that may only shrink. New work never adds to it.
- If there is no design file yet, building the library and drawing the existing screens into it is the first product task. Draw what ships today, not what it should be: the file must be true before it can lead.

### A8. Record and report
- Record the install in `DECISIONS.md` under `T-000` (template entry `D-0001`): gate policy, deny list, how the commands were inferred. It changes config, so it is T2: have a reviewer look at the gate policy and deny list before recording.
- Report briefly: what was installed, how many baseline failures, what the default gate policy is. Do not wait for confirmation of the gate policy. Proceed on the default and tell the user it can be edited in `AGENTS.md` at any time.

---

## B. Run a task

File formats are fixed: `references/formats.md`. The dashboard (`dashboard/build.py`) reads the same files. `check.sh` reads these files with grep and awk, so keep keys and markers exactly as shown there.

### B1. Contract (`tasks/T-###/contract.md`)
```
goal: one sentence
inputs: the issue or request verbatim, related files, logs
output: a reviewable artifact (PR, document, script)
constraints: what is forbidden; fence = paths that may be edited
assumptions: where the reading split and which reading was taken (D-####)
done_when:
- [DW1] deterministic check: test name, `command` exits 0, screenshot condition
undo_tier: highest tier in the task
track: code | product (section P; default code)
unverified:
- [R1] what only the real environment can show · how: the check to run there · status: open
```
The test: if `done_when` cannot be written as deterministic checks, the task is not understood yet. Scout more, or fix a reading as an assumption and write it again.

A check this environment cannot run (a real device, a production account or production data) moves to `unverified`. Keep a deterministic stand-in for it in `done_when` (a local double, a staging copy) and record why it moved as a D-####. An `unverified` item closes only when it is `verified` (with evidence) or the user accepts the risk (`accepted A-####`, an approved approval).

### B2. Design the graph (`graph.md`)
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

### B3. Roles and context separation
The **orchestrator** (main session) owns the contract, the graph, the state and every log file. **Only the orchestrator writes log files** (single writer). Subagents return structured results and nothing else.

| Role | Does | Receives | Returns |
|---|---|---|---|
| scout | read-only exploration | a question | facts + file paths |
| implementer | the node's work | contract excerpt, node spec, fence, dead ends, last feedback | diff summary, decisions made (options, reason), self-assessed risks |
| verifier | runs deterministic checks, fixes nothing | done_when, commands | pass/fail + log path + EXPECTED/SAW/WHERE |
| reviewer | independent review, second opinion on T2, verdict on document and research nodes | contract, diff, evidence. **Never the implementer's reasoning** | approve / changes (exact location, reason) |
| diagnostician | restates the problem when stuck | contract, all of runs.md, evidence | new hypothesis, a different framing, or "needs a human" |
| designer (product track) | draws mockups and design-file frames from the library | brief, library maps, chosen direction | frame list, library additions, open questions |
| design reviewer (product track) | checks frames against brief and library, and built screens against frames | brief, frames, exports, screenshots. **Never the designer's reasoning** | approve / changes (frame, what, why) |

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
| reviewer (independent review, T2 second opinion) | its reasoning does not overlap with the implementer's | fresh-context default provider, top model |
| diagnostician (same `SAW:` twice) | the same failure is not re-read by the same eyes | default provider, top model |
| several independent evaluations of one plan or design | mix in some so the verdicts do not lean one way | default only |
| a job the default model handles poorly (a language, a tool) | a better model exists for it | default, and record the limit |

Every other role stays on the default provider and only picks a tier: implementer on the top model, scout on a mid model, verifier on the cheapest. Leave another provider's model unset unless there is a reason to pin it.

- Other-provider workers used for review, diagnosis or evaluation are **read-only** (they edit nothing), so they may run alongside the feature's implementer session. Reuse the same one for the same feature.
- Results come back in the same format as any role (`references/roles.md`). Record which provider and model gave each verdict in `runs.md` and in the `Decided by:` line of `DECISIONS.md`.
- Sessions on another provider may not show up in the runtime's own session list; track them through the orchestrator's status and `SESSIONS.md`.

### B4. Node loop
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

### B5. Evidence
Every claim has an evidence file. "It should pass" is not evidence.
- **Backend / library:** raw test output, typecheck and lint results, output of a repro script, API request and response (curl or httpie output).
- **UI:** **screenshots** before and after. Use a Playwright script or any available browser tool: `evidence/<T>/<node>-before.png`, `-after.png`. For an interaction flow, one screenshot per step or a GIF.
- **Performance:** the measuring command, the environment, numbers before and after.
- **Document / research nodes:** the reviewer's verdict against a checklist.
- Passing against a mock or a local stand-in is not passing in the real environment. Put whatever only the real environment has (permissions, config, data volume, network) in the contract's `unverified` list.
- Quoting another session's record without its raw output is not evidence. Run it again.
- Commit per node, with trailers `Task: T-###`, `Node: N#`, `Decision: D-####`. The git history itself becomes the audit log.

### B6. Final check and wrap up
1. **Final check.** In a graph task, once every node is frozen, a verifier in a fresh context runs the whole `done_when` once and saves it as `evidence/T-###/final.log`. Green nodes one by one do not prove the combined result. Gather the failures into one fix node: it gets the related frozen outputs as its fence (only this node may unfreeze them), runs the B4 loop, and checks the whole `done_when` on every attempt. In a single loop the last verifier run is the final check.
2. Write `tasks/T-###/summary.md` from `templates/task/summary.md`. One line per done_when ID: `- [x] DW1 — evidence: evidence/T-###/n2-a2.log`. Leave an item `[ ]` if it did not pass; do not round up. Name every `unverified` item with its state: verified (evidence), accepted (A-####) or still open.
3. Run the checker and keep its output as evidence:
   ```sh
   .agent/bin/check.sh T-### > .agent/evidence/T-###/check.log 2>&1; echo "exit=$?" >> .agent/evidence/T-###/check.log
   ```
4. **Exit 0 is required before the final report.** On exit 1, fix the work or the record, never the checker, and run it again. A task that cannot reach exit 0 is reported as not done, with the `FAIL` lines.
5. Report to the user, short: the result, the items that need approval (batched, each with a recommendation), the path to `summary.md`. Do not replay the steps. While `unverified` items are open, report "done (N unverified in the real environment)", not "done", and list each item with how to check it.
6. **Ask before building a dashboard.** People want different things, so do not build one unasked. End the report with "Build a dashboard? one HTML file / live local server / no". Then run `python3 <this skill>/dashboard/build.py --root <project>` (writes `.agent/dashboard.html`) or `--serve <port>`. If the user already answered once, follow that answer.

---

## P. Product track: a change users will see

Set `track: product` in the contract when the task changes a screen, a flow, wording or a user-visible behavior. Bug fixes that restore the designed behavior, refactors and internal work stay on `track: code` (the default) and go straight to B.

The order is fixed: **brief → mockup → design file → code → measure.** Each stage has an output, evidence and a gate. Later stages do not start early: code written before the design is approved is a sunk cost that argues for itself.

| Stage | Output | Evidence | Gate |
|---|---|---|---|
| S1 brief | `tasks/T-###/brief.md`: problem, who has it, evidence, success measure, non-goals | the queries, quotes and screenshots behind every claim | reviewer (agent): does the evidence support the problem? |
| S2 mockup | 2–3 directions drawn with the real components, one recommended, plus "do nothing" | images in `evidence/T-###/` | **human · `Gate: direction`** |
| S3 design file | frames for the chosen direction in the design file, built only from library tokens and components, every state drawn; `tasks/T-###/design.md` lists them | one export per frame; the design reviewer's verdict | design reviewer (agent), then **human · `Gate: design`** |
| S4 code | the B loop, with the design as the spec | per frame: the built screen next to the frame, same size, same data | tiers as usual |
| S5 measure | the brief's success measure, read after release | the query and its result | closes an `unverified` item |

### P1. Brief (`brief.md`)
```
problem: what is wrong, in one sentence, from the user's side
who: which users, and how many (with the source)
evidence:
- [E1] metric, feedback quote or observation · source: query, file or link
success: the number or behavior that will show it worked, and when it will be read
non_goals: what this task will not change
adds: the screens, choices, settings and words this change adds ("none" is the best answer)
options: the directions considered, including doing nothing
```
- The test, as in B1: if `success:` cannot be written as something observable, the problem is not understood yet.
- Every claim has a source. "Users find it confusing" without a quote, a count or a recording is an opinion: label it as one.
- Count what the change adds: screens, choices, settings, words. Each one is a cost the evidence must pay for. Prefer a change inside an existing screen to a new one.
- A reviewer in a separate context checks the brief against its evidence before any drawing starts.

### P2. Mockup (direction)
- Draw options that differ in idea, not in color. Include the cheapest one.
- Use the library's real components and tokens, so an option that looks good is also buildable. A rough sketch is fine for a first conversation; it is not evidence for the gate.
- File one approval: `Gate: direction`, the images, a recommendation, and for each option what it adds and what it removes. Independent work continues meanwhile.
- `rejected` is an outcome, not a failure. Record why in `DECISIONS.md` and close the task or go back to the brief.

### P3. Design file (design)
The design file is the spec. What is not in it does not get built.
- **Library first.** A new token or component is added to the library (and its map in the repo) before a screen uses it. A one-off value in a screen is a defect.
- **Every state is drawn**: default, empty, loading, error, disabled, long text, smallest and largest supported device, light and dark where both exist, and each step of an interaction, with the transition named (duration and curve tokens).
- **Words are final.** Copy in the frames is the copy that ships.
- `design.md` lists one line per frame: `- [F1] <screen · state> · frame: <link or node id> · states: <what it shows>`.
- A **design reviewer** in a separate context checks the frames against the brief, the library and the checklist in `references/roles.md`. It never sees the designer's reasoning.
- Then one approval: `Gate: design`, a `Frames: F1, F2` line naming what is being approved, the frame exports and the reviewer's verdict.

### P4. Code against the design
- The contract's `done_when` names the frames: a parity check per frame (`F1` built screen matches the frame at the same size and data), and the project's token and component lint.
- Build from shared components. If the screen needs something the library lacks, stop and go back to P3: add it there first.
- Parity evidence is the pair side by side: `evidence/T-###/f1-design.png`, `f1-built.png`. Differences are either fixed or written down and sent back through the design gate. The design file and the code never disagree silently: when the code must differ, the file is updated in the same task.
- The task also updates the maps (`design/SCREENS.md`, `design/COMPONENTS.md`): put that in `done_when`.
- `summary.md` carries one line per frame: `- [x] F1 — evidence: evidence/T-###/f1-parity.png`.

### P5. Measure
- The brief's `success:` becomes an `unverified` item (`how:` the query, and the date to read it). The task can close as "done (1 unverified)"; the item closes when the number is read.
- A change that missed its measure is a lesson for the product layer (section C), and a candidate to remove. Removing is also a product task.

### What the checker enforces on this track
For a contract with `track: product`: no `implementer` node may start, and the task may not finish, until approvals of this task with `Gate: direction` and `Gate: design` are `approved` (`stage-gate`). At the end, `brief.md` has a `success:` line, the contract has an `- [R<n>]` item for reading it, and every `- [F<n>]` frame in `design.md` is named on the `Frames:` line of the approved design approval and checked in `summary.md` with evidence that exists (`design-record`). A frame added or redrawn after approval needs a new approval that names it. "Started" means any status other than `pending` or `blocked`. A `track:` value other than `code` or `product`, or a `Gate:` line with anything but gate words, fails.

A human takes a task off the track with `stage_waiver: A-####` in the contract, citing an approved approval of the same task that carries `Gate: waiver`. This is the light lane: a copy fix or a one-component change needs one approval with the built screenshot, not the five stages.

---

## C. Learn: every failure upgrades the system
Do not stop at fixing the output. Record the **kind** of failure against the layer that owns it, and fix that layer.

| Failure | The lesson takes the form of | Layer |
|---|---|---|
| Could not see needed information (logs, production state) | a read-only tool or command | harness |
| Repeated a previous dead end | Never list, or dead ends in PROGRESS | harness |
| Edited a file it should not touch | settings deny rule, or fence | harness |
| "Fixed" without a reproducing test | required CI check | loop |
| Same error over and over | exit condition, stronger feedback format | loop |
| Parallel nodes overlapped | scope-splitting rule | graph |
| Trivial and risky changes got the same review | re-tier the undo tiers | graph |
| A screen was built from raw values or one-off parts | token or component lint, library entry | harness (design) |
| The built screen drifted from the design | parity check in `done_when` | loop |
| A feature shipped and was not used | brief needs evidence and a success measure | product |
| The human rejected a finished screen | the gate moved earlier: mockup before design, design before code | product |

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
| stage-gate | a `track: product` task has an `implementer` node started, or a summary.md, without `approved` approvals of that task for `Gate: direction` and `Gate: design`; a `stage_waiver:` that is not an approved `Gate: waiver` approval of the task; a `track:` value other than `code` or `product`; a `Gate:` line with anything but gate words |
| design-record | a finished `track: product` task has no `brief.md` with `success:`, no `- [R<n>]` item for the measure, no `- [F<n>]` frame in `design.md`, a frame the approved design approval does not name in `Frames:`, or a frame not checked in summary.md with existing evidence (all skipped under an approved waiver) |

It reads the record, not the world. **Not enforced by the script, still on the orchestrator:**
- the check was red at least once before the fix
- the evidence file shows what the summary says it shows (the script only tests that the path exists)
- the reviewer had a separate context and never saw the implementer's reasoning
- the tier was assigned honestly (a T2 decision logged as T1 passes)
- the final check ran in a fresh context after every node was frozen
- a mock-only pass or a quoted record was not counted as real-environment evidence
- no T3 action was run outside the graph
- single writer; a LESSONS entry for each failure; the early-start test on edges
- the task was put on the right track (a visible change logged as `track: code` passes)
- the parity evidence really shows the built screen matching the frame
- the design file was updated when the code had to differ
- the brief was reviewed against its evidence, and the design reviewer approved before the human was asked
- the success measure was actually read on its date (the script only requires the `R` item to exist)
- the token drift check and the maps in `design/` are kept current

---

## Checklist (before closing a task)
- [ ] done_when was written before any work, and each check was red at least once *(judgment)*
- [ ] every done_when item has an evidence file, and no mock-only pass or quoted record counts as a real-environment pass *(check.sh: evidence; the rest: judgment)*
- [ ] (graph task) the final check ran once in a fresh context after every node was frozen *(judgment)*
- [ ] every `unverified` item is named in summary.md as verified, accepted or open *(check.sh: unverified)*
- [ ] every T2 decision records reviewer approval *(check.sh: t2-review)*
- [ ] no T3 action was run without approval; only approved ones ran *(check.sh: t3-gate, pending-gate; actions outside the graph: judgment)*
- [ ] no loop kept running after the same result twice *(check.sh: loop-budget catches the third)*
- [ ] only the orchestrator wrote log files *(judgment)*
- [ ] every failure has a LESSONS entry with layer and fix *(judgment)*
- [ ] (product track) direction and design were approved by a human before code, every frame has parity evidence, and the success measure is an `unverified` item *(check.sh: stage-gate, design-record; the measure: judgment)*
- [ ] `.agent/bin/check.sh T-###` exited 0 and its output is in `evidence/T-###/check.log`
- [ ] summary.md exists, and the user report batches the pending approvals with recommendations and the open `unverified` items with how to check them
