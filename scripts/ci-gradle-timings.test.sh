#!/usr/bin/env bash
# Podsumowanie sortuje raporty TestKit według czasu klas, także kiedy Gradle zapisał porażkę.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
script="$root/scripts/ci-gradle-timings.py"
[[ -f "$script" ]] || fail 'CI must report per-class Gradle test durations'

empty=$(python3 "$script" "$tmp")
grep -q 'No Gradle test XML reports' <<< "$empty" || fail 'missing reports must be visible'
cat > "$tmp/TEST-slow.xml" <<'XML'
<?xml version="1.0"?>
<testsuite name="example.SlowTest" time="25.125" tests="2" failures="1"><testcase name="first" /></testsuite>
XML
cat > "$tmp/TEST-fast.xml" <<'XML'
<?xml version="1.0"?>
<testsuite name="example.FastTest" time="0.125" tests="1" failures="0" />
XML
printf '<broken' > "$tmp/TEST-interrupted.xml"
report=$(python3 "$script" "$tmp")
grep -qF 'TEST-interrupted.xml' <<< "$report" || fail 'interrupted XML must be reported without masking the original failure'
actual=$(awk '/example\./ { print $2, $4, $6, $8 }' <<< "$report")
expected='`example.SlowTest` 25.125 2 1
`example.FastTest` 0.125 1 0'
[[ "$actual" == "$expected" ]] || fail "expected sorted class rows with durations and counts, got: $actual"
printf 'OK: Platform CI reports Gradle test suite durations and failures\n'
