#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
package="$here/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

step=$(sed -n '/^# platform-bump:agents$/,/^# platform-bump:agents-end$/p' "$package/bin/platform-bump.sh")
[[ -n "$step" ]] || fail 'the bump must keep the platform-bump:agents markers'
run_step() {
  (cd "$1" && TARGET=2.4.0 TARGET_LOGIC="$package" bash -c \
    'set -euo pipefail; snapshot_file() { printf "%s\n" "$1" >> snapshots.log; }; '"$step")
}

repo="$tmp/fullstack"
mkdir -p "$repo/backend" "$repo/frontend"
: > "$repo/backend/build.gradle.kts"
printf '{}\n' > "$repo/frontend/package.json"
printf '# Consumer rules\n' > "$repo/AGENTS.md"
printf '# Backend rules\n<!-- BEGIN platform-agents-backend v2.3.3 -->\nOld table.\n<!-- END platform-agents-backend -->\n' > "$repo/backend/AGENTS.md"
cp "$repo/backend/AGENTS.md" "$tmp/backend-before"
printf '# Consumer Claude notes\n' > "$repo/CLAUDE.md"
run_step "$repo" > /dev/null
grep -qxF '# Consumer rules' "$repo/AGENTS.md" || fail 'consumer rules must survive'
grep -qF '<!-- BEGIN platform-agents v2.4.0' "$repo/AGENTS.md" || fail 'root guidance must be installed'
cmp "$tmp/backend-before" "$repo/backend/AGENTS.md" || fail 'existing backend text must be preserved byte for byte'
[[ ! -e "$repo/frontend/AGENTS.md" && ! -e "$repo/frontend/CLAUDE.md" && ! -e "$repo/backend/CLAUDE.md" ]] ||
  fail 'the bump must keep its guidance in the root'
[[ "$(cat "$repo/CLAUDE.md")" == '# Consumer Claude notes' ]] || fail 'existing Claude notes must survive'
[[ "$(cat "$repo/snapshots.log")" == AGENTS.md ]] || fail 'only the root guidance is snapshotted for rollback'

repo="$tmp/backend-only"
mkdir "$repo"
: > "$repo/settings.gradle.kts"
run_step "$repo" > /dev/null
[[ "$(cat "$repo/CLAUDE.md")" == '@AGENTS.md' ]] || fail 'a missing root Claude import is created'
grep -qF '<!-- BEGIN platform-agents v2.4.0' "$repo/AGENTS.md" || fail 'backend-only consumers get root guidance'
if grep -q 'platform-agents-backend' "$repo/AGENTS.md"; then fail 'the bump must not generate a stack table'; fi
printf 'AGENTS.md\nCLAUDE.md\n' | diff -u - "$repo/snapshots.log"
cp "$repo/AGENTS.md" "$tmp/root-before"
run_step "$repo" > /dev/null
cmp "$tmp/root-before" "$repo/AGENTS.md" || fail 'repeating the bump must preserve the root block'
echo 'OK: platform-bump manages root guidance and preserves consumer-specific files'
