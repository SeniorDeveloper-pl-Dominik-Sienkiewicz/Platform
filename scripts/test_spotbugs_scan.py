import hashlib
import subprocess
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from test_spotbugs_delta import report
import spotbugs_scan as scan


class ScanTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.base = self.root / 'base.xml'
        self.base.write_text(report(('a', 2)))
        self.digest = hashlib.sha256(self.base.read_bytes()).hexdigest()
        self.dest = self.root / 'evidence'
        self.revision = 'a' * 40
        self.xml = report(('a', 2), ('b', 2))
        self.code = 1

    def capture(self, after=None):
        def run(root, output):
            if self.xml is not None:
                output.write_text(self.xml)
            return self.code

        with patch.object(scan, 'revision', side_effect=[self.revision, after or self.revision]), \
                patch.object(scan, 'run_gradle', run):
            return scan.capture(self.root, self.base, self.digest, self.dest)

    def test_old_default_file_is_never_reused(self):
        old = self.root / 'backend/build/reports/spotbugs/main.xml'
        old.parent.mkdir(parents=True)
        old.write_text(self.xml)
        self.xml = None
        with self.assertRaises((ValueError, OSError)):
            self.capture()
        self.assertFalse(self.dest.exists())

    def test_findings_preserve_strict_failure_and_bind_the_exact_report(self):
        receipt = self.capture()
        self.assertEqual(receipt['revision'], self.revision)
        self.assertEqual(receipt['sha256'], hashlib.sha256(self.xml.encode()).hexdigest())
        self.assertEqual(receipt['new_or_raised'], 1)
        self.assertEqual(receipt['exit'], 1)
        self.assertEqual((self.dest / 'main.xml').read_text(), self.xml)
        with self.assertRaises(FileExistsError):
            self.capture()

    def test_wrong_project_scanner_incomplete_or_unexpected_success_never_publish(self):
        for xml in (report(('a', 2), project='foreign'), report(('a', 2), version='other'),
                    report(('a', 2), missing=1), report(), '<invalid>'):
            self.xml = xml
            with self.assertRaises(ValueError):
                self.capture()
            self.assertFalse(self.dest.exists())
        self.code = 0
        self.xml = report(('a', 2))
        with self.assertRaises(ValueError):
            self.capture()

    def test_revision_and_baseline_must_stay_pinned(self):
        with self.assertRaises(ValueError):
            self.capture('b' * 40)
        self.digest = '0' * 64
        with self.assertRaises(ValueError):
            self.capture()
        self.assertFalse(self.dest.exists())

    def test_only_a_strict_finding_failure_can_supply_evidence(self):
        started = b'READINESS compiled\nREADINESS ignoreFailures=false\n'
        failed = b'> Task :spotbugsMain FAILED\nVerification failed: SpotBugs ended with exit code 1.\n'
        output = self.root / 'main.xml'
        with patch.object(scan.subprocess, 'run') as invoke:
            for log in (failed, started, started + failed + b'> Task :other FAILED\n',
                        started + failed + b'Unsupported class file major version 71\n'):
                invoke.return_value = subprocess.CompletedProcess([], 1, log)
                with self.assertRaises(ValueError):
                    scan.run_gradle(self.root, output)
            invoke.return_value = subprocess.CompletedProcess([], 1, started + failed)
            self.assertEqual(scan.run_gradle(self.root, output), 1)

    def test_link_to_old_report_is_not_fresh(self):
        def link(root, output):
            output.symlink_to(self.base)
            return 1

        with patch.object(scan, 'revision', return_value=self.revision), \
                patch.object(scan, 'run_gradle', link):
            with self.assertRaises(ValueError):
                scan.capture(self.root, self.base, self.digest, self.dest)
        self.assertFalse(self.dest.exists())

    def test_clean_run_is_the_only_success(self):
        self.code = 0
        self.xml = report()
        self.assertEqual(self.capture()['exit'], 0)


if __name__ == '__main__':
    unittest.main()
