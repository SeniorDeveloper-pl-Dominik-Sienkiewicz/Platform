#!/usr/bin/env bash
# deploy.yml, przypadek po przypadku: cache warstw budowania obrazów, podpisany łańcuch dostaw (digesty, bramki Grype
# i Trivy, podpis cosign keyless), tryb jednego obrazu, obrazy usług, obraz z samego Dockerfile (image-only)
# i miejsce zwalniane na bazy Trivy. Bloki wycięte z workflowu
# biegną na atrapach docker, trivy, cosign i gh, więc testy uruchamiają dostarczany kod.
# Wspólne helpery (fail, block, job, step, line_of, pinned) są w lib/workflow.sh.
# shellcheck disable=SC2016 # dosłowne wyrażenia GitHuba
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/workflow.sh
source "$(dirname "$0")/lib/workflow.sh"
# shellcheck disable=SC2034 # workflow czyta lib/workflow.sh
workflow="$root/.github/workflows/deploy.yml"

# --- cache ---
# Nagłówek deploy.yml obiecuje cache: każdy build-push-action ma cache-from i cache-to w GHA z własnym scope,
# a bootJar biegnie po setup-gradle w tym samym jobie.
(
job=$(awk '/^  build-push:$/{p=1;next} /^  [a-z-]+:$/{p=0} p' "$workflow")
builds=$(grep -c 'uses: docker/build-push-action@' <<<"$job")
[[ $builds -ge 4 ]] || fail "expected the four image builds, found $builds"
[[ $(grep -c 'cache-from: type=gha,scope=' <<<"$job") -eq $builds ]] || fail 'every image build reads the GHA layer cache'
[[ $(grep -c 'cache-to: type=gha,mode=max,scope=' <<<"$job") -eq $builds ]] || fail 'every image build writes the GHA layer cache'
scopes=$(grep -oE 'cache-to: type=gha,mode=max,scope=.*$' <<<"$job" | sort | uniq -d)
[[ -z "$scopes" ]] || fail "two images share a cache scope: $scopes"
gradle=$(grep -n 'uses: gradle/actions/setup-gradle@' <<<"$job" | cut -d: -f1)
bootjar=$(grep -n 'name: Build bootJar' <<<"$job" | cut -d: -f1)
[[ -n "$gradle" && -n "$bootjar" && "$gradle" -lt "$bootjar" ]] || fail 'setup-gradle must run before the bootJar build'

echo 'OK: deploy.yml caches every image build per image and builds bootJar with the Gradle cache'
)

# --- signed-images ---
# Łańcuch dostaw w deploy.yml (etap 5.2): build-push ustala digest każdego skanowanego obrazu, Grype i Trivy skanują ten
# digest jako bramka, a osobny job sign podpisuje cosign keyless dokładnie te digesty, dopiero gdy obie bramki przeszły.
# sign nie uruchamia kodu repozytorium i tylko on ma id-token: write, więc kod zależności w buildzie nie dostaje
# tożsamości podpisu. Bloki digestów, Trivy i podpisu są wycinane między znacznikami i uruchamiane z atrapami docker,
# trivy i cosign.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

backend_digest="sha256:$(printf 'b%.0s' {1..64})"
frontend_digest="sha256:$(printf 'f%.0s' {1..64})"
backend="ghcr.io/owner/app-backend@$backend_digest"
frontend="ghcr.io/owner/app-frontend@$frontend_digest"
migrate_digest="sha256:$(printf 'a%.0s' {1..64})"
worker_digest="sha256:$(printf 'e%.0s' {1..64})"
migrate="ghcr.io/owner/app-migrate@$migrate_digest"
worker="ghcr.io/owner/app-eval-worker@$worker_digest"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/docker" <<'STUB'
#!/usr/bin/env bash
# docker buildx imagetools inspect REF --format '{{json .Manifest}}': indeks obrazu z digestem zależnym od nazwy.
[[ "$1 $2 $3" == "buildx imagetools inspect" && "$5" == "--format" && "$6" == '{{json .Manifest}}' ]] || exit 2
case "$4" in
  ghcr.io/owner/app-backend:2.0.0) hex=b ;;
  ghcr.io/owner/app-frontend:3.0.0) hex=f ;;
  ghcr.io/owner/app-migrate:2.0.0) hex=a ;;
  ghcr.io/owner/app-eval-worker:2.0.0) hex=e ;;
  *) echo "no such manifest: $4" >&2; exit 1 ;;
esac
printf '{"mediaType":"application/vnd.oci.image.index.v1+json","digest":"sha256:%s","size":856}\n' "$(printf "$hex%.0s" {1..64})"
STUB
cat > "$tmp/bin/trivy" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
[[ -n "${FAIL_ON:-}" && "${!#}" == *"$FAIL_ON"* ]] && exit 1
exit 0
STUB
cat > "$tmp/bin/cosign" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
STUB
chmod +x "$tmp/bin/docker" "$tmp/bin/trivy" "$tmp/bin/cosign"

# --- build-push: digesty skanowanych obrazów ---
build_push=$(job build-push)
digests_step=$(step build-push 'Resolve the digests of the scanned images')
[[ -n "$digests_step" ]] || fail "build-push must have the step 'Resolve the digests of the scanned images'"
grep -qFx '        id: digests' <<< "$digests_step" || fail 'the digest step must have the id digests'
grep -qFx '        if: ${{ inputs.scan-images }}' <<< "$digests_step" || fail 'the digests are resolved exactly when the images are scanned'
grep -qFx '          SINGLE_IMAGE: ${{ inputs.single-image }}' <<< "$digests_step" \
  || fail 'the digest step must pass inputs.single-image as SINGLE_IMAGE in its env:'
for pass in '          HAS_MIGRATE: ${{ inputs.has-migrate }}' '          HAS_WORKER: ${{ inputs.has-worker }}' \
  '          MIGRATE_IMAGE_SUFFIX: ${{ inputs.migrate-image-suffix }}'; do
  grep -qFx -- "$pass" <<< "$digests_step" || fail "the digest step must pass in its env: $pass"
done
block image-digests > "$tmp/digests.sh"
[[ -s "$tmp/digests.sh" ]] || fail 'deploy.yml has no image-digests block between its markers'
digests() {
  : > "$tmp/github-output"
  (env PATH="$tmp/bin:$PATH" GITHUB_OUTPUT="$tmp/github-output" REGISTRY=ghcr.io OWNER=owner APP=app BACKEND_VER=2.0.0 \
    FRONTEND_VER=3.0.0 MIGRATE_VER=2.0.0 MIGRATE_IMAGE_SUFFIX=migrate "$@" bash "$tmp/digests.sh") > "$tmp/out" 2>&1 || return 1
  paste -sd'|' - < "$tmp/github-output"
}
outputs=$(digests SINGLE_IMAGE=false) || fail 'the image-digests block must run for two images'
[[ "$outputs" == "backend=$backend|frontend=$frontend|images=$backend $frontend|backend-digest=$backend_digest|frontend-digest=$frontend_digest|migrate=|worker=|warn-images=|service-digests=" ]] \
  || fail "two images must resolve to the digest references and the digests of the backend and the frontend, got: $outputs"
outputs=$(digests SINGLE_IMAGE=true FRONTEND_VER='') || fail 'the image-digests block must run for a single image'
[[ "$outputs" == "backend=$backend|frontend=|images=$backend|backend-digest=$backend_digest|frontend-digest=|migrate=|worker=|warn-images=|service-digests=" ]] \
  || fail "a single image must resolve only the backend, got: $outputs"
digests SINGLE_IMAGE=false BACKEND_VER=9.9.9 > /dev/null && fail 'a tag missing from GHCR must fail the digest step'

# Obrazy migracji i eval-worker: skan i podpis w fazie ostrzeżenia (ADR-0019). Digest ustalany jak dla bramkowanych
# obrazów, ale nie trafia do listy bramki, a brak obrazu w GHCR tylko ostrzega.
outputs=$(digests SINGLE_IMAGE=false HAS_MIGRATE=true HAS_WORKER=true) || fail 'the image-digests block must run with the migrate and eval-worker images'
[[ "$outputs" == "backend=$backend|frontend=$frontend|images=$backend $frontend|backend-digest=$backend_digest|frontend-digest=$frontend_digest|migrate=$migrate|worker=$worker|warn-images=$migrate $worker|service-digests=" ]] \
  || fail "the migrate and eval-worker images must resolve to digest references outside the gated list, got: $outputs"
outputs=$(digests SINGLE_IMAGE=false HAS_MIGRATE=true HAS_WORKER=true MIGRATE_VER=0007) \
  || fail 'a migrate image missing from GHCR must not fail the digest step in the warn phase'
[[ "$outputs" == *"|migrate=|worker=$worker|warn-images=$worker|service-digests=" ]] || fail "a migrate image missing from GHCR is left out, got: $outputs"
grep -qF '::warning title=PLAT-SCA-001 (warn phase)::' "$tmp/out" || fail 'a migrate image missing from GHCR must leave a warning'

last_build=$(grep -nF -- '- name: Build & push' <<< "$build_push" | tail -1 | cut -d: -f1)
digests_line=$(line_of build-push '- name: Resolve the digests of the scanned images')
grype_line=$(line_of build-push '- name: Grype scan — backend (gate)')
[[ "$last_build" -lt "$digests_line" && "$digests_line" -lt "$grype_line" ]] \
  || fail 'the digests are resolved after every image is pushed and before the first scan'

# --- bramka Grype: skanuje digest, który potem jest podpisany ---
grep -qFx '          image: ${{ steps.digests.outputs.backend }}' <<< "$(step build-push 'Grype scan — backend (gate)')" \
  || fail 'Grype must scan the backend by its digest, the one the sign job signs'
grep -qFx '          image: ${{ steps.digests.outputs.frontend }}' <<< "$(step build-push 'Grype scan — frontend (gate)')" \
  || fail 'Grype must scan the frontend by its digest, the one the sign job signs'
for image in migrate:has-migrate eval-worker:has-worker; do
  name=${image%%:*} input=${image#*:} output=${name#eval-}
  grype=$(step build-push "Grype scan — $name (warn phase)")
  [[ -n "$grype" ]] || fail "build-push must have the step 'Grype scan — $name (warn phase)'"
  grep -qFx "        id: grype-$output" <<< "$grype" || fail "the $name Grype step must have the id grype-$output"
  grep -qFx "        if: \${{ inputs.scan-images && inputs.$input }}" <<< "$grype" \
    || fail "the $name image is scanned exactly when the images are scanned and $input is set"
  grep -qFx '        continue-on-error: true' <<< "$grype" || fail "the $name Grype scan only warns in this phase (ADR-0019)"
  grep -qFx "          image: \${{ steps.digests.outputs.$output }}" <<< "$grype" || fail "Grype must scan the $name image by its digest"
  grep -qFx '          fail-build: true' <<< "$grype" || fail "the $name Grype scan must report a failed outcome on a finding"
  grep -qFx '          severity-cutoff: ${{ inputs.scan-severity }}' <<< "$grype" || fail "the $name Grype scan uses scan-severity"
  grep -qFx '          only-fixed: true' <<< "$grype" || fail "the $name Grype scan counts only fixable findings, as the gates do"
done

# --- bramka Trivy obok Grype ---
setup_trivy=$(step build-push 'Set up Trivy')
[[ -n "$setup_trivy" ]] || fail "build-push must have the step 'Set up Trivy'"
grep -qFx '        if: ${{ inputs.scan-images }}' <<< "$setup_trivy" || fail 'Trivy is installed exactly when the images are scanned'
pinned aquasecurity/setup-trivy "$setup_trivy" || fail 'setup-trivy must be pinned to a commit SHA with a # vX.Y.Z comment'
grep -qE '^          version: v[0-9]+\.[0-9]+\.[0-9]+$' <<< "$setup_trivy" \
  || fail 'Trivy must be pinned to an exact version, never latest'
trivy_step=$(step build-push 'Trivy scan — scanned images (gate)')
[[ -n "$trivy_step" ]] || fail "build-push must have the step 'Trivy scan — scanned images (gate)'"
grep -qFx '        if: ${{ inputs.scan-images }}' <<< "$trivy_step" || fail 'the Trivy gate runs exactly when the images are scanned'
grep -qFx '          IMAGES: ${{ steps.digests.outputs.images }}' <<< "$trivy_step" \
  || fail 'Trivy must scan the digest references the digest step resolved'
grep -qFx '          SCAN_SEVERITY: ${{ inputs.scan-severity }}' <<< "$trivy_step" \
  || fail 'Trivy must take its threshold from inputs.scan-severity, as Grype does'
grep -qFx '        id: trivy' <<< "$trivy_step" || fail 'the Trivy step must have the id trivy'
grep -qFx '          WARN_IMAGES: ${{ steps.digests.outputs.warn-images }}' <<< "$trivy_step" \
  || fail 'Trivy must also scan the migrate and eval-worker images in the warn phase'
grep -qF 'continue-on-error' <<< "$trivy_step" && fail 'the Trivy scan is a gate and must not continue on error'
trivy_line=$(line_of build-push '- name: Trivy scan — scanned images (gate)')
[[ "$(line_of build-push '- name: Set up Trivy')" -lt "$trivy_line" && "$digests_line" -lt "$trivy_line" ]] \
  || fail 'Trivy is set up and the digests resolved before the Trivy scan'

block trivy-scan > "$tmp/trivy.sh"
[[ -s "$tmp/trivy.sh" ]] || fail 'deploy.yml has no trivy-scan block between its markers'
trivy_scan() {
  : > "$tmp/calls"
  mkdir -p "$tmp/checkout"
  (cd "$tmp/checkout" && env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" IMAGES="$backend $frontend" SCAN_SEVERITY=high "$@" \
    bash "$tmp/trivy.sh") > "$tmp/out" 2>&1
}
trivy_scan || fail 'the trivy-scan block must pass when Trivy finds nothing'
[[ $(grep -c . "$tmp/calls") -eq 2 ]] || fail "Trivy must scan each image once, got: $(paste -sd'|' - < "$tmp/calls")"
for image in "$backend" "$frontend"; do
  call=$(grep -F -- " $image" "$tmp/calls") || fail "Trivy must scan $image by its digest"
  [[ "$call" == "image "* && "${call##* }" == "$image" ]] || fail "Trivy must run 'trivy image … $image', got: $call"
  for flag in '--image-src remote' '--scanners vuln' '--ignore-unfixed' '--exit-code 1' '--severity HIGH,CRITICAL'; do
    grep -qF -- " $flag " <<< " $call " || fail "the Trivy gate must pass $flag, got: $call"
  done
  grep -qF -- '--ignorefile' <<< "$call" && fail 'without .trivyignore.yaml Trivy must get no --ignorefile'
done

printf 'vulnerabilities: []\n' > "$tmp/checkout/.trivyignore.yaml"
trivy_scan || fail 'the trivy-scan block must pass with a .trivyignore.yaml'
[[ $(grep -cF -- '--ignorefile .trivyignore.yaml' "$tmp/calls") -eq 2 ]] \
  || fail 'with .trivyignore.yaml in the repository root Trivy must read it for every image'
rm "$tmp/checkout/.trivyignore.yaml"

severity_of() { trivy_scan SCAN_SEVERITY="$1" || return 1; head -1 "$tmp/calls" | grep -oE -- '--severity [A-Z,]+' | cut -d' ' -f2; }
[[ "$(severity_of critical)" == 'CRITICAL' ]] || fail 'scan-severity critical must fail Trivy on CRITICAL only'
[[ "$(severity_of medium)" == 'MEDIUM,HIGH,CRITICAL' ]] || fail 'scan-severity medium must fail Trivy on MEDIUM and above'
[[ "$(severity_of low)" == 'LOW,MEDIUM,HIGH,CRITICAL' ]] || fail 'scan-severity low must fail Trivy on LOW and above'
[[ "$(severity_of negligible)" == 'UNKNOWN,LOW,MEDIUM,HIGH,CRITICAL' ]] || fail 'scan-severity negligible must fail Trivy on every severity'
trivy_scan SCAN_SEVERITY=severe && fail 'an unknown scan-severity must fail the Trivy gate'
grep -qF 'scan-severity' "$tmp/out" || fail 'the refusal of an unknown threshold must name scan-severity'

trivy_scan FAIL_ON=app-backend && fail 'a finding in the backend must fail the Trivy gate'
[[ $(grep -c . "$tmp/calls") -eq 2 ]] || fail 'a finding in one image must not stop the scan of the others'

: > "$tmp/github-output"
trivy_scan GITHUB_OUTPUT="$tmp/github-output" WARN_IMAGES="$migrate $worker" FAIL_ON=app-migrate \
  || fail 'a finding in the migrate image only warns in this phase (ADR-0019)'
[[ $(grep -c . "$tmp/calls") -eq 4 ]] || fail 'Trivy must scan the gated and the warn-phase images'
grep -qF -- "--exit-code 1 --severity HIGH,CRITICAL" <<< "$(grep -F " $worker" "$tmp/calls")" \
  || fail 'the warn-phase scan must use the flags of the gate'
grep -qF "::warning title=PLAT-SCA-001 (warn phase)::[PLAT-SCA-001] Trivy found" "$tmp/out" \
  || fail 'a finding in the migrate image must leave a PLAT-SCA-001 warning'
[[ "$(cat "$tmp/github-output")" == "warn-passed=$worker" ]] \
  || fail "only the warn-phase images that passed Trivy are reported, got: $(cat "$tmp/github-output")"

# --- faza ostrzeżenia: podpis tylko obrazów, które przeszły Grype i Trivy ---
warn_step=$(step build-push 'Choose the migrate and eval-worker digests to sign (warn phase)')
[[ -n "$warn_step" ]] || fail "build-push must have the step 'Choose the migrate and eval-worker digests to sign (warn phase)'"
grep -qFx '        id: warn-phase' <<< "$warn_step" || fail 'the warn-phase step must have the id warn-phase'
grep -qFx '        if: ${{ inputs.scan-images }}' <<< "$warn_step" || fail 'the warn-phase step runs exactly when the images are scanned'
for pass in '          MIGRATE_IMAGE: ${{ steps.digests.outputs.migrate }}' '          WORKER_IMAGE: ${{ steps.digests.outputs.worker }}' \
  '          GRYPE_MIGRATE: ${{ steps.grype-migrate.outcome }}' '          GRYPE_WORKER: ${{ steps.grype-worker.outcome }}' \
  '          TRIVY_PASSED: ${{ steps.trivy.outputs.warn-passed }}'; do
  grep -qFx -- "$pass" <<< "$warn_step" || fail "the warn-phase step must pass in its env: $pass"
done
[[ "$trivy_line" -lt "$(line_of build-push '- name: Choose the migrate and eval-worker digests to sign (warn phase)')" ]] \
  || fail 'the warn-phase digests are chosen after the Trivy scan'
block warn-phase-sign > "$tmp/warn.sh"
[[ -s "$tmp/warn.sh" ]] || fail 'deploy.yml has no warn-phase-sign block between its markers'
warn_phase() {
  : > "$tmp/github-output"
  (env GITHUB_OUTPUT="$tmp/github-output" "$@" bash "$tmp/warn.sh") > "$tmp/out" 2>&1 || return 1
  paste -sd'|' - < "$tmp/github-output"
}
outputs=$(warn_phase MIGRATE_IMAGE="$migrate" WORKER_IMAGE="$worker" GRYPE_MIGRATE=success GRYPE_WORKER=success \
  TRIVY_PASSED="$migrate $worker") || fail 'the warn-phase-sign block must run'
[[ "$outputs" == "migrate-digest=$migrate_digest|worker-digest=$worker_digest" ]] \
  || fail "images that passed both scans are signed, got: $outputs"
grep -q '::warning' "$tmp/out" && fail 'images that passed both scans need no warning'
outputs=$(warn_phase MIGRATE_IMAGE="$migrate" WORKER_IMAGE="$worker" GRYPE_MIGRATE=failure GRYPE_WORKER=success \
  TRIVY_PASSED="$migrate") || fail 'a failed warn-phase scan must not fail the run'
[[ "$outputs" == "migrate-digest=|worker-digest=" ]] || fail "an image that failed Grype or Trivy stays unsigned, got: $outputs"
[[ $(grep -c '::warning title=PLAT-SCA-001 (warn phase)::' "$tmp/out") -eq 2 ]] \
  || fail 'each image that stays unsigned must leave a PLAT-SCA-001 warning'
outputs=$(warn_phase GRYPE_MIGRATE=skipped GRYPE_WORKER=skipped) || fail 'the warn-phase-sign block must run without the images'
[[ "$outputs" == "migrate-digest=|worker-digest=" ]] || fail "without the images nothing more is signed, got: $outputs"
grep -q '::warning' "$tmp/out" && fail 'an image that was not built needs no warning'

# --- sign: podpis po obu bramkach, w jobie bez kodu repozytorium ---
# GitHub pomija wyjście joba, w którym jest wartość sekretu, a właściciel w referencji obrazu bywa wartością sekretu
# (GPR_USER konsumenta), więc build-push wystawia same digesty, a sign składa z nich referencje.
job_outputs=$(awk '/^    outputs:$/ { p = 1; next } p && /^      / { print; next } p { exit }' <<< "$build_push")
[[ "$job_outputs" == $'      backend-digest: ${{ steps.digests.outputs.backend-digest }}\n      frontend-digest: ${{ steps.digests.outputs.frontend-digest }}\n      migrate-digest: ${{ steps.warn-phase.outputs.migrate-digest }}\n      worker-digest: ${{ steps.warn-phase.outputs.worker-digest }}\n      service-digests: ${{ steps.digests.outputs.service-digests }}\n      image-digest: ${{ steps.digests.outputs.image-digest }}' ]] \
  || fail "build-push must expose only the scanned digests, never a reference with the owner, which GitHub drops when a secret holds that value; got: $(paste -sd'|' - <<< "$job_outputs")"
grep -qF 'id-token' <<< "$build_push" && fail 'build-push runs dependency code, so it must never get id-token: write'
sign=$(job sign)
[[ -n "$sign" ]] || fail 'deploy.yml must have a sign job'
grep -qFx '    needs: [versions, build-push]' <<< "$sign" || fail 'sign must wait for versions and for build-push with its gates'
grep -qFx '    if: ${{ inputs.scan-images }}' <<< "$sign" \
  || fail 'sign must run exactly when the images were scanned, and only after build-push succeeded'
grep -qE '^    timeout-minutes: [0-9]+$' <<< "$sign" || fail 'the sign job needs a time limit'
permissions=$(awk '/^    permissions:$/ { p = 1; next } p && /^      / { print; next } p { exit }' <<< "$sign")
[[ "$permissions" == $'      id-token: write\n      packages: write' ]] \
  || fail "sign needs exactly id-token: write and packages: write, got: $(paste -sd'|' - <<< "$permissions")"
grep -qE 'actions/checkout|gradlew|npm ' <<< "$sign" && fail 'sign must not check out or run the code of the repository'
grep -qFx '      BACKEND_DIGEST: ${{ needs.build-push.outputs.backend-digest }}' <<< "$sign" \
  || fail 'sign must sign exactly the backend digest that build-push scanned'
grep -qFx '      FRONTEND_DIGEST: ${{ needs.build-push.outputs.frontend-digest }}' <<< "$sign" \
  || fail 'sign must sign exactly the frontend digest that build-push scanned'
grep -qFx '      IMAGE_PREFIX: ghcr.io/${{ needs.versions.outputs.owner }}/${{ inputs.app-name }}' <<< "$sign" \
  || fail 'sign must know the image prefix of the application'
for pass in '      MIGRATE_DIGEST: ${{ needs.build-push.outputs.migrate-digest }}' \
  '      WORKER_DIGEST: ${{ needs.build-push.outputs.worker-digest }}' '      MIGRATE_IMAGE_SUFFIX: ${{ inputs.migrate-image-suffix }}'; do
  grep -qFx -- "$pass" <<< "$sign" || fail "sign must get in its env: $pass"
done
pinned sigstore/cosign-installer "$(step sign 'Install cosign')" \
  || fail "sign must install cosign in the step 'Install cosign' with sigstore/cosign-installer pinned to a commit SHA"

block sign-images > "$tmp/sign.sh"
[[ -s "$tmp/sign.sh" ]] || fail 'deploy.yml has no sign-images block between its markers'
sign_images() {
  : > "$tmp/calls"
  (env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" IMAGE_PREFIX=ghcr.io/owner/app "$@" bash "$tmp/sign.sh") > "$tmp/out" 2>&1
}
sign_images BACKEND_DIGEST="$backend_digest" FRONTEND_DIGEST="$frontend_digest" \
  || fail 'the sign-images block must sign two scanned images'
[[ "$(paste -sd'|' - < "$tmp/calls")" == "sign --yes $backend|sign --yes $frontend" ]] \
  || fail "each digest must be signed keyless, by digest, without a prompt, got: $(paste -sd'|' - < "$tmp/calls")"
sign_images BACKEND_DIGEST="$backend_digest" FRONTEND_DIGEST="$frontend_digest" MIGRATE_DIGEST="$migrate_digest" \
  WORKER_DIGEST="$worker_digest" MIGRATE_IMAGE_SUFFIX=migrate || fail 'the sign-images block must sign four scanned images'
[[ "$(paste -sd'|' - < "$tmp/calls")" == "sign --yes $backend|sign --yes $frontend|sign --yes $migrate|sign --yes $worker" ]] \
  || fail "the migrate and eval-worker images that passed their scans are signed too, got: $(paste -sd'|' - < "$tmp/calls")"
sign_images BACKEND_DIGEST="$backend_digest" FRONTEND_DIGEST="$frontend_digest" MIGRATE_DIGEST='sha256:abc' \
  MIGRATE_IMAGE_SUFFIX=migrate && fail 'a bad migrate digest must refuse the whole set'
[[ ! -s "$tmp/calls" ]] || fail 'sign checks the migrate digest before it signs any'
sign_images BACKEND_DIGEST="$backend_digest" FRONTEND_DIGEST='' || fail 'the sign-images block must sign a single scanned image'
[[ "$(paste -sd'|' - < "$tmp/calls")" == "sign --yes $backend" ]] \
  || fail "a single image must sign only the backend, got: $(paste -sd'|' - < "$tmp/calls")"
for bad in '' '2.0.0' 'sha256:abc' "sha256:$(printf 'B%.0s' {1..64})" "$backend_digest ghcr.io/owner/other-backend@$backend_digest"; do
  sign_images BACKEND_DIGEST="$bad" FRONTEND_DIGEST="$frontend_digest" \
    && fail "sign must refuse the backend digest '$bad': only sha256 digests of the scanned images are signed"
  [[ ! -s "$tmp/calls" ]] || fail "sign must not call cosign at all for the backend digest '$bad'"
done
grep -qF 'build-push resolved no backend digest' <<< "$(sign_images BACKEND_DIGEST='' FRONTEND_DIGEST=''; cat "$tmp/out")" \
  || fail 'a missing backend digest must name build-push as the job that resolved none'
sign_images BACKEND_DIGEST="$backend_digest" FRONTEND_DIGEST='sha256:abc' && fail 'one bad digest must refuse the whole set'
[[ ! -s "$tmp/calls" ]] || fail 'sign checks every digest before it signs any'

# --- kontrakt dla platform-workflows-check: wywołujący nadaje id-token: write ---
for contract in "$root/frontend/packages/versions/workflow-contract.txt" "$root/templates/tests/fixtures/workflow-contract.txt"; do
  for permission in 'id-token: write' 'packages: write'; do
    grep -qFx "deploy.yml job sign permissions $permission" "$contract" \
      || fail "${contract#"$root"/} must list the permission $permission of the sign job of deploy.yml"
  done
done

echo 'OK: deploy.yml scans each image by digest with Grype and Trivy and signs those digests keyless only after both gates'
)

# --- single-image ---
# Tryb jednego obrazu w deploy.yml (single-image): eksport frontendu trafia do jara przed bootJar, a budowany, skanowany
# i wypychany jest tylko obraz backendu, z pustym tagiem frontendu. Bez wejścia deploy.yml działa jak dotąd. Bloki
# preflightu, wersji i skanu Snyka są wycinane między znacznikami i uruchamiane; docker w skanie to atrapa.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# --- wejście ---
input=$(sed -n '/^      single-image:$/,/^      [a-z-]*:$/p' "$workflow")
[[ -n "$input" ]] || fail 'deploy.yml must declare the single-image input'
grep -qFx '        type: boolean' <<< "$input" || fail 'single-image must be a boolean'
grep -qFx '        default: false' <<< "$input" || fail 'single-image must default to false, so a consumer of two images behaves as before'

# --- preflight: jeden obraz wymaga tych samych sekretów co dwa ---
block preflight > "$tmp/preflight.sh"
[[ -s "$tmp/preflight.sh" ]] || fail 'deploy.yml has no preflight block between its markers'
(env GPR_USER=u GPR_KEY=k NPM_GH_TOKEN=n GHCR_OWNER=o bash "$tmp/preflight.sh") > "$tmp/out" 2>&1 \
  || fail 'a single image must pass the preflight when every secret and variable is set'
(env -u NPM_GH_TOKEN GPR_USER=u GPR_KEY=k GHCR_OWNER=o bash "$tmp/preflight.sh") > "$tmp/out" 2>&1 \
  && fail 'a single image must still require NPM_GH_TOKEN: npm ci of the export reads it'

# --- wersje: bez wersji frontendu, więc frontend/package.json nie jest potrzebny ---
block versions > "$tmp/versions.sh"
[[ -s "$tmp/versions.sh" ]] || fail 'deploy.yml has no versions block between its markers'
grep -qFx '          SINGLE_IMAGE: ${{ inputs.single-image }}' <<< "$(job versions)" \
  || fail 'the versions step must pass inputs.single-image as SINGLE_IMAGE in its env:'
mkdir -p "$tmp/checkout/backend"
printf 'version=2.0.0\n' > "$tmp/checkout/backend/gradle.properties"
versions() {
  : > "$tmp/github-output"
  (cd "$tmp/checkout" && env GITHUB_OUTPUT="$tmp/github-output" GHCR_OWNER=Owner MIGRATE_TAG_SOURCE=backend \
    "$@" bash "$tmp/versions.sh") > "$tmp/out" 2>&1 || return 1
  paste -sd' ' - < "$tmp/github-output"
}
outputs=$(versions SINGLE_IMAGE=true) || fail 'with a single image the versions block must run without frontend/package.json'
[[ "$outputs" == 'owner=owner backend=2.0.0 frontend= migrate=2.0.0' ]] \
  || fail "a single image takes the backend version and leaves the frontend tag empty, got: $outputs"
mkdir -p "$tmp/checkout/frontend"
printf '{ "version": "3.0.0" }\n' > "$tmp/checkout/frontend/package.json"
outputs=$(versions SINGLE_IMAGE=false) || fail 'with two images the versions block must run'
[[ "$outputs" == 'owner=owner backend=2.0.0 frontend=3.0.0 migrate=2.0.0' ]] \
  || fail "two images take the versions of the checkout, got: $outputs"

# --- build-push: eksport przed bootJar, bez obrazu frontendu ---
single_backend_if="        if: \${{ inputs.single-image && steps.exists.outputs.backend == 'false' }}"
for name in 'Set up Node for the frontend export' 'Install the frontend for the export' 'Build the frontend export'; do
  body=$(step build-push "$name")
  [[ -n "$body" ]] || fail "build-push must have the step '$name'"
  grep -qFx -- "$single_backend_if" <<< "$body" \
    || fail "'$name' must run exactly when single-image is set and the backend image is not in GHCR yet"
done
node_step=$(step build-push 'Set up Node for the frontend export')
grep -qFx '        uses: actions/setup-node@949feb2413d6458794dcd2491c4babbbce0c15c1 # v7.1.0' <<< "$node_step" \
  || fail 'the Node setup must use the setup-node pin of the other workflows'
grep -qFx '          node-version: "24"' <<< "$node_step" || fail 'the export must build on Node 24, as the other workflows do'
install_step=$(step build-push 'Install the frontend for the export')
grep -qFx '        working-directory: frontend' <<< "$install_step" || fail 'npm ci must run in frontend/'
grep -qFx '        run: npm ci --ignore-scripts' <<< "$install_step" || fail 'npm ci must skip lifecycle scripts, as in frontend-ci'
grep -qFx '          GITHUB_TOKEN: ${{ secrets.NPM_GH_TOKEN }}' <<< "$install_step" \
  || fail 'npm ci must get NPM_GH_TOKEN as GITHUB_TOKEN, which the .npmrc template reads'
build_step=$(step build-push 'Build the frontend export')
grep -qFx '        working-directory: frontend' <<< "$build_step" || fail 'the export must build in frontend/'
grep -qFx '        run: npm run build' <<< "$build_step" || fail 'the export must be npm run build'
grep -qF 'secrets.' <<< "$build_step" && fail 'npm run build runs dependency code and must get no credential'
node_line=$(line_of build-push '- name: Set up Node for the frontend export')
install_line=$(line_of build-push '- name: Install the frontend for the export')
export_line=$(line_of build-push '- name: Build the frontend export')
bootjar_line=$(line_of build-push '- name: Build bootJar')
[[ "$node_line" -lt "$install_line" && "$install_line" -lt "$export_line" && "$export_line" -lt "$bootjar_line" ]] \
  || fail 'Node, npm ci and npm run build must run in that order before bootJar, which packs the export'
grep -qFx "        if: \${{ !inputs.single-image && steps.exists.outputs.frontend == 'false' }}" \
  <<< "$(step build-push 'Build & push — frontend')" || fail 'a single image must not build the frontend image'
grep -qFx '        if: ${{ inputs.scan-images && !inputs.single-image && !inputs.image-only }}' <<< "$(step build-push 'Grype scan — frontend')" \
  || fail 'a single image must not scan a frontend image'

# --- Snyk: skanuje tylko obrazy, które powstały ---
grep -qFx '      SINGLE_IMAGE: ${{ inputs.single-image }}' <<< "$(job snyk-advisory)" \
  || fail 'the Snyk job must pass inputs.single-image as SINGLE_IMAGE in its env:'
block snyk-scan > "$tmp/snyk.sh"
[[ -s "$tmp/snyk.sh" ]] || fail 'deploy.yml has no snyk-scan block between its markers'
mkdir -p "$tmp/bin"
printf '#!/usr/bin/env bash\n[[ "$1" == pull ]] && echo "$2" >> "$PULLS"\nexit 0\n' > "$tmp/bin/docker"
chmod +x "$tmp/bin/docker"
snyk_pulls() {
  : > "$tmp/pulls"
  (env PATH="$tmp/bin:$PATH" PULLS="$tmp/pulls" IMAGE_PREFIX=ghcr.io/o/app BACKEND_VER=2.0.0 SNYK_IMAGE=snyk "$@" \
    bash "$tmp/snyk.sh") > "$tmp/out" 2>&1 || fail 'the snyk-scan block must run'
  paste -sd' ' - < "$tmp/pulls"
}
[[ "$(snyk_pulls SINGLE_IMAGE=true FRONTEND_VER='')" == 'ghcr.io/o/app-backend:2.0.0' ]] \
  || fail 'with a single image Snyk must scan only the backend image'
[[ "$(snyk_pulls SINGLE_IMAGE=false FRONTEND_VER=3.0.0)" == 'ghcr.io/o/app-backend:2.0.0 ghcr.io/o/app-frontend:3.0.0' ]] \
  || fail 'with two images Snyk must still scan the backend and the frontend'

echo 'OK: single-image builds the export into the jar and only the backend image; two images are unchanged'
)

# --- trivy-disk ---
# Miejsce na bazy Trivy w deploy.yml: build-push buduje i wypycha obrazy, a Grype pobiera swoją bazę, zanim Trivy
# pobierze bazę Java DB (blisko 1 GB spakowana). Release Azimuth 0.1.69 padł na "no space left on device" przy jej
# pobieraniu, więc przed instalacją Trivy krok zwalnia cache buildx i bazę Grype, a na runnerze GitHuba także
# narzędzia obrazu, których job nie używa. Blok jest wycinany między znacznikami i uruchamiany z atrapami docker,
# sudo i df; na runnerze self-hosted nie dotyka niczego poza cache joba.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

toolchains=(/usr/local/lib/android /usr/share/dotnet /opt/ghc /usr/local/.ghcup /opt/hostedtoolcache/CodeQL)

# --- krok: po bramkach Grype, przed instalacją Trivy, tylko gdy obrazy są skanowane ---
disk_step=$(step build-push 'Free the disk for the Trivy databases')
[[ -n "$disk_step" ]] || fail "build-push must have the step 'Free the disk for the Trivy databases'"
grep -qFx '        if: ${{ inputs.scan-images }}' <<< "$disk_step" || fail 'the disk is freed exactly when the images are scanned'
grep -qF 'continue-on-error' <<< "$disk_step" && fail 'a failure to free the disk must show, not be hidden by continue-on-error'
disk_line=$(line_of build-push '- name: Free the disk for the Trivy databases')
grype_line=$(grep -nF -- '- name: Grype scan' <<< "$(job build-push)" | tail -1 | cut -d: -f1)
trivy_line=$(line_of build-push '- name: Set up Trivy')
[[ "$grype_line" -lt "$disk_line" && "$disk_line" -lt "$trivy_line" ]] \
  || fail 'the disk is freed after the last Grype gate, which needs its database, and before Trivy is set up'

block trivy-disk > "$tmp/disk.sh"
[[ -s "$tmp/disk.sh" ]] || fail 'deploy.yml has no trivy-disk block between its markers'

mkdir -p "$tmp/bin"
for tool in docker sudo df; do
  printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" %s "$*" >> "$CALLS"\n[[ "%s" == docker && -n "${DOCKER_FAILS:-}" ]] && exit 1\nexit 0\n' \
    "$tool" "$tool" > "$tmp/bin/$tool"
  chmod +x "$tmp/bin/$tool"
done
free_disk() {
  rm -rf "${tmp:?}/home"
  mkdir -p "$tmp/home/.cache/grype/db/6" "$tmp/home/.cache/trivy" "$tmp/home/.gradle/caches"
  : > "$tmp/calls"
  # Runner GitHuba, na którym biegnie ten test, sam ustawia RUNNER_ENVIRONMENT; ustawiają je tu tylko argumenty.
  (env -u RUNNER_ENVIRONMENT PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" HOME="$tmp/home" "$@" bash "$tmp/disk.sh") \
    > "$tmp/out" 2>&1
}
calls_of() { grep "^$1 " "$tmp/calls" | cut -d' ' -f2- || true; }

# --- runner GitHuba: cache buildx, baza Grype i nieużywane narzędzia obrazu ---
free_disk RUNNER_ENVIRONMENT=github-hosted || fail 'the trivy-disk block must pass on a GitHub-hosted runner'
[[ "$(calls_of docker)" == 'buildx prune --all --force' ]] \
  || fail "the build cache of buildx must be pruned in full, got: $(calls_of docker | paste -sd'|' -)"
[[ ! -e "$tmp/home/.cache/grype" ]] || fail "Grype's database must be removed once the Grype gates have passed"
[[ -d "$tmp/home/.cache/trivy" && -d "$tmp/home/.gradle/caches" ]] || fail 'only the Grype cache is removed from the home directory'
[[ "$(calls_of sudo)" == "rm -rf ${toolchains[*]}" ]] \
  || fail "the unused toolchains of the runner image must be removed in one sudo rm -rf, got: $(calls_of sudo | paste -sd'|' -)"
[[ "$(calls_of df | paste -sd'|' -)" == '-h /|-h /' ]] || fail 'the free space must be logged before and after'
[[ "$(head -1 "$tmp/calls")" == 'df -h /' && "$(tail -1 "$tmp/calls")" == 'df -h /' ]] \
  || fail "the free space must be logged first and last, got: $(paste -sd'|' - < "$tmp/calls")"

# --- runner self-hosted: tylko cache joba, nic z systemu ---
free_disk RUNNER_ENVIRONMENT=self-hosted || fail 'the trivy-disk block must pass on a self-hosted runner'
[[ -z "$(calls_of sudo)" ]] || fail 'a self-hosted runner is not ours to strip: sudo must never run there'
[[ "$(calls_of docker)" == 'buildx prune --all --force' && ! -e "$tmp/home/.cache/grype" ]] \
  || fail 'a self-hosted runner still frees the buildx cache and the Grype database'
free_disk || fail 'the trivy-disk block must pass without RUNNER_ENVIRONMENT'
[[ -z "$(calls_of sudo)" ]] || fail 'without RUNNER_ENVIRONMENT the runner is not known to be GitHub-hosted, so sudo must not run'

# --- porażka prune nie zatrzymuje wydania, ale jest widoczna ---
free_disk RUNNER_ENVIRONMENT=github-hosted DOCKER_FAILS=1 || fail 'a failed buildx prune must not fail the release before Trivy runs'
grep -qF '::warning::' "$tmp/out" || fail 'a failed buildx prune must leave a warning in the log'
[[ -n "$(calls_of sudo)" && ! -e "$tmp/home/.cache/grype" ]] || fail 'a failed buildx prune must not stop the rest of the cleanup'

echo 'OK: deploy.yml frees the buildx cache, the Grype database and, on GitHub runners, unused toolchains before Trivy'
)

# --- build-disk ---
# Miejsce na budowanie obrazów w deploy.yml: obraz image-only z torch i modelami (Guardrails 0.1.0, 2026-12-03)
# zapełnił dysk runnera GitHuba już przy eksporcie warstw, a krok trivy-disk zwalnia miejsce dopiero po buildach
# i bramkach Grype. Dlatego pierwszy krok build-push, w każdym trybie, usuwa na runnerze GitHuba narzędzia obrazu,
# których job nie używa, zanim checkout, JDK, cache i buildy zajmą dysk. Blok jest wycinany między znacznikami
# i uruchamiany z atrapami sudo i df; na runnerze self-hosted tylko zapisuje wolne miejsce.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

toolchains=(/usr/local/lib/android /usr/share/dotnet /opt/ghc /usr/local/.ghcup /opt/hostedtoolcache/CodeQL)

# --- krok: pierwszy w build-push, bez warunku ---
disk_step=$(step build-push 'Free the disk for the image builds')
[[ -n "$disk_step" ]] || fail "build-push must have the step 'Free the disk for the image builds'"
grep -qE '^        if:' <<< "$disk_step" && fail 'the disk is freed before the builds of every mode, so the step has no condition'
grep -qF 'continue-on-error' <<< "$disk_step" && fail 'a failure to free the disk must show, not be hidden by continue-on-error'
disk_line=$(line_of build-push '- name: Free the disk for the image builds')
first_step=$(grep -nE '^      - ' <<< "$(job build-push)" | head -1 | cut -d: -f1)
[[ "$disk_line" == "$first_step" ]] \
  || fail 'the disk is freed in the first step, before the checkout, the toolchains, the caches and the builds take space'

block build-disk > "$tmp/disk.sh"
[[ -s "$tmp/disk.sh" ]] || fail 'deploy.yml has no build-disk block between its markers'

mkdir -p "$tmp/bin"
for tool in sudo df; do
  printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" %s "$*" >> "$CALLS"\nexit 0\n' "$tool" > "$tmp/bin/$tool"
  chmod +x "$tmp/bin/$tool"
done
free_disk() {
  : > "$tmp/calls"
  # Runner GitHuba, na którym biegnie ten test, sam ustawia RUNNER_ENVIRONMENT; ustawiają je tu tylko argumenty.
  (env -u RUNNER_ENVIRONMENT PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" "$@" bash "$tmp/disk.sh") > "$tmp/out" 2>&1
}
calls_of() { grep "^$1 " "$tmp/calls" | cut -d' ' -f2- || true; }

# --- runner GitHuba: nieużywane narzędzia obrazu, wolne miejsce przed i po ---
free_disk RUNNER_ENVIRONMENT=github-hosted || fail 'the build-disk block must pass on a GitHub-hosted runner'
[[ "$(calls_of sudo)" == "rm -rf ${toolchains[*]}" ]] \
  || fail "the unused toolchains of the runner image must be removed in one sudo rm -rf, got: $(calls_of sudo | paste -sd'|' -)"
[[ "$(calls_of df | paste -sd'|' -)" == '-h /|-h /' ]] || fail 'the free space must be logged before and after'
[[ "$(head -1 "$tmp/calls")" == 'df -h /' && "$(tail -1 "$tmp/calls")" == 'df -h /' ]] \
  || fail "the free space must be logged first and last, got: $(paste -sd'|' - < "$tmp/calls")"

# --- runner self-hosted albo nieznany: nic z systemu ---
free_disk RUNNER_ENVIRONMENT=self-hosted || fail 'the build-disk block must pass on a self-hosted runner'
[[ -z "$(calls_of sudo)" ]] || fail 'a self-hosted runner is not ours to strip: sudo must never run there'
free_disk || fail 'the build-disk block must pass without RUNNER_ENVIRONMENT'
[[ -z "$(calls_of sudo)" ]] || fail 'without RUNNER_ENVIRONMENT the runner is not known to be GitHub-hosted, so sudo must not run'

echo 'OK: deploy.yml frees the unused toolchains of a GitHub runner before it builds any image'
)

# --- service-images ---
# Obrazy usług (service-images): katalogi w korzeniu repo konsumenta z Dockerfile i package.json, każdy jako obraz
# <app>-<katalog> z tagiem = wersja z jego package.json. To obrazy produkcyjne: te same bramki Grype i Trivy co backend
# i frontend (nie faza ostrzeżenia) i podpis w jobie sign. Pusty domyślny input nie zmienia niczego. Bloki wersji,
# budowania, digestów, Grype, Snyka i podpisu są wycinane między znacznikami i uruchamiane z atrapami.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
renderer_digest="sha256:$(printf 'c%.0s' {1..64})"
pdf_digest="sha256:$(printf 'd%.0s' {1..64})"
backend_digest="sha256:$(printf 'b%.0s' {1..64})"
renderer="ghcr.io/owner/app-media-renderer@$renderer_digest"
pdf="ghcr.io/owner/app-pdf@$pdf_digest"

# --- wejście i wyjście workflowu ---
input=$(sed -n '/^      service-images:$/,/^      [a-z-]*:$/p' "$workflow")
[[ -n "$input" ]] || fail 'deploy.yml must declare the service-images input'
grep -qFx '        type: string' <<< "$input" || fail 'service-images must be a string'
grep -qFx '        default: ""' <<< "$input" || fail 'service-images must default to empty, so every caller behaves as before'
grep -qFx '        value: ${{ jobs.versions.outputs.services }}' <<< "$(sed -n '/^      service-tags:$/,/^      [a-z-]*:$/p' "$workflow")" \
  || fail 'deploy.yml must expose the service-tags output from jobs.versions.outputs.services'

# --- versions: walidacja katalogów i wersja z package.json ---
versions_job=$(job versions)
grep -qFx '      services: ${{ steps.services.outputs.services }}' <<< "$versions_job" || fail 'the versions job must output services'
services_step=$(step versions 'Read the service image versions')
[[ -n "$services_step" ]] || fail "the versions job must have the step 'Read the service image versions'"
grep -qFx '        id: services' <<< "$services_step" || fail 'the service versions step must have the id services'
grep -qFx "        if: \${{ inputs.service-images != '' }}" <<< "$services_step" || fail 'the service versions step runs only with service-images'
grep -qFx '          SERVICE_IMAGES: ${{ inputs.service-images }}' <<< "$services_step" || fail 'service-images must reach the script through env:'
grep -qFx '          MIGRATE_IMAGE_SUFFIX: ${{ inputs.migrate-image-suffix }}' <<< "$services_step" \
  || fail 'the service versions step must know the migration image suffix, which a service must not take'
block service-versions > "$tmp/service-versions.sh"
[[ -s "$tmp/service-versions.sh" ]] || fail 'deploy.yml has no service-versions block between its markers'
checkout="$tmp/checkout"
service() { mkdir -p "$checkout/$1"; : > "$checkout/$1/Dockerfile"; printf '{ "name": "%s", "version": "%s" }\n' "$1" "$2" > "$checkout/$1/package.json"; }
service media-renderer 1.2.3
service pdf 0.1.0
service backend 2.0.0
service prerelease 1.0.0-rc.1
service short 1.2
mkdir -p "$checkout/nodocker" "$checkout/nopackage"
printf '{ "version": "1.0.0" }\n' > "$checkout/nodocker/package.json"
: > "$checkout/nopackage/Dockerfile"
service_versions() {
  : > "$tmp/github-output"
  (cd "$checkout" && env GITHUB_OUTPUT="$tmp/github-output" MIGRATE_IMAGE_SUFFIX=migrate SERVICE_IMAGES="$1" \
    bash "$tmp/service-versions.sh") > "$tmp/out" 2>&1 || return 1
  cat "$tmp/github-output"
}
[[ "$(service_versions media-renderer)" == 'services=media-renderer=1.2.3' ]] \
  || fail "one service takes the version of its package.json, got: $(cat "$tmp/github-output")"
[[ "$(service_versions $'media-renderer\n  pdf ')" == 'services=media-renderer=1.2.3 pdf=0.1.0' ]] \
  || fail "services are separated by any whitespace and keep their order, got: $(cat "$tmp/github-output")"
[[ "$(service_versions '')" == 'services=' ]] || fail 'no service gives an empty list'
for bad in 'Media' '-media' 'media_renderer' '../media-renderer' 'media/renderer' '*' 'missing' 'nodocker' 'nopackage' \
  'prerelease' 'short' 'backend' 'frontend' 'eval-worker' 'migrate' 'pdf pdf'; do
  service_versions "$bad" > /dev/null && fail "service-images '$bad' must fail the versions job"
  grep -qF '::error::' "$tmp/out" || fail "the refusal of service-images '$bad' must be an ::error:: annotation"
  grep -qF 'service-images' "$tmp/out" || fail "the refusal of service-images '$bad' must name service-images"
done

# --- build-push: budowanie, pominięcie istniejącego tagu, sekret npm ---
build_step=$(step build-push 'Build & push — service images')
[[ -n "$build_step" ]] || fail "build-push must have the step 'Build & push — service images'"
grep -qFx "        if: \${{ inputs.service-images != '' }}" <<< "$build_step" || fail 'service images are built only with service-images'
grep -qFx '          SERVICES: ${{ needs.versions.outputs.services }}' <<< "$build_step" || fail 'the build must take the validated services from versions'
grep -qFx '          NPM_GH_TOKEN: ${{ secrets.NPM_GH_TOKEN }}' <<< "$build_step" || fail 'the build must offer NPM_GH_TOKEN as a BuildKit secret, as the frontend build does'
block service-build > "$tmp/service-build.sh"
[[ -s "$tmp/service-build.sh" ]] || fail 'deploy.yml has no service-build block between its markers'
mkdir -p "$tmp/bin"
cat > "$tmp/bin/docker" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
if [[ "$1 $2" == "manifest inspect" ]]; then [[ " ${EXISTING:-} " == *" $3 "* ]]; exit; fi
exit 0
STUB
chmod +x "$tmp/bin/docker"
service_build() {
  : > "$tmp/calls"
  (env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" REGISTRY=ghcr.io OWNER=owner APP=app NPM_GH_TOKEN=npm-token "$@" \
    bash "$tmp/service-build.sh") > "$tmp/out" 2>&1
}
service_build SERVICES='media-renderer=1.2.3 pdf=0.1.0' EXISTING='ghcr.io/owner/app-pdf:0.1.0' || fail 'the service-build block must run'
builds=$(grep '^buildx build ' "$tmp/calls" || true)
[[ $(grep -c . <<< "$builds") -eq 1 ]] || fail "a tag already in GHCR is not built again, got: $(paste -sd'|' - <<< "$builds")"
for arg in 'media-renderer ' '--file media-renderer/Dockerfile' '--push' '--tag ghcr.io/owner/app-media-renderer:1.2.3' \
  '--tag ghcr.io/owner/app-media-renderer:latest' '--secret id=github_token,env=NPM_GH_TOKEN' '--provenance=mode=min'; do
  grep -qF -- "$arg" <<< "$builds" || fail "the service build must pass $arg, got: $builds"
done
grep -qF 'npm-token' "$tmp/calls" && fail 'the npm token must reach BuildKit through env, never on the command line'
service_build SERVICES='' || fail 'the service-build block must run without services'
[[ ! -s "$tmp/calls" ]] || fail 'without services nothing is built'
[[ "$(line_of build-push '- name: Build & push — service images')" -lt "$(line_of build-push '- name: Resolve the digests of the scanned images')" ]] \
  || fail 'service images are pushed before the digests are resolved'

# --- digesty: obrazy usług na liście bramki ---
digests_step=$(step build-push 'Resolve the digests of the scanned images')
grep -qFx '          SERVICES: ${{ needs.versions.outputs.services }}' <<< "$digests_step" || fail 'the digest step must take the services from versions'
grep -qFx '      service-digests: ${{ steps.digests.outputs.service-digests }}' <<< "$(job build-push)" \
  || fail 'build-push must expose the service digests, without the owner'
block image-digests > "$tmp/digests.sh"
cat > "$tmp/bin/docker" <<'STUB'
#!/usr/bin/env bash
case "$4" in
  ghcr.io/owner/app-backend:2.0.0) hex=b ;;
  ghcr.io/owner/app-media-renderer:1.2.3) hex=c ;;
  ghcr.io/owner/app-pdf:0.1.0) hex=d ;;
  *) echo "no such manifest: $4" >&2; exit 1 ;;
esac
printf '{"digest":"sha256:%s"}\n' "$(printf "$hex%.0s" {1..64})"
STUB
digests() {
  : > "$tmp/github-output"
  (env PATH="$tmp/bin:$PATH" GITHUB_OUTPUT="$tmp/github-output" REGISTRY=ghcr.io OWNER=owner APP=app BACKEND_VER=2.0.0 \
    FRONTEND_VER='' MIGRATE_VER=2.0.0 MIGRATE_IMAGE_SUFFIX=migrate SINGLE_IMAGE=true "$@" bash "$tmp/digests.sh") > "$tmp/out" 2>&1 || return 1
  paste -sd'|' - < "$tmp/github-output"
}
outputs=$(digests SERVICES='media-renderer=1.2.3 pdf=0.1.0') || fail 'the image-digests block must run with services'
[[ "$outputs" == "backend=ghcr.io/owner/app-backend@$backend_digest|frontend=|images=ghcr.io/owner/app-backend@$backend_digest $renderer $pdf|backend-digest=$backend_digest|frontend-digest=|migrate=|worker=|warn-images=|service-digests=media-renderer=$renderer_digest pdf=$pdf_digest" ]] \
  || fail "service images join the gated list and expose their digests, got: $outputs"
digests SERVICES='media-renderer=9.9.9' > /dev/null && fail 'a service tag missing from GHCR must fail the digest step, as a gated image'

# --- bramka Grype dla obrazów usług ---
setup_grype=$(step build-push 'Set up Grype for the service images')
[[ -n "$setup_grype" ]] || fail "build-push must have the step 'Set up Grype for the service images'"
grep -qFx '        id: grype-cli' <<< "$setup_grype" || fail 'the Grype setup must have the id grype-cli'
grep -qE '^        uses: anchore/scan-action/download-grype@11983a512817154c80a9db660c1a184be7513ed6 # v7\.4\.3$' <<< "$setup_grype" \
  || fail 'the service images must be scanned by the Grype of the scan-action pin the other gates use'
service_if="        if: \${{ inputs.scan-images && inputs.service-images != '' }}"
grep -qFx -- "$service_if" <<< "$setup_grype" || fail 'Grype is set up for services exactly when they are scanned'
gate=$(step build-push 'Grype scan — service images (gate)')
[[ -n "$gate" ]] || fail "build-push must have the step 'Grype scan — service images (gate)'"
grep -qFx -- "$service_if" <<< "$gate" || fail 'the service Grype gate runs exactly when services are scanned'
grep -qF 'continue-on-error' <<< "$gate" && fail 'the service Grype scan is a gate, not a warn phase'
for pass in '          GRYPE: ${{ steps.grype-cli.outputs.cmd }}' '          SERVICE_DIGESTS: ${{ steps.digests.outputs.service-digests }}' \
  '          SCAN_SEVERITY: ${{ inputs.scan-severity }}'; do
  grep -qFx -- "$pass" <<< "$gate" || fail "the service Grype gate must pass in its env: $pass"
done
gate_line=$(line_of build-push '- name: Grype scan — service images (gate)')
[[ "$(line_of build-push '- name: Resolve the digests of the scanned images')" -lt "$(line_of build-push '- name: Set up Grype for the service images')" \
  && "$(line_of build-push '- name: Set up Grype for the service images')" -lt "$gate_line" \
  && "$gate_line" -lt "$(line_of build-push '- name: Free the disk for the Trivy databases')" ]] \
  || fail 'the service Grype gate runs after the digests and before the disk is freed for Trivy'
block grype-services > "$tmp/grype.sh"
[[ -s "$tmp/grype.sh" ]] || fail 'deploy.yml has no grype-services block between its markers'
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "$CALLS"\n[[ -n "${FAIL_ON:-}" && "$1" == *"$FAIL_ON"* ]] && exit 1\nexit 0\n' > "$tmp/bin/grype"
chmod +x "$tmp/bin/grype"
grype_services() {
  : > "$tmp/calls"
  (env CALLS="$tmp/calls" GRYPE="$tmp/bin/grype" REGISTRY=ghcr.io OWNER=owner APP=app SCAN_SEVERITY=high \
    SERVICE_DIGESTS="media-renderer=$renderer_digest pdf=$pdf_digest" "$@" bash "$tmp/grype.sh") > "$tmp/out" 2>&1
}
grype_services || fail 'the grype-services block must pass when Grype finds nothing'
[[ "$(paste -sd'|' - < "$tmp/calls")" == "$renderer --fail-on high --only-fixed --output table|$pdf --fail-on high --only-fixed --output table" ]] \
  || fail "Grype must scan each service by its digest with the gate's flags, got: $(paste -sd'|' - < "$tmp/calls")"
grype_services FAIL_ON=app-media-renderer && fail 'a finding in a service image must fail the gate'
[[ $(grep -c . "$tmp/calls") -eq 2 ]] || fail 'a finding in one service must not stop the scan of the others'

# --- Snyk: także obrazy usług ---
grep -qFx '      SERVICES: ${{ needs.versions.outputs.services }}' <<< "$(job snyk-advisory)" || fail 'the Snyk job must take the services'
block snyk-scan > "$tmp/snyk.sh"
printf '#!/usr/bin/env bash\n[[ "$1" == pull ]] && echo "$2" >> "$PULLS"\nexit 0\n' > "$tmp/bin/docker"
: > "$tmp/pulls"
(env PATH="$tmp/bin:$PATH" PULLS="$tmp/pulls" IMAGE_PREFIX=ghcr.io/o/app BACKEND_VER=2.0.0 FRONTEND_VER='' SINGLE_IMAGE=true \
  SERVICES='media-renderer=1.2.3' SNYK_IMAGE=snyk bash "$tmp/snyk.sh") > "$tmp/out" 2>&1 || fail 'the snyk-scan block must run with services'
[[ "$(paste -sd' ' - < "$tmp/pulls")" == 'ghcr.io/o/app-backend:2.0.0 ghcr.io/o/app-media-renderer:1.2.3' ]] \
  || fail "Snyk must also scan the service images, got: $(paste -sd' ' - < "$tmp/pulls")"

# --- sign: podpis obrazów usług po bramkach ---
grep -qFx '      SERVICE_DIGESTS: ${{ needs.build-push.outputs.service-digests }}' <<< "$(job sign)" \
  || fail 'sign must sign exactly the service digests that build-push scanned'
block sign-images > "$tmp/sign.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "$CALLS"\n' > "$tmp/bin/cosign"
chmod +x "$tmp/bin/cosign"
sign_images() {
  : > "$tmp/calls"
  (env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" IMAGE_PREFIX=ghcr.io/owner/app BACKEND_DIGEST="$backend_digest" "$@" \
    bash "$tmp/sign.sh") > "$tmp/out" 2>&1
}
sign_images SERVICE_DIGESTS="media-renderer=$renderer_digest pdf=$pdf_digest" || fail 'the sign-images block must sign the service images'
[[ "$(paste -sd'|' - < "$tmp/calls")" == "sign --yes ghcr.io/owner/app-backend@$backend_digest|sign --yes $renderer|sign --yes $pdf" ]] \
  || fail "each service digest must be signed keyless, got: $(paste -sd'|' - < "$tmp/calls")"
for bad in 'media-renderer=sha256:abc' "Media=$renderer_digest" "../x=$renderer_digest" "$renderer_digest" "media-renderer=$renderer_digest pdf="; do
  sign_images SERVICE_DIGESTS="$bad" && fail "sign must refuse the service digests '$bad'"
  [[ ! -s "$tmp/calls" ]] || fail "sign must not call cosign at all for the service digests '$bad'"
done

# --- kontrakt dla platform-workflows-check ---
for contract in "$root/frontend/packages/versions/workflow-contract.txt" "$root/templates/tests/fixtures/workflow-contract.txt"; do
  grep -qFx 'deploy.yml input service-images type=string default=""' "$contract" \
    || fail "${contract#"$root"/} must list the service-images input of deploy.yml"
done

echo 'OK: service-images builds, gates and signs each service image like the backend and the frontend; empty changes nothing'
)

# --- image-only ---
# Obraz z samego Dockerfile (image-only): repozytorium bez backendu Gradle i frontendu buduje jeden obraz
# ghcr.io/<owner>/<app-name> z Dockerfile w image-directory, z tagiem = wersja X.Y.Z z pliku VERSION obok niego. Bez
# odczytu Gradle, JDK, bootJar, obrazów backendu i frontendu i bez sekretów Platform w buildzie, ale z tymi samymi
# bramkami Grype i Trivy i tym samym podpisem co backend. Domyślne false nie zmienia niczego. Bloki preflightu, wersji,
# istniejących tagów, digestów, Snyka i podpisu są wycinane między znacznikami i uruchamiane z atrapami.
(
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
image_digest="sha256:$(printf 'c%.0s' {1..64})"
image="ghcr.io/owner/app@$image_digest"

# --- wejścia i wyjście workflowu ---
input=$(sed -n '/^      image-only:$/,/^      [a-z-]*:$/p' "$workflow")
[[ -n "$input" ]] || fail 'deploy.yml must declare the image-only input'
grep -qFx '        type: boolean' <<< "$input" || fail 'image-only must be a boolean'
grep -qFx '        default: false' <<< "$input" || fail 'image-only must default to false, so every caller behaves as before'
input=$(sed -n '/^      image-directory:$/,/^      [a-z-]*:$/p' "$workflow")
[[ -n "$input" ]] || fail 'deploy.yml must declare the image-directory input'
grep -qFx '        type: string' <<< "$input" || fail 'image-directory must be a string'
grep -qFx '        default: "."' <<< "$input" || fail 'image-directory must default to the repository root'
grep -qFx '        value: ${{ jobs.versions.outputs.image }}' <<< "$(sed -n '/^      image-tag:$/,/^      [a-z-]*:$/p' "$workflow")" \
  || fail 'deploy.yml must expose the image-tag output from jobs.versions.outputs.image'

# --- preflight: obraz nie czyta pakietów Platform, więc wymaga tylko GHCR_OWNER ---
grep -qFx '          IMAGE_ONLY: ${{ inputs.image-only }}' <<< "$(job preflight)" \
  || fail 'the preflight must pass inputs.image-only as IMAGE_ONLY in its env:'
block preflight > "$tmp/preflight.sh"
(env -u GPR_USER -u GPR_KEY -u NPM_GH_TOKEN IMAGE_ONLY=true GHCR_OWNER=o bash "$tmp/preflight.sh") > "$tmp/out" 2>&1 \
  || fail 'image-only must pass the preflight without GPR_USER, GPR_KEY and NPM_GH_TOKEN: its build reads no Platform package'
(env -u GHCR_OWNER IMAGE_ONLY=true GPR_USER=u GPR_KEY=k NPM_GH_TOKEN=n bash "$tmp/preflight.sh") > "$tmp/out" 2>&1 \
  && fail 'image-only must still require GHCR_OWNER, the owner of the signed image'
grep -qF 'GHCR_OWNER' "$tmp/out" || fail 'the preflight must name GHCR_OWNER when it is missing'
(env -u GPR_KEY IMAGE_ONLY=false GPR_USER=u NPM_GH_TOKEN=n GHCR_OWNER=o bash "$tmp/preflight.sh") > "$tmp/out" 2>&1 \
  && fail 'without image-only the preflight must still require GPR_KEY'

# --- versions: bez backend/ i frontend/; wersja z VERSION, katalog i inne tryby walidowane przed buildem ---
versions_job=$(job versions)
grep -qFx '          IMAGE_ONLY: ${{ inputs.image-only }}' <<< "$versions_job" \
  || fail 'the versions step must pass inputs.image-only as IMAGE_ONLY in its env:'
grep -qFx '      image: ${{ steps.image.outputs.image }}' <<< "$versions_job" || fail 'the versions job must output image'
block versions > "$tmp/versions.sh"
mkdir -p "$tmp/empty"
for source in backend changelog; do
  : > "$tmp/github-output"
  (cd "$tmp/empty" && env GITHUB_OUTPUT="$tmp/github-output" GHCR_OWNER=Owner MIGRATE_TAG_SOURCE="$source" SINGLE_IMAGE=false \
    IMAGE_ONLY=true bash "$tmp/versions.sh") > "$tmp/out" 2>&1 \
    || fail 'with image-only the versions block must run without backend/gradle.properties and frontend/package.json'
  [[ "$(paste -sd' ' - < "$tmp/github-output")" == 'owner=owner backend= frontend= migrate=' ]] \
    || fail "image-only leaves the backend, frontend and migration tags empty, got: $(paste -sd' ' - < "$tmp/github-output")"
done

image_step=$(step versions 'Read the image version')
[[ -n "$image_step" ]] || fail "the versions job must have the step 'Read the image version'"
grep -qFx '        id: image' <<< "$image_step" || fail 'the image version step must have the id image'
grep -qFx '        if: ${{ inputs.image-only }}' <<< "$image_step" || fail 'the image version step runs only with image-only'
for pass in '          IMAGE_DIRECTORY: ${{ inputs.image-directory }}' '          SINGLE_IMAGE: ${{ inputs.single-image }}' \
  '          SERVICE_IMAGES: ${{ inputs.service-images }}' '          HAS_MIGRATE: ${{ inputs.has-migrate }}' \
  '          HAS_WORKER: ${{ inputs.has-worker }}'; do
  grep -qFx -- "$pass" <<< "$image_step" || fail "the image version step must pass in its env: $pass"
done
block image-version > "$tmp/image-version.sh"
[[ -s "$tmp/image-version.sh" ]] || fail 'deploy.yml has no image-version block between its markers'
repo="$tmp/repo"
mkdir -p "$repo/server" "$repo/nodocker" "$repo/noversion" "$repo/.hidden"
: > "$repo/Dockerfile"
: > "$repo/server/Dockerfile"
: > "$repo/noversion/Dockerfile"
: > "$repo/.hidden/Dockerfile"
printf '2.0.0' > "$repo/server/VERSION"
printf '1.0.0\n' > "$repo/nodocker/VERSION"
printf '1.0.0\n' > "$repo/.hidden/VERSION"
image_version() {
  : > "$tmp/github-output"
  (cd "$repo" && env GITHUB_OUTPUT="$tmp/github-output" IMAGE_DIRECTORY=. SINGLE_IMAGE=false SERVICE_IMAGES='' \
    HAS_MIGRATE=false HAS_WORKER=false "$@" bash "$tmp/image-version.sh") > "$tmp/out" 2>&1 || return 1
  cat "$tmp/github-output"
}
for version in '1.4' '1.4.0-rc.1' 'v1.4.0' '' ' 1.4.0' $'1.4.0\n1.5.0' $'1.4.0\r'; do
  printf '%s\n' "$version" > "$repo/VERSION"
  image_version > /dev/null && fail "VERSION '$version' must fail the versions job: the tag is X.Y.Z"
  grep -qF '::error::image-only' "$tmp/out" || fail "the refusal of VERSION '$version' must be an ::error:: annotation naming image-only"
done
printf '1.4.0\n' > "$repo/VERSION"
[[ "$(image_version)" == 'image=1.4.0' ]] \
  || fail "the image takes the X.Y.Z of VERSION in the repository root, got: $(cat "$tmp/github-output")"
[[ "$(image_version IMAGE_DIRECTORY=server)" == 'image=2.0.0' ]] \
  || fail "the image takes the VERSION next to the Dockerfile in image-directory, got: $(cat "$tmp/github-output")"
[[ "$(image_version SERVICE_IMAGES=$' \n ')" == 'image=1.4.0' ]] || fail 'service-images with only whitespace lists no service'
for dir in '' '..' '../repo' '/tmp' 'server/' './server' 'server/../..' '.hidden' '*' 'missing' 'nodocker' 'noversion'; do
  image_version IMAGE_DIRECTORY="$dir" > /dev/null && fail "image-directory '$dir' must fail the versions job"
  grep -qF '::error::image-only' "$tmp/out" || fail "the refusal of image-directory '$dir' must be an ::error:: annotation naming image-only"
done
for setting in SINGLE_IMAGE=true SERVICE_IMAGES=media-renderer HAS_MIGRATE=true HAS_WORKER=true; do
  name=$(tr 'A-Z_' 'a-z-' <<< "${setting%%=*}")
  image_version "$setting" > /dev/null && fail "image-only with $name must fail the versions job instead of dropping that image"
  grep -qF "::error::image-only" "$tmp/out" && grep -qF "$name" "$tmp/out" \
    || fail "the refusal of image-only with $name must be an ::error:: annotation naming $name"
done

# --- build-push: bez JDK i Gradle, kroki innych obrazów czekają na wyjście exists, którego image-only nie ustawia ---
build_push=$(job build-push)
grep -qFx '      IMAGE_VER: ${{ needs.versions.outputs.image }}' <<< "$build_push" \
  || fail 'build-push must take the image version from the versions job'
grep -qFx '    timeout-minutes: ${{ inputs.build-timeout-minutes }}' <<< "$build_push" \
  || fail 'the image is built in build-push, whose limit callers raise with build-timeout-minutes'
unguarded=$(awk -v guard='        if: ${{ !inputs.image-only }}' '
  /^      - / { if (setup && !guarded) print first; first = $0; setup = 0; guarded = 0 }
  /uses: (actions\/setup-java|gradle\/actions\/setup-gradle)@/ || /- name: Expose the toolchain JDK to Gradle$/ { setup = 1 }
  $0 == guard { guarded = 1 }
  END { if (setup && !guarded) print first }' <<< "$build_push")
[[ -z "$unguarded" ]] || fail "the JDK and Gradle setup must not run with image-only: $(paste -sd'|' - <<< "$unguarded")"
[[ $(grep -cFx '        if: ${{ !inputs.image-only }}' <<< "$build_push") -eq 4 ]] \
  || fail 'both setup-java steps, setup-gradle and the toolchain export must be skipped with image-only'
for name in 'Set up Node for the frontend export' 'Install the frontend for the export' 'Build the frontend export' 'Build bootJar' \
  'Build & push — backend' 'Build & push — migrate' 'Build & push — eval-worker' 'Build & push — frontend'; do
  condition=$(grep -E '^        if: ' <<< "$(step build-push "$name")" || true)
  [[ "$condition" == *"steps.exists.outputs."*" == 'false'"* ]] \
    || fail "'$name' must wait for its exists output, which image-only leaves unset, got: $condition"
done

exists_step=$(awk '$0 == "      - id: exists" { p = 1; print; next } p && /^      - / { exit } p' <<< "$build_push")
grep -qFx '          IMAGE_ONLY: ${{ inputs.image-only }}' <<< "$exists_step" \
  || fail 'the exists step must pass inputs.image-only as IMAGE_ONLY in its env:'
block image-exists > "$tmp/exists.sh"
[[ -s "$tmp/exists.sh" ]] || fail 'deploy.yml has no image-exists block between its markers'
mkdir -p "$tmp/bin"
cat > "$tmp/bin/docker" <<'STUB'
#!/usr/bin/env bash
[[ "$1 $2" == "manifest inspect" ]] || exit 2
[[ " ${EXISTING:-} " == *" $3 "* ]]
STUB
chmod +x "$tmp/bin/docker"
exists() {
  : > "$tmp/github-output"
  (env PATH="$tmp/bin:$PATH" GITHUB_OUTPUT="$tmp/github-output" REGISTRY=ghcr.io OWNER=owner APP=app IMAGE_VER=1.4.0 \
    BACKEND_VER='' FRONTEND_VER='' MIGRATE_VER='' MIGRATE_IMAGE_SUFFIX=migrate "$@" bash "$tmp/exists.sh") > "$tmp/out" 2>&1 \
    || fail 'the image-exists block must run'
  paste -sd' ' - < "$tmp/github-output"
}
[[ "$(exists IMAGE_ONLY=true)" == 'image=false' ]] || fail 'image-only must report only whether its image tag is in GHCR'
[[ "$(exists IMAGE_ONLY=true EXISTING=ghcr.io/owner/app:1.4.0)" == 'image=true' ]] \
  || fail 'an image tag already in GHCR must not be built again'
[[ "$(exists IMAGE_ONLY=false BACKEND_VER=2.0.0 FRONTEND_VER=3.0.0 MIGRATE_VER=2.0.0 EXISTING=ghcr.io/owner/app-backend:2.0.0)" \
  == 'backend=true frontend=false migrate=false worker=false' ]] || fail 'without image-only the exists step must report the four images as before'

build_step=$(step build-push 'Build & push — image')
[[ -n "$build_step" ]] || fail "build-push must have the step 'Build & push — image'"
grep -qFx "        if: \${{ inputs.image-only && steps.exists.outputs.image == 'false' }}" <<< "$build_step" \
  || fail 'the image is built exactly with image-only and when its tag is not in GHCR yet'
[[ "$(grep -E '^        uses: ' <<< "$build_step")" == "$(grep -E '^        uses: ' <<< "$(step build-push 'Build & push — backend')")" ]] \
  || fail 'the image must be built with the build-push-action pin of the backend'
for line in '          context: ${{ inputs.image-directory }}' '          file: ${{ inputs.image-directory }}/Dockerfile' \
  '          push: true' '            ${{ env.REGISTRY }}/${{ env.OWNER }}/${{ env.APP }}:${{ env.IMAGE_VER }}' \
  '            ${{ env.REGISTRY }}/${{ env.OWNER }}/${{ env.APP }}:latest'; do
  grep -qFx -- "$line" <<< "$build_step" || fail "the image build must set: $line"
done
grep -qE 'secrets|NPM_GH_TOKEN|GPR_' <<< "$build_step" && fail 'the image build gets no credential: it reads no Platform package'
[[ "$(line_of build-push '- name: Build & push — image')" -lt "$(line_of build-push '- name: Resolve the digests of the scanned images')" ]] \
  || fail 'the image is pushed before the digests are resolved'

# --- digest, bramki Grype i Trivy ---
grep -qFx '          IMAGE_ONLY: ${{ inputs.image-only }}' <<< "$(step build-push 'Resolve the digests of the scanned images')" \
  || fail 'the digest step must pass inputs.image-only as IMAGE_ONLY in its env:'
block image-digests > "$tmp/digests.sh"
cat > "$tmp/bin/docker" <<'STUB'
#!/usr/bin/env bash
[[ "$4" == ghcr.io/owner/app:1.4.0 ]] || { echo "no such manifest: $4" >&2; exit 1; }
printf '{"digest":"sha256:%s"}\n' "$(printf 'c%.0s' {1..64})"
STUB
digests() {
  : > "$tmp/github-output"
  (env PATH="$tmp/bin:$PATH" GITHUB_OUTPUT="$tmp/github-output" REGISTRY=ghcr.io OWNER=owner APP=app BACKEND_VER='' \
    FRONTEND_VER='' MIGRATE_VER='' MIGRATE_IMAGE_SUFFIX=migrate SINGLE_IMAGE=false IMAGE_ONLY=true "$@" bash "$tmp/digests.sh") \
    > "$tmp/out" 2>&1 || return 1
  paste -sd'|' - < "$tmp/github-output"
}
outputs=$(digests IMAGE_VER=1.4.0) || fail 'the image-digests block must run with image-only'
[[ "$outputs" == "image=$image|images=$image|image-digest=$image_digest" ]] \
  || fail "image-only must resolve only its image, as the one gated image, got: $outputs"
digests IMAGE_VER=9.9.9 > /dev/null && fail 'an image tag missing from GHCR must fail the digest step'

gate=$(step build-push 'Grype scan — image (gate)')
[[ -n "$gate" ]] || fail "build-push must have the step 'Grype scan — image (gate)'"
grep -qFx '        if: ${{ inputs.scan-images && inputs.image-only }}' <<< "$gate" \
  || fail 'the image Grype gate runs exactly when the images are scanned with image-only'
[[ "$(grep -E '^        uses: ' <<< "$gate")" == "$(grep -E '^        uses: ' <<< "$(step build-push 'Grype scan — backend (gate)')")" ]] \
  || fail 'the image must be scanned with the scan-action pin of the backend gate'
for line in '          image: ${{ steps.digests.outputs.image }}' '          fail-build: true' \
  '          severity-cutoff: ${{ inputs.scan-severity }}' '          only-fixed: true'; do
  grep -qFx -- "$line" <<< "$gate" || fail "the image Grype gate must set: $line"
done
grep -qF 'continue-on-error' <<< "$gate" && fail 'the image Grype scan is a gate, not a warn phase'
grep -qFx '        if: ${{ inputs.scan-images && !inputs.image-only }}' <<< "$(step build-push 'Grype scan — backend (gate)')" \
  || fail 'image-only has no backend image for the backend Grype gate'
gate_line=$(line_of build-push '- name: Grype scan — image (gate)')
[[ "$(line_of build-push '- name: Resolve the digests of the scanned images')" -lt "$gate_line" \
  && "$gate_line" -lt "$(line_of build-push '- name: Free the disk for the Trivy databases')" ]] \
  || fail 'the image Grype gate runs after the digests and before the disk is freed for Trivy'

# --- Snyk: tylko ten obraz ---
snyk_job=$(job snyk-advisory)
for pass in '      IMAGE_ONLY: ${{ inputs.image-only }}' '      IMAGE_VER: ${{ needs.versions.outputs.image }}'; do
  grep -qFx -- "$pass" <<< "$snyk_job" || fail "the Snyk job must get in its env: $pass"
done
block snyk-scan > "$tmp/snyk.sh"
printf '#!/usr/bin/env bash\n[[ "$1" == pull ]] && echo "$2" >> "$PULLS"\nexit 0\n' > "$tmp/bin/docker"
: > "$tmp/pulls"
(env PATH="$tmp/bin:$PATH" PULLS="$tmp/pulls" IMAGE_PREFIX=ghcr.io/o/app BACKEND_VER='' FRONTEND_VER='' SINGLE_IMAGE=false \
  SERVICES='' IMAGE_ONLY=true IMAGE_VER=1.4.0 SNYK_IMAGE=snyk bash "$tmp/snyk.sh") > "$tmp/out" 2>&1 \
  || fail 'the snyk-scan block must run with image-only'
[[ "$(paste -sd' ' - < "$tmp/pulls")" == 'ghcr.io/o/app:1.4.0' ]] \
  || fail "with image-only Snyk must scan only the image, got: $(paste -sd' ' - < "$tmp/pulls")"

# --- sign: podpis tego digestu po obu bramkach ---
sign_job=$(job sign)
for pass in '      IMAGE_ONLY: ${{ inputs.image-only }}' '      IMAGE_DIGEST: ${{ needs.build-push.outputs.image-digest }}'; do
  grep -qFx -- "$pass" <<< "$sign_job" || fail "sign must get in its env: $pass"
done
block sign-images > "$tmp/sign.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "$CALLS"\n' > "$tmp/bin/cosign"
chmod +x "$tmp/bin/cosign"
sign_images() {
  : > "$tmp/calls"
  (env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" IMAGE_PREFIX=ghcr.io/owner/app IMAGE_ONLY=true "$@" bash "$tmp/sign.sh") \
    > "$tmp/out" 2>&1
}
sign_images IMAGE_DIGEST="$image_digest" || fail 'the sign-images block must sign the image with image-only'
[[ "$(paste -sd'|' - < "$tmp/calls")" == "sign --yes $image" ]] \
  || fail "image-only must sign exactly its scanned digest, keyless, got: $(paste -sd'|' - < "$tmp/calls")"
sign_images IMAGE_DIGEST='' && fail 'image-only without an image digest must not sign'
grep -qF 'build-push resolved no image digest' "$tmp/out" || fail 'a missing image digest must name build-push as the job that resolved none'
for bad in '1.4.0' 'sha256:abc' "$image_digest ghcr.io/owner/other@$image_digest"; do
  sign_images IMAGE_DIGEST="$bad" && fail "sign must refuse the image digest '$bad'"
  [[ ! -s "$tmp/calls" ]] || fail "sign must not call cosign at all for the image digest '$bad'"
done

# --- kontrakt dla platform-workflows-check ---
for contract in "$root/frontend/packages/versions/workflow-contract.txt" "$root/templates/tests/fixtures/workflow-contract.txt"; do
  for entry in 'deploy.yml input image-only type=boolean default=false' 'deploy.yml input image-directory type=string default="."'; do
    grep -qFx "$entry" "$contract" || fail "${contract#"$root"/} must list: $entry"
  done
done

echo 'OK: image-only builds one image from a Dockerfile, gates it with Grype and Trivy and signs it; the default changes nothing'
)
