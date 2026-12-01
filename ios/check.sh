#!/usr/bin/env bash
# Run from a consumer's iOS directory.
set -euo pipefail

usage() {
  printf '%s\n' 'Usage: check.sh lint | build <project.xcodeproj> <scheme> [destination] | test <project.xcodeproj> <scheme> <destination>' >&2
  exit 2
}

policy=$(cd "$(dirname "$0")" && pwd)
mode=${1:-}

case "$mode" in
  lint)
    [[ $# == 1 ]] || usage
    git ls-files -z --cached --others --exclude-standard -- '*.swift' | {
      sources=()
      while IFS= read -r -d '' source; do
        if [[ -f $source ]]; then sources+=("$source"); fi
      done
      if [[ -z ${sources[0]:-} ]]; then
        echo 'iOS lint: no Swift sources found in the working directory' >&2
        exit 1
      fi
      swiftlint lint --strict --quiet --no-cache --config "$policy/.swiftlint.yml" -- "${sources[@]}"
      swift format lint --strict --configuration "$policy/.swift-format" -- "${sources[@]}"
    }
    ;;
  build|test)
    [[ $# -ge 3 && $# -le 4 && -n $2 && -n $3 ]] || usage
    destination=${4:-generic/platform=iOS Simulator}
    if [[ $mode == test && $destination == generic/* ]]; then
      echo 'iOS test requires the destination of an installed simulator' >&2
      exit 2
    fi
    args=("$mode" -project "$2" -scheme "$3" -destination "$destination"
          -derivedDataPath "${IOS_DERIVED_DATA:-DerivedData}")
    if [[ ${IOS_SKIP_PACKAGE_PLUGIN_VALIDATION:-false} == true ]]; then
      args+=(-skipPackagePluginValidation)
    fi
    PLATFORM_IOS_DIR="$policy" xcodegen generate --quiet
    xcodebuild "${args[@]}" -quiet CODE_SIGNING_ALLOWED=NO
    ;;
  *) usage ;;
esac
