#!/bin/sh
# Native builds only. This command never publishes or uploads an asset.
set -eu
cd "$(dirname "$0")/.."
mode=${1:-install}
case "$mode" in
  install|update) command -v gh >/dev/null || { echo 'GitHub CLI (gh) fehlt.' >&2; exit 1; } ;;
  package) ;;
  *) echo 'sh tool/gh.sh [install|update|package]' >&2; exit 2 ;;
esac
case "$(uname -s)" in
  Darwin) os=darwin ;;
  Linux) os=linux ;;
  *) echo 'Nur macOS oder Linux.' >&2; exit 2 ;;
esac
case "$(uname -m)" in
  arm64|aarch64) arch=arm64 ;;
  x86_64|amd64) arch=amd64 ;;
  *) echo 'Nicht unterstützte Architektur.' >&2; exit 2 ;;
esac
case "$mode" in
  package) dir="$PWD/build/release"; name="gh-dai-$os-$arch" ;;
  *) dir="$HOME/.local/share/dai/gh-dai"; name=gh-dai ;;
esac
mkdir -p "$dir"
if [ "$mode" = update ] && [ ! -f "$dir/.managed" ]; then
  echo 'Zuerst sh tool/gh.sh install ausführen.' >&2
  exit 1
fi
if [ "$mode" = install ] && [ -e "$dir/$name" ]; then
  echo 'Ziel belegt. Für eine vorhandene Installation update verwenden.' >&2
  exit 1
fi
tmp=$(mktemp -d "$dir/.build.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
dart pub get --offline || dart pub get
dart compile exe agent.dart -o "$tmp/$name"
"$tmp/$name" --version
if [ "$mode" = package ]; then
  dart tool/packaging/notices.dart "$tmp/notices"
  tar -czf "$tmp/$name.notices.tar.gz" -C "$tmp" notices
  mv "$tmp/$name.notices.tar.gz" "$dir/"
fi
mv "$tmp/$name" "$dir/$name"
if [ "$mode" = package ]; then
  cd "$dir"
  if command -v sha256sum >/dev/null; then
    sha256sum "$name" > "$name.sha256"
  else
    shasum -a 256 "$name" > "$name.sha256"
  fi
  echo "$dir/$name"
  exit 0
fi
if [ "$mode" = install ]; then
  if ! (cd "$dir" && gh extension install .); then
    rm -f "$dir/$name"
    exit 1
  fi
  touch "$dir/.managed"
fi
gh dai --version
