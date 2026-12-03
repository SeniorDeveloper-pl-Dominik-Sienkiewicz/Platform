#!/usr/bin/env bash
# Wydanie buduje bez cache Gradle: stage-maven nigdy, a joby Gradle w ci.yml i smoke backend-ci na tagu.
# Cache zapisany przez gałąź albo PR nie może wejść do artefaktów, które release.yml publikuje.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/workflow.sh
source "$(dirname "$0")/lib/workflow.sh"
release="$root/.github/workflows/release.yml"
ci="$root/.github/workflows/ci.yml"
backend="$root/.github/workflows/backend-ci.yml"
on_tag="\${{ startsWith(github.ref, 'refs/tags/') }}"

# setup_gradle_inputs <plik> [job]: dla każdego kroku setup-gradle wiersz `---`, a po nim jego wiersze `with:`.
setup_gradle_inputs() {
  local file="$1"
  local scope
  if [[ -n "${2:-}" ]]; then scope=$(workflow="$file" job "$2"); else scope=$(cat "$file"); fi
  awk '
    /^      - uses: gradle\/actions\/setup-gradle@/ { inside = 1; print "---"; next }
    inside && /^        / { print; next }
    { inside = 0 }
  ' <<<"$scope"
}

# assert_cache <opis> <wartość cache-disabled> <plik> [job]: każdy krok setup-gradle ustawia tę wartość.
assert_cache() {
  local what="$1"
  local value="$2"
  local inputs steps disabled
  inputs=$(setup_gradle_inputs "${@:3}")
  steps=$(grep -c '^---$' <<<"$inputs" || true)
  disabled=$(grep -cxF "          cache-disabled: $value" <<<"$inputs" || true)
  (( steps > 0 )) || fail "$what has no setup-gradle step"
  (( disabled == steps )) || fail "$what: every setup-gradle step must set cache-disabled: $value ($disabled of $steps do)"
  return 0
}

assert_cache "release.yml job 'stage-maven'" true "$release" stage-maven
assert_cache "ci.yml job 'gradle'" "$on_tag" "$ci" gradle

input=$(awk '
  /^      gradle-cache-disabled:[[:space:]]*$/ { inside = 1; next }
  inside && /^        / { print; next }
  { inside = 0 }
' "$backend")
grep -qxF '        type: boolean' <<<"$input" || fail 'backend-ci.yml must declare the boolean input gradle-cache-disabled'
grep -qxF '        default: false' <<<"$input" || fail 'gradle-cache-disabled must default to false, so consumers keep the cache'
assert_cache 'backend-ci.yml' "\${{ inputs.gradle-cache-disabled }}" "$backend"

workflow="$ci"
grep -qxF "      gradle-cache-disabled: $on_tag" <<<"$(job backend-ci-smoke)" \
  || fail "ci.yml job 'backend-ci-smoke' must pass gradle-cache-disabled: $on_tag"

echo 'OK: release builds restore no Gradle cache written by branches or pull requests'
