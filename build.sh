#!/usr/bin/env bash
# Builds the mod and writes artifacts straight to ./dist on the host.
# Wraps the docker build --output invocation because plain `docker build .`
# can only ever produce an image — Docker has no way to write to the host
# filesystem during a build without --output (or a docker create+cp after).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
docker build --target artifacts --output type=local,dest=./dist .
echo "Artifacts written to $(pwd)/dist"
