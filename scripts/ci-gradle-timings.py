#!/usr/bin/env python3
"""Summarize class durations from the Gradle JUnit XML reports."""

import sys
from pathlib import Path
from xml.etree.ElementTree import ParseError

from platform_xml import read_xml_document


def main() -> None:
    report_dir = Path(sys.argv[1])
    reports = sorted(report_dir.glob("TEST-*.xml"))
    if not reports:
        print("No Gradle test XML reports are available.")
        return

    suites: list[tuple[float, str, int, int]] = []
    for path in reports:
        try:
            attributes = read_xml_document(path).attrib
            suites.append((
                float(attributes["time"]),
                attributes["name"],
                int(attributes["tests"]),
                int(attributes["failures"]) + int(attributes.get("errors", "0")),
            ))
        except (ParseError, KeyError, ValueError):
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
