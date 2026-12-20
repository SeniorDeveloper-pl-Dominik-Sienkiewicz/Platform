#!/usr/bin/env python3
"""Summarise observed next-JDK compatibility, failing closed on missing evidence."""

import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from platform_xml import read_xml_document


PASS = "PASS"
FAIL = "FAIL"
UNKNOWN = "NOT VERIFIED"


def read_log(path: Path) -> str:
    return path.read_text(errors="replace") if path.is_file() else ""


def tasks_status(log: str, *tasks: str) -> str:
    results = [re.search(rf"^> Task :{task}(?: (.*))?$", log, re.M) for task in tasks]
    if any(match and match[1] == "FAILED" for match in results):
        return FAIL
    if all(match and match[1] is None for match in results):
        return PASS
    return UNKNOWN


def xml(path: Path) -> ET.Element | None:
    try:
        return read_xml_document(path)
    except (OSError, ET.ParseError):
        return None


def integer(value: str | None) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return -1


def test_evidence(build: Path) -> str:
    reports = [xml(path) for path in (build / "test-results/test").glob("TEST-*.xml")]
    if not reports or any(report is None for report in reports):
        return UNKNOWN
    if any(integer(report.get("errors")) or integer(report.get("failures")) for report in reports):
        return FAIL
    if any(integer(report.get(field)) < 0 for report in reports for field in ("tests", "skipped")):
        return UNKNOWN
    if sum(integer(report.get("tests")) - integer(report.get("skipped")) for report in reports) > 0:
        return PASS
    return UNKNOWN


def spotbugs_evidence(build: Path) -> str:
    reports = [xml(build / f"reports/spotbugs/{source}.xml") for source in ("main", "test")]
    if any(report is None or report.find("Errors") is None for report in reports):
        return UNKNOWN
    if any(report.find("Errors").get("errors") != "0" for report in reports):
        return FAIL
    if any(report.find("FindBugsSummary") is None or
           integer(report.find("FindBugsSummary").get("total_classes")) <= 0 for report in reports):
        return UNKNOWN
    return PASS


def jacoco_evidence(build: Path) -> str:
    execution = build / "jacoco/test.exec"
    if execution.is_file() and execution.stat().st_size:
        return PASS
    return UNKNOWN


def combined(*states: str) -> str:
    if FAIL in states:
        return FAIL
    return PASS if all(state == PASS for state in states) else UNKNOWN


def scanner_evidence(tool: str, tools: list[str], outcome: str) -> str:
    if tool in tools:
        return FAIL
    if "an unidentified tool" in tools or (outcome != "success" and not any(tools)):
        return UNKNOWN
    return PASS


def main() -> int:
    env = os.environ
    ea = env["EA"] == "success"
    next_java, canon = env["NEXT"], env["CANON"]
    log = read_log(Path(env["BUILD_LOG"])) if ea else ""
    build = Path(env["APP"]) / "build"
    tools = env["TOOLS"].split(", ")
    lombok_log = read_log(Path(env["LOMBOK_LOG"])) if ea else ""
    lombok = FAIL if env["LOMBOK"] == "failure" else UNKNOWN
    if env["LOMBOK"] == "success":
        lombok = tasks_status(lombok_log, "compileJava")
    observations = [
        ("Compilation", f"EA {next_java}", tasks_status(log, "compileJava", "compileTestJava")),
        ("Tests", f"EA {next_java}", combined(tasks_status(log, "test"), test_evidence(build))),
        ("Checkstyle", f"Canon {canon}", tasks_status(log, "checkstyleMain", "checkstyleTest")),
        ("SpotBugs", f"EA {next_java}", combined(
            scanner_evidence("SpotBugs", tools, env["BYTECODE"]), tasks_status(log, "spotbugsMain", "spotbugsTest"), spotbugs_evidence(build))),
        ("JaCoCo", f"EA {next_java}", combined(
            scanner_evidence("JaCoCo", tools, env["BYTECODE"]), tasks_status(log, "test"), jacoco_evidence(build))),
        (f"Lombok {env['LOMBOK_VERSION']}", f"EA {next_java}", lombok),
    ]
    with Path(env["GITHUB_STEP_SUMMARY"]).open("a") as summary:
        print(f"## Next JDK toolchain: Java {next_java}\n", file=summary)
        if not ea:
            print("EA unavailable — no compatibility evidence.\n", file=summary)
        elif not log:
            print("Starter build log missing or empty.\n", file=summary)
        if "an unidentified tool" in tools:
            print("An unidentified tool rejected the EA bytecode; inspect the bytecode scan.\n", file=summary)
        print("| Tool | Toolchain | Result |\n| --- | --- | --- |", file=summary)
        for tool, toolchain, state in observations:
            print(f"| {tool} | {toolchain} | {state if ea else UNKNOWN} |", file=summary)
        print("\nCompatibility requires executed tasks and applicable reports; inspect the named build or Lombok probe step for failures.", file=summary)
    if not ea:
        return 0
    return int(env["BUILD"] != "success" or env["BYTECODE"] != "success" or
               any(state != PASS for _, _, state in observations))


if __name__ == "__main__":
    sys.exit(main())
