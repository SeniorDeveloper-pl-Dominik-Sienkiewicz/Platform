#!/usr/bin/env python3
"""Summarize class durations from the Gradle JUnit XML reports."""

import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def main() -> None:
    report_dir = Path(sys.argv[1])
    reports = sorted(report_dir.glob("TEST-*.xml"))
    if not reports:
        print("No Gradle test XML reports are available.")
        return

    suites: list[tuple[float, str, int, int]] = []
    for path in reports:
        try:
            attributes = ET.parse(path).getroot().attrib
            suites.append((
                float(attributes["time"]),
                attributes["name"],
                int(attributes["tests"]),
                int(attributes["failures"]) + int(attributes.get("errors", "0")),
            ))
        except (ET.ParseError, KeyError, ValueError):
            print(f"Could not read the Gradle report `{path.name}`.")

    print()
    print("### Slowest build-logic test classes")
    print()
    print("Durations come from JUnit XML and may describe cached results. Parallel test times can overlap.")
    print()
    print("| Class | Seconds | Tests | Failures |")
    print("| --- | ---: | ---: | ---: |")
    for seconds, name, tests, failures in sorted(suites, reverse=True)[:12]:
        print(f"| `{name}` | {seconds:.3f} | {tests} | {failures} |")


if __name__ == "__main__":
    main()
