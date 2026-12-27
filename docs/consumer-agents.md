# Platform rules for agents in consumer repositories

The rule sheet the `platform-agents` block of a consumer's root `CONTEXT.md` (or `AGENTS.md`) links at the pinned tag. It covers what an
agent needs to change a consumer without breaking a Platform gate; the procedures are in [runbooks](runbooks/).

## Versions

- Platform owns the frame: Java, Gradle, the Spring BOMs, the libraries in `libs` and the frontend canon. Their
  versions are never overridden ([gates](gates.md)).
- JVM: declare a library of the frame through the catalog, `implementation(libs.jspecify)`. A dependency the Platform
  BOMs manage (Spring Boot starters, Jackson, JUnit) has no version at all. `./gradlew platformDependencyCheck` fails
  on an inline version of either, on a version that differs from the canon and on a `version(...)` override in
  `backend/settings.gradle.kts`.
- A library the frame does not know belongs to this repository: Gradle `appLibs` (`backend/gradle/app.versions.toml`,
  [consuming](consuming.md#libraries-your-application-owns)), frontend an exact version in `frontend/package.json`.
  A second repository using it triggers an [ownership review](adr/0037-platform-governs-the-frame.md).
  If the review justifies a shared version, [add a JVM library](runbooks/add-jvm-library.md) or
  [add a frontend dependency](runbooks/add-frontend-dependency.md).
- Frontend: a package of the canon is exact and equal to the canon of the installed `@seniordeveloper-pl-dominik-sienkiewicz/versions`,
  `overrides` included; `npx --no platform-versions-check --fix` rewrites that drift offline and leaves your own packages
  alone.
- An override above a BOM or a transitive pin is a last resort with its removal condition
  ([ADR-0008](adr/0008-overrides-are-a-last-resort.md)); a CVE in a transitive npm package is fixed first with
  `npm update <package> --package-lock-only`.

## Commands

| Task | Command |
|---|---|
| Gradle in agent mode | `AI_AGENT=1 bash scripts/agent-gradle.sh <tasks>` ([agent profile](agent-profile.md)) |
| Formatter and linters, no tests | `./gradlew lint`, `./gradlew format` |
| Diagnose the setup | `frontend/node_modules/.bin/platform-doctor --gradle` |
| Bump Platform | `scripts/platform-bump.sh [X.Y.Z]`, with `--report` for the impact on this repository |
| Hand a branch off | `scripts/merge.sh <branch> '<conventional commit message>'` |

Run whole suites only when asked; `lint` and `format` are the default gate. Checkstyle `[WARN]` lines about method
length, complexity or parameters never fail the build; simplify a method your change pushed over a limit, split it only
along a real boundary, and leave the others. A failure carries a code such as `[PLAT-DEP-002]`; its section in [gates.md](gates.md) names the fix.

## Rules

- New behaviour and bug fixes are written test-first: the test comes before the code, and red and then green are
  observed by running only that test (`AI_AGENT=1 bash scripts/agent-gradle.sh test --tests <Class>`); red counts
  only as a failed assertion, never as a compile or setup error. A bug fix starts with a regression test that
  reproduces it and stays in the suite. One commit per behaviour keeps the branch green, and its body names the
  test that was red and why ([build a feature test-first](runbooks/tdd-feature.md),
  [fix a bug test-first](runbooks/tdd-bugfix.md)).
- A test protects a business rule, or a technical concern with a named cost of failure. Styling, source text,
  framework wiring, plain forwarding and repeated generic validation get none
  ([what deserves a test](engineering-with-agents.md#what-deserves-a-test)).
- The process follows the risk. A local fix needs its regression test and nothing more. A new dependency, integration,
  migration or API change starts with a short spec the owner approves before the code: the module boundaries it
  touches, the new dependencies, the rejected options and why, and exact boundary values ("from 50" and "above 50"
  are different rules). The pull request then maps each requirement to the test that proves it.
- A test is never removed, disabled or loosened to make a change pass. The pull request warns about each case with
  [PLAT-TEST-001](gates.md#plat-test-001); a changed expectation needs an approved change of behaviour.
- Reusable workflows are called at an exact `@vX.Y.Z`, which `scripts/platform-bump.sh` moves.
  `verify-image.yml` also supports the independently pinned `@deploy-vX.Y.Z` channel. Never use `@v1` and
  never `secrets: inherit`. Grant each workflow the permissions [reusable-workflows.md](reusable-workflows.md) lists.
- An unreleased Platform change is tested only through `-PplatformRepository`
  ([test an unreleased change](runbooks/test-unreleased-change.md)).
- Tag Testcontainers tests `integration` (`@IntegrationTest`, `@PostgresIntegrationTest`); `test` must not need
  Docker ([ADR-0009](adr/0009-integration-tag-is-a-contract.md)).
- Do not edit the files consumers copy from `templates/` by hand; `platform-templates-check` reports drift and the
  fix is a fresh copy.
- Do not edit inside the `platform-agents` markers. The block carries the rules of the pinned release, and the next
  bump replaces it. `platform-bump` keeps it in root `CONTEXT.md` when that file exists, otherwise in root
  `AGENTS.md`. Write project rules outside the markers; a root `CLAUDE.md` imports the file that holds the block
  (`@CONTEXT.md` or `@AGENTS.md`). Remove any legacy `platform-agents-backend` or `platform-agents-frontend` blocks from
  `backend/` or `frontend/` ([bump a consumer](runbooks/bump-consumer.md)).
- Keep concepts, plans and analyses in the ignored `docs/concepts/`; add no AI attribution to commits or pull
  requests.

## Procedures

- [Bump a consumer](runbooks/bump-consumer.md)
- [Add a JVM library](runbooks/add-jvm-library.md)
- [Add a frontend dependency](runbooks/add-frontend-dependency.md)
- [Test an unreleased Platform change](runbooks/test-unreleased-change.md)
- [Promote an incubating artifact](runbooks/promote-incubating-artifact.md)
- [Build a feature test-first](runbooks/tdd-feature.md)
- [Fix a bug test-first](runbooks/tdd-bugfix.md)
- [Model a domain with DDD](runbooks/ddd-modeling.md)
- [Cut a Platform release](runbooks/cut-release.md) (Platform maintainers)
