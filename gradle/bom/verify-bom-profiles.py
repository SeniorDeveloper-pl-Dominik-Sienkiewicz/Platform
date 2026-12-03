#!/usr/bin/env python3
"""Verify that the core Maven BOM omits only the Spring AI import."""

import sys
from pathlib import Path
from xml.etree.ElementTree import ParseError

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from platform_xml import read_xml_document


def read_pom(path):
    try:
        pom = read_xml_document(path)
    except ParseError as error:
        sys.exit(f"{path.name}: {error}")
    coordinates = tuple(pom.findtext(f"{{*}}{field}") for field in ("groupId", "artifactId", "version"))
    dependencies = [
        tuple(child.findtext(f"{{*}}{field}") for field in ("groupId", "artifactId", "version", "type", "scope"))
        for child in pom.findall("./{*}dependencyManagement/{*}dependencies/{*}dependency")
    ]
    return coordinates, dependencies


legacy_path, core_path = map(Path, sys.argv[1:])
assert core_path.is_file(), f"The core Maven BOM was not generated at {core_path}"
legacy_coordinates, legacy = read_pom(legacy_path)
core_coordinates, core = read_pom(core_path)

assert core_coordinates == ("pl.seniordeveloper", "platform-core-bom", legacy_coordinates[2]), core_coordinates
assert legacy_coordinates[:2] == ("pl.seniordeveloper", "platform-bom"), legacy_coordinates
spring_ai = ("org.springframework.ai", "spring-ai-bom")
ai_imports = [dependency for dependency in legacy if dependency[:2] == spring_ai]
assert len(ai_imports) == 1 and ai_imports[0][3:] == ("pom", "import"), ai_imports
assert core == [dependency for dependency in legacy if dependency[:2] != spring_ai], core
assert any(dependency[:2] == ("org.springframework.boot", "spring-boot-dependencies") for dependency in core), core
print("Both BOMs share the same ordered constraints and the core BOM omits the Spring AI import.")
