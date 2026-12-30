# Reusable workflows: the caller contract

Platform ships 16 reusable workflows. This page lists what a caller must provide to each: the
`permissions` it grants, the secrets and variables it passes, and a snippet to copy. Inputs, their
types and defaults are described in the workflow files themselves (every input has a
`description:`); this page links to them instead of repeating them.

## Rules that apply to every workflow

- **Reference an exact tag** except for [selective releases](#selective-releases), which require a full
  Platform commit SHA. Use the tag of your Platform pin for other coordinated workflows, for example
  `uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/backend-ci.yml@v1.6.0`
  ([ADR-0002](adr/0002-release-and-versioning-contract.md), item 6). `platform-bump` moves it together
  with the pins, a legacy `@v1` included. There is no floating tag: `@v1` is retired and no longer moves.
- **Grant the permissions listed below.** A called workflow can never get more than its caller
  grants, so a missing permission ends the run with `startup_failure` before any step runs.
- **Pass secrets explicitly** where a workflow declares them, as in the snippets below. Avoid
  `secrets: inherit`: it hands every repository secret to Platform code.
- **Every job has a time limit.** A calling job cannot set `timeout-minutes` on a `uses:` job, so
  each workflow takes it as an input: `timeout-minutes` (in `deploy.yml`, `build-timeout-minutes`), with a
  default of a few times the longest measured run. Pass a larger value with `with:` when your build is
  slower; GitHub's own default is 360 minutes.
- **Contract changes are announced.** A new permission, input, secret or changed default is a
  consumer action: it ships in a MINOR release with a **Consumer action required** entry in
  [CHANGELOG.md](../CHANGELOG.md). Update the contract snapshot `templates/tests/fixtures/workflow-contract.txt`
  with it and copy the snapshot to `frontend/packages/versions/workflow-contract.txt`, which
  `platform-workflows-check` reads.
- **Check your callers.** `npx --no platform-workflows-check` (from `frontend/`, with
  `@seniordeveloper-pl-dominik-sienkiewicz/versions` installed) holds every caller in `.github/workflows/` to this
  contract: permissions, inputs, required inputs and secrets. `platform-bump` runs it against the
  release it moves to.

## backend-ci.yml

Builds a Gradle backend on the JDK 27 toolchain and runs `gradle-task` (default `build`). With
`lint-task: lint` it also runs the formatter and linters of `seniordev.java-conventions` in a second job,
`Lint (JDK 27)`, next to `Build & test (JDK 27)`: a style failure arrives before the tests end, and the tests do
not wait for the linters. The two jobs compile separately, so a private repository pays for the runner minutes of
both. `build` runs the same linters through `check`, so leaving `lint-task` empty drops the second job, not the
gate. The lint job reads the Gradle cache and never saves it. The test,
test-result and Checkstyle reports of every module go into the `backend-test-reports-<run id>` artifact
(seven days; the lint job's reports into `backend-test-reports-<run id>-lint`). When a job fails, it annotates
each failed test and Checkstyle error at its file and line (ten at most), and the job summary lists all of them with Gradle's "What went wrong".
The Gradle step sets `PLATFORM_TEST_RETRY=detect`: a failing test runs once more, a test that passes only
then still fails the build, and a "Test health" summary lists the flaky tests, the `quarantineTest` result
when the caller runs it, and every quarantine deadline (`-Pplatform.test.retry=off` in `gradle-task` turns
the retry off). With `verify-provenance: true` the job checks the artifact attestation of every Platform
jar and catalog TOML the build resolved against Platform's `release.yml`, and of the POM and Gradle module
metadata from 2.1.1 on (`platform-bom` publishes nothing else), and fails with
[PLAT-PROV-001](gates.md#plat-prov-001) on a file without it. Platform attests its jars and catalog from 1.6.0
on and its POM and module metadata from 2.1.1 on; the metadata of older releases is not checked.

- Permissions: `contents: read`, `packages: read`.
- Secret `gpr_token` (optional): a classic PAT with `read:packages`. Without it the caller's
  automatic `GITHUB_TOKEN` is used, which also needs access to Platform's packages.
- Inputs: [backend-ci.yml](../.github/workflows/backend-ci.yml).

```yaml
permissions:
  contents: read
  packages: read
jobs:
  backend:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/backend-ci.yml@vX.Y.Z
    with:
      working-directory: backend # "." for the templates/jvm layout
    secrets:
      gpr_token: ${{ secrets.GPR_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs backend-ci.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `30` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a slower build. |
| `working-directory` | string | `backend` | Directory of the Gradle build, relative to the repository root (`.` for the templates/jvm layout). |
| `java-version` | string | `27` | JDK that runs Gradle. Platform builds and tests its plugins with Gradle on Java 27 (ADR-0034), the only JDK it supports for Gradle. |
| `toolchain-java-version` | string | `27` | Toolchain JDK that seniordev.java-conventions compiles with; installed by setup-java, not Foojay. |
| `gradle-task` | string | `build` | Gradle task arguments as one line, separated by whitespace; passed literally, without shell parsing. The step sets PLATFORM_TEST_RETRY=detect, so a flaky test is retried once and still fails the build; -Pplatform.test.retry=off here turns that off. |
| `verify-provenance` | boolean | `false` | Verify the artifact attestation of every Platform jar and catalog TOML the build resolved (pl.seniordeveloper in the Gradle cache), and of the POM and module metadata (platform-bom among them) from 2.1.1 on, against Platform's release.yml; Platform 1.6.0 and newer attest their jars and catalog. |
| `lint-task` | string | empty | Optional Gradle task arguments run in a job of their own next to the gradle-task job, such as `lint` from seniordev.java-conventions, so style failures arrive before the tests and the tests do not wait for them; empty skips the job. |
| `red-proof` | boolean | `false` | On a pull_request event, run the tests of every fix: commit against its parent's src/main and .github/workflows. Each fix that changes src/main under working-directory must add or change a test class that fails on the parent; a fix outside it is skipped. Requires full pull request history. |
| `red-proof-tasks` | string | `test` | Gradle test tasks the red-proof job runs, separated by whitespace, each with --tests for every test class of the fix: commit, such as `test integrationTest`. |
| `test-weakening` | boolean | `true` | On a pull_request event, warn (PLAT-TEST-001) about tests the pull request removes, assertions it changes and tests it disables, in the JVM, JavaScript, TypeScript, Python and Swift tests of the whole repository. It never fails the run. |
| `gradle-cache-disabled` | boolean | `false` | When true, every setup-gradle step runs with cache-disabled: the job neither restores nor saves the GitHub Actions cache of the Gradle user home and downloads every dependency. Platform's release verification sets it on tag runs. |
<!-- /docs-gen -->

### Red-proof

With `red-proof: true`, a pull request also runs the job `red-proof`, which proves that each `fix:` commit of the
pull request reproduces its bug ([fix a bug test-first](runbooks/tdd-bugfix.md)). The branch is green in every
commit, so the red of a regression test is visible only against the code it fixes. For each commit between the
pull request's base and head whose subject starts with `fix:` (`fix(scope):` and `fix!:` included) the job skips a commit
that changes nothing it could restore (a fix of the frontend, a mobile app or a test alone), and otherwise:

1. takes the test classes the commit added or changed: source files under `src/<set>/{java,kotlin,groovy}/` of
   any source set but `main`, named `…Test`, `…Tests`, `…IT`, `…ITCase` or `…Spec`, the class name read from the
   path;
2. restores changed files under any `src/main/` and the repository's `.github/workflows/` to their parent
   versions. Added files disappear and deleted or renamed paths return. Tests and their Gradle harness stay
   at the fix commit, so a test that checks a workflow reads the actual parent YAML;
3. runs each task of `red-proof-tasks` (default `test`) with `--tests <class>` for each of those classes, with
   `--continue` and `-Pplatform.test.retry=off`;
4. reads the JUnit XML reports of those classes: at least one must report a failure or an error.

It fails with [PLAT-RED-001](gates.md#plat-red-001) on a `fix:` commit that changes
`src/main` under `working-directory` without a test class,
[PLAT-RED-002](gates.md#plat-red-002) when its tests pass on the parent and
[PLAT-RED-003](gates.md#plat-red-003) when none of them ran there, for example because the test does not
compile against the parent. The job summary lists each class with its result on the parent. Commits of other
types, and runs on events other than `pull_request`, are skipped.

Caller contract: no permission and no secret beyond the `build` job's; the job checks out the pull request's head
with full history. A unit test that fails in a fresh JVM for an unrelated reason counts as red, so keep the suite
green. Name the task of each source set the fix commits touch, such as `red-proof-tasks: test integrationTest`.

```yaml
jobs:
  backend:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/backend-ci.yml@vX.Y.Z
    with:
      red-proof: true
    secrets:
      gpr_token: ${{ secrets.GPR_TOKEN }}
```

### Weakened tests

On a pull request the job `test-weakening` calls [test-weakening.yml](#test-weakeningyml) for the whole repository.
`test-weakening: false` turns it off.

## test-weakening.yml

Compares the tests of a pull request with its base and warns with [PLAT-TEST-001](gates.md#plat-test-001) about
removed tests, changed assertions and disabled tests, in JVM (Java, Kotlin, Groovy), JavaScript, TypeScript, Python
and Swift sources. A green suite cannot show that a test was changed to agree with the code; the list in the job
summary tells the reviewer where to look. It never fails the run. [backend-ci.yml](#backend-ciyml) runs it for its
callers; a repository without a Platform backend calls it directly, on `pull_request`.

- Permissions: `contents: read`.
- Inputs: [test-weakening.yml](../.github/workflows/test-weakening.yml).

```yaml
on:
  pull_request:
permissions:
  contents: read
jobs:
  test-weakening:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/test-weakening.yml@vX.Y.Z
```

Inputs:

<!-- docs-gen:inputs test-weakening.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `5` | Minutes before the job is cancelled; GitHub's default is 360. |
<!-- /docs-gen -->

## mutation.yml

Runs PIT from `seniordev.quality-conventions` and lists the mutants no test noticed, per package, in the job summary.
The full report is the artifact `mutation-report-<run id>` (30 days). Each mutant is a run of its tests, so call it
weekly and not on pull requests, and limit it to the domain with `platform { mutation { targetPackages } }`
([the platform block](reference.md#the-platform-block)). A score below `platform.mutation.threshold` is a warning,
[PLAT-MUT-002](gates.md#plat-mut-002), until the caller sets `fail-on-threshold: true`; a build that does not compile
or whose tests fail before the mutation always fails the run.

- Permissions: `contents: read`, `packages: read`.
- Secret `gpr_token` (optional): as in [backend-ci.yml](#backend-ciyml).
- Inputs: [mutation.yml](../.github/workflows/mutation.yml).

```yaml
on:
  schedule:
    - cron: "0 4 * * 6"
  workflow_dispatch:
permissions:
  contents: read
  packages: read
jobs:
  mutation:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/mutation.yml@vX.Y.Z
    secrets:
      gpr_token: ${{ secrets.GPR_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs mutation.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `60` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a larger set of target packages. |
| `working-directory` | string | `backend` | Directory of the Gradle build, relative to the repository root. |
| `java-version` | string | `27` | JDK that runs Gradle and the toolchain of the build. |
| `gradle-task` | string | `pitest` | Gradle task arguments as one line, separated by whitespace; passed literally, without shell parsing. |
| `fail-on-threshold` | boolean | `false` | Fail the run when the mutation score is below the threshold of the build; false reports it as a warning (PLAT-MUT-002). |
<!-- /docs-gen -->

## spotbugs.yml

Runs SpotBugs from `seniordev.quality-conventions` on every source set and lists the number of findings per module in
the job summary by default. The full reports are the artifact `spotbugs-reports-<run id>` (30 days). Use the default
report-only mode weekly ([ADR-0005](adr/0005-spotbugs-report-only.md)). A build with
`platform { staticAnalysis { failOnBugs.set(true) } }` runs SpotBugs on `check` and needs no caller.

- Permissions: `contents: read`, `packages: read`.
- Secret `gpr_token` (optional): as in [backend-ci.yml](#backend-ciyml).
- Inputs: [spotbugs.yml](../.github/workflows/spotbugs.yml).

```yaml
on:
  schedule:
    - cron: "0 5 * * 6"
  workflow_dispatch:
permissions:
  contents: read
  packages: read
jobs:
  spotbugs:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/spotbugs.yml@vX.Y.Z
    secrets:
      gpr_token: ${{ secrets.GPR_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs spotbugs.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `30` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a larger code base. |
| `working-directory` | string | `backend` | Directory of the Gradle build, relative to the repository root. |
| `java-version` | string | `27` | JDK that runs Gradle and the toolchain of the build. |
| `gradle-task` | string | `spotbugs` | Gradle task arguments as one line, separated by whitespace; passed literally, without shell parsing. |
| `baseline-sha256` | string | empty | Opt in on a private pull request with the SHA-256 of the reviewed .github/spotbugs/main.xml on the base commit. |
| `platform-ref` | string | empty | For the delta pilot only. Same exact Platform release tag as the caller uses. |
<!-- /docs-gen -->

### Private pull request pilot

Only opt in after reviewing a complete baseline, approving its scope and adopting an exact
release that includes this workflow and comparator. Use a single-project backend with XML
enabled. The caller must be a private repository. Use its read-only `GITHUB_TOKEN` with
access to the packages. The pilot ignores the optional PAT and overrides `gradle-task`.

Generate the reduced comparison file locally from the approved XML, using a fresh
destination. Keep the original and the approval record private.

```bash
python3 scripts/spotbugs_delta.py --snapshot "$REVIEWED_XML" > "$NEW_SNAPSHOT" &&
shasum -a 256 "$NEW_SNAPSHOT"
```

The reduced file keeps the project name, scanner version, class count, detectors,
fingerprints and priorities. Review its digest separately. Store it only in the private
consumer at `.github/spotbugs/main.xml` on the target branch. Protect changes to the
snapshot and caller with code review. No job refreshes a baseline.

On `pull_request`, pass both `platform-ref` (the same exact tag as the reusable workflow)
and `baseline-sha256` (the approved 64 lowercase hex characters of the reduced file).
The scan runs `clean spotbugsMain --rerun --no-build-cache` and transfers only
`build/reports/spotbugs/main.xml` for one day. A separate runner checks out the
comparator from that release and the baseline from the PR base commit. An invalid
input, failed scan, absent artifact, digest mismatch, incomplete report, new finding
or priority increase fails the pilot. Review class-count, toolchain and filter changes
separately. A consumer's build controls the candidate XML, so this quality check cannot
attest to the integrity of an untrusted build. Branch protection remains a consumer choice.

## frontend-ci.yml

Installs with `npm ci`, runs the version guard, lint, typecheck, test and build, and optionally the
Playwright tests. With `run-e2e: true`, it installs Chromium using the Playwright CLI from the caller's
`npm ci` and runs the caller's `test:e2e` script. It uploads the report and traces as the artifact
`playwright-report-<run id>`.

With `strict: true` the guard and the scripts `lint`, `typecheck`, `test`, `build` and `format:check` are
required, and `format:check` runs before lint. When lint, typecheck, test or build fails, an
annotation and the job summary name that script. A strict caller whose `package.json` configures
`platform.openapi` also gets `platform-openapi-check` ([api-contracts.md](api-contracts.md)).

- Permissions: `contents: read`, `packages: read`.
- Secret `gpr_token` (optional): a token that can read `@seniordeveloper-pl-dominik-sienkiewicz/*` from GitHub Packages.
  Without it the caller's automatic `GITHUB_TOKEN` is used, which also needs access to Platform's
  packages.
- Inputs: [frontend-ci.yml](../.github/workflows/frontend-ci.yml).

```yaml
permissions:
  contents: read
  packages: read
jobs:
  frontend:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/frontend-ci.yml@vX.Y.Z
    with:
      strict: true
    secrets:
      gpr_token: ${{ secrets.GPR_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs frontend-ci.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `20` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a slower build. |
| `working-directory` | string | `frontend` | Directory of the frontend package.json, relative to the repository root. |
| `node-version` | string | `26` | Node.js version for install, lint, test and build. |
| `strict` | boolean | `false` | Require the Platform guard and the lint, typecheck, test, build and format:check scripts, run format:check, and check the OpenAPI types when package.json configures platform.openapi. |
| `run-e2e` | boolean | `false` | Run the Playwright end-to-end tests (`npm run test:e2e`) after the build. |
| `verify-provenance` | boolean | `false` | Verify the artifact attestation of every Platform npm package resolved by npm ci against Platform's release.yml. |
<!-- /docs-gen -->

## ios-ci.yml

Runs strict SwiftLint and `swift format lint`, generates the project with XcodeGen and builds the
selected Xcode scheme for the simulator with signing disabled. To run simulator tests, set
`run-tests: true` and pass a concrete installed simulator as `destination`. The runner must have
Xcode and the simulator platform. The workflow installs checksum-verified SwiftLint and XcodeGen.
[Local usage and XcodeGen defaults](../ios/README.md).

- Permissions: `contents: read`.
- Set `platform-ref` to the exact tag in `uses`. The workflow checks out the iOS scripts and rules from
  that tag. `platform-bump` updates both references.
- Runner and cost: `runner` defaults to `xcode-27`, an organisation/custom macOS runner provisioned with Xcode
  and the iOS simulator platform. Callers without that runner pass a GitHub-hosted label (for example
  `macos-15`). GitHub-hosted macOS runners consume minutes at roughly 10x the Linux rate on private
  repositories, so trigger `ios-ci.yml` only on `paths: ['ios/**']` (and workflow changes).
- Inputs: [ios-ci.yml](../.github/workflows/ios-ci.yml).

```yaml
permissions:
  contents: read
jobs:
  ios:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/ios-ci.yml@vX.Y.Z
    with:
      platform-ref: vX.Y.Z
      project: App.xcodeproj
      scheme: App
```

<!-- docs-gen:inputs ios-ci.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `platform-ref` | string | required | Exact Platform tag used in the caller's uses reference. Supplies the scripts and lint configuration. |
| `working-directory` | string | `ios` | Directory containing the consumer's XcodeGen project.yml, relative to the repository root. |
| `project` | string | required | Path to the generated .xcodeproj, relative to the iOS working directory. |
| `scheme` | string | required | Shared Xcode scheme to build. |
| `destination` | string | `generic/platform=iOS Simulator` | Xcode destination. Setting run-tests requires a specific installed iOS simulator. |
| `run-tests` | boolean | `false` | Run the scheme's simulator tests; Xcode also builds the scheme. |
| `skip-package-plugin-validation` | boolean | `false` | Pass Xcode's skipPackagePluginValidation flag when the caller trusts its pinned Swift package plugins. |
| `runner` | string | `xcode-27` | macOS runner label with Xcode and the iOS simulator platform. |
| `developer-dir` | string | empty | Optional Xcode Developer directory on the selected runner; empty uses the runner's default Xcode. |
| `timeout-minutes` | number | `30` | Minutes before the iOS job is cancelled. |
<!-- /docs-gen -->

## android-ci.yml

Runs Android Lint with warnings treated as errors and assembles the selected variant using the
consumer's Gradle wrapper. It uses Temurin 17 by default and the Android SDK on the Ubuntu 24.04 runner.
Set `java-version` for a wrapper that needs a different JDK. [Local usage and lint policy](../android/README.md).

- Permissions: `contents: read`.
- Set `platform-ref` to the exact tag in `uses`. The workflow checks out the Android scripts and policy
  from that tag. `platform-bump` updates both references.
- Inputs: [android-ci.yml](../.github/workflows/android-ci.yml).

```yaml
permissions:
  contents: read
jobs:
  android:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/android-ci.yml@vX.Y.Z
    with:
      platform-ref: vX.Y.Z
```

<!-- docs-gen:inputs android-ci.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `platform-ref` | string | required | Exact Platform tag used in the caller's uses reference. Supplies the scripts and lint configuration. |
| `working-directory` | string | `android` | Directory containing the consumer's gradlew, relative to the repository root. |
| `java-version` | string | `17` | Temurin JDK that runs the consumer's Android Gradle wrapper. |
| `lint-task` | string | `:app:lintDebug` | One Gradle Android Lint task for the target module and variant. |
| `build-task` | string | `:app:assembleDebug` | One Gradle assemble task for the target Android variant. |
| `timeout-minutes` | number | `30` | Minutes before the Android job is cancelled. |
<!-- /docs-gen -->

## api-contract.yml

Fails a pull request that breaks the committed OpenAPI spec for existing clients: oasdiff compares the
spec at the pull request's base with the one in the pull request and writes its changelog to the job
summary. A pull request labelled `allow-label` (default `api-breaking`) passes with a warning. The
`breaking` output is `true` when oasdiff found a change at or above `fail-on`. See
[api-contracts.md](api-contracts.md).

- Permissions: `contents: read`.
- No secrets.
- Trigger on `pull_request` with the `labeled` and `unlabeled` types, so adding the label re-runs the
  gate. The job runs oasdiff from a digest-pinned image, without network access.
- Inputs: [api-contract.yml](../.github/workflows/api-contract.yml).

```yaml
on:
  pull_request:
    types: [opened, synchronize, reopened, labeled, unlabeled]
permissions:
  contents: read
jobs:
  api-contract:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/api-contract.yml@vX.Y.Z
    with:
      spec-path: contract/openapi.yaml
```

Inputs:

<!-- docs-gen:inputs api-contract.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `spec-path` | string | required | Path of the committed OpenAPI spec (YAML or JSON), relative to the repository root. |
| `base-spec-path` | string | empty | Compare against this file of the checked-out revision instead of spec-path at the pull request's base; Platform's self-test uses it. |
| `fail-on` | string | `ERR` | Lowest oasdiff level that counts as breaking: ERR, WARN or INFO. |
| `allow-label` | string | `api-breaking` | Pull request label that lets a breaking change through; say why in the pull request description. |
| `fail-on-breaking` | boolean | `true` | Fail the job on a breaking change; false only reports it in the breaking output. |
| `oasdiff-image` | string | `tufin/oasdiff:v1.33.0@sha256:6263a96dd2ef0726c54e21fea9b8e1607eac4841add0079324b424c1f52b819c` | oasdiff container image, pinned by digest. |
| `timeout-minutes` | number | `10` | Minutes before the job is cancelled; GitHub's default is 360. |
<!-- /docs-gen -->

## security-scan.yml

Scans dependencies for CVEs: the backend through its CycloneDX SBOM, the frontend through
`package-lock.json`, both with Grype. CRITICAL and HIGH fail the run.

- Permissions: `contents: read`, plus `packages: read` when the backend resolves Platform artifacts.
- Secret `gpr_token` (optional), as for backend-ci.
- Inputs: [security-scan.yml](../.github/workflows/security-scan.yml). With `only-if-deps-changed: true`
  a push or pull request scans only when a changed path matches `deps-pattern` (the Gradle build and
  lock files, `verification-metadata.xml`, `frontend/package*.json` and the workflow files by
  default); scheduled and manual runs always scan. It replaces the `changes` job callers copied.

```yaml
permissions:
  contents: read
  packages: read
jobs:
  scan:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/security-scan.yml@vX.Y.Z
    with:
      only-if-deps-changed: true
    secrets:
      gpr_token: ${{ secrets.GPR_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs security-scan.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `15` | Minutes before each job is cancelled; GitHub's default is 360. Raise it for a slower build. |
| `working-directory` | string | `backend` | Directory of the Gradle build, relative to the repository root. |
| `java-version` | string | `27` | JDK that runs Gradle for the CycloneDX SBOM. |
| `severity-cutoff` | string | `high` | Grype fail threshold for the SBOM and the frontend lockfile: negligible, low, medium, high or critical. |
| `run-frontend` | boolean | `true` | Also scan frontend/package-lock.json. Use false for a backend without a frontend. |
| `only-if-deps-changed` | boolean | `false` | On push and pull_request, scan only when a changed path matches deps-pattern. Schedules and manual runs always scan. |
| `deps-pattern` | string | `^(backend/(build|settings)\.gradle\.kts|backend/(settings-)?gradle\.lockfile|backend/gradle/verification-metadata\.xml|backend/gradle/libs\.versions\.toml|frontend/package(-lock)?\.json|\.github/workflows/[^/]+\.ya?ml)$` | Extended regular expression matched against every changed path when only-if-deps-changed is on. |
| `only-fixed` | boolean | `false` | Fail only on vulnerabilities that have a fix. Accept a finding without a fix through .grype.yaml instead; see docs/security-scanning.md. |
<!-- /docs-gen -->

## container-scan.yml

Re-scans published images, usually on a schedule. Grype is the gate; Snyk is advisory.

- Permissions: `contents: read`, `packages: read` (to pull private images from GHCR).
- Secret `snyk_token` (optional): without it the Snyk steps are skipped.
- Inputs: [container-scan.yml](../.github/workflows/container-scan.yml); `images` is required.

```yaml
permissions:
  contents: read
  packages: read
jobs:
  container-scan:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/container-scan.yml@vX.Y.Z
    with:
      images: '["ghcr.io/owner/app-backend:latest"]'
    secrets:
      snyk_token: ${{ secrets.SNYK_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs container-scan.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `15` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a slower build. |
| `images` | string | required | JSON array of full image references to scan, e.g. '["ghcr.io/owner/app:latest"]'. |
| `severity-cutoff` | string | `high` | Grype fail threshold: negligible, low, medium, high or critical. |
| `only-fixed` | boolean | `true` | Fail only on vulnerabilities that have a fix. Base images carry unfixable HIGH OS CVEs, which would otherwise keep the gate red. |
<!-- /docs-gen -->

## semgrep.yml

Static analysis of the source code. CRITICAL, HIGH and ERROR findings fail the run, and the log counts every
severity; a scanner error (exit code 2 or more) also fails it, even when Semgrep wrote a result; accepting a finding is described in [security-scanning.md](security-scanning.md). Platform runs the
default rulesets on itself from
`self-scan.yml`, pull requests included.

- Permissions: `contents: read`.
- No secrets.
- Inputs: [semgrep.yml](../.github/workflows/semgrep.yml).

```yaml
permissions:
  contents: read
jobs:
  semgrep:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/semgrep.yml@vX.Y.Z
```

Inputs:

<!-- docs-gen:inputs semgrep.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `10` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a slower build. |
| `config` | string | `p/default p/secrets p/java p/javascript p/typescript p/dockerfile p/github-actions` | Semgrep rulesets, separated by spaces; each gets its own --config. |
| `semgrep-version` | string | `1.168.0` | Pinned Semgrep CLI version, installed with pipx. |
<!-- /docs-gen -->

## scorecard.yml

OpenSSF Scorecard. It only makes sense in a public repository; private callers usually skip it
with `if: ${{ !github.event.repository.private }}`. Platform runs it on itself from
[`self-scan.yml`](../.github/workflows/self-scan.yml) on every push to `main` and weekly, and
publishes the result.

- Permissions on the calling job: `contents: read`, `security-events: write`, `id-token: write`.
- No secrets and no inputs.

```yaml
jobs:
  scorecard:
    if: ${{ !github.event.repository.private }}
    permissions:
      contents: read
      security-events: write
      id-token: write
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/scorecard.yml@vX.Y.Z
```

Inputs:

<!-- docs-gen:inputs scorecard.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `10` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a slower build. |
<!-- /docs-gen -->

## platform-bump.yml

Bumps the repository to a Platform release and opens a pull request with the diff: the Gradle and npm
pins, the frontend canon, the reusable workflow references, the lockfiles and the dependency
verification metadata. Schedule it in the caller; it starts the `platform-bump` bin of the newest release from
that release's assets, checked against its `SHA256SUMS` and its attestation from Platform's `release.yml`, and that
bin hands over to the bin of the target release (verified the same way), so the bump always runs the logic of the release it goes to, also in a repository without a
frontend. The pull request body opens with the impact report of `platform-bump --report`: what of the
crossed releases affects this repository, what it does not use, and what needs action.

- Permissions: `contents: write`, `pull-requests: write`, `packages: read`. Platform's commands run in a
  job that can only read; a second job applies the diff, pushes `platform-bump/v<version>` and opens the
  pull request. A branch with an open pull request is left alone; a branch without one (a failed or closed pull
  request) is replaced. When the pull request cannot be created, the run deletes the branch again and fails, so the
  next run retries. The body is cut to fit GitHub's limit, keeping the start of the impact report and the end of the
  bump log, with a note saying what was cut.
- The second job applies only what `platform-bump` changes: the pins, lockfiles and verification metadata, the
  Gradle wrapper, root agent guidance and the files of its upgrade migrations. In workflow files only Platform
  workflow references, `platform-ref:` and JDK version lines may change, `gradlew` only together with a new wrapper
  version, and `gradle-wrapper.jar` only as the jar Gradle publishes for the old or the new wrapper version. Any
  other change fails the run before anything is pushed; run `scripts/platform-bump.sh` locally then and review
  the diff.
- Secret `gpr_token` (optional): a classic PAT with `read:packages`, as for backend-ci.
- Secret `bump_token` (optional): a classic PAT with the `repo` and `workflow` scopes. A pull request
  opened with the automatic `GITHUB_TOKEN` runs no CI, and that token may not push workflow changes, so
  without `bump_token` the workflow references stay and the pull request says so. The fallback also needs
  **Allow GitHub Actions to create and approve pull requests** in the repository's Actions settings.
  `scripts/repo-settings.sh --check --consumers`, run by the Platform maintainer, reports both for every
  repository in `scripts/consumers.txt`, and `--apply --consumers` turns the setting on.
- Inputs: [platform-bump.yml](../.github/workflows/platform-bump.yml); `version` empty takes the newest
  release of the current MAJOR.
- Caller: copy [`templates/github/workflows/platform-bump.yml`](../templates/github/workflows/platform-bump.yml) to
  `.github/workflows/platform-bump.yml`. It runs every Monday at 06:00 UTC and on `workflow_dispatch`, optionally with
  a `version`. Set its tag to your Platform pin once; from then on every bump moves it with the other workflow
  references, so the caller needs no placeholder. Create the repository secrets `PLATFORM_BUMP_TOKEN` (see
  `bump_token`) and `GPR_TOKEN` (see `gpr_token`).

<!-- include: templates/github/workflows/platform-bump.yml#L5-L31 -->
```yaml
name: Platform bump

on:
  schedule:
    - cron: "0 6 * * 1"
  workflow_dispatch:
    inputs:
      version:
        description: "Platform version to bump to; empty takes the newest release of the current MAJOR."
        type: string
        default: ""

permissions:
  contents: read

jobs:
  bump:
    permissions:
      contents: write
      pull-requests: write
      packages: read
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/platform-bump.yml@v2.14.0
    with:
      version: ${{ inputs.version || '' }}
    secrets:
      gpr_token: ${{ secrets.GPR_TOKEN }}
      bump_token: ${{ secrets.PLATFORM_BUMP_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs platform-bump.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `timeout-minutes` | number | `30` | Minutes before the job is cancelled; GitHub's default is 360. Raise it for a slower build. |
| `version` | string | empty | Platform version to bump to; empty takes the newest release of the current MAJOR. |
| `java-version` | string | `27` | JDK that runs Gradle for the lockfile regeneration. Platform supports Gradle on Java 27 only (ADR-0034). |
| `toolchain-java-version` | string | `27` | Toolchain JDK that seniordev.java-conventions compiles with; installed by setup-java, not Foojay. |
| `node-version` | string | `26` | Node.js version that runs the platform-bump bin and npm. |
<!-- /docs-gen -->

## deploy.yml

Builds and pushes the application images, and with `scan-images: true` gates and signs them; it deploys nothing.
[`promote.yml`](#promoteyml) calls it and commits the new tags to a GitOps repository, which Argo CD deploys. The
file keeps its name because the cluster admits a signature only when its certificate names
`.github/workflows/deploy.yml` ([signed images](security-scanning.md#signed-images)). Grype and Trivy gate the
images, and the `sign` job signs the scanned images once both gates pass. Snyk runs in a separate advisory job
with read-only package access, which the signing does not wait for.

### Selective releases

SkillSprintPlus and HybridAthleteApp call `deploy.yml@<full Platform commit SHA>` directly on a push
to `release`. Publish that exact Platform commit and confirm the admission policy trusts its signer
before enabling the caller. A consumer checker from a release predating this input can report an
unknown input. Use the updated contract snapshot when checking these callers.

Grant `contents: read`, `packages: write` and `id-token: write`. Set `GHCR_OWNER` to the organization,
`app-name` to the lowercase repository name, `scan-images: true`, `has-migrate: false`, and leave
`single-image`, `image-only` and `has-worker` false. Keep the migration and image directory defaults.
Use `high` or a stricter threshold. Pass `components` as unique names separated by one ASCII space,
for example `database backend`. Empty input fails. The reserved default `-` selects the original contract.
Pass `service-images: media-renderer` only when selecting that service, otherwise leave it empty.

| Component | Version | Context and Dockerfile | Package credentials |
|---|---|---|---|
| `database` | `backend/migrate/VERSION` | `backend`, `backend/migrate/Dockerfile` | none |
| `backend` | `backend/gradle.properties` | `backend`, `backend/Dockerfile` after `bootJar` | `GPR_USER`, `GPR_KEY` |
| `frontend` | `frontend/package.json` | `frontend`, `frontend/Dockerfile` | `NPM_GH_TOKEN` |
| `media-renderer` (SkillSprintPlus only) | `media-renderer/package.json` | `media-renderer`, `media-renderer/Dockerfile` | `NPM_GH_TOKEN` |

The checked-out `.release/manifest.json` must have schema 1, the matching `application`, a full Git
`source` ID of the same length as the release commit (40 or 64 lowercase hex characters), a `components`
map of X.Y.Z strings and `iosMode`. The caller verifies the link to main and API compatibility. The
server selection must match the manifest exactly after excluding `ios`. Use `testflight` or `app-store`
with iOS and `none` otherwise. Skip this workflow for iOS-only releases.

Images use `ghcr.io/<owner>/<app-name>-<component>`, with suffix `migrate` for `database`. BuildKit
pushes missing images by digest. Grype and Trivy gate every selected digest, including migration images.
The isolated signer verifies [the signatures](security-scanning.md#signed-images) before creating version
tags. The workflow rechecks all tag digests before returning `images-json`, a JSON object keyed by selected
component, with `tag` and `digest` per entry. The caller must require success and a complete result before
writing its release artifact. This mode writes no `latest` or cache tag and performs no promotion.

Retry the same release after a partial run. An existing tag requires a valid signature for the same
release commit and component version. Missing evidence or a changed tag stops publication. Use one writer
per application in the shared `deploy-<app-name>` concurrency group. GHCR tag checks and writes are
separate operations, so an external writer outside that group can race them.

### Existing callers without components

- Permissions: `contents: read`, `packages: write` (to push to GHCR), and `id-token: write` for the
  `sign` job. GitHub checks the permissions of every called job before the run starts, so grant it
  even with `scan-images: false`.
- Scanning and signing: with `scan-images: true`, `build-push` resolves the backend tag, and the
  frontend tag unless `single-image` is set, to a digest. Grype and Trivy scan that digest with the
  `scan-severity` threshold and fail only on findings that have a fix. Every image is scanned before
  the Trivy step fails. Accept a finding in `.grype.yaml` and `.trivyignore.yaml`. The `sign` job
  then signs the same digests with cosign keyless. It has no checkout and runs no code of the
  repository, and it is the only job with `id-token: write`. An image that a gate rejects stays in
  GHCR unsigned. The migration and `eval-worker` images are scanned the same way in a warn phase
  ([ADR-0019](adr/0019-new-failure-modes-warn-first.md)): a finding warns with `PLAT-SCA-001 (warn phase)`
  and leaves that image unsigned instead of failing the run, and an image that passes both scans is signed
  with the others. A later MINOR makes these scans gates. The identity in the certificate, and how to verify it, are in
  [security-scanning.md](security-scanning.md#signed-images).
- Run time: the removal of unused toolchains on a GitHub-hosted runner runs in the background, and with
  `scan-images: true` the Grype and Trivy databases are downloaded in the background while the images build.
  A step before the first gate waits for them, for at most 10 minutes. A failed prefetch only warns, and the
  gate then downloads the database itself. The gates, their order and their thresholds are the same.
- Secrets: `GPR_USER`, `GPR_KEY`, `NPM_GH_TOKEN` and optionally `SNYK_TOKEN`, passed by the caller.
  They are declared optional so that the `preflight` job, not GitHub, names the missing ones. With
  `image-only` only `SNYK_TOKEN` is used, and it stays optional.
- Variables: `GHCR_OWNER`.
- Inputs: [deploy.yml](../.github/workflows/deploy.yml); `app-name` is required. The `backend-tag` and
  `frontend-tag` outputs carry the pushed tags, and `image-tag` the tag of an `image-only` image;
  [`promote.yml`](#promoteyml) uses them.
- Layer cache: the backend, frontend, migration, eval-worker and `image-only` builds keep their BuildKit layer
  cache in GHCR, as the tag `buildcache` of each image (`mode=max`, stored as an OCI image manifest), not in the
  GitHub Actions cache, where up to 4 GB of layers pushed the Gradle and iOS caches out of the repository's
  10 GB limit. The tag is overwritten by every build that pushes the image; the gates and the signature work on
  the version's digest and never read it. The first build after the change starts without a layer cache.
- Registry mirrors: GitHub-hosted runners share IP addresses, so any registry can refuse an anonymous pull with a 429.
  BuildKit asks `mirror.gcr.io` and then `public.ecr.aws/docker` for every image named by its Docker Hub address, such
  as `node:26-slim`, and Docker Hub last. A base image named by another registry's address has no fallback, so name
  official images by their Docker Hub address. A mirror can serve an older image for a moving tag than Docker Hub
  does; pin a digest where that matters. The BuildKit image itself comes from `mirror.gcr.io` by digest.
- One image: `single-image: true` is for an application whose boot jar serves its own frontend. Before
  `bootJar`, `build-push` sets up Node 26 and runs `npm ci --ignore-scripts` in `frontend/` with
  `NPM_GH_TOKEN` as `GITHUB_TOKEN`, which the `.npmrc` template reads, then `npm run build` without any
  credential; the application's build packs the export into the jar. Only `<app>-backend` is built,
  scanned and pushed, `frontend/package.json` is not read and `frontend-tag` is empty.
  [`promote.yml`](#promoteyml) passes it on from its own `single-image` input.
- Service images (since 2.5.0): `service-images` lists further production images as whitespace-separated
  directories at the repository root, for example `service-images: media-renderer`. The `versions` job checks each
  name against `^[a-z0-9][a-z0-9-]*$`, refuses `backend`, `frontend`, `eval-worker`, the migration suffix and
  duplicates, and requires `<dir>/Dockerfile` and `<dir>/package.json` with an `X.Y.Z` `version`; any failure stops
  the run before a build. `build-push` builds `<dir>` with `<dir>/Dockerfile` as
  `ghcr.io/<lowercase GHCR_OWNER>/<app-name>-<dir>`, tagged with that version and `latest`, and skips a tag that is
  already in GHCR. `NPM_GH_TOKEN` is offered as the BuildKit secret `github_token`, as for the frontend. The layer
  cache is inline in the image rather than in the GitHub Actions cache. With `scan-images: true` each service image
  is resolved to a digest, gated by Grype and Trivy exactly like the backend and the frontend (not in the warn
  phase), and signed by the `sign` job; Snyk scans it as advice. The `service-tags` output lists the tags as
  `<dir>=<tag>` pairs. The default, empty, builds nothing more.
- One image from a Dockerfile (since 2.6.0): `image-only: true` is for a repository with no Gradle backend and no
  frontend, for example a Python service. It builds one image, `ghcr.io/<lowercase GHCR_OWNER>/<app-name>`
  without a suffix, from `<image-directory>/Dockerfile` with `image-directory` as the build context; the default
  `.` is the repository root. The tag is the content of `<image-directory>/VERSION`, which must be exactly
  `X.Y.Z` (a trailing newline is allowed), and `latest` is pushed alongside it. A tag that is already in GHCR is
  not built again. The `versions` job reads neither `backend/gradle.properties` nor `frontend/package.json` and
  stops the run before a build when the directory is not `.` or a plain relative path, when the `Dockerfile` or
  `VERSION` is missing or the version is not `X.Y.Z`, or when `single-image`, `service-images`, `has-worker` or
  `has-migrate` is set; `has-migrate` defaults to `true`, so pass `has-migrate: false`. `build-push` sets up no
  JDK and no Gradle, runs no `bootJar` and gives the build no credential: the preflight requires only the
  variable `GHCR_OWNER`. Keep a `.dockerignore`, because the whole directory is sent to the builder. With
  `scan-images: true` the image is resolved to a digest, gated by Grype and Trivy at `scan-severity` with
  fixable findings only, exactly like the backend, and signed by the `sign` job with the same certificate
  identity; Snyk scans it as advice. The `image-tag` output carries the tag, while `backend-tag` and
  `frontend-tag` are empty. A large image, for example one with PyTorch, needs a longer
  `build-timeout-minutes`, which limits the `build-push` job that builds and scans it, and room on the runner's
  disk: since 2.7.0 the first step of `build-push` removes the toolchains of a GitHub-hosted runner that the job
  does not use, and a `Dockerfile` that copies a large directory from one stage into another stores it once more,
  in the builder and in the layer cache.
  [`promote.yml`](#promoteyml) passes it on from its own `image-only` and `image-directory` inputs since 2.6.1.
- No SSH deploy: since 1.13.0 there is no `deploy` job, `production` environment, SSH secret, compose input or
  rollback dispatch, because no consumer deployed over SSH. Roll back a promotion by reverting its commit in the
  GitOps repository.

```yaml
permissions:
  contents: read
  packages: write
  id-token: write
jobs:
  build:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/deploy.yml@vX.Y.Z
    with:
      app-name: myapp
      scan-images: true
    secrets:
      GPR_USER: ${{ secrets.GPR_USER }}
      GPR_KEY: ${{ secrets.GPR_KEY }}
      NPM_GH_TOKEN: ${{ secrets.NPM_GH_TOKEN }}
      SNYK_TOKEN: ${{ secrets.SNYK_TOKEN }}
```

A repository that holds only a `Dockerfile` and a `VERSION` file passes no Platform package secret. A direct
caller pinned to a tag signs with `deploy.yml@refs/tags/vX.Y.Z` in the certificate subject; a cluster that admits
only `deploy.yml@<commit SHA>` needs the call through [`promote.yml`](#promoteyml) or a pin by commit SHA:

```yaml
permissions:
  contents: read
  packages: write
  id-token: write
jobs:
  build:
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/deploy.yml@vX.Y.Z
    with:
      app-name: myservice
      image-only: true
      has-migrate: false
      scan-images: true
      build-timeout-minutes: 90
    secrets:
      SNYK_TOKEN: ${{ secrets.SNYK_TOKEN }}
```

Inputs:

<!-- docs-gen:inputs deploy.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `build-timeout-minutes` | number | `30` | Minutes before the build-push job is cancelled; GitHub's default is 360. |
| `app-name` | string | required | Image name prefix, e.g. my-app or skillsprintplus. |
| `components` | string | `-` | Release images only, separated by one space. Select database, backend, frontend or media-renderer. Omit for existing callers. The reserved default distinguishes omission from an empty selection. |
| `has-worker` | boolean | `false` | Also build the <app>-eval-worker image. |
| `migrate-image-suffix` | string | `migrate` | Suffix of the migration image (e.g. 'migrate' or 'db-migrate'). |
| `migrate-tag-source` | string | `backend` | Tag of the migration image: 'backend' (the backend version) or 'changelog' (the changelog number). |
| `java-version` | string | `27` | JDK that runs Gradle. Platform builds and tests its plugins with Gradle on Java 27 (ADR-0034), the only JDK it supports for Gradle. |
| `toolchain-java-version` | string | `27` | Toolchain JDK that seniordev.java-conventions compiles with; installed by setup-java, not Foojay. |
| `has-migrate` | boolean | `true` | Build a separate migration image. Use false for applications that migrate on start (Flyway). |
| `scan-images` | boolean | `false` | Scan the pushed images by digest (Grype and Trivy gates, optional Snyk), then sign the scanned digests with cosign keyless; the caller grants id-token: write. Opt-in. |
| `scan-severity` | string | `high` | Fail threshold of the Grype and Trivy gates for scan-images: negligible, low, medium, high or critical. |
| `single-image` | boolean | `false` | Build one image, for an application whose boot jar serves its frontend: npm ci and npm run build in frontend/ before bootJar, then only the backend image is built, scanned and pushed, and frontend-tag is empty. |
| `service-images` | string | empty | Whitespace-separated directories at the repository root, e.g. media-renderer, each with a Dockerfile and a package.json. Each becomes the image <app-name>-<dir>, tagged with the version of its package.json, gated and signed like the backend and the frontend. |
| `image-only` | boolean | `false` | Build one image from a Dockerfile, for a repository with no Gradle backend and no frontend: ghcr.io/<owner>/<app-name>, tagged with the X.Y.Z in the file VERSION next to that Dockerfile, gated and signed like the backend. Needs has-migrate: false; no Platform package secret. |
| `image-directory` | string | `.` | With image-only, the directory holding the Dockerfile and VERSION, relative to the repository root, e.g. server; it is also the build context. |
<!-- /docs-gen -->

## promote.yml

Promotes the images of an application to a GitOps repository instead of deploying them over SSH, for a
cluster that Argo CD keeps in sync with that repository
([ADR-0035](adr/0035-promotion-by-commit-for-argo-cd.md)). The `build` job calls `deploy.yml` with
`scan-images: true` and `has-migrate: false`, so the images are built and pushed, gated by
Grype and Trivy, and signed with cosign keyless once both gates pass
([signed images](security-scanning.md#signed-images)). The `promote` job then mints a GitHub App token and runs
[`scripts/promote-image.sh`](../scripts/promote-image.sh), which sets `image.tag` in `values-backend.yaml`
and `values-frontend.yaml` under `values-dir`, commits and pushes to the default branch. Argo CD deploys the
commit; the workflow does not wait for it and runs no smoke test.

From Platform 2.0.0, each file must already point to the repository signed by the build:
`ghcr.io/<lowercase GHCR_OWNER>/<app-name>-backend` or its `-frontend` counterpart. A single-image
application uses the backend repository in `values.yaml`. The promotion checks every repository
before updating any tags, including when the tag already matches. It repeats the check against the
latest GitOps revision after a rejected push.

For the first release after a registry move, let the build sign the images. When promotion reports a
repository mismatch, open a manual GitOps pull request. Verify the signed image digests from the build
and set both `image.repository` and the corresponding `image.tag` in each affected values file. After
review and merge, later releases can update the tags automatically.

- One primary image: `single-image: true` is for an application whose boot jar serves its own frontend. The
  selected build calls `deploy.yml` with [`single-image`](#deployyml). Its primary image is `<app>-backend`,
  and `promote` sets `image.tag` in `values.yaml` under `values-dir`, with the message
  `chore: promote <app> to <tag>`. The default `false` keeps the two primary files above.
- Service images (Platform 2.5.1): pass `service-images` as whitespace-separated service directories at the
  caller repository root, for example `media-renderer`. Each directory needs a `Dockerfile` and `package.json`
  with an `X.Y.Z` version. After the Grype and Trivy gates and signing succeed, each service tag goes to
  `values-<directory>.yaml`
  under `values-dir`. Its `image.repository` must equal
  `ghcr.io/<lowercase GHCR_OWNER>/<app-name>-<directory>`. The workflow updates all requested values files
  in one commit in either primary image mode. An absent, invalid or unexpected service tag fails promotion
  before any values file is updated.
- One image from a Dockerfile (Platform 2.6.1): `image-only: true` is for a repository with no Gradle backend and
  no frontend. The `build-image` job calls `deploy.yml` with its [`image-only`](#deployyml) mode and passes
  `image-directory` on, so one image, `ghcr.io/<lowercase GHCR_OWNER>/<app-name>` without a suffix, is built from
  `<image-directory>/Dockerfile`, tagged with the `X.Y.Z` in `<image-directory>/VERSION`, gated by Grype and Trivy
  and signed. `promote` then sets `image.tag` in `values.yaml` under `values-dir`, with the message
  `chore: promote <app> to <tag>`; its `image.repository` must already be that repository. A tag that is not
  `X.Y.Z` fails promotion before the values file is updated. The `preflight` job refuses `image-only` together
  with `single-image` or a non-empty `service-images` before anything is built. Pass a longer
  `build-timeout-minutes` for a large image.

- Permissions: `contents: read`, `packages: write` (the selected build pushes to GHCR) and `id-token: write`,
  which the build passes on to the `sign` job of `deploy.yml`. GitHub checks the permissions of every nested job before the
  run starts, so a caller without it fails at startup. The `promote` job needs only `contents: read`; it writes with
  the App token.
- Secrets: `GPR_USER`, `GPR_KEY`, `NPM_GH_TOKEN` and optionally `SNYK_TOKEN`, as for `deploy.yml`, and
  `PROMOTE_APP_KEY`, the private key of the GitHub App, which is required. With `image-only` only the optional
  `SNYK_TOKEN` and `PROMOTE_APP_KEY` are used. Pass them explicitly: a called
  workflow gets nothing else, and `secrets: inherit` would hand over every secret of the repository.
- Variables: `GHCR_OWNER`, as for `deploy.yml`, and `PROMOTE_APP_ID`, the App identifier that the snippet below
  passes as `promote-app-id`. `DEPLOY_PATH` and the SSH secrets are not used.
- GitHub App: install it on the GitOps repository only, with the repository permission **Contents: Read and
  write** and nothing else. The workflow asks for a token on that one repository with `contents: write`, so
  the App cannot reach any other repository, and the token is revoked when the job ends. Pass the App's
  Client ID (recommended) or App ID as `promote-app-id`.
- Inputs: [promote.yml](../.github/workflows/promote.yml); `app-name`, `infra-repository`, `values-dir` and
  `promote-app-id` and `platform-ref` are required. Set `platform-ref` to the tag in `uses:`, so that
  `promote-image.sh` comes from the same release as the workflow; there is no default.
- Branch: the key of the App is a secret of the calling repository, not of an environment, so any workflow
  that can read repository secrets can promote. Run the caller only from the release branch, for example
  with `if: github.ref == 'refs/heads/release'` on the job, and protect that branch.
- No rollback inputs: roll back by reverting the promotion commit in the GitOps repository.
- No `concurrency` of its own: `deploy.yml` serializes builds per application. Releases of different
  applications can promote at once: the script rebases onto the other commit and pushes again. Two promotions of
  the same application edit the same `tag:` lines, so the rebase conflicts and the script exits 1, loudly and
  with nothing lost; run the later one again.
- Timing: `needs: build` waits for every nested job, so the advisory Snyk scan can delay a promotion by up to
  its time limit. It is not meant to block one (`continue-on-error`), but that has not yet been observed in a
  nested call.
- Preflight: the `preflight` job fails first, before anything is built, when `promote-app-id` or the secret
  `PROMOTE_APP_KEY` is empty, or when `image-only` comes with `single-image` or `service-images`; it names the
  missing or conflicting setting and never prints the key. Every build job needs it.
- Pinned `deploy.yml`: each build job calls `deploy.yml` by its full reference at a commit because GitHub
  looks a relative reference in a workflow called through an annotated tag up at the tag object and fails at startup
  with "workflow was not found" ([ADR-0035](adr/0035-promotion-by-commit-for-argo-cd.md)). So a change to `deploy.yml`
  reaches `promote.yml` only when that pin moves, in a later release. Version 1.8.9 of `promote.yml` cannot start;
  use 1.8.10 or later. Since 2.13.0 the `build`, `build-services` and `image-only` `build-image` jobs all call the
  commit of the v2.12.4 tag (`830ae31442b6308f831ba61a4880349f6a4dc5d2`), whose `deploy.yml` keeps the layer cache in
  GHCR, and frees the runner's disk and fetches the scanner databases while the images build; `build-services` passes the service list on. Every image of a
  promotion carries that SHA in its certificate subject ([identity](security-scanning.md#signed-images)), so an
  admission policy that pins a specific SHA must accept it before the caller promotes with 2.13.0; a policy that
  matches the documented `deploy.yml@` regular expression needs nothing. The jobs stay separate because `uses:`
  takes no expression, so a later release can still move one mode's pin alone.
  A gate or signing failure blocks the entire promotion.
  Accept a finding in both `.grype.yaml` and `.trivyignore.yaml`
  ([accepting a finding](security-scanning.md#accepting-a-finding)).

```yaml
permissions:
  contents: read
  packages: write
  id-token: write
jobs:
  promote:
    if: github.ref == 'refs/heads/release'
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/promote.yml@vX.Y.Z
    with:
      app-name: myapp
      infra-repository: <owner>/<gitops-repo>
      values-dir: clusters/prod/myapp
      promote-app-id: ${{ vars.PROMOTE_APP_ID }}
      platform-ref: vX.Y.Z
    secrets:
      GPR_USER: ${{ secrets.GPR_USER }}
      GPR_KEY: ${{ secrets.GPR_KEY }}
      NPM_GH_TOKEN: ${{ secrets.NPM_GH_TOKEN }}
      SNYK_TOKEN: ${{ secrets.SNYK_TOKEN }}
      PROMOTE_APP_KEY: ${{ secrets.PROMOTE_APP_KEY }}
```

A repository that holds only a `Dockerfile` and a `VERSION` file passes no Platform package secret:

```yaml
permissions:
  contents: read
  packages: write
  id-token: write
jobs:
  promote:
    if: github.ref == 'refs/heads/release'
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/promote.yml@vX.Y.Z
    with:
      app-name: myservice
      image-only: true
      infra-repository: <owner>/<gitops-repo>
      values-dir: clusters/prod/myservice
      promote-app-id: ${{ vars.PROMOTE_APP_ID }}
      platform-ref: vX.Y.Z
      build-timeout-minutes: 90
    secrets:
      SNYK_TOKEN: ${{ secrets.SNYK_TOKEN }}
      PROMOTE_APP_KEY: ${{ secrets.PROMOTE_APP_KEY }}
```

Inputs:

<!-- docs-gen:inputs promote.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `app-name` | string | required | Image name prefix, e.g. myapp for the images myapp-backend and myapp-frontend; with image-only, the name of the one image. |
| `infra-repository` | string | required | GitOps repository that holds the values files, as owner/name. The App token is limited to it. |
| `values-dir` | string | required | Directory of the GitOps repository with values-backend.yaml and values-frontend.yaml, or values.yaml with single-image or image-only, relative to its root. |
| `single-image` | boolean | `false` | Promote the primary backend image to values.yaml in values-dir when the application's boot jar serves its own frontend. |
| `service-images` | string | empty | Whitespace-separated service directories at the caller repository root, e.g. media-renderer. Each signed image is promoted to values-<directory>.yaml under values-dir. |
| `image-only` | boolean | `false` | Build the one image ghcr.io/<owner>/<app-name> from a Dockerfile and a VERSION file with the image-only mode of deploy.yml, and promote it to values.yaml in values-dir; for a repository with no Gradle backend and no frontend. Not with single-image or service-images. |
| `image-directory` | string | `.` | With image-only: the directory, relative to the repository root, that holds the Dockerfile, the VERSION file and the build context. |
| `promote-app-id` | string | required | The GitHub App's Client ID (recommended) or App ID; the App may write contents to infra-repository. |
| `platform-ref` | string | required | The exact Platform tag the caller pins, e.g. v1.13.0; scripts/promote-image.sh is taken from it. |
| `build-timeout-minutes` | number | `30` | Minutes before the build-push job of deploy.yml is cancelled; GitHub's default is 360. |
| `promote-timeout-minutes` | number | `5` | Minutes before the promote job is cancelled; GitHub's default is 360. |
<!-- /docs-gen -->

## verify-image.yml

Use this workflow after a caller builds and pushes a GHCR image. Pass the full reference of a runnable
image manifest with `@sha256:<digest>`. For a multi-platform image or a build that publishes an index
with provenance, select the image manifest digest for the target platform. Grype and Trivy scan that
digest for findings with a fix. Trivy uses the caller's `.trivyignore.yaml` when present. After both
scans pass, the signing job signs the same digest with cosign and returns it in `signed-image`.

The calling job needs `contents: read`, `packages: write` and `id-token: write`. Grant its repository
access to the GHCR package. The scan job uses `packages: read`, and the signing job receives the OIDC
identity in a job without a checkout. It can also promote the signed manifest through GitOps.
Before rollout, verify the signer identity against the cluster's admission policy.
[Signing and verification](security-scanning.md#standalone-image-verification)

```yaml
jobs:
  image:
    needs: build
    permissions:
      contents: read
      packages: write
      id-token: write
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/verify-image.yml@deploy-vX.Y.Z
    with:
      image: ${{ needs.build.outputs.image }}
```

<!-- docs-gen:inputs verify-image.yml -->
| Input | Type | Default | Description |
|---|---|---|---|
| `image` | string | required | Full GHCR reference of one image manifest, ending in @sha256:<digest>. |
| `scan-severity` | string | `high` | Fail threshold for both scanners: negligible, low, medium, high or critical. |
| `timeout-minutes` | number | `30` | Minutes before the scan job is cancelled. |
| `gitops-repository` | string | empty | Optional owner/name of the GitOps repository to update after signing. |
| `gitops-values-file` | string | empty | Path to a values file in gitops-repository that already uses image.digest. |
| `gitops-app-id` | string | empty | Client ID or App ID of the GitHub App allowed to update gitops-repository. |
<!-- /docs-gen -->

### Build in the application and promote by digest

The application owns the Dockerfile, build context, runner sizing and release trigger. The example
uses a single-platform build and disables Buildx attestations so its output is a runnable image
manifest. Platform signs the manifest after both vulnerability scanners pass. An application that
publishes an OCI index can select the digest of the target platform manifest instead.

Grant the GitHub App access to the one GitOps repository and give its installation Contents write.
On the first migration, open a GitOps pull request that sets `image.repository` to the exact GHCR
image name and replaces `image.tag` with `image.digest` set to a verified SHA-256 digest. Check that
the chart renders `repository@digest` and that the cluster allows the new signer for the caller.

```yaml
name: Release an image
on:
  push:
    branches: [release]

permissions: {}
concurrency:
  group: release-image
  cancel-in-progress: false

jobs:
  build:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    outputs:
      image: ${{ steps.reference.outputs.image }}
    env:
      IMAGE_REPO: ghcr.io/example/service
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
      - uses: docker/login-action@8aa5831fb8d48d8f76594c7ddde61ae58019f550 # v4.8.0
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - uses: docker/build-push-action@c3c9e263c25d99ce0380d002d59b67737d91b0dc # v7.4.0
        id: build
        with:
          context: .
          platforms: linux/amd64
          provenance: false
          sbom: false
          push: true
          tags: ${{ env.IMAGE_REPO }}:${{ github.sha }}
      - name: Record the manifest reference
        id: reference
        env:
          DIGEST: ${{ steps.build.outputs.digest }}
        run: printf 'image=%s@%s\n' "$IMAGE_REPO" "$DIGEST" >> "$GITHUB_OUTPUT"

  promote:
    needs: build
    permissions:
      contents: read
      packages: write
      id-token: write
    uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/verify-image.yml@deploy-vX.Y.Z
    with:
      image: ${{ needs.build.outputs.image }}
      gitops-repository: example/gitops
      gitops-values-file: apps/service/values.yaml
      gitops-app-id: ${{ vars.PROMOTE_APP_ID }}
    secrets:
      GITOPS_APP_KEY: ${{ secrets.PROMOTE_APP_KEY }}
```

Pin a published `deploy-vX.Y.Z` from the [independent deployment channel](../RELEASING.md#independent-deployment-tags).
Omit the GitOps inputs and secret for signing only. Signing without promotion also supports the
package release tags. For GitOps promotion, the reusable workflow takes its update script from the
same commit as the signer and writes only the signed digest. Argo CD deploys the GitOps commit.
