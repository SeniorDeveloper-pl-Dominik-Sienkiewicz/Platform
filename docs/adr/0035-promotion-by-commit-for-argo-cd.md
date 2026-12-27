# ADR-0035: Promotion by commit replaces SSH deploy for a cluster managed by Argo CD

## Status

Accepted — 2026-11-05

Partly superseded (2026-11-20): `deploy.yml` lost its SSH deploy in 1.13.0, so the `ssh-deploy` input, the SSH path
and the callers that still deployed over SSH described below no longer exist. The decision to promote by commit holds.
Until 1.13.1 `promote.yml` keeps calling the `deploy.yml` of v1.10.1 with `ssh-deploy: false` (moved on
2026-11-27, see the update below).

## Context

`deploy.yml` builds and pushes images, then deploys them to one host over SSH
([ADR-0016](0016-production-deploys-from-the-release-branch.md)). A cluster that Argo CD keeps in sync with a Git
repository has no host to deploy to: the desired state is a commit, and a workflow that reaches into the cluster
would bypass the one place that records what runs. The consumers that still deploy over SSH must not change.

## Decision

- A consumer that targets such a cluster stops deploying over SSH and promotes instead: its release builds
  and scans the images, then commits the new image tags to the GitOps repository. Argo CD deploys the commit.
  Rolling back is reverting that commit.
- `promote.yml` is a reusable workflow that does both. Its `build` job calls `deploy.yml` with
  `ssh-deploy: false`, so building, scanning and pushing stay in one place and the SSH path is untouched:
  the input defaults to `true`, and with it nothing changes for existing callers. Its `promote` job writes the
  tags with `scripts/promote-image.sh`, taken from Platform at `platform-ref`.
- The commit is pushed with a GitHub App token that is limited to the GitOps repository and carries only
  `contents: write`, minted per run and revoked after it. The workflow passes its secrets explicitly and has no
  `concurrency` of its own, because the group of `deploy.yml` already serializes builds per application.

## Consequences

- The release workflow of a consumer no longer needs SSH secrets, `DEPLOY_PATH` or the `production` environment;
  it needs the App key as a repository secret, since environment secrets do not reach a reusable workflow
  without `secrets: inherit`. The key writes to the GitOps repository, and so indirectly to the cluster, which
  is why the caller must run it only from the release branch.
- There is no smoke test after the promotion: the runner cannot reach the cluster. Alerts and a manual check
  take its place.
- The build runs in a nested reusable workflow, called by its full reference at a commit. Version 1.8.9 used `./`,
  and its first real runs failed at startup with "workflow was not found": when a caller pins an annotated tag,
  GitHub looks a relative reference up at the tag object instead of its commit
  ([reported bug, no date for a fix](https://github.com/orgs/community/discussions/206746)). Platform's tags are
  annotated because they carry the changelog ([ADR-0002](0002-release-and-versioning-contract.md)).
- A change to `deploy.yml` reaches `promote.yml` only when that pin moves, in a later release; `RELEASING.md` has the
  step.
- Nothing is committed when the build fails. The App token and the push run in the own job of `promote.yml`, not in
  the nested call.

## Revisit when

The build moves out of `deploy.yml` into a workflow of its own that both `deploy.yml` and `promote.yml` call.
That is future work: it would change the SSH path, which has no tests that execute it, and would require
rewriting the tests that pin `deploy.yml`. Until then `promote.yml` wraps `deploy.yml`.

GitHub resolves a relative reference at the commit of an annotated tag. `promote.yml` can then return to `./`, and the
pin goes.

## Update (2026-11-27)

The pin stayed at v1.10.1 past 1.13.1, so promotions kept building with the `deploy.yml` of 1.10.1: none of the
later action bumps, registry changes or gate fixes reached the only production path. `promote.yml` now calls the
`deploy.yml` of v2.1.0 by the commit of that tag, without `ssh-deploy` and `platform-ref`, which that `deploy.yml`
no longer declares; `platform-ref` stays an input of `promote.yml`, whose `promote` job takes
`scripts/promote-image.sh` from it. The other inputs, the secrets and the `backend-tag` and `frontend-tag` outputs are
unchanged. `templates/tests/promote-workflow.test.sh` now fails on a pin older than v2.1.0, on a pin whose SHA is not
the commit of its tag when the tag is present, and on an input that the `deploy.yml` in the tree does not declare.

The certificate subject of a promoted image ends in the pinned commit, so the subject changes with the pin. A cluster
whose admission policy matches the documented `deploy.yml@` regular expression needs nothing; one that pins
`deploy.yml@d88288965f4377fbab95db2f850aa70a1d0a2d3f` must allow
`deploy.yml@1337c3f7db80b969d4462d9728c4c95bd03a5c47` before it promotes with the release that carries this pin.
Changes to `deploy.yml` after 2.1.0 reach promotions only after the next release and another pin move.

## Update (Platform 2.5.1)

Callers that set `service-images` use the `deploy.yml` commit from v2.5.0
(`ed968fa29674b4ea944ff06902fde2e69b0570a7`). The existing v2.1.0 pin and signer identity apply when
the input is empty. The promotion consumes `service-tags` only after the selected build succeeds.
It commits the requested service tags to `values-<directory>.yaml` alongside the primary tags in one GitOps commit.
A caller opting in must have values files for the services and allow the v2.5.0 signer if its admission
policy pins a specific SHA.

## Update — application-owned builds

A caller can own its runner and Docker build, then pass the digest of a runnable GHCR manifest
to [verify-image.yml](../reusable-workflows.md#verify-imageyml) at an exact `deploy-vX.Y.Z`.
The shared workflow scans and signs the manifest and optionally commits its digest to a values file.
The deployment tag changes independently of the Gradle and npm release. Existing promotions that
still use `promote.yml` continue on the tag-based GitOps path.

## Update (Platform 2.6.1)

Callers that set `image-only` build through a third job, `build-image`, which calls the `deploy.yml` commit of v2.6.0
(`280cb4ccb56c032c8995a6dd1305352e77a508a2`), the first one with that mode, and passes `image-directory` on. The
build needs no Platform package secret, so the job passes only `SNYK_TOKEN`. The promotion commits the `image-tag`
output to `values.yaml` under `values-dir`, whose `image.repository` must be `ghcr.io/<lowercase GHCR_OWNER>/<app-name>`
without a suffix, and refuses a tag that is not `X.Y.Z` before any values file changes. The `preflight` job refuses
`image-only` together with `single-image` or `service-images`. The v2.1.0 and v2.5.0 pins and their signer
identities are unchanged for every other caller. A caller opting in must allow the v2.6.0 signer if its admission
policy pins a specific SHA.

## Update (2026-12-04): image-only builds free the disk first

`build-image` now calls the `deploy.yml` commit of v2.7.1 (`d8d739206504e0b34f94ca08973e24c8b48cf945`) instead of
v2.6.0. Its `build-push` job first removes the toolchains a GitHub-hosted runner carries and the job does not use,
before the image is built: the v2.6.0 build of Guardrails, an image with PyTorch and its models, left 42 MB free, and
the Grype gate could not activate its vulnerability database. Inputs, secrets, outputs and job names are unchanged.
The signer of `image-only` images becomes `deploy.yml@d8d739206504e0b34f94ca08973e24c8b48cf945`, so an admission policy
that pins the v2.6.0 SHA must allow the new one; the `build` and `build-services` pins and their signers do not
change.

## Update (2026-12-20): one pin for every mode

The `build`, `build-services` and `build-image` jobs now call the `deploy.yml` commit of v2.12.1
(`3f3b5b621b0329665b1a34ecd5589e5fdaf3465f`) instead of v2.1.0, v2.5.0 and v2.7.1. That `deploy.yml` keeps the
BuildKit layer cache of each image in GHCR under the tag `buildcache` instead of the consumer's GitHub Actions cache,
where the layers pushed the Gradle and iOS caches out of the 10 GB limit, and frees the runner's disk in every mode.
The standard mode moves over sixteen changes to `deploy.yml` at once. The jobs keep the same permissions, and every
input and output `promote.yml` uses is still declared. Every promoted image is signed as
`deploy.yml@3f3b5b621b0329665b1a34ecd5589e5fdaf3465f`: a cluster that matches the documented regular expression
needs nothing, and one that pins an older SHA must allow this one first.

## Update (2026-12-24): the pin moves to v2.12.4

All three build jobs now call the `deploy.yml` commit of v2.12.4
(`830ae31442b6308f831ba61a4880349f6a4dc5d2`). The only change to `deploy.yml` since v2.12.1 removes the unused
toolchains and downloads the Grype and Trivy databases in the background while the images build; the scan gates wait for
both and keep their order and thresholds. Inputs, secrets, outputs, permissions and job names are unchanged. Every
promoted image is signed as `deploy.yml@830ae31442b6308f831ba61a4880349f6a4dc5d2`: a cluster that matches the
documented regular expression needs nothing, and one that pins an older SHA must allow this one first.
