# Deliver a feature across multiple Dart files

Use one queue issue for a change that must land together. The planner selects and orders files within an operator-defined scope. One draft pull request contains the complete tested change. Separate queue issues still start at the pinned base, so use dependencies when a later issue needs the first one merged.

## Try a complete example

The [counter example](../../examples/feature) changes both the numeric count and its display label. A shared policy clamps the value to the limit from a read-only file. The regression checks cover negative values and overflow.

Run from the updated dai checkout after dependency setup. These commands do not publish anything.

```sh
dart test/delivery/test_feature_worker.dart
dart test/delivery/test_feature_runtime.dart
docker pull dart:3.14.4-sdk
dart test/delivery/test_feature_runtime.dart --docker
dart agent.dart doctor --json
dart test/delivery/test_feature_runtime.dart --docker --live
```

The default runtime test uses a throwaway Git repository and a loopback model fixture. It runs the shell staging logic with temporary paths and executes fixed Dart fixtures locally. Docker flags and GitHub responses are simulated. The Docker option runs the actual containers. The live option sends only the example to your configured model and requires Docker. It skips publication. Live model output can vary.

## Configure an assignment

Use [the configuration](../../examples/feature/config.json) and [the matching queue](../../examples/feature/queue.json) as templates. Replace the sample repository and use paths relative to the target Git root. Keep the two JSON files outside the checkout. The task key must match the issue ID. Use the plural fields below to opt into feature mode. Singular source and test remain available for existing jobs.

| Field | Role |
| --- | --- |
| sources | Writable production candidates, including any permitted new modules |
| tests | Writable regression candidates, including any permitted new test files |
| context | Optional read-only contracts, constants or neighboring code |
| create | Optional subset of sources and tests that must be absent at HEAD |
| command | Trusted argv for the complete suite, executed in a fresh container each time |
| redMarker | Distinct assertion text expected on the failing regression run |

The planner can select a subset of writable files. It must choose at least one source and one test. Selected files must change. Existing test lines must remain in order. A check command must work before the feature exists and exercise all added tests afterward. In this example the planner must arrange for check.dart to call the new label checks. A failure marker alone cannot prove coverage.

Use up to 24 distinct Dart paths including context. Existing files must be regular tracked files, mode 100644. Each file has an 18,000-byte budget measured as a JSON-encoded string. Simple paths up to 200 characters are accepted. Missing parent directories for new files are created inside the sandbox. Existing files, links and submodules cannot serve as new directories. For moves, deletions and dependency changes, use [automatic discovery](discovery.md).

## Run at the target Git root

Follow the [host setup and recovery guide](autonomous.md) for Docker, Ollama and GitHub authentication. The following examples assume the executable is on PATH and the private working directory is stored in the work shell variable.

```sh
dai delivery ready "$work/state.json"
dai delivery auto "$work/state.json" "$work/config.json" > "$work/candidates.json"
```

To run and publish automatically, use the following command. It starts a fresh run and may produce different output from a preview.

```sh
dai delivery auto "$work/state.json" "$work/config.json" --publish
```

## How the feature is checked

1. Check the original commit. A planner chooses paths, interfaces, test strategy and edit order. Set DAI_PLANNER_MODEL to override OLLAMA_MODEL for this step.
2. Write tests before production edits. A fresh container must fail with the configured marker. Freeze the tests for all implementation attempts.
3. Update source files in plan order. Each call sees its entire target and the latest peer versions. If the context exceeds the request budget, the runner shortens peer files and lists their names in partial. Oversized focused requests stop the run.
4. Run all changes together. Refine each source and rerun the complete suite. A failing run sends diagnostics back to the builder.
5. Review each changed test and source with its full before and after text. The integration reviewer sees the findings, run evidence and peer context. Set DAI_INTEGRATION_MODEL to select this reviewer. The other roles use the same environment variables as single-file delivery.
6. Only a passing integration review permits publication. The host adds all selected files to one Git tree and one commit. Human approval and merge remain separate. The queue stays at approve until a release owner records approval.

Budget for one planner call and one writer call per selected test. Each of up to three attempts can use two writer calls per source, one review per changed file and one integration review. The example uses 15 model calls on the first successful pass. Baseline, regression, implementation and final checks use separate containers. The checkout receives no generated files.
