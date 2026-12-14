# Add a frontend dependency

**Preconditions:** the package is needed by a consumer frontend and has no entry in the canon.

**Decide first: frame or application.** The canon holds the frame only; a package outside it belongs to the
application ([ADR-0037](../adr/0037-platform-governs-the-frame.md)).

- Application-owned: add the package to `frontend/package.json` at an exact version,
  run `npm install --package-lock-only` and `npx --no platform-versions-check`. The app manages its own overrides.
- Shared version: review on second use. Follow the steps below when the ADR-0037 review identifies a reason to
  coordinate versions and package peer dependencies or the shared Renovate preset leave that need unmet.

In Platform:

1. Add `"<package>": "<exact version>"` to `frontend/packages/versions/versions.json`.
2. Run the package tests in `frontend/packages/versions` (`npm test`) when asked, and note the entry in
   `CHANGELOG.md`; then release ([cut a release](cut-release.md)).

In the consumer:

3. `scripts/platform-bump.sh X.Y.Z` to that release.
4. Add the package to `frontend/package.json` at exactly the canon version, then `npm install --package-lock-only`.
5. Run `npx --no platform-versions-check`.

**Done when:** `npx --no platform-versions-check` prints "platform-versions-check: OK".
