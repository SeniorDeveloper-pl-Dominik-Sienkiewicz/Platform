#!/usr/bin/env python3
"""Compare reviewed SpotBugs XML pairs locally without publishing findings."""
import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET


@dataclass(frozen=True)
class EqualsCounts:
    jooq: int
    elsewhere: int
    unknown: int


def _equals_counts(bugs: list[ET.Element]) -> EqualsCounts:
    jooq = elsewhere = unknown = 0
    for bug in bugs:
        if bug.get('type') != 'EQ_DOESNT_OVERRIDE_EQUALS':
            continue
        primary = bug.findall("Class[@primary='true']")
        name = primary[0].get('classname', '').strip() if len(primary) == 1 else ''
        if not name or name.startswith('.') or name.endswith('.') or '..' in name:
            unknown += 1
        elif '.jooq.generated.' in '.' + name:
            jooq += 1
        else:
            elsewhere += 1
    return EqualsCounts(jooq, elsewhere, unknown)


@dataclass(frozen=True)
class Report:
    project: str
    version: str
    classes: int
    findings: dict[tuple[str, str], list[int]]
    equals_counts: EqualsCounts


def read_report(path: Path, sha256: str | None = None) -> Report:
    with path.open('rb') as stream:
        raw = stream.read(64 * 1024 * 1024 + 1)
    if sha256 is not None and hashlib.sha256(raw).hexdigest() != sha256:
        raise ValueError('Baseline digest mismatch')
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
    return Report(project, version, classes, dict(findings), _equals_counts(bugs))


def snapshot(report: Report) -> bytes:
    root = ET.Element('BugCollection', version=report.version)
    ET.SubElement(root, 'Project', projectName=report.project)
    for (detector, fingerprint), priorities in sorted(report.findings.items()):
        for priority in sorted(priorities):
            ET.SubElement(root, 'BugInstance', type=detector, instanceHash=fingerprint, priority=str(priority))
    ET.SubElement(root, 'Errors', errors='0', missingClasses='0')
    ET.SubElement(root, 'FindBugsSummary', total_classes=str(report.classes),
                  total_bugs=str(sum(map(len, report.findings.values()))))
    ET.indent(root)
    return ET.tostring(root, encoding='utf-8') + b'\n'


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


@dataclass(frozen=True)
class Trend:
    project: str
    version: str
    base_classes: int
    classes: int
    baseline: int
    current: int
    priorities: tuple[int, ...]
    added: int
    removed: int
    raised: int
    equals_counts: EqualsCounts

    @property
    def regressions(self) -> int:
        return self.added + self.raised


def measure_pair(baseline: Path, candidate: Path, digest: str | None) -> Trend:
    if baseline.samefile(candidate):
        raise ValueError('Baseline and candidate must be distinct files')
    base, current = read_report(baseline, digest), read_report(candidate)
    regressions = compare(base, current)
    priorities = Counter(p for values in current.findings.values() for p in values)
    before = Counter({key: len(values) for key, values in base.findings.items()})
    after = Counter({key: len(values) for key, values in current.findings.items()})
    added = sum((after - before).values())
    return Trend(current.project, current.version, base.classes, current.classes,
                 sum(before.values()), sum(after.values()), tuple(priorities[p] for p in range(1, 5)),
                 added, sum((before - after).values()), regressions - added, current.equals_counts)


def unique_keys(fields):
    result = dict(fields)
    if len(result) != len(fields):
        raise ValueError('Duplicate key')
    return result


def trend_pairs(manifest: Path) -> list[tuple[Path, Path, str]]:
    with manifest.open('rb') as stream:
        raw = stream.read(65537)
    if len(raw) > 65536:
        raise ValueError('Oversized manifest')
    entries = json.loads(raw.decode('utf-8'), object_pairs_hook=unique_keys)
    if not isinstance(entries, list) or len(entries) != 4:
        raise ValueError('Expected four consumers')
    pairs = []
    for entry in entries:
        if (not isinstance(entry, dict) or set(entry) != {'base', 'candidate', 'sha256'}
                or not all(isinstance(value, str) for value in entry.values())):
            raise ValueError('Invalid pair')
        paths = []
        for field in ('base', 'candidate'):
            name = entry[field]
            path = manifest.parent / name
            if not re.fullmatch(r'[A-Za-z0-9_-]+\.xml', name) or path.is_symlink() or not path.is_file():
                raise ValueError('Expected a local XML file')
            paths.append(path)
        pairs.append((*paths, entry['sha256']))
    return pairs


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--trend', type=Path, metavar='MANIFEST')
    mode.add_argument('--snapshot', type=Path, metavar='REPORT')
    mode.add_argument('--baseline-sha256', metavar='DIGEST')
    parser.add_argument('pairs', type=Path, nargs='*', metavar='BASE CURRENT')
    args = parser.parse_args()
    if args.snapshot:
        if args.pairs:
            parser.error('Supply only a single source report')
        try:
            sys.stdout.buffer.write(snapshot(read_report(args.snapshot)))
        except (OSError, ValueError):
            print('Invalid or incomplete source report', file=sys.stderr)
            return 2
        return 0
    if args.baseline_sha256 is not None and len(args.pairs) != 2:
        parser.error('A pinned digest requires one pair')
    if bool(args.pairs) == bool(args.trend) or len(args.pairs) % 2:
        parser.error('Supply one BASE CURRENT pair per consumer')
    try:
        pairs = (trend_pairs(args.trend) if args.trend else
                 [(base, candidate, args.baseline_sha256)
                  for base, candidate in zip(args.pairs[::2], args.pairs[1::2])])
    except (OSError, ValueError, RecursionError):
        print('Invalid trend manifest or missing report', file=sys.stderr)
        return 2
    seen = set()
    rows = []
    for index, (baseline, candidate, digest) in enumerate(pairs, 1):
        try:
            row = measure_pair(baseline, candidate, digest)
            if row.project in seen:
                raise ValueError('Repeated project')
            seen.add(row.project)
        except (OSError, ValueError):
            print(f'Pair {index}: invalid, incomplete or incompatible reports', file=sys.stderr)
            return 2
        changes = (row.added, row.removed, row.raised) if args.trend else ()
        rows.append((index, row.base_classes, row.classes, row.baseline, row.current,
                     *row.priorities, *changes, row.regressions))
    extra = 'added\tremoved\traised\t' if args.trend else ''
    print(f"pair\tbase_classes\tclasses\tbaseline\tcurrent\tp1\tp2\tp3\tp4\t{extra}new_or_raised")
    for row in rows:
        print(*row, sep='\t')
    return int(any(row[-1] for row in rows))


if __name__ == '__main__':
    sys.exit(main())
