# Run dai with Docker

This private image contains the command-line agent for Linux AMD64 or ARM64. Use Linux containers on Docker Desktop. The model runs separately. The agent publishes no ports and opens no network connection for the demo.

For this preview, build from the checkout unless you already have a matching archive. Rebuild when changing branches. The 7.0 candidate image does not include workflows.

## Load a private archive

Choose the archive matching the Docker engine. Apple Silicon and 64-bit Raspberry Pi systems use ARM64. Most Intel and AMD systems use AMD64. Verify the selected file against the supplied checksum list before loading it. Both files install the same local image tag.

```bash
docker load -i dai-132.0.0-dev.1-linux-arm64.tar.gz
docker run --rm --network none dai:132.0.0-dev.1 --demo
```

For AMD64 change `arm64` to `amd64` in the filename.

## Check the runtime libraries without Docker

On a native Debian 13 AMD64 or ARM64 host, install the Dart SDK, glibc,
`libsqlite3-0`, `libgcc-s1` and `ca-certificates`. With a normal writable
temporary directory, run the following command from the checkout.

```sh
sh test/packaging/test_staged_runtime.sh
```

The script calls the same staging helper as the runtime image. It checks
directory permissions and the certificate bundle, compiles an isolated
SQLite probe without Pub, and uses the staged loader to list dependencies.
It then runs the probe with the host loader and staged libraries. The glibc
trace must show the staged SQLite library during rollback, retry and deletion
checks. Temporary files are removed on exit.

This covers the host architecture only. It does not build the CLI, start a
container, test the image user or verify another architecture. Use Docker
Desktop on macOS for the image checks below.

## Build from a checkout

Run `dart tool/checks/check_docker_context.dart` at the repository root before building. It checks the CLI and license tool’s relative imports, exports and parts against the explicit file allowlist and local COPY sources. It also checks the staging script and Pub manifests. This offline check requires no Docker daemon. It does not resolve Pub packages or emulate Docker’s full pattern syntax. Keep the image build and container smoke tests below as separate checks.

```bash
docker build -t dai:132.0.0-dev.1 .
sh test/packaging/test_docker.sh loaded
```

The build uses the target architecture's Dart SDK and a Debian runtime stage. It copies an explicit source allowlist, native libraries, CA certificates and licenses into a shell-free image. Use a native target or a builder configured for target emulation. No GitHub token or Flutter SDK is required. The smoke test creates and removes its own volume.

## Use Ollama on Docker Desktop

Start Ollama on the host and install the model there. Check connectivity before starting an interactive session.

```bash
docker run --rm -e DAI_OLLAMA_URL=http://host.docker.internal:11434 dai:132.0.0-dev.1 doctor
docker run --rm -it -v dai-state:/data/.dai \
  -e DAI_OLLAMA_URL=http://host.docker.internal:11434 \
  -e OLLAMA_MODEL=qwen3:4b dai:132.0.0-dev.1 --session learning
```

On Linux Engine add `--add-host host.docker.internal:host-gateway` if needed. The host service must accept connections from the Docker network. A loopback-only host service may be unreachable. Prefer a private model container instead of opening the model port to the internet.

## Mount just the files you need

```bash
docker run --rm --network none --read-only --cap-drop ALL \
  -v "$PWD/examples:/input:ro" dai:132.0.0-dev.1 \
  --profile /input/review.json --dir /input --plan
```

The process runs as UID and GID 1000. Keep named sessions, scheduled jobs and imported history in a named volume at `/data/.dai`. Without a volume, removing the container discards its state. Keep backups private. Use a separate writable mount for exports. Avoid mounting an entire home, Docker socket or credential directories. Model calls may send file contents to the configured endpoint.

The CLI supports chat, session archives, local file tools, retrieval and the interactive GitHub App client. Commands requiring a host program, including Git, GitHub CLI, SSH, PDF extraction, Dart analysis, MCP and Flutter tool startup, require a native installation. The image contains no desktop UI, webhook worker or model weights.

## Compose with an existing server

Run these commands from the directory containing `compose.yaml` with Docker Compose v2. Load the private archive first or build once with `docker compose build dai`. The CLI image stays local. Compose creates a project-specific state volume separate from the standalone `dai-state` example.

```bash
export DAI_OLLAMA_URL=http://host.docker.internal:11434
export OLLAMA_MODEL=qwen3:4b
docker compose run --rm dai doctor
docker compose run --rm dai --session learning
```

On Apple Silicon, using an existing native Ollama server lets the host handle inference. The default Compose configuration starts only the CLI when requested.

## Compose with a model container

Use this option without a host installation. The local profile runs Ollama on the Compose network with no published ports. The first pull needs internet access and several gigabytes of free space. The included configuration uses CPU inference. Set `DAI_OLLAMA_IMAGE` to an approved image tag or digest to override the default.

```bash
export DAI_OLLAMA_URL=http://ollama:11434
export OLLAMA_MODEL=qwen3:4b
docker compose --profile local up -d --wait ollama
docker compose --profile local exec ollama ollama pull "$OLLAMA_MODEL"
docker compose --profile local run --rm dai doctor
docker compose --profile local run --rm dai --session learning
docker compose --profile local down
unset DAI_OLLAMA_URL OLLAMA_MODEL
```

The health check confirms that Ollama can list models. Run `doctor` after the pull to verify the selected model. If the check fails, inspect `docker compose --profile local logs ollama` and compare the model name with `docker compose --profile local exec ollama ollama list`.

Stopping the stack preserves the `state` and `models` volumes. Avoid `down -v` unless you intend to delete both. To validate both configurations without starting containers, install jq and run `sh test/packaging/test_compose.sh`.

## Scheduled jobs

Rebuild from the current checkout before using the jobs profile. Start and check the chosen model server first. Keep the same environment variables for the CLI and the runner.

```bash
docker compose build dai
docker compose run --rm dai jobs add digest 60 "Suggest a short writing exercise"
docker compose --profile jobs up -d --wait runner
docker compose --profile jobs exec runner /dai jobs health
docker compose run --rm dai jobs list
docker compose --profile jobs stop runner
```

Use both `--profile local --profile jobs` when running the model container. The runner shares the state volume. Use a single local filesystem supporting POSIX locks. A second runner or manual tick fails while the lock is held. Health checks require a held lock and a heartbeat under 46 seconds old. They do not measure model availability.

Jobs are due immediately. Each claim advances the next due time before contacting the model. A crash can skip that occurrence. The next interval remains scheduled. SIGINT and SIGTERM stop new claims and allow the active job to finish within the Compose grace period. Forced termination releases the lock. The service keeps results out of stdout. Treat `jobs list` as private.

## Back up and restore state

Stop writers and the runner before a migration. Open legacy JSON sessions once in the old CLI to import them into SQLite. A snapshot contains SQLite messages, migration markers, jobs, prompts and results. Model files, unrelated tables, standalone credentials and environment files are excluded. Content may still contain secrets. Keep snapshots encrypted at rest and restore only trusted copies. SHA-256 detects accidental damage. It cannot authenticate the sender.

The following commands use a private directory writable by UID 1000 and a fresh destination volume. Keep the original volume for rollback.

```bash
docker compose --profile jobs stop runner
mkdir -p "$HOME/dai-backups"
chmod 700 "$HOME/dai-backups"
backup=$(docker compose run -T --rm -v "$HOME/dai-backups:/out" dai state backup /out)
docker run --rm --network none -v "$HOME/dai-backups:/out:ro" dai:132.0.0-dev.1 state verify "$backup"
target=$(docker volume create)
docker run --rm --network none -v "$HOME/dai-backups:/out:ro" \
  -v "$target:/data/.dai" dai:132.0.0-dev.1 state restore "$backup" --apply
docker run --rm --network none -v "$target:/data/.dai" dai:132.0.0-dev.1 sessions list
docker run --rm --network none -v "$target:/data/.dai" dai:132.0.0-dev.1 jobs list
```

Check the restored schedules before starting a runner. Overdue jobs run immediately. Review the counts from `state verify`. Snapshots are limited to 64 MiB of JSON. Restore checks the schema and checksum, refuses occupied tables and verifies all inserted rows before committing. A failure rolls back the transaction. Use a fresh volume on retry.

To switch Compose to the restored volume, create a local override file named `recovery.yaml` alongside the Compose file.

```yaml
volumes:
  state:
    external: true
    name: ${RESTORED_VOLUME:?Set RESTORED_VOLUME}
```

```bash
export RESTORED_VOLUME="$target"
docker compose -f compose.yaml -f recovery.yaml run --rm dai sessions list
```

Use the same two files for subsequent commands. To roll back, stop the restored services with those files, switch to the prior image and start with the original Compose file alone. Changes made after cutover remain on the restored volume. Never run both schedulers together.

## Search and verify documents offline

Mount the examples read-only. These checks do not require Ollama or a state volume.

```bash
docker run --rm --network none --read-only -v "$PWD/examples:/input:ro" dai:132.0.0-dev.1 kb search /input/knowledge greenhouse
docker run --rm --network none --read-only -v "$PWD/examples:/input:ro" dai:132.0.0-dev.1 kb eval /input/knowledge /input/retrieval.json
```

For your own collection, mount only its directory. Keep an export destination separate and writable by UID 1000. Use the same source mount for preview and approval. An approved model request requires networking and a trusted Ollama server.
