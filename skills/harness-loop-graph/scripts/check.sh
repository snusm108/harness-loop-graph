#!/usr/bin/env bash
# check.sh — refuse to call a task done when the record says otherwise.
#
#   usage: check.sh [-d AGENT_DIR] [T-### ...]
#   exit:  0 all rules pass · 1 violations found · 2 usage / missing files
#
# Rules (formats in references/formats.md):
#   evidence      every done_when ID is [x] in summary.md with an existing evidence: path
#   t2-review     every T2 decision of the task records "reviewer ... approve"
#   t3-gate       a frozen T3 node has an approved approval listing it
#   pending-gate  no frozen node is still listed by a pending/blocked approval
#   loop-budget   a non-blocked node has <= HLG_MAX_ATTEMPTS attempts and no SAW repeated 3+ times
#   unverified    every contract '- [R<n>]' item is named in summary.md; 'accepted A-####' cites an approved approval
#   stage-gate    (track: product) no implementer node starts, and no task finishes, before 'Gate: direction' and
#                 'Gate: design' are approved; a human waives the track with an approved 'Gate: waiver' approval;
#                 an unknown track: value or a malformed 'Gate:' line also fails
#   design-record (track: product) a finished task has brief.md with success:, an R item for the measure, and every
#                 design.md frame is approved by name ('Frames:') and [x] in summary.md with evidence
#
# Portable: bash 3.2+, POSIX awk/grep/sed. No dependencies.
set -u

AGENT=".agent"
MAX="${HLG_MAX_ATTEMPTS:-3}"

usage() { echo "usage: check.sh [-d AGENT_DIR] [T-### ...]" >&2; exit 2; }

while getopts "d:h" opt; do
  case "$opt" in
    d) AGENT="$OPTARG" ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))

[ -d "$AGENT/tasks" ] || { echo "check.sh: no $AGENT/tasks directory (run from the project root or pass -d)" >&2; exit 2; }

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

# graph.md -> "N2 running" for nodes whose role starts with "implementer" (third column from the end)
implementer_nodes() {
  [ -f "$1" ] || return 0
  awk -F'|' '
    function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
    /^[ \t]*\|[ \t]*N[0-9]+[ \t]*\|/ {
      n = NF; if (trim($n) != "") n = NF + 1   # row without a trailing pipe
      role = tolower($(n-3)); gsub(/[^a-z]/, "", role)
      if (role ~ /^implementer/) print trim($2), trim($(n-1))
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
      st = ""; if (n >= 3) { st = f[3]; sub(/.*status:[ \t]*/, "", st); st = trim(st) }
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

for t in $TASKS; do
  dir="$AGENT/tasks/$t"

  # evidence: only once the task claims to be finished (summary.md exists)
  if [ -f "$dir/summary.md" ]; then
    ids="$( [ -f "$dir/contract.md" ] && sed -n 's/^- \[\(DW[0-9][0-9]*\)\].*/\1/p' "$dir/contract.md" )"
    [ -n "$ids" ] || fail evidence "$t" "contract.md has no '- [DW<n>]' done_when items"
    check_ids evidence "$t" "$dir/summary.md" "$ids"
  fi

  # product track: stage gates before code, design record at the end
  # the value is the first word after "track:", with markdown marks and quotes removed; a template
  # placeholder ("<code | product ...>") or an empty value counts as not set
  track="$( [ -f "$dir/contract.md" ] && sed -n 's/^[[:space:]]*[Tt]rack[[:space:]]*:[[:space:]]*//p' "$dir/contract.md" | head -n 1 |
    tr '[:upper:]' '[:lower:]' | tr -d '`"*\r' | tr -d "'" | sed 's/[[:space:]].*//' )"
  case "$track" in
    ""|"<"*|code|product) ;;
    *) fail stage-gate "$t" "track is '$track'; use code or product" ;;
  esac
  if [ "$track" = "product" ]; then
    gates="$(approval_gates "$t")"
    for bad in $(printf '%s\n' "$gates" | sed -n 's/^malformed gate //p'); do
      fail stage-gate "$t" "$bad has a 'Gate:' line that is not direction, design or waiver"
    done
    waiver="$(sed -n 's/^stage_waiver:[[:space:]`]*\(A-[0-9][0-9]*\).*/\1/p' "$dir/contract.md" | head -n 1)"
    waived=0
    if [ -n "$waiver" ]; then
      if printf '%s\n' "$gates" | grep -qx "approved waiver $waiver"; then waived=1
      else fail stage-gate "$t" "stage_waiver $waiver is not an approved approval of this task with 'Gate: waiver'"
      fi
    fi
    if [ "$waived" -eq 0 ]; then
      started=""
      [ -f "$dir/summary.md" ] && started="the task has a summary.md"
      while read -r node status; do
        [ -n "$node" ] || continue
        case "$status" in pending|blocked) continue ;; esac
        started="$node is an implementer node that is $status"
      done <<EOF
$(implementer_nodes "$dir/graph.md")
EOF
      if [ -n "$started" ]; then
        for g in direction design; do
          printf '%s\n' "$gates" | grep -q "^approved $g " ||
            fail stage-gate "$t" "$started, but no approved approval of this task has 'Gate: $g'"
        done
      fi
      if [ -f "$dir/summary.md" ]; then
        if [ ! -f "$dir/brief.md" ]; then fail design-record "$t" "brief.md is missing"
        elif ! grep -Eq '^success:[[:space:]]*[^[:space:]<]' "$dir/brief.md"; then
          fail design-record "$t" "brief.md has no success: measure"
        fi
        grep -Eq '^- \[R[0-9]+\]' "$dir/contract.md" ||
          fail design-record "$t" "contract.md has no '- [R<n>]' unverified item for reading the success measure"
        fids="$( [ -f "$dir/design.md" ] && sed -n 's/^- \[\(F[0-9][0-9]*\)\].*/\1/p' "$dir/design.md" )"
        if [ -z "$fids" ]; then fail design-record "$t" "design.md has no '- [F<n>]' frame"
        else
          check_ids design-record "$t" "$dir/summary.md" "$fids"
          okframes=" $(approved_frames "$t") "
          for id in $fids; do
            case "$okframes" in *" $id "*) ;; *) fail design-record "$t" "$id is not named on the 'Frames:' line of an approved 'Gate: design' approval" ;; esac
          done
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
