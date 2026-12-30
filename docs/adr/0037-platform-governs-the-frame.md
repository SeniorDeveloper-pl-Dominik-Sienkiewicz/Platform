# ADR-0037: Platform governs the frame, and consumers own the rest

## Status

Accepted — 2026-11-19. Partly supersedes [ADR-0001](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0001-platform-single-source-and-latest-version-rule.md).
Ownership criteria revised on 2026-12-01.

## Context

[ADR-0001](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0001-platform-single-source-and-latest-version-rule.md) says that a new library means a catalog entry and a
release first, and only then a bump downstream. `platformDependencyCheck` ([PLAT-DEP-001](../gates.md#retired-codes))
and `platform-versions-check` (PLAT-FE-001) enforced it: an explicit version of a library outside the canon failed
the build. So a small change in an application, such as one more library used by that application alone, needed a
Platform release and a bump before the application could build.

Central ownership adds a release and upgrade cycle. The original revision promoted a library when a second
repository used it. Shared use shows where to look for an alignment problem. The cost of a new Platform pin
takes a separate justification.

## Decision

- Platform sets the versions of the frame and forbids overriding them. The frame is Java, Gradle, the Spring BOMs,
  the libraries in `libs` and the frontend canon. The gates that hold it stay: PLAT-DEP-002 (a version that differs
  from the canon), PLAT-DEP-003 (an explicit version of a library a BOM manages), PLAT-DEP-004 (a `version(...)`
  override of a canon module in `settings.gradle.kts`) and PLAT-FE-002 (a frontend version that differs from the
  canon).
- A library outside the frame belongs to the application. In Gradle it is registered in a second catalog,
  `appLibs`, read from `backend/gradle/app.versions.toml`. On the frontend the application pins an exact version in
  `package.json` and owns its overrides. Gradle dependencies managed by a Spring or Platform BOM are declared
  without a version.
- When a second repository uses a library, review whether a shared version is needed. Add a consumer pin only
  when a concrete compatibility issue, security floor or recurring maintenance cost calls for coordinated
  versions and an upstream BOM, package peer dependency or the shared Renovate preset leaves that need unmet.
- A security or compatibility floor needed by the shared stack can have fewer than two direct users. Add it
  through the appropriate Platform constraint with the removal condition required by
  [ADR-0008](0008-overrides-are-a-last-resort.md). Platform's own build and package dependencies still follow the
  repository's version rules.
- Record the affected consumers or classpaths, evidence for aligning versions, existing mechanisms considered,
  and who will review the decision when the reason expires. A new consumer pin takes effect through a Platform
  release and the consumer's upgrade.

## Consequences

- PLAT-DEP-001 and PLAT-FE-001 are retired and never return ([ADR-0027](0027-gate-codes-are-a-contract.md)). A library or package
  without an entry in the canon no longer fails a build.
- An `appLibs` entry that collides with a canon module still fails PLAT-DEP-002, so a consumer cannot use the second
  catalog to move a framed version.
- PLAT-DEP-003 sees BOM management only in modules that apply `io.spring.dependency-management`, i.e.
  `seniordev.spring-modulith-conventions`. Elsewhere a BOM-managed library with an explicit version passes; in a Spring
  application the Boot BOM still aligns the version at runtime.
- PLAT-DEP-006 warns about a BOM imported with `platform(...)` or `enforcedPlatform(...)` that is not in the canon,
  because it can override the frame ([ADR-0019](0019-new-failure-modes-warn-first.md)). `mavenBom(...)` in the
  dependency-management DSL stays unseen.
- Accepted risk: dynamic versions, ranges and SNAPSHOTs of application-owned Gradle libraries are not pinned. They
  stay unpinned until Renovate pins application-owned versions.
- Overrides of a frontend package outside the canon are owned by the consumer. `platform-bump` keeps them, so the
  migration `every-drop-stale-overrides` is removed, and `canon-diff` reports the removal of a frontend canon entry
  as "the consumer owns its version from now on", not as a consumer action. A Gradle catalog removal keeps its
  action, because the alias disappears from `libs`.
- ADR-0001 continues to govern releases and upgrades for the frame. Application-owned versions may differ even
  when several repositories use the same library.
- A versionless catalog alias can be useful for callers that share the same declaration. Removing one changes
  the Gradle API for users of `libs`, even when the BOM keeps resolving the same version.

## Revisit when

Review ownership when an upstream constraint covers the recorded reason, a shared combination changes, or
independent version updates cause a concrete compatibility, security or recurring maintenance problem.

## Update — optional integration profiles (2026-12-04)

Applications that do not use Spring AI can select the core JVM BOM, which keeps the shared Spring Boot,
Spring Modulith and JUnit imports, compatibility overrides and security floors. Set `platform.bom.springAi=false`
with `seniordev.spring-modulith-conventions`, or import `libs.platform.core.bom` directly in a Gradle build that
uses native platform dependencies. Existing convention consumers keep the Spring AI profile by default.
New Spring starters select the core profile. Test fixtures and the observability starter use the core BOM
when they are explicitly added. An application that needs the Spring AI BOM alongside a direct core import
can declare `platform(libs.spring.ai.bom)`.

The frontend test preset is an explicit package dependency. Its Vite, Vitest, React plugin, jsdom and
Testing Library peer ranges describe the combinations it supports, and Platform tests the version canon
against those ranges. The coverage provider is an optional Vitest peer with an exact engine version, so
Platform keeps its pin aligned with Vitest for applications that enable coverage. Platform's shared OpenAPI
generator and Tailwind preset are also explicit package dependencies. Application test and styling
dependencies outside the canon remain application-owned.

## Clarification — test dependencies (2026-12-30)

The dependency ownership change in `c99793d` supersedes the coverage provider sentence above.
Applications that enable V8 coverage select the exact provider compatible with the Vitest release
and commit the resulting npm lockfile. The provider's peer dependency checks that combination.
The version of jqwik used to test Platform itself does not impose a pin on applications.
