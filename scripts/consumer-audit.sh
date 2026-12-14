#!/usr/bin/env bash
# consumer-audit.sh — macierz adopcji Platform w repozytoriach z scripts/consumers.txt: pin, wrapper
# Gradle, obraz runtime, artefakty JVM i npm, forma referencji reusable workflowów, caller
# platform-bump.yml i gałęzie Renovate.
#
#   scripts/consumer-audit.sh              # na żywo: wyłącznie GET przez `gh api` (wymaga `gh auth login`)
#   scripts/consumer-audit.sh --from DIR   # offline: DIR/<owner>/<name>/ z plikami repo i branches.txt
#
# Wynik opisuje prywatne repozytoria: uruchamiaj lokalnie przed ./scripts/release.sh, nie w CI ani w publicznym logu.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
consumers="${CONSUMERS_FILE:-$root/scripts/consumers.txt}"
platform_repo_pattern="${PLATFORM_REPO:-(SeniorDeveloper-pl-Dominik-Sienkiewicz|DominikSienkiewicz)/Platform}"

usage() { echo "Usage: $0 [--from DIR] [--discover]" >&2; }

repos() {
  awk '!/^[[:space:]]*(#|$)/ { print $1, ($2 == "" ? "full" : $2) }' "$consumers"
}

# Pliki, z których audyt czyta: tylko one są pobierane.
relevant() {
  grep -E '(^|/)(settings\.gradle\.kts|gradle\.properties|build\.gradle\.kts|Dockerfile)$|(^|/)gradle/wrapper/gradle-wrapper\.properties$|^frontend/package\.json$|^\.github/workflows/[^/]+\.ya?ml$' || true
}

fetch() {
  local repo=$1 dir=$2 path
  mkdir -p "$dir"
  gh api --method GET "repos/$repo/git/trees/HEAD?recursive=1" \
    --jq '.tree[] | select(.type == "blob") | .path' > "$dir/.tree" || return 1
  while IFS= read -r path; do
    mkdir -p "$dir/$(dirname "$path")"
    gh api --method GET -H 'Accept: application/vnd.github.raw+json' "repos/$repo/contents/$path" > "$dir/$path" || return 1
  done < <(relevant < "$dir/.tree")
  gh api --method GET --paginate "repos/$repo/branches" --jq '.[].name' > "$dir/branches.txt" || return 1
}

# --- parsowanie: czyta wyłącznie katalog, bez sieci ---

files() { (cd "$1" && find . -type f -name "$2" | sed 's|^\./||' | sort); }

concat() {
  local f
  files "$1" "$2" | while IFS= read -r f; do cat "$1/$f"; done
}

# awk zamiast head: head kończy się wcześniej, a SIGPIPE w potoku z pipefail przerwałby skrypt.
first() { awk 'NR == 1'; }

shortest() { awk '{ print length($0) "\t" $0 }' | sort -n | first | cut -f2-; }

pin() {
  local version
  version=$(concat "$1" settings.gradle.kts | sed -nE 's/.*id\("seniordev\.settings-conventions"\)[[:space:]]+version[[:space:]]+"([^"]+)".*/\1/p' | first)
  [ -n "$version" ] || version=$(concat "$1" gradle.properties | sed -nE 's/^platformVersion[[:space:]]*=[[:space:]]*([^[:space:]]+).*/\1/p' | first)
  [ -n "$version" ] || version=$(workflow_uses "$1" | sed -nE 's/.*@v([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' | sort -V | tail -n 1)
  echo "${version:-—}"
}

wrapper() {
  local file version=""
  file=$(files "$1" gradle-wrapper.properties | shortest)
  [ -z "$file" ] || version=$(sed -nE 's/^distributionUrl=.*gradle-([0-9][^-]*)-(bin|all)\.zip.*/\1/p' "$1/$file")
  echo "${version:-—}"
}

runtime_image() {
  local file image=""
  file=$(files "$1" Dockerfile | grep -v '^frontend/' | shortest || true)
  [ -z "$file" ] || image=$(sed -nE 's/^[[:space:]]*[Ff][Rr][Oo][Mm][[:space:]]+(--platform=[^[:space:]]+[[:space:]]+)?([^[:space:]]+).*/\2/p' "$1/$file" | tail -1)
  if [ -n "$image" ]; then echo "\`$image\`"; else echo "—"; fi
}

uses_alias() {
  if concat "$1" build.gradle.kts | grep -F "libs.$2" > /dev/null; then echo yes; else echo no; fi
}

npm_pins() {
  local manifest="$1/frontend/package.json"
  [ -f "$manifest" ] || { echo "no frontend"; return; }
  # shellcheck disable=SC2016 # ${…} to szablony JavaScriptu, nie rozwinięcia powłoki
  node -e '
    const manifest = JSON.parse(require("node:fs").readFileSync(process.argv[1], "utf8"));
    const byVersion = {};
    for (const deps of [manifest.dependencies, manifest.devDependencies]) {
      for (const [name, version] of Object.entries(deps ?? {})) {
        const [scope, pkg] = name.split("/");
        if (scope === "@seniordeveloper-pl-dominik-sienkiewicz" || scope === "@dominiksienkiewicz") {
          (byVersion[version] ??= []).push(pkg);
        }
      }
    }
    const pins = Object.entries(byVersion).map(([version, names]) => `${version}: ${names.sort().join(", ")}`);
    console.log(pins.join("; ") || "—");
  ' "$manifest"
}

workflow_uses() {
  [ -d "$1/.github/workflows" ] || return 0
  cat "$1"/.github/workflows/*.y*ml 2>/dev/null \
    | grep -ioE "uses:[[:space:]]*[\"']?$platform_repo_pattern/\.github/workflows/[^@[:space:]]+@[^[:space:]#\"']+" || true
}

workflow_refs() {
  local refs
  refs=$(workflow_uses "$1" | sed -E 's/.*@//' | sort -u | paste -sd, - | sed 's/,/, /g')
  echo "${refs:-—}"
}

bump_caller() {
  if workflow_uses "$1" | grep -iE '/platform-bump\.yml@' > /dev/null; then echo yes; else echo no; fi
}

renovate_branches() {
  if [ -f "$1/branches.txt" ]; then grep -c '^renovate/' "$1/branches.txt" || true; else echo "—"; fi
}

behind_status() {
  local current_pin=$1
  python3 - "$root/CHANGELOG.md" "$current_pin" <<'PY'
import datetime as dt
import re
import sys

changelog_path, pin = sys.argv[1:3]
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", pin):
    print("—")
    sys.exit(0)

text = open(changelog_path, encoding="utf-8").read()
sections = re.split(r"(?=^## \[)", text, flags=re.M)
versions = []
latest_sec = None
for sec in sections:
    m = re.match(r"^## \[([0-9]+\.[0-9]+\.[0-9]+)\] - (\d{4}-\d{2}-\d{2})", sec)
    if not m:
        continue
    ver_str, date_str = m.group(1), m.group(2)
    ver_tuple = tuple(int(p) for p in ver_str.split("."))
    versions.append((ver_tuple, ver_str))
    if re.search(r"^### Security\b", sec, flags=re.M):
        if latest_sec is None or ver_tuple > latest_sec[0]:
            latest_sec = (ver_tuple, ver_str, date_str)

if not versions:
    print("—")
    sys.exit(0)

versions.sort()
latest_tuple, latest_str = versions[-1]
pin_tuple = tuple(int(p) for p in pin.split("."))

if pin_tuple[0] < latest_tuple[0]:
    lag = f"major behind (latest {latest_str})"
elif pin_tuple[1] < latest_tuple[1]:
    lag = f"{latest_tuple[1] - pin_tuple[1]} minor behind"
else:
    lag = "current"

if latest_sec and pin_tuple < latest_sec[0]:
    sec_date = dt.date.fromisoformat(latest_sec[2])
    days = (dt.datetime.now(dt.timezone.utc).date() - sec_date).days
    suffix = " (>14d)" if days > 14 else ""
    print(f"{lag}, sec {days}d{suffix}")
else:
    print(lag)
PY
}

discover() {
  local registered callers caller
  registered=$(repos | awk '{ print $1 }')
  callers=$(gh api --method GET \
    "search/code?q=org:SeniorDeveloper-pl-Dominik-Sienkiewicz+SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform+path:.github/workflows&per_page=100" \
    --jq '.items[].repository.full_name' | sort -u)
  local found=0
  while IFS= read -r caller; do
    [ -n "$caller" ] || continue
    [ "$caller" = "SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform" ] && continue
    if ! grep -Fxq "$caller" <<< "$registered"; then
      echo "$caller: calls a Platform workflow, missing from scripts/consumers.txt"
      found=1
    fi
  done <<< "$callers"
  if [ "$found" -eq 0 ]; then
    echo "No unlisted Platform workflow callers found."
  fi
}

row() {
  local repo=$1 kind=$2 dir=$3 p
  p=$(pin "$dir")
  if [ "$kind" = "workflow-only" ]; then
    printf '| %s | %s | %s | %s | — | — | — | — | — | %s | %s | %s |\n' \
      "$repo" "$kind" "$p" "$(behind_status "$p")" \
      "$(workflow_refs "$dir")" "$(bump_caller "$dir")" "$(renovate_branches "$dir")"
  else
    printf '| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |\n' \
      "$repo" "$kind" "$p" "$(behind_status "$p")" "$(wrapper "$dir")" "$(runtime_image "$dir")" \
      "$(uses_alias "$dir" platform.test.fixtures)" "$(uses_alias "$dir" platform.observability.starter)" \
      "$(npm_pins "$dir")" "$(workflow_refs "$dir")" "$(bump_caller "$dir")" \
      "$(renovate_branches "$dir")"
  fi
}

main() {
  local from="" do_discover=0 repo kind
  while [ $# -gt 0 ]; do
    case "$1" in
      --from) [ $# -ge 2 ] || { usage; exit 2; }; from=$2; shift ;;
      --discover) do_discover=1 ;;
      *) usage; exit 2 ;;
    esac
    shift
  done
  if [ "$do_discover" -eq 1 ]; then
    discover
    return
  fi
  # Globalne, nie local: trap EXIT działa już po wyjściu z main.
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  echo '| Repository | Kind | Platform pin | Behind | Gradle wrapper | Runtime image | test-fixtures | observability-starter | npm packages | Workflow refs | platform-bump.yml | Renovate branches |'
  echo '|---|---|---|---|---|---|---|---|---|---|---|---|'
  while IFS=' ' read -r repo kind; do
    if [ -n "$from" ]; then
      row "$repo" "$kind" "$from/$repo"
    elif fetch "$repo" "$work/$repo" 2> "$work/error"; then
      row "$repo" "$kind" "$work/$repo"
    else
      printf '| %s | %s | not readable: %s |\n' "$repo" "$kind" "$(tr '\n' ' ' < "$work/error" | cut -c1-120)"
    fi
  done < <(repos)
}

main "$@"
