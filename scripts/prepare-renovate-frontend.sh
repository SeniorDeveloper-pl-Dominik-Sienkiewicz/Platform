#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

pnpm_version=$(jq -er '.packageManager | capture("\\Apnpm@(?<version>[0-9]+\\.[0-9]+\\.[0-9]+(?:-[0-9A-Za-z.-]+)?)\\z").version' frontend/package.json) || {
  echo 'frontend/package.json must pin an exact pnpm version' >&2
  exit 1
}

# Renovate przekazuje poleceniom konfigurację Git z poświadczeniami. Potomkowie dostają tylko środowisko narzędzi.
run_frontend_tool() {
  env -i "HOME=$HOME" "PATH=$PATH" "TMPDIR=${TMPDIR:-/tmp}" CI=true "$@"
}

(
  cd frontend
  run_frontend_tool npm exec --yes --ignore-scripts --package "pnpm@$pnpm_version" -- \
    pnpm install --lockfile-only --no-frozen-lockfile --ignore-scripts --ignore-pnpmfile
)
run_frontend_tool python3 -I scripts/sync-compatibility-matrix.py
