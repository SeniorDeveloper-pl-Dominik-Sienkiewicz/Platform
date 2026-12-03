#!/usr/bin/env python3
"""Refresh the pending compatibility row from Platform's canonical versions."""

import argparse
import json
import re
import tomllib
from pathlib import Path

TABLE_MARKER = "<!-- compatibility-matrix -->"
RELEASE_COLUMNS = ("Platform", "Released")
PENDING = ("Unreleased", "Pending")


def read(root: Path, path: str) -> str:
    return (root / path).read_text(encoding="utf-8")


def stack_versions(root: Path) -> dict[str, str]:
    catalog = tomllib.loads(read(root, "gradle/catalog/libs.versions.toml"))["versions"]
    properties = read(root, "gradle/build-logic/gradle.properties")
    dockerfile = read(root, "templates/Dockerfile.backend")
    workflow = read(root, ".github/workflows/backend-ci.yml")
    manifest = json.loads(read(root, "frontend/package.json"))
    frontend_canon = json.loads(read(root, "frontend/packages/versions/versions.json"))["versions"]

    minimum_gradle = re.search(r"^minimumConsumerGradle[ \t]*=[ \t]*(\S+)", properties, re.MULTILINE)
    images = re.findall(r"^[ \t]*FROM\s+(?:--platform=\S+\s+)?(\S+)", dockerfile, re.IGNORECASE | re.MULTILINE)
    gradle_jdk = re.search(r"^      java-version:\s*\n(?:^ {8}.*\n)*?^ {8}default:[ \t]*([^\n#]+)", workflow, re.MULTILINE)
    pnpm = re.fullmatch(r"pnpm@(.+)", manifest["packageManager"])

    if not minimum_gradle or not images or not gradle_jdk or not pnpm:
        raise ValueError("could not read the Gradle minimum, final Docker image, backend CI JDK or pnpm version")

    return {
        "Java toolchain": catalog["java"],
        "Runtime image": images[-1],
        "JDK running Gradle": gradle_jdk[1].strip().strip("\"'"),
        "Gradle minimum": minimum_gradle[1],
        "Gradle tested": catalog["gradle"],
        "Spring Boot": catalog["springBoot"],
        "Spring Modulith": catalog["springModulith"],
        "Spring AI": catalog["springAi"],
        "Node": manifest["engines"]["node"],
        "Next.js": frontend_canon["next"],
        "pnpm (Platform)": pnpm[1],
    }


def cells(row: str) -> list[str]:
    return [cell.strip() for cell in row.strip().strip("|").split("|")]


def sync_matrix(root: Path) -> None:
    document = root / "docs/compatibility.md"
    with document.open(encoding="utf-8", newline="") as handle:
        lines = handle.readlines()
    marker = next((index for index, line in enumerate(lines) if line.strip() == TABLE_MARKER), -1)
    first_row = marker + 3
    if marker < 0 or first_row >= len(lines):
        raise ValueError("docs/compatibility.md is missing its compatibility table")

    versions = stack_versions(root)
    headers = cells(lines[marker + 1])
    top_row = cells(lines[first_row])
    if (len(headers) != len(top_row) or len(headers) != len(versions) + len(RELEASE_COLUMNS)
            or set(headers) != set(RELEASE_COLUMNS).union(versions)):
        raise ValueError("the columns in docs/compatibility.md do not match the known compatibility fields")

    current = dict(zip(headers, top_row, strict=True))
    if all(current[key].replace("`", "").removesuffix("¹").strip() == value for key, value in versions.items()):
        return

    row = dict(zip(RELEASE_COLUMNS, PENDING, strict=True)) | versions
    row["Runtime image"] = f"`{row['Runtime image']}`"
    ending = "\r\n" if lines[marker].endswith("\r\n") else "\n"
    pending_row = "| " + " | ".join(row[column] for column in headers) + " |" + ending
    release = (current["Platform"].lower(), current["Released"].lower())
    if release == ("unreleased", "pending"):
        lines[first_row] = pending_row
    else:
        lines.insert(first_row, pending_row)
    with document.open("w", encoding="utf-8", newline="") as handle:
        handle.writelines(lines)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, nargs="?", default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    try:
        sync_matrix(args.root)
    except (OSError, KeyError, ValueError) as error:
        parser.exit(1, f"Could not synchronize the compatibility matrix: {error}\n")
