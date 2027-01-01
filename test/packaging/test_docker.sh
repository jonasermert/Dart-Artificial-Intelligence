#!/bin/sh
# Local smoke test for a Docker host. Never pushes an image.
set -eu
cd "$(dirname "$0")/../.."
version=$(awk '/^version:/{print $2}' pubspec.yaml)
image=${DAI_TEST_IMAGE:-dai:$version}
case "${1:-build}" in
  build) docker build -t "$image" . ;;
  loaded) docker image inspect "$image" >/dev/null ;;
  *) echo 'Usage: sh test/packaging/test_docker.sh [build|loaded]' >&2; exit 2 ;;
esac
test "$(docker image inspect -f '{{.Config.User}}' "$image")" = 1000:1000
volume=$(docker volume create)
trap 'docker volume rm "$volume" >/dev/null' EXIT
run_dai() {
  docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs /tmp:rw,noexec,nosuid,size=32m -v "$volume:/data/.dai" \
    -v "$PWD/examples:/input:ro" "$image" "$@"
}
test "$(run_dai --version)" = "dai $version"
run_dai --demo
run_dai kb eval /input/knowledge /input/retrieval.json | grep -F '"passed":3'
run_dai workflow eval /input/decision.json /input/decisions.jsonl --check | grep -F '"valid":true'
run_dai workflow plan /input/notes.json --json | grep -F '"needs":["stdin"]'
run_dai --profile /input/review.json --dir /input --plan | grep -F '"containerBuild":true'
if run_dai --git --dir /input --plan; then exit 1; fi
run_dai jobs add demo 30 "persistent job"
run_dai jobs list | grep -F 'persistent job'
run_dai jobs remove demo
echo 'Docker smoke test passed.'
