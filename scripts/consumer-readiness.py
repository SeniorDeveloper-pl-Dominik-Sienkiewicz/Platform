#!/usr/bin/env python3
"""Local-only consumer readiness inventory; no builds, network calls or source output."""

import argparse
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
VERSION = r'[0-9]+\.[0-9]+\.[0-9]+'
SCOPE = ('@seniordeveloper-pl-dominik-sienkiewicz/', '@dominiksienkiewicz/')
WORKFLOW = re.compile(
    r'^\s*(?:-\s*)?uses:\s*["\']?(?:SeniorDeveloper-pl-Dominik-Sienkiewicz|DominikSienkiewicz)'
    r'/Platform/\.github/workflows/([^@\s"\']+)(?:@([^\s#"\']*))?', re.M | re.I
)


def calls(files: dict[str, str]) -> list[tuple[str, str]]:
    return [match for path, content in files.items() if path.startswith('.github/workflows/')
            for match in WORKFLOW.findall(content)]


def artifact_pins(files: dict[str, str]) -> set[str]:
    pins = set()
    for path, content in files.items():
        name = Path(path).name
        if name == 'settings.gradle.kts':
            properties = files.get(str(Path(path).with_name('gradle.properties')), '')
            values = re.findall(r'^platformVersion\s*=\s*(\S+)', properties, re.M)
            if len(values) == 1:
                content = content.replace('${providers.gradleProperty("platformVersion").get()}', values[0])
            pins.update(re.findall(r'platform-catalog:([^"\s]+)', content))
            pins.update(re.findall(r'id\("seniordev\.settings-conventions"\)\s+version\s+"([^"\s]+)"', content))
        elif name == 'gradle.properties':
            pins.update(re.findall(r'^platformVersion\s*=\s*(\S+)', content, re.M))
        elif name == 'package.json':
            manifest = json.loads(content)
            for section in ('dependencies', 'devDependencies', 'peerDependencies', 'optionalDependencies'):
                pins.update(version for dependency, version in manifest.get(section, {}).items()
                            if dependency.startswith(SCOPE))
    return pins


def pin_status(files: dict[str, str], kind: str, expected: str | None = None) -> str:
    artifacts = artifact_pins(files)
    pins = set(artifacts)
    deploy = False
    for workflow, ref in calls(files):
        if workflow == 'verify-image.yml' and re.fullmatch('deploy-v' + VERSION, ref):
            deploy = True
        elif re.fullmatch('v' + VERSION, ref):
            pins.add(ref[1:])
        else:
            return 'misaligned or non-exact'
    if len(pins) > 1 or any(not re.fullmatch(VERSION, pin) or (expected and pin != expected) for pin in pins):
        return 'misaligned or non-exact'
    if kind == 'full' and not artifacts:
        return 'artifact pin missing'
    if pins:
        return f'aligned ({next(iter(pins))})'
    if deploy:
        return 'exact deployment channel'
    return 'no recognized pin'


def readiness_decision() -> str:
    return ('ADR-0032: not established — confirm every JVM consumer applies the plugin and succeeds on the canon toolchain.\n'
            'ADR-0005: not established — require current-bytecode TestKit evidence and spotbugsMain success with failures enabled in every JVM consumer.\n'
            'ADR-0021: not established — a declared dependency or a test pilot alone does not demonstrate first consumer adoption.')


def git(checkout: Path, *args: str, allow_no_match: bool = False) -> str:
    result = subprocess.run(['git', '-C', str(checkout), *args], capture_output=True, text=True, timeout=30)
    if result.returncode and not (allow_no_match and result.returncode == 1):
        raise ValueError(f'git {args[0]} failed')
    return result.stdout


def is_config(path: str) -> bool:
    name = Path(path).name
    return (name in {'settings.gradle.kts', 'build.gradle.kts', 'gradle.properties', 'package.json'}
            or (path.startswith('.github/workflows/') and name.endswith(('.yml', '.yaml'))))


def count_matches(checkout: Path, revision: str, pattern: str, pathspec: str) -> int:
    return len(git(checkout, 'grep', '-l', '-E', pattern, revision, '--', pathspec, allow_no_match=True).splitlines())


def report(checkout: Path, kind: str, expected: str | None) -> tuple[list[str], bool]:
    revision = git(checkout, 'rev-parse', 'HEAD').strip()
    paths = git(checkout, 'ls-tree', '-r', '--name-only', revision).splitlines()
    files = {path: git(checkout, 'show', f'{revision}:{path}') for path in paths if is_config(path)}
    status = pin_status(files, kind, expected)
    aligned = status in {f'aligned ({expected})', 'exact deployment channel'}
    lines = [f'- Snapshot: `{revision}` (committed tree)', f'- Exact pin inventory: {status}']
    references = calls(files)
    artifact_versions = sorted(pin for pin in artifact_pins(files) if re.fullmatch(VERSION, pin))
    workflow_tags = sorted({ref for _, ref in references if re.fullmatch(r'(?:deploy-)?v' + VERSION, ref)})
    lines.extend([f'- Exact artifact versions: {", ".join(artifact_versions) or "none detected"}',
                  f'- Exact workflow tags: {", ".join(workflow_tags) or "none detected"}'])
    workflows = {workflow for workflow, _ in references}
    lines.append('- Reusable quality callers: ' + (', '.join(sorted(workflows & {
        'backend-ci.yml', 'frontend-ci.yml', 'spotbugs.yml', 'mutation.yml', 'test-weakening.yml'})) or 'none detected'))
    if kind == 'workflow-only':
        return lines + ['- JVM checks: not applicable (workflow-only)'], aligned
    builds = '\n'.join(content for path, content in files.items() if Path(path).name == 'build.gradle.kts')
    for label, pattern in (
        ('Nullness plugin reference', r'seniordev\.nullness-conventions'),
        ('Quality plugin reference', r'seniordev\.quality-conventions'),
        ('Java plugin reference', r'seniordev\.java-conventions'),
        ('Shared test-fixtures reference', r'libs\.platform\.test\.fixtures|platform-test-fixtures'),
        ('Strict SpotBugs reference', r'failOnBugs\.set\(\s*true\s*\)|ignoreFailures\.set\(\s*false\s*\)'),
        ('Rate-limit starter reference', r'libs\.platform\.rate\.limit\.starter|platform-rate-limit-starter'),
    ):
        lines.append(f'- {label}: {"detected" if re.search(pattern, builds) else "not detected"}')
    for label, pattern, pathspec in (
        ('NullMarked package descriptors', r'@([a-zA-Z0-9_.]+\.)?NullMarked([[:space:]]|$)', ':(glob)**/src/main/java/**/package-info.java'),
        ('Shared architecture test subclasses', r'extends[[:space:]]+AbstractArchitectureTest([[:space:]<{]|$)', ':(glob)**/src/test/java/**/*.java'),
        ('Architecture rule composition', r'PlatformArchRules|HexagonalRules|@ArchTest', ':(glob)**/src/test/java/**/*.java'),
        ('Rate-limit test candidates', r'RateLimit|Retry-After', ':(glob)**/src/test/java/**/*.java'),
        ('Rate-limit configuration candidates', r'platform\.rate-limit|^[[:space:]]+rate-limit:', ':(glob)**/src/main/resources/**'),
    ):
        lines.append(f'- {label}: {count_matches(checkout, revision, pattern, pathspec)} matching files')
    lines.append('- Compilation, strict SpotBugs, resolved classpaths, architecture tests and rate-limit behavior: unverified')
    return lines, aligned


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--require-version', metavar='X.Y.Z', help='Require complete inventory at this regular release')
    parser.add_argument('checkouts', type=Path, nargs='+', help='Existing consumer checkout directories (no network)')
    args = parser.parse_args()
    if args.require_version is not None and not re.fullmatch(VERSION, args.require_version):
        parser.error('expected an exact X.Y.Z release')
    registry = {}
    for line in (ROOT / 'scripts/consumers.txt').read_text().splitlines():
        if line.strip() and not line.lstrip().startswith('#'):
            repo, *kind = line.split()
            registry[repo.rsplit('/', 1)[-1]] = kind[0] if kind else 'full'
    print('# Local consumer readiness inventory (private)\n\nStatic signals only. No builds or tests executed.')
    seen = set()
    complete = True
    for checkout in args.checkouts:
        name = checkout.parent.parent.name if checkout.parent.name == '.worktrees' else checkout.name
        if name not in registry or name in seen:
            parser.error('each checkout must have a unique registered consumer directory name')
        seen.add(name)
        print(f'\n## {name}\n')
        try:
            lines, aligned = report(checkout, registry[name], args.require_version)
            print('\n'.join(lines))
            complete &= aligned
        except (ValueError, OSError, subprocess.TimeoutExpired):
            complete = False
            print('- Snapshot unavailable or configuration unreadable; readiness unverified')
    missing = registry.keys() - seen
    if missing:
        print('\nMissing checkout(s): ' + ', '.join(sorted(missing)))
    print('\n' + readiness_decision())
    return int(args.require_version is not None and (not complete or bool(missing)))


if __name__ == '__main__':
    raise SystemExit(main())
