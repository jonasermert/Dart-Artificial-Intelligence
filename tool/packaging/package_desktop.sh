#!/bin/sh
# Build the native desktop client locally. No upload or publication.
set -eu
cd "$(dirname "$0")/../.."
version=$(awk '/^version:/{print $2}' pubspec.yaml)
case "$version" in ''|*[!0-9A-Za-z.-]*) exit 2 ;; esac
test "$version" = "$(awk '/^version:/{print $2}' desktop/pubspec.yaml | cut -d+ -f1)"
case "$(uname -s):$(uname -m)" in
  Linux:x86_64)
    platform=linux-amd64
    (cd desktop && flutter --suppress-analytics build linux --release --no-pub)
    base=desktop/build/linux/x64/release
    bundle=bundle
    test -x "$base/$bundle/dai_desktop"
    test -s "$base/$bundle/lib/libapp.so"
    ldd "$base/$bundle/dai_desktop" > "$base/dependencies.txt"
    if grep 'not found' "$base/dependencies.txt"; then exit 1; fi ;;
  Darwin:arm64)
    platform=darwin-arm64
    (cd desktop && flutter --suppress-analytics build macos --release --no-pub)
    base=desktop/build/macos/Build/Products/Release
    bundle=dai_desktop.app
    lipo -verify_arch arm64 "$base/$bundle/Contents/MacOS/dai_desktop" ;;
  *) echo 'Use Linux x64 or an Apple Silicon Mac.' >&2; exit 2 ;;
esac
dest="build/private/$version/$platform"
mkdir -p "$dest"
asset="dai-desktop-$platform.tar.gz"
assets=$(find "$base/$bundle" -type f -name NOTICES.Z -path "*/flutter_assets/NOTICES.Z" -print)
test -f "$assets"
dart tool/packaging/flutter_notices.dart desktop "$(dirname "$assets")"
COPYFILE_DISABLE=1 tar -czf "$dest/$asset" LICENSE NOTICE -C "$PWD/docs/legal" THIRD_PARTY_LICENSES.md -C "$PWD/desktop/build" licenses -C "$PWD/$base" "$bundle"
(
  cd "$dest"
  tar -tzf "$asset" >/dev/null
  if command -v sha256sum >/dev/null; then
    sha256sum "$asset" > "$asset.sha256"
    sha256sum -c "$asset.sha256"
  else
    shasum -a 256 "$asset" > "$asset.sha256"
    shasum -a 256 -c "$asset.sha256"
  fi
)
sh tool/checks/check_desktop_archive.sh "$dest/$asset"
echo "Private desktop package verified in $dest"
