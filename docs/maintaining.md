# Maintaining Platform

What a maintainer of this repository needs beyond the rules in [CONTEXT.md](../CONTEXT.md): which files change
together, what Platform's own workflows and scripts do, and how `platform-bump` is built. Releasing is in
[RELEASING.md](../RELEASING.md).

## Files that change together

| When you change | Also | Guard |
|---|---|---|
| `gradle/catalog/libs.versions.toml` | the lockfiles and verification metadata of the modules that resolve it ([versions.md](versions.md#dependency-locking)), `python3 scripts/renovate-preset.py`, `python3 -I scripts/sync-compatibility-matrix.py` | strict dependency verification, `renovate-preset.py --check` in CI, `CompatibilityMatrixTest` |
| `gradle/test-fixtures/gradle.lockfile` or its verification metadata | `bash scripts/sync-migration-image.sh` updates the six pinned JARs in the migration Dockerfile. Review the versions, checksums and runtime classpath. | `bash scripts/sync-migration-image.sh --check` in CI |
| `frontend/packages/versions/versions.json` | `frontend/pnpm-lock.yaml` with `pnpm install`, `python3 scripts/renovate-preset.py`, `python3 -I scripts/sync-compatibility-matrix.py` | `self-canon.test.mjs`, `--frozen-lockfile` and `renovate-preset.py --check` in CI, `CompatibilityMatrixTest` |
| an input, secret or permission of a reusable workflow | `templates/tests/fixtures/workflow-contract.txt` and its copy `frontend/packages/versions/workflow-contract.txt` ([contract rules](reusable-workflows.md#rules-that-apply-to-every-workflow)) | none compares the whole copy; `node-major.test.mjs` reads the Node default in both |
| `templates/agents/platform-block.md` | its copy `frontend/packages/versions/agents/platform-block.md`, which the npm package ships, and the block at the end of `CONTEXT.md` | none; compare them with `cmp` |
| a gate, new or with a new failure | a `PLAT-…` code with a section in [gates.md](gates.md); the message names the `libs.…` alias or the exact action. A retired code is never reused ([ADR-0027](adr/0027-gate-codes-are-a-contract.md)) | review |
| a check of `platform-doctor` or `platformDoctor` | a row for its `PD0xx` ID in [consuming.md](consuming.md#troubleshooting); these IDs are a contract separate from the gate codes | review |
| a deprecation | `platform-deprecations.tsv` in `gradle/build-logic` for Gradle, the `deprecated` map of `versions.json` for npm ([PLAT-DEPR-001](gates.md#plat-depr-001)) | TestKit consumers run with `-Pplatform.deprecations.mode=fail` |
| a workflow input, an npm package description, an included snippet or an ADR title or status | `bash scripts/docs-gen.sh`, which rewrites the marked regions of the Markdown | `docs-gen.sh --check` in CI |
| the modules of `templates/jvm/spring-app` | [`spring-app-modules.mmd`](diagrams/spring-app-modules.mmd), then `bash scripts/docs-gen.sh` | a unit test of `gradle/test-fixtures` compiles the starter and compares the diagram |
| a command, path, task or bin named in agent guidance | the documents that name it | `scripts/check-agent-docs.py`, which reads `CONTEXT.md`, this page, the rule sheet, the block and the runbooks |
| `scripts/consumers.txt` | the Consumers table of the README | review |

`platformVersion` is one value for every artifact. It stands in each `gradle/*/gradle.properties`,
`templates/jvm/*/gradle.properties` and `frontend/packages/*/package.json`; only `scripts/release.sh` changes it.

## The consumer registry

[`scripts/consumers.txt`](../scripts/consumers.txt) lists every repository that pins a Platform artifact or calls a
reusable workflow, as `full` or `workflow-only`. Attestate_io, BookOfStyling and Touchstone no longer exist; older
ADRs, notes and changelog entries still name them. HybridAthleteApp is the renamed Training. See the adoption with
`scripts/consumer-audit.sh`, which sends GET requests only and whose output stays local.

## Workflows Platform runs on itself

The sixteen reusable workflows are described in [reusable-workflows.md](reusable-workflows.md). The rest are
Platform's own:

| Workflow | When | What it does |
|---|---|---|
| `ci.yml` | pull requests, pushes to `main`, Mondays, and as `verify` of a release | runs the jobs `scripts/ci-plan.py` selects for the changed files; the schedule, a release and an unknown path run everything |
| `release.yml` | a `vX.Y.Z` tag | publishes the release ([RELEASING.md](../RELEASING.md#what-releaseyml-does)) |
| `daily-dependencies.yml` | daily at 04:23 UTC | runs Renovate on Platform ([RELEASING.md](../RELEASING.md#daily-dependency-releases)) |
| `canon-cve-scan.yml` | daily at 04:07 UTC and when the canon changes on `main` | scans the versions Platform imposes, through `gradle/canon-probe` ([CVE response](versions.md#cve-response)) |
| `consumer-impact.yml` | pull requests | reports what the change does to consumers (`scripts/canon-diff.py`) and adds the `consumer-action` label |
| `deployment-checks.yml` | pushes to `main` | checks the pins of the GitHub actions; `scripts/release-deployment.sh` requires a green run before it creates a deployment tag |
| `self-scan.yml` | pull requests, pushes to `main`, Mondays | runs Platform's own `scorecard.yml` and `semgrep.yml` on Platform; separate from `ci.yml`, so Semgrep does not gate a release |
| `codeql.yml` | pull requests, pushes to `main`, Mondays | CodeQL with alerts in Code scanning; the only SAST that OpenSSF Scorecard recognizes here |
| `gradle-wrapper.yml` | pull requests, pushes to `main`, Mondays | validates every `gradle-wrapper.jar` in seconds, so that Scorecard finds a successful run on the newest commit. The same step stays in `ci.yml`, because `ci.yml` is the `verify` of a release |
| `mobile-self-test.yml` | changes under `ios/` or `android/` or to their workflows, Mondays | runs the iOS and Android checks on real runners, outside the release gate |
| `upstream-canary.yml` | Mondays | tries the Gradle release candidate, the next JDK and the Temurin image of the toolchain; each leg keeps one issue (`scripts/upsert-issue.sh`) and never blocks `main` |

## Scripts with a contract

| Script | Contract |
|---|---|
| `scripts/repo-settings.sh` | GitHub settings as code with `.github/rulesets/`: `--check` sends GET requests only, `--apply` never deletes; the owner runs it |
| `scripts/renovate-preset.py` | generates the `Frame:` rules of `default.json` from the catalog and the frontend canon; those rules disable Renovate for the frame, which `platform-bump` moves |
| `scripts/changelog-section.sh` | the one extractor of a version's `CHANGELOG.md` section, shared by `release.sh` and `release.yml` |
| `scripts/release-notes.sh` | composes a section from the commits since the last tag; `--markers` lists the consumer actions, merge commits included, for the history gate of `release.sh` |
| `scripts/promote-image.sh` | writes image tags into a GitOps repository for `promote.yml`: validates every argument before it writes, commits once and retries a rejected push |
| `scripts/merge.sh`, `scripts/worktree-new.sh`, `scripts/worktree-status.sh` | thin wrappers over the canon in `templates/`; change the template |

Platform is not a consumer, so it has no `platform-bump.sh` in its own `scripts/`. A consumer copies the stub
`templates/platform-bump.sh` into its `scripts/` directory, never into the root: the stub finds the root as the parent
of its own directory.

## How platform-bump is built

- The logic lives once, in the bin of the `versions` package. A running copy that is not the target release
  downloads the target's package from the GitHub Release assets, checks `SHA256SUMS` and the attestation, and hands
  over to it, so a bump always runs the logic of the release it goes to, also without a frontend.
- `--report` and `scripts/canon-diff.py` share one comparison engine,
  `frontend/packages/versions/bin/canon_diff.py`. Change the rule of what counts as a consumer action there.
- `platform-templates-check` only reports drift from `templates/manifest.json` and exits 0. The weekly caller
  `templates/github/workflows/platform-bump.yml` is not in that manifest, because each consumer's tag differs.
- Every file the bump writes must be in `CANDIDATES` or pass through `snapshot_file` first; the rollback restores
  nothing else. The `allowed` list in `.github/workflows/platform-bump.yml` must accept the same files.

### Upgrade migrations

A consumer action that can be automated gets a migration in `frontend/packages/versions/migrations/`, named
`<SINCE>-<slug>.sh`, or `every-<slug>.sh` to run on every bump. It defines `describe`, `touches`, `detect` and `apply`,
is idempotent, uses no network and makes no commits. `platform-bump` runs the migrations of the **target** release. The
consumer action in the release notes names the slug, or says `(manual)` when there is no migration.

## Test fixtures: two test classpaths

`gradle/test-fixtures` tests the JDBC event registry in a source set of its own, `jdbcRegistryTest`. The JPA starter on
the `test` classpath would add a second `EventPublicationRepository`. The task runs on `check`, and its coverage counts
in the module's threshold. The `test` task excludes the nested classes of `AbstractArchitectureTestTest`: they violate
the rules on purpose and run only through the JUnit launcher ([ADR-0038](adr/0038-shared-architecture-test.md)).
