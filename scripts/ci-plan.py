#!/usr/bin/env python3
"""Emit the jobs to run for the checked-out GitHub Actions commit."""

import os
import re
import subprocess
import sys

CHECKS = (
    "docs",
    "templates",
    "workflows",
    "renovate",
    "gradle",
    "backend_image",
    "frontend",
    "frontend_image",
    "backend_smoke",
    "api",
    "deployment",
)

DEPLOYMENT_WORKFLOWS = {
    ".github/workflows/container-scan.yml",
    ".github/workflows/deploy.yml",
    ".github/workflows/deployment-checks.yml",
    ".github/workflows/promote.yml",
    ".github/workflows/verify-image.yml",
}

DEPLOYMENT_INPUTS = {
    "scripts/check-promotion-values.rb",
    "scripts/promote-image.sh",
    "scripts/promote-image.test.sh",
    "scripts/release-deployment.sh",
    "scripts/smoke-deployment-image.sh",
    "scripts/smoke-deployment-image.test.sh",
    "templates/tests/container-scan-skip.test.sh",
    "templates/tests/deploy-workflow.test.sh",
    "templates/tests/deployment-channel.test.sh",
    "templates/tests/promote-workflow.test.sh",
    "templates/tests/verify-image.test.sh",
}

FRONTEND_IMAGE_INPUTS = {
    "scripts/legacy-frontend-smoke.mjs",
    "templates/Dockerfile.frontend",
    "templates/npmrc",
}

GRADLE_CONTRACTS = {
    ".github/workflows/canon-cve-scan.yml",
    ".github/workflows/platform-bump.yml",
    "docs/compatibility.md",
    "docs/reference.md",
    "frontend/package.json",
    "frontend/packages/versions/versions.json",
}


def checks_for(path: str) -> set[str]:
    if path in {".github/workflows/ci.yml", ".github/workflows/release.yml"}:
        return set()
    if path == "scripts/new-consumer.sh":
        return {"templates", "gradle", "backend_image", "frontend_image", "backend_smoke"}
    if path in DEPLOYMENT_WORKFLOWS:
        return {"templates", "workflows", "deployment"}
    if path in DEPLOYMENT_INPUTS or path.startswith("templates/tests/fixtures/deployment-image/"):
        return {"templates", "deployment"}
    if path in {".github/workflows/api-contract.yml", ".github/workflows/backend-ci.yml", ".github/workflows/frontend-ci.yml"}:
        domain = {
            ".github/workflows/api-contract.yml": {"api"},
            ".github/workflows/backend-ci.yml": {"gradle", "backend_smoke"},
            ".github/workflows/frontend-ci.yml": {"frontend"},
        }
        return {"templates", "workflows"} | domain[path]
    if path in GRADLE_CONTRACTS:
        if path.startswith(".github/"):
            return {"templates", "workflows", "gradle"}
        if path.startswith("frontend/"):
            return {"templates", "gradle", "frontend"}
        return {"docs", "gradle"}
    if path.startswith(".github/workflows/"):
        return {"templates", "workflows"}
    if path.endswith(".md") or path.startswith(("docs/assets/", "docs/diagrams/")):
        return {"docs"}
    if path in {"default.json", "renovate.json", ".github/renovate-version", "scripts/renovate-preset.py"}:
        return {"templates", "renovate"}
    if path in FRONTEND_IMAGE_INPUTS or path.startswith("templates/frontend/"):
        return {"templates", "frontend_image"}
    if path.startswith("frontend/"):
        return {"templates", "frontend"}
    if path.startswith("templates/tests/fixtures/openapi/"):
        return {"templates", "api"}
    if path == "templates/Dockerfile.backend" or path.startswith("templates/jvm/"):
        return {"templates", "gradle", "backend_image", "backend_smoke"}
    if path.startswith(("gradle/test-fixtures/", "gradle/observability-starter/")):
        return {"templates", "gradle"}
    if path.startswith("gradle/"):
        return {"templates", "gradle", "backend_image", "backend_smoke"}
    return set()


def changed_paths() -> list[str]:
    event = os.environ.get("CI_EVENT")
    if os.environ.get("CI_FULL") == "true" or (event == "push" and os.environ.get("CI_REF_TYPE") != "branch"):
        return []
    base = {"push": "CI_BEFORE", "pull_request": "CI_PR_BASE"}.get(event, "")
    sha = os.environ.get(base, "")
    if not re.fullmatch(r"[a-f0-9]{40}", sha) or sha == "0" * 40:
        return []
    # Na PR checkout jest syntetycznym merge z commita bazowego ze zdarzenia. Push porównuje cały zakres.
    # Usunięta połowa rename też wpływa na wybór jobów. NUL zachowuje spacje, taby i nowe wiersze.
    try:
        result = subprocess.run(
            ["git", "diff", "--name-only", "--no-renames", "-z", sha, "HEAD", "--"],
            check=True,
            capture_output=True,
        )
    except subprocess.CalledProcessError:
        print("The GitHub event base is unavailable. Running full CI.", file=sys.stderr)
        return []
    return [os.fsdecode(path) for path in result.stdout.split(b"\0") if path]


def main() -> None:
    paths = changed_paths()
    matches = [checks_for(path) for path in paths]
    full = not matches or not all(matches)
    selected = set(CHECKS) if full else set().union(*matches)
    print(f"CI jobs selected: {', '.join(sorted(selected))}", file=sys.stderr)
    print(f"full={str(full).lower()}")
    for check in CHECKS:
        print(f"{check}={str(check in selected).lower()}")


if __name__ == "__main__":
    main()
