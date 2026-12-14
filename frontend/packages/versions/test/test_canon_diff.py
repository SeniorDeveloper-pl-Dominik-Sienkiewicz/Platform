#!/usr/bin/env python3
"""Unit tests for frontend/packages/versions/bin/canon_diff.py."""

import sys
import unittest
from pathlib import Path

BIN_DIR = Path(__file__).resolve().parent.parent / "bin"
sys.path.insert(0, str(BIN_DIR))

import canon_diff  # noqa: E402


class CanonDiffTest(unittest.TestCase):
    def test_formatter_and_linter_change_triggers_consumer_action(self) -> None:
        old = canon_diff.catalog_from_text('[versions]\ncheckstyle = "14.4.0"\n')
        new = canon_diff.catalog_from_text('[versions]\ncheckstyle = "14.5.0"\n')
        changes = canon_diff.catalog_changes(old, new)
        self.assertEqual(len(changes), 1)
        self.assertIsNotNone(changes[0].action)
        self.assertIn("./gradlew format", changes[0].action)
        self.assertIn("Checkstyle", changes[0].action)

    def test_tool_major_bump_triggers_action_but_minor_does_not(self) -> None:
        old = canon_diff.catalog_from_text('[versions]\ngradle = "9.9.3"\n')
        minor = canon_diff.catalog_from_text('[versions]\ngradle = "9.10.0"\n')
        major = canon_diff.catalog_from_text('[versions]\ngradle = "10.0.0"\n')
        self.assertIsNone(canon_diff.catalog_changes(old, minor)[0].action)
        self.assertIsNotNone(canon_diff.catalog_changes(old, major)[0].action)

    def test_bom_patch_floor_raise_is_informational_only(self) -> None:
        bom_text = """
        dependencies {
            api(platform(libs.spring.boot.bom))
            constraints {
                api("org.apache.tomcat.embed:tomcat-embed-core:${libs.versions.tomcat.get()}")
            }
        }
        """
        old_cat = canon_diff.catalog_from_text('[versions]\ntomcat = "11.0.29"\n')
        new_cat = canon_diff.catalog_from_text('[versions]\ntomcat = "11.0.30"\n')
        old_bom = canon_diff.bom_from_text(bom_text)
        new_bom = canon_diff.bom_from_text(bom_text)
        changes = canon_diff.bom_changes(old_bom, new_bom, old_cat, new_cat)
        self.assertTrue(any("11.0.29" in c.line and "11.0.30" in c.line for c in changes))
        self.assertEqual([c for c in changes if c.action], [])

    def test_bom_import_removal_triggers_consumer_action(self) -> None:
        old_bom = canon_diff.bom_from_text(
            "dependencies {\n  api(platform(libs.spring.boot.bom))\n  api(platform(libs.spring.ai.bom))\n}\n"
        )
        new_bom = canon_diff.bom_from_text("dependencies {\n  api(platform(libs.spring.boot.bom))\n}\n")
        cat = canon_diff.catalog_from_text("[versions]\n")
        changes = canon_diff.bom_changes(old_bom, new_bom, cat, cat)
        actions = [c.action for c in changes if c.action]
        self.assertEqual(len(actions), 1)
        self.assertIn("spring.ai.bom", changes[0].line)


if __name__ == "__main__":
    unittest.main()
