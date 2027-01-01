#!/bin/sh
# Native BuildKit verification. No registry push.
set -eu
cd "$(dirname "$0")/../.."
arch=$(docker version --format '{{.Server.Arch}}')
case "$arch" in amd64|arm64) ;; *) exit 2 ;; esac
version=$(awk '/^version:/{print $2}' pubspec.yaml)
mkdir -p build/private
out=$(mktemp -d "$PWD/build/private/container-$arch.XXXXXX")
image="dai:$version-$arch-${out##*.}"
docker buildx build --platform "linux/$arch" --load -t "$image" .
DAI_TEST_IMAGE="$image" sh test/packaging/test_docker.sh loaded
docker buildx build --platform "linux/$arch" --target runtime-sources \
  --output "type=local,dest=$out/sources" .
id=$(docker create "$image")
trap 'docker rm -v "$id" >/dev/null' EXIT
docker export "$id" -o "$out/rootfs.tar"
mkdir "$out/root"
tar -xf "$out/rootfs.tar" -C "$out/root"
sh tool/checks/check_runtime_export.sh "$out/root" "$out/sources"
docker image inspect --format '{{.Id}}' "$image" > "$out/image-id.txt"
echo "Verified $image with matching sources in $out/sources"
