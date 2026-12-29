# ADR-0036: Application images are signed keyless, and only after the scan gates

## Status

Accepted — 2026-11-09

Partly superseded (2026-11-20): the SSH deploy that this decision names (the `deploy` job and its use of the migrate
and `eval-worker` images) was removed from `deploy.yml` in 1.13.0. Signing the scanned application images holds.

## Context

A cluster that Argo CD keeps in sync ([ADR-0035](0035-promotion-by-commit-for-argo-cd.md)) should admit only images
that `deploy.yml` built and scanned. Kyverno `verifyImages` can enforce that, given a signature it can check. The
scan cannot enforce it alone, because `build-push` pushes each image before Grype scans it: an image that the gate
rejects is already in GHCR, and a hand-edited tag in the GitOps repository would deploy it.

GitHub artifact attestations (`actions/attest`, as `release.yml` uses them, [ADR-0017](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0017-artifact-attestations-and-consumer-verification.md))
are not available to the consumers that promote. The signature is made in the calling repository, and in a private
repository GitHub offers attestations only on GitHub Enterprise Cloud. Azimuth and Training are private repositories
of a personal account.

## Decision

- With `scan-images: true`, `build-push` resolves each scanned tag to its digest once. Grype and Trivy scan that
  digest as two gates with the same threshold, `scan-severity`, and only findings that have a fix.
- A separate `sign` job signs exactly those digests with cosign keyless, through the public Sigstore instance. It
  needs `build-push`, so it signs nothing unless both gates passed. A signature therefore means that `deploy.yml`
  built the image for the named repository and both gates passed it.
- The public record is accepted. A key pair kept as a secret in every consumer would publish nothing, but its
  holder would be any workflow of that repository rather than `deploy.yml`, and the key would need storing and
  rotating. The owner chose keyless knowing what the logs keep.
- Only `sign` holds `id-token: write`. It checks nothing out and runs no code of the repository, so dependency code
  in the build never gets the signing identity. It refuses any reference that is not a digest of this application's
  backend or frontend image.
- Trivy runs in `build-push`, next to Grype, rather than in a job of its own. `build-push` already runs dependency
  code with `packages: write`, so a separate job would protect nothing that matters here. It would also change the
  condition of the `deploy` job.

## Consequences

- A caller of `deploy.yml` grants `id-token: write`. GitHub checks the permissions of every job in a called workflow
  before the run starts, so this applies even with `scan-images: false`. It is a contract change and a MINOR.
- Fulcio's certificate transparency log and Rekor record every signature, publicly and permanently, even for a
  private repository. They keep the calling repository and owner with their IDs and visibility, the calling
  workflow and its ref, the branch, the commit SHA, the trigger, the run URL with its ID, and Platform's workflow
  ref. The image's name, tag and content are not recorded, and no secret is. The names of the consumers are
  already public in `scripts/consumers.txt`. The full list is in
  [security-scanning.md](../security-scanning.md#signed-images).
- A finding accepted in `.grype.yaml` also needs an entry in `.trivyignore.yaml`, or Trivy fails the run.
- cosign 3 stores the signature as a Sigstore bundle, attached to the image as an OCI referrer, not as a
  `sha256-<digest>.sig` tag. The cluster's policy must use a verifier that reads such bundles, such as Kyverno's
  `ImageValidatingPolicy` from 1.19.2.
- The migration and `eval-worker` images are neither scanned nor signed. Only the SSH deploy uses them, and it
  verifies no signature. (Amended 2026-11-27, below.)
- `promote.yml` pins `deploy.yml` at a release commit, so promotions are signed only after that pin moves to a
  release with this change. Its callers then grant `id-token: write` as well.

## Revisit when

The consumers become public, or move to a plan with artifact attestations in private repositories. A GitHub
attestation would then sign the same digests without a public Rekor entry for a private repository.
The record in the public logs becomes unacceptable for a consumer. Signing would then move to a key pair, or to
GitHub attestations once the plan allows them.

## Amended (2026-11-27)

With the SSH deploy gone, a direct caller of `deploy.yml` with `scan-images: true` still pushed the migration and
`eval-worker` images unscanned and unsigned. They now enter the same chain in a warn phase
([ADR-0019](0019-new-failure-modes-warn-first.md)), because the documentation had excluded them from the gates:
`build-push` resolves their digests, Grype and Trivy scan them with `scan-severity`, a finding or an unresolved
digest leaves a `PLAT-SCA-001 (warn phase)` warning, and `sign` signs each of them only when both scans passed. A
signature therefore keeps its meaning. A later MINOR makes these scans gates. `promote.yml` passes
`has-migrate: false` and builds no worker, so promotion is not affected.

## Amended (2026-12-02)

An application can ship more than a backend and a frontend: SkillSprintPlus adds a Node service. `deploy.yml` gains
the input `service-images`, a list of directories at the repository root, each built as `<app-name>-<dir>` and
tagged with the version of its `package.json`. These are production images, so they join the gated chain rather
than the warn phase of the migration and `eval-worker` images: `build-push` resolves each to a digest that must
exist, Grype (the CLI of the same `anchore/scan-action` pin, in a loop, because the number of images depends on the
input) and Trivy gate it with `scan-severity` and only fixable findings, and `sign` signs it with the backend and the
frontend. The rule above that `sign` refuses anything but this application's backend or frontend digest now reads:
anything but a digest of this application's backend, frontend or listed service image. The default, empty, leaves
every existing caller unchanged. `promote.yml` gains the matching input only after its `deploy.yml` pin moves to a
release with this change ([ADR-0035](0035-promotion-by-commit-for-argo-cd.md)).

## Amended (2026-12-02, image-only)

A repository can hold no Gradle backend and no frontend at all: the Guardrails AI server is a Python image built from
a `Dockerfile`, and no official image of it exists. Its image must still be built, gated and signed by this workflow,
because the cluster admits the owner's images only with a signature whose certificate names
`Platform/.github/workflows/deploy.yml@<SHA>` and the calling repository; a workflow of its own in that repository
would sign with another identity. `deploy.yml` therefore gains the input `image-only`: one image
`<app-name>`, without a suffix, built from `<image-directory>/Dockerfile` and tagged with the `X.Y.Z` in
`<image-directory>/VERSION`, a file any language can keep. The `versions` job validates the directory and the
version and refuses the inputs of the other images (`single-image`, `service-images`, `has-worker`, `has-migrate`)
instead of ignoring them. The build gets no Platform package secret and runs no JDK or Gradle. The image takes the
backend's place in the chain above: `build-push` resolves it to a digest that must exist, Grype and Trivy gate it
with `scan-severity` and only fixable findings, and `sign` signs it in the same job, so the certificate identity is
unchanged. The rule that `sign` refuses anything but a digest of this application's images now also admits the
`image-only` digest, and only in that mode. The default, `false`, leaves every existing caller unchanged.
`promote.yml` gains the matching input only after its `deploy.yml` pin moves to a release with this change
([ADR-0035](0035-promotion-by-commit-for-argo-cd.md)).
