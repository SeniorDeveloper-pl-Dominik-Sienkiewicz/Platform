// The Node major of frontend/.nvmrc is the one Node version Platform builds on and hands to consumers: every default,
// pinned setup-node step, the frontend Dockerfile, the scaffold and the doctor hint must name it (docs/versions.md).
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const repoDir = fileURLToPath(new URL("../../../..", import.meta.url));
const read = (path) => readFileSync(join(repoDir, path), "utf8");
const nodeMajor = read("frontend/.nvmrc").trim();
const workflowsDir = ".github/workflows";
const contracts = ["frontend/packages/versions/workflow-contract.txt", "templates/tests/fixtures/workflow-contract.txt"];

const matches = (path, pattern) => [...read(path).matchAll(pattern)].map((match) => `${path}: ${match[1]}`);
const expected = (paths) => paths.map((path) => `${path}: ${nodeMajor}`);

test("frontend/.nvmrc holds a bare Node major", () => {
  assert.match(nodeMajor, /^\d+$/);
});

test("node-version input defaults of the reusable workflows equal frontend/.nvmrc", () => {
  const paths = ["frontend-ci.yml", "platform-bump.yml"].map((name) => `${workflowsDir}/${name}`);
  const defaults = paths.flatMap((path) => matches(path, /\n {6}node-version:(?:\n {8}[^\n]*)*?\n {8}default: "([^"]+)"/g));
  assert.deepEqual(defaults, expected(paths));
});

test("the workflow contract snapshots record the frontend/.nvmrc default", () => {
  const found = contracts.flatMap((path) => matches(path, /^\S+ input node-version type=string default="([^"]*)"$/gm));
  assert.deepEqual(found, contracts.flatMap((path) => expected([path, path])));
});

test("every literal node-version in the workflows equals frontend/.nvmrc", () => {
  const drifted = readdirSync(join(repoDir, workflowsDir))
    .filter((name) => name.endsWith(".yml"))
    .flatMap((name) => matches(`${workflowsDir}/${name}`, /^\s+node-version: "([^"]+)"$/gm))
    .filter((entry) => !entry.endsWith(`: ${nodeMajor}`));
  assert.deepEqual(drifted, []);
});

test("the frontend Dockerfile template runs on the frontend/.nvmrc major", () => {
  const path = "templates/Dockerfile.frontend";
  const bases = matches(path, /^FROM node:(\d+)/gm);
  assert.ok(bases.length > 0, `${path} has no FROM node: line`);
  assert.deepEqual(bases, bases.map(() => `${path}: ${nodeMajor}`));
});

test("new-consumer.sh scaffolds frontend/.nvmrc with the Platform major", () => {
  const path = "scripts/new-consumer.sh";
  assert.deepEqual(matches(path, /echo (\S+) > "\$web\/\.nvmrc"/g), expected([path]));
});

test("platform-doctor tells consumers to install the frontend/.nvmrc major", () => {
  const path = "frontend/packages/versions/bin/platform-doctor.sh";
  const hints = matches(path, /install Node (\d+)/g);
  assert.ok(hints.length > 0, `${path} names no Node major to install`);
  assert.deepEqual(hints, hints.map(() => `${path}: ${nodeMajor}`));
});
