# Compatibility matrix

Which Java, Gradle, Spring and frontend versions each Platform release brings. A consumer that pins a
release reads the newest row at or below its pin; a maintainer who bumps a toolchain, a BOM or Gradle adds one.

<!-- compatibility-matrix -->
| Platform | Released | Java toolchain | Runtime image | JDK running Gradle | Gradle minimum | Gradle tested | Spring Boot | Spring Modulith | Spring AI | Node | Next.js | pnpm (Platform) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Unreleased | Pending | 27 | `eclipse-temurin:27-jre` | 27 | 9.8.1 | 9.9.4 | 4.2.1 | 2.2.0 | 2.1.1 | >=22.22.2 | 16.5.3 | 12.31.0 |
| 2.14.0 | 2026-12-30 | 27 | `eclipse-temurin:27-jre` | 27 | 9.8.1 | 9.9.4 | 4.2.0 | 2.2.0 | 2.1.0 | >=22.22.2 | 16.5.3 | 12.31.0 |
| 2.12.0 | 2026-12-20 | 27 | `eclipse-temurin:27-jre` | 27 | 9.8.1 | 9.9.4 | 4.2.0 | 2.2.0 | 2.1.0 | >=22.22.2 | 16.5.3 | 12.30.1 |
| Unreleased | — | 27 | `eclipse-temurin:27-jre` | 27 | 9.8.1 | 9.9.4 | 4.2.0 | 2.2.0 | 2.1.0 | >=22.22.2 | 16.5.1 | 12.29.0 |
| 2.9.0 | 2026-12-14 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.4 | 4.1.3 | 2.1.3 | 2.0.3 | >=22.22.2 | 16.5.1 | 12.29.0 |
| 2.8.0 | 2026-12-09 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.3 | 4.1.3 | 2.1.3 | 2.0.3 | >=22.13 | 16.5.0 | 12.26.0 |
| 2.7.0 | 2026-12-04 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.3 | 4.1.3 | 2.1.3 | 2.0.3 | >=22.13 | 16.4.6 | 12.25.1 |
| 2.4.0 | 2026-12-02 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.3 | 4.1.3 | 2.1.3 | 2.0.3 | >=22.13 | 16.4.6 | 12.24.0 |
| 2.1.0 | 2026-11-26 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.9.2 | 4.1.3 | 2.1.3 | 2.0.3 | >=22.13 | 16.4.6 | 11.29.0 |
| 1.11.1 | 2026-11-20 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.8.2 | 4.1.1 | 2.1.1 | 2.0.2 | >=22.13 | 16.4.6 | 11.18.0 |
| 1.10.3 | 2026-11-12 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.8.2 | 4.1.1 | 2.1.1 | 2.0.2 | >=22.13 | 16.4.2 | 11.18.0 |
| 1.8.8 | 2026-11-01 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.8.2 | 4.1.1 | 2.1.1 | 2.0.1 | >=22.13 | 16.4.2 | 11.18.0 |
| 1.8.4 | 2026-10-23 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.8.1 | 4.1.1 | 2.1.1 | 2.0.1 | >=22.13 | 16.4.2 | 11.18.0 |
| 1.8.0 | 2026-10-21 | 27 | `sapmachine:27-jre` | 27 | 9.8.1 | 9.8.1 | 4.1.1 | 2.1.1 | 2.0.1 | >=22.13 | 16.4.0 | 11.18.0 |
| 1.7.0 | never published | 27 | `sapmachine:27-jre` | 25 | 9.6.1 | 9.8.1 | 4.1.1 | 2.1.1 | 2.0.1 | >=22.13 | 16.4.0 | 11.18.0 |
| 1.6.0 | 2026-10-20 | 27 | `sapmachine:27-jre` | 25 | 9.6.1 | 9.8.1 | 4.1.1 | 2.1.1 | 2.0.1 | >=22.13 | 16.4.0 | 11.18.0 |
| 1.5.31 | 2026-10-14 | 27 | `sapmachine:27-jre` | 25 | not declared | 9.8.1 | 4.1.1 | 2.1.1 | 2.0.1 | not declared | 16.4.0 | 11.18.0 |
| 1.5.29 | 2026-09-25 | 27 | `sapmachine:27-jre` | 25 | not declared | 9.6.1 | 4.1.0 | 2.1.0 | 2.0.0 | not declared | 16.3.0 | 11.18.0 |
| 1.5.0 | never published | 26 | `eclipse-temurin:25-jre` ¹ | 25 | not declared | 9.6.1 | 4.1.0 | 2.1.0 | 2.0.0 | not declared | 16.2.7 | 9.15.0 |
| 1.4.0 | 2026-07-01 | 26 | `eclipse-temurin:25-jre` ¹ | 25 | not declared | 9.5.1 | 4.1.0 | 2.1.0 | 2.0.0 | not declared | 16.2.7 | 9.15.0 |

¹ The runtime image ran an older Java than the toolchain, so an application built from that release
stopped at startup with `UnsupportedClassVersionError`. Releases from 1.6.0 on fail `check` on such
a Dockerfile (`platformRuntimeImageCheck`).

## Columns

- **Java toolchain**: the bytecode consumers compile to, catalog entry `java`.
- **Runtime image**: the final `FROM` of [`templates/Dockerfile.backend`](../templates/Dockerfile.backend).
- **JDK running Gradle**: the JDK `backend-ci.yml` runs Gradle on; Platform's build-logic is compiled
  for it. Since 1.8.0, backend CI and Platform's JVM builds use the same JDK as the Java toolchain
  ([ADR-0034](adr/0034-one-jdk-27-for-gradle-build-logic-and-toolchain.md)).
- **Gradle minimum**: the oldest Gradle the settings plugin accepts and TestKit builds a consumer on.
  **Gradle tested**: Platform's own wrappers and the version `platform-bump` gives a consumer.
- **Spring Boot, Spring Modulith, Spring AI**: the BOM versions supported by
  `seniordev.spring-modulith-conventions`. With the core BOM profile, Spring AI version management is
  optional ([BOM profiles](versions.md#catalog-for-aliases-bom-for-constraints)).
- **Node**: the `engines.node` of the published npm packages. **Next.js**: the canon in
  `@dominiksienkiewicz/versions` in 1.x and `@seniordeveloper-pl-dominik-sienkiewicz/versions` in 2.x. **pnpm**: what Platform builds its own packages with; consumers
  use npm ([ADR-0006](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0006-pnpm-in-platform-npm-in-consumers.md)).

The reusable workflows have no column of their own: a consumer calls them at the tag of its pin, so
the workflows of a row are the ones of that release.

## Maintaining the table

The top row describes `main`. Renovate synchronizes it before committing frontend updates. For
Gradle catalog updates, the daily dependency workflow synchronizes it after resolving the catalog.
For a manual change, run `python3 -I scripts/sync-compatibility-matrix.py` from the repository root.
The script adds an `Unreleased | Pending` row or refreshes the existing pending row.
`scripts/release.sh` stamps that row with the release version and date.
`CompatibilityMatrixTest` in `gradle/build-logic` fails when the top row disagrees with the catalog,
the Dockerfile template, the Gradle minimum, the frontend canon or the workspace manifest. Older rows
are history and nothing checks them; releases between the listed ones were not backfilled.
