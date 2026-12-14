#!/usr/bin/env python3
"""Targeted unit tests for scripts/ci-plan.py."""

import importlib.util
import io
import os
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

SPEC = importlib.util.spec_from_file_location(
    "ci_plan", Path(__file__).resolve().parent / "ci-plan.py"
)
ci_plan = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(ci_plan)


class CiPlanTest(unittest.TestCase):
    def test_changelog_selects_docs_and_templates(self) -> None:
        self.assertEqual(ci_plan.checks_for("CHANGELOG.md"), {"docs", "templates"})

    def test_shell_test_selects_templates(self) -> None:
        self.assertEqual(ci_plan.checks_for("scripts/example.test.sh"), {"templates"})

    def test_regular_markdown_selects_docs_only(self) -> None:
        self.assertEqual(ci_plan.checks_for("docs/tour.md"), {"docs"})

    def test_workflow_dispatch_with_full_runs_full_ci(self) -> None:
        buf = io.StringIO()
        with (
            mock.patch.dict(os.environ, {"CI_EVENT": "workflow_dispatch", "CI_FULL": "true"}, clear=True),
            redirect_stdout(buf),
        ):
            ci_plan.main()
        lines = dict(line.split("=", 1) for line in buf.getvalue().strip().splitlines())
        self.assertEqual(lines["full"], "true")
        for check in ci_plan.CHECKS:
            self.assertEqual(lines[check], "true")


if __name__ == "__main__":
    unittest.main()
