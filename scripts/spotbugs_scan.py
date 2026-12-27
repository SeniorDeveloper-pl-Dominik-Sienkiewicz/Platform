#!/usr/bin/env python3
"""Compare a strict, fresh offline consumer scan against a pinned local report."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import uuid

from spotbugs_delta import compare, read_report


def revision(root: Path) -> str:
    def git(*args):
        return subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.DEVNULL, text=True).strip()

    if not (root / '.git').is_file() or git('status', '--porcelain', '--untracked-files=normal'):
        raise ValueError('Expected a clean linked checkout')
    return git('rev-parse', 'HEAD')


def run_gradle(root: Path, output: Path, dry_run: bool = False) -> int:
    init = Path(__file__).resolve().with_name('consumer-jvm.init.gradle')
    cmd = ['bash', 'scripts/agent-gradle.sh', '--offline', '--no-configuration-cache',
           '--no-build-cache', '--no-daemon', '--console=plain', '--init-script', str(init),
           '-PreadinessScanId=' + output.parent.name, 'compileJava', '--rerun', 'spotbugsMain', '--rerun']
    env = dict(os.environ, AI_AGENT='1', AI_AGENT_MAX_WORKERS='1')
    if dry_run:
        return subprocess.run([*cmd, '--dry-run'], cwd=root, env=env).returncode
    result = subprocess.run(cmd, cwd=root, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    lines = result.stdout.splitlines()
    if (lines.count(b'READINESS ignoreFailures=false') != 1
            or lines.count(b'READINESS compiled') != 1
            or b'Unsupported class file major version' in result.stdout):
        raise ValueError('Missing strict scan')
    failures = [line for line in lines if line.startswith(b'> Task ') and line.endswith(b' FAILED')]
    if result.returncode == 0 and not failures and b'READINESS analysed' in lines:
        return 0
    if (result.returncode == 1 and failures == [b'> Task :spotbugsMain FAILED']
            and b'Verification failed: SpotBugs ended with exit code 1.' in result.stdout):
        return 1
    raise ValueError('Unexpected build failure')


def capture(root: Path, baseline: Path, digest: str, destination: Path) -> dict:
    if destination.exists():
        raise FileExistsError(destination)
    before = revision(root)
    base = read_report(baseline, digest)
    build = root if (root / 'gradlew').is_file() else root / 'backend'
    folder = build / 'build/reports/spotbugs' / uuid.uuid4().hex
    folder.mkdir(mode=0o700, parents=True)
    output = folder / 'main.xml'
    status = run_gradle(root, output)
    if revision(root) != before or output.is_symlink() or not output.is_file():
        raise ValueError('Missing fresh report or changed checkout')
    with output.open('rb') as stream:
        raw = stream.read(64 * 1024 * 1024 + 1)
    checksum = hashlib.sha256(raw).hexdigest()
    current = read_report(output, checksum)
    regressions = compare(base, current)
    if status != int(bool(current.findings)):
        raise ValueError('Inconsistent strict status')
    receipt = dict(revision=before, sha256=checksum, baseline_sha256=digest, scanner=current.version,
                   classes=current.classes, findings=sum(map(len, current.findings.values())),
                   new_or_raised=regressions, exit=status)
    destination.mkdir(mode=0o700)
    with (destination / 'main.xml').open('xb') as copy:
        copy.write(raw)
    with (destination / 'receipt.json').open('x') as metadata:
        json.dump(receipt, metadata, sort_keys=True)
    return receipt


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('checkout', type=Path)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('sha256')
    parser.add_argument('destination', type=Path)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    os.umask(0o077)
    if os.environ.get('CI'):
        return 2
    try:
        if args.dry_run:
            revision(args.checkout)
            return run_gradle(args.checkout, Path(uuid.uuid4().hex) / 'main.xml', dry_run=True)
        receipt = capture(args.checkout, args.baseline, args.sha256, args.destination)
        print(json.dumps(receipt, sort_keys=True))
        return receipt['exit']
    except (OSError, ValueError, subprocess.CalledProcessError):
        print('Invalid scan, checkout, pinned baseline or destination', file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
