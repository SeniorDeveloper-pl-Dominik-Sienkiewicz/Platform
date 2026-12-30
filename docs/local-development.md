# Building and publishing locally

## Bootstrap

The frontend requires Node.js ≥ 22.22.2 and the pnpm version pinned in
[`frontend/package.json`](../frontend/package.json). Platform builds its frontend on Node 26.

```bash
# Gradle — publish every module of gradle/maven-modules.txt to the local Maven repository
# (a smoke test that needs no registry):
./scripts/buildAndPublishLocal.sh --skip-frontend

# Frontend:
cd frontend && pnpm install
```

## GitHub Packages credentials

For Gradle, in `~/.gradle/gradle.properties` — not in the repository:

```properties
gpr.user=<github-login>
gpr.key=<PAT with read:packages / write:packages>
gpr.owner=seniordeveloper-pl-dominik-sienkiewicz
gpr.repo=Platform
```

For GitHub Packages npm authentication, put the token reference in the trusted `~/.npmrc`.

```properties
//npm.pkg.github.com/:_authToken=${GITHUB_TOKEN}
```

> For GitHub Packages npm the scope (`@seniordeveloper-pl-dominik-sienkiewicz`) must equal the repository
> owner, lowercased. A different owner means changing the scope in the packages and in
> `.npmrc`.

## Local-first: building without GitHub

The rule is: **locally, consume what was built locally, explicitly; after a push and on CI,
consume the published artifacts.** `-PplatformRepository` is the only official way to test an
unreleased Platform change on a consumer ([ADR-0003](adr/0003-local-platform-resolution.md));
no convention reads the local Maven repository implicitly.

| Layer | Locally, without GitHub | CI / after push |
|---|---|---|
| Gradle (plugins + catalog) | Run `./scripts/buildAndPublishLocal.sh`, then build the consumer with `-PplatformVersion=<version> -PplatformRepository=file://$HOME/.m2/repository`; the explicit local repository comes first | GitHub Packages uses `GITHUB_ACTOR` / `GITHUB_TOKEN` |
| npm (frontend packages) | `npm install --no-save <absolute path>/Platform/frontend/packages/<name>` installs the live local source without touching `package.json` | dependencies resolve from the registry at the exact Platform version |

To check only that the sample consumer builds and starts, without writing to `~/.m2`, follow
[run-app](../.claude/skills/run-app/SKILL.md).

```bash
# Once, in the platform — publishes the Gradle modules to ~/.m2/repository and installs the frontend:
./scripts/buildAndPublishLocal.sh                  # (--skip-frontend / --help)

# In a consuming backend (it prints this command with the version filled in):
./gradlew build -PplatformVersion=<version> -PplatformRepository=file://$HOME/.m2/repository

# In a consuming frontend; `npm ci` restores the registry versions afterwards:
npm install --no-save <absolute path>/Platform/frontend/packages/<name>
```

> This needs a consumer on Platform 1.5.31 or newer whose `pluginManagement` contains the
> `platformRepository` line of [`templates/jvm/spring-app/settings.gradle.kts`](../templates/jvm/spring-app/settings.gradle.kts);
> otherwise plugins still resolve from GitHub Packages. A missing local artifact may still need
> remote access.

`buildAndPublishLocal.sh` publishes under the version in `gradle.properties`, which is normally already
released. On a real consumer the local artifacts then share coordinates with the published ones: Gradle may
use whichever copy it resolves first, the consumer's dependency verification metadata holds the checksums of the
published bytes and fails on the local ones, and literal pins in the consumer are not rewritten. Treat such a
build as a local experiment, and verify the change on the consumer again after the release and its
`platform-bump`.
