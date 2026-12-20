#!/usr/bin/env python3
import unittest

from test_consumer_readiness import MODULE


class WorkflowAlignmentTest(unittest.TestCase):
    def test_incomplete_or_obsolete_release_is_not_aligned(self):
        prefix = "uses: 'DominikSienkiewicz/Platform/.github/workflows/"
        for ref in ('', 'v1', 'v2.3.3', 'v2.3.4-snapshot', 'deploy-v2.3.4'):
            with self.subTest(ref=ref):
                files = {
                    '.github/workflows/ci.yml': f"{prefix}backend-ci.yml@{ref}'",
                    '.github/workflows/verify.yml': f"{prefix}verify-image.yml@deploy-v1.2.3'",
                }
                self.assertEqual(MODULE.pin_status(files, 'workflow-only', '2.3.4'), 'misaligned or non-exact')

    def test_only_the_deployment_channel_can_move_independently(self):
        prefix = 'uses: DominikSienkiewicz/Platform/.github/workflows/'
        files = {
            '.github/workflows/verify.yml': prefix + 'verify-image.yml@deploy-v1.2.3',
            '.github/workflows/build.yml': prefix + 'backend-ci.yml@v2.3.4',
        }
        self.assertEqual(MODULE.pin_status(files, 'workflow-only', '2.3.4'), 'aligned (2.3.4)')
        del files['.github/workflows/build.yml']
        self.assertEqual(MODULE.pin_status(files, 'workflow-only', '2.3.4'), 'exact deployment channel')
        self.assertEqual(MODULE.pin_status({}, 'workflow-only', '2.3.4'), 'no recognized pin')


if __name__ == '__main__':
    unittest.main()
