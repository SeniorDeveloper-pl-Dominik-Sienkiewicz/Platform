#!/usr/bin/env python3
"""Unit tests for scripts/check-canon-floors.py."""

import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SPEC = importlib.util.spec_from_file_location(
    "check_canon_floors", Path(__file__).resolve().parent / "check-canon-floors.py"
)
floors = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(floors)


class CheckCanonFloorsTest(unittest.TestCase):
    def _run_with(self, components: list[dict], catalog_toml: str) -> int:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            bom = tmp_path / "bom.json"
            cat = tmp_path / "libs.versions.toml"
            bom.write_text(json.dumps({"components": components}), encoding="utf-8")
            cat.write_text(catalog_toml, encoding="utf-8")
            with mock.patch.object(sys, "argv", ["check-canon-floors.py", str(bom), str(cat)]):
                return floors.main()

    def test_empty_components_fails(self) -> None:
        self.assertEqual(self._run_with([], '[versions]\npostgresqlJdbc = "42.7.15"\n'), 1)

    def test_missing_floor_component_fails(self) -> None:
        components = [{"group": "com.google.guava", "name": "guava", "version": "33.8.0-jre"}]
        toml = '[versions]\nguava = "33.8.0-jre"\npostgresqlJdbc = "42.7.15"\n'
        self.assertEqual(self._run_with(components, toml), 1)

    def test_component_below_floor_fails(self) -> None:
        components = [{"group": "org.postgresql", "name": "postgresql", "version": "42.7.14"}]
        toml = '[versions]\npostgresqlJdbc = "42.7.15"\n'
        self.assertEqual(self._run_with(components, toml), 1)

    def test_all_floor_components_present_and_valid_passes(self) -> None:
        components = [{"group": "org.postgresql", "name": "postgresql", "version": "42.7.15"}]
        toml = '[versions]\npostgresqlJdbc = "42.7.15"\n'
        self.assertEqual(self._run_with(components, toml), 0)


if __name__ == "__main__":
    unittest.main()
