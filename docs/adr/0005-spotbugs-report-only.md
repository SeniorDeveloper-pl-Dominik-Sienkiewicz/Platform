# ADR-0005: SpotBugs stays report-only until a measurable exit criterion is met

## Status

Accepted — 2026-10-18. Amended 2026-12-19: the report leaves `check` and runs weekly.

## Context

`seniordev.quality-conventions` runs SpotBugs with `ignoreFailures = true`. The reason was that
static analysers lagged behind new bytecode: with each toolchain move a SpotBugs release could
fail to read the class files, and a failing analyser in `check` would block every consumer at
once. The original condition ("until JDK 25 bytecode support is green") could not be measured
and went stale when the toolchain moved to JDK 27.

Since 2026-10-18 the TestKit consumer build in `build-logic` runs `spotbugsMain` and
`spotbugsTest` on the toolchain's class files (class-file 71) in both templates, and fails on
"Unsupported class file major version". SpotBugs 4.10.3 passes it.

## Decision

SpotBugs stays report-only until both criteria hold:

1. **Bytecode.** The TestKit consumer build runs SpotBugs on the toolchain's class files
   without "Unsupported class file major version". `PlatformConsumerFunctionalTest` measures
   this on every Platform build. Met on 2026-10-18 for JDK 27.
2. **Findings.** Every consumer's `spotbugsMain` passes with `ignoreFailures = false`, after its
   real findings are fixed or excluded in the shared `spotbugs-exclude.xml` with a reason.

When both hold, the default switches to failing in a MINOR release with a consumer action
entry, per [ADR-0002](0002-release-and-versioning-contract.md). A consumer may opt in earlier
with `platform { staticAnalysis { failOnBugs.set(true) } }`, the typed knob of the conventions; the older
`spotbugs { ignoreFailures.set(false) }` still works.

While it is report-only, SpotBugs is not part of `check`. The task `spotbugs` runs it on every source
set, and consumers call the reusable workflow `spotbugs.yml` weekly. A SpotBugs task that fails the
build (`failOnBugs`, or `ignoreFailures = false`) stays on `check`. The reason is cost: in one consumer's
CI the report took up to 11 of the 28 minutes of the backend job and could not stop a change.

## Consequences

- (+) The exit is measurable, and its first half is checked automatically.
- (+) A future toolchain move that breaks SpotBugs shows up in Platform's build, before any
  consumer bumps.
- (+) A pull request does not wait for a report that cannot fail it.
- (−) Until criterion 2 holds, SpotBugs findings are advisory and can accumulate, and a new one shows up
  within a week instead of on the pull request.
- (−) A consumer without a caller of `spotbugs.yml` gets no report.

## Revisit when

- Criterion 2 has been measured in every consumer.
- The toolchain moves again: criterion 1 must hold for the new class-file version before the
  release.
