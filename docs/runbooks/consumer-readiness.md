# Consumer readiness evidence checklist

Run the local inventory described in the [README](../../README.md#consumers). The report records each checkout's
committed revision and static signals. Use it to identify work and keep evidence in ignored `docs/concepts/`.
The report deliberately cannot change shared defaults or attest to execution. Under
[ADR-0018](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0018-private-consumer-data-stays-local.md), neither the inventory nor the consumer-specific
verification results belong in public CI or a public pull request.

| Decision | Required evidence at the intended Platform release and consumer revision |
|---|---|
| [ADR-0032](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0032-nullness-checking-is-opt-in.md) | Every JVM consumer applies `seniordev.nullness-conventions`, intentionally marks its packages with JSpecify, and compiles on the canon toolchain. Record per-consumer plugin adoption, scope and actual compilation result before making it a default. |
| [ADR-0005](../adr/0005-spotbugs-report-only.md) | The Platform TestKit consumer test exercises both `spotbugsMain` and `spotbugsTest` on current canon bytecode without unsupported-class-file failures. Each JVM consumer's `spotbugsMain` completes with `ignoreFailures = false`; findings must be fixed or excluded in the shared filter with a reason. A weekly report or green report-only task is insufficient. |
| Version alignment | Exact JVM/npm release pins agree with reusable workflow tags (except the independent `verify-image.yml@deploy-vX.Y.Z` channel). Run consumer `platform-doctor --offline` and the Gradle-side platform dependency check where applicable. Record actual resolution, runtime and test classpaths, and toolchain compatibility. |
| Architecture and quality | Look at shared or consumer-selected `PlatformArchRules` and `HexagonalRules`, test import scope, configured layers and coverage of relevant modules. Run the architecture test classes and record actual results, including skipped or empty scopes. Check the backend quality conventions, the caller's tasks and the weekly SpotBugs caller. |
| [ADR-0021](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0021-public-showcase-and-incubating-artifacts.md) | First consumer adoption of the rate-limit starter through the established [promotion procedure](promote-incubating-artifact.md). A synthetic pilot is evidence for readiness; the consumer must also build on the released artifact to finish promotion. |

## Adopt the next quality release

1. Wait for a [completed release](cut-release.md) whose exact tag carries the required
   features. Check the tagged files for `scripts/spotbugs_delta.py`, the pilot inputs
   in `.github/workflows/spotbugs.yml` and the inbound factory in `HexagonalRules`.
   Confirm that the artifacts and release assets are available. Keep the current pin and
   the existing architecture checks until then.
2. In a clean consumer feature worktree, set `PLATFORM_VERSION` to the reviewed release
   number without the leading `v`. Keep the old exact version for [rollback](rollback.md).
   Follow [the consumer bump procedure](bump-consumer.md) with an explicit target throughout.
   Preview first, review consumer actions and only then apply the same version.

   ```bash
   ./scripts/platform-bump.sh --dry-run --report "${PLATFORM_VERSION:?expected a reviewed X.Y.Z release}"
   ```

   ```bash
   ./scripts/platform-bump.sh "${PLATFORM_VERSION:?expected a reviewed X.Y.Z release}"
   ```

3. Review the pin, catalog, lockfiles, verification metadata, generated agent guidance and
   reusable workflow tags. Preserve the independent deployment channel. Replace a local
   inbound rule only when the [shared rule](#optional-inbound-isolation) covers the same
   packages, production imports and dependencies. Keep both directions of isolation and
   verify that a direct cross-adapter reference fails.
4. Commit the reviewed changes on the consumer branch. From Platform run
   `python3 scripts/consumer-readiness.py "$CONSUMER_WORKTREE"` and check its reported
   exact pin against the target. Use `--require-version` only for a complete inventory
   of all registered consumers, including workflow-only repositories.
   [Repeat the JVM measurement](#run-a-jvm-measurement), selecting all applicable
   architecture tests. Run the consumer gates. Review scope, class counts, filters, scanner
   and toolchain against the private evidence before reusing a comparison. Stop on pin
   drift, compilation errors, failed tests or incomplete scans. Record strict findings
   separately from the delta. Review any new baseline independently.
5. The version bump leaves the [private PR pilot](../reusable-workflows.md#private-pull-request-pilot)
   disabled. Enable it as a separate consumer change only after approval of the reduced
   snapshot digest, trusted base and intended PR scope. Approval of local comparisons
   alone does not authorize committing the snapshot.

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

## Capture a fresh strict SpotBugs comparison

Use a trusted, clean linked consumer checkout and an independently pinned baseline from the same
project and scanner version. Run locally outside CI, with the Gradle distribution and dependencies
already cached. Use a new destination under a private, ignored directory. Review the dry run for
unexpected tasks before running the scan.

```bash
python3 scripts/spotbugs_scan.py "$CONSUMER_WORKTREE" "$BASE" "$BASE_SHA256" "$NEW_DIRECTORY" --dry-run
python3 scripts/spotbugs_scan.py "$CONSUMER_WORKTREE" "$BASE" "$BASE_SHA256" "$NEW_DIRECTORY"
```

The scan forces offline recompilation and strict main analysis using one worker, without running
the architecture suite. The init script assigns a unique XML path under the consumer build directory.
An old default report cannot satisfy this run. The tool checks the checkout and revision before and
after execution, validates complete XML against the pinned project and scanner, and saves the measured
bytes as `main.xml` with `receipt.json`. Check the recorded revision and SHA-256 before reusing a
saved copy. The receipt is local bookkeeping and assumes a trusted build and filesystem. It does
not attest to third-party reports. Never publish raw XML or these local directories.

Exit 0 means no findings. Exit 1 retains strict failure for existing findings too. Both require
a receipt for a completed scan. Exit 2 rejects invalid evidence or a failed measurement. A dry run
only returns the Gradle graph status. The existing report-only consumer settings stay unchanged.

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

## Compare reviewed SpotBugs reports

Keep an operator-reviewed, immutable XML report per project and source set outside the public tree.
Record the commit, scanner version, toolchain, filters and source scope with it. Generate fresh candidate
reports with the same settings. In particular, do not reuse a stale XML left over from a failed build.
The strict consumer probe above writes the XML even when findings fail the Gradle task. Check task
completion and every diagnostic separately. The comparison never overrides a failed build.

From the Platform checkout pass one or more pairs of local reports. Each output row uses its input
position, never a project name, file path, class or message.

```bash
python3 scripts/spotbugs_delta.py "$FIRST_BASE" "$FIRST_CURRENT" "$SECOND_BASE" "$SECOND_CURRENT"
```

Exit 0 means no new findings or raised priorities, 1 flags a regression, and 2 means invalid evidence.
The tool rejects incomplete reports, analysis errors, skipped oversized classes, missing classes, duplicate projects, same-file
pairs, version changes and project mismatches. It reads UTF-8 SpotBugs XML up to 64 MiB per file.
Review changes in class counts separately. The XML cannot establish identical analysis scope or
the provenance of a baseline. Never promote a new baseline automatically.

Each type and instance hash is compared as a multiset. The highest-priority candidates consume
eligible baseline occurrences first. A disappearing issue cannot offset an unrelated new issue.
The report lists class and finding counts, current priorities and the regression count per pair.
Inspect the local XML for individual findings. This opt-in check leaves ADR-0005 intact.

## Classify retained findings locally

Use the optional review mode with one pair of full XML reports. It prints aggregate counts only.
Keep the review JSON with private evidence outside version control. The baseline digest binds
the file to an exact XML, but does not confer approval or prove that a finding is safe.

```bash
python3 scripts/spotbugs_delta.py --review "$REVIEW" "$BASE" "$CURRENT"
```

The UTF-8 review file (at most 1 MiB) has exactly two fields. Supply the lowercase SHA-256
of the reviewed baseline and a list of triples. The following illustrates the shape with synthetic
identifiers. Replace the digest and entries with evidence from the same baseline.

```json
{
  "sha256": "0000000000000000000000000000000000000000000000000000000000000000",
  "entries": [
    ["EQ_DOESNT_OVERRIDE_EQUALS", "a", "generated"],
    ["EI_EXPOSE_REP", "b", "snapshot"],
    ["EI_EXPOSE_REP2", "c", "dependency"]
  ]
}
```

Use the detector and instanceHash of a unique baseline occurrence with a primary class.
Classify only after examining the code. Use `generated` for verified jOOQ classes under
`.jooq.generated.`, `snapshot` for protected copies (either EI rule), and `dependency` for
intentionally shared collaborators (EI_EXPOSE_REP2). Omit uncertain entries. Recheck the
evidence when source, generator, or dependency versions change. Redacted snapshots lack
the class information needed for a review.

Each entry covers at most one surviving occurrence of the same rule, hash and primary class
with no increase in priority. Missing or conflicting candidate class evidence leaves the finding
unclassified. A removed finding contributes only to the removal count. The three categories,
unclassified findings and regressions sum to the full current count. The same regression
calculation and exit codes apply as above. Duplicate or incompatible review entries fail with
exit 2. This report never suppresses a finding or changes the consumer's strict check.

## Local trend

Place four baseline and candidate XML pairs in a private local directory. Review each
baseline and its SHA-256 digest independently. Keep a JSON array beside the reports
with exactly four objects in the desired output order. Each object has this shape
(synthetic example).

```json
{"base":"one-base.xml","candidate":"one-candidate.xml","sha256":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
```

Use plain filenames starting with letters, digits, underscores or hyphens and
ending in `.xml`. Directories and symlinks are rejected. Keep the manifest
under 64 KiB. Run the following command after regenerating the candidates.

```bash
python3 scripts/spotbugs_delta.py --trend "$PRIVATE_DIRECTORY/pairs.json"
```

The TSV includes class counts, finding counts, current priorities and occurrences
added, removed or raised. Added and removed count changes in multiplicity per
fingerprint. Raised counts unmatched higher priorities after accounting for new
occurrences. A modified baseline or invalid pair fails the entire report without
printing partial results. The same exit codes as the pair comparison apply.
The digest protects a reviewed snapshot from accidental changes. The operator
must protect the manifest, check project identities and confirm comparable scope.

## Offline quality dashboard

Use the same four reviewed pairs and add a local JSON array of exactly four measurement
objects in `metrics.json` (up to 64 KiB). Each object describes one candidate revision.
The following synthetic example shows one entry.

```json
{"project":"Example (spotbugsMain)","revision":"abcdef0123456789abcdef0123456789abcdef01","platform":"2.11.0","nullaway":true,"marked":8,"packages":10,"architecture":"pass","tests":12}
```

- Match `project` to the exact XML project name (up to 256 characters). Array order is irrelevant.
  Use the full 40- or 64-character lowercase Git revision and the exact X.Y.Z Platform pin.
  The SpotBugs version comes from the XML (up to 64 characters).
- Record the actual NullAway plugin adoption as a boolean. Count each production package with
  handwritten Java types once, excluding generated sources and descriptor-only packages.
  Count packages with their own JSpecify `@NullMarked` descriptor in `marked` (0 through `packages`,
  with at least one package). A separate compilation probe alone does not count as adoption.
- Use `pass` or `fail` with the number of executed architecture test cases (at least one).
  Use `unverified` and 0 when no result was established. Each count is capped at one billion.
  Keep test selection, skipped cases and the compiler outcome with the private evidence.

Run from Platform in a private environment, redirecting stdout to a fresh local file.

```bash
umask 077
python3 scripts/quality_dashboard.py "$PRIVATE_DIRECTORY/pairs.json" "$PRIVATE_DIRECTORY/metrics.json" > "$PRIVATE_DIRECTORY/dashboard.html"
```

Open the file locally. It contains project names and revision prefixes. Keep it together with
the private inputs outside version control and public CI. The report loads no external assets.
Exit 0 or 1 has the same SpotBugs-only meaning as `--trend`, even if architecture failed.
Exit 2 leaves no HTML on stdout. The tool validates the match by project and checks baseline
digests. The operator must verify the candidate XML, test results and source revision belong
together. A successful comparison alone does not establish a clean strict scan.

The **Inherited equals** row groups candidate `EQ_DOESNT_OVERRIDE_EQUALS` warnings by
the primary class in the XML. The jOOQ group matches the complete package segments
`jooq.generated`. Check the generated sources before attributing a warning to the generator.
Warnings with no unique primary class, including those from stripped snapshots, appear
as unknown. The groups include duplicate occurrences. They expose no class names and
leave totals, regression checks, snapshot format and exit codes unchanged.

## Optional inbound isolation

In applications where inbound adapters must use ports rather than call persistence directly, opt in
to the extra test after adopting a release that provides it.

```java
@ArchTest
static final ArchRule INBOUND_ISOLATION =
    HexagonalRules.inboundAdaptersDoNotDependOnOutboundAdapters("..adapter.in..", "..adapter.out..");
```

Use a class import that includes the inbound adapters. An empty inbound scope fails under the
default ArchUnit settings. The existing factory and abstract test retain their previous rules.
