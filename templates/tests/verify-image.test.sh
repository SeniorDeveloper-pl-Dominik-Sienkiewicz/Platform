#!/usr/bin/env bash
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/workflow.sh
source "$(dirname "$0")/lib/workflow.sh"
workflow="$root/.github/workflows/verify-image.yml"
[[ -f "$workflow" ]] || fail 'the reusable image verification workflow is missing'
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

extract_step "$workflow" 'Validate image reference' > "$tmp/reference"
extract_step "$workflow" 'Check image manifest' > "$tmp/manifest"
extract_step "$workflow" 'Trivy scan' > "$tmp/trivy-scan"
extract_step "$workflow" 'Sign the verified image' > "$tmp/sign"
for script in reference manifest trivy-scan sign; do
  [[ -s "$tmp/$script" ]] || fail "missing $script step"
done

IMAGE="ghcr.io/example/service@sha256:$(printf 'a%.0s' {1..64})"
export GITHUB_OUTPUT="$tmp/output" IMAGE
bash -e "$tmp/reference"
grep -qxF "image=$IMAGE" "$GITHUB_OUTPUT" || fail 'validation must emit the exact immutable digest'
for invalid in ghcr.io/example/service:latest "docker.io/example/service@${IMAGE##*@}" "$IMAGE"$'\n' "ghcr.io/example@$IMAGE"; do
  if IMAGE="$invalid" bash -e "$tmp/reference"; then fail 'invalid image reference accepted'; fi
done

mkdir "$tmp/bin"
export PATH="$tmp/bin:$PATH" SPY="$tmp/spy" MANIFEST="$tmp/image.json"
cat > "$tmp/bin/docker" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == "buildx imagetools inspect --raw $IMAGE" ]] || exit 99
cat "$MANIFEST"
STUB
cat > "$tmp/bin/trivy" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SPY"
exit "${MOCK_STATUS:-0}"
STUB
cp "$tmp/bin/trivy" "$tmp/bin/cosign"
chmod +x "$tmp/bin/"*
printf '{"mediaType":"application/vnd.oci.image.index.v1+json"}\n' > "$MANIFEST"
if bash -e "$tmp/manifest"; then fail 'an OCI index must not be signed after a single-manifest scan'; fi
printf '{"mediaType":"application/vnd.oci.image.manifest.v1+json","config":{"mediaType":"application/vnd.oci.image.config.v1+json"}}\n' > "$MANIFEST"
bash -e "$tmp/manifest"
SCAN_SEVERITY=high bash -e "$tmp/trivy-scan"
grep -qxF "image --image-src remote --scanners vuln --ignore-unfixed --exit-code 1 --severity HIGH,CRITICAL $IMAGE" "$SPY"
if SCAN_SEVERITY=high MOCK_STATUS=1 bash -e "$tmp/trivy-scan"; then fail 'a Trivy failure must block signing'; fi
if SCAN_SEVERITY=invalid bash -e "$tmp/trivy-scan"; then fail 'an invalid severity must fail'; fi
: > "$GITHUB_OUTPUT"
if MOCK_STATUS=1 bash -e "$tmp/sign"; then fail 'a failed signature must fail the step'; fi
[[ ! -s "$GITHUB_OUTPUT" ]] || fail 'a failed signature cannot emit an image'
bash -e "$tmp/sign"
grep -qxF "sign --yes $IMAGE" "$SPY"
grep -qxF "image=$IMAGE" "$GITHUB_OUTPUT"
# shellcheck disable=SC2016 # Dosłowne szablony GitHuba.
grep -qF 'image: ${{ steps.reference.outputs.image }}' <<< "$(job scan)" || fail 'Grype must scan the validated digest'
grep -qx '    needs: scan' <<< "$(job sign)" || fail 'signing must depend on scan success'
if grep -Eq 'id-token: write' <<< "$(job scan)"; then fail 'scanning must not receive signing identity'; fi
if grep -Eq 'actions/checkout@' <<< "$(job sign)"; then fail 'signing must not check out caller code'; fi
echo 'OK: image scanning and signing carry the same validated digest'
