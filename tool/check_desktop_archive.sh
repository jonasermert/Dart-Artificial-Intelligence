#!/bin/sh
# Inspect a locally produced archive on its native platform.
set -eu
archive=${1:?expected a local desktop archive}
case "${2:-private}" in
  private) ;;
  distribution) test "$(uname -s)" = Darwin ;;
  *) exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tar -xzf "$archive" -C "$tmp"
for doc in LICENSE NOTICE THIRD_PARTY_LICENSES.md licenses/ATTRIBUTION.txt \
           licenses/MaterialIcons.txt licenses/Engine.txt licenses/Flutter.txt licenses/Dart.txt; do
  test -s "$tmp/$doc"
done
case "$(uname -s):$(uname -m)" in
  Linux:x86_64)
    app="$tmp/bundle"
    test -x "$app/dai_desktop"
    for file in "$app/dai_desktop" "$app/lib/libapp.so" "$app/lib/libflutter_linux_gtk.so"; do
      test -s "$file"
      ldd "$file" > "$tmp/deps"
      if grep 'not found' "$tmp/deps"; then exit 1; fi
    done ;;
  Darwin:arm64)
    app="$tmp/dai_desktop.app"
    lipo -verify_arch arm64 "$app/Contents/MacOS/dai_desktop"
    for name in App FlutterMacOS; do
      lipo -verify_arch arm64 "$app/Contents/Frameworks/$name.framework/$name"
    done
    codesign --verify --deep --strict "$app"
    if [ "${2:-private}" = distribution ]; then
      spctl --assess --type execute --verbose "$app"
      xcrun stapler validate "$app"
    fi ;;
  *) echo "Unsupported desktop architecture" >&2; exit 2 ;;
esac
notice=$(find "$app" -type f -path '*/flutter_assets/NOTICES.Z' -print)
test -s "$notice"
gzip -dc "$notice" > "$tmp/notices.txt"
for name in flutter dart sqlite3 skia; do grep -Fxq "$name" "$tmp/notices.txt"; done
echo "Desktop archive verified (${2:-private})."
