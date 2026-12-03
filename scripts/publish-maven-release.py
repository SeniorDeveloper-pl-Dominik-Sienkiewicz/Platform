#!/usr/bin/env python3
"""Check or publish one tagged Platform release from Gradle's staged Maven repository."""

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import tomllib
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from xml.etree.ElementTree import ParseError

# Testy kontraktu ładują moduł bez uruchamiania go jako skryptu.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from platform_xml import read_xml_document


ROOT = Path(__file__).resolve().parent.parent
BUILD_LOGIC = "pl.seniordeveloper.gradle.build-logic"
CHECKSUMS = {".md5", ".sha1", ".sha256", ".sha512"}
ATTESTED_EXTENSIONS = {".jar", ".toml", ".pom", ".module"}
NAME = re.compile(r"[a-z0-9][a-z0-9_.-]*")


@dataclass(frozen=True)
class Publication:
    group: str
    artifact: str
    version: str
    pom: Path
    primary: Path
    attachments: tuple[Path, ...]

    @property
    def package(self) -> str:
        return f"{self.group}.{self.artifact}"

    @property
    def files(self) -> tuple[Path, ...]:
        primary_files = (self.pom,) if self.primary == self.pom else (self.primary, self.pom)
        return primary_files + self.attachments


def expected_packages() -> set[str]:
    with (ROOT / "gradle/maven-modules.txt").open() as modules:
        packages = {line.split()[1] for line in modules if line.strip() and not line.lstrip().startswith("#")}
    with (ROOT / "gradle/catalog/libs.versions.toml").open("rb") as catalog:
        for library in tomllib.load(catalog)["libraries"].values():
            if isinstance(library, dict) and library.get("version") == {"ref": "platform"}:
                packages.add(f"{library['group']}.{library['name']}")
    packages.add(BUILD_LOGIC)
    for plugin in (ROOT / "gradle/build-logic/src/main/kotlin").glob("seniordev.*.gradle.kts"):
        plugin_id = plugin.name.removesuffix(".gradle.kts").removesuffix(".settings")
        packages.add(f"{plugin_id}.{plugin_id}.gradle.plugin")
    return packages


def check_module(publication: Publication, metadata: Path) -> None:
    data = json.loads(metadata.read_bytes())
    component = data.get("component", {})
    expected = {"group": publication.group, "module": publication.artifact, "version": publication.version}
    if any(component.get(key) != value for key, value in expected.items()):
        raise ValueError(f"{publication.package} has incorrect Gradle metadata coordinates")
    files = {path.name: path for path in publication.files}
    for variant in data.get("variants", []):
        for artifact in variant.get("files", []):
            path = files.get(artifact["url"])
            if path is None or hashlib.sha256(path.read_bytes()).hexdigest() != artifact["sha256"]:
                raise ValueError(f"{publication.package} has a missing or invalid artifact referenced by Gradle metadata")


def read_publications(repository: Path, version: str, expected: set[str]) -> list[Publication]:
    publications = []
    for version_dir in sorted(repository.rglob(version)):
        if not version_dir.is_dir():
            continue
        *group_parts, artifact, _ = version_dir.relative_to(repository).parts
        if not group_parts or any(not NAME.fullmatch(name) for name in (*group_parts, artifact)):
            raise ValueError(f"Invalid staged Maven coordinates in {version_dir}")
        group = ".".join(group_parts)
        stem = f"{artifact}-{version}"
        file_name = re.compile(re.escape(stem) + r"(?:-[a-zA-Z0-9_-]+)?\.[a-z0-9]+")
        files = {
            file.name: file
            for file in version_dir.iterdir()
            if file.suffix not in CHECKSUMS
        }
        if any(
            not file_name.fullmatch(path.name) or path.suffix not in ATTESTED_EXTENSIONS or not path.is_file()
            for path in files.values()
        ):
            raise ValueError(f"Unexpected staged Maven file in {version_dir}")
        pom = files.pop(f"{stem}.pom", None)
        if pom is None:
            raise ValueError(f"{group}.{artifact} is missing its POM")
        try:
            root = read_xml_document(pom)
        except ParseError as error:
            raise ValueError(f"{pom.name}: {error}") from error
        coordinates = tuple(root.findtext(f"{{*}}{field}") for field in ("groupId", "artifactId", "version"))
        if coordinates != (group, artifact, version):
            raise ValueError(f"{group}.{artifact} has incorrect POM coordinates")
        primary = files.pop(f"{stem}.jar", None) or files.pop(f"{stem}.toml", pom)
        publication = Publication(group, artifact, version, pom, primary, tuple(sorted(files.values())))
        if not artifact.endswith(".gradle.plugin"):
            metadata = files.get(f"{stem}.module")
            if metadata is None:
                raise ValueError(f"{publication.package} is missing Gradle metadata")
            check_module(publication, metadata)
        publications.append(publication)

    missing = expected - {publication.package for publication in publications}
    if missing:
        raise ValueError(f"Missing staged publications: {', '.join(sorted(missing))}")
    return publications


def maven_command(publication: Publication, settings: Path, repository_url: str) -> list[str]:
    extension = publication.primary.suffix[1:]
    command = [
        "mvn", "--batch-mode", "--no-transfer-progress", "--settings", str(settings),
        "org.apache.maven.plugins:maven-deploy-plugin:3.1.4:deploy-file",
        "-DrepositoryId=github", f"-Durl={repository_url}",
        f"-Dfile={publication.primary}", f"-DpomFile={publication.pom}",
        f"-Dpackaging={extension}", f"-Dextension={extension}", "-DgeneratePom=false",
    ]
    if publication.attachments:
        primary_stem = publication.pom.stem
        command.extend([
            "-Dfiles=" + ",".join(str(path) for path in publication.attachments),
            "-Dtypes=" + ",".join(path.suffix[1:] for path in publication.attachments),
            "-Dclassifiers=" + ",".join(path.stem.removeprefix(primary_stem).removeprefix("-") for path in publication.attachments),
        ])
    return command


def read_remote(repository_url: str, authorization: str, path: Path) -> bytes | None:
    request = Request(f"{repository_url}/{path.as_posix()}")
    request.add_unredirected_header("Authorization", authorization)
    try:
        with urlopen(request, timeout=30) as response:
            return response.read()
    except HTTPError as error:
        if error.code == 404:
            return None
        raise


def publish(publication: Publication, repository: Path, repository_url: str, authorization: str, settings: Path) -> None:
    existing = 0
    for local in publication.files:
        remote = read_remote(repository_url, authorization, local.relative_to(repository))
        if remote is None:
            continue
        if remote != local.read_bytes():
            raise ValueError(f"{local.name} already exists with different bytes. Use a new version or repair the release.")
        existing += 1
    if existing == len(publication.files):
        print(f"{publication.package} {publication.version} already contains the staged files.")
        return
    if existing:
        raise ValueError(f"{publication.package} {publication.version} is incomplete in GitHub Packages. Repair the release or use a new version.")

    completed = subprocess.run(
        maven_command(publication, settings, repository_url),
        cwd=settings.parent,
        check=False,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    if completed.returncode:
        print(completed.stdout, file=sys.stderr)
        raise ValueError(f"Maven failed to publish {publication.package} {publication.version}.")
    print(f"Published {publication.package} {publication.version}.")


def publish_all(publications: list[Publication], repository: Path) -> None:
    repository_name = os.environ["GITHUB_REPOSITORY"]
    if not re.fullmatch(r"[a-zA-Z0-9-]+/[a-zA-Z0-9_.-]+", repository_name):
        raise ValueError("Invalid GITHUB_REPOSITORY")
    repository_url = "https://maven.pkg.github.com/" + repository_name.lower()
    credentials = f"{os.environ['GITHUB_ACTOR']}:{os.environ['GITHUB_TOKEN']}"
    authorization = "Basic " + base64.b64encode(credentials.encode()).decode()
    modules = [publication for publication in publications if not publication.artifact.endswith(".gradle.plugin")]
    markers = [publication for publication in publications if publication.artifact.endswith(".gradle.plugin")]
    with tempfile.TemporaryDirectory() as work, ThreadPoolExecutor(max_workers=3) as executor:
        settings = Path(work) / "settings.xml"
        settings.write_text(
            "<settings><servers><server><id>github</id>"
            "<username>${env.GITHUB_ACTOR}</username><password>${env.GITHUB_TOKEN}</password>"
            "</server></servers></settings>"
        )
        # Markery odsyłają do głównego artefaktu pluginu, który musi być dostępny przed nimi.
        for batch in (modules, markers):
            jobs = {
                executor.submit(publish, publication, repository, repository_url, authorization, settings): publication.package
                for publication in batch
            }
            errors = []
            for job, package in jobs.items():
                try:
                    job.result()
                except (OSError, ValueError) as error:
                    errors.append(f"{package}: {error}")
            if errors:
                raise ValueError("\n".join(errors))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("repository", type=Path)
    parser.add_argument("--check", action="store_true", help="Validate staging and print the package names without contacting GitHub Packages")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
        parser.error("version must be a release in X.Y.Z form")
    try:
        repository = args.repository.resolve(strict=True)
        publications = read_publications(repository, args.version, expected_packages())
        if args.check:
            for publication in publications:
                print(publication.package)
        else:
            publish_all(publications, repository)
    except (OSError, ValueError, KeyError) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
