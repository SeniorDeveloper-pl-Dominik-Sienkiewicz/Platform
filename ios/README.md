# iOS

The shared checks run SwiftLint and `swift format lint` in strict mode, using Platform's
[SwiftLint rules](.swiftlint.yml) and [format rules](.swift-format). They check Swift files tracked in Git
and new, non-ignored Swift files under the iOS working directory. XcodeGen reads the consumer's `project.yml`
and Xcode builds the shared scheme for the iOS simulator with signing disabled.

## Run locally

Use macOS with Xcode and the iOS simulator platform, plus XcodeGen 2.49.0 and SwiftLint 0.65.1 on `PATH`.
Set `PLATFORM_DIR` to an absolute path to the checkout of the Platform tag you use in CI.
From the consumer's iOS directory, run the following, substituting your project and scheme names.

```bash
bash "$PLATFORM_DIR/ios/check.sh" lint
bash "$PLATFORM_DIR/ios/check.sh" build App.xcodeproj App
bash "$PLATFORM_DIR/ios/check.sh" test App.xcodeproj App 'platform=iOS Simulator,name=iPhone 17'
```

The test command requires an installed simulator matching the destination. Set `IOS_DERIVED_DATA` to override
`DerivedData`. Set `IOS_SKIP_PACKAGE_PLUGIN_VALIDATION=true` only if you trust every Swift package plugin
the build runs. Keep the generated project, build output and local signing overrides out of Git.

## Share XcodeGen defaults

To inherit Swift 6, complete concurrency checking and intermediate Xcode groups, include the
[Platform spec](project-defaults.yml) in the consumer's `project.yml`.

```yaml
include:
  - "${PLATFORM_IOS_DIR}/project-defaults.yml"
```

`check.sh` sets `PLATFORM_IOS_DIR` for XcodeGen. For a direct `xcodegen generate` call, set it to
`$PLATFORM_DIR/ios`. XcodeGen lets the consumer's settings override included defaults.
The consumer owns deployment targets, targets, schemes, entitlements, signing and app-specific checks.

## Runner and CI cost

The reusable `ios-ci.yml` workflow defaults to `runner: xcode-27`, an organisation/custom macOS runner
provisioned with Xcode and the iOS simulator platform. Repositories without that runner override `runner`
with a GitHub-hosted label such as `macos-15`. Because GitHub-hosted macOS runners consume minutes at
roughly 10x the Linux rate on private repositories, guard the caller workflow with `paths: ['ios/**']`.

For GitHub Actions inputs and a caller example, see [ios-ci.yml](../docs/reusable-workflows.md#ios-ciyml).
