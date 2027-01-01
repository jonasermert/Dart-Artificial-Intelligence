#!/bin/sh
# Build the regular (non-cipher) module with the sqlite3.dart 2.9.4 release flags.
set -eu
cd "$(dirname "$0")/../.."
repo=$PWD
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "Use a Debian 13 amd64 builder" >&2; exit 1; }
out="$repo/eval_dashboard/build/sqlite"
cache="$repo/build/sqlite-inputs"
mkdir -p "$out" "$cache"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir tools bindings notices
while read -r hash url; do
  file="$cache/${url##*/}"
  if [ ! -f "$file" ]; then
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 --max-time 180 "$url" -o download
    echo "$hash  download" | sha256sum -c --quiet -
    mv download "$file"
  fi
  echo "$hash  $file" | sha256sum -c -
  case "$file" in
    *.deb) dpkg-deb -x "$file" tools ;;
    *sqlite3-2.9.4.tar.gz) tar xzf "$file" -C bindings ;;
    *sqlite-autoconf*) tar xzf "$file" --strip-components=1 sqlite-autoconf-3500400/sqlite3.c sqlite-autoconf-3500400/sqlite3.h ;;
  esac
done < "$repo/tool/sqlite_wasm/inputs.sha256"
sysroot="$work/tools/usr"
export PATH="$sysroot/bin:$sysroot/lib/llvm-19/bin:$PATH"
export LD_LIBRARY_PATH="$sysroot/lib/x86_64-linux-gnu"
export LC_ALL=C
cp bindings/assets/wasm/* .
dart bindings/tool/wasm_symbols.dart symbols
clang-19 --target=wasm32-unknown-wasi -std=c23 -Oz -DNDEBUG -flto -o base.wasm -I. \
  -DSQLITE_ENABLE_SESSION -DSQLITE_ENABLE_PREUPDATE_HOOK -D_HAVE_SQLITE_CONFIG_H \
  -D__WASM__ -mcpu=generic -mexec-model=reactor -fno-stack-protector \
  -fno-stack-clash-protection -Wl,--import-memory --sysroot "$sysroot" \
  os_web.c helpers.c sqlite3.c @symbols
wasm-ctor-eval -c _initialize base.wasm -o init.wasm
wasm-opt --strip --strip-producers -c -O4 init.wasm -o sqlite3.wasm
sha256sum -c "$repo/tool/sqlite_wasm/output.sha256"
cp bindings/LICENSE notices/sqlite3-dart.txt
cp "$sysroot/share/doc/wasi-libc/copyright" notices/wasi-libc.txt
cp "$sysroot/share/doc/libclang-rt-19-dev-wasm32/copyright" notices/compiler-rt.txt
cp /usr/share/common-licenses/CC0-1.0 /usr/share/common-licenses/Apache-2.0 notices/
cp "$repo/tool/sqlite_wasm/"*.sha256 notices/
cp -R notices "$out/"
cp sqlite3.wasm "$out/"
