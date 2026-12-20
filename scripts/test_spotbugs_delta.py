#!/usr/bin/env python3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from spotbugs_delta import compare, read_report


def report(*findings, project='example', version='4.10.5', missing=0, errors=0, classes=42):
    bugs = ''.join(f'<BugInstance type="TEST" instanceHash="{key}" priority="{priority}" category="CORRECTNESS"/>'
                   for key, priority in findings)
    return (f'<BugCollection version="{version}"><Project projectName="{project}"/>{bugs}'
            f'<Errors errors="{errors}" missingClasses="{missing}"/>'
            f'<FindBugsSummary total_bugs="{len(findings)}" total_classes="{classes}"/></BugCollection>')


class SpotBugsDeltaTest(unittest.TestCase):
    def load(self, xml):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'main.xml'
            path.write_text(xml)
            return read_report(path)

    def test_replacement_and_extra_occurrence_cannot_hide_behind_fixes(self):
        old = self.load(report(('a', 2), ('b', 1)))
        for key in ('c', 'a'):
            self.assertEqual(compare(old, self.load(report(('a', 2), (key, 2)))), 1)

    def test_priority_escalation_is_not_a_new_fingerprint(self):
        old = self.load(report(('a', 2), ('a', 3)))
        self.assertEqual(compare(old, self.load(report(('a', 2), ('a', 2)))), 1)
        self.assertEqual(compare(old, self.load(report(('a', 3)))), 0)
        self.assertEqual(compare(old, self.load(report())), 0)

    def test_batch_exit_and_redaction(self):
        with tempfile.TemporaryDirectory() as directory:
            paths = [Path(directory) / str(i) for i in range(4)]
            for path, data in zip(paths, [report(), report(), report(project='private'),
                                          report(('a', 1), project='private')]):
                path.write_text(data)

            def run(*files):
                result = subprocess.run([sys.executable, Path(__file__).with_name('spotbugs_delta.py'), *files],
                                        text=True, capture_output=True)
                self.assertNotIn('private', result.stdout + result.stderr)
                return result.returncode

            self.assertEqual(run(*paths[:2]), 0)
            self.assertEqual(run(*paths), 1)
            self.assertEqual(run(paths[0], paths[0]), 2)
            self.assertEqual(run(*paths[:2], *paths[:2]), 2)
            paths[-1].write_text(report(project='private', missing=1))
            self.assertEqual(run(*paths), 2)

    def test_incomplete_or_incompatible_reports_cannot_pass(self):
        old = self.load(report())
        for bad in (report(missing=1), report(errors=1), report(classes=0),
                    report(('a', 0)), report(('nothex', 1)), report(version='other'),
                    report(('a', 1)).replace('TEST', 'SKIPPED_CLASS_TOO_BIG'),
                    report(project='other'), report().replace('total_bugs="0"', 'total_bugs="9"'),
                    '<!DOCTYPE x>' + report(), report()[:-2]):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                compare(old, self.load(bad))


if __name__ == '__main__':
    unittest.main()
