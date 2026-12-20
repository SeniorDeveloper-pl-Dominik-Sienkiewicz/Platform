#!/usr/bin/env bash
# Lokalne pomiary w zaufanym, czystym worktree. Bez wdrażania pluginu w aplikacji.
set -euo pipefail
umask 077
if [[ $# -lt 2 || -n ${CI:-} ]]; then
  echo "Local use only: consumer-jvm.sh <consumer worktree> <architecture test class> [...]" >&2
  exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd -P)
checkout=$(cd "$1" && pwd -P)
shift
filters=()
for class in "$@"; do
  [[ $class =~ ^[[:alpha:]_][[:alnum:]_]*(\.[[:alpha:]_][[:alnum:]_]*)*$ ]] || exit 2
  filters+=(--tests "$class")
done

cd "$checkout"
revision=$(git rev-parse HEAD)
[[ -f .git && -f scripts/agent-gradle.sh && -z $(git status --porcelain) ]] || {
  echo "Use a clean linked checkout with scripts/agent-gradle.sh." >&2
  exit 2
}
canon=$(python3 -c 'import sys,tomllib; print(tomllib.load(open(sys.argv[1],"rb"))["versions"]["java"])' "$root/gradle/catalog/libs.versions.toml")
options=(--no-configuration-cache --no-build-cache --console=plain --init-script "$root/scripts/consumer-jvm.init.gradle")
if [[ ${READINESS_OFFLINE:-} == 1 ]]; then options+=(--offline); fi
export AI_AGENT=1
run_probe() {
  bash scripts/agent-gradle.sh "${options[@]}" "$@" 2>&1 | awk '
    /^READINESS / || /^> Task :[a-zA-Z0-9_-]+ FAILED$/ || /^BUILD (SUCCESSFUL|FAILED)/ { print }
    /Unsupported class file major version/ { print "READINESS unsupported bytecode" }
  '
}

echo "revision=$revision canon=$canon"
status=0
result=$(run_probe --continue platformDependencyCheck readinessClasspaths compileJava --rerun \
  test --rerun "${filters[@]}" spotbugsMain --rerun) || status=1
printf '%s\n' "$result"
for required in "compiler=$canon" "compiled" "ignoreFailures=false" "analysed" \
    "passed=[1-9][0-9]* failed=0 skipped=0" "testRuntimeClasspath=[1-9]" "runtimeClasspath=[1-9]"; do
  grep -Eq "^READINESS $required" <<<"$result" || status=1
done
if grep -q '^READINESS unsupported bytecode' <<<"$result"; then status=1; fi

if grep -q ' nullness=absent$' <<<"$result"; then
  echo "Nullness is absent. Checking compiler compatibility in a separate invocation."
  probe=$(run_probe -PreadinessNullnessProbe compileJava --rerun) || status=1
  printf '%s\n' "$probe"
  grep -q "^READINESS compiler=$canon nullness=probe$" <<<"$probe" || status=1
  grep -q '^READINESS compiled$' <<<"$probe" || status=1
fi
[[ $revision == "$(git rev-parse HEAD)" && -z $(git status --porcelain) ]] || status=1
exit "$status"
