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
