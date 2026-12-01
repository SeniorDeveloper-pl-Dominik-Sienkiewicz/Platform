#!/usr/bin/env bash
# Given a consumer checkout, verify which commands the mobile scripts run and when they stop.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$fixture/bin" "$fixture/consumer/ios/Sources" "$fixture/consumer/ios/DerivedData" "$fixture/consumer/android"
export PATH="$fixture/bin:$PATH" TRACE="$fixture/trace"

for tool in swift swiftlint xcodegen xcodebuild; do
  cat > "$fixture/bin/$tool" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${0##*/}" "$@" >> "$TRACE"
if [[ ${0##*/} == xcodegen && -z ${PLATFORM_IOS_DIR:-} ]]; then exit 24; fi
if [[ ${FAIL_TOOL:-} == "${0##*/}" ]]; then exit 23; fi
STUB
  chmod +x "$fixture/bin/$tool"
done

[[ -f "$root/ios/check.sh" ]] || fail 'the shared iOS check command is missing'
[[ -f "$root/android/check.sh" ]] || fail 'the shared Android check command is missing'

ios() { bash "$root/ios/check.sh" "$@"; }
android() { bash "$root/android/check.sh" "$@"; }

expect_trace() {
  diff -u "$TRACE" - || fail 'unexpected tool arguments'
}

cd "$fixture/consumer"
git init -q
printf '/DerivedData/\n' > ios/.gitignore
touch 'ios/Sources/Tracked File.swift' ios/Sources/New.swift ios/DerivedData/Generated.swift
git add 'ios/Sources/Tracked File.swift'
cd ios

ios lint
expect_trace <<EXPECTED
swiftlint
lint
--strict
--quiet
--no-cache
--config
$root/ios/.swiftlint.yml
--
Sources/New.swift
Sources/Tracked File.swift
swift
format
lint
--strict
--configuration
$root/ios/.swift-format
--
Sources/New.swift
Sources/Tracked File.swift
EXPECTED

: > "$TRACE"
status=0
FAIL_TOOL=swiftlint ios lint || status=$?
[[ $status == 23 ]] || fail 'SwiftLint failure must be propagated'
! grep -qx swift "$TRACE" || fail 'format lint must not run after SwiftLint fails'

: > "$TRACE"
ios build Sample.xcodeproj Sample
expect_trace <<'EXPECTED'
xcodegen
generate
--quiet
xcodebuild
build
-project
Sample.xcodeproj
-scheme
Sample
-destination
generic/platform=iOS Simulator
-derivedDataPath
DerivedData
-quiet
CODE_SIGNING_ALLOWED=NO
EXPECTED

: > "$TRACE"
IOS_SKIP_PACKAGE_PLUGIN_VALIDATION=true ios test Sample.xcodeproj Sample 'platform=iOS Simulator,name=iPhone 17'
grep -qx test "$TRACE" || fail 'test must select the Xcode test action'
grep -qx 'platform=iOS Simulator,name=iPhone 17' "$TRACE" || fail 'destination must be passed as one argument'
grep -qx -- -skipPackagePluginValidation "$TRACE" || fail 'explicit Swift package plugin override was lost'
status=0
ios test Sample.xcodeproj Sample >/dev/null 2>&1 || status=$?
[[ $status == 2 ]] || fail 'test must require a concrete simulator destination'
status=0
ios test Sample.xcodeproj Sample 'generic/platform=iOS Simulator' >/dev/null 2>&1 || status=$?
[[ $status == 2 ]] || fail 'a generic simulator destination cannot run tests'

: > "$TRACE"
cd ../android
cat > gradlew <<'STUB'
#!/usr/bin/env bash
printf '%s\n' gradlew "$@" >> "$TRACE"
exit "${GRADLE_STATUS:-0}"
STUB
chmod +x gradlew
android
expect_trace <<EXPECTED
gradlew
--no-daemon
--stacktrace
--init-script
$root/android/lint.init.gradle
:app:lintDebug
:app:assembleDebug
EXPECTED

status=0
GRADLE_STATUS=27 android :feature:lintDemoDebug :feature:assembleDemoDebug || status=$?
[[ $status == 27 ]] || fail 'Gradle failure must be propagated'
grep -qx :feature:lintDemoDebug "$TRACE" || fail 'custom lint task was lost'
grep -qx :feature:assembleDemoDebug "$TRACE" || fail 'custom build task was lost'

: > "$TRACE"
status=0
android --help :app:assembleDebug >/dev/null 2>&1 || status=$?
[[ $status == 2 && ! -s "$TRACE" ]] || fail 'a Gradle option must be rejected as a task'

echo 'OK: mobile checks use the shared policies, pass explicit arguments and propagate tool failures'
