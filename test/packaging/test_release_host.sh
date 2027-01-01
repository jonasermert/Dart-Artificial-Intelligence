#!/bin/sh
# Run independently on native AMD64 and ARM64 Docker hosts.
set -eu
cd "$(dirname "$0")/../.."
arch=${1:?Expected amd64 or arm64}
mode=${2:-offline}
case "$arch" in amd64|arm64) ;; *) exit 2 ;; esac
case "$mode" in offline|live) ;; *) exit 2 ;; esac
version=$(awk '/^version:/{print $2}' pubspec.yaml)
image=dai:$version
host=$(docker version --format '{{.Server.Os}}/{{.Server.Arch}}')
test "$host" = "linux/$arch"
test "$(docker image inspect -f '{{.Os}}/{{.Architecture}}' "$image")" = "$host"
sh test/packaging/test_compose.sh
sh test/packaging/test_docker.sh loaded
source_volume=$(docker volume create)
dest=
worker=
cleanup() {
  if [ -n "$worker" ]; then docker rm -f "$worker" >/dev/null; fi
  docker volume rm "$source_volume" >/dev/null
  if [ -n "$dest" ]; then docker volume rm "$dest" >/dev/null; fi
}
trap cleanup EXIT
dest=$(docker volume create)
original() {
  docker run --rm --network none --read-only -v "$source_volume:/data/.dai" "$image" "$@"
}
recovered() {
  docker run --rm --network none --read-only -v "$source_volume:/input:ro" \
    -v "$dest:/data/.dai" "$image" "$@"
}
original jobs add sample 60 "migration fixture"
snapshot=$(original state backup /data/.dai)
folder=/input/${snapshot##*/}
recovered state verify "$folder"
recovered state restore "$folder" --apply
recovered jobs list | grep -F 'migration fixture'
if recovered state restore "$folder" --apply; then exit 1; fi
recovered jobs remove sample
original jobs list | grep -F 'migration fixture'
worker=$(docker run -d --network none --read-only -v "$dest:/data/.dai" "$image" jobs run)
attempts=0
until docker exec "$worker" /dai jobs health; do
  attempts=$((attempts+1))
  test "$attempts" -lt 15
  sleep 1
done
if recovered jobs tick; then exit 1; fi
docker stop -t 15 "$worker" >/dev/null
test "$(docker inspect -f '{{.State.ExitCode}}' "$worker")" = 0
recovered jobs tick
echo "Offline Docker checks passed for $host $image"
if [ "$mode" = live ]; then
  : "${DAI_OLLAMA_URL:?Provide a trusted server reachable from Docker}"
  : "${OLLAMA_MODEL:?Select an installed model}"
  live_dai() {
    docker run --rm --read-only --add-host host.docker.internal:host-gateway \
      -e DAI_OLLAMA_URL -e OLLAMA_MODEL -v "$dest:/data/.dai" "$image" "$@"
  }
  live_dai doctor
  reply=$(live_dai --session probe "Reply with the single word ready.")
  test -n "$reply"
  recovered sessions show probe --json | grep -F '"assistant"' >/dev/null
  workflow_reply=$(docker run --rm -i --read-only --add-host host.docker.internal:host-gateway \
    -e DAI_OLLAMA_URL -e OLLAMA_MODEL -v "$PWD/examples:/input:ro" "$image" \
    workflow run /input/notes.json --stdin --json <<'NOTES'
The review is on Friday. The meeting room is undecided.
NOTES
  )
  printf '%s\n' "$workflow_reply" | jq -e '.step == "summary" and (.output | length > 0)' >/dev/null
  echo "Live model response and session persistence passed for $host $image"
fi
