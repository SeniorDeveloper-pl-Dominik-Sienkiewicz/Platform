# Platform

**Designed and maintained by [Dominik Sienkiewicz](https://www.linkedin.com/in/dominik-sienkiewicz/), built with AI coding agents:** I set the architecture, write the specifications, define the quality gates enforced in CI and review every change. How that works: [engineering with agents](docs/engineering-with-agents.md).

A shared build platform for JVM, web, iOS and Android projects. JVM and web projects consume versioned
build configuration, quality gates and dependency versions. Mobile projects use shared build and lint
checks from the same Git tag.

![Java 27](https://img.shields.io/badge/Java-27-ED8B00?style=for-the-badge&logo=openjdk&logoColor=white)
![Gradle 9](https://img.shields.io/badge/Gradle-9-02303A?style=for-the-badge&logo=gradle&logoColor=white)
![Kotlin DSL](https://img.shields.io/badge/Kotlin-DSL-7F52FF?style=for-the-badge&logo=kotlin&logoColor=white)
![TypeScript 7](https://img.shields.io/badge/TypeScript-7-3178C6?style=for-the-badge&logo=typescript&logoColor=white)
![pnpm 12](https://img.shields.io/badge/pnpm-12-F69220?style=for-the-badge&logo=pnpm&logoColor=white)

[![CI](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/actions/workflows/ci.yml)
[![Latest version](https://img.shields.io/github/v/tag/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform?filter=v*.*.*&sort=semver&label=version)](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/tags)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Reviewing this repository?** Start with [the tour](docs/tour.md): nine stops, each a problem and the code that
solves it, most with the guard that keeps it solved, with [incident notes](docs/notes/) behind several of them.

> Registry: **GitHub Packages** (Maven + npm). Frontend workspaces: **pnpm** in this repository;
> consumers use **npm** with a committed `package-lock.json`, because `frontend-ci` runs `npm ci`
> and `platform-bump` updates that lockfile.

## Why this exists

Several product repositories grew from one template and drifted apart — different
formatters, different dependency versions, the same fix applied three times or forgotten
in two. Copying configuration between repositories is what caused the drift, so the
platform does not copy it: it publishes it.

The reason this is a separate repository rather than shared build logic is a constraint,
not a preference. **`buildSrc` and composite builds are scoped to a single repository** —
neither can be consumed across a repository boundary. A published, versioned artifact is
the only mechanism that crosses that boundary, which also means a consumer upgrades on its
own schedule and rolls back by pinning an older version.

Platform governs the frame, not every dependency
([ADR-0037](docs/adr/0037-platform-governs-the-frame.md)). The frame is Java, Gradle, the Spring BOMs,
the libraries in the catalog and the frontend canon. A consumer cannot give them another version, and an
explicit version of a library a Spring or Platform BOM manages fails the build
([gates](docs/gates.md#gradle)). Applications manage their own dependencies through Gradle `appLibs`
(`backend/gradle/app.versions.toml`) or exact versions in frontend `package.json`. A second use triggers
an ownership review. A shared version needs a concrete compatibility, security or maintenance reason.

## What it publishes

The 2.0.0 distribution uses the organization npm scope `@seniordeveloper-pl-dominik-sienkiewicz`.
Existing 1.x npm versions keep their original scope. The Maven repository is
`https://maven.pkg.github.com/seniordeveloper-pl-dominik-sienkiewicz/Platform`.
After 2.0.0 is published, existing consumers can [move from 1.x](docs/consuming.md#move-a-1x-consumer-to-200).

| Path | Artifact | Published to |
|---|---|---|
| `gradle/build-logic/` | five convention plugins (`seniordev.*-conventions`, including settings and the opt-in nullness check), listed [below](#convention-plugins) | GitHub Packages (Maven) |
| `gradle/catalog/` | version catalog (`pl.seniordeveloper:platform-catalog`) with the libraries and plugins of the frame | GitHub Packages (Maven) |
| `gradle/bom/` | `pl.seniordeveloper:platform-bom` with Spring AI and `pl.seniordeveloper:platform-core-bom` for applications without it. Both carry the shared CVE floors and compatibility overrides. | GitHub Packages (Maven) |
| `gradle/observability-starter/` | `pl.seniordeveloper:platform-observability-starter` — actuator, probes and metrics defaults, opt-in Prometheus and a `tracing` feature, with which a server span answered 5xx has the status `ERROR` | GitHub Packages (Maven) |
| `gradle/test-fixtures/` | `pl.seniordeveloper:platform-test-fixtures` (Testcontainers, test databases, migration and OpenAPI contract guards) | GitHub Packages (Maven) |
| `gradle/rate-limit-starter/` | `pl.seniordeveloper:platform-rate-limit-starter` (*incubating*) — opt-in, in-memory request rate limits per rule (Bucket4j) that answer 429 with `Retry-After` and a problem body | GitHub Packages (Maven) |
| `frontend/packages/tsconfig/` | `@seniordeveloper-pl-dominik-sienkiewicz/tsconfig` | GitHub Packages (npm) |
| `frontend/packages/eslint-config/` | `@seniordeveloper-pl-dominik-sienkiewicz/eslint-config` | GitHub Packages (npm) |
| `frontend/packages/tailwind-preset/` | `@seniordeveloper-pl-dominik-sienkiewicz/tailwind-preset` (CSS-first `@theme`) | GitHub Packages (npm) |
| `frontend/packages/vitest-config/` | `@seniordeveloper-pl-dominik-sienkiewicz/vitest-config` (jsdom + Testing Library) | GitHub Packages (npm) |
| `frontend/packages/prettier-config/` | `@seniordeveloper-pl-dominik-sienkiewicz/prettier-config` — Prettier with the Tailwind class sorter | GitHub Packages (npm) |
| `frontend/packages/versions/` | `@seniordeveloper-pl-dominik-sienkiewicz/versions` — the frontend version canon, the `platform-versions-check` guard that `frontend-ci` runs in strict mode, the `platform-bump` bin, the `platform-templates-check` drift report, `platform-workflows-check`, which holds callers to the reusable workflow contract, and `platform-doctor`, which diagnoses a repository against Platform's preconditions | GitHub Packages (npm) |
| `frontend/packages/openapi/` | `@seniordeveloper-pl-dominik-sienkiewicz/openapi` — `platform-openapi-gen` and `platform-openapi-check`: TypeScript types generated from the committed OpenAPI spec | GitHub Packages (npm) |
| `.github/workflows/` | sixteen reusable workflows, listed [below](#reusable-workflows) | exact `@vX.Y.Z` pins and an independent `@deploy-vX.Y.Z` pin for `verify-image.yml` |
| `default.json` | shared Renovate preset: it updates what the application owns (its Gradle and npm dependencies, pinned exactly, GitHub Actions and Docker images) and leaves the frame and every Platform pin to `platform-bump`; `scripts/renovate-preset.py` generates those rules from the catalog and the frontend canon | `extends: github>SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform` |
| `templates/` | canonical files every repository keeps a copy of: the JVM starters, `.editorconfig`, `.sdkmanrc`, the `.gitignore` set, `Dockerfile.backend`, `npmrc`, `grype.yaml`, the scripts `merge.sh`, `platform-bump.sh` (stub), `bump-version.sh` and `agent-gradle.sh`, and the GitHub files; each one is listed in [templates/README.md](templates/README.md) | copied; `platform-templates-check` reports drift |
| `releases/yanked.txt` | releases `platform-bump` no longer offers, with the reason and the replacement ([runbook](docs/runbooks/rollback.md)) | read from `main` by `platform-bump` |
| `scripts/` | scripts Platform's own workflows run: `promote-image.sh` (sets the image tags in a GitOps repository, run by `promote.yml`), `changelog-section.sh` and `release-notes.sh` (release notes), `release-assets.sh` (the credential-free files of a GitHub Release), `new-consumer.sh` (a new repository rendered from the canon, `--frontend next` included), `check-doc-links.py` (offline link and anchor check of the Markdown), `canon-diff.py` (the consumer impact of a pull request, run by `consumer-impact.yml`, on the engine the bump's `--report` shares), `verify-consumable.sh` (the release resolves as a consumer resolves it), `canon-package-json.mjs` (canon CVE scan), and the maintainer's `consumer-audit.sh`, `repo-settings.sh` (GitHub settings as code, with `.github/rulesets/`) and `write-verification-metadata.sh` (Gradle dependency verification of Platform's modules) | not published |

Every published artifact, with its exact coordinates, and how a release reaches each registry are
described in [RELEASING.md](RELEASING.md).

### From source to consumer

Each source area reaches a consumer repository through its own channel, and every arrow names what crosses it.

```mermaid
flowchart LR
    subgraph platform["Platform repository"]
        preset["default.json<br/>Renovate preset"]
        gradleSrc["gradle/*<br/>plugins, catalog, BOM,<br/>test-fixtures, observability and rate-limit starters"]
        npmSrc["frontend/packages/*<br/>seven npm packages"]
        workflows[".github/workflows<br/>sixteen reusable workflows"]
        mobileSrc["ios/ and android/<br/>build and lint checks"]
        templates["templates/<br/>canonical files"]
    end

    renovate["Renovate"]
    maven[("GitHub Packages<br/>Maven")]
    npm[("GitHub Packages<br/>npm")]
    release[("GitHub Release<br/>notes and offline assets")]

    subgraph consumer["Consumer repository: Azimuth, SkillSprintPlus, HybridAthleteApp"]
        gradleBuild["backend Gradle build"]
        bump["platform-bump<br/>stub or platform-bump.yml"]
        frontend["frontend<br/>package.json"]
        callers[".github/workflows<br/>callers"]
        copies["copies of templates/"]
    end

    preset -->|"extends, read from main"| renovate
    renovate -->|"daily pull requests for Platform dependencies"| platform
    renovate -->|"pull requests for app-owned dependencies"| consumer
    gradleSrc -->|"release.yml: Gradle publish"| maven
    maven -->|"settings plugin, catalog, BOM, libraries"| gradleBuild
    gradleSrc -->|"Maven repository zip"| release
    npmSrc -->|"release.yml: npm publish"| npm
    npm -->|"npm pack: tarballs"| release
    npm -->|"versions package: the bin"| bump
    npm -->|"exact pins, npm ci"| frontend
    release -->|"target release's bin, SHA256SUMS"| bump
    workflows -->|"uses: …@vX.Y.Z"| callers
    mobileSrc -->|"same tag: scripts and lint policy"| callers
    templates -.->|"copied; platform-templates-check reports drift"| copies
```

In a repository without a frontend, the `scripts/platform-bump.sh` stub takes the bin from the GitHub Release
assets instead of `frontend/node_modules`; `platform-bump.yml` always starts the bin of the newest release from its
assets, checked against `SHA256SUMS` and its attestation.

## Mobile builds

| Path | Purpose |
|---|---|
| [`ios/`](ios/README.md) | Shared XcodeGen defaults, strict SwiftLint and Swift formatting checks, and unsigned simulator builds |
| [`android/`](android/README.md) | Shared Android Lint policy and Gradle debug builds |

Both sets of checks run from the command line or through the reusable workflows. Consumers own their application code
and signing configuration.

## Consumers

| Repository | Layout |
|---|---|
| `SeniorDeveloper-pl-Dominik-Sienkiewicz/Azimuth` | backend and frontend (`full`) |
| `SeniorDeveloper-pl-Dominik-Sienkiewicz/SkillSprintPlus` | backend, frontend and a Node service image (`full`) |
| `SeniorDeveloper-pl-Dominik-Sienkiewicz/HybridAthleteApp` | backend and frontend, renamed from `Training` (`full`) |
| `SeniorDeveloper-pl-Dominik-Sienkiewicz/MarketAnalyzer` | backend and frontend (`full`) |
| `SeniorDeveloper-pl-Dominik-Sienkiewicz/Guardrails` | reusable image/promotion workflows (`workflow-only`) |

The list is [`scripts/consumers.txt`](scripts/consumers.txt), which
`scripts/consumer-audit.sh` reads: it prints each repository's Platform pin, Gradle wrapper, runtime
image, Platform artifacts, npm pins, workflow references and `platform-bump.yml` caller, with GET requests
only. Its output describes private repositories, so it runs on the maintainer's machine, not in CI.

Use the optional [SpotBugs comparison and inbound isolation rule](docs/runbooks/consumer-readiness.md#compare-reviewed-spotbugs-reports)
to detect new findings and direct inbound-to-outbound adapter dependencies.
For a complete local trend across four JVM consumers use
[`scripts/spotbugs_delta.py --trend`](docs/runbooks/consumer-readiness.md#local-trend).
The [offline quality dashboard](docs/runbooks/consumer-readiness.md#offline-quality-dashboard)
combines those comparisons with package scope, architecture test results and versions in one private HTML file.
It shows inherited equality warnings in generated jOOQ packages separately while retaining them in all totals.

For an offline readiness review, run `python3 scripts/consumer-readiness.py <checkout> ...` with one
checkout per registered consumer (use the registered directory name or a linked checkout under its
`.worktrees/`). Add `--require-version X.Y.Z` to return a failure for a missing or unreadable checkout,
a missing pin, or a detected mismatch against that release. Exact `verify-image.yml@deploy-vX.Y.Z` tags
follow the independent deployment channel.
The report reads committed snapshots, checks exact artifact and workflow pins, and inventories nullness,
SpotBugs, quality conventions, architecture and rate-limit declarations. It reports omitted or unreadable
checkouts. Keep the output in ignored `docs/concepts/`; it contains private consumer evidence. The inventory
runs neither compilation nor tests and cannot establish the exit criteria in
[ADR-0032](docs/adr/0032-nullness-checking-is-opt-in.md), [ADR-0005](docs/adr/0005-spotbugs-report-only.md)
or [ADR-0021](docs/adr/0021-public-showcase-and-incubating-artifacts.md).
For local execution use `scripts/consumer-jvm.sh` with an isolated consumer checkout and the selected
architecture test classes. See [the readiness evidence checklist](docs/runbooks/consumer-readiness.md)
for the measurements and their limits.

### Reusable workflows

Consumers call them as `uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/<name>.yml@vX.Y.Z`, with
the tag of their Platform pin. The independent `deploy-vX.Y.Z` channel supports applications that build
their own images and use [verify-image.yml](docs/reusable-workflows.md#verify-imageyml) to scan, sign
and optionally promote a digest. The caller owns its triggers, build settings and GitOps target.

| Workflow | What it does |
|---|---|
| `backend-ci.yml` | runs the Gradle tasks of a Spring backend (default `build`) on the platform toolchain |
| `frontend-ci.yml` | installs, lints, type-checks, tests and builds a frontend, with optional E2E using the caller's Playwright version. Strict mode requires the standard scripts and version guard, and checks configured OpenAPI types. |
| `test-weakening.yml` | warns on a pull request about tests it removes, changes or disables (JVM, JavaScript, TypeScript, Python, Swift); `backend-ci.yml` calls it |
| `mutation.yml` | runs PIT mutation tests on a schedule and lists the mutants no test noticed; a score below the threshold warns, or fails when the caller asks |
| `spotbugs.yml` | reports findings per module on a schedule by default. The [private PR pilot](docs/reusable-workflows.md#private-pull-request-pilot) can block regressions against a reviewed snapshot |
| `ios-ci.yml` | runs SwiftLint and Swift format in strict mode, generates the Xcode project and builds or tests an unsigned simulator scheme |
| `android-ci.yml` | runs Android Lint with warnings treated as errors and assembles the selected variant with the consumer’s Gradle wrapper on a configurable JDK (default 17) |
| `api-contract.yml` | fails a pull request that breaks the committed OpenAPI spec (oasdiff), unless it carries the `api-breaking` label; see [docs/api-contracts.md](docs/api-contracts.md) |
| `scorecard.yml` | OpenSSF Scorecard |
| `security-scan.yml` | dependency CVE scan: CycloneDX SBOM + Grype for the backend, `package-lock.json` for the frontend; CRITICAL and HIGH fail the build |
| `semgrep.yml` | Semgrep SAST over the source code |
| `container-scan.yml` | scans published images: Grype is the gate, Snyk a non-blocking second opinion |
| `deploy.yml` | builds and pushes images to GHCR (an application's backend and frontend, or with `image-only` one image from a `Dockerfile`); with `scan-images`, gates them by digest with Grype and Trivy and signs them with cosign keyless only after both pass; it deploys nothing, `promote.yml` calls it |
| `promote.yml` | builds and pushes the images through `deploy.yml` without SSH, gates them with Grype and Trivy and signs them keyless (one primary image with `single-image`, additional images with `service-images`, or with `image-only` one image from a `Dockerfile`), then commits the new image tags to a GitOps repository with a GitHub App token, for a cluster that Argo CD syncs |
| `verify-image.yml` | scans a single GHCR manifest by digest with Grype and Trivy, signs it with cosign and optionally writes the signed digest to GitOps |
| `platform-bump.yml` | bumps the repository to a Platform release and opens a pull request with the diff, release notes and consumer actions |

### Convention plugins

| Plugin | What it brings |
|---|---|
| `seniordev.settings-conventions` | applied in `settings.gradle.kts`: the Foojay toolchain resolver and the dependency repositories (an optional `platformRepository`, Maven Central, GitHub Packages) |
| `seniordev.java-conventions` | toolchain 27, Spotless (Google Java Format), Checkstyle (every rule fails the build, except [method size warnings](docs/reference.md#checkstyle-size-warnings)), JaCoCo with coverage summed across `test` **and** `integrationTest`, a configurable coverage threshold (`coverageMinimum`, default 0.00), and the dependency version and runtime image gates |
| `seniordev.quality-conventions` | PIT (mutation testing), SpotBugs (report-only and outside `check`, see [ADR-0005](docs/adr/0005-spotbugs-report-only.md)), CycloneDX (SBOM), and opt-in SonarQube Cloud, applied in the root project once `platform { sonar { projectKey } }` or `-PsonarProjectKey` is set |
| `seniordev.nullness-conventions` | opt-in: Error Prone with NullAway in JSpecify mode, failing `compileJava` on a null dereference in packages marked `@NullMarked` |
| `seniordev.spring-modulith-conventions` | Boot / Modulith / JUnit BOMs, CVE floors, JDK 27 overrides and shared test defaults. It also manages Spring AI unless `platform.bom.springAi=false`, which is the setting in newly generated Spring starters. |

Every task, property and default they add is listed in [docs/reference.md](docs/reference.md).

## How it fits together

```mermaid
flowchart LR
  release["./scripts/release.sh"] -->|annotated tag| tag(("vX.Y.Z"))
  tag --> gates["CI checks and Maven staging"]
  gates --> workflow["release.yml<br/>publish verified bytes"]
  workflow --> maven[("GitHub Packages Maven<br/>plugins, catalog, BOM,<br/>test-fixtures, observability and rate-limit starters")]
  workflow --> npm[("GitHub Packages npm<br/>@seniordeveloper-pl-dominik-sienkiewicz/*")]
  workflow --> notes["GitHub Release<br/>CHANGELOG section"]

  preset["default.json<br/>on main"]
  deployTag(("deploy-vX.Y.Z"))

  subgraph consumer["Consumer repository"]
    gradlePins["gradle.properties<br/>platformVersion"]
    npmPins["frontend/package.json<br/>exact pins from versions.json"]
    callers[".github/workflows<br/>uses: …@vX.Y.Z"]
    deployCaller["Application build<br/>verify-image.yml@deploy-vX.Y.Z"]
    renovate["renovate.json<br/>extends"]
  end

  maven -->|pinned| gradlePins
  npm -->|pinned| npmPins
  tag -->|pinned| callers
  deployTag -->|pinned| deployCaller
  preset -.->|floating| renovate
  bump["scripts/platform-bump.sh"] -->|bumps| gradlePins
  bump -->|bumps| npmPins
  bump -->|bumps| callers
```

`platform-bump` moves the coordinated release pins and prints the notes for the versions it
crosses. Teams advance the independent deployment tag in the caller's repository. Renovate reads
the shared preset from `main`. See [the release contract](docs/adr/0002-release-and-versioning-contract.md).

At 04:23 UTC each day, GitHub Actions checks the JVM catalog, frontend canon and GitHub Actions
pins for stable updates. Renovate includes the pnpm lockfile and any compatibility row change in the
first commit of a frontend update. For catalog updates, the daily workflow separately attaches refreshed
Gradle locks, verification metadata and the compatibility row. Reviewers check CI on the latest head
before merging, and the maintainer cuts a Platform release when the reviewed updates are ready to ship.
[Setup and release procedure](RELEASING.md#daily-dependency-releases).

Platform keeps the runner of the reusable `android-ci.yml` pinned to Ubuntu 24.04 until its pinned `actionlint`
release recognizes `ubuntu-26.04`. CI checks that Renovate preserves this pin while still updating other
workflow dependencies. Platform's own Android self-test already runs on `ubuntu-26.04`; until that `actionlint`
release, `.github/actionlint.yaml` declares the label.

### From a tag to a consumer pull request

To cut a release, run `./scripts/release.sh` on a clean `main` synchronized with `origin/main`.
It shows the proposed version and release notes for confirmation, then checks that CI passed on that exact
`main` commit before creating the release commit and tag. [Release runbook](docs/runbooks/cut-release.md)

Read it top to bottom: nothing is published before `ci.yml` passes on the tagged commit, and a consumer adopts
the release through a pull request, never by itself.

```mermaid
sequenceDiagram
    actor M as Maintainer
    participant D as Daily dependency workflow
    participant R as release.yml
    participant P as GitHub Packages
    participant G as GitHub Release
    participant B as platform-bump.yml
    participant C as Consumer repository

    opt Dependency updates
        D->>M: Open Renovate PRs with frontend files prepared
        opt Catalog update
            D->>M: Attach generated Gradle files and compatibility row
        end
        M->>D: Review and merge the PRs after CI passes
    end
    M->>R: ./scripts/release.sh pushes the release commit and vX.Y.Z tag
    R->>R: verify: ci.yml on the tagged commit
    R->>P: publish the Maven modules and npm packages, attest their provenance
    par checks of the published release
        R->>P: verify-published, verify-consumable
    and the GitHub Release
        R->>G: notes: the CHANGELOG.md section
        R->>G: Maven repository zip, npm tarballs, SHA256SUMS, attestation
        R->>G: verify-bundle: build spring-app from the zip alone
    end
    Note over B,C: in the consumer, Mondays 06:00 UTC or workflow_dispatch
    B->>G: newest release's bin, checked against SHA256SUMS and its attestation
    B->>P: newest release of the current MAJOR
    B->>G: notes of every release since the current pin
    opt the running bin is not the target release
        B->>G: target release's bin, checked against SHA256SUMS and its attestation
    end
    B->>B: rewrite the pins, workflow refs, Gradle wrapper and lockfiles
    B->>C: push platform-bump/vX.Y.Z and open the pull request
    C->>C: the pull request's CI runs when the caller passes bump_token
```

Without `bump_token` the pull request is opened with `GITHUB_TOKEN`, so its CI does not start and the workflow
refs stay unchanged; the caller and its secrets are described in [docs/reusable-workflows.md](docs/reusable-workflows.md).

## Integrations

Platform runs no service of its own: its code runs in a consumer's Gradle build and in the workflows a consumer
calls, and from there it reaches the services below.

Read it from the left: the two places Platform's code runs in a consumer, and the external service each call goes to.

```mermaid
flowchart LR
    build["Consumer build<br/>Gradle and npm, local or in CI"]
    ci["Consumer CI<br/>reusable workflows"]

    foojay["Foojay Disco API"]
    central[("Maven Central")]
    sonar["SonarQube Cloud"]
    ghp[("GitHub Packages<br/>Maven, npm")]
    dockerhub[("Docker Hub")]
    mirrors[("mirror.gcr.io<br/>Amazon ECR Public")]
    ghcr[("GitHub Container Registry")]
    scanners["Grype, Trivy, Snyk"]
    sigstore["Sigstore"]
    gitops["GitOps repository"]
    scorecard["OpenSSF Scorecard API"]
    semgrep["Semgrep Registry"]

    build -->|"Gradle: JDK 27 when it is not installed"| foojay
    build -->|"Gradle: every other dependency"| central
    build -->|"Gradle sonar task: analysis, JaCoCo reports"| sonar
    build -->|"Platform's Maven artifacts and npm packages"| ghp
    ci -->|"deploy.yml: Docker Hub base images"| mirrors
    ci -->|"deploy.yml: base images the mirrors refuse"| dockerhub
    ci -->|"deploy.yml: push images"| ghcr
    ci -->|"SBOM and image scans"| scanners
    ci -->|"cosign keyless: sign scanned digests"| sigstore
    ci -->|"promote.yml: commit image tags"| gitops
    ci -->|"scorecard.yml: publish results"| scorecard
    ci -->|"semgrep.yml: rulesets"| semgrep
```

Every external service Platform's build logic and workflows call, including those only Platform's own workflows
use. The logos only identify the services.

| Logo | Service | Purpose | Interface | Status |
|---|---|---|---|---|
| <img src="https://cdn.simpleicons.org/github/181717/ffffff" alt="GitHub Packages" height="20"> | GitHub Packages | Registry of every Maven artifact and npm package of a release; it refuses anonymous reads, so consumers resolve them with a classic PAT with `read:packages` | Maven repository `https://maven.pkg.github.com/seniordeveloper-pl-dominik-sienkiewicz/Platform`, npm registry `https://npm.pkg.github.com`, the Packages REST API for the released versions | Published by `release.yml` on every `vX.Y.Z` tag |
| <img src="https://cdn.simpleicons.org/github/181717/ffffff" alt="GitHub Releases" height="20"> | GitHub Releases | The notes of each release, and its credential-free assets: the offline Maven repository, the npm tarballs, `SHA256SUMS` and the attestation bundle; `platform-bump` takes the target release's bin from them | `gh release` in `release.yml`; the Releases REST API and HTTPS downloads in `platform-bump` | Every release; assets since 1.6.0 |
| <img src="https://cdn.simpleicons.org/githubactions" alt="GitHub Actions" height="20"> | GitHub Actions | Platform's own CI, release, scans and canary, and the sixteen reusable workflows consumers call | `workflow_call`; `uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/<name>.yml@vX.Y.Z` | On |
| <img src="https://cdn.simpleicons.org/github/181717/ffffff" alt="GitHub Container Registry" height="20"> | GitHub Container Registry | The images `deploy.yml` builds and pushes and `container-scan.yml` scans; cosign stores their signatures next to them | `docker/login-action` and `docker/build-push-action` on `ghcr.io` | In consumers that call `deploy.yml` or `promote.yml` |
| <img src="https://cdn.simpleicons.org/github/181717/ffffff" alt="GitHub" height="20"> | GitOps repository | `promote.yml` commits the new image tags with `scripts/promote-image.sh`, for a cluster that Argo CD syncs | GitHub App token from `actions/create-github-app-token`, `git push` | In consumers that call `promote.yml` |
| <img src="https://cdn.simpleicons.org/github/181717/ffffff" alt="GitHub code scanning" height="20"> | GitHub code scanning (CodeQL) | SAST of Platform's own code; the alerts appear in Code scanning | `github/codeql-action` in `codeql.yml` | Platform only: pushes, pull requests and Mondays |
| <img src="https://cdn.simpleicons.org/renovate" alt="Renovate" height="20"> | Renovate | Proposes Platform catalog, frontend and Actions updates. Consumers use the shared preset for application-owned dependencies | Platform’s `renovate.json` and the shared `default.json` preset | Daily or on demand in Platform, also in consumers that extend the preset |
| <img src="https://cdn.simpleicons.org/apachemaven" alt="Maven Central" height="20"> | Maven Central | Every dependency that is not a Platform artifact | `mavenCentral()` declared by `seniordev.settings-conventions` | Every consumer build |
| | Foojay Disco API | Downloads the JDK 27 toolchain on a machine without it | `org.gradle.toolchains.foojay-resolver-convention`, applied by `seniordev.settings-conventions` | Local builds; the reusable workflows install the JDK with `setup-java` instead |
| <img src="https://cdn.simpleicons.org/sonarqubecloud" alt="SonarQube Cloud" height="20"> | SonarQube Cloud | Static analysis and coverage of consumer code in the `dominiksienkiewicz` organization | `org.sonarqube` Gradle plugin, applied opt-in by `seniordev.quality-conventions` when a project key is configured; `https://sonarcloud.io` | Consumers; Platform does not analyse itself ([ADR-0012](docs/adr/0012-platform-scans-itself-in-sonarqube-cloud.md) is superseded) |
| <img src="https://cdn.simpleicons.org/docker" alt="Docker Hub" height="20"> | Docker Hub | Base images of the canonical Dockerfiles (`eclipse-temurin:27-jre`, `node:26-slim`); `upstream-canary.yml` looks for an `eclipse-temurin` image of the toolchain | `FROM` in `templates/Dockerfile.backend` and `templates/Dockerfile.frontend`; `docker manifest inspect` | On |
| <img src="https://cdn.simpleicons.org/googlecloud" alt="Google Cloud" height="20"> | Google's Docker Hub mirror | The first source of Docker Hub base images in `deploy.yml`, and the source of its BuildKit image | `mirror.gcr.io` in the options of `docker/setup-buildx-action` | In consumers that call `deploy.yml`; in those that call `promote.yml` once its pin of `deploy.yml` moves past v2.12.4 |
| | Amazon ECR Public | The second source of Docker Hub base images in `deploy.yml`, before Docker Hub itself | `public.ecr.aws/docker` in the BuildKit configuration of `docker/setup-buildx-action` | In consumers that call `deploy.yml`; in those that call `promote.yml` once its pin of `deploy.yml` moves past v2.12.4 |
| | Grype | The blocking CVE gate for SBOMs and images | `anchore/scan-action` in `security-scan.yml`, `container-scan.yml`, `deploy.yml`, `canon-cve-scan.yml` and `upstream-canary.yml` | On |
| <img src="https://cdn.simpleicons.org/trivy/1904DA/ffffff" alt="Trivy" height="20"> | Trivy | The second gate on a pushed image digest | `aquasecurity/setup-trivy` and `trivy image` in `deploy.yml` | With `scan-images` |
| <img src="https://cdn.simpleicons.org/snyk/4C4A73/ffffff" alt="Snyk" height="20"> | Snyk | A non-blocking second opinion on images and a monitoring dashboard | Snyk CLI in the digest-pinned `snyk/snyk:docker` image, `SNYK_TOKEN` | Only when the caller passes a Snyk token |
| | Sigstore | Keyless signatures of the scanned image digests with an entry in the public Rekor log, and the provenance attestations of the release files that `platform-bump` verifies | `cosign` from `sigstore/cosign-installer`; `actions/attest`; `gh attestation verify` | Every release; image signing with `scan-images` |
| | OpenSSF Scorecard | A published supply-chain score of the repository | `ossf/scorecard-action` with `publish_results` in `scorecard.yml` | Callers, and Platform's `self-scan.yml` |
| | Semgrep Registry | The SAST rulesets (`p/default`, `p/secrets`, `p/java` and others) | `semgrep scan --config` with the CLI installed by `pipx` in `semgrep.yml` | Callers, and Platform's `self-scan.yml` |
| <img src="https://cdn.simpleicons.org/gradle/02303A/ffffff" alt="Gradle" height="20"> | Gradle services | The current Gradle release candidate, on which `upstream-canary.yml` builds a starter | `https://services.gradle.org/versions/release-candidate` | Platform only, Mondays |

Both canon scans check that every Grype exception has a valid expiry date before scanning.
See [security scanning](docs/security-scanning.md) for the gates and the exception procedure.

## Reference consumers

[`templates/jvm/`](templates/jvm/) contains a pure Java library and a minimal Spring
application. Gradle TestKit consumes locally published plugins and catalog artifacts
using these templates. Main CI includes all six published Maven modules of `gradle/maven-modules.txt`.
Run `AI_AGENT=1 bash scripts/verify-modules.sh` to build those modules sequentially on one worker per
outer build. This runs the modules' tests, including TestKit and Docker-based integration tests, and
coverage gates. Every module is attempted even after an earlier failure. Check test reports for skips.
The builds use their own test repository and leave Maven Local untouched.
Add `--frontend` to check the pinned pnpm version and include a frozen install without lifecycle scripts, lint, type checking and
workspace tests on the active Node version. Use `--offline` when the required artifacts are cached.
Consumers can opt into mandatory frontend checks with `strict: true`.

Platform's own Java modules, `test-fixtures`, `observability-starter` and `rate-limit-starter`, apply `seniordev.java-conventions`
and `seniordev.quality-conventions` from `gradle/build-logic` through `includeBuild`, so the code shipped
to consumers passes the same Spotless, Checkstyle, coverage and `platformDependencyCheck` gates
and gets a SpotBugs report on every build;
they compile to the same Java 27 bytecode as consumers' code.

### The starter's modules

The Spring starter, [`templates/jvm/spring-app`](templates/jvm/spring-app/), has two Spring Modulith
modules: `accounts` publishes `AccountOpened`, and `notifications` listens to it. A consumer gets this
diagram from `AbstractModulithDocumentationTest`, as `build/spring-modulith-docs/modules.mmd` next to the
PlantUML. A unit test of `platform-test-fixtures` compiles the starter, renders its modules the same way and
fails when they differ from [`docs/diagrams/spring-app-modules.mmd`](docs/diagrams/spring-app-modules.mmd);
`scripts/docs-gen.sh` keeps the block below equal to that file.

<!-- include: docs/diagrams/spring-app-modules.mmd -->
```mermaid
flowchart LR
    module_accounts["Accounts"]
    module_notifications["Notifications"]
    module_notifications -->|listens to| module_accounts
```

### Try it without credentials

GitHub Packages refuses anonymous reads, so resolving Platform from it needs a token even though the
repository is public. Every GitHub Release from 1.6.0 on therefore carries the release as files:
`platform-maven-repo-X.Y.Z.zip` (a Maven repository with every module of `gradle/maven-modules.txt`), the npm tarballs and
`SHA256SUMS`, all attested. Build a starter from them without a token:

```bash
gh release download vX.Y.Z --repo SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform --pattern 'platform-maven-repo-*.zip' --pattern SHA256SUMS
```

```bash
sha256sum --check --ignore-missing SHA256SUMS && unzip -q platform-maven-repo-X.Y.Z.zip
```

```bash
cp -R templates/jvm/java-library /tmp/try-platform && sed -i.bak 's/^platformVersion=.*/platformVersion=X.Y.Z/' /tmp/try-platform/gradle.properties
```

```bash
(cd /tmp/try-platform && ./gradlew build -PplatformRepository="file://$PWD/platform-maven-repo")
```

The release builds the `spring-app` starter from the staged zip with an empty Gradle home and no
`GITHUB_TOKEN`. After publication, `verify-bundle` downloads the release zip and checks its checksum
and attestation.

## Documentation

- **A reviewer's tour, incident notes and how agents build it** → [docs/tour.md](docs/tour.md),
  [docs/notes/](docs/notes/), [docs/engineering-with-agents.md](docs/engineering-with-agents.md).
- **Guidance for coding agents** → [CONTEXT.md](CONTEXT.md) for this repository, with
  [docs/maintaining.md](docs/maintaining.md) for its maintainers, the
  [rule sheet](docs/consumer-agents.md) and the [runbooks](docs/runbooks/README.md) for consumer repositories.
- **Consuming the platform in a product repository** → **[docs/consuming.md](docs/consuming.md)** —
  the Gradle `settings.gradle.kts` and `build.gradle.kts` wiring, and the frontend
  `tsconfig` / ESLint / Tailwind / Vitest setup.
- **Every task, property and default the plugins add** → **[docs/reference.md](docs/reference.md)** —
  with the observability and rate-limit starter properties and the test fixtures.
- **Building and publishing locally** → **[docs/local-development.md](docs/local-development.md)** —
  bootstrap, GitHub Packages credentials, and how a local build works without GitHub.
- **Where versions are declared** → **[docs/versions.md](docs/versions.md)** — the single
  source of truth, the versions the convention plugins take from it, and dependency locking.
- **Which Java, Gradle, Spring and Node each release brings** →
  **[docs/compatibility.md](docs/compatibility.md)**.
- **Releasing a new version** → **[RELEASING.md](RELEASING.md)** — what a release publishes,
  idempotency per registry, and how consumers adopt the new version.
- **What changed and what consumers must do** → **[CHANGELOG.md](CHANGELOG.md)**.
- **Canonical files to copy into a repository** → [templates/README.md](templates/README.md).
- **Design decisions** → [`docs/adr/`](docs/adr/), including the
  [release and versioning contract](docs/adr/0002-release-and-versioning-contract.md).
- **What the security scans gate, how to accept a finding and how images are signed** →
  [docs/security-scanning.md](docs/security-scanning.md).
- **Contributing** → [CONTRIBUTING.md](CONTRIBUTING.md) and the [code of conduct](CODE_OF_CONDUCT.md).
- **Reporting a vulnerability** → [SECURITY.md](SECURITY.md).
- **How Platform measures against the OpenSSF Best Practices criteria** →
  [docs/openssf-best-practices.md](docs/openssf-best-practices.md).

### Documentation language

Everything a consumer or an outside reader sees is in English: this README, `docs/**`, RELEASING.md,
the `templates/**` READMEs, the pull request templates, package descriptions, workflow
input descriptions, the messages of every gate, and the output, step names and task descriptions of the
scripts, workflows and plugins. Polish appears only in code and workflow comments, which are
written for the maintainer.

## Requirements

JDK 27, one JDK for everything ([ADR-0034](docs/adr/0034-one-jdk-27-for-gradle-build-logic-and-toolchain.md)):
it runs the Gradle daemon, builds `build-logic` (JVM 26 bytecode for the minimum supported Gradle)
and compiles Platform's Java modules and consumers on toolchain 27. The JVM starters carry daemon JVM criteria, so their wrapper starts from any JDK and
Gradle selects or downloads Java 27; Foojay provisions the toolchain locally when it is not installed, and the
reusable CI workflows install it with `setup-java` instead ([`docs/versions.md`](docs/versions.md)). The backend
runtime image is `eclipse-temurin:27-jre`.
Platform supports consumers on Gradle 9.8.1 or newer. TestKit builds a consumer on that minimum with JDK 27. Platform's own wrappers run
the catalog's version, 9.9.4, and `platform-bump` moves an older consumer wrapper up to it, never a newer one down.
Node.js ≥ 22.22.2 (built with Node 26) and pnpm 12.29.0 for the frontend packages, which declare the
Node range in `engines`. CI runs the frontend workspace on Node 22.22.2 and 26. Earlier releases
are in the [compatibility matrix](docs/compatibility.md). Every Monday `upstream-canary.yml` builds a
starter on the current Gradle release candidate and watches for an `eclipse-temurin` image of the
toolchain; each finding opens or updates one issue, and its next-JDK leg builds the starter on an early-access
toolchain and fails when a tool cannot read its bytecode, report-only SpotBugs included, or when a successful
build log is missing or empty. The next-JDK Step Summary reports compilation, tests, Checkstyle on the canon,
SpotBugs, JaCoCo and a separate Lombok annotation-processing compilation probe using the catalog version.
Missing EA builds are explicitly unverified; missing, skipped or incomplete task evidence cannot count as a pass.
The catalog pins JaCoCo 0.8.16 (Java 27 support and experimental Java 28 support) and SpotBugs 4.10.5 (ASM 9.11).
`PlatformJava28AnalyzerFunctionalTest` checks instrumentation and analysis of class-file major 72 on
the regular JDK 27 test host; the canary checks the actual early-access toolchain.

## License

[MIT](LICENSE) — Copyright (c) 2026 Dominik Sienkiewicz.

The licence is also declared in the POM metadata of every published Maven artifact (every module of
`gradle/maven-modules.txt`) and in the `license` field of every npm
package, so a consumer's dependency scanner sees it without reading this repository.
