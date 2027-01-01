#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
touch "$tmp/empty.env"
unset COMPOSE_PROFILES DAI_OLLAMA_URL OLLAMA_MODEL DAI_OLLAMA_IMAGE
render_config() {
  docker compose -f compose.yaml --env-file "$tmp/empty.env" "$@" config --format json
}
DAI_OLLAMA_URL=http://host.docker.internal:11434 OLLAMA_MODEL=test:1 render_config > "$tmp/host"
render_config --profile local > "$tmp/local"
render_config --profile jobs --profile local > "$tmp/jobs"
jq -e '
  (.services.runner | .command == ["jobs","run"] and
    .healthcheck.test == ["CMD","/dai","jobs","health"] and
    .restart == "unless-stopped" and .read_only and (.ports == null)) and
  .services.runner.volumes == .services.dai.volumes and
  .services.runner.environment == .services.dai.environment
' "$tmp/jobs" >/dev/null
for file in "$tmp/host" "$tmp/local"; do
  jq -e '
    all(.services[]; (.ports // [] | length) == 0) and
    (.services.dai | .read_only and .pull_policy == "never" and
      .cap_drop == ["ALL"] and (.volumes | length) == 1 and
      .volumes[0].source == "state" and .volumes[0].target == "/data/.dai")
  ' "$file" >/dev/null
done
jq -e '
  (.services | keys) == ["dai"] and
  .services.dai.environment.DAI_OLLAMA_URL == "http://host.docker.internal:11434" and
  .services.dai.environment.OLLAMA_MODEL == "test:1"
' "$tmp/host" >/dev/null
jq -e '
  .services.dai.environment.DAI_OLLAMA_URL == "http://ollama:11434" and
  .services.dai.environment.OLLAMA_MODEL == "qwen3:4b" and
  .services.ollama.healthcheck.test == ["CMD","ollama","list"] and
  .services.ollama.volumes[0].source == "models" and
  .services.ollama.volumes[0].target == "/root/.ollama" and
  .volumes.models.name != .volumes.state.name
' "$tmp/local" >/dev/null
echo "All Compose configurations passed."
