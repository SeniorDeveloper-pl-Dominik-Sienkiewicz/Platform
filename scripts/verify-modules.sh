#!/usr/bin/env bash
# Zbiorcza walidacja tych samych modułów Maven co w CI. Nie publikujemy do Maven Local.
set -euo pipefail
cd "$(dirname "$0")/.."
options=(--no-daemon --no-parallel --max-workers=1 -PplatformBuildLogicTestForks=1)
install=(--frozen-lockfile --ignore-scripts)
frontend=false
for option in "$@"; do
  case "$option" in
    --offline) options+=(--offline); install+=(--offline) ;;
    --frontend) frontend=true ;;
    *) echo 'Usage: verify-modules.sh [--offline] [--frontend]' >&2; exit 2 ;;
  esac
done
modules=$(awk '!/^#/ && NF { print $1 }' gradle/maven-modules.txt)
[[ -n $modules ]] || { echo 'No Maven modules to verify.' >&2; exit 1; }
failed=()
while read -r module; do
  [[ $module =~ ^[a-z][a-z0-9-]*$ ]] || { echo 'Invalid module name.' >&2; exit 1; }
  echo "Building gradle/$module"
  if (cd "gradle/$module" && ./gradlew "${options[@]}" build) </dev/null; then
    echo "PASS gradle/$module"
  else
    failed+=("$module")
    echo "FAIL gradle/$module" >&2
  fi
done <<< "$modules"

check_pnpm() {
  local expected actual
  expected=$(node -p "require('./package.json').packageManager") || return 1
  actual=$(pnpm --version) || return 1
  if [[ "pnpm@$actual" != "$expected" ]]; then
    echo "Expected $expected, found pnpm@$actual." >&2
    return 1
  fi
  echo "$expected"
}

if [[ $frontend == true ]]; then
  if (cd frontend && node --version && check_pnpm && pnpm install "${install[@]}" &&
      pnpm lint && pnpm typecheck && pnpm -r --workspace-concurrency=1 --if-present test); then
    echo 'PASS frontend'
  else
    failed+=(frontend)
    echo 'FAIL frontend' >&2
  fi
fi

if (( ${#failed[@]} )); then
  printf 'Failed module: %s\n' "${failed[@]}" >&2
  exit 1
fi
echo 'All selected module checks passed.'
