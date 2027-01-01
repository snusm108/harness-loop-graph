# Harness · Loop · Graph

A Codex and Claude Code plugin for multi-step agent work.
Product work moves through three phases: plan, design, build.
Subagents decide and verify on their own.
Only the owner's two choices and what cannot be undone reach a human.
Every decision leaves a file behind.

English | [한국어](./README.ko.md)

![Three phases. The owner's proposal enters Phase 1 Plan, which produces plan.md and mockups and ends at the direction gate. Phase 2 Design proposes frames in the design file, ends at the design gate and integrates the confirmed frames. Phase 3 Build runs contract, graph, loop, evidence, review and check.sh. Invisible changes enter Phase 3 directly. Measurement and lessons loop back to the next proposal.](./assets/phases.svg)

## Three Phases

Every task is in exactly one phase, and its contract says which (`phase: plan | design | build | done`). A fresh agent resumes from that line.

| Phase | Entry | What agents do | Output | Exit gate |
|---|---|---|---|---|
| **1 · Plan** | the owner's proposal, recorded verbatim | evidence and the problem, a success measure, the smallest addition, 2–3 mockups with a recommendation | `plan.md` | **the owner** picks a direction (`Gate: direction`) |
| **2 · Design** | an approved direction | build the proposal in the design file's work area from library parts only, every state drawn; self-review and independent review | `design.md` listing frames `[F1]…` | **the owner** confirms the frames (`Gate: design`), then agents **integrate** them into the design file's canonical pages (`Integrated:`) |
| **3 · Build** | an integrated design, or a change nobody will see | contract with `done_when` → graph → node loop → evidence → independent review → final check | `summary.md` with evidence | `check.sh` exits 0; irreversible steps (T3) go to the owner |

- **Routing.** Each task states its kind. `kind: visible` (a screen, a flow, wording, visible behavior) starts at Phase 1. `kind: invisible` (a fix that restores the designed behavior, a refactor, a test, infrastructure) enters Phase 3 directly. `new-task.sh --visible|--invisible` creates the right files.
- **The owner's two gates.** Undo tiers price the cost of undoing. A wrong screen is cheap to revert and expensive to ship, so direction and design go to the owner whatever their tier, with pictures and a recommendation. Everything else in Phases 1 and 2 stays with agents.
- **Integrate before code.** A confirmed design is moved into the design file's canonical screens, flows and the maps in the repo, and the work-area copy is removed. The build then has one spec.
- **The design system is the harness.** Tokens and components do for a screen what tests and lint do for a function. They exist in code and in the design file under the same names, and a check fails when the two drift.
- **Count what you add.** Every new screen, choice, setting and sentence is a cost the plan's evidence has to pay for.
- **No phase starts early.** `check.sh` refuses a phase whose gate is not met (`phase-order`), code before the design is approved (`stage-gate`, including changed files under the configured UI paths), a build without an integrated design (`design-integrated`) and a finished task whose frames lack parity evidence (`design-record`).
- **Only the owner skips a phase.** A copy fix does not need three phases. The owner waives a phase for one task with a `Gate: waiver` approval that names the phase (`Waives:`) and keeps the owner's words (`Answer:`); an agent cannot, however small the change looks.
- **Measure, then learn.** The plan's success measure is read after release. A missed measure, like every failure, becomes a lesson and the next proposal.

Details: `skills/harness-loop-graph/SKILL.md` (Phase 1, Phase 2, Phase 3) and bootstrap step A7.

## The Problems

Give an agent a multi-step task, and the same failures show up:

- **It declares done without proof.** "This should pass now" arrives instead of a test log.
- **It asks about everything, or about nothing.** Either you approve a variable rename, or you find out about the production migration afterwards.
- **State lives only in chat.** The session ends and the decisions, attempts and dead ends go with it.
- **It repeats dead ends.** The third attempt is the first attempt again, with more confidence.
- **Parallel agents collide.** Two workers edit the same file and one silently overwrites the other.
- **The same mistake happens twice.** The output got fixed. Whatever let the mistake through did not.
- **It grades its own work.** The agent that wrote the change is the one that says the change is fine.

## The Solution

The skill has three parts. The **harness** sets what the agent can touch. The **loop** closes only on evidence. The **graph** splits the work across agents with separate contexts. Five principles hold them together.

| Principle | Addresses |
|-----------|-----------|
| **Gate by Undo Cost** | Asking about everything or nothing |
| **Evidence, Not Confidence** | Done without proof, self-grading |
| **If It's Not in a File, It Didn't Happen** | State lost with the chat, repeated dead ends |
| **Split by Failure, Run in Parallel** | Colliding agents, loops that stopped learning |
| **Fix the System, Not Just the Output** | The same mistake twice |

## The Five Principles in Detail

### 1. Gate by Undo Cost

**Who decides depends on what it costs to take the decision back, not on how sure the model feels.**

| Tier | Examples | Who decides |
|------|----------|-------------|
| **T1** one-click undo | docs, tests, module-internal refactors, local commits | The agent, once checks are green |
| **T2** needs cleanup | shared helpers, auth logic, public API signatures, new dependencies, CI config | Agents: green checks plus an independent reviewer's approval |
| **T3** cannot be undone | production migrations, data deletion, deploys, pushes to main, outbound messages, spend, secrets | A human, only |

- T3 requests go to `.agent/APPROVALS.md`. Each lists the options, a recommendation, the impact and the undo path.
- Requests arrive in one batch. "All as recommended" is a complete reply.
- Only nodes that depend on a pending decision pause. Independent nodes keep running.
- With nobody at the keyboard, the agent stops just before the T3 step.

**The test:** Did a human get asked something that `git revert` could have answered?

### 2. Evidence, Not Confidence

**A claim without an evidence file is not a claim.**

- `done_when` is written before any work starts.
- Each item is a deterministic check: a test name, a command that exits 0, a screenshot condition.
- Every check must fail once first. A check that was already green proves nothing.
- Each attempt records EXPECTED and SAW, plus a path to the raw log.
- The reviewer gets the contract, the diff and the evidence. It never sees the implementer's reasoning.

**The test:** Could someone who never saw the chat confirm the task is done from the files alone?

### 3. If It's Not in a File, It Didn't Happen

**Chat is not storage.**

- `.agent/DECISIONS.md` records each choice, the options, the reason and the undo path.
- `.agent/APPROVALS.md` is the human gate queue.
- `.agent/tasks/<T-###>/runs.md` logs every attempt, including the failed ones.
- `.agent/LESSONS.md` records each failure and the fix it led to.
- Only the orchestrator writes these files. Subagents return structured results to it.
- Each node gets its own commit with `Task:`, `Node:` and `Decision:` trailers.
- Git history then doubles as the audit log.

**The test:** Start a fresh session. Can it continue the task without asking what happened?

### 4. Split by Failure, Run in Parallel

**Start with one loop. Add a node only where the failure cause is different.**

- If a single loop loses nothing, skip the graph. Record that choice too.
- Work with one right answer (merge, sort, dedupe, aggregate) is a code node, not a model node.
- Ask of every edge: "What breaks if B starts before A?" If nothing breaks, delete the edge and run both at once.
- Parallel implementers get disjoint fences. Where possible, each also gets its own git worktree.
- The same SAW twice means the loop has stopped learning. A diagnostician with fresh context then reframes the problem once.
- If the result is still the same, the node becomes `blocked`. It goes to a human with every dead end attached.

**The test:** For each node, can you name a failure that no other node shares?

### 5. Fix the System, Not Just the Output

**Every failure upgrades the layer that let it through.**

| Failure | Becomes | Layer |
|---------|---------|-------|
| Could not see needed information | a read-only tool or command | harness |
| Edited a file it should not touch | a deny rule or a fence | harness |
| "Fixed" with no reproducing test | a required CI check | loop |
| Same error repeated | a stop condition, a better feedback format | loop |
| Parallel nodes overlapped | a scope-splitting rule | graph |
| Trivial and risky changes reviewed alike | an undo tier reclassified | graph |

- Write every rule twice. Once as prose in `AGENTS.md`, with its reason. Once as an enforcing check: lint, CI, a hook or a permission.
- A rule that exists in only one form is unfinished.
- "Tell the agent to be more careful" is not a lesson. It is allowed only when no structural fix exists, and the reason must be written down.

**The test:** If this failure recurs tomorrow, what stops it other than the model's memory?

See [EXAMPLES.md](./EXAMPLES.md) for each principle in a concrete scenario.

## Inside Phase 3

The five principles below are the build pipeline. They are unchanged by the phases: a contract, a graph of nodes, a verify loop in each node, and a gate by undo cost.

![Phase 3 in detail: a request becomes a contract, then a graph of nodes, each running a verify loop; check.sh gates completion; irreversible T3 steps go to a batched approval queue; everything is recorded in .agent/](./assets/overview.svg)

## The Skill Checks Itself

Principle 5 applies to this skill too. Its rules live as prose in `skills/harness-loop-graph/SKILL.md` and as code in `skills/harness-loop-graph/scripts/check.sh`.

`check.sh` is a dependency-free bash script. It refuses to call a task done when the record says otherwise.

| Rule | Fails when |
|------|------------|
| `evidence` | a `done_when` ID is missing from `summary.md`, unchecked, names no `evidence:` path, or the path does not exist |
| `t2-review` | a T2 decision has no `Decided by:` line containing `reviewer` and `approve` |
| `t3-gate` | a T3 node is `frozen` with no `approved` approval listing it |
| `pending-gate` | a node is `frozen` while a `pending` or `blocked` approval still lists it |
| `loop-budget` | a node that is not `blocked` has more than 3 attempts, or the same `SAW:` 3 or more times |
| `unverified` | a contract `- [R<n>]` item (a check only the real environment can run) is not named in `summary.md`, or is `accepted` under an approval that is not `approved` |
| `phase-order` | a task has no contract, or `kind:` or `phase:` is missing or malformed (records up to `legacy_through` in `.agent/check.conf` excepted); an approved `Gate:` approval has no `Answer:`; a waiver has no `Waives:`; a visible task is in `design` without an approved `Gate: direction`, or in `build` without an approved `Gate: design`; an invisible task is in `plan` or `design`; a task in `build` has no `done_when`; `summary.md` and `phase: done` disagree |
| `stage-gate` | code started (an `implementer` node, a `summary.md`, or a changed file under the configured UI paths) while a visible task is in `plan` or `design` or lacks its approved gates; a waiver the owner did not approve; an unknown `track:` value or a malformed `Gate:` line; with UI paths configured, a finished task without `ui-done.txt` |
| `design-record` | a visible task past plan has no `plan.md` with `success:`; in build, a frame in `design.md` is not named by the approved design approval; when finished, no `unverified` item for the measure, or a frame not checked in `summary.md` with existing evidence (skipped for a waived phase) |
| `design-integrated` | a visible task is in `build` or `done` and `design.md` has no `Integrated: <date> …` line |

Records written before phases (`track: product`, `brief.md`, no `phase:`) keep passing under the rules they were written for once `legacy_through: T-###` in `.agent/check.conf` names the last of them. Every later task needs `kind:` and `phase:`.

The UI-path check is a guard against accidents, not a security boundary: a change that was already there when the task opened (`ui-base.txt`), that a finished task left (`ui-done.txt`), or that was rebased with a written reason (`check.sh --rebase-ui T-### --reason "…"`) is not held against a waiting task. Likewise `status: approved` is a record the checker cannot authenticate; an agent never writes an approval the owner did not give.

Here is a T3 node marked done while its approval is still pending:

```
$ .agent/bin/check.sh T-001
FAIL [t3-gate] T-001: N3 is a frozen T3 node with no approved approval listing it
FAIL [pending-gate] T-001: N3 is frozen but an approval for it is still pending/blocked
check.sh: 2 violation(s)
```

- A clean record prints `check.sh: ok (1 task(s))` and exits 0.
- Violations exit 1. Usage errors exit 2.
- The file formats it reads are in `skills/harness-loop-graph/references/formats.md`.
- `bash tests/run.sh` exercises every rule.

`check.sh` checks the record, not reality. It can tell that an evidence file exists. It cannot tell whether that file is truthful. It cannot tell whether the reviewer actually read the diff. The independent reviewer covers that gap.

## Install

**Requirements**

- bash 3.2+ with awk, grep and sed.
- Codex or Claude Code. The Claude Code trace hook can use `jq`.
- The harness adds a tracked `.agent/` directory to your repo. Traces and the generated dashboard are git-ignored.

### Codex plugin

With a CLI that supports `codex plugin add`, run these commands once from this checkout. Choose a new directory and keep it as your local marketplace. The packaging script copies the shared skill, manifests and license, leaving out the checkout’s Git history and work records.

```bash
bash scripts/package-codex.sh "$HOME/harness-loop-graph-marketplace"
codex plugin marketplace add "$HOME/harness-loop-graph-marketplace"
codex plugin add harness-loop-graph@harness-loop-graph
codex plugin list --marketplace harness-loop-graph
```

Open a new Codex session in the **target project**. Select the skill from the `$` menu or send these prompts separately.

```text
$harness-loop-graph:harness-loop-graph Set up this repository. Use subagents for scouting and independent review.
$harness-loop-graph:harness-loop-graph Fix issue #142 and verify the result.
```

Installation alone leaves projects untouched. Bootstrap merges project instructions into `AGENTS.md` and creates `.agent/`. Codex keeps its sandbox and approval settings. The skill logs commands in each attempt’s `runs.md` entry. T2 work still requires independent review.

If the default branch contains this version, you can also register the [repository marketplace](https://developers.openai.com/plugins/build/plugins) with `codex plugin marketplace add DalecB/harness-loop-graph` and run the same plugin add command.

### Claude Code plugin

From within Claude Code, add the marketplace:
```
/plugin marketplace add DalecB/harness-loop-graph
```

Then install the plugin:
```
/plugin install harness-loop-graph@harness-loop-graph
```

**Updates.** Plugin updates follow the `version` in `.claude-plugin/plugin.json`. Run `/plugin marketplace update harness-loop-graph`, or turn on auto-update for this marketplace in `/plugin` → Marketplaces.

### Manual Claude Code installation

Copy `skills/harness-loop-graph` into `~/.claude/skills/` for all projects, or into `.claude/skills/` for one project:
```bash
git clone https://github.com/DalecB/harness-loop-graph
cp -r harness-loop-graph/skills/harness-loop-graph ~/.claude/skills/
```

## Dashboard (optional)

`skills/harness-loop-graph/dashboard/build.py` reads the `.agent/` records of one or more repos and writes one HTML page: approvals waiting on you, open real-environment checks, decisions, attempts and evidence, grouped by feature. Python 3 standard library only. The page text is Korean.

```bash
python3 skills/harness-loop-graph/dashboard/build.py --root <project>            # writes <project>/.agent/dashboard.html
python3 skills/harness-loop-graph/dashboard/build.py --root <dir with repos> --serve 8765   # live, rebuilt on each load
```

It reads only allowlisted record files, masks secret-shaped strings, and keeps only time, session and tool name from traces. The skill asks before building one. Tests: `cd skills/harness-loop-graph/dashboard && python3 -m unittest discover tests` (the fixture is a made-up project).

## Usage

Bootstrap once per repository:
```
set up harness-loop-graph in this repo
```

- It scouts the project.
- It records a baseline of test, lint and build.
- It writes `AGENTS.md` and `.agent/`, with the checker at `.agent/bin/check.sh` and the task starter at `.agent/bin/new-task.sh`.
- For a product with screens it sets up the design harness: the library written twice, the maps in `design/`, the UI paths in `.agent/check.conf`.
- On Claude Code it merges permissions and the trace hook into `.claude/settings.json`.
- It preserves existing `AGENTS.md` instructions. Only Claude Code updates `CLAUDE.md`.

Then run tasks. A change users will see starts with a proposal and stops twice for you; anything else goes straight to build:
```
the scripture tab is too busy, show me what I was reading     # visible: plan → design → build
fix issue #142 with harness-loop-graph                        # invisible: build
```
You get back a short message with three things: the result, any pending approvals with recommendations, and the path to `summary.md`.

## Key Insight

A line from [Andrej Karpathy's post](https://x.com/karpathy/status/2015883857489522876) on coding with LLMs describes the loop at the center of this skill:

> "Don't tell it what to do, give it success criteria and watch it go."

This repository is an independent project. Karpathy is not involved in it.

A loop alone is not enough to walk away from. This repository adds three things:

- A **harness** limits what the loop may touch. It also leaves a trace of what the loop did.
- A **graph** gives each part of the work to an agent whose context holds only that part. Nobody reviews their own work.
- A **gate** holds irreversible steps for a person. The loop never closes those by itself.

## How to Know It's Working

- **Approvals arrive in batches, each with a recommendation.** Most of your replies are one line.
- **Every finished task has a `summary.md` with evidence paths.** `check.sh` exits 0 on it.
- **`.agent/LESSONS.md` grows.** The same failure stops coming back.
- **Reviewers sometimes request changes.** A reviewer that always approves is a smell.
- **A fresh session resumes a task from `.agent/` alone.** It reads `phase:` and does not ask you to recap.
- **No screen is built that you did not see first.** Twice: as a mockup, then as a design.

## Customization

- **Gate policy.** The tier table is copied into the `Gate policy` section of your `AGENTS.md`. Your edits there take priority.
- **Claude Code walls.** The deny and ask lists in `.claude/settings.json` start from `skills/harness-loop-graph/templates/`. Adjust them to the risky areas found during bootstrap.
- **Loop budget.** `check.sh` reads `HLG_MAX_ATTEMPTS` (default 3).
- **UI paths.** `ui_paths:` in `.agent/check.conf` (or `HLG_UI_PATHS`) names the paths no task may change before its design is approved.
- **Roles.** Prompts for the four phase roles (planner, designer, builder, reviewer) and the node roles are in `skills/harness-loop-graph/references/roles.md`.

## Tradeoff Note

This workflow is heavy for trivial work. For a typo or an obvious one-liner, use single-loop mode or skip the skill. For a small visible change, ask the owner for a waiver instead of skipping a phase quietly.

The hooks and permission rules are specific to Claude Code. Other agents use a fallback. The orchestrator logs the tools and commands it used in `runs.md` by hand. Role prompts go to general-purpose agents.

`check.sh` validates bookkeeping, not truth. It makes skipping a step visible. It does not make a dishonest record honest.

## Related Work

- [alirezarezvani/claude-skills](https://github.com/alirezarezvani/claude-skills), `agent-harness`: an executable loop controller that refuses to close while tasks are unverified.
- [stellarlinkco/myclaude](https://github.com/stellarlinkco/myclaude), `harness`: long-running, multi-session work with git rollback on failure and error categories.
- [Dfintz/Fintz-harness-kit](https://github.com/Dfintz/Fintz-harness-kit): an operating contract for many coding agents (Claude Code, Codex, Cursor, and others), shipped as a skill and a Claude Code plugin with a runnable loop engine.
- Birgitta Böckeler, ["Harness engineering for coding agent users"](https://martinfowler.com/articles/harness-engineering.html) on martinfowler.com: the framing that an agent is a model plus a harness.

This repository focuses on three things:

- Three phases with a human gate between them: plan, design, build.
- A decision policy based on undo cost.
- Human approvals batched with recommendations.
- A rule that maps each failure to the layer that should absorb it.

## Versions

- **0.4.0** — three phases (plan, design, build) replace the product track: `kind:` and `phase:` in the contract, `plan.md`, `Integrated:` in `design.md`, checker rules `phase-order` and `design-integrated`, UI-path guard, `new-task.sh`, phase roles, phases in the dashboard. Records from 0.3.0 stay valid.
- **0.3.0** — the product track: brief, mockup, design file, code, measure (`stage-gate`, `design-record`).
- **0.2.1** — provider and model selection for roles.

## License

MIT. See [LICENSE](./LICENSE).

A Korean version of the skill, kept in step with the English one, is in [`docs/ko/`](./docs/ko/SKILL.md).
