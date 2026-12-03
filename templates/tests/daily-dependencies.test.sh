#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
workflow="$root/.github/workflows/daily-dependencies.yml"
[[ -f "$workflow" ]] || { echo 'FAIL: no daily dependency workflow' >&2; exit 1; }
fail() { echo "FAIL: $*" >&2; exit 1; }
jq -e '.draftPR == false' "$root/renovate.json" >/dev/null || fail 'Renovate must open PRs ready for review without a readiness workflow'
[[ ! -e "$root/.github/workflows/dependency-release.yml" ]] || fail 'merging a dependency PR must not trigger a Platform release'
[[ ! -e "$root/.github/workflows/dependency-pr-readiness.yml" ]] || fail 'ordinary PR CI is the review signal'
grep -Eq 'cron: "[0-9]+ [0-9]+ \* \* \*"' "$workflow"
grep -q 'bash scripts/refresh-catalog-update.sh' "$workflow"
grep -q '\.advisories' "$workflow"
grep -q 'expectedHeadOid' "$workflow"
[[ -f "$root/.github/renovate-version" ]] || { echo 'FAIL: use one Renovate version for discovery and validation' >&2; exit 1; }
grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' "$root/.github/renovate-version"
for caller in "$workflow" "$root/.github/workflows/ci.yml"; do
  grep -qF '.github/renovate-version' "$caller"
done
grep -Eq 'cron: "[0-9]+ [0-9]+ \* \* \*"' "$root/.github/workflows/canon-cve-scan.yml"
if grep -Eq 'prepare-dependency-release|dependency-release-tagged' "$workflow"; then
  fail 'dependency discovery must be independent of release preparation and tagging'
fi
if grep -q 'Check the proposed dependency release' "$root/.github/workflows/ci.yml"; then
  fail 'ordinary PR CI must accept an unchanged Platform version'
fi

# Token Renovate wymienia uprawnienia instalacji App jawnie: uprawnienie dodane później do App nie trafia do niego samo.
propose_token=$(awk '
  /^  propose:[[:space:]]*$/ { in_job = 1; next }
  in_job && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { exit }
  in_job && /uses: actions\/create-github-app-token@/ { in_step = 1; next }
  in_step && /^      - / { exit }
  in_step && /^          permission-/ { sub(/^          /, ""); print }
' "$workflow" | sort)
expected_token=$(sort <<'PERMISSIONS'
permission-administration: read
permission-checks: write
permission-contents: write
permission-issues: write
permission-members: read
permission-metadata: read
permission-pull-requests: write
permission-statuses: write
permission-vulnerability-alerts: read
permission-workflows: write
PERMISSIONS
)
[[ "$propose_token" == "$expected_token" ]] \
  || fail "the propose job's App token must list the installation permissions explicitly; it lists: ${propose_token:-none}"

# Pusta lista, kilka stron PR-ów, fork, obca gałąź oraz gałąź już przygotowana lub edytowana przez właściciela.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH" FIXTURE="$tmp" GITHUB_REPOSITORY=org/platform BOT='bot[bot]'
cat > "$tmp/gh" <<'GH'
#!/usr/bin/env bash
set -eu
endpoint="${!#}"
case "$endpoint" in
  */pulls\?*) cat "$FIXTURE/pulls";;
  */commits/aa*) echo '[{"author":{"login":"bot[bot]"},"commit":{"message":"fix(deps): update Tomcat"},"files":[{"filename":"gradle/catalog/libs.versions.toml"}]}]';;
  */commits/bb*) echo '[{"author":{"login":"bot[bot]"},"commit":{"message":"chore(deps): refresh generated dependency files"}}]';;
  */commits/cc*) echo '[{"author":{"login":"maintainer"},"commit":{"message":"docs: refine the release notes"}}]';;
  */commits/dd*) echo '[{"author":{"login":"bot[bot]"},"commit":{"message":"fix(deps): update Next.js"},"files":[{"filename":"docs/compatibility.md"},{"filename":"frontend/packages/versions/versions.json"}]}]';;
  */commits/ee*) echo '[{"author":{"login":"bot[bot]"},"commit":{"message":"fix(deps): update Tomcat"},"files":[{"filename":"README.md"}]},{"files":[{"filename":"gradle/catalog/libs.versions.toml"}]}]';;
  *) exit 88;;
esac
GH
chmod +x "$tmp/gh"
select_pending() { bash "$root/scripts/pending-dependency-updates.sh"; }
if [[ ! -f "$root/scripts/pending-dependency-updates.sh" ]]; then
  echo 'FAIL: the scan must skip proposals that are already prepared or edited by the maintainer' >&2
  exit 1
fi
echo '[[]]' > "$tmp/pulls"
[[ $(select_pending) == '[]' ]]
jq -n 'def pr($branch; $who; $repo; $sha):
  {number:1,user:{login:$who},base:{ref:"main",sha:("d"*40)},head:{ref:$branch,sha:($sha*40),repo:{full_name:$repo}}};
  [[(pr("renovate/catalog";"bot[bot]";"org/platform";"a") + {labels:[{name:"security"}],body:"Fixed in CVE-2026-12345 (GHSA-2345-cfgh-jmpq)."}),pr("renovate/fork";"bot[bot]";"other/platform";"x")],
   [pr("renovate/ready";"bot[bot]";"org/platform";"b"),pr("renovate/edited";"bot[bot]";"org/platform";"c"),
    pr("renovate/spoof";"human";"org/platform";"x"),pr("main";"bot[bot]";"org/platform";"x"),
    (pr("renovate/frontend";"bot[bot]";"org/platform";"d") + {labels:[{name:"security"}],body:"Fixed in CVE-2026-67890."})]]' > "$tmp/pulls"
select_pending | jq -e 'length == 2 and
  .[0].branch == "renovate/catalog" and .[0].head == ("a"*40) and .[0].catalog and .[0].advisories == "CVE-2026-12345 GHSA-2345-cfgh-jmpq" and
  .[1].branch == "renovate/frontend" and .[1].catalog == false and .[1].advisories == "CVE-2026-67890"' >/dev/null ||
  fail 'only catalog proposals need Gradle preparation, and frontend advisories must still be reported'
echo 'OK: pending update branches distinguish Gradle preparation from frontend advisory reporting'

# Po rebase Renovate ten sam PR znów ma surowy commit bota i nową bazę.
jq '.[0][0].head.sha = ("e"*40) | .[0][0].base.sha = ("f"*40)' "$tmp/pulls" > "$tmp/rebased"
mv "$tmp/rebased" "$tmp/pulls"
select_pending | jq -e 'length == 2 and .[0].branch == "renovate/catalog" and .[0].head == ("e"*40) and .[0].base == ("f"*40) and .[0].catalog' >/dev/null
echo 'OK: a rebased update is prepared against its new base and head'

# Writer publikuje tylko bajty wygenerowanych plików, na sprawdzonej wersji gałęzi.
writer=$(sed -n '/# >>> attach-generated/,/# <<< attach-generated/p' "$workflow")
[[ -n "$writer" ]] || fail 'the writer must commit only generated dependency paths to the expected head'
mkdir -p "$tmp/candidate" "$tmp/result"
cd "$tmp/candidate"
git init -q
git config user.email fixture@example.invalid
git config user.name fixture
git config commit.gpgsign false
git config core.hooksPath /dev/null
echo '# Changelog' > CHANGELOG.md
mkdir -p docs gradle/build-logic frontend/packages/versions
echo 'released row' > docs/compatibility.md
echo 'old' > gradle/build-logic/settings-gradle.lockfile
echo 'platformVersion=2.3.3' > gradle/build-logic/gradle.properties
echo 'old' > frontend/pnpm-lock.yaml
echo '{"version":"2.3.3"}' > frontend/packages/versions/package.json
echo 'original' > unrelated
git add CHANGELOG.md docs gradle frontend unrelated
git commit -qm 'chore: base'
export EXPECTED_HEAD REMOTE_HEAD BRANCH=renovate/catalog RUNNER_TEMP="$tmp"
EXPECTED_HEAD=$(git rev-parse HEAD)
REMOTE_HEAD=$EXPECTED_HEAD
printf '# Changelog\n\nDependency release\n' > CHANGELOG.md
echo 'pending row' > docs/compatibility.md
echo 'new' > gradle/build-logic/settings-gradle.lockfile
echo 'platformVersion=2.3.4' > gradle/build-logic/gradle.properties
echo 'updated' > frontend/pnpm-lock.yaml
echo '{"version":"2.3.4"}' > frontend/packages/versions/package.json
echo 'unexpected' > unrelated
git diff > "$tmp/result/generated.patch"
git restore -- CHANGELOG.md docs gradle frontend unrelated
cat > "$tmp/gh" <<'GH'
#!/usr/bin/env bash
set -eu
[[ "$*" == 'api graphql --input - --jq .data.createCommitOnBranch.commit.oid' ]]
jq -e --arg head "$REMOTE_HEAD" '.variables.input | .expectedHeadOid == $head and
  .branch == {repositoryNameWithOwner:"org/platform",branchName:"renovate/catalog"} and
  (.fileChanges.additions | map({key:.path, value:(.contents | @base64d)}) | from_entries ==
  {"docs/compatibility.md":"pending row\n","gradle/build-logic/settings-gradle.lockfile":"new\n"})' > /dev/null
touch "$FIXTURE/accepted"
GH
bash -euo pipefail -c "$writer"
[[ -f "$tmp/accepted" ]]
echo 'OK: GitHub receives only the generated dependency files for its expected head'

git restore --source=HEAD --staged --worktree -- docs gradle frontend
rm "$tmp/accepted"
REMOTE_HEAD=ffffffffffffffffffffffffffffffffffffffff
if bash -euo pipefail -c "$writer"; then
  fail 'a stale generated patch must fail when GitHub rejects the expected head'
fi
[[ ! -e "$tmp/accepted" ]] || fail 'a stale generated patch was accepted'
echo 'OK: an outdated expected head cannot commit generated files'
