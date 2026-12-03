#!/usr/bin/env bash
# Wydanie publikuje dopiero po zielonym CI na otagowanym commicie.
#
# Struktura: release.yml woła ci.yml jako `verify`, każdy job publikujący go wymaga, a job npm z `packages: write`
# niczego nie buduje. Że ci.yml da się wołać, że `needs` wskazuje istniejący job i że job czyta wyjścia tylko jobów,
# których wymaga, sprawdza w CI actionlint. Zachowanie: strażnik tag<->wersja jest wycinany z release.yml między
# znacznikami i uruchamiany bez zmian, więc test uruchamia dostarczany kod.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
release="$root/.github/workflows/release.yml"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  local message="$1"
  echo "FAIL: $message" >&2
  exit 1
}

job_block() {
  local job="$1"
  awk -v job="$job" '
    /^jobs:[[:space:]]*$/ { in_jobs = 1; next }
    in_jobs && /^[^[:space:]#]/ { exit }
    in_jobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { selected = ($1 == job ":"); next }
    selected { print }
  ' "$release"
}

# The block goes in as a here-string, not a pipe: awk exits at the first `needs:`, and a job block
# larger than the writer's buffer would then die of SIGPIPE, which pipefail turns into a silent exit.
job_needs() {
  local job="$1"
  local block
  block=$(job_block "$job")
  awk '
    /^    needs:/ {
      line = $0
      sub(/^    needs:[[:space:]]*/, "", line)
      sub(/[[:space:]]*#.*/, "", line)
      if (line == "") { block = 1; next }
      gsub(/[][[:space:]]/, "", line)
      count = split(line, items, ",")
      for (i = 1; i <= count; i++) if (items[i] != "") print items[i]
      exit
    }
    block && /^      - / { item = $0; sub(/^      - /, "", item); print item; next }
    block { exit }
  ' <<<"$block"
}

# Whether a non-comment line of a job, padded with one space on each side, matches the ERE.
# The pattern travels through ENVIRON because `awk -v` would rewrite its backslash escapes.
job_mentions() {
  local job="$1"
  local pattern="$2"
  local block
  block=$(job_block "$job")
  PATTERN="$pattern" awk '
    !/^[[:space:]]*#/ && (" " $0 " ") ~ ENVIRON["PATTERN"] { found = 1 }
    END { exit !found }
  ' <<<"$block"
}

assert_needs() {
  local job="$1"
  local need="$2"
  local needs
  needs=$(job_needs "$job")
  grep -qx -- "$need" <<<"$needs" || fail "release.yml job '$job' must need '$need'"
  return 0
}

extract_block() {
  local marker="$1"
  local target="$2"
  awk -v start_marker="# >>> $marker" -v end_marker="# <<< $marker" '
    index($0, start_marker) { inside = 1; next }
    index($0, end_marker) { inside = 0 }
    inside
  ' "$release" > "$target"
  [[ -s "$target" ]] || fail "release.yml has no '$marker' block between its markers"
  return 0
}

# --- Structure -------------------------------------------------------------------------------
awk '
  /^permissions:[[:space:]]*$/ { selected = 1; next }
  selected && /^[^[:space:]#]/ { exit }
  selected && $2 == "write" { writable = 1 }
  selected && $1 == "contents:" && $2 == "read" { found = 1 }
  END { exit !(found && !writable) }
' "$release" || fail 'release.yml must declare top-level permissions: contents: read and nothing writable'

verify_block=$(job_block verify)
grep -Eq '^    uses: \./\.github/workflows/ci\.yml[[:space:]]*$' <<<"$verify_block" \
  || fail "release.yml job 'verify' must call ./.github/workflows/ci.yml"

for job in gradle npm; do
  assert_needs "$job" verify
done

if job_mentions npm '[[:space:]]build[[:space:]]'; then
  fail "release.yml job 'npm' holds packages: write and must not run any build"
fi

# --- Tag <-> version guard -------------------------------------------------------------------
guard="$tmp/guard.sh"
extract_block tag-version-bijection "$guard"
V=1.2.3 GITHUB_REF=refs/tags/v1.2.3 bash "$guard" >/dev/null || fail 'guard must accept the tag matching platformVersion'
if V=1.2.3 GITHUB_REF=refs/heads/main bash "$guard" >/dev/null 2>&1; then
  fail 'guard must reject a dispatch from a branch'
fi
if V=1.2.3 GITHUB_REF=refs/tags/v1.2.4 bash "$guard" >/dev/null 2>&1; then
  fail 'guard must reject a tag that differs from platformVersion'
fi

# --- Tag on main guard -----------------------------------------------------------------------
# Strażnik biegnie w płytkim klonie taga, jak po actions/checkout, z originem w lokalnym repo bare.
# v1.2.3 leży na main, który poszedł dalej; v1.2.4 leży tylko na gałęzi bocznej.
ancestry="$tmp/ancestry.sh"
extract_block main-ancestry "$ancestry"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
origin="$tmp/origin.git"
seed="$tmp/seed"
git init -q --bare "$origin"
git init -q -b main "$seed"
commit() { git -C "$seed" -c user.name=fixture -c user.email=fixture@example.invalid commit -q --allow-empty -m "$1"; }
commit 'chore: base'
git -C "$seed" -c user.name=fixture -c user.email=fixture@example.invalid tag -a v1.2.3 -m v1.2.3
commit 'feat: later work on main'
git -C "$seed" switch -q -c side v1.2.3
commit 'chore: release from a side branch'
git -C "$seed" -c user.name=fixture -c user.email=fixture@example.invalid tag -a v1.2.4 -m v1.2.4
git -C "$seed" push -q "$origin" main v1.2.3 v1.2.4

run_ancestry() {
  local tag="$1"
  local clone="$tmp/clone-$tag"
  git clone -q --depth=1 --branch "$tag" "file://$origin" "$clone" 2>/dev/null
  (cd "$clone" && V="${tag#v}" GITHUB_REF="refs/tags/$tag" GITHUB_SHA=$(git rev-parse HEAD) bash -e "$ancestry") > "$tmp/out" 2>&1
}
run_ancestry v1.2.3 || fail 'guard must accept a tag whose commit is on main, even after main moved on'
if run_ancestry v1.2.4; then
  fail 'guard must reject a tag whose commit is not on main'
fi
grep -q '::error::' "$tmp/out" || fail 'a tag off main must be reported as a workflow error'

echo 'OK: Release publishes only after green CI on the tagged commit'
