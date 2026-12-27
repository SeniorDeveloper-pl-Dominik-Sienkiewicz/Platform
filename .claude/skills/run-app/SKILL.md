---
name: run-app
description: Check an unreleased Platform change on a running consumer - publish the Maven modules to an isolated local repository, build the sample Spring application with them and start it. Use before handing off a change to a convention plugin, the catalog, a BOM or a starter, and when asked to run or try Platform.
---

# Run Platform: a consumer that builds and starts

Platform has no application of its own. Its equivalent of "the app starts" is a consumer that resolves the unreleased
modules, passes `lint` and boots. This run takes about a minute, needs no credentials for Platform's own artifacts and
leaves `~/.m2` alone.

It does not cover the npm packages, the reusable workflows, the iOS and Android rules or a real consumer's code. Name
the ones your change touches in the report.

## 1. Publish to an isolated repository

Run from the root of your worktree, in one shell. The order is that of `gradle/maven-modules.txt`; when that file
gains a module, add it here.

```bash
set -euo pipefail
root=$PWD
work=$(mktemp -d "${TMPDIR:-/tmp}/platform-run.XXXXXX")
publish() { (cd "$root/gradle/$1" && ./gradlew publishToMavenLocal -Dmaven.repo.local="$work/m2" -q </dev/null); }
for module in build-logic catalog bom test-fixtures observability-starter rate-limit-starter; do publish "$module"; done
echo "$work"
```

Do not use `scripts/buildAndPublishLocal.sh` for this check: it writes the released version number into the shared
`~/.m2`, where another build can pick it up.

## 2. Build the sample consumer

`<work>` is the directory printed above.

```bash
cp -R templates/jvm/spring-app <work>/consumer
cp gradle/catalog/gradlew <work>/consumer/
mkdir -p <work>/consumer/gradle/wrapper
cp gradle/catalog/gradle/wrapper/* <work>/consumer/gradle/wrapper/
cd <work>/consumer && ./gradlew bootJar lint -PplatformRepository=file://<work>/m2
```

Expect `BUILD SUCCESSFUL`, with `platformDependencyCheck` and `platformPinCheck` reporting OK. To exercise a starter
or a rule your change adds, add its dependency or a violating class to the copy, never to `templates/`.

## 3. Start it

As a background task:

```bash
java -jar <work>/consumer/build/libs/spring-app-0.1.0-SNAPSHOT.jar --server.port=18082 --server.address=127.0.0.1
```

Expect `Started Application`. The sample has no endpoint, so `http://127.0.0.1:18082/` answers 404, which proves that
the web server is up. If the port is taken, choose another; never stop a process you did not start.

## 4. A real consumer

For a change that can break existing code, build a consumer worktree with
`-PplatformRepository=file://<work>/m2`. Its dependency verification may refuse the local bytes, as
[local development](../../../docs/local-development.md) explains; that refusal is not a defect of the change. Never
edit the consumer's verification metadata to get past it.

## 5. Stop and report

Stop the background task and delete the `<work>` directory you created. Report the commit, the modules published, the
consumer built, what you saw and what this run did not cover.

If a command here no longer works, correct this file in the same change.
