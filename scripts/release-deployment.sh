#!/usr/bin/env bash
# Wydaje niezależny tag workflowów wdrożeniowych nad sprawdzonym commitem main.
set -euo pipefail

usage() { echo "Usage: $0 X.Y.Z [--push]" >&2; exit 2; }
die() { echo "ERROR: $*" >&2; exit 1; }

[[ $# -ge 1 && $# -le 2 && "${1:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
[[ $# == 1 || "${2:-}" == --push ]] || usage

repo=SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform
for remote_url in "$(git remote get-url origin)" "$(git remote get-url --push origin)"; do
  case "$remote_url" in
    "https://github.com/$repo"|"https://github.com/$repo.git"|"git@github.com:$repo.git"|"ssh://git@github.com/$repo.git") ;;
    *) die "origin must point to github.com/$repo for fetch and push" ;;
  esac
done
tag="deploy-v$1"
ref="refs/tags/$tag"
sha=$(git rev-parse HEAD)
[[ -z "$(git status --porcelain)" ]] || die 'The checkout must be clean.'
main=$(gh api "repos/$repo/branches/main" --jq .commit.sha)
[[ "$sha" == "$main" ]] || die "HEAD must match the current main on GitHub ($main)."

conclusion=$(gh api --method GET "repos/$repo/actions/workflows/deployment-checks.yml/runs" \
  -f branch=main -f event=push -f "head_sha=$sha" -f per_page=1 \
  --jq '.workflow_runs[0].conclusion // ""')
[[ "$conclusion" == success ]] || die "Deployment checks must pass for $sha."

ruleset=$(gh api --paginate "repos/$repo/rulesets" --jq '.[] | select(.name == "release-tags") | .id')
[[ "$ruleset" =~ ^[0-9]+$ ]] || die 'The release-tags ruleset must be active. See RELEASING.md.'
protected=$(gh api "repos/$repo/rulesets/$ruleset" --jq '
  .target == "tag" and .enforcement == "active" and
  (.conditions.ref_name.include | index("refs/tags/deploy-v*.*.*") != null) and
  (.conditions.ref_name.exclude | length == 0) and
  (.bypass_actors // [] | length == 0) and
  ([.rules[].type] | index("update") != null and index("deletion") != null)')
[[ "$protected" == true ]] || die 'Apply the release-tags ruleset before publishing deployment tags.'

existing=$(git ls-remote origin "$ref")
[[ -z "$existing" ]] || die "$tag already exists."

if [[ "${2:-}" == --push ]]; then
  git push origin "$sha:$ref"
else
  printf '%s is ready for %s. Pass --push to publish it.\n' "$sha" "$tag"
fi
