#!/bin/sh
# Use a trusted 4.7, 5.0, 6.0, 7.0, 12.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0, 120.0 or 130.0 source snapshot. No live home or service is used.
set -eu
cd "$(dirname "$0")/../.."
previous=$(cd "${1:?Pass the path to a trusted 4.7, 5.0, 6.0, 7.0, 12.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0, 120.0 or 130.0 checkout}" && pwd)
grep -Eq '^version: (4\.7|5\.0|6\.0|7\.0|12\.0|20\.0|30\.0|40\.0|50\.0|60\.0|70\.0|80\.0|90\.0|100\.0|110\.0|120\.0|130\.0)\.' "$previous/pubspec.yaml"
export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" GH_CONFIG_DIR="$work/config" XDG_DATA_HOME="$work/data"
export GH_NO_UPDATE_NOTIFIER=1 GH_TOKEN=offline-test
mkdir -p "$HOME" "$work/old/desktop/lib"
cp "$previous"/*.dart "$previous"/pubspec.* "$work/old/"
cp "$previous"/desktop/lib/*.dart "$work/old/desktop/lib/"
mkdir "$work/old/tool"
cp "$previous/tool/gh.sh" "$work/old/tool/"
(
  cd "$work/old"
  sh tool/gh.sh install
  gh dai --version | grep -Fx "dai $(awk '/^version:/{print $2}' pubspec.yaml)"
  gh dai jobs add upgrade 30 'preserve this job'
  cat > seed.dart <<'DART'
import 'dart:io';
import 'agent.dart';
Future<void> main() async {
  await Session('pilot', Platform.environment['HOME']!).save([
    {'role':'user','content':'upgrade question'},
    {'role':'assistant','content':'preserve this reply'}
  ]);
}
DART
  dart seed.dart
)
db="$HOME/.dai/dai.sqlite"
mv "$db" "$work/original.sqlite"
cp "$work/original.sqlite" "$db"
sh tool/gh.sh update
test "$(gh dai --version)" = "dai $(awk '/^version:/{print $2}' pubspec.yaml)"
gh dai --search 'preserve this reply' | grep -F 'pilot'
gh dai sessions list --json | grep -F '"name":"pilot"'
gh dai sessions fork pilot branch --json | grep -F '"messages":2'
gh dai sessions show branch --limit 1 | grep -F 'preserve this reply'
gh dai --session pilot --context-turns 0 --plan | grep -F '"contextTurns":0'
gh dai sessions export pilot "$work"
set -- "$work"/dai-backup-*
test "$#" = 1
gh dai sessions restore "$1" pilot --json | grep -F '"status":"conflict"'
gh dai sessions restore "$1" recovered --json | grep -F '"status":"ready"'
gh dai sessions restore "$1" recovered --apply --json | grep -F '"status":"restored"'
gh dai sessions show recovered --limit 1 | grep -F "preserve this reply"
gh dai jobs list | grep -F 'preserve this job'
snapshot=$(gh dai state backup "$work")
gh dai state verify "$snapshot" | grep -F '"jobs":1'
HOME="$work/restored" gh dai state restore "$snapshot" --apply
HOME="$work/restored" gh dai sessions show branch --limit 1 | grep -F 'preserve this reply'
HOME="$work/restored" gh dai jobs list | grep -F 'preserve this job'
gh dai jobs remove upgrade
gh dai --profile examples/review.json --plan --dir . | grep -F '"readOnly":true'
gh extension remove dai
test -s "$db"
test ! -L "$XDG_DATA_HOME/gh/extensions/gh-dai"
cp "$work/original.sqlite" "$db"
(cd "$work/old" && dart agent.dart jobs list) | grep -F 'preserve this job'
(cd "$work/old" && dart agent.dart --search 'preserve this reply') | grep -F 'pilot'
echo 'Extension upgrade and original database recovery passed'
