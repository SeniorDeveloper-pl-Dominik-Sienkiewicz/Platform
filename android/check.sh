#!/usr/bin/env bash
# Run from a consumer's Android Gradle build directory.
set -euo pipefail

usage() {
  printf '%s\n' 'Usage: check.sh [lint-task] [build-task]' >&2
  exit 2
}

[[ $# -le 2 ]] || usage
lint_task=${1-:app:lintDebug}
build_task=${2-:app:assembleDebug}
task_pattern='^:?[[:alnum:]_][[:alnum:]_.:-]*$'
[[ $lint_task =~ $task_pattern && $build_task =~ $task_pattern ]] || usage

if [[ ! -x ./gradlew ]]; then
  echo 'Android checks: ./gradlew must be an executable Gradle wrapper in the working directory' >&2
  exit 1
fi

policy=$(cd "$(dirname "$0")" && pwd)
exec ./gradlew --no-daemon --stacktrace --init-script "$policy/lint.init.gradle" "$lint_task" "$build_task"
