#!/usr/bin/env bash
# Lokalna próba ścieżki image-only na Dockerfile konsumenta, bez wysyłania obrazu do rejestru.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=../templates/tests/lib/workflow.sh
source "$(dirname "$0")/../templates/tests/lib/workflow.sh"
# shellcheck disable=SC2034 # workflow czyta funkcja block
workflow="$root/.github/workflows/deploy.yml"

tmp=$(mktemp -d)
image=""
cleanup() {
  if [[ -n "$image" ]]; then docker image rm "$image" >/dev/null 2>&1 || true; fi
  rm -rf "$tmp"
}
trap cleanup EXIT

cp -R "$root/templates/tests/fixtures/deployment-image/server" "$tmp/server"
cd "$tmp"
block image-version > read-image-version.sh
[[ -s read-image-version.sh ]] || fail 'deploy.yml must validate the caller image directory and version'
env IMAGE_DIRECTORY=server SINGLE_IMAGE=false SERVICE_IMAGES= HAS_MIGRATE=false HAS_WORKER=false \
  GITHUB_OUTPUT="$tmp/github-output" bash read-image-version.sh
version=$(sed -n 's/^image=//p' "$tmp/github-output")

cc -static -Os -o server/image-version server/version.c
image="platform-deployment-smoke:$version"
docker build --network none --tag "$image" --file server/Dockerfile server
actual=$(docker run --network none --rm "$image")
if [[ "$actual" != "$version" ]]; then
  echo "::error::The image reported an incorrect version, expected $version, got $actual."
  exit 1
fi
printf 'The caller image built and exited successfully with version %s.\n' "$version"
