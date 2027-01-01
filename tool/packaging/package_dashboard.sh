#!/bin/sh
# Build locally without publishing the dashboard or changing its resolution.
set -eu
cd "$(dirname "$0")/../.."
sh tool/sqlite_wasm/build.sh
node tool/sqlite_wasm/check.mjs eval_dashboard/build/sqlite/sqlite3.wasm
(
  cd eval_dashboard
  flutter pub get --offline --enforce-lockfile || flutter pub get --enforce-lockfile
  # Keep the optional development download outside the web asset tree.
  tmp=$(mktemp -d build/.restore-XXXXXX)
  if [ -e web/sqlite3.wasm ]; then mv web/sqlite3.wasm "$tmp/original"; fi
  restore() {
    if [ -e "$tmp/original" ]; then
      mv "$tmp/original" web/sqlite3.wasm
    else
      rm -f web/sqlite3.wasm
    fi
    rmdir "$tmp"
  }
  trap restore EXIT
  cp build/sqlite/sqlite3.wasm web/sqlite3.wasm
  flutter build web --no-pub --no-web-resources-cdn
)
dart tool/packaging/flutter_notices.dart web
node tool/sqlite_wasm/check.mjs eval_dashboard/build/web/sqlite3.wasm
