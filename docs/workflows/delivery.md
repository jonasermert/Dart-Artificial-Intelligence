# Local delivery queue

Run from the checkout after installing dependencies. Use a private working directory for real evidence. The queue is a single-writer handoff file. Each successful record prints a replacement snapshot to stdout. Never redirect into the input file.

```sh
work=$(mktemp -d)
cp examples/pocock/queue.json "$work/state.json"
record_delivery() {
  dart agent.dart delivery record "$work/state.json" "$@" > "$work/new.json" &&
    mv "$work/new.json" "$work/state.json"
}
dart agent.dart delivery next "$work/state.json"
record_delivery save start builder "Scope agreed in PRD section 2"
dart agent.dart delivery next "$work/state.json"
```

Record actual evidence for each action. The example uses fictional roles. Replace them with stable lowercase IDs.

| Action | Who | Evidence |
| --- | --- | --- |
| start | Implementer | Agreed scope and baseline |
| red | Same implementer | Failing test and observed reason |
| green | Same implementer | Minimal fix and passing result |
| refactor | Same implementer | Cleanup or reason to skip it and rerun result |
| request-changes or pass | Different reviewer | Findings or verified criteria with revision |
| approve | Separate release owner | Human sign-off on the reviewed revision |

A change request returns to red. Approval completes the local issue and unlocks dependents. It never merges code. Only a human should record approval. Actor labels and evidence are self-reported. The CLI checks order and distinct names, cannot authenticate actors or verify claims, and trusts the snapshot. Protect it from edits by agents. Start over if scope or reviewed code changes.

Schema 1 accepts 1–32 issues in a regular UTF-8 JSON file up to 64 KiB including events. See [the fixture](../../examples/pocock/queue.json). Use distinct earlier IDs in needs. Priority 1 comes first, ties follow file order. Next suggests one ready unfinished issue and includes its history. You may record another eligible issue explicitly. IDs and actors start with a lowercase ASCII letter followed by up to 39 lowercase letters, digits, underscores or hyphens. Keep evidence concise (max 2000 characters), avoid secrets in shell history and split large plans before starting. Run `dart test/delivery/test_delivery.dart` for offline checks.
