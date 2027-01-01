#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/image"; rmdir "$tmp"' EXIT
docker build --iidfile "$tmp/image" .
image=$(cat "$tmp/image")
docker run --rm --network none "$image" eval --help | grep 'dai eval replay'
docker run --rm --network none "$image" --version
