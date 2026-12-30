#!/usr/bin/env python3
"""Targeted unit tests for the marked script blocks of the reusable workflows.

Each test cuts a block out of the workflow file and runs it in a throwaway Git repository,
so the tested text is the text consumers run.
"""

import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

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


class NextJdkBytecodeTest(unittest.TestCase):
    def scan(self, log: str | None, build: str = "success") -> tuple[subprocess.CompletedProcess[str], str]:
        with tempfile.TemporaryDirectory() as directory:
            build_log = Path(directory) / "build.log"
            output = Path(directory) / "output"
            output.touch()
            if log is not None:
                build_log.write_text(log, encoding="utf-8")
            result = subprocess.run(
                ["bash", "-c", block("upstream-canary.yml", "scan-unread-bytecode")],
                env=os.environ | {
                    "BUILD_LOG": str(build_log),
                    "GITHUB_OUTPUT": str(output),
                    "NEXT": "28",
                    "BUILD": build,
                },
                capture_output=True,
                text=True,
                check=False,
            )
            return result, output.read_text(encoding="utf-8")

    def test_incompatible_bytecode_fails_and_identifies_tools(self) -> None:
        for diagnostic in (
            "java.lang.IllegalArgumentException: Unsupported class file major version 72",
            "java.lang.UnsupportedClassVersionError: Example has been compiled by a more recent "
            "version of the Java Runtime (class file version 72.0)",
        ):
            with self.subTest(diagnostic=diagnostic):
                result, output = self.scan(
                    f"{diagnostic}\n    at org.jacoco.core.instr.Instrumenter.instrument(Instrumenter.java:1)\n"
                    f"{diagnostic}\n    at edu.umd.cs.findbugs.FindBugs2.execute(FindBugs2.java:1)\n"
                    f"{diagnostic}\n    at example.OtherTool.read(OtherTool.java:1)\n"
                    "BUILD SUCCESSFUL\n"
                )
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertIn("tools=JaCoCo, SpotBugs, an unidentified tool\n", output)

    def test_missing_or_empty_log_fails_after_successful_build(self) -> None:
        for log in (None, ""):
            with self.subTest(log=log):
                result, output = self.scan(log)
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertIn("log_missing=true\n", output)
                self.assertIn("build log", result.stdout)

    def test_missing_or_empty_log_after_failed_build_leaves_original_failure(self) -> None:
        for log in (None, ""):
            with self.subTest(log=log):
                result, output = self.scan(log, build="failure")
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertNotIn("log_missing=true", output)

    def test_clean_build_log_passes(self) -> None:
        result, output = self.scan("BUILD SUCCESSFUL\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("tools=\n", output)


SCRIPT = Path(__file__).resolve().with_name("next-jdk-summary.py")


class NextJdkSummaryTest(unittest.TestCase):
    def run_summary(self, log: str | None, ea: str = "success", lombok: str = "success",
                    artifacts: bool = False, tests: str = "1", spotbugs_errors: str = "0",
                    tools: str = "", test_prolog: str = "") -> tuple[subprocess.CompletedProcess[str], str]:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            if log is not None:
                (root / "build.log").write_text(log)
            if artifacts:
                reports = root / "app/build/reports/spotbugs"
                reports.mkdir(parents=True)
                for name in ("main", "test"):
                    (reports / f"{name}.xml").write_text(
                        f'<BugCollection><Errors errors="{spotbugs_errors}"/>'
                        '<FindBugsSummary total_classes="1"/></BugCollection>'
                    )
                results = root / "app/build/test-results/test"
                results.mkdir(parents=True)
                (results / "TEST-Greeting.xml").write_text(
                    f'{test_prolog}<testsuite tests="{tests}" skipped="0" errors="0" failures="0"/>'
                )
                jacoco = root / "app/build/jacoco"
                jacoco.mkdir(parents=True)
                (jacoco / "test.exec").write_bytes(b"execution data")
                (root / "lombok.log").write_text("> Task :compileJava\nBUILD SUCCESSFUL\n")
            summary = root / "summary.md"
            summary.touch()
            result = subprocess.run(
                ["python3", str(SCRIPT)],
                env=os.environ | {
                    "EA": ea, "NEXT": "28", "CANON": "27", "BUILD": "success",
                    "LOMBOK": lombok, "LOMBOK_VERSION": "1.18.48", "BYTECODE": "success",
                    "TOOLS": tools, "BUILD_LOG": str(root / "build.log"),
                    "LOMBOK_LOG": str(root / "lombok.log"),
                    "APP": str(root / "app"), "GITHUB_STEP_SUMMARY": str(summary),
                },
                capture_output=True, text=True, check=False,
            )
            return result, summary.read_text()

    def test_no_ea_is_not_verified(self):
        result, summary = self.run_summary(None, ea="failure")
        self.assertIn("EA unavailable", summary)
        self.assertNotIn("PASS", summary)
        self.assertEqual(result.returncode, 0)

    def test_missing_log_and_skipped_tasks_cannot_be_pass(self):
        for log in (None, "BUILD SUCCESSFUL\n", "> Task :compileJava UP-TO-DATE\n"):
            with self.subTest(log=log):
                result, summary = self.run_summary(log)
                self.assertIn("| Compilation | EA 28 | NOT VERIFIED |", summary)
                self.assertIn("| SpotBugs | EA 28 | NOT VERIFIED |", summary)
                self.assertIn("| JaCoCo | EA 28 | NOT VERIFIED |", summary)
                self.assertNotEqual(result.returncode, 0)

    COMPLETE_LOG = "\n".join(f"> Task :{task}" for task in (
        "compileJava", "compileTestJava", "test", "checkstyleMain", "checkstyleTest", "spotbugsMain", "spotbugsTest",
    )) + "\nBUILD SUCCESSFUL\n"

    def test_complete_run_reports_each_tool_with_correct_toolchain(self):
        result, summary = self.run_summary(self.COMPLETE_LOG, artifacts=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(summary.count("| PASS |"), 6)
        self.assertIn("| Checkstyle | Canon 27 | PASS |", summary)

    def test_report_only_spotbugs_errors_are_failures(self):
        result, summary = self.run_summary(self.COMPLETE_LOG, artifacts=True, spotbugs_errors="1")
        self.assertIn("| SpotBugs | EA 28 | FAIL |", summary)
        self.assertNotEqual(result.returncode, 0)

    def test_rejects_doctype_in_gradle_reports(self):
        result, summary = self.run_summary(
            self.COMPLETE_LOG, artifacts=True, test_prolog="<!DOCTYPE testsuite>"
        )
        self.assertIn("| Tests | EA 28 | NOT VERIFIED |", summary)
        self.assertNotEqual(result.returncode, 0)

    def test_malformed_test_count_is_unverified(self):
        result, summary = self.run_summary(self.COMPLETE_LOG, artifacts=True, tests="?")
        self.assertIn("| Tests | EA 28 | NOT VERIFIED |", summary)
        self.assertNotEqual(result.returncode, 0)

    def test_instrumentation_failure_is_reported_even_with_execution_data(self):
        result, summary = self.run_summary(self.COMPLETE_LOG, artifacts=True, tools="JaCoCo")
        self.assertIn("| JaCoCo | EA 28 | FAIL |", summary)
        self.assertNotEqual(result.returncode, 0)

    def test_lombok_failure_identifies_tool(self):
        result, summary = self.run_summary(None, lombok="failure")
        self.assertIn("| Lombok 1.18.48 | EA 28 | FAIL |", summary)
        self.assertNotEqual(result.returncode, 0)


class CiDigestTest(unittest.TestCase):
    """The failure digest names what stopped the build, so an advisory Checkstyle warning is not an error in it."""

    def test_checkstyle_warnings_are_not_reported_as_failures(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            report = root / "build/reports/checkstyle/main.xml"
            report.parent.mkdir(parents=True)
            report.write_text(
                f'<checkstyle><file name="{root}/src/main/java/A.java">'
                '<error line="3" severity="warning" message="long method" source="x.MethodLengthCheck"/>'
                '<error line="9" severity="error" message="needs braces" source="x.NeedBracesCheck"/>'
                "</file></checkstyle>",
                encoding="utf-8",
            )
            summary = root / "summary.md"
            result = subprocess.run(
                [sys.executable, "-c", block("backend-ci.yml", "ci-digest")],
                cwd=root,
                env={"PATH": os.environ["PATH"], "GITHUB_WORKSPACE": str(root), "GITHUB_STEP_SUMMARY": str(summary)},
                check=True, capture_output=True, text=True,
            )
            self.assertIn("title=Checkstyle NeedBraces::needs braces", result.stdout)
            self.assertNotIn("MethodLength", result.stdout + summary.read_text(encoding="utf-8"))


class AttachGeneratedTest(GateTest):
    DOCKERFILE = "templates/db/migrate/Dockerfile"
    PIN = f"ADD --checksum=sha256:{'a' * 64} --chmod=0444 https://repo.maven.apache.org/maven2/org/example/a/1/a-1.jar lib/\n"
    BLOCK = f"# BEGIN verified migration classpath\n{PIN}# END verified migration classpath\n"
    BUILD = "RUN javac Main.java\n"
    SOURCE = f'FROM builder\n{BLOCK}{BUILD}ENTRYPOINT ["java"]\n'

    def attach(self, old: str, new: str) -> tuple[int, bool]:
        self.repository.git("rm", "-rfq", "--ignore-unmatch", ".")
        head = self.repository.commit("build: start", {"README.md": old + new, self.DOCKERFILE: self.SOURCE})
        path = self.repository.root / self.DOCKERFILE
        path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")
        (self.temporary / "result").mkdir(exist_ok=True)
        (self.temporary / "result/generated.patch").write_text(self.repository.git("diff") + "\n", encoding="utf-8")
        self.repository.git("checkout", "--", ".")
        called = self.temporary / "called"
        stub = self.temporary / "bin/gh"
        stub.parent.mkdir(exist_ok=True)
        stub.write_text(f"#!/bin/sh\ncat > /dev/null\ntouch '{called}'\n", encoding="utf-8")
        stub.chmod(0o755)
        result = subprocess.run(
            ["bash", "-e", "-c", block("daily-dependencies.yml", "attach-generated")],
            cwd=self.repository.root,
            env=self.environment(head, head) | {
                "PATH": f"{stub.parent}:{os.environ['PATH']}", "BRANCH": "renovate/test",
                "EXPECTED_HEAD": head, "GITHUB_REPOSITORY": "example/platform",
            },
            capture_output=True, text=True, check=False,
        )
        return result.returncode, called.exists()

    def test_generated_classpath_change_is_committed(self) -> None:
        self.assertEqual(self.attach(self.PIN, self.PIN.replace("a" * 64, "b" * 64)), (0, True))

    def test_executable_change_is_rejected(self) -> None:
        for name, old, new in (
            ("entrypoint", '"java"', '"sh"'),
            ("moved block", self.BLOCK + self.BUILD, self.BUILD + self.BLOCK),
            ("second block", self.BUILD, self.BUILD + self.BLOCK),
            ("instruction in the block", self.PIN, self.PIN + "RUN sh\n"),
        ):
            with self.subTest(name):
                self.assertEqual(self.attach(old, new), (1, False))


class ReleaseImagesTest(unittest.TestCase):
    OWNER = "seniordeveloper-pl-dominik-sienkiewicz"
    APP = "skillsprintplus"
    SHA = "a" * 40
    DIGEST = "sha256:" + hashlib.sha256(b"manifest").hexdigest()

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.output = self.root / "output"
        self.env = {
            "PATH": os.environ["PATH"], "GHCR_OWNER": self.OWNER, "GITHUB_SHA": self.SHA,
            "GITHUB_REPOSITORY": f"{self.OWNER}/{self.APP}", "GITHUB_REF": "refs/heads/release",
            "GITHUB_EVENT_NAME": "push", "GITHUB_OUTPUT": str(self.output),
        }
        self.inputs = {
            "app-name": self.APP, "scan-images": True, "single-image": False, "image-only": False,
            "has-migrate": False, "has-worker": False, "migrate-image-suffix": "migrate",
            "migrate-tag-source": "backend", "image-directory": ".", "scan-severity": "high",
            "service-images": "",
        }
        self.manifest = {
            "schema": 1, "source": "b" * 40, "application": self.APP, "iosMode": "none",
            "components": {"database": "1.2.3"},
        }
        self.write("backend/migrate/Dockerfile", "FROM scratch")
        self.write("backend/migrate/VERSION", "1.2.3\n")

    def write(self, name, content):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)

    def select(self, components, **changes):
        self.write(".release/manifest.json", json.dumps(self.manifest))
        inputs = self.inputs | changes | {"components": components}
        return subprocess.run(
            ["bash", "-c", block("deploy.yml", "versions")], cwd=self.root, capture_output=True, text=True,
            env=self.env | {"COMPONENTS": components, "RELEASE_INPUTS": json.dumps(inputs),
                            "MIGRATE_TAG_SOURCE": "backend"},
        )

    def test_database_needs_no_application_build_or_package_credentials(self):
        result = self.select("database")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('plan={"database":"1.2.3"}', self.output.read_text())
        preflight = subprocess.run(["bash", "-c", block("deploy.yml", "preflight")],
                                   env=self.env | {"COMPONENTS": "database"}, capture_output=True)
        self.assertEqual(preflight.returncode, 0, preflight.stdout)

    def test_versions_follow_the_exact_server_subset(self):
        self.write("backend/gradle.properties", "version=2.0.0\n")
        self.write("backend/Dockerfile", "FROM scratch")
        self.write("frontend/package.json", '{"version":"0.4.0"}')
        self.write("frontend/Dockerfile", "FROM scratch")
        self.write("media-renderer/package.json", '{"version":"1.5.0"}')
        self.write("media-renderer/Dockerfile", "FROM scratch")
        versions = {"backend": "2.0.0", "frontend": "0.4.0", "media-renderer": "1.5.0", "database": "1.2.3"}
        for names in [*versions, " ".join(versions)]:
            with self.subTest(names=names):
                selected = {name: versions[name] for name in names.split()}
                self.manifest.update(components=selected | {"ios": "3.2.1"}, iosMode="testflight")
                service = "media-renderer" if "media-renderer" in selected else ""
                result = self.select(names, **{"service-images": service})
                self.assertEqual(result.returncode, 0, result.stderr)
                outputs = dict(line.split("=", 1) for line in self.output.read_text().splitlines())
                self.assertEqual(json.loads(outputs["plan"]), selected)

    def test_full_source_ids_match_the_repository_object_format(self):
        for app, size in (("skillsprintplus", 64), ("hybridathleteapp", 40)):
            self.env.update(GITHUB_REPOSITORY=f"{self.OWNER}/{app}", GITHUB_SHA="a" * size)
            self.manifest.update(application=app)
            for length in (39, 40, 41, 63, 64, 65):
                with self.subTest(app=app, length=length):
                    self.manifest.update(source="b" * length)
                    result = self.select("database", **{"app-name": app})
                    self.assertEqual(result.returncode == 0, length == size, result.stderr)

    def test_database_build_and_blocking_scans_share_the_same_digest(self):
        env = self.env | {"COMPONENTS": "database", "REGISTRY": "ghcr.io", "APP": self.APP,
                          "OWNER": self.OWNER, "RUNNER_TEMP": str(self.root), "PREVIOUS": "{}",
                          "PLAN": json.dumps(self.manifest["components"]), "SCAN_SEVERITY": "high",
                          "GRYPE": "grype", "DIGEST": self.DIGEST}
        stub = """
        docker() {
          echo "$*" >> calls
          while [[ "$1" != --metadata-file ]]; do shift; done
          printf '{"containerimage.digest":"%s"}' "$DIGEST" > "$2"
        }
        grype() { echo "$*" >> calls; return 1; }
        trivy() { echo "$*" >> calls; return 1; }
        """

        def step(name):
            return subprocess.run(["bash", "-c", textwrap.dedent(stub) + block("deploy.yml", name)],
                                  env=env, cwd=self.root, capture_output=True, text=True, timeout=5)

        result = step("release-build")
        self.assertEqual(result.returncode, 0, result.stderr)
        env["SELECTED"] = self.output.read_text().split("=", 1)[1]
        self.assertEqual(step("image-digests").returncode, 0)
        outputs = dict(line.split("=", 1) for line in self.output.read_text().splitlines())
        env.update(IMAGES=outputs["images"], SERVICE_DIGESTS=outputs["service-digests"])
        self.assertNotEqual(step("grype-services").returncode, 0)
        self.assertNotEqual(step("trivy-scan").returncode, 0)
        build, grype, trivy = (self.root / "calls").read_text().splitlines()
        self.assertIn("buildx build backend --file backend/migrate/Dockerfile", build)
        self.assertNotIn("--tag", build)
        self.assertNotIn("--secret", build)
        for scan in (grype, trivy):
            self.assertIn(f"ghcr.io/{self.OWNER}/{self.APP}-migrate@{self.DIGEST}", scan)

    def test_invalid_selection_or_conflicting_modes_fail_closed(self):
        for value in ("", "ios", "database database", "database ", " database", "database  backend",
                      "database\n", "backend", "unknown", "*"):
            with self.subTest(value=value):
                self.assertNotEqual(self.select(value).returncode, 0)
        for key, value in [("has-migrate", True), ("scan-images", False), ("has-worker", True),
                           ("single-image", True), ("image-only", True), ("scan-severity", "critical"),
                           ("service-images", "media-renderer"), ("migrate-image-suffix", "backend")]:
            with self.subTest(key=key):
                self.assertNotEqual(self.select("database", **{key: value}).returncode, 0)
        self.write("backend/migrate/VERSION", "1.2.4")
        self.assertNotEqual(self.select("database").returncode, 0)
        self.assertFalse(self.output.exists())

    def test_omitting_components_keeps_the_legacy_backend_and_migration(self):
        self.write("backend/gradle.properties", "version=2.0.0\n")
        result = subprocess.run(["bash", "-c", block("deploy.yml", "versions")], cwd=self.root,
                                env=self.env | {"SINGLE_IMAGE": "true", "MIGRATE_TAG_SOURCE": "backend"})
        self.assertEqual(result.returncode, 0)
        self.assertIn("backend=2.0.0\nfrontend=\nmigrate=2.0.0", self.output.read_text())

    def publish(self, previous, digests, statuses, run):
        def response(status, content):
            return Mock(status=status, read=Mock(return_value=content), getheader=Mock(return_value=self.DIGEST))

        calls = []
        for status in statuses:
            calls.append(response(200, b'{"token":"synthetic"}'))
            calls.append(response(status, b'manifest' if status == 200 else b'{"errors":[{"code":"MANIFEST_UNKNOWN"}]}'))
        env = self.env | {"PLAN": json.dumps(self.manifest["components"]), "APP": self.APP, "COMPONENTS": "database",
                          "PREVIOUS": json.dumps(previous), "DIGESTS": json.dumps(digests),
                          "PHASE": "publish", "GH_TOKEN": "synthetic", "GITHUB_ACTOR": "actor",
                          "PLATFORM_SHA": "c" * 40}
        with patch.dict(os.environ, env, clear=True), patch("http.client.HTTPSConnection") as connection, \
                patch("subprocess.run", run):
            connection.return_value.getresponse.side_effect = calls
            exec(block("deploy.yml", "release-registry"), {})

    def test_only_verified_digests_get_a_new_version_tag(self):
        run = Mock()
        self.publish({}, {"database": self.DIGEST}, [404, 404, 200], run)
        sign, verify, tag = [call.args[0] for call in run.call_args_list]
        self.assertEqual(sign[:2], ("cosign", "sign"))
        self.assertEqual(verify[:2], ("cosign", "verify"))
        self.assertEqual(tag[:4], ("docker", "buildx", "imagetools", "create"))
        self.assertEqual(tag[-2], f"ghcr.io/{self.OWNER}/{self.APP}-migrate:1.2.3")
        self.assertEqual({sign[-1], verify[-1], tag[-1]}, {f"ghcr.io/{self.OWNER}/{self.APP}-migrate@{self.DIGEST}"})
        self.assertTrue(self.output.read_text().startswith("images-json="))

    def test_retry_requires_a_signature_from_this_release_and_never_retags(self):
        self.env["GITHUB_SHA"] = "a" * 64
        digests = {"database": self.DIGEST}
        run = Mock()
        self.publish(digests, digests, [200] * 4, run)
        command = run.call_args.args[0]
        self.assertEqual(command[:2], ("cosign", "verify"))
        self.assertIn("https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/.github/workflows/deploy.yml@" +
                      "c" * 40, command)
        self.assertEqual(command[command.index("--certificate-github-workflow-sha") + 1], "a" * 64)
        self.assertIn(f"ghcr.io/{self.OWNER}/{self.APP}-migrate@{self.DIGEST}", command)
        self.assertEqual(run.call_count, 1)
        self.assertEqual(json.loads(self.output.read_text().split("=", 1)[1]),
                         {"database": {"tag": "1.2.3", "digest": self.DIGEST}})

    def test_partial_retry_verifies_an_already_published_digest_without_writing(self):
        run = Mock()
        self.publish({}, {"database": self.DIGEST}, [200, 200], run)
        self.assertEqual([call.args[0][:2] for call in run.call_args_list], [("cosign", "verify")])

    def test_incomplete_or_untrusted_evidence_never_yields_an_output(self):
        digests = {"database": self.DIGEST}
        conflict = {"database": "sha256:" + "f" * 64}
        for previous, candidate, status in [({}, {}, 404), ({}, digests, 500), ({}, conflict, 200),
                                            (digests, digests, 200), ({}, digests, 404),
                                            ({}, digests | {"backend": self.DIGEST}, 404)]:
            with self.subTest(previous=previous, candidate=candidate, status=status):
                run = Mock(side_effect=subprocess.CalledProcessError(1, "cosign"))
                with self.assertRaises(SystemExit):
                    self.publish(previous, candidate, [status] * 4, run)
                if previous or (candidate == digests and status == 404):
                    self.assertEqual(run.call_count, 1)
                else:
                    run.assert_not_called()
                self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
