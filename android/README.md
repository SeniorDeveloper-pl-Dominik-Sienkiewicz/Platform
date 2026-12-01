# Android

The shared checks invoke the consumer's Android Gradle wrapper with Platform's
[lint policy](lint.init.gradle). Android Lint treats warnings as errors, fails the build on findings
and includes dependencies in the analysis. The policy applies to Android application and library
modules through the Android Gradle Plugin's `finalizeDsl` callback.

## Run locally

Use a JDK supported by your Android Gradle Plugin and wrapper, and install the Android SDK required
by the build. Set `PLATFORM_DIR` to an absolute path to the checkout of the Platform tag you use in CI.
From the consumer's Android build directory, run the default debug checks or name the lint and
assemble tasks for your module and variant.

```bash
bash "$PLATFORM_DIR/android/check.sh"
bash "$PLATFORM_DIR/android/check.sh" :mobile:lintDemoDebug :mobile:assembleDemoDebug
```

The defaults are `:app:lintDebug` and `:app:assembleDebug`. The consumer owns the wrapper, Android
Gradle Plugin version, SDK levels, variant definitions and signing. The Android Gradle build is
independent of Platform's backend conventions under `gradle/`.

For GitHub Actions inputs and a caller example, see [android-ci.yml](../docs/reusable-workflows.md#android-ciyml).
