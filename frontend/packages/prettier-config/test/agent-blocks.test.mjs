import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import * as prettier from "prettier";

const config = createRequire(import.meta.url)("@seniordeveloper-pl-dominik-sienkiewicz/prettier-config");
const root = fileURLToPath(new URL("../../../../", import.meta.url));
const versions = join(root, "frontend/packages/versions");

test("the managed Platform guidance passes prettier --check", async () => {
  const dir = mkdtempSync(join(tmpdir(), "agent-block-"));
  try {
    const agents = join(dir, "AGENTS.md");
    execFileSync("python3", [
      join(versions, "bin/sync-agents-block.py"),
      join(root, "templates/agents/platform-block.md"),
      "9.9.9",
      agents,
    ]);
    const rendered = readFileSync(agents, "utf8");
    const formatted = await prettier.format(rendered, { ...config, parser: "markdown" });

    assert.equal(rendered, formatted);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
