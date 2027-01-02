# From a question to a reviewed change

Inspired by [Matt Pocock’s interview with David Ondrej](https://www.youtube.com/watch?v=nQwJVHCtDDY). These original procedures use dai workflow files. Choose each one explicitly. They require no plugin installation. Run commands at the repository root with the updated CLI and resolved Dart dependencies.

## Try it without a model

```sh
dart agent.dart workflow plan examples/pocock/code-review.json
dart agent.dart delivery next examples/pocock/queue.json
dart test/delivery/test_delivery.dart
dart test/delivery/test_pocock.dart
```

The last check uses loopback HTTP fixtures. The sample picks save before empty. Retry has higher priority but depends on approval of save.

## Plan with a human in the loop

Workflow runs send the supplied text (up to 64 KiB) and declared intermediate outputs to the configured Ollama endpoint. Use a trusted endpoint. Remove secrets and personal data. Each run starts fresh. Review outputs as untrusted drafts.

```sh
work=$(mktemp -d)
run_stage() {
  dart agent.dart workflow run "examples/pocock/$1.json" --stdin --max-requests "${2:-1}"
}
printf '%s\n' 'Let people retry a failed note save without duplicates.' > "$work/brief"
run_stage grill-me < "$work/brief"
```

Append each question, decision and relevant repository facts to the brief. Repeat until the owner confirms the scope. For example, decide whether two fast taps count as one retry. Preserve this decision as an observable criterion. The model cannot see the checkout.

```sh
run_stage write-a-prd < "$work/brief" > "$work/prd"
cat "$work/prd"
```

Edit the PRD and resolve blockers before proceeding. Check the generated draft against every approved criterion.

```sh
run_stage prd-to-issues < "$work/prd" > "$work/draft.json"
cat "$work/draft.json"
```

Once reviewed, initialize a new file in this fresh directory. Init rejects malformed queues and prefilled events. If a model returns Markdown or invalid JSON, correct the draft and repeat validation. Never use a model draft directly as an existing state file.

```sh
dart agent.dart delivery init "$work/draft.json" > "$work/state.json" &&
  dart agent.dart delivery next "$work/state.json"
```

For example-driven planning and Software Factory orders, use the [PRP workflow](prp.md) instead of the direct PRD-to-issues step.

## Optional autonomous execution

After validating the queue, follow [autonomous delivery](autonomous.md) to delegate the test, implementation, cleanup and review. Use the manual instructions below when you want to run individual steps yourself.

## Implement one slice

Use [delivery record](delivery.md) with the same work directory and your own IDs. Copy just the record_delivery function from that example. Keep the queue under human control. For guidance, write the relevant source excerpts and actual failing or passing output to a private file named context in the work directory.

```sh
dart agent.dart delivery next "$work/state.json" > "$work/current" &&
  cat "$work/current" "$work/context" | run_stage tdd
```

Apply changes in a separate checkout or editor. Run the focused test before and after the smallest fix, then rerun after cleanup. Record each result separately. These workflows generate advice only. They never execute tests, edit files, claim jobs or open GitHub issues.

For Flutter projects, substitute one of these stages for tdd when useful.

| Stage | Supply |
| --- | --- |
| flutter-clean-architecture | One feature path and its interfaces |
| flutter-riverpod | Provider code, consumers, package version |
| flutter-test-suite | Acceptance criteria, widgets, existing tests |
| flutter-performance | Device, build mode, measured traces |
| improve-codebase-architecture | Repeated defects and module boundaries |

## Review and prevent recurrence

Prepare a redacted review packet containing the current issue, revision, diff and actual test logs. Keep it within the input limit. Use an independent reviewer to check the original evidence.

```sh
run_stage code-review 3 < "$work/review-packet" > "$work/advice"
```

Two fresh conversations examine the same packet in parallel. A third receives both responses and the packet. All three use the configured model and can share blind spots. The reviewer records request-changes or pass. Reproduce a reported bug with a failing test and repeat the cycle. A separate human owner verifies the reviewed revision before recording approve. No automatic merge occurs.
