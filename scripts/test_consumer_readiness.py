import importlib.util
import pathlib
import sys
import unittest

SCRIPT = pathlib.Path(__file__).with_name('consumer-readiness.py')
SPEC = importlib.util.spec_from_file_location('consumer_readiness', SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = MODULE
SPEC.loader.exec_module(MODULE)


class ConsumerReadinessTest(unittest.TestCase):
    def test_pins_check_all_channels_and_allow_independent_deploy_tag(self):
        files = {
            'backend/settings.gradle.kts': 'id("seniordev.settings-conventions") version "2.3.4"',
            'backend/gradle.properties': 'platformVersion=2.3.4',
            'frontend/package.json': '{"dependencies":{"@dominiksienkiewicz/versions":"2.3.4"}}',
            '.github/workflows/ci.yml': 'uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/backend-ci.yml@v2.3.4',
            '.github/workflows/deploy.yml': 'uses: SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/verify-image.yml@deploy-v3.0.0',
        }
        self.assertEqual(MODULE.pin_status(files, 'full'), 'aligned (2.3.4)')
        files['frontend/package.json'] = '{"dependencies":{"@dominiksienkiewicz/versions":"^2.3.4"}}'
        self.assertEqual(MODULE.pin_status(files, 'full'), 'misaligned or non-exact')
        files['frontend/package.json'] = '{}'
        files['backend/gradle.properties'] = 'platformVersion=2.3.5'
        self.assertEqual(MODULE.pin_status(files, 'full'), 'misaligned or non-exact')

    def test_catalog_can_read_the_exact_platform_property(self):
        files = {
            'backend/settings.gradle.kts': 'from("pl.seniordeveloper:platform-catalog:${providers.gradleProperty("platformVersion").get()}")',
            'backend/gradle.properties': 'platformVersion=2.3.4',
        }
        self.assertEqual(MODULE.pin_status(files, 'full'), 'aligned (2.3.4)')
        del files['backend/gradle.properties']
        self.assertEqual(MODULE.pin_status(files, 'full'), 'misaligned or non-exact')

    def test_workflow_only_has_exact_pins_without_jvm_artifacts(self):
        files = {'.github/workflows/deploy.yml': 'uses: DominikSienkiewicz/Platform/.github/workflows/verify-image.yml@deploy-v3.0.0'}
        self.assertEqual(MODULE.pin_status(files, 'workflow-only'), 'exact deployment channel')
        for ref in ('v1', '3.0.0', 'main'):
            with self.subTest(ref=ref):
                files['.github/workflows/deploy.yml'] = f'uses: DominikSienkiewicz/Platform/.github/workflows/backend-ci.yml@{ref}'
                self.assertEqual(MODULE.pin_status(files, 'workflow-only'), 'misaligned or non-exact')

    def test_static_declarations_never_satisfy_adr_exit_criteria(self):
        text = MODULE.readiness_decision()
        self.assertIn('ADR-0032: not established', text)
        self.assertIn('ADR-0005: not established', text)


if __name__ == '__main__':
    unittest.main()
