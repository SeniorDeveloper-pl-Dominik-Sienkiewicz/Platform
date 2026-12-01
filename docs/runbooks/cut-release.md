# Cut a Platform release

Review and merge dependency PRs after CI passes on each prepared head. Cut a release for the
reviewed changes on `main` when they are ready to ship. For a security fix, release as soon as
the fix and CI are ready and include its CVE or GHSA IDs in the changelog.
[Daily dependency releases](../../RELEASING.md#daily-dependency-releases).

Release from a clean `main` that equals `origin/main`, with `gh` authenticated.
The helper requires a successful `ci.yml` push run for the exact `main` commit before it creates the release tag.
`scripts/release-notes.sh v<previous>..HEAD` shows the notes since the last tag.

1. Optional: to write the notes by hand, turn `## [Unreleased]` into `## [X.Y.Z] - YYYY-MM-DD` with a
   `### Consumer action required` section (`None.` when there is none), and merge that change the usual way.
   Without it, `release.sh` composes the section from the commits since the last tag.
2. Run `./scripts/release.sh` and review the proposed version and notes. The default is the next PATCH,
   or the next MINOR for recorded consumer actions. To choose a specific version, use
   `./scripts/release.sh "<conventional commit>" X.Y.Z`. Distribution changes require an explicit MAJOR.
3. Confirm the release. The helper commits the version files, any generated notes and the pending
   compatibility row. It pushes the release commit and annotated tag atomically.
   `release.yml` publishes after `ci.yml` is green on the tagged commit.

**Done when:** `release.yml` is green for the tag and the GitHub Release `vX.Y.Z` carries its assets.

If publication was interrupted, rerun the failed jobs for the same tag. If the tag has no release
run, verify its commit and notes, then dispatch the release workflow on that tag.
[Recovery and per-registry idempotency](../../RELEASING.md#idempotency-per-registry).
