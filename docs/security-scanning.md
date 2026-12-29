# Security scanning

Which scans the reusable workflows run, what fails a build, and how a consumer accepts a finding it
cannot fix yet. The caller side of each workflow is in [reusable-workflows.md](reusable-workflows.md).

## Gates

| Scan | Workflow | Fails on | Accepting a finding |
|---|---|---|---|
| Grype on the backend CycloneDX SBOM | `security-scan.yml` | severity at or above `severity-cutoff` (default `high`); with `only-fixed: true`, only findings that have a fix | `.grype.yaml` |
| Grype on `frontend/package-lock.json` | `security-scan.yml` | the same | `.grype.yaml` |
| Grype on the Platform canon (backend and frontend) | `canon-cve-scan.yml` | fixable HIGH or CRITICAL findings, or an exception with a missing, invalid or expired date | Platform's `.grype.yaml` |
| Grype on the pushed images, by digest | `deploy.yml` with `scan-images: true` | severity at or above `scan-severity`, fixable findings only | `.grype.yaml` |
| Trivy on the pushed images, by digest | `deploy.yml` with `scan-images: true` | the same; every image is scanned before the step fails | `.trivyignore.yaml` |
| Grype and Trivy on the legacy migration and `eval-worker` images | `deploy.yml` with `scan-images: true` and omitted `components` | warn phase ([ADR-0019](adr/0019-new-failure-modes-warn-first.md)), a finding leaves the image unsigned | `.grype.yaml`, `.trivyignore.yaml` |
| Grype and Trivy on every selected digest, including `database` | `deploy.yml` with `components` | either scanner fails or reports a fixable finding at or above the threshold | `.grype.yaml`, `.trivyignore.yaml` |
| Grype on published images | `container-scan.yml` | severity at or above `severity-cutoff`, fixable findings only by default | `only-fixed` and `severity-cutoff`; the job does not check the repository out, so `.grype.yaml` does not apply |
| Semgrep | `semgrep.yml` | findings of severity `CRITICAL`, `HIGH` or `ERROR`; `MEDIUM`, `WARNING`, `LOW` and `INFO` are listed and counted only | `# nosemgrep: <rule-id>` |
| Snyk | `container-scan.yml`, `deploy.yml` | never: advisory only | — |
| CodeQL (Platform only, not reusable) | `codeql.yml` | never: alerts go to Code scanning | dismiss the alert in Code scanning with a reason |

`deploy.yml` downloads the Grype and Trivy databases in the background while the images build, and waits for them
before the first gate. Trivy's Java DB is close to 1 GB compressed, so before Trivy runs the workflow prunes the
buildx cache and removes the Grype database. On a GitHub-hosted runner it also removes toolchains the job does not
use. The step logs the free space before and after, so check that log when Trivy reports "no space left on device".
Since 2.7.0 the first step of `build-push` starts removing those toolchains before any image is built, because a
large image can fill the disk during its own build. The removal runs in the background; the step that waits for
the databases also waits for it and logs the free space.

`only-fixed` differs on purpose. `container-scan.yml` defaults to `true`, because base images carry
HIGH OS findings without a fix that would keep it red forever. `security-scan.yml` defaults to
`false`: a dependency finding without a fix is still worth a decision, which the exception records.

## Accepting a finding

An accepted finding is a decision with an owner and an end date, not a silenced scanner.

1. Open an issue for the finding: what is affected, why it cannot be fixed now, and what would fix it.
2. Add an entry to `.grype.yaml` in the repository root, starting from
   [`templates/grype.yaml`](../templates/grype.yaml). The comment line right above the entry is
   mandatory:

   ```yaml
   ignore:
     # expires: 2026-12-31; tracking: https://github.com/OWNER/REPO/issues/123; reason: no fixed undici release yet
     - vulnerability: GHSA-xxxx-xxxx-xxxx
       package:
         name: undici
   ```

   Narrow the entry with `package` whenever the same ID could hit another package. Pick an expiry
   that forces a second look: weeks, not years.
3. When the date passes, `security-scan.yml` fails with the entry and its line. Fix the finding, or
   renew the entry with a new date and the outcome recorded in the issue. An entry without a date
   only produces a warning in `security-scan.yml`. Platform's canon scan requires a valid date for
   every exception. Both canon jobs accept it through the end of the stated date in UTC.
4. When the finding is in a pushed image, accept it for Trivy too, because both scanners gate
   `deploy.yml`. Add an entry to `.trivyignore.yaml` in the repository root, in Trivy's own format.
   Trivy honours `expired_at` itself: after that date the entry stops applying and the gate fails again.

   ```yaml
   vulnerabilities:
     - id: GHSA-xxxx-xxxx-xxxx
       expired_at: 2026-12-31
       statement: "tracking: https://github.com/OWNER/REPO/issues/123; reason: no fixed undici release yet"
   ```

   Narrow the entry with `paths` or `purls` whenever the same ID could hit another package.

OpenSSF Scorecard's Vulnerabilities check runs osv-scanner over every lockfile of the repository and
counts each advisory, fixed or not. Platform records an accepted advisory for it in an `osv-scanner.toml`
next to the lockfile, for example `frontend/osv-scanner.toml`: one
`[[IgnoredVulns]]` entry per ID with `ignoreUntil` and `reason`. osv-scanner stops honouring the entry
after that date, so the advisory counts again until it is fixed or renewed.

Semgrep findings follow the same convention: the comment line above `# nosemgrep: <rule-id>` carries
`expires`, `tracking` and `reason`. Name the rule ID: a bare `# nosemgrep` silences every rule on that
line. Nothing checks these dates automatically yet, so they are reviewed with the change that adds them.

## Signed images

With `scan-images: true`, `deploy.yml` signs every image it scanned, and only after both gates pass
([ADR-0036](adr/0036-images-signed-keyless-after-the-gates.md)). An image that a gate rejects is already in
GHCR, because the scan pulls it from there, but it stays unsigned. A cluster that admits only signed images
therefore never runs it.

- **Selective releases.** [The caller](reusable-workflows.md#selective-releases) pins the full Platform SHA.
  The isolated signer checks its GitHub OIDC workflow identity and verifies each signature against that
  exact workflow, the caller, release ref, push event and full release SHA. A signed annotation binds the
  repository, revision, component and version by SHA-256. A retry rechecks the signature and both scans.
  The `database` image goes through the blocking gates even though `has-migrate` is false.
- **When components are omitted.** The `build-push` job resolves the backend tag, and the frontend tag unless
  `single-image` is set, to a digest once. Grype and Trivy scan that digest, and the `sign` job signs the same
  digest. `build-push` passes `sign` only the digests, and `sign` adds `ghcr.io/<owner>/<app-name>` itself:
  GitHub drops a job output that contains a secret's value, and the owner's login is often a secret's value,
  for example `GPR_USER`. With `image-only`, the one image `ghcr.io/<owner>/<app-name>` built from a
  `Dockerfile` takes the backend's place: it is resolved, gated and signed the same way, and nothing else is
  built. The migration and `eval-worker` images (`has-migrate`, `has-worker`) are in a warn phase
  ([ADR-0019](adr/0019-new-failure-modes-warn-first.md)): Grype and Trivy scan them by digest with the same
  threshold, a finding leaves a `PLAT-SCA-001 (warn phase)` warning instead of failing the run, and `sign` signs
  each of them only when both scans passed. A later MINOR turns these scans into gates.
- **How.** cosign keyless, through the public Sigstore instance. Fulcio issues a short-lived certificate from
  the job's GitHub OIDC token, so no signing key exists. The signature is a Sigstore bundle, attached to the
  image in GHCR as an OCI referrer (cosign 3). Its in-toto statement names the image only by its digest.
- **What becomes public, permanently, with every signed release.** Fulcio's certificate transparency log and
  Sigstore's transparency log (Rekor) record the certificate and the signature, and neither can be deleted.
  This holds even when the calling repository and its GHCR packages are private. The certificate carries:
  - the calling repository and its owner, with their numeric IDs, and the repository's visibility at signing;
  - the calling workflow file, its name, its ref and the commit SHA it ran from;
  - the branch or tag of the run, its commit SHA and the event that started it;
  - the URL of the run, with its run ID and attempt;
  - Platform's `deploy.yml`, with the ref and commit SHA it was called at;
  - the runner environment (`github-hosted`) and the time of signing.

  The image's name, tag and content, the source code and every secret stay private. Signing is part of
  `scan-images: true` and has no switch of its own. A caller that must not publish this record does not set
  `scan-images` and runs its own scan instead.
- **Who signs.** Only the `sign` job holds `id-token: write`. It checks nothing out and runs no code of the
  repository, so dependency code that runs during the build cannot sign anything.
- **Identity.** The certificate names the reusable workflow, not the caller's:

  | Field | Value |
  |---|---|
  | Issuer | `https://token.actions.githubusercontent.com` |
  | Subject (SAN) | `https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/deploy.yml@<ref>`. Fulcio builds it from the token's `job_workflow_ref`, so `<ref>` is the ref that the `uses:` line names: a commit SHA when `promote.yml` calls `deploy.yml`, and `refs/tags/vX.Y.Z` for a direct caller pinned to a tag |
  | Source repository (`githubWorkflowRepository`, OID 1.3.6.1.4.1.57264.1.5) | the calling repository, for example `owner/myapp` |
  | Source ref (`githubWorkflowRef`, OID 1.3.6.1.4.1.57264.1.6) | the branch of the calling run, `refs/heads/release` for a promotion |
  | Trigger (`githubWorkflowTrigger`, OID 1.3.6.1.4.1.57264.1.2) | `push`, or `workflow_dispatch` for a manual run |
  | Predicate type of the signed statement | `https://sigstore.dev/cosign/sign/v1` |

A signature produced before the transfer records the original workflow owner
`DominikSienkiewicz/Platform`. Organization runs use the new subject and source repository.
For a rollout, pin the admission policy to the intended signer, caller and ref. Retain the old verified
identity for existing image digests while they are needed for rollback.

For an image signed after the transfer, verify its digest with the organization workflow identity:

```bash
cosign verify ghcr.io/owner/myapp-backend:1.2.3 \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/\.github/workflows/deploy\.yml@' \
  --certificate-github-workflow-repository owner/myapp
```

In a cluster, a Kyverno `ImageValidatingPolicy` checks the same identity with a cosign `keyless` attestor.
Use the `issuer` and `subjectRegExp` above in `identities`, and put `githubWorkflowRepository` and
`githubWorkflowRef` in `additionalExtensions`. Kyverno 1.19.2 reads cosign 3 bundles from the image's OCI
referrers. The packages in GHCR are private, so give the policy pull credentials in `spec.credentials`.


### Standalone image verification

[Verify and sign a GHCR image](reusable-workflows.md#verify-imageyml) takes a single image manifest
digest from the application build. Grype and Trivy must both succeed before the job signs that same
digest. The signature comes from `verify-image.yml`. During adoption, confirm the certificate's
workflow ref, caller repository and issuer against the intended Kyverno policy. Keep a verified
rollback reference and its signer available until the GitOps pilot proves rollback.

The independent deployment channel uses the certificate subject
`https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/verify-image.yml@refs/tags/deploy-vX.Y.Z`.
Allow the new exact ref for the intended caller repository before its first promotion. Keep the
existing identity during rollback testing. For promotion, the workflow uses its GitHub OIDC identity
to resolve its own workflow SHA before signing, then checks out the GitOps update script at that
SHA. Its separate promotion job receives the image only after signing succeeds.

## Platform's own frontend workspace

[`frontend/pnpm-workspace.yaml`](../frontend/pnpm-workspace.yaml) sets `trustPolicy: no-downgrade`: pnpm
refuses a package version with weaker trust evidence (trusted publisher, provenance) than a version of that
package published before it, and `pnpm install --frozen-lockfile` fails with `TRUST_DOWNGRADE`. pnpm compares
versions by publish date, so a backport of an older major published after the next major gained provenance
trips it too. Check that the flagged version is such a backport and not a takeover, then add the exact
`name@version` to `trustPolicyExclude` with the reason in a comment. `blockExoticSubdeps: true` keeps
transitive dependencies on the registry. `minimumReleaseAge` stays at the pnpm 11 default of one day,
non-strict, so Semgrep's `pnpm-minimum-release-age` finding, which asks for seven days, remains a log-only
advisory, as does `npm-missing-minimum-release-age` on `frontend/.npmrc`, from which pnpm reads only
registry and authentication settings.
