#!/usr/bin/env bash
# Raporty JUnit i pliki POM akceptują zwykły XML, a dokumenty z DTD są odrzucane.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0
fail() { printf 'FAIL: %s\n' "$*" >&2; failures=$((failures + 1)); }

mkdir "$tmp/reports"
printf '<testsuite name="example.OrdinaryTest" time="1" tests="1" failures="0"/>\n' > "$tmp/reports/TEST-plain.xml"
printf '<!DOCTYPE testsuite><testsuite name="example.DtdTest" time="1" tests="1" failures="0"/>\n' > "$tmp/reports/TEST-dtd.xml"
python3 -c 'from pathlib import Path; import sys; source, target = map(Path, sys.argv[1:]); target.write_text(source.read_text(), encoding="utf-16")' \
  "$tmp/reports/TEST-dtd.xml" "$tmp/reports/TEST-utf16.xml"
timings=$(python3 "$root/scripts/ci-gradle-timings.py" "$tmp/reports")
grep -qF 'example.OrdinaryTest' <<< "$timings" || fail 'ordinary JUnit XML must still be summarized'
for report in TEST-dtd.xml TEST-utf16.xml; do
  grep -qF "Could not read the Gradle report \`$report\`." <<< "$timings" || fail "JUnit report with a DTD must be rejected ($report)"
done
if grep -qF 'example.DtdTest' <<< "$timings"; then fail 'the report must omit DTD-bearing results'; fi

boot='<dependency><groupId>org.springframework.boot</groupId><artifactId>spring-boot-dependencies</artifactId><version>4.0.0</version><type>pom</type><scope>import</scope></dependency>'
ai='<dependency><groupId>org.springframework.ai</groupId><artifactId>spring-ai-bom</artifactId><version>2.0.0</version><type>pom</type><scope>import</scope></dependency>'
pom() {
  printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><groupId>pl.seniordeveloper</groupId><artifactId>%s</artifactId><version>9.9.9</version><dependencyManagement><dependencies>%s</dependencies></dependencyManagement></project>\n' "$1" "$2"
}
pom platform-bom "$boot$ai" > "$tmp/legacy.pom"
pom platform-core-bom "$boot" > "$tmp/core.pom"
verifier="$root/gradle/bom/verify-bom-profiles.py"
python3 "$verifier" "$tmp/legacy.pom" "$tmp/core.pom" || fail 'ordinary namespaced POMs must still validate'
{ printf '<!DOCTYPE project>\n'; cat "$tmp/core.pom"; } > "$tmp/dtd.pom"
if python3 "$verifier" "$tmp/legacy.pom" "$tmp/dtd.pom" > "$tmp/bom.log" 2>&1 ||
   ! grep -qF 'XML document type declarations are not allowed' "$tmp/bom.log"; then
  fail 'BOM validation must reject a POM with a DTD'
fi

coordinate="$tmp/stage/pl/seniordeveloper/platform-core-bom/9.9.9"
mkdir -p "$coordinate"
cp "$tmp/dtd.pom" "$coordinate/platform-core-bom-9.9.9.pom"
if python3 "$root/scripts/publish-maven-release.py" 9.9.9 "$tmp/stage" --check > "$tmp/maven.log" 2>&1 ||
   ! grep -qF 'XML document type declarations are not allowed' "$tmp/maven.log"; then
  fail 'Maven staging must reject a POM with a DTD before publishing'
fi

[[ "$failures" == 0 ]] || exit 1
echo 'OK: Platform XML readers accept ordinary reports and POMs and reject document type declarations'
