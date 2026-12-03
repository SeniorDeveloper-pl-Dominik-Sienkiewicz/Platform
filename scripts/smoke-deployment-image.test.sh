#!/usr/bin/env bash
# Atrapy kompilatora i Dockera sprawdzają kontekst, wersję, zdrowie procesu i sprzątanie.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export CALLS="$tmp/calls"

fail() { printf 'FAIL: %s\n' "$*" >&2; cat "$tmp/out" >&2 2>/dev/null || true; exit 1; }
script="$root/scripts/smoke-deployment-image.sh"
[[ -f "$script" ]] || fail 'deployment CI must offer a caller-owned image smoke test'
mkdir "$tmp/bin"
cat > "$tmp/bin/cc" <<'SH'
#!/usr/bin/env bash
[[ -f server/version.c ]] || exit 2
printf 'cc %s\n' "$*" >> "$CALLS"
touch server/image-version
SH
cat > "$tmp/bin/docker" <<'SH'
#!/usr/bin/env bash
printf 'docker %s\n' "$*" >> "$CALLS"
case "$1" in
  build) [[ -f server/Dockerfile && -f server/VERSION && -f server/image-version ]] ;;
  run) printf '%s\n' "${MOCK_IMAGE_VERSION:-1.2.3}" ;;
  image) [[ "$2" == rm ]] ;;
  *) exit 2 ;;
esac
SH
chmod +x "$tmp/bin/cc" "$tmp/bin/docker"

run() { PATH="$tmp/bin:$PATH" bash "$script" > "$tmp/out" 2>&1; }
run || fail 'the image must build and run with the fixture version'
for command in 'cc -static -Os -o server/image-version server/version.c' \
  'docker build --network none --tag platform-deployment-smoke:1.2.3 --file server/Dockerfile server' \
  'docker run --network none --rm platform-deployment-smoke:1.2.3' \
  'docker image rm platform-deployment-smoke:1.2.3'; do
  grep -qxF "$command" "$CALLS" || fail "missing command $command"
done

: > "$CALLS"
if MOCK_IMAGE_VERSION=4.5.6 run; then fail 'the smoke must fail if the image prints the wrong version'; fi
grep -qF 'expected 1.2.3, got 4.5.6' "$tmp/out" || fail 'the version mismatch must be diagnosed'
grep -qxF 'docker image rm platform-deployment-smoke:1.2.3' "$CALLS" || fail 'cleanup must also run on failure'
printf 'OK: the deployment smoke builds and runs a versioned Dockerfile supplied by the caller\n'
