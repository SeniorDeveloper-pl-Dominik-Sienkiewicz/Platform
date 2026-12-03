#!/usr/bin/env bash
# Dowód bramki wydania oraz bajtów przekazywanych z Gradle do publikacji Maven.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
workflow="$root/.github/workflows/release.yml"
fail() { echo "FAIL: $*" >&2; exit 1; }
job() { awk -v name="$1" '$0 == "  " name ":" { output=1; next } output && /^  [a-z][a-z-]+:/ { exit } output' "$workflow"; }

grep -qF 'stage-maven-release.sh' <<<"$(job stage-maven)" || fail 'release must stage the Maven repository once'
grep -qF 'needs: [version, verify, stage-maven]' <<<"$(job gradle)" || fail 'Maven writes must wait for full CI and staged output'
grep -qF 'needs: [version, verify, stage-maven]' <<<"$(job npm)" || fail 'npm writes must wait for full CI and a usable Maven bundle'
grep -qF 'steps.stage-artifacts.outputs.artifact-id' <<<"$(job stage-maven)" || fail 'the stage must expose an immutable artifact ID'
[[ $(grep -cF 'artifact-ids: ${{ needs.stage-maven.outputs.artifact-id }}' "$workflow") -eq 2 ]] \
  || fail 'Maven publication and the public bundle must use the same staged artifact'
if grep -qE 'gradlew|setup-gradle' <<<"$(job gradle)"; then fail 'the Maven write job must not rebuild'; fi
if grep -qE 'gradlew|setup-gradle' <<<"$(job release-assets)"; then fail 'release assets must reuse the staged archive'; fi
grep -qF 'MAVEN_PACKAGES: ${{ needs.stage-maven.outputs.packages }}' <<<"$(job verify-published)" \
  || fail 'post-publish verification must check every staged Maven coordinate'
grep -qF 'Build the spring-app starter from the bundle alone' <<<"$(job stage-maven)" \
  || fail 'the staged archive must build the starter before publication'
grep -qF 'gh attestation verify' <<<"$(job verify-bundle)" || fail 'the public ZIP must verify its signature'

PYTHONDONTWRITEBYTECODE=1 python3 - "$root" <<'PY'
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

root = Path(sys.argv.pop())
spec = importlib.util.spec_from_file_location("publish_maven_release", root / "scripts/publish-maven-release.py")
publisher = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = publisher
spec.loader.exec_module(publisher)


class StagedReleaseTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.repository = Path(temporary.name)
        self.version = "9.9.9"

    def stage(self, group, artifact, primary, attachments=()):
        artifact_root = self.repository.joinpath(*group.split("."), artifact, self.version)
        artifact_root.mkdir(parents=True)
        stem = f"{artifact}-{self.version}"
        (artifact_root / f"{stem}.pom").write_text(
            '<project xmlns="http://maven.apache.org/POM/4.0.0">'
            f"<groupId>{group}</groupId><artifactId>{artifact}</artifactId>"
            f"<version>{self.version}</version></project>"
        )
        for filename in (primary, *attachments):
            if filename and filename != ".pom":
                (artifact_root / f"{stem}{filename}").write_bytes(filename.encode())
        if not artifact.endswith(".gradle.plugin"):
            (artifact_root / f"{stem}.module").write_text(json.dumps({
                "component": {"group": group, "module": artifact, "version": self.version}
            }))
        return artifact_root

    def publications(self, *expected):
        return publisher.read_publications(self.repository, self.version, set(expected))

    def test_catalog_declares_additional_required_publications(self):
        gradle = self.repository / "gradle"
        (gradle / "catalog").mkdir(parents=True)
        (gradle / "maven-modules.txt").write_text("bom pl.seniordeveloper.platform-bom\n")
        (gradle / "catalog/libs.versions.toml").write_text(
            '[libraries]\n'
            'platform-core-bom = { group = "pl.seniordeveloper", name = "platform-core-bom", version.ref = "platform" }\n'
            'external = { group = "external", name = "tool", version.ref = "tool" }\n'
        )
        with patch.object(publisher, "ROOT", self.repository):
            expected = publisher.expected_packages()
        self.assertIn("pl.seniordeveloper.platform-core-bom", expected)
        self.assertNotIn("external.tool", expected)

    def test_require_every_declared_coordinate_and_module_metadata(self):
        platform = "pl.seniordeveloper"
        catalog = self.stage(platform, "platform-catalog", ".toml")
        with self.assertRaisesRegex(ValueError, "platform-bom"):
            self.publications(f"{platform}.platform-catalog", f"{platform}.platform-bom")
        (catalog / "platform-catalog-9.9.9.module").unlink()
        with self.assertRaisesRegex(ValueError, "missing Gradle metadata"):
            self.publications(f"{platform}.platform-catalog")

    def test_check_files_referenced_by_gradle_module_metadata(self):
        group = "pl.seniordeveloper"
        name = "test-fixtures"
        jar_root = self.stage(group, name, ".jar")
        jar = jar_root / f"{name}-{self.version}.jar"
        metadata = jar_root / f"{name}-{self.version}.module"
        metadata.write_text(json.dumps({
            "component": {"group": group, "module": name, "version": self.version},
            "variants": [{"files": [{"url": jar.name, "sha256": hashlib.sha256(jar.read_bytes()).hexdigest()}]}],
        }))
        self.assertEqual(len(self.publications(f"{group}.{name}")), 1)
        jar.write_bytes(b"tampered")
        with self.assertRaisesRegex(ValueError, "missing or invalid artifact referenced by Gradle metadata"):
            self.publications(f"{group}.{name}")

    def test_send_original_files_to_maven_including_catalog_module_and_jar_classifiers(self):
        catalog_root = self.stage("pl.seniordeveloper", "platform-catalog", ".toml")
        jar_root = self.stage("pl.seniordeveloper", "test-fixtures", ".jar", ("-sources.jar", "-javadoc.jar"))
        marker = self.stage("seniordev.java-conventions", "seniordev.java-conventions.gradle.plugin", ".pom")
        catalog, jar, plugin = self.publications()
        settings = self.repository / "settings.xml"
        for publication, directory, extension in ((catalog, catalog_root, "toml"), (jar, jar_root, "jar"), (plugin, marker, "pom")):
            args = publisher.maven_command(publication, settings, "https://maven.pkg.github.com/owner/Platform")
            stem = f"{publication.artifact}-{self.version}"
            self.assertIn(f"-Dfile={directory / (stem + '.' + extension)}", args)
            self.assertIn(f"-DpomFile={directory / (stem + '.pom')}", args)
            self.assertIn(f"-Dextension={extension}", args)
            self.assertIn("-DgeneratePom=false", args)
        jar_args = publisher.maven_command(jar, settings, "https://maven.pkg.github.com/owner/Platform")
        self.assertIn("-Dtypes=jar,jar,module", jar_args)
        self.assertIn("-Dclassifiers=javadoc,sources,", jar_args)

    def test_immutable_retries_and_partial_failures(self):
        self.stage("pl.seniordeveloper", "platform-catalog", ".toml")
        (catalog,) = self.publications()
        settings = self.repository / "settings.xml"
        url = "https://maven.pkg.github.com/owner/Platform"
        with patch.object(publisher, "read_remote", side_effect=lambda url, auth, local: (self.repository / local).read_bytes()), patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as command:
            publisher.publish(catalog, self.repository, url, "basic fixture", settings)
            command.assert_not_called()
        with patch.object(publisher, "read_remote", return_value=None), patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as command:
            publisher.publish(catalog, self.repository, url, "basic fixture", settings)
            command.assert_called_once()
        with patch.object(publisher, "read_remote", side_effect=lambda url, auth, local: (self.repository / local).read_bytes() if local.suffix == ".pom" else None), patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as command:
            with self.assertRaisesRegex(ValueError, "incomplete"):
                publisher.publish(catalog, self.repository, url, "basic fixture", settings)
            command.assert_not_called()
        with patch.object(publisher, "read_remote", return_value=b"different existing bytes"), patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as command:
            with self.assertRaisesRegex(ValueError, "different bytes"):
                publisher.publish(catalog, self.repository, url, "basic fixture", settings)
            command.assert_not_called()


unittest.main()
PY
