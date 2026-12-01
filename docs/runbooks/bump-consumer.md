# Bump a consumer

**Preconditions:** a clean working tree, a classic token with `read:packages` (`gpr.key` in
`~/.gradle/gradle.properties`, or `GITHUB_TOKEN`), JDK 27 for Gradle (from 1.8.0; JDK 25 for earlier pins).

1. Preview the impact: `scripts/platform-bump.sh --dry-run --report`.
2. Read the release notes and the "Consumer action required" items it prints; apply each one.
3. Bump: `scripts/platform-bump.sh` (or `scripts/platform-bump.sh X.Y.Z` for a specific release). Without
   `frontend/`, the stub runs the bin of the release assets.
4. Run the gate: `AI_AGENT=1 bash scripts/agent-gradle.sh lint`, and in `frontend/` `npm ci` and
   `npx platform-versions-check`.
5. For template drift, run `frontend/node_modules/.bin/platform-templates-check` from the root after
   installing the target packages. In a backend-only project run the packaged `bin/templates-check.mjs`
   from the verified release assets using `node` with the repository as the working directory.
6. For a repository with legacy generated stack tables, move any project text out of those sections.
   Remove only each matched `platform-agents-backend` or `platform-agents-frontend` marker pair and
   the generated text inside it, including a backend block in root `AGENTS.md`. Keep the root
   `platform-agents` block and the repository's own instructions. Read versions from the application's
   manifests and the catalog of its pinned Platform release.
7. Commit the diff the bump left; it commits nothing itself.

**Done when:** `frontend/node_modules/.bin/platform-doctor --gradle` reports every PD check as OK, or, without a
frontend, `./gradlew platformDoctor` does.
