#!/bin/sh
# Stage the minimal runtime from a Debian installation or extracted packages.
set -eu
dest=${1:?destination}
arch=${2:?architecture}
src=${3:-}
case "$arch" in
  amd64) triplet=x86_64-linux-gnu; loader=ld-linux-x86-64.so.2; loader_dir=lib64 ;;
  arm64) triplet=aarch64-linux-gnu; loader=ld-linux-aarch64.so.1; loader_dir=lib ;;
  *) echo 'Expected amd64 or arm64' >&2; exit 2 ;;
esac
mkdir -p "$dest/lib" "$dest/$loader_dir" "$dest/etc/ssl/certs" "$dest/data/.dai" "$dest/input" "$dest/tmp"
chmod 1777 "$dest/tmp"
chmod 700 "$dest/data/.dai"
lib="$src/usr/lib/$triplet"
cp -L "$lib/$loader" "$dest/$loader_dir/"
for name in libc.so.6 libdl.so.2 libm.so.6 libpthread.so.0 libresolv.so.2 libnss_dns.so.2 libnss_files.so.2 libsqlite3.so.0 libgcc_s.so.1; do
  cp -L "$lib/$name" "$dest/lib/"
done
etc="$dest/etc"
printf 'dai:x:1000:1000:dai:/data:/sbin/nologin\n' > "$etc/passwd"
printf 'dai:x:1000:\n' > "$etc/group"
printf 'hosts: files dns\n' > "$etc/nsswitch.conf"
common=${4:-$src}
cat "$common"/usr/share/ca-certificates/mozilla/*.crt > "$etc/ssl/certs/ca-certificates.crt"
for dep in libc6 libsqlite3-0 libgcc-s1 ca-certificates; do
  mkdir -p "$dest/usr/share/doc/$dep"
  cp "$common/usr/share/doc/$dep/copyright" "$dest/usr/share/doc/$dep/"
done
cp -R "$common/usr/share/common-licenses" "$dest/usr/share/"
