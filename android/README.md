# Android

This directory is for shared Android Gradle build configuration and tooling. Application modules and signing are owned
by the consumer repositories.

Keep Android Gradle settings and the wrapper under `android/`, separate from the JVM platform builds under `gradle/`.
The local ignore rules cover machine-specific SDK paths, signing files and native build output.

See the [Platform repository overview](../README.md#mobile-directories).
