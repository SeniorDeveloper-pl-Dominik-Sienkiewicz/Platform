# Engineering with coding agents

Platform and its consumers are built with AI coding agents: the owner sets the architecture, writes the
specifications, defines the gates CI enforces and reviews every change. This page describes the operating
model behind that sentence, and where each rule is enforced rather than merely asked for.

## One task, one worktree, one branch

Every change starts in its own worktree under `.worktrees/`, on a branch named
`<type>/<description>-YYYY-MM-DD` cut from the latest `origin/main`
([`worktree-new.sh`](../templates/worktree-new.sh)). Agents never commit to `main`, `release` or a
`release/**` branch; the owner integrates with [`merge.sh`](../templates/merge.sh), which refuses on
uncommitted work, irreplaceable ignored files, a stale `origin/main`, a branch the agent has not synchronized with `main`, a branch whose GitHub checks failed or are unfinished, a protected source or a second run in
parallel, and removes only the worktree and the branch it merged. [`worktree-status.sh`](../templates/worktree-status.sh)
shows which worktrees are ready. Rulesets keep `main` from being deleted or force-pushed and release tags
from moving ([RELEASING.md](../RELEASING.md#repository-settings)).

## A machine shared by many agents

Gradle, the JVM, Spring's test context cache and Vitest all size themselves for a machine they own, and
parallel agents multiply that. With `AI_AGENT=1`, the conventions and presets cap workers, forks, heaps and
cached contexts ([ADR-0010](adr/0010-agent-resource-profile.md)); [`agent-gradle.sh`](../templates/agent-gradle.sh)
lets only a few test runs proceed at once across separate Gradle invocations. Every limit has a knob, listed in [agent-profile.md](agent-profile.md).

## Gates instead of instructions

An agent learns a rule fastest from a gate that fails with the fix:

- versions: `platformDependencyCheck` in Gradle and `platform-versions-check` in npm, each naming the alias
  or canon entry to use ([versions.md](versions.md));
- formatting and lint: Spotless, Checkstyle and ESLint run on every change, and a rule is fixed in the code,
  never weakened or suppressed without the owner's approval;
- contracts: the reusable workflow caller contract, the OpenAPI drift test and breaking-change gate
  ([api-contracts.md](api-contracts.md)), and the release contract in `release.sh`;
- diagnosis: `platform-doctor` names each broken precondition with an ID and a fix.

## Regression test first

Every bug fix starts with a test that reproduces the bug and would fail on the unfixed code, then the
smallest fix. An existing test is never weakened or deleted to make a build pass; when a contract really
changes, the owner approves the change to its test. Three gates check the tests themselves: `red-proof` runs the test
of each `fix:` commit against the code it fixes, `test-weakening` reports removed, changed and disabled tests on
the pull request, and the scheduled [`mutation.yml`](reusable-workflows.md#mutationyml) shows the changes of the
domain no test notices. The [incident notes](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/tree/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/notes) show the pattern: each
names the guard that now prevents the problem from coming back.

## What deserves a test

Test-first does not mean a test for every class, method or line. A test pays for itself only when it fails because
something that matters broke, so name the rule before writing it.

| Write a test for | Do not write a test for |
|---|---|
| a business rule, calculation, threshold, boundary value or state transition | CSS classes, colours, layout, DOM structure, wording that carries no rule |
| what a user sees or can do because of that rule | the text or structure of source, configuration or documentation, when a compiler, linter, schema or architecture rule can hold it |
| security, privacy, data loss, money, concurrency | the framework, the language or a constant: wiring, getters, records, annotations, internal null guards |
| the contract with an external system, a database or a published API | plain forwarding: a mock returns a value and the test expects it back |
| a bug that happened | the same generic failure on every endpoint; prove it once, where the shared handling lives |

One rule has one test, at the lowest level that can prove it. A higher level covers only what the lower one cannot,
such as the wiring of the main path. Cases that differ only in data are one parameterized test. A missed coverage
threshold is a reason to find the untested rule, not to add tests that execute lines. A change without such a rule
(a rename, styling, a dependency bump) needs no new test.

In a library such as Platform the published behaviour is the business rule: what a gate accepts and refuses, what a
script writes, what a plugin configures for a consumer.

These rules govern new tests. Existing ones are removed only with the owner's approval, as a change of its own.

## Human review and a clean history

The owner reviews every change before it reaches `main`, and decisions with real trade-offs are put to the
owner with options and a recommendation, then recorded ([ADRs](adr/README.md)). Commits and pull requests
carry no AI attribution: the history describes the change, not the tool that typed it.
