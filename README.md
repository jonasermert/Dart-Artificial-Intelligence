# Dart Artificial Intelligence

**dai** is a local-first coding assistant for the terminal, Flutter desktop and IntelliJ IDEA. Search your notes offline, ask a local Ollama model about your code, or prepare a GitHub pull request for review.

**Source preview · 132.0.0-dev.1** · [User guide](docs/guide.md) · [Documentation](docs/README.md) · [Changelog](docs/CHANGELOG.md) · [Apache 2.0](LICENSE)

## Quick start

Use Dart 3.13 or later within Dart 3 and the system SQLite library. Run these commands from the repository root.

### 1. Search the sample notes

```bash
dart pub get
dart agent.dart kb search examples/knowledge "greenhouse"
```

The search runs without a model. Open [garden.md](examples/knowledge/garden.md#L3) to verify the result. The greenhouse opens at sunrise.

### 2. Install the standalone command

```bash
sh install.sh
export PATH="$HOME/.local/bin:$PATH"
dai --version
```

You can also use `dart agent.dart` in place of `dai`.

### 3. Ask a local model

Start [Ollama](https://ollama.com/download), then run the following commands.

```bash
ollama pull qwen3:4b
dai --stream "Explain what a pull request is in two sentences."
```

Run `dai` without a prompt for interactive chat. Type `/exit` to quit.

## GitHub integration

[Prepare a reviewed implementation plan](docs/workflows/prp.md) from a Software Factory work order or local brief.

[Connect a GitHub App](docs/workflows/github-app.md) to inspect issues and pull requests in selected repositories. For [autonomous delivery](docs/workflows/autonomous.md), dai checks the model against a baseline, tests the patch in a sandbox and reviews the changes. A failed mandatory check blocks draft creation. A human reviews the draft before merge.

## Explore the project

- [Flutter desktop](docs/guide.md#desktop-and-intellij-idea) and [IntelliJ IDEA](intellij/README.md)
- [File permissions](docs/guide.md#files-permissions-and-external-tools) and [data privacy](docs/guide.md#data-and-privacy)
- [Model evaluation](docs/evaluation/evals.md) and [dashboard](eval_dashboard/README.md)
- [Docker setup](docs/release/docker.md) and [troubleshooting](docs/guide.md#troubleshooting)

The full Docker build, container tests and native macOS build, signing and notarization checks are still pending. See [release verification](docs/release/release-verification.md) before distributing binaries.

[Contributing](.github/CONTRIBUTING.md) · [Code of conduct](.github/CODE_OF_CONDUCT.md) · [Security](.github/SECURITY.md) · [NOTICE](NOTICE) · [Third-party licenses](docs/legal/THIRD_PARTY_LICENSES.md) · [Branding](docs/legal/TRADEMARK.md)
