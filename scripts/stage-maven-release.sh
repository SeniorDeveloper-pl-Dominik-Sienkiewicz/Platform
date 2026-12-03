#!/usr/bin/env bash
# Buduje repozytorium Maven wydania bez tokena z prawem packages:write.
set -euo pipefail
version=${1:?Usage: stage-maven-release.sh <version> <repository>}
repository=${2:?Usage: stage-maven-release.sh <version> <repository>}
root=$(cd "$(dirname "$0")/.." && pwd)
gradlew=${RELEASE_ASSETS_GRADLEW:-./gradlew}
release_date=$(git -C "$root" log -1 --format=%cs)
mkdir -p "$repository"
repository=$(cd "$repository" && pwd)

while read -r module; do
  echo "== stage gradle/$module ($version) =="
  (cd "$root/gradle/$module" && "$gradlew" --no-daemon -PplatformVersion="$version" \
    -PplatformReleaseDate="$release_date" -PplatformBundleRepository="$repository" \
    publishAllPublicationsToBundleRepository) < /dev/null
done < <(awk '!/^#/ && NF { print $1 }' "$root/gradle/maven-modules.txt")
