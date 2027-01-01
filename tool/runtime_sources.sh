#!/bin/sh
# Used only by the optional Docker source export stage.
set -eu
dir=/rootfs/usr/share/doc/dai
list=/etc/apt/sources.list.d/debian.sources
grep -q '^Types: deb$' "$list"
sed -i 's/^Types: deb$/Types: deb deb-src/' "$list"
apt-get update
mkdir /export
cd /export
cp "$dir/debian-packages.txt" "$dir/runtime.sha256" .
while read -r binary version arch source revision; do
  apt-get source --download-only --only-source "$source=$revision"
  test -s "${source}_${revision#*:}.dsc"
done < debian-packages.txt
sha256sum ./* > SHA256SUMS
