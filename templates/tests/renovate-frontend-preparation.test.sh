#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

fail() { echo "FAIL: $*" >&2; exit 1; }
workflow=.github/workflows/daily-dependencies.yml
command='bash scripts/prepare-renovate-frontend.sh'

jq -e --arg command "$command" 'any(.packageRules[];
  (.matchManagers // [] | sort) == ["custom.regex", "npm"] and
  (.matchFileNames // [] | index("frontend/packages/versions/versions.json")) != null and
  .postUpgradeTasks == {
    commands: [$command], executionMode: "branch", fileFilters: ["frontend/pnpm-lock.yaml", "docs/compatibility.md"]
  })' renovate.json >/dev/null ||
  fail 'Renovate must prepare npm and canon-only updates once per branch before committing'

allowed=$(sed -n "s/^ *RENOVATE_ALLOWED_COMMANDS: '\(.*\)'$/\1/p" "$workflow")
jq -e '. == ["^bash scripts/prepare-renovate-frontend\\.sh$"]' <<< "$allowed" >/dev/null ||
  fail 'the updater must allow only the frontend preparation script'
if grep -Eq 'pnpm (install|lock)|frontend/pnpm-lock\.yaml' "$workflow"; then
  fail 'the Gradle preparation and attachment jobs must leave the pnpm lockfile to Renovate'
fi
grep -Fq 'select(.catalog)' "$workflow" || fail 'the preparation jobs must run only for catalog PRs'

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture"/{bin,repo/frontend,repo/scripts}
cp scripts/prepare-renovate-frontend.sh "$fixture/repo/scripts/"
export PATH="$fixture/bin:$PATH"

cat > "$fixture/bin/npm" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")/.." && pwd)
[[ "$PWD" == "$fixture/repo/frontend" ]]
[[ "$*" == 'exec --yes --ignore-scripts --package pnpm@12.25.1 -- pnpm install --lockfile-only --no-frozen-lockfile --ignore-scripts --ignore-pnpmfile' ]]
[[ -z ${GIT_CONFIG_VALUE_0+x}${RENOVATE_TOKEN+x}${GH_TOKEN+x} ]]
echo npm >> "$fixture/calls"
if [[ -f "$fixture/npm-status" ]]; then exit "$(cat "$fixture/npm-status")"; fi
EOF
cat > "$fixture/bin/python3" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")/.." && pwd)
[[ "$PWD" == "$fixture/repo" && "$*" == '-I scripts/sync-compatibility-matrix.py' ]]
[[ -z ${GIT_CONFIG_VALUE_0+x}${RENOVATE_TOKEN+x}${GH_TOKEN+x} ]]
echo matrix >> "$fixture/calls"
EOF
chmod +x "$fixture/bin/npm" "$fixture/bin/python3"

pin="$fixture/repo/frontend/package.json"
prepare() (
  cd "$fixture/repo"
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=credential.helper GIT_CONFIG_VALUE_0=fixture
  export RENOVATE_TOKEN=fixture GH_TOKEN=fixture
  bash scripts/prepare-renovate-frontend.sh
)
printf '%s\n' '{"packageManager":"pnpm@12.25.1"}' > "$pin"
prepare || fail 'the wrapper must use pnpm from the updated branch and then synchronize the matrix'
[[ $(cat "$fixture/calls") == $'npm\nmatrix' ]] || fail 'the matrix must be synchronized after resolving pnpm'

: > "$fixture/calls"
echo 42 > "$fixture/npm-status"
if prepare; then fail 'a pnpm failure must fail frontend preparation'; fi
[[ $(cat "$fixture/calls") == npm ]] || fail 'a failed lockfile update must stop before updating the matrix'

: > "$fixture/calls"
for invalid_pin in '{"packageManager":"pnpm@latest"}' '{"packageManager":"pnpm@12.25.1\nextra"}'; do
  printf '%s\n' "$invalid_pin" > "$pin"
  if prepare >/dev/null 2>&1; then fail 'a non-exact pnpm version must be rejected'; fi
done
[[ ! -s "$fixture/calls" ]] || fail 'an invalid pnpm pin must not execute a package manager'
echo 'OK: Renovate prepares the pinned pnpm lockfile and compatibility matrix before its first commit'
