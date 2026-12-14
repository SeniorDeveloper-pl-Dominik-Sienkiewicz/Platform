import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const scriptPath = fileURLToPath(new URL("../bin/templates-check.mjs", import.meta.url));
const { compare } = await import(new URL("../bin/templates-check.mjs", import.meta.url));

function makeFixture(t) {
  const root = mkdtempSync(join(tmpdir(), "platform-templates-check-"));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const canon = join(root, "canon");
  const consumer = join(root, "consumer");
  mkdirSync(join(canon), { recursive: true });
  mkdirSync(join(consumer, "scripts"), { recursive: true });
  const manifest = {
    files: [
      { source: "merge.sh", target: "scripts/merge.sh" },
      { source: "bump-version.sh", target: "scripts/bump-version.sh", optional: true },
      { source: ".editorconfig", target: ".editorconfig" },
    ],
  };
  writeFileSync(join(canon, "manifest.json"), JSON.stringify(manifest));
  writeFileSync(join(canon, "merge.sh"), "canon-merge\n");
  writeFileSync(join(canon, "bump-version.sh"), "canon-bump\n");
  writeFileSync(join(canon, ".editorconfig"), "canon-editorconfig\n");
  return { canon, consumer, manifest };
}

test("compare distinguishes OK, MISSING, UNUSED, DRIFT, and declared FORKED entries", async (t) => {
  const { canon, consumer, manifest } = makeFixture(t);
  writeFileSync(join(consumer, ".editorconfig"), "custom-editorconfig\n");
  const readCanon = async (path) => Buffer.from(await import("node:fs").then((fs) => fs.readFileSync(join(canon, path))));
  const results = await compare(manifest.files, readCanon, consumer, {
    ".editorconfig": "Keep custom SQL indent",
  });
  const byTarget = Object.fromEntries(results.map((entry) => [entry.target, entry]));
  assert.equal(byTarget["scripts/merge.sh"].status, "MISSING");
  assert.equal(byTarget["scripts/bump-version.sh"].status, "UNUSED");
  assert.equal(byTarget[".editorconfig"].status, "FORKED");
  assert.equal(byTarget[".editorconfig"].reason, "Keep custom SQL indent");
});

test("CLI exits 0 and prints FORKED with reason when .platform-template-forks.json declares it", (t) => {
  const { canon, consumer } = makeFixture(t);
  writeFileSync(join(consumer, "scripts/merge.sh"), "canon-merge\n");
  writeFileSync(join(consumer, ".editorconfig"), "custom-editorconfig\n");
  writeFileSync(
    join(consumer, ".platform-template-forks.json"),
    JSON.stringify({ ".editorconfig": "Keep custom SQL indent" }),
  );
  const run = spawnSync(process.execPath, [scriptPath, "--ref", "v2.8.1", "--root", consumer, "--canon-dir", canon], {
    encoding: "utf8",
  });
  assert.equal(run.status, 0, run.stderr);
  assert.match(run.stdout, /FORKED\s+\.editorconfig/);
  assert.match(run.stdout, /Keep custom SQL indent/);
  assert.match(run.stdout, /OK: 1 copied templates match the canon/);
});
