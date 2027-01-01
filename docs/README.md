# Documentation

Start with the [user guide](guide.md) for installation, sample commands and troubleshooting. See the [changelog](CHANGELOG.md) for recent changes and the [roadmap](roadmap.md) for project milestones.

| Topic | Where to start |
| --- | --- |
| [Workflows](workflows/) | [Connect GitHub](workflows/github-app.md), [plan a change](workflows/pocock.md) or [prepare a draft pull request](workflows/autonomous.md). |
| [Knowledge](knowledge/) | [Verify a collection](knowledge/collection-verification.md), [find shared phrases](knowledge/phrase-locations.md) or [compare documents](knowledge/groups.md). |
| [Evaluation](evaluation/) | [Evaluate a model](evaluation/evals.md) and [verify the results](evaluation/eval-verification.md). |
| [Releases](release/) | [Run with Docker](release/docker.md) or [check a release](release/release-verification.md). |
| [Licensing and privacy](legal/) | Review [third-party licenses](legal/THIRD_PARTY_LICENSES.md), [branding](legal/TRADEMARK.md) and [data permissions](legal/privacy-review.md). |
| [Version guides](versions/) | Browse earlier features by version, including [workflows](versions/v8.md) and [document similarity](versions/v132.md). |

## Running checks

Run commands from the repository root. Start with `sh tool/verify.sh --sdk-only` for checks that use the Dart SDK alone. See the [testing guide](guide.md#testing-and-packaging) for the full setup.

### Test suites

The [test directory](../test/) keeps shared helpers and entry points at the top level. Run individual scripts from the repository root, for example `dart test/knowledge/test_links.dart`. Some suites need additional arguments, a compiled CLI or external services.

| Suite | Coverage |
| --- | --- |
| [Core](../test/core/) | Edits, previews, deployment and job execution |
| [Sessions](../test/sessions/) | Profiles, history, context and migration |
| [Integrations](../test/integrations/) | Flutter AI, Ollama, GitHub Apps and access revocation |
| [Prompts](../test/prompts/) | Templates and prompt batches |
| [Planning](../test/planning/) | Agenda, capture, journal and planner |
| [Knowledge](../test/knowledge/) | Collections, search, link repair and document overlap |
| [Workflows](../test/workflows/) | Execution, checkpoints, budgets and evaluation |
| [CLI](../test/cli/) | Command-line behavior |
| [Delivery](../test/delivery/) | Workers, patches and publication checks |
| [Retrieval](../test/retrieval/) | Indexing, ranking and retrieval services |
| [Packaging](../test/packaging/) | Release artifacts, Docker and installation |

The [indexer test](../tool/rag_index/test/) runs inside its own Dart package.
