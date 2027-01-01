#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p "$HOME/.local/bin"
target="$HOME/.local/bin/dai"
if [ -e "$target" ] && [ "${1:-}" != "--update" ]; then
  echo "$target existiert bereits. Zum Ersetzen sh install.sh --update ausführen."
  exit 1
fi
dart pub get --offline || dart pub get
dart compile exe agent.dart -o "$target"
echo 'Installiert. Falls nötig, ergänze in ~/.zshrc die Zeile'
echo 'export PATH="$HOME/.local/bin:$PATH"'
