#!/usr/bin/env bash
# Promocja obrazu — KANON Platform (uruchamiana przez promote.yml w kopii roboczej repo docelowego).
# Użycie: promote-image.sh MESSAGE FILE=TAG [FILE=TAG...]
#   lub: promote-image.sh --require-repository MESSAGE FILE=ghcr.io/owner/image:TAG [...]
#   lub: promote-image.sh --require-digest MESSAGE FILE=ghcr.io/owner/image@sha256:DIGEST [...]
#   • FILE jest ścieżką względną do korzenia kopii roboczej (bieżącego katalogu), TAG musi być semver,
#   • zmienia wyłącznie wskazane pole bezpośrednio w bloku `image:`, dokładnie jedno trafienie na plik,
#   • wszystko jest walidowane przed zapisem: jeden zły argument nie zmienia żadnego pliku,
#   • jeden commit jako platform-promote, push na HEAD, do 3 prób z `git pull --rebase` po odrzuceniu.
# Kody: 0 zapisano albo bez zmian, 1 błąd, 2 użycie.
set -euo pipefail

readonly TAG_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'
readonly DIGEST_PATTERN='^sha256:[0-9a-f]{64}$'
readonly MAX_PUSH_ATTEMPTS=3

usage() { echo "usage: promote-image.sh [--require-repository|--require-digest] MESSAGE FILE=IMAGE [...]" >&2; exit 2; }
bad_pair() { echo "ERROR: invalid FILE=IMAGE pair '$1': $2" >&2; usage; }
die() { echo "ERROR: $*" >&2; exit 1; }

# Wypisuje plik z podmienionym polem image i zapisuje liczbę trafień.
set_image_value() {
  awk -v key="$field" -v value="$2" -v countfile="$3" '
    function indent_of(line) { match(line, /^[ \t]*/); return RLENGTH }
    /^image:[ \t]*(#.*)?$/ { in_image = 1; child = -1; print; next }
    /^[^ \t#]/ { in_image = 0 }
    in_image && child < 0 && /^[ \t]+[^ \t#]/ { child = indent_of($0) }
    in_image && indent_of($0) == child && substr($0, child + 1) ~ ("^" key ":([ \t]|$)") {
      lead = indent_of($0)
      rest = substr($0, lead + length(key) + 2)
      comment = ""
      if (match(rest, /[ \t]+#.*$/)) comment = substr(rest, RSTART)
      print substr($0, 1, lead) key ": " value comment
      hits++
      next
    }
    { print }
    END { print hits + 0 > countfile }
  ' "$1"
}

guard=false
field=tag
case "${1:-}" in
  --require-repository) guard=true; shift ;;
  --require-digest) guard=true; field=digest; shift ;;
esac
[[ $# -ge 2 ]] || usage
message=$1
shift
[[ -n "$message" ]] || usage

files=()
values=()
repositories=()
checker="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-promotion-values.rb"
if [[ "$guard" == true ]] && ! command -v ruby >/dev/null; then die "Guarded promotion requires Ruby with its standard Psych YAML parser."; fi
for pair in "$@"; do
  [[ "$pair" == *=* ]] || bad_pair "$pair" "expected FILE=IMAGE"
  file=${pair%%=*}
  value=${pair#*=}
  if [[ "$field" == digest ]]; then
    [[ "$value" == *@* ]] || bad_pair "$pair" "expected the signed repository and digest"
    repository=${value%@*}
    [[ "$repository" =~ ^ghcr\.io/[a-z0-9]+([._-]+[a-z0-9]+)*(/[a-z0-9]+([._-]+[a-z0-9]+)*)+$ ]] || bad_pair "$pair" "expected a lowercase GHCR image repository"
    repositories+=("$repository")
    value=${value##*@}
    [[ "$value" =~ $DIGEST_PATTERN ]] || bad_pair "$pair" "expected a SHA-256 digest"
  elif [[ "$guard" == true ]]; then
    [[ "$value" == *:* ]] || bad_pair "$pair" "expected the signed repository and tag"
    repository=${value%:*}
    [[ "$repository" =~ ^ghcr\.io/[a-z0-9][a-z0-9-]*/[a-z0-9]+(([._]|__|-+)[a-z0-9]+)*$ ]] || bad_pair "$pair" "expected a lowercase GHCR image repository"
    repositories+=("$repository")
    value=${value##*:}
  fi
  [[ -n "$file" && "$file" != /* && "$file" != *..* ]] || bad_pair "$pair" "FILE must be a relative path without '..'"
  if [[ "$field" == tag && ! "$value" =~ $TAG_PATTERN ]]; then bad_pair "$pair" "TAG must match $TAG_PATTERN"; fi
  files+=("$file")
  values+=("$value")
done

work=$(mktemp -d)
trap 'rm -r -f "$work"' EXIT

check_values() {
  [[ "$guard" == true ]] || return 0
  local i=$1 file=$2
  shift 2
  ruby "$checker" "$file" "${repositories[$i]}" "$field" "$@" || die "${files[$i]} must declare image.repository equal to ${repositories[$i]} and one image.$field. Open a manual GitOps pull request to adopt the verified image before retrying."
}

for i in "${!files[@]}"; do
  file=${files[$i]}
  [[ -f "$file" ]] || die "$file does not exist"
  if [[ "$field" == digest ]]; then
    tracked=$(git ls-files --stage -- ":(literal)$file")
    [[ ! -L "$file" && "$tracked" =~ ^100(644|755)[[:space:]] ]] || die "$file must be a tracked regular file"
  fi
  check_values "$i" "$file"
  set_image_value "$file" "${values[$i]}" "$work/count" > "$work/$i.new"
  hits=$(cat "$work/count")
  [[ "$hits" -eq 1 ]] || die "$file has $hits image.$field entries, expected exactly 1"
  check_values "$i" "$work/$i.new" "${values[$i]}"
done

for i in "${!files[@]}"; do
  cat "$work/$i.new" > "${files[$i]}"
done

if [[ -z "$(git status --porcelain -- "${files[@]}")" ]]; then
  echo "No changes: every image.$field already has the requested value"
  exit 0
fi

export GIT_AUTHOR_NAME=platform-promote GIT_AUTHOR_EMAIL=platform-promote@users.noreply.github.com
export GIT_COMMITTER_NAME=$GIT_AUTHOR_NAME GIT_COMMITTER_EMAIL=$GIT_AUTHOR_EMAIL
git add -- "${files[@]}"
git commit -q -m "$message" -- "${files[@]}"

branch=$(git symbolic-ref --short HEAD) || die "HEAD is detached, cannot rebase onto a branch"
for attempt in $(seq 1 "$MAX_PUSH_ATTEMPTS"); do
  if git push origin HEAD; then
    exit 0
  fi
  echo "Push attempt $attempt of $MAX_PUSH_ATTEMPTS was rejected" >&2
  if [[ $attempt -lt $MAX_PUSH_ATTEMPTS ]]; then
    git fetch origin "$branch" || die "could not fetch origin/$branch for retry"
    if [[ "$guard" == true ]]; then
      for i in "${!files[@]}"; do
        git show "FETCH_HEAD:${files[$i]}" > "$work/latest" || die "${files[$i]} is missing on origin/$branch. Open a manual GitOps pull request before retrying."
        check_values "$i" "$work/latest"
      done
    fi
    git rebase FETCH_HEAD || { git rebase --abort 2> /dev/null || true; die "rebase onto origin/$branch failed"; }
    for i in "${!files[@]}"; do check_values "$i" "${files[$i]}" "${values[$i]}"; done
  fi
done
die "could not push after $MAX_PUSH_ATTEMPTS attempts"
