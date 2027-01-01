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

The [test directory](../test/) contains the core scripts and separate suites for [CLI commands](../test/cli/), [delivery](../test/delivery/), [retrieval](../test/retrieval/) and [packaging](../test/packaging/). The [indexer test](../tool/rag_index/test/) runs inside its own Dart package.
