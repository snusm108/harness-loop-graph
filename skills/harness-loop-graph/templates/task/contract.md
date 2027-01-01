# <T-###> · <short title>
goal: <one sentence>
kind: <visible | invisible — visible when users will see the change: it starts at plan>
phase: <plan | design | build | done — the task's state; change it only when the phase's exit gate is met>
waiver: <delete this line unless the owner skipped a phase for this task (a one-line visible change): the approval id, A-####, whose entry has 'Gate: waiver', 'Waives: plan, design' and the owner's 'Answer:'. The task then starts in the first phase left (both waived: build)>
inputs: <issue or request verbatim with its date, related files, logs; visible: plan.md, design.md>
output: <a reviewable artifact: PR, document, script>
constraints: <what is forbidden; fence = paths that may be edited>
assumptions: <where the request could be read two ways and which reading was taken (D-####)>
done_when:
- [DW1] <deterministic check: `command` exits 0 / test name passes>
- [DW2] <deterministic check: screenshot condition, API response, measured number; visible: one parity check per frame>
undo_tier: <T1|T2|T3 — the highest tier of any node in the task>
unverified:
- [R1] <what only the real environment can show; visible: the success measure from plan.md> · how: <the check to run there> · status: open
