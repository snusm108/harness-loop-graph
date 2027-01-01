#!/usr/bin/env bash
# Tests for skills/harness-loop-graph/scripts/check.sh
# Each case builds a passing .agent/ fixture, breaks exactly one rule,
# and asserts the exit code and the rule tag in the output.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$ROOT/skills/harness-loop-graph/scripts/check.sh"
NEWTASK="$ROOT/skills/harness-loop-graph/scripts/new-task.sh"
TMP="${KEEP_TMP:-$(mktemp -d)}"; [ -n "${KEEP_TMP:-}" ] || trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
indent() { while IFS= read -r l; do printf '     %s\n' "$l"; done <<<"$1"; }

# --- a fixture that satisfies every rule --------------------------------
make_good() {
  local a="$1/.agent"
  mkdir -p "$a/tasks/T-001" "$a/evidence/T-001"
  # T-001 starts as an older record (no kind:, no phase:); the phase cases remove this line
  echo "legacy_through: T-001" > "$a/check.conf"
  echo "ok" > "$a/evidence/T-001/n1-a1.log"
  echo "ok" > "$a/evidence/T-001/n2-a2.log"
  cat > "$a/tasks/T-001/contract.md" <<'EOF'
goal: fix redirect loop
done_when:
- [DW1] `npm test -- redirect.spec.ts` exits 0
- [DW2] `npm run lint` exits 0
undo_tier: T3
unverified:
- [R1] redirect on production-size sessions · how: staging restore · status: verified (2026-12-02)
- [R2] SSO provider accepts the new redirect · how: real login · status: accepted A-0005
EOF
  cat > "$a/tasks/T-001/graph.md" <<'EOF'
mode: graph

| id | job | input | output | done_when | role | tier | status |
|----|-----|-------|--------|-----------|------|------|--------|
| N1 | repro test | issue | failing test | red | implementer | T1 | frozen |
| N2 | fix | N1 | diff | DW1 | implementer | T2 | frozen |
| N3 | deploy | PR | release | smoke | human | T3 | frozen |

edges: N1→N2, N2→N3
EOF
  cat > "$a/tasks/T-001/runs.md" <<'EOF'
### N2 · attempt 1
changed: reorder middleware
EXPECTED: 302 → /login
SAW: 302 → /dashboard
evidence: evidence/T-001/n1-a1.log

### N2 · attempt 2
changed: move check to service
EXPECTED: 302 → /login
SAW: 302 → /login
evidence: evidence/T-001/n2-a2.log
EOF
  cat > "$a/tasks/T-001/summary.md" <<'EOF'
## Done-when checks
- [x] DW1 — evidence: evidence/T-001/n2-a2.log
- [x] DW2 — evidence: evidence/T-001/n1-a1.log

## Unverified
- R1 verified on a staging restore (evidence/T-001/n2-a2.log)
- R2 accepted A-0005
EOF
  cat > "$a/DECISIONS.md" <<'EOF'
## D-0001 · 2026-12-01 · T-000 · T2
Decision: install harness
Decided by: agent + reviewer approve

## D-0002 · 2026-12-02 · T-001/N2 · T2
Decision: move check to service
Decided by: agent(implementer) + reviewer approve

## D-0003 · 2026-12-02 · T-001/N2 · T1
Decision: rename helper
Decided by: agent(implementer)
EOF
  cat > "$a/APPROVALS.md" <<'EOF'
## A-0001 · T-001 · status: approved
Request: deploy to production
Nodes: N3

## A-0005 · T-001 · status: approved
Request: close T-001 with R2 (SSO redirect) unverified
EOF
}

# run_case NAME EXPECTED_EXIT EXPECTED_TAG MUTATION...
run_case() {
  local name="$1" want="$2" tag="$3"; shift 3
  local d="$TMP/$name"; mkdir -p "$d"; make_good "$d"
  ( cd "$d" && eval "$*" )
  local out; out="$(cd "$d" && "$CHECK" 2>&1)"; local got=$?
  if [ "$got" -eq "$want" ] && { [ -z "$tag" ] || grep -q "\[$tag\]" <<<"$out"; }; then
    pass=$((pass+1)); echo "ok   $name"
    [ -n "${VERBOSE:-}" ] && indent "$out"
  else
    fail=$((fail+1)); echo "FAIL $name (exit $got, want $want, tag '$tag')"; indent "$out"
  fi
}

run_case good 0 "" ":"
run_case evidence-missing-id 1 evidence \
  "sed -i.bak '/DW2/d' .agent/tasks/T-001/summary.md"
run_case evidence-unchecked 1 evidence \
  "sed -i.bak 's/- \[x\] DW2/- [ ] DW2/' .agent/tasks/T-001/summary.md"
run_case evidence-file-absent 1 evidence \
  "rm .agent/evidence/T-001/n1-a1.log"
run_case evidence-no-path 1 evidence \
  "sed -i.bak 's/DW2 — evidence: .*/DW2 — looked fine/' .agent/tasks/T-001/summary.md"
run_case t2-no-reviewer 1 t2-review \
  "sed -i.bak 's/agent(implementer) + reviewer approve/agent(implementer)/' .agent/DECISIONS.md"
run_case t2-other-task-ignored 0 "" \
  "sed -i.bak 's/agent + reviewer approve/agent/' .agent/DECISIONS.md"
run_case t3-frozen-unapproved 1 t3-gate \
  "sed -i.bak '/A-0001/s/status: approved/status: pending/' .agent/APPROVALS.md"
run_case t3-approved-other-node 1 t3-gate \
  "sed -i.bak 's/^Nodes: N3/Nodes: N9/' .agent/APPROVALS.md"
run_case t3-pending-ok 0 "" \
  "sed -i.bak 's/| T3 | frozen |/| T3 | pending |/; /A-0001/s/status: approved/status: pending/' .agent/tasks/T-001/graph.md .agent/APPROVALS.md"
run_case pending-gate 1 pending-gate \
  "printf '\n## A-0002 · T-001 · status: pending\nRequest: x\nNodes: N2, N4\n' >> .agent/APPROVALS.md"
run_case loop-too-many-attempts 1 loop-budget \
  "for k in 3 4; do printf '\n### N2 · attempt %s\nSAW: err %s\n' \$k \$k >> .agent/tasks/T-001/runs.md; done"
run_case loop-same-saw 1 loop-budget \
  "sed -i.bak 's/SAW: 302 → \/login/SAW: 302 → \/dashboard/' .agent/tasks/T-001/runs.md; printf '\n### N2 · attempt 3\nSAW: 302 → /dashboard\n' >> .agent/tasks/T-001/runs.md"
run_case loop-blocked-ok 0 "" \
  "for k in 3 4; do printf '\n### N2 · attempt %s\nSAW: same\n' \$k >> .agent/tasks/T-001/runs.md; done; sed -i.bak 's/| T2 | frozen |/| T2 | blocked |/' .agent/tasks/T-001/graph.md"
run_case unverified-missing 1 unverified \
  "sed -i.bak '/^- R2/d' .agent/tasks/T-001/summary.md"
run_case unverified-accepted-unapproved 1 unverified \
  "sed -i.bak 's/accepted A-0005/accepted A-0009/' .agent/tasks/T-001/contract.md"
run_case unverified-none-ok 0 "" \
  "sed -i.bak '/^unverified:/,\$d' .agent/tasks/T-001/contract.md; sed -i.bak '/^## Unverified/,\$d' .agent/tasks/T-001/summary.md"
run_case no-summary-skipped 0 "" \
  "rm .agent/tasks/T-001/summary.md"

# --- older records: track: product, brief.md, no phase: ----------------------
# turn the good fixture into a finished product-track task that satisfies every rule
PRODUCT="sed -i.bak 's/^undo_tier: T3/undo_tier: T3\\
track: product/' .agent/tasks/T-001/contract.md
printf 'problem: the list overwhelms\\nsuccess: opens per visit rise, read on 2027-02-01\\n' > .agent/tasks/T-001/brief.md
printf -- '- [F1] list · default · frame: 12:34 · states: default, dark\\n- [F2] list · empty · frame: 12:40 · states: empty\\n' > .agent/tasks/T-001/design.md
echo ok > .agent/evidence/T-001/f1-parity.png; echo ok > .agent/evidence/T-001/f2-parity.png
printf -- '- [x] F1 — evidence: evidence/T-001/f1-parity.png\\n- [x] F2 — evidence: evidence/T-001/f2-parity.png\\n' >> .agent/tasks/T-001/summary.md
printf '\\n## A-0006 · T-001 · status: approved (2026-12-03)\\nRequest: direction B\\nGate: direction\\n\\n## A-0007 · T-001 · status: approved\\nRequest: design frames\\nGate: design\\nFrames: F1, F2\\n' >> .agent/APPROVALS.md"
WAIVE="printf '\\n## A-0008 · T-001 · status: approved\\nRequest: copy fix, skip the product track\\nGate: waiver\\n' >> .agent/APPROVALS.md; echo 'stage_waiver: A-0008' >> .agent/tasks/T-001/contract.md"
NOGATES="sed -i.bak '/^Gate: d/d' .agent/APPROVALS.md"
run_case product-good 0 "" "$PRODUCT"
run_case product-code-track-ignored 0 "" \
  "$PRODUCT; sed -i.bak 's/^track: product/track: code/' .agent/tasks/T-001/contract.md; rm .agent/tasks/T-001/brief.md .agent/tasks/T-001/design.md"
run_case track-unknown 1 stage-gate \
  "$PRODUCT; sed -i.bak 's/^track: product/track: design/' .agent/tasks/T-001/contract.md"
run_case track-case-insensitive 1 stage-gate \
  "$PRODUCT; sed -i.bak 's/^track: product/track: Product/' .agent/tasks/T-001/contract.md; $NOGATES"
run_case track-backticked 1 stage-gate \
  "$PRODUCT; sed -i.bak 's/^track: product/Track : \`product\`/' .agent/tasks/T-001/contract.md; $NOGATES"
run_case track-two-values 1 stage-gate \
  "$PRODUCT; sed -i.bak 's/^track: product/track: code|product/' .agent/tasks/T-001/contract.md"
run_case track-placeholder-is-code 0 "" \
  "$PRODUCT; sed -i.bak 's/^track: product/track: <code | product>/' .agent/tasks/T-001/contract.md; $NOGATES; rm .agent/tasks/T-001/brief.md"
run_case gate-placeholder-line 1 stage-gate \
  "$PRODUCT; $NOGATES; printf '\\n## A-0009 · T-001 · status: approved\\nRequest: other\\nGate: <product track only: direction | design | waiver>\\nFrames: F1, F2\\n' >> .agent/APPROVALS.md"
run_case gate-prose 1 stage-gate \
  "$PRODUCT; sed -i.bak '/A-0006/s/status: approved.*/status: pending/; s/^Gate: design/Gate: design (direction is still pending)/' .agent/APPROVALS.md"
run_case gate-two-on-one-line-ok 0 "" \
  "$PRODUCT; sed -i.bak 's/^Gate: direction/Gate: none-here/; s/^Gate: design/Gate: \`direction\`, \`design\`/' .agent/APPROVALS.md; sed -i.bak '/^Gate: none-here/d' .agent/APPROVALS.md"
run_case stage-role-bold 1 stage-gate \
  "$PRODUCT; $NOGATES; rm .agent/tasks/T-001/summary.md; sed -i.bak 's/| implementer | T2 | frozen |/| **implementer** | T2 | running |/' .agent/tasks/T-001/graph.md"
run_case stage-design-pending 1 stage-gate \
  "$PRODUCT; sed -i.bak '/A-0007/s/status: approved/status: pending/' .agent/APPROVALS.md"
run_case stage-direction-missing 1 stage-gate \
  "$PRODUCT; sed -i.bak 's/^Gate: direction/Gate: other/' .agent/APPROVALS.md"
run_case stage-other-task-gate 1 stage-gate \
  "$PRODUCT; sed -i.bak 's/A-0007 · T-001/A-0007 · T-002/' .agent/APPROVALS.md"
run_case stage-no-graph-finished 1 stage-gate \
  "$PRODUCT; $NOGATES; rm .agent/tasks/T-001/graph.md"
run_case stage-role-variant 1 stage-gate \
  "$PRODUCT; $NOGATES; rm .agent/tasks/T-001/summary.md; sed -i.bak 's/| implementer | T2 | frozen |/| Implementer (ui) | T2 | done |/' .agent/tasks/T-001/graph.md"
run_case stage-pending-code-ok 0 "" \
  "$PRODUCT; $NOGATES; rm .agent/tasks/T-001/summary.md; sed -i.bak 's/| implementer | T[12] | frozen |/| implementer | T1 | pending |/' .agent/tasks/T-001/graph.md"
run_case stage-waived-ok 0 "" \
  "$PRODUCT; $NOGATES; $WAIVE; rm .agent/tasks/T-001/design.md .agent/tasks/T-001/brief.md"
run_case stage-waiver-unapproved 1 stage-gate \
  "$PRODUCT; $WAIVE; sed -i.bak '/A-0008/s/status: approved/status: pending/' .agent/APPROVALS.md"
run_case stage-waiver-not-a-waiver 1 stage-gate \
  "$PRODUCT; echo 'stage_waiver: A-0006' >> .agent/tasks/T-001/contract.md"
run_case stage-waiver-other-task 1 stage-gate \
  "$PRODUCT; $WAIVE; sed -i.bak 's/A-0008 · T-001/A-0008 · T-777/' .agent/APPROVALS.md"
run_case design-no-brief 1 design-record \
  "$PRODUCT; rm .agent/tasks/T-001/brief.md"
run_case design-no-success 1 design-record \
  "$PRODUCT; sed -i.bak '/^success:/d' .agent/tasks/T-001/brief.md"
run_case design-no-measure-item 1 design-record \
  "$PRODUCT; sed -i.bak '/^- \[R[0-9]\]/d' .agent/tasks/T-001/contract.md; sed -i.bak '/^- R[0-9]/d' .agent/tasks/T-001/summary.md"
run_case design-no-frames 1 design-record \
  "$PRODUCT; rm .agent/tasks/T-001/design.md"
run_case design-frame-unchecked 1 design-record \
  "$PRODUCT; sed -i.bak 's/- \[x\] F2/- [ ] F2/' .agent/tasks/T-001/summary.md"
run_case design-frame-evidence-absent 1 design-record \
  "$PRODUCT; rm .agent/evidence/T-001/f2-parity.png"
run_case design-frame-not-approved 1 design-record \
  "$PRODUCT; sed -i.bak 's/^Frames: F1, F2/Frames: F1/' .agent/APPROVALS.md"

# --- phases ------------------------------------------------------------------
# the same finished task written with kind: and phase: (plan.md, Integrated:)
PHASED="$PRODUCT
rm .agent/check.conf
sed -i.bak 's/^track: product/kind: visible\\
phase: done/' .agent/tasks/T-001/contract.md
sed -i.bak 's/^Gate: direction\$/&\\
Answer: go with B (2026-12-03)/; s/^Gate: design\$/&\\
Answer: approved as drawn (2026-12-04)/' .agent/APPROVALS.md
mv .agent/tasks/T-001/brief.md .agent/tasks/T-001/plan.md
echo 'Integrated: 2026-12-04 · page Screens / List · maps: design/SCREENS.md' >> .agent/tasks/T-001/design.md"
SETPHASE() { printf "sed -i.bak 's/^phase: done/phase: %s/' .agent/tasks/T-001/contract.md" "$1"; }
NOSUMMARY="rm .agent/tasks/T-001/summary.md"
NODESIGNGATE="sed -i.bak '/A-0007/s/status: approved/status: pending/' .agent/APPROVALS.md"
NODIRGATE="sed -i.bak '/A-0006/s/status: approved.*/status: pending/' .agent/APPROVALS.md"
NOGRAPH="rm .agent/tasks/T-001/graph.md .agent/tasks/T-001/runs.md"
run_case phase-done-good 0 "" "$PHASED"
run_case phase-brief-still-read 0 "" \
  "$PHASED; mv .agent/tasks/T-001/plan.md .agent/tasks/T-001/brief.md"
run_case phase-track-and-kind-agree 0 "" \
  "$PHASED; echo 'track: product' >> .agent/tasks/T-001/contract.md"
run_case phase-track-and-kind-differ 1 phase-order \
  "$PHASED; echo 'track: code' >> .agent/tasks/T-001/contract.md"
run_case phase-kind-unknown 1 phase-order \
  "$PHASED; sed -i.bak 's/^kind: visible/kind: screen/' .agent/tasks/T-001/contract.md"
run_case phase-value-unknown 1 phase-order \
  "$PHASED; $(SETPHASE code)"
run_case phase-without-kind 1 phase-order \
  "$PHASED; sed -i.bak '/^kind: /d' .agent/tasks/T-001/contract.md"
run_case phase-kind-without-phase 1 phase-order \
  "$PHASED; sed -i.bak '/^phase: /d' .agent/tasks/T-001/contract.md"
run_case phase-placeholders-legacy-ok 0 "" \
  "$PHASED; echo 'legacy_through: T-001' > .agent/check.conf; sed -i.bak 's/^kind: visible/kind: <visible | invisible>/; s/^phase: done/phase: <plan | design | build | done>/' .agent/tasks/T-001/contract.md; echo 'track: product' >> .agent/tasks/T-001/contract.md"
run_case phase-plan-ok 0 "" \
  "$PHASED; $(SETPHASE plan); $NOSUMMARY; $NOGRAPH; $NODIRGATE; $NODESIGNGATE; rm .agent/tasks/T-001/design.md .agent/tasks/T-001/plan.md"
run_case phase-design-ok 0 "" \
  "$PHASED; $(SETPHASE design); $NOSUMMARY; $NOGRAPH; $NODESIGNGATE; rm .agent/tasks/T-001/design.md"
run_case phase-design-before-direction 1 phase-order \
  "$PHASED; $(SETPHASE design); $NOSUMMARY; $NOGRAPH; $NODIRGATE; $NODESIGNGATE"
run_case phase-design-no-plan 1 design-record \
  "$PHASED; $(SETPHASE design); $NOSUMMARY; $NOGRAPH; $NODESIGNGATE; rm .agent/tasks/T-001/plan.md"
run_case phase-design-plan-success-placeholder 1 design-record \
  "$PHASED; $(SETPHASE design); $NOSUMMARY; $NOGRAPH; $NODESIGNGATE; sed -i.bak 's/^success:.*/success: <the number>/' .agent/tasks/T-001/plan.md"
run_case phase-design-code-started 1 stage-gate \
  "$PHASED; $(SETPHASE design); $NOSUMMARY"
run_case phase-build-ok 0 "" \
  "$PHASED; $(SETPHASE build); $NOSUMMARY"
run_case phase-build-before-design-gate 1 phase-order \
  "$PHASED; $(SETPHASE build); $NOSUMMARY; $NOGRAPH; $NODESIGNGATE"
run_case phase-build-not-integrated 1 design-integrated \
  "$PHASED; $(SETPHASE build); $NOSUMMARY; sed -i.bak '/^Integrated:/d' .agent/tasks/T-001/design.md"
run_case phase-build-integrated-placeholder 1 design-integrated \
  "$PHASED; $(SETPHASE build); $NOSUMMARY; sed -i.bak 's/^Integrated:.*/Integrated: <YYYY-MM-DD> · <where>/' .agent/tasks/T-001/design.md"
run_case phase-build-frame-not-approved 1 design-record \
  "$PHASED; $(SETPHASE build); $NOSUMMARY; sed -i.bak 's/^Frames: F1, F2/Frames: F1/' .agent/APPROVALS.md"
run_case phase-build-no-done-when 1 phase-order \
  "$PHASED; $(SETPHASE build); $NOSUMMARY; sed -i.bak '/^- \[DW/d' .agent/tasks/T-001/contract.md"
run_case phase-build-done-when-placeholder 1 phase-order \
  "$PHASED; $(SETPHASE build); $NOSUMMARY; sed -i.bak 's/^- \[DW\([0-9]\)\].*/- [DW\1] <deterministic check>/' .agent/tasks/T-001/contract.md"
run_case phase-build-role-builder 1 stage-gate \
  "$PHASED; $(SETPHASE plan); $NOSUMMARY; sed -i.bak 's/| implementer | T2 | frozen |/| builder | T2 | running |/; s/| implementer | T1 | frozen |/| scout | T1 | frozen |/' .agent/tasks/T-001/graph.md"
run_case phase-summary-but-not-done 1 phase-order \
  "$PHASED; $(SETPHASE build)"
run_case phase-done-without-summary 1 phase-order \
  "$PHASED; $NOSUMMARY"
run_case phase-done-not-integrated 1 design-integrated \
  "$PHASED; sed -i.bak '/^Integrated:/d' .agent/tasks/T-001/design.md"
run_case phase-invisible-done-ok 0 "" \
  "printf 'kind: invisible\\nphase: done\\n' >> .agent/tasks/T-001/contract.md"
run_case phase-invisible-build-ok 0 "" \
  "printf 'kind: invisible\\nphase: build\\n' >> .agent/tasks/T-001/contract.md; $NOSUMMARY"
run_case phase-invisible-in-plan 1 phase-order \
  "printf 'kind: invisible\\nphase: plan\\n' >> .agent/tasks/T-001/contract.md; $NOSUMMARY; $NOGRAPH"
WAIVES() { printf "printf '\\\\n## A-0008 · T-001 · status: approved\\\\nRequest: skip a phase\\\\nGate: waiver\\\\nWaives: %s\\\\nAnswer: skip it (2026-12-03)\\\\n' >> .agent/APPROVALS.md; echo 'waiver: A-0008' >> .agent/tasks/T-001/contract.md" "$1"; }
run_case waiver-plan-only-ok 0 "" \
  "$PHASED; $(WAIVES plan); $NODIRGATE; rm .agent/tasks/T-001/plan.md; sed -i.bak '/^- \[R[0-9]\]/d' .agent/tasks/T-001/contract.md; sed -i.bak '/^- R[0-9]/d' .agent/tasks/T-001/summary.md"
run_case waiver-plan-only-still-needs-design 1 phase-order \
  "$PHASED; $(WAIVES plan); $NODIRGATE; $NODESIGNGATE"
run_case waiver-design-only-ok 0 "" \
  "$PHASED; $(WAIVES design); $NODESIGNGATE; rm .agent/tasks/T-001/design.md"
run_case waiver-design-only-still-needs-direction 1 phase-order \
  "$PHASED; $(WAIVES design); $NODIRGATE"
run_case waiver-all-ok 0 "" \
  "$PHASED; $(WAIVES 'plan, design'); $NODIRGATE; $NODESIGNGATE; rm .agent/tasks/T-001/design.md .agent/tasks/T-001/plan.md"
run_case waiver-unknown-phase 1 stage-gate \
  "$PHASED; $(WAIVES build)"

# --- the cutoff for older records (legacy_through) ----------------------------
NEWER() { printf "mkdir -p .agent/tasks/T-002; printf '%s' > .agent/tasks/T-002/contract.md" "$1"; }
run_case legacy-newer-task-template-unfilled 1 phase-order \
  "$(NEWER 'goal: <one sentence>\nkind: <visible | invisible>\nphase: <plan | design | build | done>\ndone_when:\n- [DW1] <check>\n')"
run_case legacy-newer-task-bare-contract 1 phase-order \
  "$(NEWER 'goal: fix\ndone_when:\n- [DW1] tests pass\n')"
run_case legacy-newer-task-list-item-fields 1 phase-order \
  "$(NEWER 'goal: fix\n- kind: visible\n- phase: build\ndone_when:\n- [DW1] tests pass\n')"
run_case legacy-newer-task-no-contract 1 phase-order \
  "mkdir -p .agent/tasks/T-002; echo 'problem: x' > .agent/tasks/T-002/plan.md"
run_case legacy-newer-task-track-only 1 phase-order \
  "$(NEWER 'goal: fix\ntrack: code\ndone_when:\n- [DW1] tests pass\n')"
run_case legacy-newer-task-valid-ok 0 "" \
  "$(NEWER 'goal: fix\nkind: invisible\nphase: build\ndone_when:\n- [DW1] tests pass\n')"
run_case legacy-no-cutoff-means-none 1 phase-order \
  "rm .agent/check.conf"
run_case legacy-cutoff-below-task 1 phase-order \
  "echo 'legacy_through: T-000' > .agent/check.conf"
run_case legacy-cutoff-above-task-ok 0 "" \
  "echo 'legacy_through: T-017' > .agent/check.conf"

# --- approvals: the waiver names its phase, the gate keeps the owner's answer, dated statuses ---
run_case waiver-without-waives-waives-nothing 1 phase-order \
  "$PHASED; printf '\\n## A-0008 · T-001 · status: approved\\nRequest: skip\\nGate: waiver\\nAnswer: skip it (2026-12-03)\\n' >> .agent/APPROVALS.md; echo 'waiver: A-0008' >> .agent/tasks/T-001/contract.md; $NODIRGATE; $NODESIGNGATE"
run_case waiver-without-waives-legacy-ok 0 "" \
  "$PRODUCT; $NOGATES; $WAIVE; rm .agent/tasks/T-001/design.md .agent/tasks/T-001/brief.md"
run_case gate-without-answer 1 phase-order \
  "$PHASED; sed -i.bak '/^Answer: go with B/d' .agent/APPROVALS.md"
run_case gate-answer-placeholder 1 phase-order \
  "$PHASED; sed -i.bak 's/^Answer: go with B.*/Answer: <the owner'\\''s words>/' .agent/APPROVALS.md"
run_case gate-pending-needs-no-answer-ok 0 "" \
  "$PHASED; $(SETPHASE plan); $NOSUMMARY; $NOGRAPH; $NODIRGATE; $NODESIGNGATE; rm .agent/tasks/T-001/design.md; sed -i.bak '/^Answer:/d' .agent/APPROVALS.md"
run_case gate-answer-not-needed-on-older-record-ok 0 "" "$PRODUCT"
run_case t3-approved-with-date-ok 0 "" \
  "sed -i.bak '/A-0001/s/status: approved/status: approved (2026-12-02)/' .agent/APPROVALS.md"
run_case pending-gate-with-date 1 pending-gate \
  "printf '\\n## A-0002 · T-001 · status: pending (asked 2026-12-02)\\nRequest: x\\nNodes: N2, N4\\n' >> .agent/APPROVALS.md"

# UI paths: a git repo whose working tree changes under src/ui
GITREPO="git init -q . && git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
mkdir -p src/ui && echo 'new screen' > src/ui/list.txt && echo 'ui_paths: src/ui' >> .agent/check.conf"
INPLAN="$PHASED; $(SETPHASE plan); $NOSUMMARY; $NOGRAPH; $NODIRGATE; $NODESIGNGATE; rm .agent/tasks/T-001/design.md"
if command -v git >/dev/null 2>&1; then
  run_case ui-changed-in-plan 1 stage-gate "$INPLAN; $GITREPO"
  run_case ui-changed-in-design 1 stage-gate \
    "$PHASED; $(SETPHASE design); $NOSUMMARY; $NOGRAPH; $NODESIGNGATE; $GITREPO"
  run_case ui-change-was-there-at-open-ok 0 "" \
    "$INPLAN; $GITREPO; '$CHECK' -u > .agent/tasks/T-001/ui-base.txt"
  run_case ui-changed-after-open 1 stage-gate \
    "$INPLAN; $GITREPO; '$CHECK' -u > .agent/tasks/T-001/ui-base.txt; echo 'edited' >> src/ui/list.txt"
  run_case ui-other-paths-ok 0 "" \
    "$INPLAN; $GITREPO; mv src/ui src/lib"
  run_case ui-not-configured-ok 0 "" \
    "$INPLAN; $GITREPO; rm .agent/check.conf"
  # another task finished its own UI change and nothing is committed: the plan task is not blamed for it
  OTHERDONE="mkdir -p .agent/tasks/T-002 .agent/evidence/T-002; echo ok > .agent/evidence/T-002/dw1.log
printf 'goal: fix\\nkind: invisible\\nphase: done\\ndone_when:\\n- [DW1] tests pass\\n' > .agent/tasks/T-002/contract.md
printf -- '- [x] DW1 — evidence: evidence/T-002/dw1.log\\n' > .agent/tasks/T-002/summary.md"
  run_case ui-other-task-done-ok 0 "" \
    "$INPLAN; $GITREPO; $OTHERDONE; '$CHECK' -u > .agent/tasks/T-002/ui-done.txt"
  run_case ui-own-edit-after-other-done 1 stage-gate \
    "$INPLAN; $GITREPO; $OTHERDONE; '$CHECK' -u > .agent/tasks/T-002/ui-done.txt; echo 'for the plan task' > src/ui/new.txt"
  run_case ui-own-edit-of-done-file 1 stage-gate \
    "$INPLAN; $GITREPO; $OTHERDONE; '$CHECK' -u > .agent/tasks/T-002/ui-done.txt; echo 'more' >> src/ui/list.txt"
  run_case ui-done-needs-record 1 stage-gate \
    "$INPLAN; $GITREPO; '$CHECK' -u > .agent/tasks/T-001/ui-base.txt; $OTHERDONE"
  run_case ui-rebase-with-reason-ok 0 "" \
    "$INPLAN; $GITREPO; '$CHECK' --rebase-ui T-001 --reason 'typo fixed without a task' >/dev/null; grep -q '^# rebased .*typo fixed' .agent/tasks/T-001/ui-base.txt"
  run_case ui-rebase-then-own-edit 1 stage-gate \
    "$INPLAN; $GITREPO; '$CHECK' -b T-001 -r 'merge from main' >/dev/null; echo 'edited' >> src/ui/list.txt"
  run_case ui-rebase-needs-reason 1 stage-gate \
    "$INPLAN; $GITREPO; '$CHECK' --rebase-ui T-001 >/dev/null 2>&1; '$CHECK' --rebase-ui T-001 --reason ' ' >/dev/null 2>&1; true"
  run_case ui-newer-task-without-phase-is-not-build 1 stage-gate \
    "$INPLAN; $GITREPO; mkdir .agent/tasks/T-002; printf 'goal: fix\\ndone_when:\\n- [DW1] tests pass\\n' > .agent/tasks/T-002/contract.md"
  run_case ui-another-task-in-build-ok 0 "" \
    "$INPLAN; $GITREPO; mkdir .agent/tasks/T-002; printf 'goal: fix\\nkind: invisible\\nphase: build\\ndone_when:\\n- [DW1] tests pass\\n' > .agent/tasks/T-002/contract.md"
  run_case ui-in-build-ok 0 "" \
    "$PHASED; $(SETPHASE build); $NOSUMMARY; $GITREPO"
else
  echo "skip ui-* (no git)"
fi

# .agent/ below the top of the git work tree (a project inside a monorepo)
if command -v git >/dev/null 2>&1; then
  d="$TMP/mono/app"; mkdir -p "$d/src/ui"; make_good "$d"; git init -q "$TMP/mono"
  echo 'new screen' > "$d/src/ui/list.txt"; echo 'ui_paths: src/ui' >> "$d/.agent/check.conf"
  out="$(cd "$d" && "$CHECK" -u 2>&1)"
  if printf '%s\n' "$out" | grep -Eq '^[0-9a-f]{40} app/src/ui/list\.txt$'; then pass=$((pass+1)); echo "ok   ui-agent-dir-below-toplevel"
  else fail=$((fail+1)); echo "FAIL ui-agent-dir-below-toplevel"; indent "$out"; fi
fi

# new-task.sh
d="$TMP/newtask"; mkdir -p "$d"; make_good "$d"
out="$(cd "$d" && "$NEWTASK" --visible list shows one book 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = "T-002" ] &&
  grep -q '^phase: plan$' "$d/.agent/tasks/T-002/contract.md" && [ -f "$d/.agent/tasks/T-002/plan.md" ] &&
  (cd "$d" && "$CHECK" >/dev/null 2>&1); then pass=$((pass+1)); echo "ok   new-task-visible"
else fail=$((fail+1)); echo "FAIL new-task-visible"; indent "$out"; fi
out="$(cd "$d" && "$NEWTASK" --invisible fix the crash 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = "T-003" ] &&
  grep -q '^phase: build$' "$d/.agent/tasks/T-003/contract.md" && [ -f "$d/.agent/tasks/T-003/graph.md" ] &&
  (cd "$d" && "$CHECK" T-003 2>&1 | grep -q '\[phase-order\]'); then pass=$((pass+1)); echo "ok   new-task-invisible-needs-done-when"
else fail=$((fail+1)); echo "FAIL new-task-invisible-needs-done-when"; indent "$out"; fi
mkdir -p "$d/.agent/evidence/T-007"
out="$(cd "$d" && "$NEWTASK" --invisible after a stray evidence folder 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = "T-008" ]; then pass=$((pass+1)); echo "ok   new-task-counts-evidence-folders"
else fail=$((fail+1)); echo "FAIL new-task-counts-evidence-folders"; indent "$out"; fi
out="$(cd "$d" && "$NEWTASK" --visible --waive plan,design A-0042 fix one label 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = "T-009" ] &&
  grep -q '^phase: build$' "$d/.agent/tasks/T-009/contract.md" && grep -q '^waiver: A-0042$' "$d/.agent/tasks/T-009/contract.md" &&
  (cd "$d" && "$CHECK" T-009 2>&1 | grep -q 'A-0042 is not an approved approval'); then pass=$((pass+1)); echo "ok   new-task-waive-needs-the-approval"
else fail=$((fail+1)); echo "FAIL new-task-waive-needs-the-approval"; indent "$out"; fi
out="$(cd "$d" && "$NEWTASK" --visible --waive plan A-0043 reuse a settled direction 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && grep -q '^phase: design$' "$d/.agent/tasks/T-010/contract.md" && [ ! -f "$d/.agent/tasks/T-010/plan.md" ]; then pass=$((pass+1)); echo "ok   new-task-waive-plan-starts-in-design"
else fail=$((fail+1)); echo "FAIL new-task-waive-plan-starts-in-design"; indent "$out"; fi
(cd "$d" && "$NEWTASK" --invisible --waive plan A-0044 nothing to waive >/dev/null 2>&1); rc=$?; if [ "$rc" -eq 2 ]; then pass=$((pass+1)); echo "ok   new-task-waive-only-visible"; else fail=$((fail+1)); echo "FAIL new-task-waive-only-visible"; fi
# starters running at once never share an id (six at a time, five rounds: one pair seldom collides)
ok=1; out=""
for round in 1 2 3 4 5; do
  ( cd "$d" || exit 1
    for k in 1 2 3 4 5 6; do "$NEWTASK" --invisible "race $round-$k" > "$TMP/race-$round-$k.out" 2>&1 & done
    wait )
  for k in 1 2 3 4 5 6; do
    n="$(grep -l "race $round-$k\$" "$d"/.agent/tasks/T-*/contract.md 2>/dev/null | wc -l | tr -d ' ')"
    id="$(tail -n 1 "$TMP/race-$round-$k.out")"
    if [ "$n" != 1 ] || ! grep -q "race $round-$k\$" "$d/.agent/tasks/$id/contract.md" 2>/dev/null; then
      ok=0; out="$out
race $round-$k: printed '$id', found in $n contract(s)"
    fi
  done
done
if [ "$ok" -eq 1 ]; then pass=$((pass+1)); echo "ok   new-task-parallel-ids-differ"
else fail=$((fail+1)); echo "FAIL new-task-parallel-ids-differ"; indent "$out"; indent "$(grep -H '^# T-' "$d"/.agent/tasks/T-*/contract.md)"; fi
(cd "$d" && "$NEWTASK" no kind given >/dev/null 2>&1); rc=$?; if [ "$rc" -eq 2 ]; then pass=$((pass+1)); echo "ok   new-task-needs-kind"; else fail=$((fail+1)); echo "FAIL new-task-needs-kind"; fi

# usage errors
d="$TMP/usage"; mkdir -p "$d"
(cd "$d" && "$CHECK" >/dev/null 2>&1); rc=$?; if [ "$rc" -eq 2 ]; then pass=$((pass+1)); echo "ok   no-agent-dir"; else fail=$((fail+1)); echo "FAIL no-agent-dir"; fi
make_good "$d"
(cd "$d" && "$CHECK" T-999 >/dev/null 2>&1); rc=$?; if [ "$rc" -eq 2 ]; then pass=$((pass+1)); echo "ok   unknown-task"; else fail=$((fail+1)); echo "FAIL unknown-task"; fi
(cd "$d" && "$CHECK" T-001 >/dev/null 2>&1); rc=$?; if [ "$rc" -eq 0 ]; then pass=$((pass+1)); echo "ok   explicit-task"; else fail=$((fail+1)); echo "FAIL explicit-task"; fi
(cd "$TMP" && "$CHECK" -d "$d/.agent" T-001 >/dev/null 2>&1); rc=$?; if [ "$rc" -eq 0 ]; then pass=$((pass+1)); echo "ok   dir-flag"; else fail=$((fail+1)); echo "FAIL dir-flag"; fi

echo "---"; echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
