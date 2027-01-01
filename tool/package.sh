#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(awk '/^version:/{print $2}' pubspec.yaml)
case "$version" in
  ''|*[!0-9A-Za-z.-]*) exit 2 ;;
esac
test "$(dart agent.dart --version)" = "dai $version"
sh tool/gh.sh package
case "$(uname -s)" in Darwin) os=darwin;; Linux) os=linux;; *) exit 2;; esac
case "$(uname -m)" in arm64|aarch64) arch=arm64;; amd64|x86_64) arch=amd64;; *) exit 2;; esac
dest="build/private/$version/$os-$arch"
mkdir -p "$dest"
asset="gh-dai-$os-$arch"
cp "build/release/$asset.notices.tar.gz" "$dest/"
cp "build/release/$asset" "build/release/$asset.sha256" "$dest/"
(
 cd "$dest"
 if command -v sha256sum >/dev/null; then sha256sum -c "$asset.sha256"; else shasum -a 256 -c "$asset.sha256"; fi
 test "$(./"$asset" --version)" = "dai $version"
)
printf 'version=%s\nplatform=%s\n' "$version" "$os-$arch" > "$dest/build.txt"
dart --version >> "$dest/build.txt" 2>&1
echo "Private package verified in $dest"
