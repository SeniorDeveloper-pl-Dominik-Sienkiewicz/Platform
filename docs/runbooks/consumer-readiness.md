# Consumer readiness evidence checklist

Run the local inventory described in the [README](../../README.md#consumers). The report records each checkout's
committed revision and static signals. Use it to identify work and keep evidence in ignored `docs/concepts/`.
The report deliberately cannot change shared defaults or attest to execution. Under
[ADR-0018](../adr/0018-private-consumer-data-stays-local.md), neither the inventory nor the consumer-specific
verification results belong in public CI or a public pull request.

| Decision | Required evidence at the intended Platform release and consumer revision |
|---|---|
| [ADR-0032](../adr/0032-nullness-checking-is-opt-in.md) | Every JVM consumer applies `seniordev.nullness-conventions`, intentionally marks its packages with JSpecify, and compiles on the canon toolchain. Record per-consumer plugin adoption, scope and actual compilation result before making it a default. |
| [ADR-0005](../adr/0005-spotbugs-report-only.md) | The Platform TestKit consumer test exercises both `spotbugsMain` and `spotbugsTest` on current canon bytecode without unsupported-class-file failures. Each JVM consumer's `spotbugsMain` completes with `ignoreFailures = false`; findings must be fixed or excluded in the shared filter with a reason. A weekly report or green report-only task is insufficient. |
| Version alignment | Exact JVM/npm release pins agree with reusable workflow tags (except the independent `verify-image.yml@deploy-vX.Y.Z` channel). Run consumer `platform-doctor --offline` and the Gradle-side platform dependency check where applicable. Record actual resolution, runtime and test classpaths, and toolchain compatibility. |
| Architecture and quality | Look at shared or consumer-selected `PlatformArchRules` and `HexagonalRules`, test import scope, configured layers and coverage of relevant modules. Run the architecture test classes and record actual results, including skipped or empty scopes. Check the backend quality conventions, the caller's tasks and the weekly SpotBugs caller. |
| [ADR-0021](../adr/0021-public-showcase-and-incubating-artifacts.md) | First consumer adoption of the rate-limit starter through the established [promotion procedure](promote-incubating-artifact.md). A synthetic pilot is evidence for readiness; the consumer must also build on the released artifact to finish promotion. |

## Run a JVM measurement

Run this locally from Platform against a clean, trusted linked worktree of a single-project consumer.
The consumer's build and its agent wrapper execute with the permissions of your account. Use the existing
consumer version and inspect any test filters and additional Gradle task dependencies before running.

```bash
AI_AGENT_MAX_WORKERS=1 bash scripts/consumer-jvm.sh "$CONSUMER_WORKTREE" ArchitectureTest
```

List each additional architecture test class as a separate argument. The script runs the consumer's
`scripts/agent-gradle.sh` with a temporary configuration for this invocation. It resolves runtime and test
classpaths, runs `platformDependencyCheck`, recompiles main, runs the selected tests and forces
`spotbugsMain` to fail on findings. It requests XML even for a strict analysis. Set `READINESS_OFFLINE=1`
to ask Gradle to use its local dependency cache. A preinstalled wrapper distribution is still required.

The report names the revision and distinguishes the consumer's own nullness plugin from a separate
compatibility probe when it is absent. A probe cannot demonstrate adoption. Check marked package scope
against the inventory. Missing dependency verification metadata or locks can block the probe. Retain the
failure and review those inputs in the consumer before adoption.

The exit status covers execution and the observed checks. Record class-by-class counts in
`build/test-results/test/` and inspect `build/reports/spotbugs/main.xml` for findings, missing classes
and engine errors. Use the consumer's Gradle project directory, typically `backend/`. Keep findings local.
The JVM measurement alone does not settle any ADR.

## Rate-limit starter pilot

Choose a single-replica Spring MVC consumer or a clearly scoped synthetic configuration. Use the existing
[test an unreleased change](test-unreleased-change.md) procedure and keep the dependency opt-in with explicit
rules. Retain the application's own protections until their applicable behavior is shown to be covered.

Check the actual filter path and its order relative to Spring Security; principal and client-IP keys; trusted
proxy address configuration; intended endpoints and methods; capacity and refill boundaries; independent client
buckets; 429, `Retry-After` and generic problem response; and unaffected requests. Include a denied request and
an allowed request in the same fixture. Review bounded cache eviction, restart behavior, replica topology and
redaction of client identifiers in rejection logs. Do not claim a distributed or persistent quota from the
in-memory starter. Record any remaining application protections independently of starter adoption.

After a successful pilot and an accepted first consumer adoption, follow the
[promotion procedure](promote-incubating-artifact.md) for the label and released consumer build. Until those
conditions hold, keep the starter incubating and its application opt-in.
