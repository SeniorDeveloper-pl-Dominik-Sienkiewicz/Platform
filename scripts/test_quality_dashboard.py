#!/usr/bin/env python3
"""Exercise private, offline reporting with synthetic consumer evidence."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

from test_spotbugs_delta import report


class QualityDashboardTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.folder = Path(work.name)
        self.pairs = []
        self.metrics = []
        for index in range(4):
            project = f'consumer{index}'
            baseline = self.folder / f'{index}-base.xml'
            candidate = self.folder / f'{index}-candidate.xml'
            data = report(project=project) if index == 0 else report(('a', 2), project=project)
            baseline.write_text(data)
            candidate.write_text(data)
            self.pairs.append(dict(base=baseline.name, candidate=candidate.name,
                                   sha256=hashlib.sha256(baseline.read_bytes()).hexdigest()))
            self.metrics.append(dict(project=project, revision='c' * (64 if index else 40),
                                     platform=f'2.11.{index}', nullaway=index != 0, marked=index,
                                     packages=3, architecture='pass' if index else 'unverified', tests=index))

    def dashboard(self, metrics):
        pairs = self.folder / 'pairs.json'
        inputs = self.folder / 'metrics.json'
        pairs.write_text(json.dumps(self.pairs))
        inputs.write_text(json.dumps(metrics))
        result = subprocess.run([sys.executable, Path(__file__).with_name('quality_dashboard.py'),
                                 pairs, inputs], text=True, capture_output=True, timeout=10)
        self.assertNotIn(str(self.folder), result.stdout)
        self.assertNotIn('consumer', result.stderr)
        return result

    def test_matches_scope_to_the_correct_consumer_including_a_zero_baseline(self):
        result = self.dashboard(self.metrics[::-1])
        self.assertEqual(result.returncode, 0)
        first, second = result.stdout.split('consumer1', 1)
        self.assertIn('consumer0', first)
        self.assertIn('2.11.0', first)
        self.assertIn('0 / 3', first)
        self.assertIn('Unverified', first)
        self.assertIn('1 / 3', second)
        self.assertIn('2.11.1', second)
        self.assertIn('4.10.5', second)

    def test_generated_equals_remains_in_the_gate_without_exposing_classes(self):
        generated = 'private.jooq.generated.tables.Invoice'
        similar = 'private.jooq.generatedExtra.Invoice'
        xml = ET.fromstring(report(('a', 2), ('a', 2), ('b', 1), ('c', 2), ('d', 2), project='consumer0'))
        bugs = xml.findall('BugInstance')
        for bug in bugs[:4]:
            bug.set('type', 'EQ_DOESNT_OVERRIDE_EQUALS')
        for index in (0, 1, 4):
            ET.SubElement(bugs[index], 'Class', primary='true', classname=generated)
        ET.SubElement(bugs[2], 'Class', primary='true', classname=similar)
        ET.SubElement(bugs[2], 'Class', classname=generated)
        ET.ElementTree(xml).write(self.folder / '0-candidate.xml')

        result = self.dashboard(self.metrics)

        self.assertEqual(result.returncode, 1)
        self.assertIn('5 added', result.stdout)
        self.assertIn('1 / 4 / 0 / 0', result.stdout)
        self.assertNotIn('Invoice', result.stdout)
        self.assertIn('2 in jOOQ packages · 1 elsewhere · 1 unknown', result.stdout)

    def test_a_drop_in_total_cannot_hide_a_priority_increase(self):
        (self.folder / '1-candidate.xml').write_text(report(project='consumer1'))
        (self.folder / '2-candidate.xml').write_text(report(('a', 1), project='consumer2'))
        result = self.dashboard(self.metrics)
        self.assertEqual(result.returncode, 1)
        self.assertIn('1 raised', result.stdout)
        self.assertIn('1 removed', result.stdout)

    def test_unmatched_missing_or_impossible_measurements_never_produce_a_partial_report(self):
        for bad in (dict(project='consumer1'), dict(project='unknown'), dict(nullaway=1),
                    dict(marked=4), dict(packages=0), dict(marked=False), dict(tests=-1),
                    dict(tests=1), dict(architecture='pass'), dict(platform='latest'),
                    dict(revision='a' * 39), dict(architecture='ignored')):
            with self.subTest(bad=bad):
                result = self.dashboard([dict(self.metrics[0], **bad), *self.metrics[1:]])
                self.assertEqual(result.returncode, 2)
                self.assertEqual(result.stdout, '')
        self.assertEqual(self.dashboard(self.metrics[1:]).returncode, 2)
        self.pairs[-1]['sha256'] = 'f' * 64
        result = self.dashboard(self.metrics)
        self.assertEqual(result.returncode, 2)
        self.assertEqual(result.stdout, '')

    def test_xml_names_are_inert_and_failures_are_distinct_from_the_delta(self):
        self.metrics[0].update(project='<script>', architecture='fail', tests=1)
        xml = report(project='&lt;script&gt;')
        for field in ('base', 'candidate'):
            (self.folder / self.pairs[0][field]).write_text(xml)
        self.pairs[0]['sha256'] = hashlib.sha256(xml.encode()).hexdigest()
        result = self.dashboard(self.metrics)
        self.assertEqual(result.returncode, 0)
        self.assertNotIn('<script>', result.stdout)
        self.assertIn('&lt;script&gt;', result.stdout)
        self.assertIn('Failed', result.stdout)


if __name__ == '__main__':
    unittest.main()
