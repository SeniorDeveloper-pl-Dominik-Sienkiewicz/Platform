# Gate codes

Every Platform gate names its failure with a stable code, and the message links the anchor below in the
docs of the release that produced it (`/blob/v<version>/docs/gates.md#<code>`), so an agent or a reviewer
reads the rules that release enforces, not those of `main`. A code keeps its meaning forever; a retired code
is never reused.

To escalate any of them, open an issue in SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform with the code, the full message and
the Platform version from the link.

## Gradle

### PLAT-DEP-002

**Cause:** an explicit version that differs from the Platform canon.
**Example:** `implementation("org.jspecify:jspecify:0.3.0")` while the canon has another version.
**Fix:** declare it through the alias the message names, which carries the canon version.

### PLAT-DEP-003

**Cause:** an explicit version of a library the Platform BOMs manage, either a catalog entry without a version
or a Spring starter.
**Example:** `implementation("org.springframework.boot:spring-boot-starter-webmvc:4.0.0")`.
**Fix:** remove the version. To run another version on purpose, override the BOM property instead;
`platformBomOverrideCheck` reports it as a warning (Decision 18).
**Limit:** seen only in modules that apply `io.spring.dependency-management`, i.e.
`seniordev.spring-modulith-conventions`. Elsewhere a BOM-managed library with an explicit version passes; in a
Spring application the Boot BOM still aligns the version at runtime.

### PLAT-DEP-004

**Cause:** the `libs` catalog of the consumer overrides a version of the Platform canon with `version(...)`
after `from(...)` in `settings.gradle.kts`. The check compares with the canon embedded in the plugin, so the
override cannot redefine what is canonical.
**Example:** `version("jspecify", "0.3.0")` inside `create("libs") { from("pl.seniordeveloper:platform-catalog:…") }`.
**Fix:** remove the override; a different version needs a Platform release.

### PLAT-DEP-005

**Cause:** a project that applies `seniordev.java-conventions` has no version catalog named `libs`.
**Example:** `create("platformLibs") { from("pl.seniordeveloper:platform-catalog:…") }`.
**Fix:** name the catalog `libs`, as [consuming.md](consuming.md#backend) shows.

### PLAT-DEP-006

**Cause:** the build imports a BOM that is not in the Platform canon with `platform(...)` or `enforcedPlatform(...)`.
Its versions can override the frame; `enforcedPlatform` can push them down. It warns only ([ADR-0019](adr/0019-new-failure-modes-warn-first.md)):
the build passes. A canon BOM at another version still fails PLAT-DEP-002.
**Example:** `implementation(platform("io.netty:netty-bom:4.2.0.Final"))`.
**Fix:** remove the BOM, or propose it for the frame ([ADR-0037](adr/0037-platform-governs-the-frame.md)).

### PLAT-PIN-001

**Cause:** the settings plugin and `platform-catalog` are pinned to different releases (`platformPinCheck`).
**Fix:** run `scripts/platform-bump.sh <version>`, or read both pins from `platformVersion`.

### PLAT-IMG-001

**Cause:** the final `FROM` of the Dockerfile runs an older Java than the toolchain of the bytecode
(`platformRuntimeImageCheck`).
**Fix:** use the final `FROM` of [`templates/Dockerfile.backend`](../templates/Dockerfile.backend).

### PLAT-IMG-002

Selective release inputs disagree with the application, release event, manifest or version files.
Check the [selection contract](reusable-workflows.md#selective-releases) and correct the release candidate.

### PLAT-IMG-003

The selective release lacks a verified digest, pinned workflow identity or consistent registry evidence.
Check GHCR access, BuildKit output, signer and the full release commit. Retry only the same release for
an existing version. Resolve conflicts with a fresh version and preserve the original tag.

### PLAT-COV-001

**Cause:** `coverageMinimum` is above 0, but no test task produced JaCoCo execution data
(`platformCoverageDataCheck`).
**Fix:** add tests to the module, or set `coverageMinimum=0` for it.

### PLAT-COV-002

**Cause:** `coverageMinimum` is not a decimal between 0 and 1.
**Example:** `coverageMinimum=80` or `coverageMinimum=0,8`.
**Fix:** write a fraction, such as `coverageMinimum=0.80`.

### PLAT-COV-003

**Cause:** the coverage of `test` and `integrationTest` together is below `coverageMinimum`
(`jacocoTestCoverageVerification`; `backend-ci.yml` names the code).
**Fix:** cover the code the report lists, or lower the threshold in a reviewed change.

### PLAT-MUT-001

**Cause:** `platform { mutation { threshold } }` or `platform.mutation.threshold` is not a decimal between 0 and 1.
**Example:** `platform.mutation.threshold=60` or `platform.mutation.threshold=0,6`.
**Fix:** write a fraction, such as `platform.mutation.threshold=0.60`.

### PLAT-MUT-002

**Cause:** `mutation.yml` ran PIT and the mutation score is below `platform.mutation.threshold`. It warns;
with `fail-on-threshold: true` it fails the run.
**Fix:** read the survivors in the job summary or the report artifact. Add a test that fails on the change a
survivor names, usually a boundary value or an unchecked result; do not lower the threshold to pass.

### PLAT-BOM-001

**Cause:** `platform.bom.springAi` is set to something other than `true` or `false`
(`seniordev.spring-modulith-conventions`). Surrounding spaces are ignored; letter case is not.
**Example:** `platform.bom.springAi=TRUE` or `platform.bom.springAi=no`.
**Fix:** write `platform.bom.springAi=false` to select `platform-core-bom`, or `true` (the default) to keep
`platform-bom` with Spring AI dependency management.

### PLAT-VER-001

**Cause:** Gradle dependency verification rejected an artifact without a checksum in
`gradle/verification-metadata.xml` (`backend-ci.yml` names the code).
**Fix:** run `scripts/platform-bump.sh` again, or regenerate the metadata in two passes as
[versions.md](versions.md#dependency-verification) describes.

### PLAT-QUA-001

**Cause:** a test tagged `quarantine` has no `// quarantine: <issue-url> until YYYY-MM-DD` comment in the three
lines above the tag (`platformQuarantineCheck`). The check recognizes `@Tag("quarantine")`, `@Tag(value = "quarantine")`,
any constant named `QUARANTINE` (`PlatformTestTags.QUARANTINE`, or `QUARANTINE` after a static import), the same
inside `@Tags({...})`, and each use of an annotation declared in the scanned test sources that carries the tag,
directly or through another such annotation. The comment goes above each use; the annotation declaration needs none.
The check reads source text, so it cannot see a constant with another name and the same value, or a meta-annotation
that comes from a library. Use one of the recognized forms.
**Example:** `@Tag(QUARANTINE)` with only `// flaky on CI` above it.
**Fix:** open an issue, then write `// quarantine: https://github.com/<owner>/<repo>/issues/<n> until 2026-11-30`
right above the tag. A quarantined test runs only in `quarantineTest`, outside `check`.

### PLAT-QUA-002

**Cause:** a quarantine date has passed. It fails on CI (`CI=true`) and warns locally, so an old commit stays
buildable on a laptop.
**Fix:** fix the test and remove the tag, or move the date with a reason in the issue.

## Frontend

### PLAT-FE-002

**Cause:** a dependency or an `overrides` entry declared at a version other than the canon's.
**Fix:** `npx --no platform-versions-check --fix` rewrites it offline; then `npm install --package-lock-only`.

### PLAT-FE-003

**Cause:** the `@seniordeveloper-pl-dominik-sienkiewicz/*` packages are not all pinned at one exact version, the release of the
installed `@seniordeveloper-pl-dominik-sienkiewicz/versions`.
**Fix:** `npx --no platform-versions-check --fix`, or `scripts/platform-bump.sh <version>`.

## CI

### PLAT-CI-001

**Cause:** strict `frontend-ci.yml` is missing something it requires: `@seniordeveloper-pl-dominik-sienkiewicz/versions`, one of
the scripts `lint`, `typecheck`, `test`, `build` and `format:check`, or `@seniordeveloper-pl-dominik-sienkiewicz/openapi` when
`package.json` configures `platform.openapi`.
**Fix:** add what the annotation names ([reusable-workflows.md](reusable-workflows.md#frontend-ciyml)).

### PLAT-SAST-001

**Cause:** Semgrep found findings of severity CRITICAL, HIGH or ERROR (`semgrep.yml`). Semgrep rules use two
scales, and Semgrep treats ERROR as HIGH, WARNING as MEDIUM and INFO as LOW; findings of the lower levels are
listed in the log and do not fail the run. The same code fails the run when Semgrep exits with 2 or more, even if
it wrote a result: a scanner that could not load a ruleset or parse a rule proves nothing about the code.
**Fix:** fix them, or record an exception as [security-scanning.md](security-scanning.md) describes. For a scanner
failure, read the scanner errors the log prints above the annotation, and rerun once the ruleset loads.

### PLAT-SCA-001

**Cause:** Grype found vulnerabilities at or above the severity cutoff in the SBOM, the frontend lockfile or
an image (`security-scan.yml`, `container-scan.yml`). In `deploy.yml` with `scan-images: true`, the annotation
`PLAT-SCA-001 (warn phase)` is a warning for the migration or `eval-worker` image: Grype or Trivy found such a
vulnerability, or its digest could not be resolved, so the image stays unsigned
([ADR-0019](adr/0019-new-failure-modes-warn-first.md); a later MINOR fails the run instead).
**Fix:** move to a fixed version; accept a finding without a fix only through `.grype.yaml`
([security-scanning.md](security-scanning.md)).

### PLAT-PROV-001

**Cause:** with `verify-provenance: true`, `backend-ci.yml` found a Platform file in the Gradle cache without an
artifact attestation from Platform's `release.yml`, or found no Platform jar at all (N-REL-16). It checks every
jar and catalog TOML, and the `.pom` and `.module` metadata of releases from 2.1.1 on, so a substituted
`platform-bom` or catalog fails too. Metadata of 2.1.0 and older carries no attestation and is not checked.
In `frontend-ci.yml` with `verify-provenance: true`, an installed `@seniordeveloper-pl-dominik-sienkiewicz/*` or
`@dominiksienkiewicz/*` package (1.6.0+) failed `gh attestation verify` against Platform's `release.yml`.
**Fix:** a jar, catalog or npm package of a release older than 1.6.0 has no attestation: bump Platform. Otherwise
the file did not come from a Platform release; resolve it again from GitHub Packages, and report it if it still fails.

### PLAT-RED-001

**Cause:** with `red-proof: true`, `backend-ci.yml` found a `fix:` commit in the pull request that changes `src/main`
under `working-directory` and adds or changes no test class, so nothing proves that it fixes a bug.
**Fix:** add the regression test to the same commit ([fix a bug test-first](runbooks/tdd-bugfix.md)); a change
that fixes no reported behaviour takes another type, such as `refactor:` or `chore:`.

### PLAT-RED-002

**Cause:** the test classes of a `fix:` commit pass against the production code of its parent, so they do not
reproduce the bug the commit fixes.
**Fix:** change the test until it fails on the parent for the reason of the report, and run only that test to see
it red before the fix.

### PLAT-RED-003

**Cause:** none of the test classes of a `fix:` commit ran against its parent: the test does not compile there,
the context does not start, or `red-proof-tasks` does not name the task that holds the class.
**Fix:** read the end of the Gradle log in the job; write the test against the API of the parent, or add the task
to `red-proof-tasks`.

### PLAT-TEST-001

**Cause:** compared with its base, the pull request removes or renames a test, removes or changes an assertion, or
disables or narrows a test (`@Disabled`, `.skip`, `.only`, `pytest.mark.skip`, `XCTSkip` and the like). `test-weakening.yml`, which
`backend-ci.yml` calls, compares the text of the changed test files of the whole repository. It is a warning and never fails the run.
**Fix:** check that each change follows an approved change of behaviour. If the test was changed to agree with the
code, restore it and fix the code. `test-weakening: false` on `backend-ci.yml` turns the job off.
**Limit:** a moved test is matched by its name and an assertion by its line without whitespace, so a rename or an
assertion wrapped over more lines is reported too, and a weaker mock or test setup is not.

## Deprecations

### PLAT-DEPR-001

**Cause:** something Platform deprecates is still in use: a dependency, a Gradle property or a plugin
(`platformDependencyCheck`, from the plugin's `platform-deprecations.tsv`), a frontend package (the
`deprecated` map of `versions.json`), or a deprecated workflow or input. It warns and keeps working;
`-Pplatform.deprecations.mode=fail` makes the Gradle side fail, as Platform's own TestKit suite does.
**Fix:** use the replacement the message names before the release it names. Platform deprecates in one
MINOR and removes no earlier than the next, and the CHANGELOG lists both.

## Retired codes

A retired code is never reused (ADR-0027).

- `PLAT-DEP-001` — retired in 1.11.1: a library outside the Platform catalog that no Platform BOM manages
  belongs to the consumer, which declares its version (ADR-0037).
- `PLAT-FE-001` — retired in 1.11.1: a package outside the frontend canon belongs to the consumer (ADR-0037).
