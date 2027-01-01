# Model evaluation

Run from the source root. The CLI uses the standalone package by relative import so the root package and Docker dependency layer need no extra dependencies. The web app consumes it through a path dependency. Existing workflow and knowledge commands are independent.

## Local verification without inference

```sh
dart pub get
dart test/eval_check.dart
dart test/eval_transport_check.dart
(cd packages/dart_evals && dart pub get && dart run test/check.dart)
dart agent.dart eval --help
```

The transport check starts a local mock server, invokes the actual CLI and verifies isolated tool-free calls. These checks do not measure a model.

For a Dart SDK without the root Pub dependencies, run the shared evaluation
entry point directly. Omit the `eval` prefix in this form.

```sh
dart cli/eval_command.dart --help
dart test/eval_transport_check.dart --sdk-only
dart test/delivery/test_worker_runtime.dart
dart test/delivery/test_feature_runtime.dart
```

The SDK transport check runs generation and both gate exit codes in child
processes against a loopback server. The default transport check still starts
`agent.dart` to cover dispatch when dependencies are available. Both paths use
the same tool-free chat request, 55-second HTTP deadline and 64 KiB answer limit.
Incomplete replies and model tool calls fail validation.

## Run and compare

Use a private working directory outside the checkout for reports. Confirm DAI_OLLAMA_URL points to the intended server. Each trial sends one prompt to the selected Ollama model without tools, files or conversation history. This measures model responses, not autonomous tool execution.

```sh
umask 077
out=$(mktemp -d)
echo "$out"
suite=packages/dart_evals/example/cases.json
dart agent.dart eval run "$suite" --repeat 2 > "$out/base.json"
OLLAMA_MODEL=your-installed-model dart agent.dart eval run "$suite" --repeat 2 --record > "$out/current.json"
dart agent.dart eval compare "$out/base.json" "$out/current.json"
dart agent.dart eval replay "$out/current.json" > "$out/regraded.json"
```

Replace the example model name. Each 30-case run above makes 60 requests. Keep prompts, IDs, rubrics and repeats fixed for comparisons. Compare reports by pass rate for each ID. Check errors separately before interpreting a difference. A completed report can contain failures. Trial timeouts stop waiting after 60 seconds and do not guarantee server cancellation.

## Human calibration

For a blind review, start from an original, error-free held-out recording.
The SDK commands below also work as `dai eval` subcommands. The worksheet
contains prompts, references and answers. Store it privately.

```sh
dart cli/eval_command.dart blind "$out/held-out.json" > "$out/human.json"
```

Replace every human null with a boolean. True means acceptable and false
means defective. Do this before generating any judge verdicts. The next
command checks the source, IDs, attempt numbers and unchanged answer content
before sending the recorded trials to the judge. Reordering rows is safe.

```sh
OLLAMA_MODEL="$DAI_JUDGE_MODEL" dart cli/eval_command.dart review \
  "$out/held-out.json" "$out/human.json" > "$out/reviewed.json"
dart cli/eval_command.dart calibrate "$out/reviewed.json"
```

For [autonomous delivery](../workflows/autonomous.md#mandatory-publication-evaluation),
place baseline.json and reviewed.json in the configured DAI_EVAL_DIR and run
`dart cli/eval_command.dart preflight`. It validates local recordings, coverage,
agreement, configured model names and minimum evaluation capacity. It makes
no inference requests and grants no approval. Leave additional capacity for
workers, retries and every patch. A real publication repeats the validation.

The existing judge-first workflow remains available for inspecting verdicts.


Only record non-sensitive or redacted data. Recorded reports contain prompts, reference answers and raw model responses. Replay is offline. Judge sends these three fields for each generated answer to the configured endpoint and can make up to 1000 requests. Judge text is untrusted. Never execute it.

```sh
OLLAMA_MODEL=your-judge-model dart agent.dart eval judge "$out/current.json" > "$out/review.json"
```

Review the recorded answers independently by ID and attempt. Fill every human field in review.json with true for acceptable or false for defective. Keep judge decisions hidden during review. Use separate development and held-out examples. Refine the rubric on development mistakes and report held-out recall and specificity. Positive means defective.

```sh
dart agent.dart eval calibrate "$out/review.json"
```

## Flutter web

```sh
cd eval_dashboard
flutter pub get
dart tool/setup_sqlite.dart
flutter test
flutter run -d chrome --web-port 7357
```

Paste one report or a JSON array, then choose Import. Add more reports to compare each run against its chronological predecessor. Select a dated row and toggle Failures only to inspect affected IDs. SQLite stores summaries via IndexedDB under the browser profile and origin. Keep the original JSON files as a backup. Clearing site data or confirming Clear history deletes the local runs. Only import reports you trust and avoid copying sensitive recordings through shared clipboards.

## Compare models and enforce a staged gate

Record **both** runs with `eval run ... --record` in the private directory above.
Use identical IDs, rules, references and repeats. For a prompt experiment only,
append `--allow-prompt-change` to either command. Check changedPrompts and
confirm that the task still has the same meaning.

```sh
dart agent.dart eval benchmark "$out/base.json" "$out/current.json" 0.002 0.003
OLLAMA_MODEL=your-judge-model dart agent.dart eval gate \
  "$out/base.json" "$out/current.json" "$out/held-out-review.json"
```

Benchmark runs offline. The two example prices are your estimates per generation
attempt in the same currency. Totals include errors and exclude judging. They are
not metered token charges. Mean and nearest-rank p95 cover generation time only.

Create held-out-review.json with judge and independent human review on a separate
recording, as described above. Keep the judge model and rubric fixed. The gate
requires at least 30 distinct calibration IDs, both human classes and at least
80% agreement across trials. These defaults measure reviewer agreement. Inspect
defect recall separately. Source timestamps and model names catch accidental
reuse but cannot prove independence, model identity or dataset integrity.

The gate rechecks recorded grades, rejects baseline errors, regressions and any
failed candidate trial, and checks calibration before sending any answers.
Only then does the configured judge receive each candidate with its question and
reference, up to 1000 calls. Choose a different model from the candidate.
Any rejection fails the gate. Inspect blockers and rejected trial IDs locally.
Exit status is zero on acceptance and nonzero on rejection or invalid input.
A transport or verdict error stops the command. No raw answers or reasons are
printed in the gate summary. Standalone use is optional. [Autonomous publication](../workflows/autonomous.md#mandatory-publication-evaluation) requires this gate and a fresh patch verdict. Human approvals
and repository checks still apply.

## Add reviewed failures to a regression suite

Keep a separate discovery suite of new, sanitized tasks with verified references.
Record it with `run --record` and generate its review with `judge`. Independently
check each answer. For each defective response you want to keep, set
`"human": false` and add `"promote": true` to that label. A misleading answer
may have passed the deterministic check. Confirm the reference is correct and
the prompt and reference are safe to retain. Keep held-out calibration cases
separate.

```sh
dart agent.dart eval promote "$suite" "$out/discovery.json" "$out/discovery-review.json" \
  > "$out/expanded.json"
```

This offline command matches the source timestamp, ID, attempt and rule result.
It appends each approved task once, even across repeated trials. Duplicate IDs
or trimmed prompts, execution errors on selected trials, missing approval and
more than 1000 resulting cases cause an error. Use a fresh output path because
shell redirection truncates files. Inspect the resulting task list before adoption.
Only id, prompt, expected and rule are exported. No candidate, review or timing
data is copied. Rerun both models on the expanded suite for a new baseline.
