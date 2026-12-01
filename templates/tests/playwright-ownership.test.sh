#!/usr/bin/env bash
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/workflow.sh
source "$(dirname "$0")/lib/workflow.sh"
versions="$root/frontend/packages/versions"
# shellcheck source-path=SCRIPTDIR source=../../frontend/packages/versions/test/bump-fixture.sh
source "$versions/test/bump-fixture.sh"

target=9.9.9
scope='seniordeveloper-pl-dominik-sienkiewicz'
package="$fixture_work/staging/package"
mkdir -p "$package/bin" "$package/migrations/lib"
cp "$versions/versions.json" "$package/"
cp "$versions/bin/check.mjs" "$package/bin/"
cp "$versions/migrations/lib/frontend-companions.mjs" "$package/migrations/lib/"
printf '{"name":"@%s/versions","version":"%s"}\n' "$scope" "$target" > "$package/package.json"
export PLAYWRIGHT_TEST_TARBALL="$fixture_work/$scope-versions-$target.tgz"
tar -czf "$PLAYWRIGHT_TEST_TARBALL" -C "$fixture_work/staging" package

# Atrapa rejestru podaje rzeczywisty kanon z testowanego checkoutu.
cat > "$fixture_work/bin/npm" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  pack) cp "$PLAYWRIGHT_TEST_TARBALL" "$4/" ;;
  install)
    [[ "$*" == 'install --package-lock-only --ignore-scripts' ]]
    printf '%s\n' "$*" >> "$FAKE_NPM_LOG"
    ;;
  *) exit 88 ;;
esac
STUB

# shellcheck disable=SC2034 # workflow czyta lib/workflow.sh
workflow="$root/.github/workflows/frontend-ci.yml"
extract_step "$workflow" 'E2E (Playwright)' > "$fixture_work/e2e.sh"
[[ -s "$fixture_work/e2e.sh" ]] || fail 'frontend-ci must have a Playwright E2E step'
# shellcheck disable=SC2016 # Dosłowne wyrażenie GitHuba.
[[ "$(step_condition "$workflow" 'E2E (Playwright)')" == '        if: ${{ inputs.run-e2e }}' ]] ||
  fail 'run-e2e must control the Playwright step'
export npm_config_cache="$fixture_work/npm-cache" npm_config_offline=true

prepare_consumer() {
  local dir=$1
  jq -n --arg scope "$scope" --arg version "$local_version" '{
    name: "playwright-ownership-fixture",
    scripts: {"test:e2e": "playwright test"},
    devDependencies: {
      ("@" + $scope + "/versions"): "2.3.2", react: "19.0.0", "@playwright/test": $version,
      "@eslint/js": "9.0.0", globals: "16.0.0", "@eslint/compat": "1.0.0"
    },
    overrides: {
      "@playwright/test": $version,
      "eslint": {"@eslint/js":"9.0.0", "globals":"16.0.0", "@eslint/compat":"1.0.0"}
    }
  }' > "$dir/frontend/package.json"
  printf 'jobs:\n  frontend:\n    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/frontend-ci.yml@v2.3.2\n' \
    > "$dir/.github/workflows/ci.yml"
}

for local_version in 1.65.0 1.65.1; do
  dir=$(FIXTURE_EXTRA=prepare_consumer consumer "web-$local_version" 2.3.2)
  : > "$FAKE_NPM_LOG"
  FAKE_USER_CODE=200 FAKE_SCOPES='read:packages' FAKE_YANKED='' bump "$dir" "$target"
  [[ $rc -eq 0 ]] || { cat "$dir.log"; fail "bump failed for Playwright $local_version"; }
  react=$(jq -r '.versions.react' "$package/versions.json")
  jq -e --arg pin "@$scope/versions" --arg target "$target" --arg local_version "$local_version" --arg react "$react" '
    .devDependencies[$pin] == $target and .devDependencies.react == $react and
    .devDependencies["@playwright/test"] == $local_version and .overrides["@playwright/test"] == $local_version
  ' "$dir/frontend/package.json" >/dev/null || fail "bump must preserve the local Playwright $local_version pin and override"
  jq -e '
    .devDependencies["@eslint/js"] == "9.0.0" and .devDependencies.globals == "16.0.0" and
    .devDependencies["@eslint/compat"] == "1.0.0" and
    .overrides.eslint == {"@eslint/js":"9.0.0", "globals":"16.0.0", "@eslint/compat":"1.0.0"}
  ' "$dir/frontend/package.json" >/dev/null || fail 'bump must preserve the app-owned ESLint declarations and overrides'
  grep -qx 'install --package-lock-only --ignore-scripts' "$FAKE_NPM_LOG" || fail 'bump must refresh the lockfile'
  (cd "$dir/frontend" && node "$package/bin/check.mjs") || fail 'the bumped manifest must pass the version guard'

  mkdir -p "$dir/frontend/node_modules/.bin"
  cat > "$dir/frontend/node_modules/.bin/playwright" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
version=$(node -p 'require("./package.json").devDependencies["@playwright/test"]')
printf '%s %s\n' "$version" "$*" >> "$PLAYWRIGHT_TEST_LOG"
STUB
  chmod +x "$dir/frontend/node_modules/.bin/playwright"
  (cd "$dir/frontend" && PLAYWRIGHT_TEST_LOG="$dir/playwright.log" bash -e "$fixture_work/e2e.sh")
  printf '%s install --with-deps chromium\n%s test\n' "$local_version" "$local_version" |
    diff -u - "$dir/playwright.log" || fail "frontend-ci must install browsers and run E2E using local Playwright $local_version"
done

echo 'OK: Platform bumps its own pins while frontend-ci runs the app-owned Playwright CLI'
