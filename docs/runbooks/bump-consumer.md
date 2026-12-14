# Bump a consumer

**Preconditions:** a clean working tree, a classic token with `read:packages` (`gpr.key` in
`~/.gradle/gradle.properties`, or `GITHUB_TOKEN`), JDK 27 for Gradle (from 1.8.0; JDK 25 for earlier pins).

1. Preview the impact: `scripts/platform-bump.sh --dry-run --report`.
2. Read the release notes and the "Consumer action required" items it prints; apply each one.
3. Bump: `scripts/platform-bump.sh` (or `scripts/platform-bump.sh X.Y.Z` for a specific release). Without
   `frontend/`, the stub runs the bin of the release assets.
4. Run the gate: `AI_AGENT=1 bash scripts/agent-gradle.sh lint`, and in `frontend/` `npm ci` and
   `npx --no platform-versions-check`.
5. For template drift, `platform-bump` runs `platform-templates-check` automatically and appends a
   `Template drift` section to its `--report` / bump PR body (always advisory, exit 0). You can also run
   `frontend/node_modules/.bin/platform-templates-check` from the root. To mark an intentional local
   modification as `FORKED` instead of `DRIFT`, declare its target path and reason in
   `.platform-template-forks.json` at the repository root (for example `{ ".editorconfig": "Keep custom SQL indent" }`).
6. For a repository with legacy generated stack tables, move any project text out of those sections.
   Remove only each matched `platform-agents-backend` or `platform-agents-frontend` marker pair and
   the generated text inside it, including a backend block in root `AGENTS.md`. Keep the root
   `platform-agents` block and the repository's own instructions. Read versions from the application's
   manifests and the catalog of its pinned Platform release.
7. Commit the diff the bump left; it commits nothing itself.

**Done when:** `frontend/node_modules/.bin/platform-doctor --gradle` reports every PD check as OK, or, without a
frontend, `./gradlew platformDoctor` does.
