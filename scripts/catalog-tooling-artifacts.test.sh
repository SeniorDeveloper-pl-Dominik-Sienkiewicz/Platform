#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

python3 - <<'PY'
import sys
import tomllib
import xml.etree.ElementTree as ET
from pathlib import Path

gradle = Path("gradle")
with (gradle / "catalog/libs.versions.toml").open("rb") as catalog:
    versions = tomllib.load(catalog)["versions"]

checkstyle = ("com.puppycrawl.tools", "checkstyle", versions["checkstyle"])
formatter = ("com.google.googlejavaformat", "google-java-format", versions["googleJavaFormat"])
formatter_parent = (formatter[0], "google-java-format-parent", formatter[2])
namespace = {"v": "https://schema.gradle.org/dependency-verification"}
problems = []
for module in ("build-logic", "test-fixtures", "observability-starter"):
    directory = gradle / module
    locks = {line.split("=")[0] for line in (directory / "gradle.lockfile").read_text().splitlines()}
    for coordinate in (checkstyle, formatter) if module == "build-logic" else (checkstyle,):
        if ":".join(coordinate) not in locks:
            problems.append(f"{module}: missing lock for {':'.join(coordinate)}")

    metadata = ET.parse(directory / "gradle/verification-metadata.xml")
    for group, name, version in (checkstyle, formatter, formatter_parent):
        component = metadata.find(
            f".//v:component[@group='{group}'][@name='{name}'][@version='{version}']", namespace
        )
        files = (f"{name}-{version}.pom",)
        if name != "google-java-format-parent":
            files += (f"{name}-{version}.jar",)
        for file in files:
            if component is None or component.find(f"v:artifact[@name='{file}']/v:sha256", namespace) is None:
                problems.append(f"{module}: missing verification checksum for {file}")

if problems:
    sys.exit("\n".join(problems))
print("OK: the catalog tooling versions have dependency locks and verification checksums")
PY
