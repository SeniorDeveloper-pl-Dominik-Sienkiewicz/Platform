import assert from "node:assert/strict";
import { readFileSync, realpathSync } from "node:fs";
import test from "node:test";
import { pathToFileURL } from "node:url";

const renovateEntryPoint = pathToFileURL(realpathSync(process.argv[2]));
const { applyPackageRules } = await import(new URL("./util/package-rules/index.js", renovateEntryPoint));
const preset = JSON.parse(readFileSync(new URL("../default.json", import.meta.url), "utf8"));
const config = JSON.parse(readFileSync(new URL("../renovate.json", import.meta.url), "utf8"));

test("Renovate keeps the Android runner pinned and still updates other workflow dependencies", async () => {
  const androidRunner = {
    enabled: true,
    manager: "github-actions",
    packageFile: ".github/workflows/android-ci.yml",
    depType: "github-runner",
    datasource: "github-runners",
    depName: "ubuntu",
    packageName: "ubuntu",
    currentValue: "24.04",
    updateType: "major",
    newValue: "26.04",
    packageRules: [...preset.packageRules, ...config.packageRules],
  };

  assert.equal((await applyPackageRules(androidRunner)).enabled, false, "Ubuntu 26.04 must wait for actionlint support");
  assert.equal((await applyPackageRules({ ...androidRunner, packageFile: ".github/workflows/deploy.yml" })).enabled, true);

  const androidCheckout = {
    ...androidRunner,
    depType: "action",
    datasource: "github-tags",
    depName: "actions/checkout",
    packageName: "actions/checkout",
    currentValue: "v7.0.1",
    newValue: "v8.0.0",
  };
  assert.equal((await applyPackageRules(androidCheckout)).enabled, true);
});
