#!/usr/bin/env bash
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/workflow.sh
source "$(dirname "$0")/lib/workflow.sh"
workflow="$root/.github/workflows/verify-image.yml"
release="$root/scripts/release-deployment.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
old_digest="sha256:$(printf 'a%.0s' {1..64})"
new_digest="sha256:$(printf 'b%.0s' {1..64})"
image_repo=ghcr.io/example/service
local_repo="$tmp/gitops"
git init -q --bare "$tmp/origin.git"
git init -q -b main "$local_repo"
cd "$local_repo"
git remote add origin "$tmp/origin.git"
git config user.name example
git config user.email example@example.test
mkdir app
cat > app/values.yaml <<YAML
image:
  repository: $image_repo
  digest: $old_digest # keep this comment
other:
  digest: unchanged
YAML
git add app/values.yaml
git commit -qm initial
git push -qu origin main

promote="$root/scripts/promote-image.sh"
bash "$promote" --require-digest 'update verified image' "app/values.yaml=$image_repo@$new_digest" || fail 'the signed digest must be promotable'
grep -qxF "  digest: $new_digest # keep this comment" app/values.yaml
grep -qxF '  digest: unchanged' app/values.yaml
[[ "$(git rev-parse HEAD)" == "$(git --git-dir="$tmp/origin.git" rev-parse main)" ]] || fail 'promoted digest was not committed to origin'
head=$(git rev-parse HEAD)
bash "$promote" --require-digest 'unchanged image' "app/values.yaml=$image_repo@$new_digest"
[[ "$(git rev-parse HEAD)" == "$head" ]] || fail 'promoting the same digest must be idempotent'

for pair in "app/values.yaml=$image_repo:1.2.3" "app/values.yaml=ghcr.io/other/service@$old_digest" "../values.yaml=$image_repo@$old_digest"; do
  if bash "$promote" --require-digest 'invalid' "$pair"; then fail "accepted $pair"; fi
done
printf 'image:\n  repository: %s\n  tag: 1.2.3\n' "$image_repo" > app/tag.yaml
printf 'image:\n  repository: %s\n  digest: %s\n  tag: 1.2.3\n' "$image_repo" "$old_digest" > app/mixed.yaml
git add app/tag.yaml app/mixed.yaml
git commit -qm 'add conflicting input fixtures'
for file in app/tag.yaml app/mixed.yaml; do
  if bash "$promote" --require-digest 'invalid group' "app/values.yaml=$image_repo@$old_digest" "$file=$image_repo@$new_digest"; then fail "accepted $file"; fi
  grep -qxF "  digest: $new_digest # keep this comment" app/values.yaml
  [[ -z "$(git status --porcelain -- app)" ]] || fail 'validation must run before writing any file'
done

# shellcheck disable=SC2016 # Dosłowne wyrażenia GitHuba.
grep -qF 'IMAGE: ${{ needs.sign.outputs.image }}' <<< "$(job promote)" || fail 'promotion must receive only the signed digest'
grep -qx '    needs: sign' <<< "$(job promote)" || fail 'promotion must wait for the successful sign job'
# shellcheck disable=SC2016 # Dosłowne wyrażenia GitHuba.
grep -qF 'ref: ${{ needs.sign.outputs.workflow-sha }}' <<< "$(job promote)" || fail 'promotion must fetch the script at the workflow SHA'

extract_step "$workflow" 'Check GitOps settings' > "$tmp/settings"
extract_step "$workflow" 'Resolve the pinned deployment workflow SHA' > "$tmp/identity"
[[ -s "$tmp/settings" && -s "$tmp/identity" ]] || fail 'missing GitOps settings or identity validation'
GITOPS_REPOSITORY='' GITOPS_VALUES_FILE='' GITOPS_APP_ID='' HAS_APP_KEY=false bash -e "$tmp/settings"
if GITOPS_REPOSITORY=example/gitops GITOPS_VALUES_FILE=app/values.yaml GITOPS_APP_ID=example HAS_APP_KEY=false bash -e "$tmp/settings"; then
  fail 'promotion must fail when only part of its App configuration is supplied'
fi
GITOPS_REPOSITORY=example/gitops GITOPS_VALUES_FILE=app/values.yaml GITOPS_APP_ID=example HAS_APP_KEY=true bash -e "$tmp/settings"

cat > "$tmp/stub-oidc.mjs" <<'JS'
globalThis.fetch = async (url, options) => {
  if (url.searchParams.get('audience') !== 'platform-gitops-checkout' ||
      options.headers.Authorization !== 'Bearer fixture') throw new Error('Wrong OIDC request');
  const claims = {
    job_workflow_ref: `SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/verify-image.yml@refs/tags/${process.env.TEST_TAG}`,
    job_workflow_sha: 'a'.repeat(40),
  };
  return { ok: true, json: async () => ({ value: `header.${Buffer.from(JSON.stringify(claims)).toString('base64url')}.signature` }) };
};
JS
export ACTIONS_ID_TOKEN_REQUEST_URL=https://example.test/oidc ACTIONS_ID_TOKEN_REQUEST_TOKEN=fixture GITHUB_OUTPUT="$tmp/output"
if TEST_TAG=v2.6.1 NODE_OPTIONS="--import=$tmp/stub-oidc.mjs" bash -e "$tmp/identity"; then
  fail 'GitOps promotion from the package release tag must fail closed'
fi
[[ ! -e "$GITHUB_OUTPUT" ]] || fail 'a refused ref must not emit a SHA'
TEST_TAG=deploy-v1.2.3 NODE_OPTIONS="--import=$tmp/stub-oidc.mjs" bash -e "$tmp/identity"
grep -qxF "sha=$(printf 'a%.0s' {1..40})" "$GITHUB_OUTPUT"

mkdir -p "$tmp/caller/.github/workflows"
cat > "$tmp/caller/.github/workflows/release.yml" <<'YAML'
permissions: {}
jobs:
  deploy:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/verify-image.yml@deploy-v1.2.3
    with:
      gitops-values-file: values.yaml
YAML
checker="$root/frontend/packages/versions/bin/workflows-check.py"
python3 "$checker" --ref v2.6.1 --root "$tmp/caller" || fail 'the package contract must respect the independent deployment tag'
if python3 "$checker" --ref deploy-v1.2.3 --contract "$root/templates/tests/fixtures/workflow-contract.txt" --root "$tmp/caller" > "$tmp/contract"; then
  fail 'the exact deployment contract must check caller inputs and permissions'
fi
grep -q 'the workflow needs packages: write' "$tmp/contract"
grep -q 'required input image is missing' "$tmp/contract"

git -C "$local_repo" remote set-url origin https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform.git
mkdir "$tmp/bin"
SHA=$(git rev-parse HEAD)
export PATH="$tmp/bin:$PATH" SPY="$tmp/spy" SHA
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *'/branches/main --jq .commit.sha') echo "$SHA" ;;
  *'/deployment-checks.yml/runs '*) echo "${CHECK_RESULT:-success}" ;;
  *'/rulesets '*) echo 7 ;;
  *'/rulesets/7 '*) echo "${RULE_RESULT:-true}" ;;
  *) exit 99 ;;
esac
STUB
git_bin=$(command -v git)
cat > "$tmp/bin/git" <<STUB
#!/usr/bin/env bash
case "\$1" in
  ls-remote) if [[ "\${TAG_EXISTS:-}" == 1 ]]; then echo "\$SHA"; fi ;;
  push) printf '%s\\n' "\$*" >> "\$SPY" ;;
  *) exec "$git_bin" "\$@" ;;
esac
STUB
chmod +x "$tmp/bin/"*
bash "$release" 1.2.3
[[ ! -e "$SPY" ]] || fail 'default invocation must leave the remote untouched'
for item in CHECK_RESULT=failure RULE_RESULT=false TAG_EXISTS=1; do
  if env "$item" bash "$release" 1.2.3 --push; then fail "released with $item"; fi
done
[[ ! -e "$SPY" ]] || fail 'refused release called git push'
bash "$release" 1.2.3 --push
grep -qxF "push origin $SHA:refs/tags/deploy-v1.2.3" "$SPY" || fail 'release must push only the checked SHA into the deployment tag namespace'
echo 'OK: deploy channel isolates package release and promotes the signed digest'
