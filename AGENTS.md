# AGENTS.md — Platform

Tool-neutral guidance for coding agents working **in this repository**. Platform is the shared build,
quality, version and frontend layer of the consumer repositories in `scripts/consumers.txt`; it publishes
versioned artifacts to GitHub Packages, and consumers pin one release. `CLAUDE.md` holds the same rules in
Polish with the maintainer's detail; the block at the end is what `platform-bump` writes into every
consumer's `AGENTS.md`.

## Layout

| Path | What it is |
|---|---|
| `gradle/build-logic/` | the convention plugins `seniordev.{java,quality,spring-modulith,nullness}-conventions` and the settings plugin `seniordev.settings-conventions` |
| `gradle/catalog/` | the published version catalog `pl.seniordeveloper:platform-catalog`, the single source of JVM versions |
| `gradle/bom/` | `pl.seniordeveloper:platform-bom` and `pl.seniordeveloper:platform-core-bom`: the Spring BOM imports, CVE floors and compatibility overrides |
| `gradle/test-fixtures/`, `gradle/observability-starter/`, `gradle/rate-limit-starter/` | the test fixtures and the observability and rate-limit Spring Boot starters |
| `frontend/packages/` | the npm packages; `versions/versions.json` is the single source of the frame's frontend versions |
| `ios/`, `android/` | the XcodeGen defaults, SwiftLint and Swift format rules, Android Lint policy and consumer check scripts |
| `.github/workflows/` | the reusable workflows consumers call, and Platform's own CI and release |
| `templates/` | files consumers copy byte for byte |
| `docs/` | maintained documentation; `docs/adr/` holds the decisions, `docs/runbooks/` the procedures |

## Hard rules

1. Every JVM library or plugin version of Platform's own modules lives in `gradle/catalog/libs.versions.toml`;
   the convention plugins read it through the generated `PlatformVersions`. A literal version in a convention
   plugin fails `PlatformVersionsTest`. A consumer's own libraries are not part of it
   ([ADR-0037](docs/adr/0037-platform-governs-the-frame.md)).
2. Every frontend dependency version of Platform's own workspace lives in `frontend/packages/versions/versions.json`,
   exact, overrides included; `self-canon.test.mjs` enforces it in Platform, and `platform-versions-check` holds
   the packages of the canon in consumers.
3. A convention plugin adds no business dependency (security, jOOQ, AI models); consumers declare those.
4. `seniordev.spring-modulith-conventions` does not apply the Spring Boot plugin.
5. SpotBugs stays report-only and outside `check` until both criteria of `docs/adr/0005-spotbugs-report-only.md` hold.
6. Sonar lives in `seniordev.quality-conventions` and runs from the root project only.
7. Overrides above a BOM are a last resort, each with its removal condition (`docs/adr/0008-overrides-are-a-last-resort.md`).
8. After changing what a Platform module resolves, run `scripts/write-verification-metadata.sh`.
9. Language: Polish only in `CLAUDE.md` and in code and workflow comments; everything else in English.

## Working here

- Platform maintenance commands live in `scripts/`.
- Gate: `./gradlew lint` and `./gradlew format` in the module you touched, `shellcheck` and `actionlint`
  for scripts and workflows; tests only when asked. A gate failure names its code (`docs/gates.md`).
- Every bug fix starts with a regression test; an existing test changes only with the owner's approval. Add a test
  only for a rule or a named cost of failure ([what deserves a test](docs/engineering-with-agents.md#what-deserves-a-test)).
- Releases: run `./scripts/release.sh` on a clean, synchronized `main`. Use `./scripts/release.sh "<conventional commit>" X.Y.Z` for an explicit version. See
  `RELEASING.md` and `docs/runbooks/cut-release.md`.
- Work in a worktree under `.worktrees/` on `<type>/<description>-YYYY-MM-DD`; the owner integrates with
  `./scripts/merge.sh <branch> "<conventional commit message>"`.
- New concepts, plans and analyses go to the ignored `docs/concepts/`.

## The block consumers get

`platform-bump` writes the block below into the `AGENTS.md` of every consumer, with `{{VERSION}}` filled in as the
release it bumps to (`frontend/packages/versions/bin/sync-agents-block.py`). Its source is
`templates/agents/platform-block.md`; this copy must stay identical.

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
