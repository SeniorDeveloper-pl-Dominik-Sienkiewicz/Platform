#!/usr/bin/env bash
# promote.yml i przypięty przez niego deploy.yml, przypadek po przypadku: preflight i pin wołanego deploy.yml, uprawnienia
# podpisu (id-token może nadać tylko job build), tryb jednego obrazu, obrazy usług i obraz z samego Dockerfile
# (image-only). Bloki wycięte z workflowów biegną na atrapach.
# Wspólne helpery (fail, job) są w lib/workflow.sh.
# shellcheck disable=SC2016 # dosłowne wyrażenia GitHuba
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/workflow.sh
source "$(dirname "$0")/lib/workflow.sh"
# shellcheck disable=SC2034 # workflow czyta lib/workflow.sh
workflow="$root/.github/workflows/promote.yml"

# --- deploy-and-promote ---
# deploy.yml z drzewa nie ma ścieżki SSH: tylko buduje, skanuje i podpisuje. promote.yml buduje przez deploy.yml
# przypięty po SHA wydania i zapisuje tagi w repozytorium GitOps. Blok preflightu jest wycinany
# między znacznikami i uruchamiany.
(
deploy="$root/.github/workflows/deploy.yml"
promote="$root/.github/workflows/promote.yml"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

[[ -f "$promote" ]] || fail 'promote.yml does not exist'

# --- deploy.yml z drzewa (nie ten przypięty w promote.yml): build, skan i podpis, bez wdrożenia SSH ---
grep -qE '^  deploy:$' "$deploy" && fail 'deploy.yml must have no deploy job: Argo CD deploys what promote.yml commits'
grep -qE '^      ssh-deploy:$' "$deploy" && fail 'deploy.yml must not declare the ssh-deploy input: it deploys nothing over SSH'
grep -q 'SSH_' "$deploy" && fail 'deploy.yml must not declare or read SSH_ secrets'
grep -qE '^    environment:' "$deploy" && fail 'no job of deploy.yml runs in an environment: none deploys'
for output in backend-tag frontend-tag; do
  grep -qE "^      $output:$" "$deploy" || fail "deploy.yml must expose the $output output"
done
grep -qF 'value: ${{ jobs.versions.outputs.backend }}' "$deploy" || fail 'backend-tag must come from jobs.versions.outputs.backend'
grep -qF 'value: ${{ jobs.versions.outputs.frontend }}' "$deploy" || fail 'frontend-tag must come from jobs.versions.outputs.frontend'

# Bramki Grype (backend i frontend) failują run; kroki fazy ostrzeżenia (migracja, eval-worker) tylko ostrzegają (ADR-0019).
for image in backend frontend; do
  gate=$(awk -v name="      - name: Grype scan — $image (gate)" 'index($0, name) == 1 { p = 1; print; next } p && /^      - / { exit } p' "$deploy")
  grep -qFx '          fail-build: true' <<< "$gate" || fail "the $image Grype gate must keep fail-build: true: the scan is the gate of every promotion"
  grep -qF 'continue-on-error' <<< "$gate" && fail "the $image Grype gate must not continue on error"
done
grep -q 'fail-build: false' "$deploy" && fail 'no Grype step may set fail-build: false'

# --- deploy.yml: preflight ---
awk 'index($0, "# >>> preflight") { inside = 1; next } index($0, "# <<< preflight") { inside = 0 } inside { sub(/^          /, ""); print }' \
  "$deploy" > "$tmp/preflight.sh"
[[ -s "$tmp/preflight.sh" ]] || fail 'deploy.yml has no preflight block between its markers'
(env -u DEPLOY_PATH GPR_USER=u GPR_KEY=k NPM_GH_TOKEN=n GHCR_OWNER=o bash "$tmp/preflight.sh") > "$tmp/out" 2>&1 \
  || fail 'the preflight must not require DEPLOY_PATH: nothing deploys over SSH'
(env -u GPR_KEY GPR_USER=u NPM_GH_TOKEN=n GHCR_OWNER=o bash "$tmp/preflight.sh") > "$tmp/out" 2>&1 \
  && fail 'the preflight must require GPR_KEY'
grep -qF 'GPR_KEY' "$tmp/out" || fail 'the preflight must name GPR_KEY when it is missing'

# --- promote.yml ---
# A caller pins promote.yml to an annotated tag. GitHub looks a relative reference in the called workflow up at the tag
# object instead of its commit, and the run fails at startup with "workflow was not found" (ADR-0035).
grep -qE '^[[:space:]]+(- )?uses: *(\./|\$/)' "$promote" \
  && fail 'promote.yml must not use a relative reference: called through an annotated tag it fails with "workflow was not found"'
build_job=$(job build)
build_uses=$(grep -E '^    uses: ' <<< "$build_job" || true)
[[ "$build_uses" =~ ^\ {4}uses:\ SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/\.github/workflows/deploy\.yml@[0-9a-f]{40}\ \#\ v([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
  || fail 'promote.yml must call deploy.yml by its full reference at a commit SHA with a # vX.Y.Z comment'
# deploy.yml stracił ssh-deploy i platform-ref w 1.13.0, a ADR-0035 trzymał pin na v1.10.1 do 1.13.1; 2026-11-27 pin
# przeszedł na v2.1.0 bez tych wejść. Płytki checkout CI nie ma przypiętego pliku, więc wejścia to dokładny blok with:
# zgodny z interfejsem deploy.yml od 1.13.0, a SHA sprawdzamy z tagiem tylko, gdy tag jest lokalnie.
pinned=${BASH_REMATCH[1]}
pinned_sha=$(grep -oE 'deploy\.yml@[0-9a-f]{40}' <<< "$build_uses" | cut -d@ -f2)
printf '2.1.0\n%s\n' "$pinned" | sort -C -V \
  || fail "promote.yml pins deploy.yml at v$pinned, older than v2.1.0: promotions miss every fix to the gates and the signing since then (ADR-0035)"
if tag_sha=$(git -C "$root" rev-parse -q --verify "refs/tags/v$pinned^{commit}" 2>/dev/null); then
  [[ "$tag_sha" == "$pinned_sha" ]] || fail "promote.yml pins deploy.yml at $pinned_sha, but v$pinned is the commit $tag_sha"
fi
grep -qE '^      (ssh-deploy|platform-ref):' <<< "$build_job" \
  && fail 'the build job must not pass ssh-deploy or platform-ref: deploy.yml has neither since v1.13.0, and GitHub rejects an unknown input'
build_with=$(awk '/^    with:$/ { p = 1; next } p && /^      / { print; next } p { exit }' <<< "$build_job")
expected_with='      app-name: ${{ inputs.app-name }}
      scan-images: true
      has-migrate: false
      single-image: ${{ inputs.single-image }}
      build-timeout-minutes: ${{ inputs.build-timeout-minutes }}'
[[ "$build_with" == "$expected_with" ]] \
  || fail "the build job must pass the pinned deploy.yml exactly the inputs of the pinned deploy.yml, got: $(paste -sd'|' - <<< "$build_with")"
# Każde przekazane wejście istnieje w deploy.yml z drzewa (interfejs bez zmian od pinu, pilnuje workflow-contract).
while IFS= read -r line; do
  input=$(sed -E 's/^ +([a-z-]+):.*/\1/' <<< "$line")
  grep -qE "^      $input:$" "$deploy" || fail "promote.yml passes $input, which deploy.yml does not declare"
done <<< "$build_with"
grep -qE '^      scan-images: true$' "$promote" || fail 'promote.yml must scan the images'
grep -qE '^      has-migrate: false$' "$promote" || fail 'promote.yml must build without a migration image'
grep -qE 'secrets:[[:space:]]*inherit' "$promote" && fail 'promote.yml must pass secrets explicitly, never inherit'
grep -q 'SSH_' "$promote" && fail 'promote.yml must not mention SSH_ secrets'
grep -q 'rollback-to' "$promote" && fail 'promote.yml has no rollback inputs: a rollback is a revert of the commit'
grep -qE '^concurrency:' "$promote" && fail 'promote.yml must not set concurrency: deploy.yml has its own group, and the same one would deadlock'
grep -qE 'java-version' "$promote" && fail 'promote.yml declares no Java inputs'
for input in app-name infra-repository values-dir promote-app-id platform-ref build-timeout-minutes promote-timeout-minutes; do
  grep -qE "^      $input:$" "$promote" || fail "promote.yml must declare the $input input"
done
for secret in GPR_USER GPR_KEY NPM_GH_TOKEN SNYK_TOKEN PROMOTE_APP_KEY; do
  grep -qE "^      $secret:$" "$promote" || fail "promote.yml must declare the $secret secret"
done
platform_ref=$(sed -n '/^      platform-ref:$/,/^      [a-z-]*:$/p' "$promote")
grep -qE '^        required: true$' <<<"$platform_ref" || fail 'platform-ref must be required'
if grep -qE '^        default:' <<<"$platform_ref"; then fail 'platform-ref must have no default (no floating v1)'; fi

# --- promote.yml: preflight ustawień promocji, zanim ruszy build ---
promote_preflight_job=$(sed -n '/^  preflight:$/,/^  build:$/p' "$promote")
[[ -n "$promote_preflight_job" ]] || fail 'promote.yml must have a preflight job before build'
grep -qE '^    timeout-minutes: [0-9]+$' <<< "$promote_preflight_job" || fail 'the promote preflight job needs a time limit'
grep -qFx '          PROMOTE_APP_ID: ${{ inputs.promote-app-id }}' <<< "$promote_preflight_job" || fail 'the promote preflight must pass inputs.promote-app-id as PROMOTE_APP_ID in its env:'
grep -qFx '          PROMOTE_APP_KEY: ${{ secrets.PROMOTE_APP_KEY }}' <<< "$promote_preflight_job" || fail 'the promote preflight must pass secrets.PROMOTE_APP_KEY as PROMOTE_APP_KEY in its env:'
grep -qE '^    needs: preflight$' <<< "$build_job" || fail 'build must wait for the promote preflight'

awk 'index($0, "# >>> promote-preflight") { inside = 1; next } index($0, "# <<< promote-preflight") { inside = 0 } inside { sub(/^          /, ""); print }' \
  "$promote" > "$tmp/promote-preflight.sh"
[[ -s "$tmp/promote-preflight.sh" ]] || fail 'promote.yml has no promote-preflight block between its markers'
promote_preflight() {
  (env PROMOTE_APP_ID="$1" PROMOTE_APP_KEY="$2" bash "$tmp/promote-preflight.sh") > "$tmp/out" 2>&1
}
promote_preflight id secret-key-value || fail 'the promote preflight must pass when both settings are set'
promote_preflight '' secret-key-value && fail 'the promote preflight must fail without promote-app-id'
grep -qF 'PROMOTE_APP_ID' "$tmp/out" || fail 'the promote preflight must name PROMOTE_APP_ID when it is missing'
promote_preflight id '' && fail 'the promote preflight must fail without PROMOTE_APP_KEY'
grep -qF 'PROMOTE_APP_KEY' "$tmp/out" || fail 'the promote preflight must name PROMOTE_APP_KEY when it is missing'
promote_preflight '' '' && fail 'the promote preflight must fail when both are missing'
promote_preflight id secret-key-value || true
grep -qF 'secret-key-value' "$tmp/out" && fail 'the promote preflight must not print the key'
promote_preflight '' secret-key-value || true
grep -qF 'secret-key-value' "$tmp/out" && fail 'the promote preflight must not print the key on failure'

promote_job=$(job promote)
[[ "$(grep -cE '^      (contents: read|packages: write)$' <<< "$build_job")" == 2 ]] \
  || fail 'the build job needs permissions contents: read and packages: write'
grep -qFx '    needs: [build, build-services, build-image]' <<< "$promote_job" || fail 'promote must wait for every build route'
grep -qFx "    if: \${{ !cancelled() && !failure() && (needs.build.result == 'success' || needs.build-services.result == 'success' || needs.build-image.result == 'success') }}" <<< "$promote_job" \
  || fail 'promote must run only when the selected build and its gates succeeded'
grep -qE '^      contents: read$' <<< "$promote_job" || fail 'the promote job needs contents: read'
grep -qE '^      contents: write' <<< "$promote_job" && fail 'the workflow token of promote must not write; the App token does'

token_pin=$(grep -E 'uses: actions/create-github-app-token@' "$promote" || true)
[[ "$token_pin" =~ @[0-9a-f]{40}\ \#\ v[0-9]+\.[0-9]+\.[0-9]+ ]] || fail 'the token action must be pinned to a commit SHA with a # vX.Y.Z comment'
grep -qE '^          repositories: ' "$promote" || fail 'the App token must be limited to one repository'
grep -qE '^          permission-contents: write$' "$promote" || fail 'the App token must carry only contents: write'
grep -qFx '      BACKEND_TAG: ${{ needs.build.outputs.backend-tag || needs.build-services.outputs.backend-tag }}' <<< "$promote_job" \
  || fail 'BACKEND_TAG must be the backend-tag output of the selected build'
grep -qFx '      FRONTEND_TAG: ${{ needs.build.outputs.frontend-tag || needs.build-services.outputs.frontend-tag }}' <<< "$promote_job" \
  || fail 'FRONTEND_TAG must be the frontend-tag output of the selected build'
target_checkout=$(sed -n '/^      - name: Check out the GitOps repository$/,/^      - name: Fetch promote-image.sh/p' "$promote")
grep -qFx '          repository: ${{ inputs.infra-repository }}' <<< "$target_checkout" || fail 'the target checkout must take infra-repository'
grep -qFx '          token: ${{ steps.app-token.outputs.token }}' <<< "$target_checkout" || fail 'the target checkout must use the App token, which the script pushes with'
grep -q 'persist-credentials' <<< "$target_checkout" && fail 'the target checkout must keep its credentials: the script pushes'
grep -qE '^          path: _platform$' "$promote" || fail 'the scripts must come from a _platform checkout'
grep -qE 'persist-credentials: false' <(sed -n '/path: _platform/,/^      - /p' "$promote") || fail 'the _platform checkout must not keep credentials'
grep -qF 'scripts/promote-image.sh' "$promote" || fail 'promote must run scripts/promote-image.sh'
for file in values-backend.yaml values-frontend.yaml; do
  grep -qF "$file=" "$promote" || fail "promote must write $file"
done
awk '/^        run: \|$/ { r = 1; next } /^      - |^        [a-z-]+:/ { r = 0 } r' "$promote" | grep -qE '\$\{\{ *inputs\.' \
  && fail 'values reach run steps through env:, never expanded inside a script'

echo 'OK: deploy.yml deploys nothing over SSH; promote.yml builds through its pinned deploy.yml of a recent release and commits the tags'
)

# --- signed-images ---
# Promocja podpisuje obrazy (ADR-0036): job build w promote.yml woła deploy.yml z wydania, które ma job sign, i nadaje
# mu id-token: write, bo GitHub sprawdza uprawnienia każdego zagnieżdżonego joba, zanim run ruszy. Tożsamość podpisu
# ma tylko job sign w deploy.yml: preflight i promote w promote.yml nie dostają id-token.
(
# grants TEKST WCIĘCIE: wpisy bloku permissions (joba albo workflowu), którego nagłówek ma podane wcięcie.
grants() { awk -v head="${2}permissions:" '$0 == head { p = 1; next } p && /^ +[a-z-]+: / { sub(/^ +/, ""); print; next } p { exit }' <<< "$1"; }

# --- build: deploy.yml z wydania, które podpisuje, z uprawnieniami joba sign ---
build=$(job build)
pin=$(grep -E '^    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/\.github/workflows/deploy\.yml@[0-9a-f]{40} # v[0-9]+\.[0-9]+\.[0-9]+$' <<< "$build" \
  | sed 's/.*# v//' || true)
[[ -n "$pin" ]] || fail 'build must call deploy.yml at a commit SHA with a # vX.Y.Z comment'
printf '1.9.0\n%s\n' "$pin" | sort -C -V \
  || fail "deploy.yml signs the scanned images since v1.9.0: promote.yml must not pin an older one, got v$pin"
# Do 1.10.0 sign tracił referencje obrazów, gdy właściciel był wartością sekretu (GPR_USER konsumenta), a Trivy tracił
# miejsce na dysku przy czterech obrazach; obie poprawki ma deploy.yml od v1.10.1.
printf '1.10.1\n%s\n' "$pin" | sort -C -V \
  || fail "deploy.yml signs when the owner is a secret value and frees the disk for Trivy since v1.10.1: promote.yml must not pin an older one, got v$pin"
grep -qFx '      scan-images: true' <<< "$build" || fail 'build must call deploy.yml with scan-images: true, or nothing is signed'
build_grants=$(grants "$build" '    ')
for grant in 'contents: read' 'packages: write' 'id-token: write'; do
  grep -qFx "$grant" <<< "$build_grants" \
    || fail "the build job must grant $grant: the sign job of deploy.yml requests id-token: write and packages: write"
done

# --- nikt poza build nie dostaje id-token ---
for name in preflight promote; do
  grep -q 'id-token' <<< "$(job "$name")" && fail "the $name job must not get id-token: write; only the sign job of deploy.yml signs"
done
grep -q 'id-token' <<< "$(grants "$(cat "$workflow")" '')" && fail 'the top-level permissions of promote.yml must not grant id-token: write'

# --- kontrakt dla platform-workflows-check: caller nadaje id-token: write ---
for contract in "$root/frontend/packages/versions/workflow-contract.txt" "$root/templates/tests/fixtures/workflow-contract.txt"; do
  grep -qFx 'promote.yml job build permissions id-token: write' "$contract" \
    || fail "${contract#"$root"/} must list id-token: write for the build job of promote.yml"
done

echo 'OK: promote.yml pins a deploy.yml that signs, and only build jobs grant id-token: write'
)

# --- single-image ---
# Tryb jednego obrazu: oba buildy przekazują to samo wejście; argumenty promocji testuje blok service-images.
(

# --- wejście ---
input=$(sed -n '/^      single-image:$/,/^      [a-z-]*:$/p' "$workflow")
[[ -n "$input" ]] || fail 'promote.yml must declare the single-image input'
grep -qFx '        type: boolean' <<< "$input" || fail 'single-image must be a boolean'
grep -qFx '        default: false' <<< "$input" || fail 'single-image must default to false, so a consumer of two images behaves as before'

# --- build: deploy.yml w tym samym trybie, z wydania, które go ma ---
build=$(job build)
grep -qFx '      single-image: ${{ inputs.single-image }}' <<< "$build" || fail 'build must pass inputs.single-image to deploy.yml'
pin=$(grep -E '^    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/\.github/workflows/deploy\.yml@[0-9a-f]{40} # v' <<< "$build" | sed 's/.*# v//' || true)
[[ -n "$pin" ]] || fail 'build must call deploy.yml at a commit SHA with a # vX.Y.Z comment'
printf '1.8.11\n%s\n' "$pin" | sort -C -V \
  || fail "deploy.yml has the single-image input since v1.8.11: promote.yml must not pin an older one, got v$pin"

promote_job=$(job promote)
grep -qFx '      SINGLE_IMAGE: ${{ inputs.single-image }}' <<< "$promote_job" \
  || fail 'promotion must receive the selected image mode'
grep -qFx '      GHCR_OWNER: ${{ vars.GHCR_OWNER }}' <<< "$promote_job" \
  || fail 'promote must use the GHCR owner of the signed images'

# --- kontrakt dla platform-workflows-check ---
for contract in "$root/frontend/packages/versions/workflow-contract.txt" "$root/templates/tests/fixtures/workflow-contract.txt"; do
  grep -qFx 'promote.yml input single-image type=boolean default=false' "$contract" \
    || fail "${contract#"$root"/} must list the single-image input of promote.yml"
done

echo 'OK: single-image is optional and its mode reaches build and promotion'
)

# --- service-images ---
# Blok promocji biegnie na atrapie, która zapisuje dokładną listę argumentów jednego commita.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

input=$(sed -n '/^      service-images:$/,/^      [a-z-]*:$/p' "$workflow")
grep -qFx '        type: string' <<< "$input" || fail 'promote.yml must declare the service-images string input'
grep -qFx '        default: ""' <<< "$input" || fail 'service-images must be opt-in'
build_services=$(job build-services)
grep -qFx "    if: \${{ inputs.service-images == '' && !inputs.image-only }}" <<< "$(job build)" \
  || fail 'legacy builds must only run without service-images and without image-only'
grep -qFx "    if: \${{ inputs.service-images != '' }}" <<< "$build_services" \
  || fail 'the service build must run only when requested'
grep -qFx '    needs: preflight' <<< "$build_services" || fail 'service builds must wait for preflight'
grep -qFx '      service-images: ${{ inputs.service-images }}' <<< "$build_services" \
  || fail 'build-services must forward service-images to deploy.yml'
grep -qFx '      single-image: ${{ inputs.single-image }}' <<< "$build_services" \
  || fail 'build-services must forward single-image to deploy.yml'
grep -qFx '      scan-images: true' <<< "$build_services" || fail 'services must pass the image gates before signing'
grep -qFx '      id-token: write' <<< "$build_services" || fail 'the nested sign job needs id-token: write'
uses=$(grep -E '^    uses: ' <<< "$build_services")
[[ "$uses" =~ ^\ {4}uses:\ SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/\.github/workflows/deploy\.yml@([0-9a-f]{40})\ \#\ v([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
  || fail 'service builds must pin deploy.yml by commit SHA with a version comment'
sha=${BASH_REMATCH[1]}
version=${BASH_REMATCH[2]}
printf '2.5.0\n%s\n' "$version" | sort -C -V || fail 'service builds require deploy.yml v2.5.0 or later'
if tagged=$(git -C "$root" rev-parse -q --verify "refs/tags/v$version^{commit}" 2>/dev/null); then
  [[ "$tagged" == "$sha" ]] || fail "build-services must pin the commit of deploy.yml v$version"
fi
grep -qFx '      SERVICE_IMAGES: ${{ inputs.service-images }}' <<< "$(job promote)" \
  || fail 'promote must know which service images were requested'
grep -qFx '      SERVICE_TAGS: ${{ needs.build-services.outputs.service-tags }}' <<< "$(job promote)" \
  || fail 'promote must use the service tags from the build that gated and signed the services'
for contract in "$root/frontend/packages/versions/workflow-contract.txt" "$root/templates/tests/fixtures/workflow-contract.txt"; do
  grep -qFx 'promote.yml input service-images type=string default=""' "$contract" \
    || fail "${contract#"$root"/} must list the optional service-images input"
done

block promote-images > "$tmp/promote-images.sh"
[[ -s "$tmp/promote-images.sh" ]] || fail 'promote.yml must have a promote-images block between its markers'
mkdir -p "$tmp/work/_platform/scripts"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "$ARGS"\n' > "$tmp/work/_platform/scripts/promote-image.sh"

run_promotion() {
  rm -f "$tmp/args"
  (cd "$tmp/work" && env ARGS="$tmp/args" GHCR_OWNER=Example-Org APP_NAME=example BACKEND_TAG=1.2.3 \
    FRONTEND_TAG="$4" VALUES_DIR=clusters/prod/example SINGLE_IMAGE="$1" SERVICE_IMAGES="$2" SERVICE_TAGS="$3" \
    bash "$tmp/promote-images.sh") > "$tmp/out" 2>&1
}

check_promotion() {
  local expected=$1
  shift
  run_promotion "$@" || fail 'promotion must succeed with these image tags'
  diff -u <(printf '%s\n' "$expected") "$tmp/args" || fail 'promotion must commit exactly the expected tags together'
}

two_args=$'--require-repository\nchore: promote example to backend 1.2.3, frontend 1.2.4\nclusters/prod/example/values-backend.yaml=ghcr.io/example-org/example-backend:1.2.3\nclusters/prod/example/values-frontend.yaml=ghcr.io/example-org/example-frontend:1.2.4'
one_args=$'--require-repository\nchore: promote example to 1.2.3\nclusters/prod/example/values.yaml=ghcr.io/example-org/example-backend:1.2.3'
renderer_arg='clusters/prod/example/values-media-renderer.yaml=ghcr.io/example-org/example-media-renderer:2.0.1'
worker_arg='clusters/prod/example/values-queue.yaml=ghcr.io/example-org/example-queue:3.0.0'

check_promotion "$two_args" false '' '' 1.2.4
check_promotion "$one_args" true '' '' ''
check_promotion "$two_args"$'\n'"$renderer_arg" false 'media-renderer' 'media-renderer=2.0.1' 1.2.4
check_promotion "$one_args"$'\n'"$renderer_arg"$'\n'"$worker_arg" true $'media-renderer\nqueue' 'media-renderer=2.0.1 queue=3.0.0' ''

for tags in '' 'queue=2.0.1' 'media-renderer=latest' 'media-renderer=2.0.1 queue=3.0.0' $'media-renderer=2.0.1\nqueue=3.0.0'; do
  run_promotion false 'media-renderer' "$tags" 1.2.4 && fail 'unexpected service tags must fail promotion'
  [[ ! -e "$tmp/args" ]] || fail 'invalid service tags must fail before any GitOps update'
  grep -qF '::error::' "$tmp/out" || fail 'unexpected service tags must be reported as a workflow error'
done
echo 'OK: promote.yml commits all configured services and primary images together, and refuses unexpected service tags'
)

# --- image-only ---
# Obraz z samego Dockerfile: osobny job build-image woła deploy.yml z wydania, które ma tryb image-only, a promocja
# zapisuje jeden tag ghcr.io/<owner>/<app-name> do values.yaml. Osobny pin zostawia tożsamość podpisu obecnych callerów.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
deploy="$root/.github/workflows/deploy.yml"

# --- wejścia ---
input=$(sed -n '/^      image-only:$/,/^      [a-z-]*:$/p' "$workflow")
[[ -n "$input" ]] || fail 'promote.yml must declare the image-only input'
grep -qFx '        type: boolean' <<< "$input" || fail 'image-only must be a boolean'
grep -qFx '        default: false' <<< "$input" || fail 'image-only must default to false, so existing callers build as before'
input=$(sed -n '/^      image-directory:$/,/^      [a-z-]*:$/p' "$workflow")
[[ -n "$input" ]] || fail 'promote.yml must declare the image-directory input'
grep -qFx '        type: string' <<< "$input" || fail 'image-directory must be a string'
grep -qFx '        default: "."' <<< "$input" || fail 'image-directory must default to the repository root, as in deploy.yml'

# --- build-image: deploy.yml z wydania, które ma image-only, przypięty po SHA commita taga ---
build_image=$(job build-image)
[[ -n "$build_image" ]] || fail 'promote.yml must have a build-image job'
grep -qFx '    needs: preflight' <<< "$build_image" || fail 'build-image must wait for the promote preflight'
grep -qFx '    if: ${{ inputs.image-only }}' <<< "$build_image" || fail 'build-image must run only with image-only'
uses=$(grep -E '^    uses: ' <<< "$build_image" || true)
[[ "$uses" =~ ^\ {4}uses:\ SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/\.github/workflows/deploy\.yml@([0-9a-f]{40})\ \#\ v([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
  || fail 'build-image must call deploy.yml by its full reference at a commit SHA with a # vX.Y.Z comment'
sha=${BASH_REMATCH[1]}
version=${BASH_REMATCH[2]}
printf '2.6.0\n%s\n' "$version" | sort -C -V \
  || fail "deploy.yml has the image-only mode since v2.6.0: build-image must not pin an older one, got v$version"
if tagged=$(git -C "$root" rev-parse -q --verify "refs/tags/v$version^{commit}" 2>/dev/null); then
  [[ "$tagged" == "$sha" ]] || fail "build-image pins deploy.yml at $sha, but v$version is the commit $tagged"
fi
build_image_with=$(awk '/^    with:$/ { p = 1; next } p && /^      / { print; next } p { exit }' <<< "$build_image")
expected_with='      app-name: ${{ inputs.app-name }}
      scan-images: true
      has-migrate: false
      image-only: true
      image-directory: ${{ inputs.image-directory }}
      build-timeout-minutes: ${{ inputs.build-timeout-minutes }}'
[[ "$build_image_with" == "$expected_with" ]] \
  || fail "build-image must pass deploy.yml exactly the inputs of its image-only mode, got: $(paste -sd'|' - <<< "$build_image_with")"
while IFS= read -r line; do
  name=$(sed -E 's/^ +([a-z-]+):.*/\1/' <<< "$line")
  grep -qE "^      $name:$" "$deploy" || fail "build-image passes $name, which deploy.yml does not declare"
done <<< "$build_image_with"
build_image_secrets=$(awk '/^    secrets:$/ { p = 1; next } p && /^      / { print; next } p { exit }' <<< "$build_image")
[[ "$build_image_secrets" == '      SNYK_TOKEN: ${{ secrets.SNYK_TOKEN }}' ]] \
  || fail "build-image must pass only SNYK_TOKEN: an image-only build reads no Gradle or npm packages, got: $(paste -sd'|' - <<< "$build_image_secrets")"
for grant in 'contents: read' 'packages: write' 'id-token: write'; do
  grep -qFx "      $grant" <<< "$build_image" \
    || fail "build-image must grant $grant: the sign job of deploy.yml requests id-token: write and packages: write"
done

# --- promote: czeka na build-image i dostaje jego tag ---
promote_job=$(job promote)
grep -qFx '      IMAGE_ONLY: ${{ inputs.image-only }}' <<< "$promote_job" || fail 'promotion must receive the image-only mode'
grep -qFx '      IMAGE_TAG: ${{ needs.build-image.outputs.image-tag }}' <<< "$promote_job" \
  || fail 'promotion must use the image tag of the build that gated and signed the image'

# --- preflight: image-only wyklucza pozostałe tryby, zanim ruszy build ---
preflight_job=$(job preflight)
for line in '          IMAGE_ONLY: ${{ inputs.image-only }}' '          SINGLE_IMAGE: ${{ inputs.single-image }}' \
  '          SERVICE_IMAGES: ${{ inputs.service-images }}'; do
  grep -qFx -- "$line" <<< "$preflight_job" || fail "the promote preflight must read${line#*:} through its env:"
done
block promote-preflight > "$tmp/promote-preflight.sh"
mode_preflight() {
  (env PROMOTE_APP_ID=id PROMOTE_APP_KEY=key IMAGE_ONLY="$1" SINGLE_IMAGE="$2" SERVICE_IMAGES="$3" \
    bash "$tmp/promote-preflight.sh") > "$tmp/out" 2>&1
}
mode_preflight true false '' || fail 'the promote preflight must pass image-only alone'
mode_preflight false true 'media-renderer' || fail 'the promote preflight must leave the other modes as they were'
mode_preflight true true '' && fail 'the promote preflight must refuse image-only with single-image'
grep -qF '::error::' "$tmp/out" && grep -qF 'single-image' "$tmp/out" || fail 'the refusal must name single-image'
mode_preflight true false 'media-renderer' && fail 'the promote preflight must refuse image-only with service-images'
grep -qF '::error::' "$tmp/out" && grep -qF 'service-images' "$tmp/out" || fail 'the refusal must name service-images'

# --- promocja: jeden tag do values.yaml, bez sufiksu obrazu ---
block promote-images > "$tmp/promote-images.sh"
mkdir -p "$tmp/work/_platform/scripts"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "$ARGS"\n' > "$tmp/work/_platform/scripts/promote-image.sh"
run_image_promotion() {
  rm -f "$tmp/args"
  (cd "$tmp/work" && env ARGS="$tmp/args" GHCR_OWNER=Example-Org APP_NAME=example VALUES_DIR=clusters/prod/example \
    IMAGE_ONLY=true IMAGE_TAG="$1" BACKEND_TAG='' FRONTEND_TAG='' SINGLE_IMAGE=false SERVICE_IMAGES='' SERVICE_TAGS='' \
    bash "$tmp/promote-images.sh") > "$tmp/out" 2>&1
}
run_image_promotion 1.4.0 || fail 'an image-only promotion must succeed with a release tag'
diff -u <(printf '%s\n' '--require-repository' 'chore: promote example to 1.4.0' \
  'clusters/prod/example/values.yaml=ghcr.io/example-org/example:1.4.0') "$tmp/args" \
  || fail 'an image-only promotion must commit exactly the one image tag to values.yaml'
for tag in '' latest 1.4 '1.4.0 1.4.1' 1.4.0-rc.1; do
  run_image_promotion "$tag" && fail "an image-only promotion must refuse the tag '$tag'"
  [[ ! -e "$tmp/args" ]] || fail 'an invalid image tag must fail before any GitOps update'
  grep -qF '::error::' "$tmp/out" || fail 'an invalid image tag must be reported as a workflow error'
done

# --- kontrakt dla platform-workflows-check ---
for contract in "$root/frontend/packages/versions/workflow-contract.txt" "$root/templates/tests/fixtures/workflow-contract.txt"; do
  for entry in 'promote.yml input image-only type=boolean default=false' 'promote.yml input image-directory type=string default="."' \
    'promote.yml job build-image permissions id-token: write'; do
    grep -qFx "$entry" "$contract" || fail "${contract#"$root"/} must list: $entry"
  done
done

echo 'OK: image-only builds one image through deploy.yml v2.6.0 or later and promotes its tag to values.yaml'
)
