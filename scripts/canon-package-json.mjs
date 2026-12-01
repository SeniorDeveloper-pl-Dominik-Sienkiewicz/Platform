#!/usr/bin/env node
// canon-package-json — package.json do skanu obu map wersji frontendu: konsumentów i samej Platformy.
// canon-cve-scan.yml rozwiązuje z niego lockfile, który sprawdza następnie Grype.
//
//   node scripts/canon-package-json.mjs <ścieżka/do/versions.json> > package.json
//
// Paczki @seniordeveloper-pl-dominik-sienkiewicz/* to piny platformy, nie wpisy kanonu, więc wypadają. `overrides` z referencją
// "$nazwa" daje każdemu wystąpieniu paczki z kanonu, także tranzytywnemu, wersję kanonu: skan odpowiada
// na pytanie, czy podatny jest SAM kanon, a nie przypadkowy stary rodzic.
import { readFileSync } from "node:fs";

const [canonPath] = process.argv.slice(2);
if (!canonPath) {
  console.error("Usage: node scripts/canon-package-json.mjs <versions.json>");
  process.exit(2);
}

const { versions: consumerVersions, platformVersions = {} } = JSON.parse(readFileSync(canonPath, "utf8"));
const versions = { ...consumerVersions, ...platformVersions };
const names = Object.keys(versions)
  .filter((name) => !name.startsWith("@seniordeveloper-pl-dominik-sienkiewicz/") && !name.startsWith("@dominiksienkiewicz/"))
  .sort();
const manifest = {
  name: "platform-canon-probe",
  version: "0.0.0",
  private: true,
  dependencies: Object.fromEntries(names.map((name) => [name, versions[name]])),
  overrides: Object.fromEntries(names.map((name) => [name, `$${name}`])),
};
process.stdout.write(`${JSON.stringify(manifest, null, 2)}\n`);
