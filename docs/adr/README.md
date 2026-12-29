# Architecture decision records — Platform

Decisions taken for this repository, in MADR-lite format: `Status` / `Context` / `Decision`
/ `Consequences`, plus `Revisit when` for decisions tied to a condition that will change.
Every settled decision of the maintainer's backlog has an ADR; Decision 23 was a fix to
`AbstractFlywayMigrationTest`, recorded in the CHANGELOG instead:

| Decisions | ADR |
| --- | --- |
| 1, 7, 29 (public showcase, incubating artifacts, GitHub Packages) | [0021](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0021-public-showcase-and-incubating-artifacts.md) |
| 2, 4, 31; Conventional merge messages | [0002](0002-release-and-versioning-contract.md) |
| 3, 5, 27 (exact pins, the bump channel, template drift) | [0014](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0014-exact-pins-moved-by-platform-bump.md) |
| 6 (unreleased changes through `platformRepository`) | [0003](0003-local-platform-resolution.md) |
| 8 (language) | [0022](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0022-english-except-claude-md-and-comments.md), [0039](0039-context-md-is-the-single-source.md) |
| 9 (rulesets) | [0015](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0015-rulesets-protect-main-and-release-tags.md) |
| 10 (configuration cache) | [0023](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0023-configuration-cache-is-supported.md) |
| 11, 12, 13 (roadmap toolkit) | [0024](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0024-roadmap-toolkit-is-experimental.md) |
| 14, 15, 26 (self-scanning) | [0025](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0025-platform-scans-itself.md) |
| 16 (production deploy gate) | [0016](0016-production-deploys-from-the-release-branch.md) |
| 18 (overrides above a BOM) | [0008](0008-overrides-are-a-last-resort.md) |
| 19 (pnpm and npm) | [0006](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0006-pnpm-in-platform-npm-in-consumers.md) |
| 20, 21 (Platform's own npm dependencies, `strict`) | [0026](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0026-platform-follows-its-frontend-canon.md) |
| 22, 34 (catalog entries, `PlatformVersions`) | [0020](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0020-convention-versions-come-from-the-catalog.md) |
| 24, 28 (Sonar for multi-module consumers and for Platform) | [0012](0012-platform-scans-itself-in-sonarqube-cloud.md) |
| 25 (attestations) | [0017](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0017-artifact-attestations-and-consumer-verification.md) |
| 30 (contract-first OpenAPI) | [0011](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0011-contract-first-openapi.md) |
| 32, 35 (local adoption report and canary) | [0018](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0018-private-consumer-data-stays-local.md) |
| 33 (warn first) | [0019](0019-new-failure-modes-warn-first.md) |
| 36 (platform-bom) | [0013](0013-catalog-for-aliases-bom-for-constraints.md) |
| 37 (Prometheus) | [0033](0033-prometheus-is-opt-in.md) |
| Gate codes, agent guidance, support window, quarantine, docs site, nullness, toolchain override (2026-10-19) | [0027](0027-gate-codes-are-a-contract.md), [0028](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0028-agent-guidance-beside-claude-md.md) (partly superseded by [0039](0039-context-md-is-the-single-source.md)), [0029](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0029-support-window.md), [0030](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0030-quarantine-with-a-deadline.md), [0031](0031-docs-site-with-zensical.md), [0032](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0032-nullness-checking-is-opt-in.md), [0004](0004-consumer-toolchain-jdk-27.md) (carried over by [0034](0034-one-jdk-27-for-gradle-build-logic-and-toolchain.md)) |

The table below is generated from the ADR headers by `scripts/docs-gen.sh`; CI fails when it is stale.

<!-- docs-gen:adr-index -->
| # | Decision | Status |
| --- | --- | --- |
| [0002](0002-release-and-versioning-contract.md) | Release and versioning contract | Accepted |
| [0003](0003-local-platform-resolution.md) | Local platform resolution through an explicit platformRepository | Accepted |
| [0004](0004-consumer-toolchain-jdk-27.md) | Consumers compile for non-LTS JDK 27 while Gradle and build-logic run on JDK 25 | Superseded |
| [0005](0005-spotbugs-report-only.md) | SpotBugs stays report-only until a measurable exit criterion is met | Accepted |
| [0008](0008-overrides-are-a-last-resort.md) | Overrides above the Boot BOM and npm overrides are a last resort, each with a removal condition | Accepted |
| [0009](0009-integration-tag-is-a-contract.md) | Test taxonomy — the `integration` JUnit tag is a public contract | Accepted |
| [0010](0010-agent-resource-profile.md) | Opt-in agent resource profile via AI_AGENT | Accepted |
| [0012](0012-platform-scans-itself-in-sonarqube-cloud.md) | Platform's own Java modules are analysed in SonarQube Cloud like a consumer | Superseded |
| [0013](0013-catalog-for-aliases-bom-for-constraints.md) | The catalog carries aliases and versions, platform-bom carries constraints | Accepted |
| [0016](0016-production-deploys-from-the-release-branch.md) | Production deploys run only from the release branch, with rollback by dispatch | Superseded |
| [0019](0019-new-failure-modes-warn-first.md) | A new failure mode warns first and fails in a later MINOR | Accepted |
| [0027](0027-gate-codes-are-a-contract.md) | Gate codes are a public contract | Accepted |
| [0031](0031-docs-site-with-zensical.md) | A documentation site built with Zensical, deployed when the owner enables Pages | Superseded |
| [0033](0033-prometheus-is-opt-in.md) | Prometheus is opt-in in the observability starter | Accepted |
| [0034](0034-one-jdk-27-for-gradle-build-logic-and-toolchain.md) | One JDK 27 runs Gradle, compiles build-logic and is the consumer toolchain | Accepted |
| [0035](0035-promotion-by-commit-for-argo-cd.md) | Promotion by commit replaces SSH deploy for a cluster managed by Argo CD | Accepted |
| [0036](0036-images-signed-keyless-after-the-gates.md) | Application images are signed keyless, and only after the scan gates | Accepted |
| [0037](0037-platform-governs-the-frame.md) | Platform governs the frame, and consumers own the rest | Accepted |
| [0038](0038-shared-architecture-test.md) | One shared architecture test with a hexagonal canon | Accepted |
| [0039](0039-context-md-is-the-single-source.md) | CONTEXT.md is the single source of agent instructions | Accepted |
<!-- /docs-gen -->

## Archived decisions

- [0001](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0001-platform-single-source-and-latest-version-rule.md)
- [0006](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0006-pnpm-in-platform-npm-in-consumers.md)
- [0007](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0007-public-naming.md)
- [0011](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0011-contract-first-openapi.md)
- [0014](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0014-exact-pins-moved-by-platform-bump.md)
- [0015](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0015-rulesets-protect-main-and-release-tags.md)
- [0017](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0017-artifact-attestations-and-consumer-verification.md)
- [0018](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0018-private-consumer-data-stays-local.md)
- [0020](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0020-convention-versions-come-from-the-catalog.md)
- [0021](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0021-public-showcase-and-incubating-artifacts.md)
- [0022](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0022-english-except-claude-md-and-comments.md)
- [0023](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0023-configuration-cache-is-supported.md)
- [0024](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0024-roadmap-toolkit-is-experimental.md)
- [0025](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0025-platform-scans-itself.md)
- [0026](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0026-platform-follows-its-frontend-canon.md)
- [0028](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0028-agent-guidance-beside-claude-md.md)
- [0029](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0029-support-window.md)
- [0030](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0030-quarantine-with-a-deadline.md)
- [0032](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0032-nullness-checking-is-opt-in.md)
