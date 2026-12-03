#!/usr/bin/env bash
# Renderowanie startera Spring domyślnie wybiera profil JVM bez Spring AI.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

bash "$root/scripts/new-consumer.sh" --name spring-core --package pl.example.core \
  --kind spring-app --out "$work/spring" >/dev/null
if ! grep -Fxq 'platform.bom.springAi=false' "$work/spring/backend/gradle.properties"; then
  echo 'The generated Spring starter must select the core BOM profile with platform.bom.springAi=false' >&2
  exit 1
fi
if grep -q '^platformSpringAi=' "$work/spring/backend/gradle.properties"; then
  echo 'The generated Spring starter must not keep the pre-2.7.0 platformSpringAi property' >&2
  exit 1
fi

bash "$root/scripts/new-consumer.sh" --name plain-library --package pl.example.library \
  --kind java-library --out "$work/library" >/dev/null
if grep -Eq '^(platform\.bom\.springAi|platformSpringAi)=' "$work/library/backend/gradle.properties"; then
  echo 'The Java library starter must have no Spring profile setting' >&2
  exit 1
fi
