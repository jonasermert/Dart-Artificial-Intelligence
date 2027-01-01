#!/bin/sh
# Native Debian check, independent of Docker and Pub. Never use a foreign loader.
set -eu
cd "$(dirname "$0")/../.."
case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) arch=amd64; loader=lib64/ld-linux-x86-64.so.2 ;;
  Linux/aarch64|Linux/arm64) arch=arm64; loader=lib/ld-linux-aarch64.so.1 ;;
  *) echo 'Run on native Debian AMD64 or ARM64.' >&2; exit 64 ;;
esac
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf -- "$tmp"' EXIT
root="$tmp/root"
sh tool/packaging/stage_runtime.sh "$root" "$arch"
if [ -s /var/lib/dpkg/status ]; then
  sh tool/packaging/runtime_manifest.sh "$root"
  (cd "$root" && sha256sum -c usr/share/doc/dai/runtime.sha256)
fi
test -x "$root/$loader"
test -s "$root/etc/ssl/certs/ca-certificates.crt"
test "$(stat -c %a "$root/data/.dai")" = 700
test "$(stat -c %a "$root/tmp")" = 1777
# Compile outside the checkout so Dart does not attempt package resolution.
cp --parents test/retrieval/test_system_sqlite.dart desktop/lib/retrieval/rag_models.dart \
  tool/rag_index/lib/persist.dart tool/rag_index/lib/refresh.dart \
  tool/rag_index/lib/system_sqlite.dart "$tmp/"
(cd "$tmp" && dart compile exe test/retrieval/test_system_sqlite.dart -o "$root/probe")
"$root/$loader" --inhibit-cache --library-path "$root/lib" --list "$root/probe" > "$tmp/deps"
# Fail if the staged loader resolves any linked library from the host.
awk -v prefix="$root/lib/" '$2 == "=>" && $1 !~ /^\// {
  if (index($3, prefix) != 1) { print "Unstaged library: " $1; bad=1 }
  count++
} END { if (bad || !count) exit 1 }' "$tmp/deps"
# Dart locates the embedded AOT payload via /proc/self/exe. Start the probe
# directly, then verify the actual dynamically loaded SQLite path.
unset LD_DEBUG_OUTPUT LD_PRELOAD
if ! LD_LIBRARY_PATH="$root/lib" LD_DEBUG=libs "$root/probe" 2>"$tmp/loader.log"; then
  tail -n 40 "$tmp/loader.log" >&2
  exit 1
fi
if ! grep -Fq "calling init: $root/lib/libsqlite3.so.0" "$tmp/loader.log"; then
  echo 'The probe did not load the staged SQLite library.' >&2
  exit 1
fi
echo "Native $arch staging checks passed. Docker was not run."
