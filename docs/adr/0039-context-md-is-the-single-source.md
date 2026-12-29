# ADR-0039: CONTEXT.md is the single source of agent instructions

## Status

Accepted — 2026-12-23. Partly supersedes [ADR-0022](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0022-english-except-claude-md-and-comments.md) and
[ADR-0028](https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/adc97c98f3ef607b132367423ae8481c6d8b472b/docs/adr/0028-agent-guidance-beside-claude-md.md).

## Context

Platform kept two versions of its agent instructions: an English `AGENTS.md` and a full Polish `CLAUDE.md` with more
maintainer detail. Every rule had to be changed twice, in two languages, and the copies diverged: `CLAUDE.md` still
said that a library used by two repositories joins the frame after
[ADR-0037](0037-platform-governs-the-frame.md) had replaced that rule with an ownership review. Each coding agent also
looks for a file name of its own (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`), so content kept under one of those names
belongs to one tool.

## Decision

- `CONTEXT.md` is the only file with the content, in the root and in any directory that has agent instructions.
  `AGENTS.md`, `CLAUDE.md` and `GEMINI.md` stand beside it and only refer to it, so no tool needs configuration.
- `CONTEXT.md` is in English. The Polish `CLAUDE.md` is gone; Polish remains only in code and workflow comments.
- `CONTEXT.md` holds what every task needs. Maintainer detail lives in the document that owns the topic, or in
  [maintaining.md](../maintaining.md).
- `platform-bump` writes the managed `platform-agents` block into a consumer's root `CONTEXT.md` when that file
  exists, otherwise into `AGENTS.md`. It never writes two blocks: an old block left in `AGENTS.md` beside `CONTEXT.md`
  stays untouched, and the bump asks for its removal. Consumers move when they choose to, so no consumer action is
  required.

## Consequences

- A rule changes in one place, and `scripts/check-agent-docs.py` checks the commands and paths of `CONTEXT.md` and
  `docs/maintaining.md`.
- Known cost: Claude Code and Gemini CLI expand the import in their file, but Codex does not expand imports. A Codex
  agent reads the content only when it follows the sentence in `AGENTS.md` and opens `CONTEXT.md`. Nothing enforces
  that step.
- A consumer whose `platform-bump.yml` is still pinned to a release before this decision cannot push a bump that
  changes `CONTEXT.md`, because the allowed files belong to the pinned workflow. It bumps first and moves afterwards,
  or runs `scripts/platform-bump.sh` locally once ([bump a consumer](../runbooks/bump-consumer.md)).

## Revisit when

Codex expands imports in `AGENTS.md`, or the tools agree on one file name.
