#!/usr/bin/env bash
# Plan CI rozpoznaje pliki z dokładnej podstawy zdarzenia i zachowuje pełny zakres przy niepewności.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
[[ -f "$root/scripts/ci-plan.py" ]] || fail 'CI must have an executable change planner'

git -C "$tmp" init -q
git -C "$tmp" -c user.name=Fixture -c user.email=fixture@example.test commit --allow-empty -qm 'base'
base=$(git -C "$tmp" rev-parse HEAD)

change() {
  mkdir -p "$tmp/$(dirname "$1")"
  printf 'fixture\n' > "$tmp/$1"
  git -C "$tmp" add -- "$1"
  git -C "$tmp" -c user.name=Fixture -c user.email=fixture@example.test commit -qm "$1"
}

plan() {
  ( cd "$tmp" && env CI_EVENT="$1" CI_REF_TYPE="${2:-branch}" CI_BEFORE="${3:-}" CI_PR_BASE="${4:-}" \
    CI_FULL="${5:-false}" python3 "$root/scripts/ci-plan.py" )
}

expect() {
  grep -qxF "$2=true" <<< "$1" || fail "expected $2 to run; plan: $1"
}

skip() {
  grep -qxF "$2=false" <<< "$1" || fail "expected $2 to be skipped; plan: $1"
}

change 'docs/guide with spaces.md'
result=$(plan push branch "$base")
expect "$result" docs
for check in full templates workflows renovate gradle backend_image frontend frontend_image backend_smoke api deployment; do
  skip "$result" "$check"
done

docs_head=$(git -C "$tmp" rev-parse HEAD)
change '.github/workflows/deployment-checks.yml'
change 'templates/tests/deployment-channel.test.sh'
deploy_head=$(git -C "$tmp" rev-parse HEAD)
result=$(plan push branch "$docs_head")
for check in templates workflows deployment; do expect "$result" "$check"; done
for check in full docs renovate gradle backend_image frontend frontend_image backend_smoke api; do skip "$result" "$check"; done

change 'scripts/promote-image.sh'
result=$(plan pull_request branch '' "$deploy_head")
for check in templates deployment; do expect "$result" "$check"; done
for check in full workflows gradle frontend; do skip "$result" "$check"; done

change 'gradle/catalog/libs.versions.toml'
change 'frontend/packages/openapi/index.mjs'
result=$(plan push branch "$deploy_head")
for check in templates gradle frontend backend_image backend_smoke deployment; do expect "$result" "$check"; done
for check in full frontend_image renovate api; do skip "$result" "$check"; done

engine_head=$(git -C "$tmp" rev-parse HEAD)
change 'templates/Dockerfile.frontend'
change 'templates/tests/fixtures/openapi/example.yaml'
result=$(plan pull_request branch '' "$engine_head")
for check in templates frontend_image api; do expect "$result" "$check"; done
for check in full gradle frontend backend_image deployment; do skip "$result" "$check"; done

doc_contract_head=$(git -C "$tmp" rev-parse HEAD)
change 'docs/compatibility.md'
result=$(plan push branch "$doc_contract_head")
expect "$result" gradle
skip "$result" full
skip "$result" frontend

for result in "$(plan schedule)" "$(plan push tag "$base")" "$(plan push branch "$base" '' true)" \
  "$(plan pull_request branch)" "$(plan push branch --not-a-sha)" "$(plan workflow_dispatch)" \
  "$(plan push branch 0000000000000000000000000000000000000000)"; do
  expect "$result" full
  for check in templates workflows renovate gradle backend_image frontend frontend_image backend_smoke api deployment; do
    expect "$result" "$check"
  done
done

known_head=$(git -C "$tmp" rev-parse HEAD)
change $'future\ncomponent/file'
expect "$(plan push branch "$known_head")" full

printf 'OK: Platform CI runs the affected jobs and keeps the full verification for releases, scheduled runs and unknown changes.\n'
