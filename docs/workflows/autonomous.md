# Autonomous delivery to a draft pull request

Use the host CLI on macOS or Linux with Git, a local Docker daemon and a trusted Ollama endpoint. The minimal dai runtime container has no Git or Docker CLI. Each invocation processes all configured, unstarted, dependency-ready issues from the initial queue in priority order, sequentially. Each issue starts from the same committed HEAD. Use independent tasks or declare dependencies. The first failure stops the batch. Earlier successful publications remain recorded.

## Verify the installation

Run from the updated dai checkout. Use the regular Dart SDK and a local Docker context that can mount the system temporary directory.

```sh
dart pub get
dart test/delivery/test_delivery.dart
dart test/delivery/test_pocock.dart
dart test/delivery/test_autonomous.dart
dart test/delivery/test_delivery_gate.dart
dart test/delivery/test_worker_runtime.dart
docker pull dart:3.14.4-sdk
dart test/delivery/test_worker_runtime.dart --docker
dart agent.dart doctor --json
dart test/delivery/test_worker_runtime.dart --docker --live
```

The default smoke test uses a throwaway Git repository, fixed Dart fixtures, actual Dart processes, a loopback model server, and simulated Docker and GitHub calls. The Docker option exercises container isolation with fixed responses. The live option sends the synthetic counter example to the configured model and runs generated code only inside Docker. None of these checks contacts GitHub. Live results depend on model quality. Inspect the failed phase before retrying.

## Configure one small task

Compile from the dai checkout, then work at the root of your target Git project. Keep the queue, configuration and candidate output in a private directory outside the target. Use [the queue](../../examples/worker/queue.json) and [the matching configuration](../../examples/worker/config.json) as templates. Replace the sample repository, filenames, check command and expected failure text. The counter example is self-contained and requires no packages.

```sh
work=$(mktemp -d)
dart compile exe agent.dart -o "$work/dai"
cp examples/worker/config.json "$work/config.json"
cp examples/worker/queue.json "$work/state.json"
```

Use a reviewed queue from [the PRD workflow](pocock.md) for a real project. Initialize it once with `delivery init`. Never replace an active state file with a fresh draft. Treat the configuration as trusted operator input. Keep it separate from model output.

- The task key must match a queue ID. Unconfigured IDs are skipped. The branch name must use letters, numbers, underscores or hyphens. GitHub.com and SHA-1 checkouts are supported.
- For multi-file changes, see [feature delivery](features.md). For a single-file assignment, assign one existing production file and one existing test file per issue. Both must be tracked, non-executable UTF-8 Dart files up to 12,000 bytes each. Use simple relative paths. Use [automatic discovery](discovery.md) to delegate path selection and package changes.
- Use an argv array that runs all relevant checks. Set redMarker to distinctive text printed by the intended failing assertion. A nonzero exit alone does not establish a regression. The marker is a heuristic. Inspect the actual test before merging.
- Choose a trusted local Linux image with /bin/sh, tar, cat, mkdir and the toolchain on PATH. Prefer an immutable image digest. The image must support UID 65534 and have a writable temporary home under /tmp. Use a standard readable file creation mask such as 022. Docker never pulls during a run. For package projects, prepare a dependency cache in the image and a trusted wrapper that resolves offline and runs the suite. A bare Dart image does not include project packages.
- Use OLLAMA_MODEL or override DAI_TESTER_MODEL, DAI_BUILDER_MODEL, DAI_REFINER_MODEL and DAI_REVIEWER_MODEL individually. Prefer a different reviewer model. Calls share no conversation or tools. They may share model weights. DAI_OLLAMA_URL selects the endpoint. Issue details, test arguments, assigned files and test output excerpts can reach it. Keep secrets out of the committed tree, image, commands and logs.

## Run at the target repository root

```sh
"$work/dai" delivery ready "$work/state.json"
"$work/dai" delivery auto "$work/state.json" "$work/config.json" > "$work/candidates.json"
```

This runs inference and tests. It writes no remote objects and leaves queue state untouched. Output includes proposed file contents. Local edits and untracked files are excluded. Publication starts a new run, so output may differ.

### Mandatory publication evaluation

Every non-idle `--publish` run needs a trusted, private absolute directory
outside the target checkout. It must contain two regular JSON files of at most
8 MiB each. Use a representative suite of prompts with deterministic references.
Prepare the files with a known baseline model and a separate judge, for example
from the dai source root with the compiled CLI above.

```sh
umask 077
export DAI_EVAL_DIR="$work/evaluation"
mkdir -p "$DAI_EVAL_DIR"
export DAI_JUDGE_MODEL=your-installed-judge
export DAI_MAX_CALLS=128
OLLAMA_MODEL=your-baseline-model "$work/dai" eval run \
  packages/dart_evals/example/cases.json --record > "$DAI_EVAL_DIR/baseline.json"
OLLAMA_MODEL="$DAI_JUDGE_MODEL" "$work/dai" eval judge \
  "$work/held-out-recording.json" > "$DAI_EVAL_DIR/reviewed.json"
```

Replace model names with installed tags. First create the separate held-out
recording with `eval run --record` on different cases. Follow the
[human review procedure](../evaluation/evals.md#human-calibration) to fill every human label
independently. Include at least 30 different IDs, acceptable and defective
answers, and require at least 80% agreement. Use calibration examples that
include code review. A passing score on short answers alone cannot establish
that the model can review patches. Use a judge distinct from the tester,
builder and refiner. Names cannot establish that two models have different weights.

Run `dart cli/eval_command.dart preflight` from the source checkout or `dai eval preflight` from the host to check the files and call budget offline. See [blind review](../evaluation/evals.md#human-calibration) for a worksheet that hides judge decisions.

The host validates calibration and the minimum evaluation budget before making any model request.
It reruns the baseline tasks with the active builder once per batch.
The staged gate checks those fresh results and the calibration, then asks the
judge to grade the answers. Each final candidate also needs a fresh verdict
before any GitHub write for that issue. The judge receives the pinned base,
issue, original files, proposed changes, structural operations and test status.
Generated lockfile contents stay out of these requests. Limit inputs to material
suitable for the configured Ollama endpoint and the judge's context window.
PR evidence omits model replies and calibration data.

Budget two calls per recorded trial plus one per final patch, in addition to
all worker calls and retries. The default 64 calls can be insufficient for 30
trials. Set an appropriate limit up to 256. Missing inputs, errors, budget
exhaustion and vetoes stop publication. Fix the cause and rerun. Earlier drafts
in the batch remain intact. Preview and checkpoints cannot authorize publication.

For unattended publication, authenticate GitHub CLI with access to the configured repository and write permissions for contents and pull requests. Confirm the local HEAD matches the remote base. Use the following command only when drafts should be created.

```sh
gh auth status --hostname github.com
"$work/dai" delivery auto "$work/state.json" "$work/config.json" --publish
```

### Test publication without writing to GitHub

From the dai checkout, run `dart test/delivery/test_worker_runtime.dart` with the Dart
SDK and Git. The loopback server checks a fresh generation, an independent
evaluation and a patch veto before allowing simulated writes. The veto must
leave the queue unchanged. This test needs no Pub packages.

To exercise live publication after preparing the two evaluation files above,
use a **local** Docker daemon and a trusted Ollama endpoint. Verify the worker
image is installed. Run the following in a subshell to keep the fixture out of
your project memory.

```sh
(
  unset DAI_MEMORY_DIR
  dart test/delivery/test_worker_runtime.dart --docker --live --gate
)
```

This mode checks the Docker image locally before inference, uses the real
builder and judge, and runs generated code only inside the worker container.
The configured endpoint receives the baseline prompts, synthetic task and
patch. Keep the model names and call budget from the publication setup.
No GitHub credentials are required. The test intercepts all GitHub operations
and checks that a successful run would create exactly one draft. A second
invocation with the same temporary queue must be idle. An error, veto or
missing prerequisite returns a nonzero exit status. Without `--gate`,
`--docker --live` remains a preview and never runs the publication evaluation.

## Execution and recovery

1. A local exclusive lock protects the queue against another auto invocation. The host archives the pinned commit. Git archive exclusions apply. Submodule contents and untracked dependencies are unavailable.
2. A fresh container validates the baseline and a second checks the proposed regression. Each container has a read-only root and inputs, private 512 MiB temporary storage, no network, no added capabilities, 1 GiB memory, two CPUs, a 128-process limit and a 180-second host deadline. No host configuration, Git metadata, Docker socket or GitHub credentials are mounted. Docker isolation relies on the host kernel. Use a dedicated machine for untrusted projects.
3. The builder receives the frozen test and failure evidence. Cleanup runs after green. Another fresh container tests the refined file. A separate review request compares the original and final files. Failed implementations or review findings allow up to three implementation attempts total. Malformed output stops execution. A single-file assignment uses at most ten model requests. Feature assignments use the separate limits in the feature guide.
4. Only the host publisher can create the Git tree, commit, deterministic branch and draft PR. It uses all final changes and the pinned base. No force updates, merges, automatic approval or branch deletion. The state advances to approve only after verification of the returned PR head and base. A review pass is advisory. Verify the patch and merge it before recording human approval with [delivery record](delivery.md). Update the local checkout to the merged base before running dependent work.
5. On a network error, inspect GitHub before retrying. Remote operations and local state cannot be committed atomically. A branch named dai/ID-SHORTSHA or a draft may already exist. Recover the branch manually and reconcile evidence before continuing. A conflicting branch stops publication. After a crash remove a stale .lock only after confirming the prior process has stopped. Keep state files private and avoid concurrent manual edits.
