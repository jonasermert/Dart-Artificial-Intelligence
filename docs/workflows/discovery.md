# Let dai select files and plan structural changes

Use this mode when you know the acceptance criteria and test command but want the agent to identify the relevant Dart files. The [example queue](../../examples/discovery/queue.json) and [configuration](../../examples/discovery/config.json) illustrate a migration using synthetic packages. Replace the example settings with your repository, trusted image, real dependencies, issue and regression marker. The [offline integration test](../../test/delivery/test_discovery_runtime.dart) builds its own temporary project and package cache.

## Choose permissions for each issue

Replace the explicit sources and tests of a [feature assignment](features.md) with the following fields. Keep the queue separate from the trusted configuration.

| Field | Effect |
| --- | --- |
| `discover: true` | Select writable code, tests and read-only context from the committed inventory. The model may propose new files under lib/ and test/. |
| `allowRename: true` | Permit a byte-preserving move of a production file to a vacant path and separate edits to its callers. Defaults to off. |
| `allowDelete: true` | Permit removal of selected production files. Defaults to off. |
| `pub` | Set to dart or flutter to allow changes to hosted dependencies in the root package. Omit to disable. |
| `command` | Trusted argument array for all regression and final checks. |
| `redMarker` | Expected text from the failing regression assertion. |

The host reads the Git tree at the pinned commit. It ranks filenames by terms from the title and acceptance criteria and sends up to roughly 40,000 characters of paths to the discovery model. Use DAI_DISCOVERY_MODEL to override OLLAMA_MODEL. The root manifest is included when Pub is enabled. Selected file contents, evidence and proposed operations can reach the model endpoint. Keep secrets out of the committed tree and use a trusted endpoint.

Only regular, non-executable Dart files at the root or under lib/ and test/ with simple names are eligible. Files under test/, names ending in _test.dart and the root check.dart are treated as tests and cannot be deleted or moved. Use explicit assignments for unusual layouts. The runner rejects overlapping selections, case collisions, existing destinations, symlink ancestors and traversal. Each end of a move counts toward the 24-path limit. The command still needs regression coverage even if no production text needs editing.

## Prepare dependencies

Enable Pub only in an image containing the matching SDK, sh, tar, base64, tr, rm and a prepared package cache. Make the cache usable by UID 65534 under the [container restrictions](autonomous.md). For example, copy a preloaded cache into writable temporary storage in a trusted SDK wrapper. Both original and proposed versions and all transitive dependencies must be available offline. The image name in the example is a placeholder.

The discovery model may request up to eight package edits. Hosted additions and updates accept explicit numeric versions or caret constraints such as path@^1.9.1. Prefix a development dependency with dev:. Removals use bare names. Git, local path, override and custom registry descriptors cannot be proposed. Pub removes requested packages, adds or updates the others, then verifies the resolution offline. Only changed root pubspec.yaml and pubspec.lock contents enter the draft. A new lockfile is included if Pub generated one. No model writes raw YAML or lockfile text. Missing cached packages or conflicting versions stop the run.

## Run and inspect

Build the updated host CLI using the [setup guide](autonomous.md). From the root of your target checkout, use a private directory outside the repository for state and output.

```sh
dai delivery auto "$work/state.json" "$work/config.json" > "$work/preview.json"
```

Preview includes file contents in changes and any structural decisions in operations. For moves it includes the destination contents and the old-to-new mapping. Inspect both. Preview leaves the checkout, remote and state unchanged. To authorize a fresh autonomous run that opens a draft, run the following command.

```sh
dai delivery auto "$work/state.json" "$work/config.json" --publish
```

The structural reviewer checks each affected production file and manifest before implementation. Baseline and red run against the old structure. Green and the post-refactor rerun apply all removals, destinations, caller edits, package changes and tests together. Pub changes require a successful enforced lockfile check. A successful integration review permits the host to create one Git tree. Removed paths use null blob IDs. Moves use a deletion and a new blob with identical contents. Git determines rename presentation. The queue awaits human approval. No automatic merge occurs.

## Verify locally

```sh
dart test/retrieval/test_discovery.dart
dart test/delivery/test_discovery_runtime.dart
```

The runtime test uses real Git, Dart, shell staging and offline Pub with disposable synthetic package versions. It supplies fixed agent responses, substitutes temporary directories for Docker mounts and checks GitHub request bodies without publishing. It also checks missing packages and rejected structural reviews. It does not validate a live model, Flutter SDK or Docker isolation.

## Search committed code before planning

Set `"rag": true` next to `"discover": true` in a trusted task. Leave it omitted for filename discovery. The same preview and publication commands apply. For example, use the following task with a matching regression command and marker.

```json
{
  "discover": true,
  "rag": true,
  "command": ["dart", "test"],
  "redMarker": "expected session renewal"
}
```

This option sends snippets from eligible files to the configured model **before** it selects a scope. Only enable it for repositories suitable for that endpoint. The retrieval role uses DAI_RETRIEVAL_MODEL or the normal model fallback. It can stop or request a new search twice. Queries only search the in-memory index and never run commands. Discovery receives up to eight snippets with line numbers and graph neighbors. Snippets are dropped from the tail to fit the workflow input budget. All existing scope and review checks still apply.

The index reads up to 128 files in filename rank order from the existing inventory, at most 18,000 bytes each and 1 MiB total, plus an optional root manifest for package resolution. Unreadable or invalid text fails the task. Larger repositories may need explicit assignments. No index persists across issues.

Each query combines BM25 and cosine similarity with reciprocal rank fusion. Local vectors describe term co-occurrence across files, so vocabulary absent from the repository needs a query rewrite. No pretrained embedding service is used. The top five seeds propagate scores two hops in either direction along import, export and part directives. This is a lightweight code graph. Directive matching is heuristic and can miss conditional imports or pick up commented examples. Relative paths and simple unquoted root package names are supported.

Run `dart test/retrieval/test_code_rag.dart` for the pinned Git and scripted follow-up checks.

## Evaluate retrieval offline

The code retrieval test also runs the [golden cases](../../examples/rag/golden.json). For a machine-readable breakdown, run the evaluator from the repository root.

```sh
dart tool/retrieval/evaluate_code_rag.dart
dart tool/retrieval/evaluate_code_rag.dart path/to/private-cases.json
```

Supply a files object mapping paths to source text, an optional package name and a list of cases. Each case has a unique query and expected paths. Use an empty list for an unanswerable query. Include both types. The optional followUp supplies a deterministic first refinement. Keep sensitive source and reports private.

The report compares hybrid search alone, graph expansion and the same retrieval loop used by discovery with scripted responses. For answerable cases it averages the fraction of expected files returned, precision among returned files and reciprocal rank of the first relevant file, all cut off at three. For unanswerable cases it counts queries with any hit. The final stage requires recall of at least 0.90, mean reciprocal rank of at least 0.80 and zero false hits on unanswerable cases. Exit codes are 0 for pass, 1 for regression and 2 for an evaluation error.

These small synthetic cases test retrieval mechanics. They do not measure live model decisions, answer faithfulness or patch correctness. Add representative cases from the target project before interpreting scores as a quality estimate.

## Enable persistent semantic retrieval

The previous description covers the default in-memory search. For tasks with rag enabled, the following optional host configuration replaces corpus vectors with Ollama embeddings and regex edges with Dart Analyzer AST directives. It also enables an optional cross-encoder. Rebuild the host CLI after updating. Build the helper on the host from this trusted checkout, outside the target project.

```sh
umask 077
mkdir -p "$HOME/.dai/bin" "$HOME/.dai/rag"
(
  cd tool/rag_index &&
  dart pub get &&
  dart compile exe bin/index.dart -o "$HOME/.dai/bin/rag-index"
)
dart test/retrieval/test_rag_models.dart "$HOME/.dai/bin/rag-index"
export DAI_RAG_INDEXER="$HOME/.dai/bin/rag-index"
export DAI_RAG_CACHE="$HOME/.dai/rag"
export DAI_OLLAMA_URL=http://127.0.0.1:11434
export DAI_EMBED_MODEL=embeddinggemma
ollama pull "$DAI_EMBED_MODEL"
```

The packaged helper needs system SQLite. Its test starts a temporary loopback HTTP fixture and checks conditional imports, repeat indexing, modification and deletion. Without a binary argument the test covers HTTP contracts and ranking only. Unset DAI_RAG_INDEXER to restore local search. Configured service failures stop the run.

For a running [Text Embeddings Inference](https://github.com/huggingface/text-embeddings-inference) server with a cross-encoder reranker, set `export DAI_RERANK_URL=http://127.0.0.1:8080`. It receives the original query and up to 24 candidate paths and excerpts at /rerank. Eight results enter the normal evidence budget. Without this setting the fused graph ranking is used.

Only use trusted endpoints. The [Ollama embed API](https://docs.ollama.com/api/embed) receives queries plus paths and the first 4,000 Unicode code points of each changed source. The index splits this prefix at Unicode boundaries into inputs of at most 1,536 UTF-8 bytes including the repeated path. It averages normalized vectors by source code point count and normalizes the result. Both indexers rebuild their cache once after this change. Byte limits do not guarantee a particular token count. Lexical matching and AST parsing see the full bounded file. Conditional directives include all alternatives. This is a syntactic dependency graph, without type resolution.

Keep the executable and private cache outside the target checkout. The indexer reads the selected snapshot, reuses unchanged content hashes, and atomically updates or removes entries for that selection. Different tasks can evict each other's files when inventories differ. SQLite stores paths, hashes, URI lists and vectors. Similarity scoring happens in memory. Repository, model name and origin partition the cache. Use immutable model tags or clear the relevant cache when replacing a model in place. Preview can populate the cache.

## Benchmark repository tasks and live models

Run these commands at the root of a committed dart-agent checkout. The development suite covers ten maintenance requests. Five separate holdout tasks exercise other paths including archive validation and file snapshots.

```sh
dart tool/retrieval/evaluate_repository.dart
dart tool/retrieval/evaluate_repository.dart --holdout
```

Offline mode ignores model settings. The live commands require the helper, cache, Ollama embedding and retrieval models and reranking endpoint described above. Set DAI_RETRIEVAL_MODEL to the installed chat model. Live mode uses the delivery worker for query refinement and fails on missing services.

```sh
dart pub get
dart tool/retrieval/evaluate_live_rag.dart
dart tool/retrieval/evaluate_live_rag.dart --holdout
```

Both modes read 16 explicitly listed files under `desktop/lib/` and `cli/delivery/` at the same HEAD per run, including files beyond normal delivery scope. Review that list before sending code to model endpoints. These benchmarks exercise retrieval, without executing generated edits, writing queue state or publishing. Each JSON report includes the commit, timings, misses, request counts and top three files. The gate requires macro recall at least 0.80 and mean reciprocal rank at least 0.60. Compare the same commit and model versions. Do not treat development scores used for tuning as independent estimates.

The score-weighted reciprocal rank fusion scales each channel by its strongest match. Local co-occurrence vectors have lower weight than lexical matches. Ollama vectors get full weight. Graph expansion keeps the strongest incoming contribution instead of accumulating votes for frequently imported files.

## Verify a commit on macOS or Linux

Run from the root of a trusted clone with a compatible Dart SDK and Git. The verifier checks the current HEAD in a temporary local clone. Uncommitted edits are excluded. It uses the normal Pub cache, builds the indexer in a temporary directory, tests a disposable SQLite database, and removes its temporary files. It does not publish or merge anything.

```sh
dart tool/verify_rag.dart > "$HOME/dai-rag-report.json"
```

Add `--offline` to restrict Pub to its cache. This flag only controls package resolution. The optional Docker and live model checks require their own flags. Run the following complete check after preparing the services.

```sh
export DAI_DOCKER_IMAGE=dart:stable
export DAI_OLLAMA_URL=http://127.0.0.1:11434
export DAI_EMBED_MODEL=embeddinggemma
export DAI_RETRIEVAL_MODEL=qwen3:4b
export DAI_RERANK_URL=http://127.0.0.1:8080
dart tool/verify_rag.dart --docker --live > "$HOME/dai-rag-full.json"
```

Use a trusted local Dart SDK image and a running Docker daemon. The sandbox never pulls the image. It uses short-lived containers with networking disabled and exercises baseline, failing regression, implementation and rerun. The worker prepares read-only mounts for UID 65534 inside its private temporary directory. Restrictive host settings such as  are supported. The test only checks permissions. Run `dart test/retrieval/test_rag_docker.dart --check-mounts` to validate the mounted paths and flags without Docker. This does not test container isolation or change real project permissions. The live option requires installed Ollama models and a running TEI cross-encoder. It sends repository material to the configured endpoints as described above. The verifier supplies the temporary indexer and cache. No model or image is installed automatically.

Progress and diagnostics go to stderr. The JSON report records the commit, test status, skip reasons, and aggregate benchmark results. Exit 0 means every check passed, 1 means at least one failure, 2 means checks were skipped with no failures, and 64 indicates invalid arguments. A partial run cannot be mistaken for full verification.

For just the incremental update checks, run `dart test/retrieval/test_rag_refresh.dart`. This uses fixed vectors and a test parser. The compiled helper test covers the actual SQLite and Analyzer adapters.

The discovery runtime and Docker sandbox tests use the same delivery engine as the CLI. They run before package resolution and do not require a model or the host database packages. The runtime test uses scripted workers, real Git and offline Pub, local shell staging and a simulated publication. The Docker test checks for an existing image first. To run either check separately:

```sh
dart test/delivery/test_discovery_runtime.dart
dart test/retrieval/test_rag_docker.dart dart:stable
```

### Process and persistence checks

`dart test/retrieval/test_rag_process.dart` runs the host protocol against a separate Dart process with loopback model fixtures. It covers the refresh logic, graph expansion, reranking and rejection of missing paths, invalid directives, malformed vectors, mismatched dimensions and a nonzero process exit. It needs no Pub packages or live model.

The verifier also runs `dart test/test_persist.dart` inside tool/rag_index after resolving the helper dependencies. This test injects a SQLite trigger failure after a deletion and an update in one transaction. It checks that both changes roll back and that subsequent updates and deletions still work. It uses a fresh in-memory database. The native indexer check remains separate and exercises the Analyzer parser and file-backed cache.

### Diagnose model services separately

With `--live`, the verifier checks Ollama embeddings, structured chat and the reranker independently before Pub resolution. These probes use short synthetic examples. A service failure prevents the repository benchmark from sending source excerpts. A successful probe alone does not count as a successful benchmark. To check a single service without downloading packages, run one of these commands with the same model settings as above.

```sh
dart tool/checks/check_rag_services.dart embeddings
dart tool/checks/check_rag_services.dart chat
dart tool/checks/check_rag_services.dart reranker
```

Exit 0 means the expected response was received. Codes 10 through 14 indicate a connection failure, timeout, TLS failure, HTTP error or invalid response/configuration, respectively. The probes do not print model output. Use `dart test/retrieval/test_rag_services.dart` for offline HTTP fixtures.

### Check storage without Pub

On macOS and Linux, `dart test/retrieval/test_system_sqlite.dart` runs before package resolution. It uses test-only Dart FFI bindings to the system SQLite library and an in-memory database. It exercises the production transaction and refresh logic, including rollback, retry, deletion, warm reuse, bound parameters and Unicode round trips. Embeddings and dependency extraction are fixed fixtures. The package-backed database and compiled Analyzer checks remain separate.

### Verify Dart dependency edges with the SDK

Run `dart test/retrieval/test_sdk_graph.dart` with the Dart SDK on PATH. It starts the SDK analysis server on a temporary fixture before any Pub dependency checks. It feeds navigation targets into the production graph search and checks that both branches of a conditional import, an export and a part are reached. A commented import must stay excluded. Fixed vectors isolate graph traversal. The compiled helper test runs the same fixture independently against package:analyzer and SQLite. A passing SDK check does not imply the package-backed test ran.

### Check the model pipeline independently

After all three individual service probes succeed, the live verifier runs `dart tool/checks/check_rag_services.dart pipeline` before resolving Pub dependencies. This passes two synthetic Dart snippets through Ollama embeddings, graph retrieval, cross-encoder ranking and structured chat. It allows up to two follow-up searches. It never reads target project files. A separate repository benchmark still needs the compiled indexer. The offline loopback test exercises the same chain with a scripted refinement and checks request counts.

## Build the standalone SDK indexer without Pub downloads

On Linux or macOS with a Dart SDK on PATH, system SQLite and the system SHA-256 utility, run the following from the root of a trusted clone.

```sh
mkdir -p "$HOME/.dai/bin" "$HOME/.dai/rag"
dart tool/retrieval/build_sdk_index.dart "$HOME/.dai/bin/rag-sdk"
dart test/retrieval/test_rag_models.dart "$HOME/.dai/bin/rag-sdk"
export DAI_RAG_INDEXER="$HOME/.dai/bin/rag-sdk"
export DAI_RAG_CACHE="$HOME/.dai/rag"
```

The build stages only SDK-dependent Dart sources in a temporary directory. The compiled helper speaks the normal index protocol. It uses the SDK analysis server on an isolated copy of the selected files, including a minimal root package mapping. Only navigation targets within that snapshot become graph edges. It re-resolves edges on each run so adding a previously absent file can create an edge. Unresolved imports and external packages are omitted. Use trusted sources and keep the SDK installed.

The system SQLite cache reuses unchanged embeddings across processes and is partitioned separately from the package-backed helper. It needs a private writable directory outside the checkout. The build and loopback tests need no model. Real searches still require the configured embedding service. The package-backed implementation remains available.

## Verify using the standalone SDK profile

```sh
dart tool/verify_rag.dart --sdk > "$HOME/dai-sdk-report.json"
```

This profile replaces both Pub-resolution steps with an isolated native build and records `indexer` as `sdk`. It checks the binary against the host protocol, then runs the two repository suites through separate processes sharing a temporary cache. Loopback HTTP fixtures check embedding counts, ranking and chat requests. The protocol test measures transport and reuse only. Synthetic responses are excluded from live quality claims. The normal offline quality gates still run.

To include live benchmarks and real containers, configure the models and existing Docker image as above and run:

```sh
dart tool/verify_rag.dart --sdk --docker --live > "$HOME/dai-sdk-full.json"
```

Live SDK evaluation uses the shared chat client with the retrieval task and structured response schema. It does not load the package-backed workflow engine. The original package profile remains the default. Skipping requested services or encountering failures still produces an incomplete report.

## Start temporary local services on macOS or Linux

Run this from a trusted checkout with Dart, Git and Docker Compose v2 on a local Docker daemon. On Apple Silicon use Linux containers in Docker Desktop. This command downloads images and several GB of model weights. Allow sufficient memory, disk space and time for CPU inference.

```sh
dart tool/retrieval/local_rag.dart --start > "$HOME/dai-local-rag.json"
```

The launcher selects the [TEI CPU image](https://huggingface.co/docs/text-embeddings-inference/supported_models) for the daemon architecture and starts [Ollama](https://docs.ollama.com/docker) and the BAAI/bge-reranker-base cross-encoder in a uniquely named Compose project. It uses random loopback ports, downloads embeddinggemma and qwen3:4b inside the temporary Ollama service and runs the standalone SDK, Docker and live checks. The model containers have network access for downloads. They receive selected source text over HTTP during the live benchmark. No checkout or host model directory is mounted into them.

The launcher removes the temporary project and its volumes even on verification failure. Downloaded images remain cached. Model weights are temporary. To reuse existing models instead, configure the endpoints and run the verifier directly. If setup fails before verification, check stderr for diagnostics. A hard interruption may require cleanup using the printed project name. The launcher never prunes Docker or restarts existing services.

Run `dart test/retrieval/test_local_rag.dart` for simulated lifecycle checks without Docker or downloads.

### Compare both indexers with one service setup

```sh
dart tool/retrieval/local_rag.dart --start --with-packages > "$HOME/dai-both.json"
```

This runs the SDK profile and then the original package profile against the same temporary services. The package profile needs access to Pub or cached dependencies. Each verifier gets its own disposable clone and cache. Keep HEAD unchanged during the run. The launcher rejects comparisons across different commits.

The top-level JSON contains `complete`, `exit` and `profiles`. Each profile retains its own test results and benchmark summaries. Setup errors include a stage and diagnostic even if Docker cannot start. A failed or skipped profile cannot produce overall success. Diagnostics go to stderr. The standalone verifier still emits its original single-profile format.

Add `--offline-packages` alongside `--with-packages` to resolve both Dart packages from the local Pub cache only. This requires all dependencies to be cached. Docker image and model downloads still need network access. The launcher checks each successful profile for unique named results and requires the Docker sandbox, service probes, profile-specific build and integration tests and both live suites.

With `--with-packages`, the launcher prepares both packages before contacting Ollama or Docker. It uses Pub by default and restricts preparation to the cache with `--offline-packages`. Both modes replay the resolved lockfiles offline in a disposable checkout. A failure stops startup at `package-cache`. Inspect `packageCheck.results` in the launcher JSON, then prepare the cache with `dart tool/verify_rag.dart --prepare-packages` when Pub is reachable. Omit both package flags for an SDK-only run. Both profiles reject a HEAD change after preparation. The launcher keeps the two verified lockfiles in a private temporary directory keyed by commit. The package profile restores them only in its disposable checkout and runs `dart pub get --offline --enforce-lockfile`. A missing lockfile stops the profile before compilation. The launcher removes temporary lockfiles on exit and leaves the source checkout untouched.

### Reuse Ollama running on the host

On a trusted Mac or Linux host with Ollama listening at `127.0.0.1:11434`, install the models once if needed and run the launcher from a trusted checkout.

```sh
ollama pull embeddinggemma
ollama pull qwen3:4b
dart tool/retrieval/local_rag.dart --start --host-ollama --with-packages > "$HOME/dai-host.json"
```

The launcher checks the local model list before starting Docker. Missing models or an unreachable Ollama server stop setup at `host-ollama`. This mode sends queries and selected repository content to the existing Ollama server. It never starts, stops or pulls models into that server. Its settings and model storage remain under your control. Docker is still required for the temporary TEI reranker and sandbox. Omit `--with-packages` to run only the SDK profile without Pub.

The launcher waits for TEI health before pulling Ollama models. If a readiness request fails, it checks that the service is still running in the temporary Compose project. Docker CLI operations time out after two minutes, or one hour for startup and pulls. Download progress goes to stderr. On failure the launcher attempts cleanup and prints a recovery command if cleanup fails.

### Reuse both local model services

If you already run trusted Ollama and TEI services, use the following command
to skip Compose and avoid downloading another copy of the models.

```sh
dart tool/retrieval/local_rag.dart --start --host-ollama --host-tei > "$HOME/dai-host-services.json"
```

Ollama must serve `embeddinggemma` and `qwen3:4b` on `127.0.0.1:11434`.
Run a compatible TEI reranker such as `BAAI/bge-reranker-base` on
`127.0.0.1:8080`. The launcher checks the Ollama inventory and requires
HTTP 200 from TEI at `/health` without following redirects. The verifier
still tests inference before sending selected repository excerpts.
The health check alone cannot identify the installed reranker.

This mode leaves both services running on success or failure. Docker is
still required for the sandbox and the launcher can pull a missing
`dart:stable` image. Add `--require-apple-silicon` for native ARM64 checks.
For synthetic probes without Docker, use the separate `--services-only`
verifier with `DAI_RERANK_URL` set as shown above.

### Read the live comparison

A successful two-profile run adds `packageMinusSdk` to the JSON report. Each live suite (development and holdout) shows the package measurement minus the SDK measurement. Positive `recall@3` and `mrr@3` differences favor the package profile. Negative `indexMs` and `totalMs` differences mean it took less time. A negative `chatRetries` difference means the package run retried fewer chat calls. These are single sequential runs. Model warmup and cache state can affect timings.

Before comparing, the launcher checks the benchmark commit, mode, suite, corpus size, configured model names, score thresholds and timings. Missing or inconsistent evidence prevents a successful comparison. No difference is reported for a single profile or an incomplete run.

### Embedding cache recovery

Both native indexers treat malformed JSON, invalid dependency lists and unusable vectors as cache misses. The next refresh resends the affected file's bounded embedding inputs to the configured endpoint. Valid rows remain reusable. SQLite replaces repaired payloads even when the file hash is unchanged. The transaction starts only after the new snapshot passes validation. A change in model dimensions still requires a distinct model version.

### Repository protocol before live evaluation

Both verification profiles run the compiled indexer against loopback HTTP fixtures before the live repository benchmark. The package profile uses the delivery worker when host dependencies are available. If only the helper compiles, the SDK adapter can still exercise its protocol, but the missing host dependencies fail the profile and prevent live evaluation. The launcher requires a separate protocol result for each indexer.

The check verifies the exact corpus paths, suite identity, model call counts and reuse of persisted embeddings in the second process. Fixed responses exercise transport and caching only. Live quality scores still require real model services.

### Verify the installed command surface

To check the CLI independently of Docker, the indexer and model services, run this from a trusted checkout.

```bash
dart tool/verify_rag.dart --cli-only > "$HOME/dai-cli-check.json"
```

Append `--offline` before the redirect to use cached Pub dependencies only. The verifier checks out HEAD in a temporary directory, resolves the root package, compiles the CLI, exercises the executable and checks worker retries against a local HTTP fixture. It leaves the installed CLI untouched. In the JSON report, `scope: cli` and `indexer: none` mean that success covers these checks alone. The mode cannot be combined with SDK, live or Docker options.

Run `dart test/packaging/test_cli_verifier.dart` for a dependency-free test of the verification process using a tiny synthetic package. It covers both successful compilation and broken source. It does not build the project CLI.

The package profile builds the root `agent.dart` executable inside the disposable verification workspace. It exercises version output, preview help, invalid doctor arguments, reading a synthetic queue and searching and deleting a synthetic memory record. The test runs the compiled binary outside the source tree with a private temporary home. It does not publish or install anything. A missing build or failed command prevents a successful package comparison.

Run `dart tool/verify_rag.dart --offline` with both Pub dependency sets already cached, or omit `--offline` to resolve them through Pub. Inspect `compile CLI` and `compiled CLI commands` in the report. The SDK-only profile skips the package build by design. The `abi` field identifies the Dart process architecture. On Apple silicon, look for `macos_arm64` to distinguish a native run from an x64 process. This field does not describe the Docker daemon.

### Compare both search strategies on the same live services

From the dart-agent checkout on macOS or Linux, start Docker and use a local Ollama installation containing `embeddinggemma` and `qwen3:4b`. This example also requires Pub access or a complete dependency cache.

```bash
dart tool/retrieval/local_rag.dart --start --host-ollama --with-packages --compare \
  > "$HOME/dai-live-comparison.json"
```

Omit `--host-ollama` to use temporary Docker models. Omit `--with-packages` for the SDK profile alone. With existing endpoints, use `dart tool/verify_rag.dart --sdk --docker --live --compare` and set `DAI_OLLAMA_URL` and `DAI_RERANK_URL` first. Only use trusted endpoints. Both strategies send model requests and selected source excerpts. The comparison adds an adaptive run for each suite, which can increase runtime and model use.

In each profile, inspect the `live`, `adaptive` and `comparison` rows for development and holdout. Comparison values are adaptive minus standard within the same profile. This includes `chatRetries` so you can check whether retries contributed to a latency change. Retry counts must be nonnegative integers and zero in offline runs. They do not change the retrieval quality thresholds. Both runs must pass their absolute thresholds, and recall and MRR may each drop by at most five points. The launcher checks the deltas against the source metrics. The top-level `packageMinusSdk` still compares the two standard runs. Shared caches and fixed run order can affect latency. Without `--compare`, the existing standard-only behavior is unchanged.

### Detect lost files across commits

Save a full single-suite report from a trusted reference checkout. Run the second command from the candidate checkout with the same suite and strategy.

```bash
dart tool/retrieval/evaluate_repository.dart --holdout --adaptive > "$HOME/dai-reference.json"
dart tool/retrieval/evaluate_repository.dart --holdout --adaptive --baseline "$HOME/dai-reference.json" > "$HOME/dai-candidate.json"
```

The optional baseline check compares expected paths retrieved in the top three for each task. A lost path appears in `regressions` and returns exit 1 even if another task improved. The normal recall and MRR thresholds still apply. The reports must use matching labels, file counts, suites, strategies, modes and model names. Use reports generated with the new `expected` field. Aggregate comparison output and older reports are not compatible. Keep the two files separate. Live SDK and worker evaluation accept the same trailing flag.

### Diagnose dependency failures

When Pub exits unsuccessfully, the verifier uses a fixed reason in the dependency result if it recognizes the diagnostic. `pub_tls` indicates a TLS handshake or certificate error. Check network access and the trusted certificate chain. `pub_connection` indicates a connection or DNS failure. `pub_cache_miss` identifies an explicitly missing cached package. `pub_offline_resolution` means offline solving failed and may also indicate incompatible constraints. `pub_resolution` indicates a general solver failure. Other errors retain their exit code. The JSON omits raw Pub output. Treat the separate stderr log as private.

### Model request retries

Ollama embeddings and TEI reranking retry HTTP 429, 502, 503 and 504 at most twice. All three attempts share the original 90-second deadline. Without a `Retry-After` header the client waits 250 ms and then 500 ms. A delay in whole seconds overrides the backoff. Unsupported values (including HTTP dates) and delays that exceed the remaining budget stop retries. Other errors propagate immediately. This policy is independent of the worker setting `DAI_RETRIES`.

### Verify running model services independently

With the model variables from the full check exported, run
`dart tool/verify_rag.dart --services-only > "$HOME/dai-services.json"`.
The verifier runs the three individual probes and then the synthetic pipeline
from committed HEAD. It skips the pipeline if a probe fails or the reranker URL
is missing. No Pub, Docker or repository benchmark is required. A complete
report with scope `services` covers only those probes. Run
`dart test/packaging/test_service_verifier.dart` for the local HTTP fixture.

### Verify the Docker sandbox independently

Run `dart tool/verify_rag.dart --docker-only > "$HOME/dai-docker.json"`
with a local `dart:stable` image or set `DAI_DOCKER_IMAGE` to another trusted
local Dart SDK image. On Apple Silicon, append `--require-apple-silicon`
before the redirect to require native macOS ARM64 Dart and Linux ARM64 Dart
inside the container. This scope needs neither Pub nor model services.

A complete `docker` report requires actual sandbox execution. The separate
mount rehearsal on Linux and macOS cannot satisfy this check. Image values
that look like flags are rejected. Run `dart test/packaging/test_docker_verifier.dart`
to check rejection without starting any containers.

### Retry retrieval chat requests

For synthetic chat probes and live repository evaluation, HTTP 429, 502, 503 and 504 without a
`Retry-After` header trigger up to two retries after 250 and 500 ms.
If the server specifies a retry delay, the probe reports HTTP failure
immediately and leaves rescheduling to the caller. Socket failures and
invalid responses stop the probe. A chat retry inside the synthetic pipeline
does not repeat embedding or ranking. Worker retry budgets are unchanged.

For the SDK and package adapters, the evaluation report records `chatRetries` per task and across each suite. Each task’s `agentRequests` includes the initial chat attempts and their retries. Elapsed time includes backoff. The repository protocol fixture injects one HTTP 503 per suite and checks that only the chat request repeats, with no extra embeddings or ranking calls.

### Diagnose the Docker sandbox

The sandbox checks the Docker daemon before inspecting the local SDK image.
Exit 127 indicates an unavailable CLI, 125 an unreachable daemon, 126 a
failed local image inspection and 124 a timeout. Check the current Docker
context with `docker info` and inspect the chosen image with
`docker image inspect dart:stable`. These codes belong to the sandbox helper.
The verifier records a reason and returns 1 for a failed check.

In strict Apple Silicon mode, a non-ARM64 daemon (123) or an image other
than Linux ARM64 (122) stops the check before any sandbox starts. A matching
architecture still requires the in-container Dart ABI and regression tests.

### Prepare both Pub packages before starting Docker

From a trusted Git checkout with access to Pub, run the following commands
with the same Dart SDK and Pub cache you will use for verification.

```sh
dart tool/verify_rag.dart --prepare-packages > "$HOME/dai-prepare.json" &&
dart tool/verify_rag.dart --prepare-packages --offline > "$HOME/dai-cache.json"
```

The first command populates the user's Pub cache for the CLI and the indexer
in a disposable checkout of HEAD. After each successful resolution it runs
`dart pub get --offline --enforce-lockfile` against the newly resolved lockfile.
The second command checks the cache from a fresh checkout without network
resolution. Neither command changes the source checkout or starts Docker.
Both packages are checked even if one fails. Look for `scope` set to
`packages` and `complete` set to true in each report.

This checks dependency resolution only. It does not pin versions for future
checkouts or prove compilation. Once both checks pass, run
`dart tool/verify_rag.dart --cli-only --offline` or start the local stack
with `--start --with-packages --offline-packages` as described above.

### Interpret Apple Silicon results

With `--require-apple-silicon`, the verifier reports the requested container
ABI in `requiredSandboxAbi`. It only adds `verifiedSandboxAbi` after the
sandbox passes the baseline, failing regression, fix and repeat run with the
Dart ABI guard inside the container. A mount rehearsal cannot set that field.

The local launcher accepts a successful profile only for scope `repository`.
In strict Apple Silicon mode each successful profile must report `macos`
and `macos_arm64` for the host and `linux_arm64` for both sandbox fields.
A successful standalone Docker check covers only the sandbox. Check the
overall `complete` field for the full verification outcome.
