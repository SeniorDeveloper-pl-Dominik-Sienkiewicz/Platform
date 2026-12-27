# CONTEXT.md — Platform

Platform is the shared build, quality, version and frontend layer of the consumer repositories in
`scripts/consumers.txt`. It publishes versioned artifacts to GitHub Packages, and every consumer pins one release.
Configuration is never copied between repositories: change it here, release it, bump the pin in the consumer.

`AGENTS.md`, `CLAUDE.md` and `GEMINI.md` only refer to this file
([ADR-0039](docs/adr/0039-context-md-is-the-single-source.md)).

## Read before changing

| Before you change | Read |
|---|---|
| a version, a BOM, an override, a lockfile or verification metadata | [docs/versions.md](docs/versions.md), [ADR-0008](docs/adr/0008-overrides-are-a-last-resort.md), [ADR-0037](docs/adr/0037-platform-governs-the-frame.md) |
| what belongs to the frame (a new library or npm package) | [add a JVM library](docs/runbooks/add-jvm-library.md), [add a frontend dependency](docs/runbooks/add-frontend-dependency.md) |
| a convention plugin, a starter or the test fixtures | [docs/reference.md](docs/reference.md) |
| a gate, its message or its code | [docs/gates.md](docs/gates.md), [ADR-0027](docs/adr/0027-gate-codes-are-a-contract.md), [ADR-0019](docs/adr/0019-new-failure-modes-warn-first.md) |
| a reusable workflow, its inputs, secrets or permissions | [docs/reusable-workflows.md](docs/reusable-workflows.md) |
| a file with a copy or a generated counterpart, `platform-bump`, an upgrade migration, `scripts/` or a workflow of Platform's own | [docs/maintaining.md](docs/maintaining.md) |
| a file under `templates/` | [templates/README.md](templates/README.md) |
| a release, its number or its notes | [RELEASING.md](RELEASING.md), [ADR-0002](docs/adr/0002-release-and-versioning-contract.md) |
| a scanner, an accepted finding or image signing | [docs/security-scanning.md](docs/security-scanning.md) |
| the agent resource profile | [docs/agent-profile.md](docs/agent-profile.md), [ADR-0010](docs/adr/0010-agent-resource-profile.md) |
| an architectural decision | [docs/adr/](docs/adr/README.md) |

## Commands

| Task | Command |
|---|---|
| Format and lint `gradle/test-fixtures` or a starter | `cd gradle/<module> && ./gradlew format lint` |
| Format and check the convention plugins, which have no `lint` task | `cd gradle/build-logic && ./gradlew spotlessApply spotlessCheck` |
| One test of the convention plugins | `cd gradle/build-logic && ./gradlew test --tests '*PlatformVersionsTest'` |
| Lint the frontend workspace | `cd frontend && pnpm lint && pnpm typecheck` |
| One frontend test file | `cd frontend/packages/versions && node --test test/self-canon.test.mjs` |
| Check scripts and workflows | `shellcheck -x --severity=warning <script>`, `actionlint` |
| Check documentation | `python3 scripts/check-doc-links.py && bash scripts/docs-gen.sh --check && python3 scripts/check-agent-docs.py` |
| Try an unreleased change in a consumer | `./scripts/buildAndPublishLocal.sh` ([local development](docs/local-development.md)) |
| Build and start the sample consumer from an isolated repository | [run-app](.claude/skills/run-app/SKILL.md) |

Opt-in, only when asked: whole suites (`./gradlew test`, `./gradlew build`, `pnpm -r --if-present test`) and
`AI_AGENT=1 bash scripts/verify-modules.sh`, which builds every Maven module with TestKit and Docker-based tests.

## Layout

| Path | What it is |
|---|---|
| `gradle/build-logic/` | the convention plugins `seniordev.{java,quality,spring-modulith,nullness}-conventions` and the settings plugin `seniordev.settings-conventions` |
| `gradle/catalog/` | the published version catalog `pl.seniordeveloper:platform-catalog`, the single source of JVM versions |
| `gradle/bom/` | `pl.seniordeveloper:platform-bom` and `pl.seniordeveloper:platform-core-bom`: the Spring BOM imports, CVE floors and compatibility overrides |
| `gradle/test-fixtures/`, `gradle/observability-starter/`, `gradle/rate-limit-starter/` | the test fixtures and the observability and rate-limit Spring Boot starters |
| `gradle/canon-probe/` | an unpublished project that resolves the canon for the CVE scan |
| `gradle/maven-modules.txt` | the published Maven modules, in publication order |
| `frontend/packages/` | the npm packages; `versions/versions.json` is the single source of the frame's frontend versions |
| `ios/`, `android/` | the XcodeGen defaults, SwiftLint and Swift format rules, Android Lint policy and consumer check scripts |
| `.github/workflows/` | the reusable workflows consumers call, and Platform's own CI and release |
| `default.json`, `renovate.json` | the Renovate preset consumers extend, and Platform's own configuration on top of it |
| `templates/` | files consumers copy byte for byte |
| `scripts/` | maintenance, release and check scripts |
| `docs/` | maintained documentation; `docs/adr/` holds the decisions, `docs/runbooks/` the procedures |

## Hard rules

1. Every JVM library or plugin version of Platform's own modules lives in `gradle/catalog/libs.versions.toml`;
   the convention plugins read it through the generated `PlatformVersions`. A literal version in a convention
   plugin fails `PlatformVersionsTest`. A consumer's own libraries are not part of it
   ([ADR-0037](docs/adr/0037-platform-governs-the-frame.md)); a second consumer of a library triggers an ownership
   review, not an automatic catalog entry.
2. Every frontend dependency version of Platform's own workspace lives in `frontend/packages/versions/versions.json`,
   exact, overrides included; `self-canon.test.mjs` enforces it in Platform, and `platform-versions-check` holds
   the packages of the canon in consumers.
3. A convention plugin adds no business dependency (security, jOOQ, resilience4j, AI models); consumers declare those.
4. `seniordev.spring-modulith-conventions` does not apply the Spring Boot plugin.
5. SpotBugs stays report-only and outside `check` until both criteria of
   [ADR-0005](docs/adr/0005-spotbugs-report-only.md) hold: it reads the toolchain's class files, and every consumer's
   `spotbugsMain` passes with `ignoreFailures = false`.
6. Sonar lives in `seniordev.quality-conventions`, is opt-in through a project key and runs from the root project
   only; a consumer declares neither `org.sonarqube` nor a `sonar {}` block.
7. Overrides above a BOM and npm `overrides` are a last resort, each with its removal condition
   ([ADR-0008](docs/adr/0008-overrides-are-a-last-resort.md)).
8. After changing what a Platform module resolves, run `scripts/write-verification-metadata.sh`; the modules verify
   their dependencies strictly.
9. Everything is in English, gate messages included; only code and workflow comments are in Polish.
10. Never commit credentials (`gpr.key`, tokens).

## Before a hand-off

- The gate is the formatter and linter of what you touched, plus the documentation check above for any Markdown,
  workflow input or npm package description. It runs no tests, so name the suites that did not run.
- After a change to a convention plugin, the catalog, a BOM or a starter, follow
  [run-app](.claude/skills/run-app/SKILL.md): the sample consumer must build and start.
- Commit locally and report that the work is ready; push only when the owner asks to finish.
- A bug fix starts with a regression test, and an existing test changes only with the owner's approval. Add a test only
  for a rule or a named cost of failure ([what deserves a test](docs/engineering-with-agents.md#what-deserves-a-test)).
- A change a consumer must act on carries a `Consumer-Action: <what to do>` trailer in the commit that causes it.
  Omit the trailer when there is nothing to do. Add nothing under `## [Unreleased]` in `CHANGELOG.md`: `release.sh`
  refuses entries there and composes the section from the commits.
- Start a branch with `scripts/worktree-new.sh <type> <description>`; the owner integrates it with
  `./scripts/merge.sh <branch> "<conventional commit message>"` and releases with `./scripts/release.sh`.
- Concepts, plans and analyses go to the ignored `docs/concepts/`.

## The block consumers get

`platform-bump` writes the block below into every consumer's root `CONTEXT.md`, or into `AGENTS.md` where that file
does not exist, with `{{VERSION}}` filled in as the release it bumps to
(`frontend/packages/versions/bin/sync-agents-block.py`). Its source is `templates/agents/platform-block.md`; this copy
must stay identical.

<!-- BEGIN platform-agents v{{VERSION}} (managed by platform-bump; edits inside these markers are replaced) -->

## Platform rules for agents (Platform {{VERSION}})

For a repository that pins [SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform) {{VERSION}}.
The full rule sheet of that release: https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/v{{VERSION}}/docs/consumer-agents.md
Read the shared stack in the release's [JVM catalog](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/v{{VERSION}}/gradle/catalog/libs.versions.toml) and [frontend canon](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/v{{VERSION}}/frontend/packages/versions/versions.json).

- Platform owns the frame: Java, Gradle, the Spring BOMs, the libraries in `libs` and the frontend canon. Never
  give a frame library another version; `platformDependencyCheck` and `platform-versions-check` fail the build
  (Java and Gradle come from the toolchain and the wrapper).
- A library the frame does not know belongs to this repository: Gradle `appLibs` (`backend/gradle/app.versions.toml`),
  frontend an exact version in `package.json`. A library a Spring or Platform BOM manages takes no version.
- Gate failures carry a code such as `[PLAT-DEP-002]` with a link; follow the fix it names.
- Rate-limit login, registration, one-time codes and costly endpoints with the opt-in, in-memory
  `libs.platform.rate.limit.starter` (per instance; rules and examples in the release's
  [reference](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/v{{VERSION}}/docs/reference.md#rate-limit-starter-incubating)).
- Run Gradle through `AI_AGENT=1 bash scripts/agent-gradle.sh <tasks>`. The default gate is `lint` and `format`;
  run tests only when asked.
- Write the test before the code: run only that test (`--tests <Class>`) to see it red in its assertion, then
  green; run whole suites only when asked. A bug fix starts with a test that reproduces it, in one `fix:` commit.
- Test a business rule, calculation, boundary or what a user can do; test a technical concern only with a named cost
  of failure (security, data loss, money, concurrency, an external contract, a bug that happened). Never test styling,
  the text of source or configuration files, framework wiring, getters, plain forwarding or the same generic 400 on
  every endpoint. One rule has one test, at the lowest level that proves it; a change without a rule needs no new test.
- Size the process to the risk: a local fix needs its test; a new dependency, integration, migration or API change
  needs a short spec the owner approves before the code (module boundaries, new dependencies, rejected options and
  exact boundary values, such as "from 50" or "above 50").
- Never remove, disable or loosen a test to make a change pass; `PLAT-TEST-001` reports it on the pull request. The
  pull request maps each requirement to the test that proves it.
- Test an unreleased Platform change only with `-PplatformRepository` (Decision 6), never with a copied config.
- Pin reusable workflows to exact tags. `verify-image.yml` supports the independent `@deploy-vX.Y.Z` channel;
  other workflows use `@vX.Y.Z`. Never use `@v1` or `secrets: inherit`.
- Hand a branch off with `scripts/merge.sh <branch> '<conventional commit message>'`; never merge into `main`.
- Keep concepts, plans and analyses in the ignored `docs/concepts/`. Add no AI attribution to commits or pull requests.

<!-- END platform-agents -->
