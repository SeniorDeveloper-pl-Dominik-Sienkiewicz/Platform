#!/usr/bin/env bash
# release-assets.sh <version> <out-dir> [staged-maven-zip] — pliki GitHub Release do użycia bez poświadczeń (N-SHOW-9): GitHub Packages
# odrzuca anonimowe odczyty, więc bez PAT-a nie da się zbudować nawet startera. Do <out-dir> trafia:
#   platform-maven-repo-<version>.zip — repozytorium Maven modułów z gradle/maven-modules.txt (publikacja do katalogu,
#                                       -PplatformBundleRepository), użycie: -PplatformRepository=file://…;
#   tarballe npm każdej publicznej paczki — `npm pack` z rejestru, czyli bajty, które atestował job npm;
#   SHA256SUMS wszystkich plików.
# Release przekazuje gotowy zip; bez niego powstaje repozytorium modułów z gradle/maven-modules.txt.
# Test: templates/tests/release-assets.test.sh.
set -euo pipefail
version=${1:?Usage: release-assets.sh <version> <out-dir>}
out=${2:?Usage: release-assets.sh <version> <out-dir>}
root=$(cd "$(dirname "$0")/.." && pwd)
staged_bundle=${3:-}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out"
out=$(cd "$out" && pwd)

if [[ -n "$staged_bundle" ]]; then
  cp "$staged_bundle" "$out/platform-maven-repo-$version.zip"
else
  bundle="$work/platform-maven-repo"
  bash "$root/scripts/stage-maven-release.sh" "$version" "$bundle"
  [[ -d "$bundle/pl/seniordeveloper" ]] || { echo "The bundle has no pl/seniordeveloper artifacts." >&2; exit 1; }
  (cd "$work" && zip -qr "$out/platform-maven-repo-$version.zip" platform-maven-repo)
fi

for manifest in "$root"/frontend/packages/*/package.json; do
  [[ "$(node -p 'require(process.argv[1]).private === true' "$manifest")" == true ]] && continue
  name=$(node -p 'require(process.argv[1]).name' "$manifest")
  (cd "$work" && npm pack "$name@$version" --pack-destination "$out" >/dev/null)
done

(cd "$out" && find . -maxdepth 1 -type f ! -name SHA256SUMS -print | sed 's#^\./##' | LC_ALL=C sort \
  | while IFS= read -r file; do sha256sum "$file" 2>/dev/null || shasum -a 256 "$file"; done) > "$work/SHA256SUMS"
mv "$work/SHA256SUMS" "$out/SHA256SUMS"
echo "Release assets for $version in $out:"
cat "$out/SHA256SUMS"
