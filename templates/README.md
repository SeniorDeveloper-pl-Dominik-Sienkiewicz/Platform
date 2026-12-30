# templates — canonical shared files (source of truth)

Files that **cannot** be distributed through a registry, because each repository keeps its own
copy, but that have one source of truth here. To change one: edit it here, then sync it to the
consumer repositories.

The files a consumer keeps byte for byte are listed in [`manifest.json`](manifest.json). The
**Generated** column marks what `scripts/new-consumer.sh` writes into a new repository (frontend files with
`--frontend next`). The
`platform-templates-check` bin of `@seniordeveloper-pl-dominik-sienkiewicz/versions` compares a repository's copies with
the canon of its pinned release and prints `DRIFT` or `MISSING` with the `curl` command that restores
each file; `platform-bump` runs it after every bump. It only reports and always exits 0. Run it by
hand from the repository root with `frontend/node_modules/.bin/platform-templates-check`.

| File | Purpose | Copy to | Generated |
|---|---|---|---|
| `jvm/java-library/`, `jvm/spring-app/` | minimal projects that consume the published plugins and catalog; built by Gradle TestKit. `java-library` carries the Gradle wrapper, and Platform's CI runs the reusable `backend-ci.yml` on it. `spring-app` has two Spring Modulith modules joined by one event; `gradle/test-fixtures` compiles its main sources in a unit test that keeps the Mermaid diagram of the root README current. Their `.gitignore` is the rules of `gitignore/root.gitignore` followed by `gitignore/backend.gitignore` | the root of a new repository; see [consuming.md](../docs/consuming.md) | yes |
| `agent-gradle.sh` | opt-in worker limits with `AI_AGENT=1/true`, and machine-wide slots (`AI_AGENT_TEST_SLOTS`, default 3) for runs of `test`, `integrationTest`, `check` or `build` across separate invocations; runs `./gradlew` from the root, or `backend/gradlew` from `backend/` when the root has no wrapper | `<repo>/scripts/agent-gradle.sh` | yes |
| `agents/platform-block.md` | the managed `platform-agents` block: the Platform rules for coding agents, with `{{VERSION}}` filled in; `platform-bump` writes it between its markers, leaving the rest of the file alone | inside `<repo>/CONTEXT.md` when it exists, otherwise `<repo>/AGENTS.md`, managed by `platform-bump` | — |
| `.editorconfig` | consistent IDE style (Java: 2 spaces like google-java-format; Kotlin/`*.kts`: tabs) | the root of every repository | yes |
| `.sdkmanrc` | the local JDK that runs Gradle, through SDKMAN (`sdk env`) | the root of every repository | yes |
| `npmrc` | GitHub Packages registry and token lines for `@seniordeveloper-pl-dominik-sienkiewicz/*` | `<repo>/frontend/.npmrc` | yes |
| `gitignore/root.gitignore` | OS, IDE, env files, logs | `<repo>/.gitignore` | yes |
| `gitignore/backend.gitignore` | Java and Gradle, IntelliJ (`/out/`, `out/production`, `out/test`; never a hexagonal `adapter/out` package) and Buildship (`bin/`) output | `<repo>/backend/.gitignore` | yes |
| `gitignore/frontend.gitignore` | Next.js, Node, Playwright | `<repo>/frontend/.gitignore` | yes |
| `Dockerfile.backend` | runtime-only image on `eclipse-temurin:27-jre`, built in layers from the `bootJar` (one image layer per Boot layer, optional JDK AOT cache), with a liveness `HEALTHCHECK` that needs no curl and `JAVA_TOOL_OPTIONS` sized from the container limit ([consuming.md](../docs/consuming.md#runtime-image)); the runtime image policy is in [`../docs/versions.md`](../docs/versions.md) | `<repo>/backend/Dockerfile` | — |
| `Dockerfile.frontend` | Next.js standalone image on `node:26-slim`: `npm ci --ignore-scripts` with the token as the BuildKit secret `github_token` only, a non-root runner and `server.js`; needs the standalone output of `frontend/next.config.ts` | `<repo>/frontend/Dockerfile` | yes |
| `frontend/next.config.ts` | `output: "standalone"`, which `Dockerfile.frontend` copies | `<repo>/frontend/next.config.ts` | yes |
| `platform-bump.sh` | **stub** that runs the `platform-bump` bin of `@seniordeveloper-pl-dominik-sienkiewicz/versions` (`frontend/node_modules/.bin`); the bump logic lives in the npm package, so the stub cannot drift. Needs `@seniordeveloper-pl-dominik-sienkiewicz/versions` 2.0.0 or newer | `<repo>/scripts/platform-bump.sh` | yes |
| `bump-version.sh` | bumps the application version (`backend`/`frontend`) and creates a Liquibase changeset (`db new-migration`); not the same as `platform-bump.sh` | `<repo>/scripts/bump-version.sh` | — |
| `db/liquibase/modulith-event-publication.yaml` | the Spring Modulith `event_publication` table for `spring-modulith-starter-jpa` or `spring-modulith-starter-jdbc`, as a Liquibase changeset; Platform's CI validates it against the JPA entity and runs the JDBC registry on it ([consuming.md](../docs/consuming.md#database-migrations)) | `<repo>/backend/src/main/resources/db/changelog/changes/NNNN-modulith-event-publication.yaml`, included in the master | — |
| `db/migrate/` | opt-in [PostgreSQL migration job and previous-backend contract](../docs/consuming.md#one-shot-postgresql-migrations) with Flyway and a verified standalone image classpath | `<repo>/backend/migrate/` | — |
| `db/flyway/V__modulith_event_publication.sql` | the same table as a Flyway migration | `<repo>/backend/src/main/resources/db/migration/V<n>__modulith_event_publication.sql` | — |
| `merge.sh` | integration of a feature branch the agent has already synchronized: the agent merges the current target into the branch, resolves conflicts, re-runs the checks, pushes and runs `--dry-run` from the primary checkout before the handoff, so the owner's run passes the first time. Requires a Conventional Commit merge message; refuses on a dirty primary checkout, on irreplaceable ignored files in the source worktree (regenerable ignored output goes with the worktree: build and tool caches, `DerivedData/`, `next-env.d.ts`, `.jqwik-database`; after a look inside also `.build/` next to a `Package.swift`, `.swiftpm/` next to one while it holds only the state Xcode writes, and `X.xcodeproj/` next to an XcodeGen `project.yml` named `X` without breakpoints or personal schemes), on `origin/<target>` ahead or diverged, on a branch that does not contain the target's tip (ask the agent to sync it), on a failed or unfinished GitHub check of the branch's tip (read with `gh`; a warning when there is none or it cannot be read) and on a parallel run; merges with `--no-ff`, removes the worktree and deletes the branch only if its tip did not move. Options: `--into`, `--dry-run`, `--offline`, `--ignore-ci`, `--discard-worktree-changes`. Ends with a green `✓` or a red `✗` (`NO_COLOR` disables colour, `FORCE_COLOR` forces it outside a terminal) | `<repo>/scripts/merge.sh` | yes |
| `worktree-new.sh` | starts a feature branch in its own worktree: `<type>/<description>-YYYY-MM-DD` (local date, `-2`… on a collision) in `.worktrees/` from the latest `origin/main`, with `/.worktrees/` in `.git/info/exclude`; the start of the lifecycle `merge.sh` ends | `<repo>/scripts/worktree-new.sh` | yes |
| `worktree-status.sh` | every worktree under `.worktrees/` with its branch, commits ahead and behind the base, uncommitted files and whether `merge.sh` can take it | `<repo>/scripts/worktree-status.sh` | yes |
| `grype.yaml` | accepted Grype findings, each with an expiry, a tracking link and a reason ([docs/security-scanning.md](../docs/security-scanning.md)) | `<repo>/.grype.yaml` | — |
| `manifest.json` | the copies `platform-templates-check` compares, each `source` here with its `target` in a consumer; `optional` files are compared only where the repository has them | not copied | — |
| `github/CODEOWNERS` | the default owner of the whole repository | `<repo>/.github/CODEOWNERS` | — |
| `github/pull_request_template.md` | pull request description template (purpose and checklist) | `<repo>/.github/pull_request_template.md` | — |
| `github/workflows/platform-bump.yml` | the weekly caller of the reusable `platform-bump.yml` (Mondays at 06:00 UTC and `workflow_dispatch`); set its tag to the repository's Platform pin once, and every bump moves it ([docs/reusable-workflows.md](../docs/reusable-workflows.md#platform-bumpyml)) | `<repo>/.github/workflows/platform-bump.yml` | — |

Platform uses the canonical `templates/merge.sh`, `worktree-new.sh` and `worktree-status.sh` through thin
delegates in `scripts/` ([`scripts/merge.sh`](../scripts/merge.sh)), so its own copies of the helpers cannot drift from the canon.

CI (reusable workflows), versions (catalog), quality (convention plugins), the linter config, the
frontend packages and the Renovate preset are distributed automatically (artifacts and `extends`),
so they are not here.

Project concepts, feature proposals, plans, and audits belong in local
`docs/concepts/`. The root Git ignore templates exclude that directory;
maintained technical documentation elsewhere under `docs/` stays versioned.
