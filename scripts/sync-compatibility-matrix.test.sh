#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }
workflow=.github/workflows/daily-dependencies.yml
grep -Fq 'run: python3 -I scripts/sync-compatibility-matrix.py' "$workflow" ||
  fail 'dependency preparation must synchronize the compatibility matrix'
grep -Fq 'frontend/pnpm-lock.yaml docs/compatibility.md > "$RUNNER_TEMP/generated.patch"' "$workflow" ||
  fail 'the generated patch must include the compatibility matrix'
grep -Fq -- "--include='docs/compatibility.md'" "$workflow" ||
  fail 'the attachment must accept changes to the compatibility matrix'

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture"/{docs,templates,gradle/catalog,gradle/build-logic,frontend/packages/versions,.github/workflows}
cat > "$fixture/gradle/catalog/libs.versions.toml" <<'EOF'
[versions]
java = "27"
gradle = "9.9.3"
springBoot = "4.1.3"
springModulith = "2.1.3"
springAi = "2.0.2"
EOF
printf '%s\n' 'minimumConsumerGradle=9.8.1' > "$fixture/gradle/build-logic/gradle.properties"
printf '%s\n' 'FROM builder:27 AS build' 'FROM --platform=linux/amd64 sapmachine:27-jre AS runtime' \
  > "$fixture/templates/Dockerfile.backend"
cat > "$fixture/.github/workflows/backend-ci.yml" <<'EOF'
on:
  workflow_call:
    inputs:
      java-version:
        type: string
        default: "27"
      toolchain-java-version:
        type: string
        default: "28"
EOF
manifest=$fixture/frontend/package.json
document=$fixture/docs/compatibility.md
printf '%s\n' '{"packageManager":"pnpm@12.24.0","engines":{"node":">=22.13"}}' > "$manifest"
printf '%s\n' '{"versions":{"next":"16.4.6"}}' > "$fixture/frontend/packages/versions/versions.json"
cat > "$document" <<'EOF'
# Compatibility matrix

<!-- compatibility-matrix -->
| Platform | Released | Java toolchain | Runtime image | JDK running Gradle | Gradle minimum | Gradle tested | Spring Boot | Spring Modulith | Spring AI | Node | Next.js | pnpm (Platform) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2.4.0 | 2026-12-02 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.3 | 4.1.3 | 2.1.3 | 2.0.2 | >=22.13 | 16.4.6 | 12.24.0 |
| 1.5.0 | never published | 26 | `eclipse-temurin:25-jre` ¹ | 25 | 9.6.1 | 9.6.1 | 4.0.5 | 2.0.4 | 2.0.1 | >=22.13 | 16.3.0 | 9.15.0 |

¹ History belongs to the release.
EOF
cp "$document" "$fixture/released.md"
sync_matrix() { python3 -I scripts/sync-compatibility-matrix.py "$fixture"; }

sync_matrix || fail 'the generator must read the Platform source layout'
cmp -s "$document" "$fixture/released.md" || fail 'an unchanged stack must leave the document untouched'

printf '%s\n' '{"packageManager":"pnpm@12.25.1","engines":{"node":">=22.13"}}' > "$manifest"
sync_matrix
pending='| Unreleased | Pending | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.3 | 4.1.3 | 2.1.3 | 2.0.2 | >=22.13 | 16.4.6 | 12.25.1 |'
[[ $(sed -n '6p' "$document") == "$pending" ]] || fail 'the pnpm update must insert a new pending row'
sed '6d' "$document" | cmp -s - "$fixture/released.md" || fail 'published rows and notes must retain their text'

printf '%s\n' '{"versions":{"next":"16.4.7"}}' > "$fixture/frontend/packages/versions/versions.json"
sed 's/4\.1\.3/4.1.4/' "$fixture/gradle/catalog/libs.versions.toml" > "$fixture/catalog.toml"
mv "$fixture/catalog.toml" "$fixture/gradle/catalog/libs.versions.toml"
sync_matrix
pending='| Unreleased | Pending | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.3 | 4.1.4 | 2.1.3 | 2.0.2 | >=22.13 | 16.4.7 | 12.25.1 |'
[[ $(sed -n '6p' "$document") == "$pending" ]] || fail 'catalog and canon updates must refresh the existing pending row'
sed '6d' "$document" | cmp -s - "$fixture/released.md" || fail 'regeneration must preserve the release history'
cp "$document" "$fixture/pending.md"
sync_matrix
cmp -s "$document" "$fixture/pending.md" || fail 'regeneration must be idempotent'
echo 'OK: dependency preparation synchronizes the pending compatibility row and preserves published history'
