# Debian runtime redistribution

## Reference review, 2027-01-01

For both amd64 and arm64 we verified the Debian trixie InRelease dated
2026-11-21 with the Debian keyring, then the Packages and Sources indexes,
the binary packages and all 12 files of the four source packages by SHA-256.
We staged both architectures from extracted packages, including gcc-14-base
for the libgcc copyright symlink. Both runtime manifests verified. No foreign
binaries were executed. These reference versions do not pin future apt runs.

| Binary package | Corresponding source | Applicable terms and distribution practice |
| --- | --- | --- |
| libc6 | glibc 2.41-12+deb13u5 | Primarily [LGPL-2.1-or-later](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html), with per-file exceptions. Provide matching library sources, preserve dynamic replacement and allow debugging of modifications. |
| libgcc-s1 | gcc-14 14.2.0-19 | GPL-3.0-or-later with [GCC Runtime Library Exception 3.1](https://www.gnu.org/licenses/gcc-exception-3.1.html). Keep the exception and corresponding source. Check eligibility if changing the compilation process. |
| libsqlite3-0 | sqlite3 3.46.1-7+deb13u2 | [Public-domain core](https://sqlite.org/copyright.html). Debian packaging carries separate GPL-2.0-or-later terms. Keep the package copyright and sources. |
| ca-certificates | ca-certificates 20250419+deb13u1 | Mozilla certificate data under [MPL-2.0](https://www.mozilla.org/en-US/MPL/2.0/), packaging under GPL-2.0-or-later. Retain the Mozilla attribution and make the source available alongside the bundle. |

These are separate components of the image. Keep the Debian copyright files
and common license texts in the image. The manifest covers staged shared
objects, loader, certificate bundle and package copyright files. It excludes
the Dart application, which has its own notices in /usr/share/doc/dai.

## Export and verify each platform

Build both targets with the same builder and cached runtime stage. Use a
fresh export directory. The source target downloads the exact source
revisions identified by dpkg, including patches and build descriptions.
If apt no longer serves a revision, use a matching Debian snapshot or
rebuild both targets together. Do not substitute newer sources.

```sh
set -eu
arch=amd64  # repeat on arm64
out="build/sources-$arch"
mkdir -p build
docker buildx build --platform "linux/$arch" --load -t "dai:$arch" .
docker buildx build --platform "linux/$arch" --target runtime-sources \
  --output "type=local,dest=$out" .
(cd "$out" && sha256sum -c SHA256SUMS)
id=$(docker create "dai:$arch")
trap 'docker rm "$id" >/dev/null' EXIT
for name in debian-packages.txt runtime.sha256; do
  docker cp "$id:/usr/share/doc/dai/$name" "build/$arch-$name"
  cmp "build/$arch-$name" "$out/$name"
done
```

Publish the verified export with the corresponding image, with equivalent
access and a clear link in its release notes. Keep the source available for
recipients. The export is a separate build output and is never uploaded by
the build. Record the image digest and the source archive digest together.
