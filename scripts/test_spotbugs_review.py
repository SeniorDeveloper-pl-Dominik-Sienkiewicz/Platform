"""Reviewed findings must never hide regressions or disclose private XML data."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

from test_spotbugs_delta import report


def scan(*findings):
    root = ET.fromstring(report(*[(key, priority) for _, key, priority in findings], project='private'))
    for bug, (rule, _, _) in zip(root.findall('BugInstance'), findings):
        bug.set('type', rule)
        ET.SubElement(bug, 'Class', primary='true', classname='private.jooq.generated.Record')
    return ET.tostring(root)


EQ = 'EQ_DOESNT_OVERRIDE_EQUALS'
OUT = 'EI_EXPOSE_REP'
IN = 'EI_EXPOSE_REP2'


class ReviewTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        folder = Path(temp.name)
        self.base = folder / 'private-base.xml'
        self.current = folder / 'private-current.xml'
        self.review = folder / 'private.json'
        self.base.write_bytes(scan((EQ, 'a', 2), (OUT, 'b', 2), (IN, 'c', 2), ('OTHER', 'd', 2)))
        self.current.write_bytes(self.base.read_bytes())
        self.entries = [[EQ, 'a', 'generated'], [OUT, 'b', 'snapshot'], [IN, 'c', 'dependency']]
        self.digest = hashlib.sha256(self.base.read_bytes()).hexdigest()

    def compare(self, status):
        result = subprocess.run([sys.executable, '-B', Path(__file__).with_name('spotbugs_delta.py'),
                                 '--review', self.review, self.base, self.current],
                                text=True, capture_output=True, timeout=10)
        self.assertNotIn('private', result.stdout + result.stderr)
        self.assertNotIn('Traceback', result.stderr)
        self.assertEqual(result.returncode, status)
        if status == 2:
            self.assertEqual(result.stdout, '')
            return
        header, row = result.stdout.splitlines()
        return dict(zip(header.split(), map(int, row.split()), strict=True))

    def classify(self, entries, status):
        self.review.write_text(json.dumps(dict(sha256=self.digest, entries=entries)))
        return self.compare(status)

    def test_retained_findings_are_partitioned_without_subtracting_from_total(self):
        row = self.classify(self.entries, 0)
        self.assertEqual([row[k] for k in ('current', 'generated', 'snapshot', 'dependency',
                                           'unclassified', 'new_or_raised')], [4, 1, 1, 1, 1, 0])

    def test_escalations_duplicates_replacements_and_removals(self):
        self.current.write_bytes(scan((EQ, 'a', 1), (OUT, 'b', 2), (OUT, 'b', 3), (IN, 'e', 2)))
        row = self.classify(self.entries, 1)
        self.assertEqual([row[k] for k in ('generated', 'snapshot', 'dependency', 'unclassified',
                                           'added', 'removed', 'raised', 'new_or_raised')],
                         [0, 1, 0, 0, 2, 2, 1, 3])

    def test_generated_classification_needs_primary_class_evidence_on_both_sides(self):
        changed = self.base.read_bytes().replace(b'private.jooq.generated.Record', b'private.Manual', 1)
        self.current.write_bytes(changed)
        row = self.classify(self.entries, 0)
        self.assertEqual((row['generated'], row['unclassified']), (0, 2))
        self.base.write_bytes(changed)
        self.digest = hashlib.sha256(changed).hexdigest()
        self.classify(self.entries, 2)

    def test_ambiguous_candidate_cannot_transfer_review_to_a_different_class(self):
        duplicated = scan((EQ, 'a', 1), (EQ, 'a', 2))
        self.current.write_bytes(duplicated.replace(b'private.jooq.generated.Record',
                                                   b'private.Manual', 1))
        row = self.classify(self.entries, 1)
        self.assertEqual((row['generated'], row['unclassified'], row['new_or_raised']), (0, 1, 1))

    def test_different_primary_class_requires_fresh_review_even_with_same_hash(self):
        self.current.write_bytes(self.base.read_bytes().replace(b'generated.Record', b'generated.Other'))
        row = self.classify(self.entries, 0)
        self.assertEqual(row['unclassified'], 4)

    def test_unknown_ambiguous_and_incompatible_reviews_are_rejected(self):
        for entries in [self.entries * 2, [[OUT, 'a', 'snapshot']], [[OUT, 'b', 'generated']],
                        [[EQ, 'a', 'unknown']], [[IN, 'c']], [None], [[[], 'c', 'dependency']]]:
            with self.subTest(entries=entries):
                self.classify(entries, 2)
        self.base.write_bytes(scan((EQ, 'a', 2), (EQ, 'a', 2)))
        self.digest = hashlib.sha256(self.base.read_bytes()).hexdigest()
        self.classify(self.entries[:1], 2)

    def test_invalid_evidence_never_prints_a_partial_result(self):
        self.classify([], 0)
        self.review.write_text('{"sha256":"private","entries":[],"entries":[]}')
        self.compare(2)
        self.review.write_bytes(b' ' * 1048577)
        self.compare(2)
        self.current.write_text(report(missing=1, project='private'))
        self.classify(self.entries, 2)
        self.current.write_bytes(self.base.read_bytes())
        self.digest = '0' * 64
        self.classify(self.entries, 2)


if __name__ == '__main__':
    unittest.main()
