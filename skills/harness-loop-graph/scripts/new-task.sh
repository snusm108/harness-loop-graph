#!/usr/bin/env bash
# new-task.sh — open a task in the phase its kind enters.
#
#   usage: new-task.sh [-d AGENT_DIR] --visible [--waive plan|design|plan,design A-####] <title>
#          new-task.sh [-d AGENT_DIR] --invisible <title>
#   exit:  0 created · 2 usage / missing files
#
#   --visible    a change users will see (screen, flow, wording, visible behavior).
#                Starts in Phase 1 (plan): contract.md header, plan.md, ui-base.txt.
#   --invisible  a fix that restores the designed behavior, a refactor, a test, infra.
#                Starts in Phase 3 (build): contract.md with done_when, graph.md.
#   --waive      the owner has already said this visible change may skip a phase (one line of wording,
#                one small part). Names the skipped phases and the approval that holds the owner's answer
#                ('Gate: waiver', 'Waives:', 'Answer:'). The task starts in the first phase that is left:
#                  --waive plan,design A-0042   -> phase: build  (a one-line visible change)
#                  --waive plan A-0042          -> phase: design (the direction is already settled)
#                  --waive design A-0042        -> phase: plan   (build follows the direction gate)
#                Only the owner waives. This flag records the waiver; it does not grant it, and check.sh
#                fails until the approval is there and approved.
#
# Prints the new task id on the last line. Writes only under AGENT_DIR.
# Portable: bash 3.2+, POSIX awk/grep/sed. No dependencies.
set -u

AGENT=".agent"
KIND=""
TITLE=""

WAIVE=""
WAIVER=""

usage() {
  echo "usage: new-task.sh [-d AGENT_DIR] --visible [--waive plan|design|plan,design A-####] <title>" >&2
  echo "       new-task.sh [-d AGENT_DIR] --invisible <title>" >&2
  exit 2
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -d) [ "$#" -ge 2 ] || usage; AGENT="$2"; shift 2 ;;
    --visible) KIND="visible"; shift ;;
    --invisible) KIND="invisible"; shift ;;
    --waive) [ "$#" -ge 3 ] || usage; WAIVE="$2"; WAIVER="$3"; shift 3 ;;
    -h|--help) usage ;;
    -*) usage ;;
    *) if [ -z "$TITLE" ]; then TITLE="$1"; else TITLE="$TITLE $1"; fi; shift ;;
  esac
done
[ -n "$KIND" ] || { echo "new-task.sh: say --visible or --invisible (will users see the change?)" >&2; usage; }
[ -n "$TITLE" ] || usage

# the phases a waiver skips, and the phase the task then starts in
skip_plan=0; skip_design=0
if [ -n "$WAIVE" ]; then
  [ "$KIND" = "visible" ] || { echo "new-task.sh: --waive is for a visible change (an invisible one has no plan or design phase)" >&2; exit 2; }
  case "$WAIVER" in A-[0-9]*) ;; *) echo "new-task.sh: --waive needs the approval id that holds the owner's answer (A-####)" >&2; exit 2 ;; esac
  for w in $(printf '%s' "$WAIVE" | tr ',' ' '); do
    case "$w" in
      plan) skip_plan=1 ;;
      design) skip_design=1 ;;
      all) skip_plan=1; skip_design=1 ;;
      *) echo "new-task.sh: --waive takes plan, design or plan,design" >&2; exit 2 ;;
    esac
  done
fi
START="plan"
if [ "$KIND" = "invisible" ]; then START="build"
elif [ "$skip_plan" -eq 1 ] && [ "$skip_design" -eq 1 ]; then START="build"
elif [ "$skip_plan" -eq 1 ]; then START="design"
fi
[ -d "$AGENT/tasks" ] || { echo "new-task.sh: no $AGENT/tasks directory (run from the project root or pass -d)" >&2; exit 2; }

# the next free number: above every tasks/T-### and every evidence/T-### (evidence can exist without a task).
# The claim is contract.md, created by the shell itself with noclobber (an exclusive create). When two starters
# run at once, the one that loses takes the next number. mkdir is not the lock: not every mkdir fails reliably
# when another process creates the same directory at the same moment.
today="$(date +%Y-%m-%d)"
id=""; dir=""; tries=0
while [ "$tries" -lt 20 ]; do
  last=0
  for d in "$AGENT"/tasks/T-* "$AGENT"/evidence/T-*; do
    [ -d "$d" ] || continue
    n="${d##*/T-}"
    case "$n" in ""|*[!0-9]*) continue ;; esac
    n="$(printf '%s' "$n" | sed 's/^0*//')"
    [ -n "$n" ] || n=0
    [ "$n" -gt "$last" ] && last="$n"
  done
  id="$(printf 'T-%03d' $((last + 1)))"
  dir="$AGENT/tasks/$id"
  mkdir -p "$dir" 2>/dev/null || { echo "new-task.sh: cannot create $dir" >&2; exit 2; }
  if ( set -C; : > "$dir/contract.md" ) 2>/dev/null; then break; fi
  id=""; tries=$((tries + 1))
done
[ -n "$id" ] || { echo "new-task.sh: could not take a task number under $AGENT/tasks" >&2; exit 2; }
mkdir -p "$AGENT/evidence/$id" || exit 2

WAIVER_LINE=""
[ -z "$WAIVER" ] || WAIVER_LINE="waiver: $WAIVER"

if [ "$KIND" = "visible" ] && [ "$START" != "build" ]; then
  cat > "$dir/contract.md" <<EOF
# $id · $TITLE
goal: <one sentence>
kind: visible
phase: $START
${WAIVER_LINE:+$WAIVER_LINE
}inputs: plan.md (the owner's proposal, $today)
output: <written on entering build>
constraints: <written on entering build; fence = paths that may be edited>
assumptions: <where the request could be read two ways and which reading was taken (D-####)>
done_when:
<written on entering build: one '- [DW<n>]' line per deterministic check, one parity check per frame>
undo_tier: <T1|T2|T3 — written on entering build>
unverified:
<written on entering build: '- [R1] <the success measure from plan.md> · how: <query> · status: open'>
EOF
  [ "$skip_plan" -eq 1 ] || cat > "$dir/plan.md" <<EOF
# $id plan · $TITLE
proposal: <the owner's words, verbatim> ($today)
problem: <what is wrong, in one sentence, from the user's side>
who: <which users, and how many> · source: <query, file or link>
evidence:
- [E1] <metric, feedback quote or observation> · source: <query, file or link>
success: <the number or behavior that shows it worked> · read on: <date or condition> · how: <query or check>
non_goals: <what this task will not change>
adds: <screens, choices, settings and words this change adds; "none" is the best answer>
options:
- A) <direction> — <what it adds, what it removes> · mockup: evidence/$id/mock-a.png
- B) <direction> — <…> · mockup: evidence/$id/mock-b.png
- 0) do nothing — <what stays wrong>
recommend: <A | B | 0> — <why>
review: <reviewer verdict on the evidence: evidence/$id/plan-review.md>
direction: <filled when the owner answers: the option chosen (A-####)>
EOF
  bin="$(cd "$(dirname "$0")" && pwd)"
  if [ -x "$bin/check.sh" ]; then
    "$bin/check.sh" -d "$AGENT" -u > "$dir/ui-base.txt" 2>/dev/null || : > "$dir/ui-base.txt"
  fi
  echo "created $dir (kind: visible, phase: $START)"
  if [ "$START" = "plan" ]; then
    echo "next: fill plan.md, draw 2-3 mockups, file one approval with 'Gate: direction'."
  else
    echo "next: $WAIVER must be approved with 'Gate: waiver', 'Waives: plan' and the owner's 'Answer:'."
    echo "      then write design.md and file one approval with 'Gate: design' and 'Frames:'."
  fi
  echo "      no file under the UI paths changes until the design is approved and integrated."
  if [ -z "$WAIVE" ]; then
    echo "      one line of wording or one small part? Only the owner skips a phase: ask, record the answer as an"
    echo "      approval with 'Gate: waiver' and 'Waives: plan, design', and cite it in the contract ('waiver: A-####')."
  fi
else
  cat > "$dir/contract.md" <<EOF
# $id · $TITLE
goal: <one sentence>
kind: $KIND
phase: build
${WAIVER_LINE:+$WAIVER_LINE
}inputs: <issue or request verbatim ($today), related files, logs>
output: <a reviewable artifact: PR, document, script>
constraints: <what is forbidden; fence = paths that may be edited>
assumptions: <where the request could be read two ways and which reading was taken (D-####)>
done_when:
- [DW1] <deterministic check: \`command\` exits 0 / test name passes>
undo_tier: <T1|T2|T3 — the highest tier of any node in the task>
unverified:
- [R1] <what only the real environment can show> · how: <the check to run there> · status: open
EOF
  cat > "$dir/graph.md" <<EOF
mode: single-loop

| id | job | input | output | done_when | role | tier | status |
|----|-----|-------|--------|-----------|------|------|--------|
| N1 | <write the failing check, then make it pass> | <request> | <diff> | <DW1> | implementer | T1 | pending |
EOF
  echo "created $dir (kind: $KIND, phase: build)"
  if [ -n "$WAIVER" ]; then
    echo "next: $WAIVER must be approved with 'Gate: waiver', 'Waives: plan, design' and the owner's 'Answer:'."
    echo "      then write done_when in contract.md and see each check fail before the change."
  else
    echo "next: write done_when in contract.md and see each check fail before the fix."
  fi
fi
echo "$id"
