# Approvals

The human gate queue: the owner's two phase gates (direction, design) and
every T3 action. Agents add requests; a status becomes `approved` or
`rejected` only on the human's answer, which the orchestrator copies into
`Answer:` with its date. An agent never writes an approval the owner did not
give: the checker cannot tell, so nothing else would catch it. Batch requests and give each a recommendation, so
"all as recommended" is a complete answer. Entry format:

    ## A-<####> · <T-###> · status: <pending|approved|rejected|blocked>
    Request: <the exact action, e.g. run migration 0042 on the production DB>
    Recommend: <approve|reject>. <impact, with an evidence path>
    Alternative: <the other option>
    Undo: <how to reverse it, and whether that was verified>
    Nodes: <nodes waiting on this, e.g. N5>
    Continuing meanwhile: <independent nodes, e.g. N3, N4>
    Unverified: <contract R# items this depends on, or omit>
    Gate: <direction (end of plan) | design (end of design) | waiver (the owner skips a phase)>
    Frames: <with Gate: design, the frames being confirmed, e.g. F1, F2>
    Waives: <with Gate: waiver, the phase skipped: plan | design | plan, design — required, a waiver without it waives nothing>
    Answer: <the owner's words, verbatim, with the date — required once a Gate: approval is approved>

The heading has exactly three parts: the id, the task id alone (`T-003`), the
status. The status may carry a date: `status: approved (2027-01-02)`.

The two phase gates carry pictures: mockups for `Gate: direction`, frame
exports for `Gate: design`.

Use `blocked` when a loop gave up: attach what was tried and every dead end.
Write real entries below, unindented.
