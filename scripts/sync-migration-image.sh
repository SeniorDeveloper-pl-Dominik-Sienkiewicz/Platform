#!/usr/bin/env bash
# Obraz migracji pobiera wyłącznie JAR-y z zatwierdzonymi sumami i wersjami z grafu testów platformy.
set -euo pipefail
cd "$(dirname "$0")"
python3 - "$@" <<'PY'
import argparse
from pathlib import Path
import re
import tomllib

from platform_xml import read_xml_document

parser = argparse.ArgumentParser()
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
fixtures = Path("../gradle/test-fixtures")
catalog = tomllib.loads(Path("../gradle/catalog/libs.versions.toml").read_text())["versions"]
locks = (fixtures / "gradle.lockfile").read_text().splitlines()
metadata = read_xml_document(fixtures / "gradle/verification-metadata.xml")
pins = []
for module in ("org.flywaydb:flyway-core", "org.flywaydb:flyway-database-postgresql",
               "org.postgresql:postgresql", "tools.jackson.core:jackson-core",
               "tools.jackson.core:jackson-databind", "com.fasterxml.jackson.core:jackson-annotations"):
    group, name = module.split(":")
    matches = [line.split("=")[0].split(":")[2] for line in locks if line.startswith(module + ":")
               and "testRuntimeClasspath" in line.split("=")[1].split(",")]
    if len(matches) != 1 or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", matches[0]):
        raise SystemExit(f"Expected one stable version of {module} on testRuntimeClasspath.")
    version = matches[0]
    jar = f"{name}-{version}.jar"
    path = (f"./{{*}}components/{{*}}component[@group='{group}'][@name='{name}'][@version='{version}']"
            f"/{{*}}artifact[@name='{jar}']/{{*}}sha256")
    hashes = metadata.findall(path)
    if len(hashes) != 1 or len(hashes[0]) or not re.fullmatch("[0-9a-f]{64}", hashes[0].get("value", "")):
        raise SystemExit(f"Expected one verified checksum for {jar}.")
    url = f"https://repo.maven.apache.org/maven2/{group.replace('.', '/')}/{name}/{version}/{jar}"
    pins.append(f"ADD --checksum=sha256:{hashes[0].get('value')} --chmod=0444 {url} lib/")
dockerfile = Path("../templates/db/migrate/Dockerfile")
source = dockerfile.read_text()
start = "# BEGIN verified migration classpath\n"
end = "# END verified migration classpath\n"
if source.count(start) != 1 or source.count(end) != 1 or source.index(start) >= source.index(end):
    raise SystemExit("Expected one migration classpath block.")
updated = source.split(start)[0] + start + "\n".join(pins) + "\n" + end + source.split(end)[1]
for image in ("jdk", "jre"):
    if f"eclipse-temurin:{catalog['java']}-{image}" not in updated:
        raise SystemExit("Align the migration JDK and JRE with the catalog.")
if updated != source:
    if args.check:
        raise SystemExit("Refresh the migration template with scripts/sync-migration-image.sh.")
    dockerfile.write_text(updated)
PY
