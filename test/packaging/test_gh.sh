#!/bin/sh
# No GitHub API calls. Only local extension registration in a temporary home.
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home with spaces" GH_CONFIG_DIR="$tmp/config" XDG_DATA_HOME="$tmp/data"
export GH_NO_UPDATE_NOTIFIER=1 GH_TOKEN=offline-test
mkdir -p "$HOME"
sh tool/gh.sh install
cd "$HOME"
gh dai --version | grep -F '132.0.0-dev.1'
gh dai --help | grep -F -- '--session'
gh dai --demo
gh dai kb overlap "$root/examples/overlap" 70 | grep -F '"percent":71'
gh dai repair plan "$root/examples/links/after" "$root/examples/links/repairs.json" | grep -F '"remaining":0'
gh dai links check "$root/examples/links/before" | grep -F '"broken":0'
gh dai changes stats "$root/examples/changes/before" "$root/examples/changes/after" | grep -F '"added":1'
gh dai capture review "$root/examples/journal" | grep -F 'Potential findings ('
gh dai journal audit "$root/examples/journal" | grep -F '"sessions":'
gh dai schedule effort "$root/examples/agenda" | grep -F '"minutes":90'
gh dai agenda stats "$root/examples/agenda" 2027-01-09 | grep -F '"overdue":1'
gh dai prompt batch inspect "$root/examples/prompts/lesson.prompt.json" "$root/examples/prompts/batch.json" | grep -F '"requests":2'
gh dai prompt check "$root/examples/prompts/lesson.prompt.json" "$root/examples/prompts/cases.json" | grep -F '"passed":2'
gh dai prompt render "$root/examples/prompts/lesson.prompt.json" "$root/examples/prompts/values.json" | grep -F 'rainbows'
copy=$(gh dai kb export "$root/examples/knowledge" "$tmp")
gh dai kb check "$copy" | grep -F '"valid":true'
gh dai kb eval "$copy" "$root/examples/retrieval.json" | grep -F '"passed":3'
mkdir "$tmp/suite"
gh dai workflow init summary "$tmp/suite"
gh dai workflow init decision "$tmp/suite"
gh dai workflow suite "$tmp/suite" --check --max-requests 4 | grep -F '"maxRequests":4'
gh dai workflow eval "$root/examples/decision.json" "$root/examples/decisions.jsonl" --check | grep -F '"valid":true'
gh dai workflow plan "$root/examples/notes.json" --json | grep -F '"needs":["stdin"]'
gh dai sessions list --json | grep -Fx "[]"
gh dai --plan --read-only --dir . | grep -F '"readOnly":true'
gh dai jobs add probe 30 "Mehrere Wörter"
gh dai jobs list | grep -F 'Mehrere Wörter'
gh dai jobs remove probe
if gh dai --write; then echo 'Missing directory accepted' >&2; exit 1; fi
if sh "$root/tool/gh.sh" install; then echo 'Replaced existing extension' >&2; exit 1; fi
sh "$root/tool/gh.sh" update
gh extension remove dai
test ! -L "$XDG_DATA_HOME/gh/extensions/gh-dai"
echo 'Local gh integration passed'
