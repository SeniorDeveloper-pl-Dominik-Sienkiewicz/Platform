#!/usr/bin/env python3
"""Verify that incomplete or changed evidence cannot hide a consumer regression."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from test_spotbugs_delta import report


class TrendTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.folder = Path(work.name)
        self.pairs = []
        for index in range(4):
            base = self.folder / f'{index}-base.xml'
            candidate = self.folder / f'{index}-candidate.xml'
            data = report(('a', 2), ('a', 3), ('b', 1), project=f'private{index}')
            base.write_text(data)
            candidate.write_text(data)
            self.pairs.append(dict(base=base.name, candidate=candidate.name,
                                   sha256=hashlib.sha256(base.read_bytes()).hexdigest()))

    def trend(self, pairs):
        manifest = self.folder / 'pairs.json'
        manifest.write_text(json.dumps(pairs))
        result = subprocess.run([sys.executable, Path(__file__).with_name('spotbugs_delta.py'),
                                 '--trend', manifest], text=True, capture_output=True, timeout=10)
        self.assertNotIn('private', result.stdout + result.stderr)
        self.assertNotIn(str(self.folder), result.stdout + result.stderr)
        return result

    def test_equal_totals_do_not_hide_replacements_or_raised_priorities(self):
        clean = self.trend(self.pairs)
        self.assertEqual(clean.returncode, 0)
        self.assertEqual(len(clean.stdout.splitlines()), 5)
        (self.folder / '3-candidate.xml').write_text(
            report(('a', 2), ('a', 2), ('c', 1), project='private3', classes=43))
        changed = self.trend(self.pairs)
        self.assertEqual(changed.returncode, 1)
        header, *rows = changed.stdout.splitlines()
        last = dict(zip(header.split(), rows[-1].split()))
        self.assertEqual([last[key] for key in ('classes', 'baseline', 'current', 'added',
                                                'removed', 'raised', 'new_or_raised')],
                         ['43', '3', '3', '1', '1', '1', '2'])

    def test_invalid_evidence_never_prints_a_partial_batch(self):
        for pairs in (self.pairs[:3], self.pairs * 2, self.pairs[:3] + self.pairs[:1],
                      [*self.pairs[:3], dict(self.pairs[3], sha256='0' * 64)],
                      [*self.pairs[:3], dict(self.pairs[3], candidate='../outside.xml')],
                      [*self.pairs[:3], dict(self.pairs[3], candidate='3-base.xml')]):
            with self.subTest(pairs=pairs):
                result = self.trend(pairs)
                self.assertEqual(result.returncode, 2)
                self.assertEqual(result.stdout, '')

    def test_pilot_checks_reviewed_digest_and_fails_on_regression_or_bad_scan(self):
        baseline = self.folder / '0-base.xml'
        candidate = self.folder / '0-candidate.xml'
        baseline.write_text(baseline.read_text().replace(
            '<Project projectName="private0"/>',
            '<Project projectName="private0"><Jar>private-path</Jar></Project>'))
        script = [sys.executable, Path(__file__).with_name('spotbugs_delta.py')]
        projection = subprocess.run([*script, '--snapshot', baseline], capture_output=True, timeout=10)
        self.assertEqual(projection.returncode, 0)
        self.assertNotIn(b'private-path', projection.stdout)
        baseline.write_bytes(projection.stdout)
        digest = hashlib.sha256(projection.stdout).hexdigest()

        def check():
            return subprocess.run([*script, '--baseline-sha256', digest, baseline, candidate],
                                  capture_output=True, timeout=10).returncode

        self.assertEqual(check(), 0)
        candidate.write_text(report(('a', 1), project='private0'))
        self.assertEqual(check(), 1)
        candidate.write_text(report(project='private0', errors=1))
        self.assertEqual(check(), 2)
        candidate.write_text(report(project='private0'))
        baseline.write_bytes(projection.stdout + b' ')
        self.assertEqual(check(), 2)


if __name__ == '__main__':
    unittest.main()
