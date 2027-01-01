#!/usr/bin/env bash
# check.sh — refuse to call a task done, or to let it move to the next phase, when the record says otherwise.
#
#   usage: check.sh [-d AGENT_DIR] [T-### ...]
#          check.sh [-d AGENT_DIR] -u        print the changed UI paths ("<hash> <path>") and exit
#   exit:  0 all rules pass · 1 violations found · 2 usage / missing files
#
# Rules (formats in references/formats.md):
#   evidence          every done_when ID is [x] in summary.md with an existing evidence: path
#   t2-review         every T2 decision of the task records "reviewer ... approve"
#   t3-gate           a frozen T3 node has an approved approval listing it
#   pending-gate      no frozen node is still listed by a pending/blocked approval
#   loop-budget       a non-blocked node has <= HLG_MAX_ATTEMPTS attempts and no SAW repeated 3+ times
#   unverified        every contract '- [R<n>]' item is named in summary.md; 'accepted A-####' cites an approved approval
#   phase-order       'kind:' is visible or invisible and 'phase:' is plan, design, build or done; a visible change
#                     is in design only after 'Gate: direction' is approved and in build only after 'Gate: design' is
#                     approved too; an invisible change starts at build; build needs done_when items; summary.md
#                     exists exactly when the phase is done
#   stage-gate        (visible change) no implementer node starts, and no task finishes, before both gates are
#                     approved; a human waives a phase with an approved 'Gate: waiver' approval; an unknown track:
#                     value or a malformed 'Gate:' / 'Waives:' line also fails; with UI paths configured, no file
#                     under them changes while the task is in plan or design and no other task is in build
#   design-record     (visible change) from design on, plan.md has success:; from build on, every design.md frame
#                     is approved by name ('Frames:'); at the end the contract has an R item for the measure and
#                     every frame is [x] in summary.md with evidence
#   design-integrated (visible change with 'phase:') from build on, design.md has an 'Integrated: <date> ...' line
#
# Every task needs a contract.md with a valid 'kind:' and 'phase:' (phase-order). The only exception is an older
# record: a task numbered at or below 'legacy_through: T-###' in AGENT_DIR/check.conf. There a contract without
# 'phase:' is read as before phases: 'track: product' means a visible change, brief.md stands in for plan.md, a
# waiver without 'Waives:' covers both phases, and stage-gate and design-record apply when the task finishes.
# Without the key no task is an older record.
#
# For a task with 'phase:', an approved approval that carries 'Gate:' must also carry 'Answer:' (the owner's
# words), and a waiver must name what it waives ('Waives: plan', 'Waives: design' or both).
#
# UI paths: HLG_UI_PATHS="lib/ui src/screens", or a line 'ui_paths: lib/ui' in AGENT_DIR/check.conf.
#   tasks/T-###/ui-base.txt  the UI changes already in the working tree when the task opened (new-task.sh)
#   tasks/T-###/ui-done.txt  the UI changes in the working tree when the task reached done
#                            (check.sh -u > tasks/T-###/ui-done.txt); required for a task with phase: done
# A plan/design task is not blamed for a change listed in its own ui-base.txt or in any task's ui-done.txt.
# This is a guard against accidents, not a security boundary: both files are written by agents.
#
# Portable: bash 3.2+, POSIX awk/grep/sed. No dependencies.
set -u

AGENT=".agent"
MAX="${HLG_MAX_ATTEMPTS:-3}"

usage() {
  echo "usage: check.sh [-d AGENT_DIR] [T-### ...]" >&2
  echo "       check.sh [-d AGENT_DIR] -u                          print the UI changes in the working tree" >&2
  echo "       check.sh [-d AGENT_DIR] -b T-### -r \"reason\"        rebase: accept the UI changes now in the tree" >&2
  echo "                                                           as not this task's work (same as --rebase-ui T-### --reason \"...\")" >&2
  exit 2
}

# long spellings of -b and -r
n=$#
while [ "$n" -gt 0 ]; do
  a="$1"; shift; n=$((n - 1))
  case "$a" in
    --rebase-ui) a="-b" ;;
    --reason) a="-r" ;;
  esac
  set -- "$@" "$a"
done

PRINT_UI=0
REBASE=""
REASON=""
while getopts "d:ub:r:h" opt; do
  case "$opt" in
    d) AGENT="$OPTARG" ;;
    u) PRINT_UI=1 ;;
    b) REBASE="$OPTARG" ;;
    r) REASON="$OPTARG" ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))

[ -d "$AGENT/tasks" ] || { echo "check.sh: no $AGENT/tasks directory (run from the project root or pass -d)" >&2; exit 2; }

UI_PATHS="${HLG_UI_PATHS:-}"
LEGACY=""
if [ -f "$AGENT/check.conf" ]; then
  [ -n "$UI_PATHS" ] || UI_PATHS="$(sed -n 's/^ui_paths:[[:space:]]*//p' "$AGENT/check.conf" | head -n 1 | tr -d '\r')"
  LEGACY="$(sed -n 's/^legacy_through:[[:space:]]*T-\([0-9][0-9]*\).*/\1/p' "$AGENT/check.conf" | head -n 1 | sed 's/^0*//')"
  [ -n "$LEGACY" ] || LEGACY="$(sed -n 's/^legacy_through:[[:space:]]*T-0*[[:space:]]*$/0/p' "$AGENT/check.conf" | head -n 1)"
fi

# is_legacy T-### -> true when the task is an older record (numbered at or below legacy_through)
is_legacy() {
  [ -n "$LEGACY" ] || return 1
  n="${1#T-}"
  case "$n" in ""|*[!0-9]*) return 1 ;; esac
  n="$(printf '%s' "$n" | sed 's/^0*//')"
  [ "${n:-0}" -le "$LEGACY" ]
}

# working tree -> "<hash> <path>" for every changed or untracked file under the UI paths (nothing without git)
ui_state() {
  [ -n "$UI_PATHS" ] || return 0
  command -v git >/dev/null 2>&1 || return 0
  root="$(cd "$AGENT/.." && pwd)" || return 0
  # git prints paths from the top of the work tree, which is not always the folder that holds .agent/
  top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ -n "$top" ] || return 0
  # shellcheck disable=SC2086
  git -C "$root" -c core.quotepath=false status --porcelain --untracked-files=all -- $UI_PATHS 2>/dev/null |
    while IFS= read -r line; do
      p="${line#???}"
      case "$p" in *" -> "*) p="${p##* -> }" ;; esac
      p="${p#\"}"; p="${p%\"}"
      if [ -f "$top/$p" ]; then h="$(git -C "$top" hash-object -- "$p" 2>/dev/null)"; else h="deleted"; fi
      printf '%s %s\n' "${h:-unreadable}" "$p"
    done
}

if [ "$PRINT_UI" -eq 1 ]; then ui_state; exit 0; fi

# rebase: the UI changes now in the working tree are recorded as not the work of a plan/design task, with the
# reason and the date kept in the same file. Allowed only for changes that belong to no open plan/design task
# (a small fix made without a task, a merge from the main branch); never to get this task's own UI edit past
# the guard. The reason is the record a reviewer reads.
if [ -n "$REBASE" ]; then
  [ -d "$AGENT/tasks/$REBASE" ] || { echo "check.sh: no task $REBASE" >&2; exit 2; }
  case "$(printf '%s' "$REASON" | tr -d '[:space:]')" in
    "") echo "check.sh: --rebase-ui needs --reason \"why these changes are not this task's work\"" >&2; exit 2 ;;
  esac
  base="$AGENT/tasks/$REBASE/ui-base.txt"
  count="$(ui_state | wc -l | tr -d ' ')"
  {
    printf '# rebased %s (%s file(s)): %s\n' "$(date +%Y-%m-%d)" "$count" "$(printf '%s' "$REASON" | tr '\n\r' '  ')"
    ui_state
  } >> "$base"
  echo "check.sh: $REBASE ui-base.txt rebased ($count file(s)); the reason is recorded in the file"
  exit 0
fi

if [ "$#" -gt 0 ]; then
  TASKS="$*"
else
  TASKS=""
  for d in "$AGENT"/tasks/T-*; do
    [ -d "$d" ] && TASKS="$TASKS ${d##*/}"
  done
fi
for t in $TASKS; do
  [ -d "$AGENT/tasks/$t" ] || { echo "check.sh: unknown task $t" >&2; exit 2; }
done

violations=0
fail() { echo "FAIL [$1] $2: $3"; violations=$((violations + 1)); }

# --- parsers (print one record per line) --------------------------------

# graph.md -> "N2 T2 frozen"
graph_nodes() {
  [ -f "$1" ] || return 0
  awk -F'|' '
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    /^\|[ \t]*N[0-9]+[ \t]*\|/ { print trim($2), trim($(NF-2)), trim($(NF-1)) }
  ' "$1"
}

# graph.md -> "N2 running" for nodes whose role starts with "implementer" or "builder" (third column from the end)
implementer_nodes() {
  [ -f "$1" ] || return 0
  awk -F'|' '
    function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
    /^[ \t]*\|[ \t]*N[0-9]+[ \t]*\|/ {
      n = NF; if (trim($n) != "") n = NF + 1   # row without a trailing pipe
      role = tolower($(n-3)); gsub(/[^a-z]/, "", role)
      if (role ~ /^(implementer|builder)/) print trim($2), trim($(n-1))
    }
  ' "$1"
}

# APPROVALS.md -> "approved direction A-0006" for the given task, one line per gate word
approval_gates() {
  [ -f "$AGENT/APPROVALS.md" ] || return 0
  awk -v task="$1" '
    function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
    /^## A-/ {
      n = split($0, f, " · "); cur = (n >= 3) ? trim(f[2]) : ""
      id = f[1]; sub(/^## /, "", id); gsub(/[ \t]/, "", id)
      st = ""; if (n >= 3) { st = f[3]; sub(/.*status:[ \t]*/, "", st); sub(/[ \t\r].*/, "", st) }
      next
    }
    /^Gate:/ && cur == task {
      g = tolower($0); sub(/^gate:/, "", g); gsub(/[`,\r]+/, " ", g)
      k = split(g, w, " "); bad = (k == 0)
      for (i = 1; i <= k; i++) if (w[i] != "direction" && w[i] != "design" && w[i] != "waiver") bad = 1
      if (bad) print "malformed", "gate", id
      else for (i = 1; i <= k; i++) print st, w[i], id
    }
  ' "$AGENT/APPROVALS.md"
}

# APPROVALS.md -> frame ids (F1 F2 ...) named on "Frames:" lines of approved "Gate: design" approvals of the task
approved_frames() {
  [ -f "$AGENT/APPROVALS.md" ] || return 0
  awk -v task="$1" '
    function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
    function flush() { if (ok && design) printf "%s ", frames; ok = 0; design = 0; frames = "" }
    /^## A-/ {
      flush()
      n = split($0, f, " · "); cur = (n >= 3) ? trim(f[2]) : ""
      st = ""; if (n >= 3) { st = f[3]; sub(/.*status:[ \t]*/, "", st); sub(/[ \t\r].*/, "", st) }
      ok = (cur == task && st == "approved"); next
    }
    ok && /^Gate:/ {
      g = tolower($0); sub(/^gate:/, "", g); gsub(/[`,\r]+/, " ", g)
      k = split(g, w, " "); bad = (k == 0); d = 0
      for (i = 1; i <= k; i++) { if (w[i] == "design") d = 1; else if (w[i] != "direction" && w[i] != "waiver") bad = 1 }
      if (d && !bad) design = 1
    }
    ok && /^Frames:/ { s = $0; sub(/^Frames:/, "", s); gsub(/[^A-Za-z0-9]+/, " ", s); frames = frames " " s }
    END { flush() }
  ' "$AGENT/APPROVALS.md"
}

# contract_word KEY-PATTERN FILE -> the first word after "key:", lowercased, markdown marks and quotes removed
contract_word() {
  [ -f "$2" ] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*:[[:space:]]*//p" "$2" | head -n 1 |
    tr '[:upper:]' '[:lower:]' | tr -d '`"*\r' | tr -d "'" | sed 's/[[:space:]].*//'
}

# APPROVALS.md -> the words on the "Waives:" line of one approval id ("unnamed" when the line is absent)
approval_waives() {
  [ -f "$AGENT/APPROVALS.md" ] || return 0
  awk -v id="$1" '
    /^## A-/ { n = split($0, f, " · "); a = f[1]; sub(/^## /, "", a); gsub(/[ \t]/, "", a); on = (a == id); next }
    on && /^Waives:/ { s = tolower($0); sub(/^waives:/, "", s); gsub(/[`,\r]+/, " ", s); found = 1; out = out " " s }
    END { if (!found) out = "unnamed"; print out }
  ' "$AGENT/APPROVALS.md"
}

# APPROVALS.md -> ids of approved approvals of the task that carry "Gate:" but no filled "Answer:" line
gates_without_answer() {
  [ -f "$AGENT/APPROVALS.md" ] || return 0
  awk -v task="$1" '
    function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
    function flush() { if (ok && gate && !ans) print id; ok = 0; gate = 0; ans = 0 }
    /^## A-/ {
      flush()
      n = split($0, f, " · "); cur = (n >= 3) ? trim(f[2]) : ""
      id = f[1]; sub(/^## /, "", id); gsub(/[ \t]/, "", id)
      st = ""; if (n >= 3) { st = f[3]; sub(/.*status:[ \t]*/, "", st); sub(/[ \t\r].*/, "", st) }
      ok = (cur == task && st == "approved"); next
    }
    ok && /^Gate:/ { gate = 1 }
    ok && /^Answer:[ \t]*[^ \t\r<]/ { ans = 1 }
    END { flush() }
  ' "$AGENT/APPROVALS.md"
}

# check_ids RULE TASK SUMMARY "ID ..." -> each id is [x] in summary.md with an existing evidence: path
check_ids() {
  for id in $4; do
    line="$(grep -E "^- \[[xX ]\] $id([^0-9]|$)" "$3" | head -n 1)"
    if [ -z "$line" ]; then fail "$1" "$2" "$id is missing from summary.md"; continue; fi
    case "$line" in
      "- [ ]"*) fail "$1" "$2" "$id is not checked"; continue ;;
    esac
    path="$(printf '%s\n' "$line" | sed -n 's/.*evidence:[[:space:]]*\([^[:space:]]*\).*/\1/p')"
    if [ -z "$path" ]; then fail "$1" "$2" "$id is checked but names no evidence: path"
    elif [ ! -e "$AGENT/$path" ]; then fail "$1" "$2" "$id evidence $path does not exist"
    fi
  done
}

# APPROVALS.md -> "approved N3" for the given task
approval_nodes() {
  [ -f "$AGENT/APPROVALS.md" ] || return 0
  awk -v task="$1" '
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    /^## A-/ {
      n = split($0, f, " · "); cur = (n >= 3) ? trim(f[2]) : ""
      st = ""; if (n >= 3) { st = f[3]; sub(/.*status:[ \t]*/, "", st); sub(/[ \t\r].*/, "", st) }
      next
    }
    /^Nodes:/ && cur == task {
      s = $0; sub(/^Nodes:/, "", s); gsub(/,/, " ", s)
      k = split(s, ids, /[ \t]+/)
      for (i = 1; i <= k; i++) if (ids[i] != "") print st, ids[i]
    }
  ' "$AGENT/APPROVALS.md"
}

# APPROVALS.md -> status of one approval id ("approved", "pending", ...; empty if absent)
approval_status() {
  [ -f "$AGENT/APPROVALS.md" ] || return 0
  awk -v id="$1" '
    /^## A-/ {
      n = split($0, f, " · "); a = f[1]; sub(/^## /, "", a); gsub(/[ \t]/, "", a)
      if (a == id && n >= 3) { st = f[3]; sub(/.*status:[ \t]*/, "", st); sub(/[ \t].*/, "", st); print st; exit }
    }
  ' "$AGENT/APPROVALS.md"
}

# DECISIONS.md -> IDs of T2 decisions for the task that lack reviewer approval
t2_without_review() {
  [ -f "$AGENT/DECISIONS.md" ] || return 0
  awk -v task="$1" '
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    function flush() { if (open && !ok) print id; open = 0 }
    /^## D-/ {
      flush()
      n = split($0, f, " · ")
      if (n >= 4) {
        id = trim(f[1]); sub(/^## /, "", id)
        tk = trim(f[3]); sub(/\/.*/, "", tk)
        if (tk == task && trim(f[4]) == "T2") { open = 1; ok = 0 }
      }
      next
    }
    open && /^Decided by:/ { l = tolower($0); if (l ~ /reviewer/ && l ~ /approve/) ok = 1 }
    END { flush() }
  ' "$AGENT/DECISIONS.md"
}

# runs.md -> "N2 <attempts> <max identical SAW count>"
run_stats() {
  [ -f "$1" ] || return 0
  awk '
    /^### N[0-9]+ · attempt/ { node = $2; att[node]++; next }
    /^SAW:/ && node != "" {
      key = node SUBSEP $0; c[key]++
      if (c[key] > mx[node]) mx[node] = c[key]
    }
    END { for (n in att) print n, att[n], (mx[n] ? mx[n] : 0) }
  ' "$1"
}

# --- rules ----------------------------------------------------------------

# is any task of the repo in build? (phase: build, or an older record with no summary.md yet)
# UI changes are then that task's work, and the plan/design tasks are not blamed for them.
# A newer task without a valid phase: does not count: it fails phase-order instead.
open_build=0
if [ -n "$UI_PATHS" ]; then
  for d in "$AGENT"/tasks/T-*; do
    [ -f "$d/contract.md" ] || continue
    p="$(contract_word '[Pp]hase' "$d/contract.md")"
    case "$p" in
      build) open_build=1 ;;
      ""|"<"*) if is_legacy "${d##*/}" && [ ! -f "$d/summary.md" ]; then open_build=1; fi ;;
    esac
  done
fi

for t in $TASKS; do
  dir="$AGENT/tasks/$t"
  legacy=0
  is_legacy "$t" && legacy=1
  if [ "$legacy" -eq 0 ] && [ ! -f "$dir/contract.md" ]; then
    fail phase-order "$t" "contract.md is missing (open tasks with new-task.sh; every task states kind: and phase:)"
    continue
  fi

  # evidence: only once the task claims to be finished (summary.md exists)
  if [ -f "$dir/summary.md" ]; then
    ids="$( [ -f "$dir/contract.md" ] && sed -n 's/^- \[\(DW[0-9][0-9]*\)\].*/\1/p' "$dir/contract.md" )"
    [ -n "$ids" ] || fail evidence "$t" "contract.md has no '- [DW<n>]' done_when items"
    check_ids evidence "$t" "$dir/summary.md" "$ids"
  fi

  # kind and phase. The value is the first word after the key, with markdown marks and quotes removed; a
  # template placeholder ("<visible | invisible>") or an empty value counts as not set.
  # 'track: product' is the older spelling of 'kind: visible', 'track: code' of 'kind: invisible'.
  track="$(contract_word '[Tt]rack' "$dir/contract.md")"
  kind="$(contract_word '[Kk]ind' "$dir/contract.md")"
  phase="$(contract_word '[Pp]hase' "$dir/contract.md")"
  tkind=""; kind_bad=0; phase_bad=0
  case "$track" in
    ""|"<"*) ;;
    code) tkind="invisible" ;;
    product) tkind="visible" ;;
    *) fail stage-gate "$t" "track is '$track'; use code or product (or kind: visible | invisible)" ;;
  esac
  case "$kind" in
    "<"*) kind="" ;;
    ""|visible|invisible) ;;
    *) fail phase-order "$t" "kind is '$kind'; use visible or invisible"; kind=""; kind_bad=1 ;;
  esac
  has_kind_line="$kind"
  if [ -n "$kind" ] && [ -n "$tkind" ] && [ "$kind" != "$tkind" ]; then
    fail phase-order "$t" "kind is '$kind' but track is '$track'"
  fi
  # only an older record may state its kind as track:, or leave kind and phase out
  if [ "$legacy" -eq 1 ]; then
    [ -n "$kind" ] || kind="$tkind"
  elif [ -z "$kind" ] && [ "$kind_bad" -eq 0 ]; then
    fail phase-order "$t" "kind is not set; write 'kind: visible' or 'kind: invisible' at the start of a line"
    kind_bad=1
  fi
  case "$phase" in
    "<"*) phase="" ;;
    ""|plan|design|build|done) ;;
    *) fail phase-order "$t" "phase is '$phase'; use plan, design, build or done"; phase=""; phase_bad=1 ;;
  esac
  if [ "$legacy" -eq 0 ] && [ -z "$phase" ] && [ "$phase_bad" -eq 0 ]; then
    fail phase-order "$t" "phase is not set; write 'phase: plan', 'design', 'build' or 'done' at the start of a line"
    phase_bad=1
  fi
  if [ -n "$phase" ] && [ -z "$kind" ] && [ "$kind_bad" -eq 0 ]; then
    fail phase-order "$t" "phase is set but kind is not; write kind: visible or kind: invisible"
  fi
  if [ -z "$phase" ] && [ -n "$has_kind_line" ] && [ "$phase_bad" -eq 0 ]; then
    fail phase-order "$t" "kind is set but phase is not; write phase: plan, design, build or done"
  fi

  # how far the record has to be complete: 0 plan · 1 design · 2 build · 3 done
  # (a contract without phase: is checked when it finishes, as before phases)
  lvl=0
  case "$phase" in
    design) lvl=1 ;;
    build) lvl=2 ;;
    done) lvl=3 ;;
    "") [ -f "$dir/summary.md" ] && lvl=3 ;;
  esac
  has_dw=0
  [ -f "$dir/contract.md" ] && grep -Eq '^- \[DW[0-9]+\][[:space:]]*[^[:space:]<]' "$dir/contract.md" && has_dw=1

  if [ -n "$phase" ]; then
    if [ "$kind" = "invisible" ]; then
      case "$phase" in plan|design) fail phase-order "$t" "an invisible change starts at build, but phase is '$phase'" ;; esac
    fi
    if [ "$lvl" -ge 2 ] && [ "$has_dw" -eq 0 ]; then
      fail phase-order "$t" "phase is '$phase' but contract.md has no '- [DW<n>]' done_when item"
    fi
    if [ -f "$dir/summary.md" ] && [ "$phase" != "done" ]; then
      fail phase-order "$t" "summary.md exists but phase is '$phase' (set phase: done when the task closes)"
    fi
    if [ "$phase" = "done" ] && [ ! -f "$dir/summary.md" ]; then
      fail phase-order "$t" "phase is 'done' but summary.md is missing"
    fi
    if [ "$phase" = "done" ] && [ -n "$UI_PATHS" ] && [ ! -f "$dir/ui-done.txt" ]; then
      fail stage-gate "$t" "phase is 'done' but ui-done.txt is missing (check.sh -u > $dir/ui-done.txt)"
    fi
    for bad in $(gates_without_answer "$t"); do
      fail phase-order "$t" "$bad is approved with a 'Gate:' line but has no 'Answer:' (the owner's words, with the date)"
    done
  fi

  # visible change: the two human gates before code, the design record, the integration record
  if [ "$kind" = "visible" ]; then
    gates="$(approval_gates "$t")"
    for bad in $(printf '%s\n' "$gates" | sed -n 's/^malformed gate //p'); do
      fail stage-gate "$t" "$bad has a 'Gate:' line that is not direction, design or waiver"
    done
    waiver="$(sed -n -e 's/^stage_waiver:[[:space:]`]*\(A-[0-9][0-9]*\).*/\1/p' -e 's/^waiver:[[:space:]`]*\(A-[0-9][0-9]*\).*/\1/p' "$dir/contract.md" | head -n 1)"
    need_plan=1; need_design=1
    if [ -n "$waiver" ]; then
      if printf '%s\n' "$gates" | grep -qx "approved waiver $waiver"; then
        for w in $(approval_waives "$waiver"); do
          case "$w" in
            unnamed)
              if [ -n "$phase" ]; then
                fail phase-order "$t" "$waiver has no 'Waives:' line; a waiver names the phase it skips (plan, design or both) and waives nothing without it"
              else need_plan=0; need_design=0
              fi ;;
            plan) need_plan=0 ;;
            design) need_design=0 ;;
            all) need_plan=0; need_design=0 ;;
            *) fail stage-gate "$t" "$waiver has a 'Waives:' line that is not plan, design or all" ;;
          esac
        done
      else fail stage-gate "$t" "waiver $waiver is not an approved approval of this task with 'Gate: waiver'"
      fi
    fi
    has_direction=0; has_design=0
    printf '%s\n' "$gates" | grep -q "^approved direction " && has_direction=1
    printf '%s\n' "$gates" | grep -q "^approved design " && has_design=1

    # phase-order: the phase named in the contract is one the approvals allow
    if [ -n "$phase" ]; then
      if [ "$lvl" -ge 1 ] && [ "$need_plan" -eq 1 ] && [ "$has_direction" -eq 0 ]; then
        fail phase-order "$t" "phase is '$phase' but no approved approval of this task has 'Gate: direction'"
      fi
      if [ "$lvl" -ge 2 ] && [ "$need_design" -eq 1 ] && [ "$has_design" -eq 0 ]; then
        fail phase-order "$t" "phase is '$phase' but no approved approval of this task has 'Gate: design'"
      fi
    fi

    # stage-gate: code has started (an implementer node moved, or the task finished) before the gates
    started=""
    [ -f "$dir/summary.md" ] && started="the task has a summary.md"
    while read -r node status; do
      [ -n "$node" ] || continue
      case "$status" in pending|blocked) continue ;; esac
      started="$node is a code node (implementer) that is $status"
    done <<EOF
$(implementer_nodes "$dir/graph.md")
EOF
    if [ -n "$started" ]; then
      if [ "$need_plan" -eq 1 ] && [ "$has_direction" -eq 0 ]; then
        fail stage-gate "$t" "$started, but no approved approval of this task has 'Gate: direction'"
      fi
      if [ "$need_design" -eq 1 ] && [ "$has_design" -eq 0 ]; then
        fail stage-gate "$t" "$started, but no approved approval of this task has 'Gate: design'"
      fi
      case "$phase" in
        plan|design) fail stage-gate "$t" "$started, but the task is in the $phase phase" ;;
      esac
    fi

    # stage-gate: UI files changed while the task is still in plan or design
    case "$phase" in
      plan|design)
        if [ -n "$UI_PATHS" ] && [ "$open_build" -eq 0 ]; then
          shown=0; extra=0
          while IFS= read -r entry; do
            [ -n "$entry" ] || continue
            if [ -f "$dir/ui-base.txt" ] && grep -Fqx -- "$entry" "$dir/ui-base.txt"; then continue; fi
            if cat "$AGENT"/tasks/T-*/ui-done.txt 2>/dev/null | grep -Fqx -- "$entry"; then continue; fi
            if [ "$shown" -lt 3 ]; then
              fail stage-gate "$t" "${entry#* } changed while the task is in the $phase phase and no task is in build (if it is not this task's work, see 'ui-base.txt' in references/formats.md)"
              shown=$((shown + 1))
            else extra=$((extra + 1))
            fi
          done <<EOF
$(ui_state)
EOF
          [ "$extra" -eq 0 ] || fail stage-gate "$t" "$extra more UI file(s) changed while the task is in the $phase phase"
        fi ;;
    esac

    # design-record: what each phase leaves behind
    if [ "$lvl" -ge 1 ] && [ "$need_plan" -eq 1 ]; then
      planfile="plan.md"
      [ -f "$dir/plan.md" ] || planfile="brief.md"
      if [ ! -f "$dir/$planfile" ]; then fail design-record "$t" "plan.md is missing (an older task may carry brief.md)"
      elif ! grep -Eq '^success:[[:space:]]*[^[:space:]<]' "$dir/$planfile"; then
        fail design-record "$t" "$planfile has no success: measure"
      fi
    fi
    if [ "$lvl" -ge 3 ] && [ "$need_plan" -eq 1 ]; then
      grep -Eq '^- \[R[0-9]+\]' "$dir/contract.md" ||
        fail design-record "$t" "contract.md has no '- [R<n>]' unverified item for reading the success measure"
    fi
    if [ "$lvl" -ge 2 ] && [ "$need_design" -eq 1 ]; then
      fids="$( [ -f "$dir/design.md" ] && sed -n 's/^- \[\(F[0-9][0-9]*\)\].*/\1/p' "$dir/design.md" )"
      if [ -z "$fids" ]; then fail design-record "$t" "design.md has no '- [F<n>]' frame"
      else
        [ "$lvl" -ge 3 ] && [ -f "$dir/summary.md" ] && check_ids design-record "$t" "$dir/summary.md" "$fids"
        okframes=" $(approved_frames "$t") "
        for id in $fids; do
          case "$okframes" in *" $id "*) ;; *) fail design-record "$t" "$id is not named on the 'Frames:' line of an approved 'Gate: design' approval" ;; esac
        done
      fi
      # design-integrated: the approved frames were merged into the design file before code (tasks with phase:)
      if [ -n "$phase" ]; then
        if [ ! -f "$dir/design.md" ] ||
          ! grep -Eq '^Integrated:[[:space:]]*[0-9]{4}-[0-9]{2}-[0-9]{2}' "$dir/design.md"; then
          fail design-integrated "$t" "phase is '$phase' but design.md has no 'Integrated: <YYYY-MM-DD> · <where>' line"
        fi
      fi
    fi
  fi

  # unverified: real-environment checks the contract could not run here
  if [ -f "$dir/contract.md" ]; then
    if [ -f "$dir/summary.md" ]; then
      rids="$(sed -n 's/^- \[\(R[0-9][0-9]*\)\].*/\1/p' "$dir/contract.md")"
      for id in $rids; do
        grep -Eq "(^|[^A-Za-z0-9])$id([^0-9]|$)" "$dir/summary.md" ||
          fail unverified "$t" "$id is missing from summary.md (report it as verified, accepted or still open)"
      done
    fi
    while read -r id ap; do
      [ -n "$id" ] || continue
      st="$(approval_status "$ap")"
      [ "$st" = "approved" ] || fail unverified "$t" "$id is accepted under $ap, which is '${st:-missing}', not approved"
    done <<EOF
$(sed -n 's/^- \[\(R[0-9][0-9]*\)\].*status:[[:space:]]*accepted[[:space:]]*\(A-[0-9][0-9]*\).*/\1 \2/p' "$dir/contract.md")
EOF
  fi

  for d in $(t2_without_review "$t"); do
    fail t2-review "$t" "$d is T2 but has no 'Decided by: ... reviewer approve'"
  done

  approvals="$(approval_nodes "$t")"
  stats="$(run_stats "$dir/runs.md")"

  while read -r node tier status; do
    [ -n "$node" ] || continue
    if [ "$status" = "frozen" ]; then
      if [ "$tier" = "T3" ] && ! printf '%s\n' "$approvals" | grep -qx "approved $node"; then
        fail t3-gate "$t" "$node is a frozen T3 node with no approved approval listing it"
      fi
      if printf '%s\n' "$approvals" | grep -Eqx "(pending|blocked) $node"; then
        fail pending-gate "$t" "$node is frozen but an approval for it is still pending/blocked"
      fi
    fi
  done <<EOF
$(graph_nodes "$dir/graph.md")
EOF

  while read -r node attempts same; do
    [ -n "$node" ] || continue
    status="$(graph_nodes "$dir/graph.md" | awk -v n="$node" '$1 == n { print $3 }')"
    [ "$status" = "blocked" ] && continue
    if [ "$attempts" -gt "$MAX" ]; then
      fail loop-budget "$t" "$node has $attempts attempts (max $MAX) and is not blocked"
    fi
    if [ "$same" -ge 3 ]; then
      fail loop-budget "$t" "$node saw the same SAW $same times and is not blocked"
    fi
  done <<EOF
$stats
EOF
done

if [ "$violations" -eq 0 ]; then
  echo "check.sh: ok ($(echo "$TASKS" | wc -w | tr -d ' ') task(s))"
  exit 0
fi
echo "check.sh: $violations violation(s)"
exit 1
