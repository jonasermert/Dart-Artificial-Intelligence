#!/bin/sh
# Exercise release checks on copies without modifying either build.
set -eu
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/assets" "$tmp/tool" "$tmp/build/web"
cp eval_dashboard/tool/setup_sqlite.dart "$tmp/tool/"
cp eval_dashboard/build/web/sqlite3.wasm "$tmp/build/web/"
check_wasm() {
  dart --packages="$PWD/eval_dashboard/.dart_tool/package_config.json" \
    "$tmp/tool/setup_sqlite.dart" --verify-build
}
check_wasm
printf 'changed' >> "$tmp/build/web/sqlite3.wasm"
if check_wasm >"$tmp/error" 2>&1; then exit 1; fi
grep -q 'Missing or changed release SQLite WASM' "$tmp/error"

# Use the common hosted package names to test the compressed path.
sed '/^sqlite3$/d' eval_dashboard/build/web/assets/NOTICES | gzip > "$tmp/assets/NOTICES.Z"
if dart tool/packaging/flutter_notices.dart desktop "$tmp/assets" >"$tmp/error" 2>&1; then exit 1; fi
grep -q 'Missing notices for .*sqlite3' "$tmp/error"
echo "Rejected changed WASM and missing SQLite attribution."
