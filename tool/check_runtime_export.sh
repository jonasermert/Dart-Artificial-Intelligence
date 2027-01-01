#!/bin/sh
# Compare a locally built image filesystem with its corresponding source export.
set -eu
root=$(cd "${1:?image root}" && pwd)
sources=$(cd "${2:?source export}" && pwd)
check_hashes() {
  if command -v sha256sum >/dev/null; then sha256sum -c "$1"
  else shasum -a 256 -c "$1"; fi
}
cd "$root"
doc=usr/share/doc/dai
for name in LICENSE NOTICE THIRD_PARTY_LICENSES.md dart.txt sqlite3.txt crypto.txt; do
  test -s "$doc/$name"
done
for name in runtime.sha256 debian-packages.txt; do
  cmp "$doc/$name" "$sources/$name"
done
check_hashes "$doc/runtime.sha256"
cd "$sources"
check_hashes SHA256SUMS
awk 'NF != 5 || seen[$1]++ { exit 1 }
  END { if (NR != 4 || !seen["libc6"] || !seen["libgcc-s1"] ||
             !seen["libsqlite3-0"] || !seen["ca-certificates"]) exit 1 }' debian-packages.txt
while read -r pkg version arch source revision; do
  dsc="${source}_${revision#*:}.dsc"
  grep -Fxq "Source: $source" "$dsc"
  grep -Fxq "Version: $revision" "$dsc"
  test -s "$root/usr/share/doc/$pkg/copyright"
  sums=$(awk '/^Checksums-Sha256:/ { active=1; next }
    /^[^ ]/ { active=0 }
    active && NF==3 && length($1)==64 && $3 !~ /\// { print $1 "  " $3 }' "$dsc")
  test -n "$sums"
  printf '%s\n' "$sums" | check_hashes -
done < debian-packages.txt
echo 'Runtime files, license notices and source package checks passed.'
