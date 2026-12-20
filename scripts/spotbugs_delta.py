#!/usr/bin/env python3
"""Compare reviewed SpotBugs XML pairs locally without publishing findings."""
import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET


@dataclass(frozen=True)
class Report:
    project: str
    version: str
    classes: int
    findings: dict[tuple[str, str], list[int]]


def read_report(path: Path) -> Report:
    with path.open('rb') as stream:
        raw = stream.read(64 * 1024 * 1024 + 1)
    if len(raw) > 64 * 1024 * 1024 or b'<!DOCTYPE' in raw or b'\x00' in raw:
        raise ValueError('Unsafe XML')
    try:
        root = ET.fromstring(raw.decode('utf-8'))
    except ET.ParseError as exc:
        raise ValueError('Invalid XML') from exc
    if root.tag != 'BugCollection' or any(len(root.findall(key)) != 1
                                          for key in ('Project', 'Errors', 'FindBugsSummary')):
        raise ValueError('Invalid report')
    errors = root.find('Errors')
    summary = root.find('FindBugsSummary')
    project = root.find('Project').get('projectName', '').strip()
    version = root.get('version', '').strip()
    classes = int(summary.get('total_classes', '0'))
    bugs = root.findall('BugInstance')
    if (not project or not version or classes < 1 or len(errors)
            or errors.get('errors') != '0' or errors.get('missingClasses') != '0'
            or summary.get('total_bugs') != str(len(bugs))):
        raise ValueError('Incomplete analysis')
    findings = defaultdict(list)
    for bug in bugs:
        fingerprint = bug.get('instanceHash', '')
        detector = bug.get('type', '')
        priority = int(bug.get('priority', '0'))
        if (detector == "SKIPPED_CLASS_TOO_BIG" or not re.fullmatch('[a-f0-9]{1,32}', fingerprint)
                or not re.fullmatch('[A-Z][A-Z0-9_]*', detector) or priority not in range(1, 5)):
            raise ValueError('Invalid finding')
        findings[detector, fingerprint].append(priority)
    return Report(project, version, classes, dict(findings))


def compare(base: Report, current: Report) -> int:
    if (base.project, base.version) != (current.project, current.version):
        raise ValueError('Different project or scanner')
    regressions = 0
    for key, priorities in current.findings.items():
        available = sorted(base.findings.get(key, ()), reverse=True)
        for priority in sorted(priorities):
            if available and available[-1] <= priority:
                available.pop()
            else:
                regressions += 1
    return regressions


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pairs', type=Path, nargs='+', metavar='BASE CURRENT')
    args = parser.parse_args()
    if len(args.pairs) % 2:
        parser.error('Supply one BASE CURRENT pair per consumer')
    seen = set()
    rows = []
    for index in range(0, len(args.pairs), 2):
        try:
            if args.pairs[index].samefile(args.pairs[index + 1]):
                raise ValueError("Baseline and candidate must be distinct files")
            base, current = map(read_report, args.pairs[index:index + 2])
            if current.project in seen:
                raise ValueError('Repeated project')
            seen.add(current.project)
            count = compare(base, current)
        except (OSError, ValueError):
            print(f'Pair {index // 2 + 1}: invalid, incomplete or incompatible reports', file=sys.stderr)
            return 2
        priorities = Counter(p for values in current.findings.values() for p in values)
        rows.append((index // 2 + 1, base.classes, current.classes,
                     sum(map(len, base.findings.values())), sum(priorities.values()),
                     priorities[1], priorities[2], priorities[3], priorities[4], count))
    print("pair\tbase_classes\tclasses\tbaseline\tcurrent\tp1\tp2\tp3\tp4\tnew_or_raised")
    for row in rows:
        print(*row, sep='\t')
    return int(any(row[-1] for row in rows))


if __name__ == '__main__':
    sys.exit(main())
