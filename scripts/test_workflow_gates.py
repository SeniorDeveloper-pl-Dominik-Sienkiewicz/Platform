#!/usr/bin/env python3
"""Targeted unit tests for the marked script blocks of the reusable workflows.

Each test cuts a block out of the workflow file and runs it in a throwaway Git repository,
so the tested text is the text consumers run.
"""

import os
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parent.parent / ".github" / "workflows"

GRADLEW = """#!/usr/bin/env bash
# Reports every requested class as red while src/main still holds the word "bug".
previous=""
for argument in "$@"; do
  if [ "$previous" = "--tests" ]; then
    failures=0
    if grep -rq bug src/main 2>/dev/null; then failures=1; fi
    mkdir -p build/test-results/test
    echo "<testsuite name=\\"$argument\\" tests=\\"1\\" failures=\\"$failures\\" errors=\\"0\\">" \\
      > "build/test-results/test/TEST-$argument.xml"
  fi
  previous="$argument"
done
"""


def block(workflow: str, name: str) -> str:
    text = (WORKFLOWS / workflow).read_text(encoding="utf-8")
    found = re.search(rf"^ *# >>> {name}\n(.*?)^ *# <<< {name}$", text, re.S | re.M)
    assert found, f"{workflow} has no block {name}"
    return textwrap.dedent(found.group(1))


class Repository:
    def __init__(self, root: Path) -> None:
        self.root = root
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "user.name", "Test")
        self.git("config", "core.hooksPath", "/dev/null")
        self.git("config", "commit.gpgsign", "false")

    def git(self, *arguments: str) -> str:
        return subprocess.run(
            ["git", *arguments], cwd=self.root, check=True, capture_output=True, text=True
        ).stdout.strip()

    def commit(self, message: str, files: dict[str, str | None]) -> str:
        for name, content in files.items():
            path = self.root / name
            if content is None:
                path.unlink()
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(textwrap.dedent(content), encoding="utf-8")
            if path.name == "gradlew":
                path.chmod(0o755)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)
        return self.git("rev-parse", "HEAD")


class GateTest(unittest.TestCase):
    def setUp(self) -> None:
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        (root / "repository").mkdir()
        self.summary = root / "summary.md"
        self.temporary = root
        self.repository = Repository(root / "repository")

    def environment(self, base: str, head: str) -> dict[str, str]:
        return os.environ | {
            "BASE_SHA": base,
            "HEAD_SHA": head,
            "RUNNER_TEMP": str(self.temporary),
            "GITHUB_STEP_SUMMARY": str(self.summary),
        }


class RedProofTest(GateTest):
    PRODUCTION = "backend/src/main/java/app/Price.java"
    TEST = "backend/src/test/java/app/PriceTest.java"

    def setUp(self) -> None:
        super().setUp()
        self.base = self.repository.commit(
            "feat: start",
            {"backend/gradlew": GRADLEW, self.PRODUCTION: "bug", "ios/App.swift": "old", "backend/.gitignore": "build/\n"},
        )

    def prove(self, head: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["bash", "-c", block("backend-ci.yml", "red-proof")],
            cwd=self.repository.root / "backend",
            env=self.environment(self.base, head) | {"RED_PROOF_TASKS": "test"},
            capture_output=True,
            text=True,
            check=False,
        )

    def test_fix_with_a_test_that_is_red_on_the_parent_passes(self) -> None:
        result = self.prove(self.repository.commit("fix: price", {self.PRODUCTION: "ok", self.TEST: "test"}))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_backend_fix_without_a_test_fails(self) -> None:
        result = self.prove(self.repository.commit("fix: price", {self.PRODUCTION: "ok"}))
        self.assertEqual(result.returncode, 1)
        self.assertIn("PLAT-RED-001", result.stdout)

    def test_backend_fix_with_a_test_green_on_the_parent_fails(self) -> None:
        self.base = self.repository.commit("feat: clean", {self.PRODUCTION: "fine"})
        result = self.prove(self.repository.commit("fix: price", {self.PRODUCTION: "ok", self.TEST: "test"}))
        self.assertEqual(result.returncode, 1)
        self.assertIn("PLAT-RED-002", result.stdout)

    def test_fix_outside_the_backend_has_nothing_to_prove(self) -> None:
        result = self.prove(self.repository.commit("fix(ios): label", {"ios/App.swift": "new"}))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_fix_of_a_test_alone_has_nothing_to_prove(self) -> None:
        self.base = self.repository.commit("feat: clean", {self.PRODUCTION: "fine"})
        result = self.prove(self.repository.commit("fix(test): flaky clock", {self.TEST: "test"}))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_main_sources_of_another_build_are_not_the_backend(self) -> None:
        result = self.prove(self.repository.commit("fix(android): label", {"android/app/src/main/App.kt": "new"}))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


class TestWeakeningTest(GateTest):
    JAVA = "backend/src/test/java/app/PriceTest.java"
    BEFORE = """
        class PriceTest {
          @Test
          void roundsUp() {
            assertThat(price(1)).isEqualTo(2);
          }

          @Test
          void rejectsNegative() {
            assertThrows(IllegalArgumentException.class, () -> price(-1));
          }
        }
        """

    def setUp(self) -> None:
        super().setUp()
        self.base = self.repository.commit("feat: start", {self.JAVA: self.BEFORE, "web/price.test.ts": "it('adds', () => {\n  expect(add(1)).toBe(2);\n});\n"})

    def report(self, files: dict[str, str | None]) -> str:
        head = self.repository.commit("feat: change", files)
        result = subprocess.run(
            [sys.executable, "-I", "-c", block("test-weakening.yml", "test-weakening")],
            cwd=self.repository.root,
            env=self.environment(self.base, head),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout

    def test_new_test_is_not_reported(self) -> None:
        added = self.BEFORE.replace("class PriceTest {", "class PriceTest {\n  @Test\n  void isFree() {\n    assertThat(price(0)).isZero();\n  }\n")
        self.assertNotIn("PLAT-TEST-001", self.report({self.JAVA: added}))

    def test_removed_test_is_reported(self) -> None:
        kept = self.BEFORE.split("@Test\n          void rejectsNegative")[0] + "}\n"
        self.assertIn("rejectsNegative", self.report({self.JAVA: kept}))

    def test_deleted_test_file_is_reported(self) -> None:
        self.assertIn("roundsUp", self.report({self.JAVA: None}))

    def test_moved_test_is_not_reported(self) -> None:
        moved = self.JAVA.replace("PriceTest", "CostTest")
        self.assertNotIn("PLAT-TEST-001", self.report({self.JAVA: None, moved: self.BEFORE.replace("PriceTest", "CostTest")}))

    def test_changed_expectation_is_reported(self) -> None:
        self.assertIn("isEqualTo(2)", self.report({self.JAVA: self.BEFORE.replace("isEqualTo(2)", "isEqualTo(1)")}))

    def test_reformatted_assertion_is_not_reported(self) -> None:
        self.assertNotIn("PLAT-TEST-001", self.report({self.JAVA: self.BEFORE.replace("    assertThat", "        assertThat")}))

    def test_disabled_test_is_reported(self) -> None:
        self.assertIn("@Disabled", self.report({self.JAVA: self.BEFORE.replace("@Test\n          void rounds", "@Disabled\n          @Test\n          void rounds")}))

    def test_skipped_typescript_test_is_reported(self) -> None:
        self.assertIn("it.skip", self.report({"web/price.test.ts": "it.skip('adds', () => {\n  expect(add(1)).toBe(2);\n});\n"}))

    def test_python_tests_are_compared(self) -> None:
        source = "def test_total():\n    assert total(1) == 2\n\n\ndef test_empty():\n    with pytest.raises(ValueError):\n        total()\n"
        self.base = self.repository.commit("feat: python", {"tests/test_total.py": source})
        weaker = "@pytest.mark.skip\ndef test_total():\n    assert total(1) == 2\n"
        output = self.report({"tests/test_total.py": weaker})
        self.assertIn("test_empty", output)
        self.assertIn("pytest.raises", output)
        self.assertIn("pytest.mark.skip", output)

    def test_swift_tests_are_compared(self) -> None:
        source = "func testTotal() {\n  XCTAssertEqual(total(1), 2)\n}\n@Test func empty() {\n  #expect(total() == 0)\n}\n"
        self.base = self.repository.commit("feat: swift", {"AppTests/TotalTests.swift": source})
        output = self.report({"AppTests/TotalTests.swift": "func testTotal() throws {\n  throw XCTSkip()\n}\n"})
        for expected in ("empty", "XCTAssertEqual(total(1), 2)", "#expect(total() == 0)", "XCTSkip"):
            self.assertIn(expected, output)

    def test_production_code_is_ignored(self) -> None:
        self.assertNotIn("PLAT-TEST-001", self.report({"backend/src/main/java/app/Price.java": "class Price { void assertValid() {} }"}))


class MutationSummaryTest(GateTest):
    XML = """<mutations>
      <mutation status="KILLED"><mutatedClass>app.plan.Week</mutatedClass><lineNumber>3</lineNumber></mutation>
      <mutation status="SURVIVED"><mutatedClass>app.plan.Week</mutatedClass><sourceFile>Week.java</sourceFile><mutatedMethod>days</mutatedMethod><lineNumber>7</lineNumber><description>changed conditional boundary</description></mutation>
    </mutations>"""

    def summarise(self) -> str:
        subprocess.run(
            [sys.executable, "-I", "-c", block("mutation.yml", "mutation-summary")],
            cwd=self.repository.root,
            env=self.environment("", ""),
            check=True,
        )
        return self.summary.read_text(encoding="utf-8")

    def test_summary_counts_by_package_and_lists_survivors(self) -> None:
        report = self.repository.root / "backend/build/reports/pitest/mutations.xml"
        report.parent.mkdir(parents=True)
        report.write_text(self.XML, encoding="utf-8")
        summary = self.summarise()
        self.assertIn("| `app.plan` | 1 | 2 | 50% |", summary)
        self.assertIn("`app.plan.Week.days:7`", summary)

    def test_missing_report_is_stated(self) -> None:
        self.assertIn("No PIT report", self.summarise())


if __name__ == "__main__":
    unittest.main()
