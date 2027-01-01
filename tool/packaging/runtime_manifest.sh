#!/bin/sh
# Run in the runtime build stage, before copying files to scratch.
set -eu
root=${1:?staged filesystem}
dir="$root/usr/share/doc/dai"
mkdir -p "$dir"
for pkg in libc6 libgcc-s1 libsqlite3-0 ca-certificates; do
  test -s "$root/usr/share/doc/$pkg/copyright"
  dpkg-query -W -f='${Package} ${Version} ${Architecture} ${source:Package} ${source:Version}\n' "$pkg"
done > "$dir/debian-packages.txt"
awk 'NF != 5 {exit 1} END {if (NR != 4) exit 1}' "$dir/debian-packages.txt"
(
  cd "$root"
  set -- lib/* etc/ssl/certs/ca-certificates.crt usr/share/doc/*/copyright
  if [ -d lib64 ]; then set -- "$@" lib64/*; fi
  sha256sum "$@" > usr/share/doc/dai/runtime.sha256
)
