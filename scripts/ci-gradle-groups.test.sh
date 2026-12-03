#!/usr/bin/env bash
# Podział pracy Gradle nie pomija żadnego modułu i zostawia niezależne wyniki po porażce.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=../templates/tests/lib/workflow.sh
source "$(dirname "$0")/../templates/tests/lib/workflow.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

extract_step "$root/.github/workflows/ci.yml" 'Build the selected modules' > "$tmp/build.sh"
[[ -s "$tmp/build.sh" ]] || fail 'CI must build the selected Maven group from the shared manifest'
mkdir "$tmp/gradle"
for module in build-logic failing passing; do
  mkdir "$tmp/gradle/$module"
  cat > "$tmp/gradle/$module/gradlew" <<'SH'
#!/usr/bin/env bash
module=${PWD##*/}
printf '%s %s\n' "$module" "$*" >> "$CALLS"
[[ "$module" != failing ]]
SH
done
printf '# Maven list\nbuild-logic a\nfailing b\npassing c\n' > "$tmp/gradle/maven-modules.txt"
export CALLS="$tmp/calls"

build() { (cd "$tmp" && MODULE_GROUP="$1" bash build.sh) > "$tmp/out" 2>&1; }
build build-logic || fail 'the build-logic group must run on its own'
[[ $(< "$CALLS") == 'build-logic --no-daemon -PplatformBuildLogicTestForks=2 build' ]] \
  || fail 'only build-logic must use the bounded TestKit fork count'

: > "$CALLS"
if build libraries; then fail 'a failing module must fail its group'; fi
actual=$(< "$CALLS")
expected='failing --no-daemon build
passing --no-daemon build'
[[ "$actual" == "$expected" ]] || fail 'a module failure must leave the following module to run'

printf '# No modules\n' > "$tmp/gradle/maven-modules.txt"
if build build-logic; then fail 'an empty group must fail instead of bypassing the build'; fi
grep -qF 'No Gradle modules' "$tmp/out" || fail 'name the empty group in its error'
printf 'OK: Platform CI partitions all Maven builds and retains failure signals\n'
