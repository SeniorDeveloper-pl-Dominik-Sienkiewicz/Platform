"""Jeden silnik porównania kanonu Platform (N-REL-8), na sparsowanych wartościach, nie na tekście.

Woła go scripts/canon-diff.py (PR do Platform, dwie rewizje gita) i bump-report.py (konsument, dwa wydania).
Porównuje katalog (libs.versions.toml), kanon frontendu (versions.json) i kontrakt callerów reusable workflowów
(workflow-contract.txt). Akcja konsumenta (ADR-0002, MINOR bieżącego MAJOR-a): usunięty alias katalogu, paczka
usunięta z kanonu, ruch toolchainu `java` (CI i ostatni `FROM` Dockerfile'a, PLAT-IMG-001), a w kontrakcie usunięte
wejście albo sekret, nowe wymagane wejście albo sekret, sekret, który stał się wymagany, zmieniony typ wejścia, nowe
lub wyższe uprawnienie i zmieniona wartość domyślna. Inna zmiana wersji nią nie jest — platform-bump ją przenosi
i regeneruje lockfile'y.
"""

import json
import os
import re

SECTIONS = ("versions", "libraries", "bundles", "plugins")
ACCESSOR = {"versions": "libs.versions.", "libraries": "libs.", "bundles": "libs.bundles.", "plugins": "libs.plugins."}
LEVEL = {"none": 0, "read": 1, "write": 2}
LEVEL_NAME = {level: name for name, level in LEVEL.items()}


class Change:
    """Jedna zmiana: `line` do raportu, `action`, gdy wymaga ruchu konsumenta, i to, czego dotyczy."""

    def __init__(self, kind, key, line, action=None, aliases=()):
        self.kind = kind
        self.key = key
        self.line = line
        self.action = action
        self.aliases = tuple(aliases)


# --- TOML: tomllib od Pythona 3.11; macOS ma systemowy 3.9, więc katalog czyta też mały parser niżej ---------


def parse_toml(text):
    if not os.environ.get("PLATFORM_TOML_FALLBACK"):
        try:
            import tomllib

            return tomllib.loads(text)
        except ModuleNotFoundError:
            pass
    return _MiniToml(text).parse()


class _MiniToml:
    """Podzbiór TOML katalogu wersji Gradle: tabele [x], klucze z kropkami, stringi, tablice i tabele inline."""

    def __init__(self, text):
        self.text = text
        self.at = 0

    def parse(self):
        root = {}
        table = root
        while True:
            self._skip(newlines=True)
            if self.at >= len(self.text):
                return root
            if self.text[self.at] == "[":
                end = self.text.index("]", self.at)
                table = root
                for part in self.text[self.at + 1 : end].strip().split("."):
                    table = table.setdefault(part.strip(), {})
                self.at = end + 1
                continue
            keys = self._key()
            self._skip()
            self._expect("=")
            self._assign(table, keys, self._value())

    def _assign(self, table, keys, value):
        for key in keys[:-1]:
            table = table.setdefault(key, {})
        table[keys[-1]] = value

    def _skip(self, newlines=False):
        while self.at < len(self.text):
            char = self.text[self.at]
            if char == "#":
                while self.at < len(self.text) and self.text[self.at] != "\n":
                    self.at += 1
            elif char in " \t\r" or (newlines and char == "\n"):
                self.at += 1
            else:
                return

    def _expect(self, char):
        if self.text[self.at] != char:
            raise ValueError(f"TOML: expected {char!r} at {self.at}")
        self.at += 1

    def _key(self):
        keys = []
        while True:
            self._skip()
            if self.text[self.at] == '"':
                keys.append(self._string())
            else:
                match = re.compile(r"[A-Za-z0-9_-]+").match(self.text, self.at)
                if not match:
                    raise ValueError(f"TOML: expected a key at {self.at}")
                keys.append(match.group(0))
                self.at = match.end()
            self._skip()
            if self.at < len(self.text) and self.text[self.at] == ".":
                self.at += 1
                continue
            return keys

    def _string(self):
        self._expect('"')
        out = []
        while self.text[self.at] != '"':
            char = self.text[self.at]
            if char == "\\":
                self.at += 1
                char = {"n": "\n", "t": "\t", '"': '"', "\\": "\\"}.get(self.text[self.at], self.text[self.at])
            out.append(char)
            self.at += 1
        self.at += 1
        return "".join(out)

    def _value(self):
        self._skip()
        char = self.text[self.at]
        if char == '"':
            return self._string()
        if char == "[":
            self.at += 1
            items = []
            while True:
                self._skip(newlines=True)
                if self.text[self.at] == "]":
                    self.at += 1
                    return items
                items.append(self._value())
                self._skip(newlines=True)
                if self.text[self.at] == ",":
                    self.at += 1
        if char == "{":
            self.at += 1
            table = {}
            while True:
                self._skip()
                if self.text[self.at] == "}":
                    self.at += 1
                    return table
                keys = self._key()
                self._expect("=")
                self._assign(table, keys, self._value())
                self._skip()
                if self.text[self.at] == ",":
                    self.at += 1
        match = re.compile(r"true|false|[+-]?[0-9][0-9_.]*").match(self.text, self.at)
        if not match:
            raise ValueError(f"TOML: unsupported value at {self.at}")
        self.at = match.end()
        word = match.group(0)
        return {"true": True, "false": False}.get(word, word)


# --- Wczytanie trzech źródeł ---------------------------------------------------------------------------------


def catalog_from_text(text):
    parsed = parse_toml(text) if text else {}
    return {section: parsed.get(section, {}) for section in SECTIONS}


def canon_from_text(text):
    return json.loads(text).get("versions", {}) if text else {}


def contract_from_text(text):
    """{workflow: {"input": {name: (required, default, type)}, "secret": {name: required}, "permission": {scope: level}}}"""
    workflows = {}
    for line in (text or "").splitlines():
        parts = line.split(" ")
        if len(parts) < 3:
            continue
        workflow = workflows.setdefault(parts[0], {"input": {}, "secret": {}, "permission": {}})
        if parts[1] == "input":
            attributes = dict(part.split("=", 1) for part in parts[3:] if "=" in part)
            workflow["input"][parts[2]] = (
                attributes.get("required") == "true",
                attributes.get("default"),
                attributes.get("type"),
            )
        elif parts[1] == "secret":
            workflow["secret"][parts[2]] = "required=true" in parts[3:]
        elif parts[1] in ("permissions", "job"):
            rest = " ".join(parts[2:] if parts[1] == "permissions" else parts[4:])
            if ":" in rest:
                scope, level = (part.strip() for part in rest.split(":", 1))
                workflow["permission"][scope] = max(workflow["permission"].get(scope, 0), LEVEL.get(level, 0))
    return workflows


def describe(value):
    if isinstance(value, dict):
        version = value.get("version")
        if isinstance(version, dict) and "ref" in version:
            return f"version.ref {version['ref']}"
        if version is not None:
            return str(version)
        return ", ".join(f"{key}={describe(item)}" for key, item in sorted(value.items()))
    return str(value)


def alias(section, key):
    return ACCESSOR[section] + key.replace("-", ".").replace("_", ".")


def _version_users(catalog, version_key):
    """Aliasy bibliotek i pluginów, które biorą wersję przez version.ref."""
    users = []
    for section in ("libraries", "plugins"):
        for key, value in catalog[section].items():
            if isinstance(value, dict) and isinstance(value.get("version"), dict) and value["version"].get("ref") == version_key:
                users.append(alias(section, key))
    return users


FORMATTER_LINTER_TOOLS = {"googleJavaFormat", "checkstyle", "spotless", "ktlint"}
ANALYSER_TOOLS = {"spotbugs", "spotbugsPlugin", "errorprone", "nullaway", "errorpronePlugin"}
MAJOR_TOOLS = {"gradle", "pitest", "pitestTool", "jacoco", "cyclonedx", "sonarqube"}


def _major_of(value):
    match = re.match(r"^(\d+)", str(value))
    return int(match.group(1)) if match else None


def _is_patch_bump(before, after):
    m_before = re.match(r"^(\d+)\.(\d+)\.(\d+)(.*)$", str(before))
    m_after = re.match(r"^(\d+)\.(\d+)\.(\d+)(.*)$", str(after))
    if not m_before or not m_after:
        return False
    return (m_before.group(1), m_before.group(2)) == (m_after.group(1), m_after.group(2)) and int(
        m_after.group(3)
    ) > int(m_before.group(3))


def _toolchain_action(section, key, before, after):
    # Toolchain to akcja konsumenta (ADR-0002, pkt 4): platformRuntimeImageCheck failuje na starszym runtime.
    if section != "versions":
        return None
    if key == "java":
        return (
            f"the toolchain moves to Java {describe(after)}: run CI and the final Dockerfile `FROM` on Java {describe(after)}, "
            "or `platformRuntimeImageCheck` fails (PLAT-IMG-001)"
        )
    name = alias(section, key)
    if key in FORMATTER_LINTER_TOOLS:
        return (
            f"formatter/linter `{name}` moved {describe(before)} → {describe(after)}: "
            "run `./gradlew format` and fix any Checkstyle findings"
        )
    if key in ANALYSER_TOOLS:
        return (
            f"static analyser `{name}` moved {describe(before)} → {describe(after)}: "
            "review new findings in `./gradlew check`"
        )
    if key in MAJOR_TOOLS:
        old_major, new_major = _major_of(describe(before)), _major_of(describe(after))
        if old_major is not None and new_major is not None and new_major > old_major:
            return (
                f"tool `{name}` moved to major {describe(after)}: "
                "review build configuration and test results after bumping"
            )
    return None


# --- Zmiany --------------------------------------------------------------------------------------------------


def catalog_changes(old, new):
    changes = []
    for section in SECTIONS:
        for key in sorted(set(old[section]) | set(new[section])):
            before, after = old[section].get(key), new[section].get(key)
            name = alias(section, key)
            users = [name] + (_version_users(new if after is not None else old, key) if section == "versions" else [])
            if before is None:
                changes.append(Change("catalog", key, f"catalog `{name}` added: {describe(after)}", aliases=users))
            elif after is None:
                changes.append(
                    Change("catalog", key, f"catalog `{name}` removed", f"a build that uses `{name}` no longer resolves it", users)
                )
            elif before != after:
                line = f"catalog `{name}`: {describe(before)} → {describe(after)}"
                changes.append(Change("catalog", key, line, _toolchain_action(section, key, before, after), users))
    return changes


def canon_changes(old, new):
    changes = []
    for name in sorted(set(old) | set(new)):
        before, after = old.get(name), new.get(name)
        if before is None:
            changes.append(Change("canon", name, f"frontend canon `{name}` added: {after}"))
        elif after is None:
            # Paczka poza kanonem należy do konsumenta, więc to nie jest akcja konsumenta.
            changes.append(Change("canon", name, f"frontend canon `{name}` removed: the consumer owns its version from now on"))
        elif before != after:
            changes.append(Change("canon", name, f"frontend canon `{name}`: {before} → {after}"))
    return changes


def contract_changes(old, new):
    changes = []
    empty = {"input": {}, "secret": {}, "permission": {}}
    for workflow in sorted(set(old) | set(new)):
        before = old.get(workflow, empty)
        after = new.get(workflow)
        add = lambda line, action=None: changes.append(Change("workflow", workflow, line, action))
        if after is None:
            add(f"`{workflow}` removed", f"a caller of `{workflow}` fails")
            continue
        if workflow not in old:
            add(f"`{workflow}` added")
            continue
        for name in sorted(set(before["input"]) | set(after["input"])):
            was, now = before["input"].get(name), after["input"].get(name)
            if was is None:
                add(
                    f"`{workflow}` input `{name}` added" + (" (required)" if now[0] else ""),
                    f"every caller of `{workflow}` must pass the new required input `{name}`" if now[0] else None,
                )
            elif now is None:
                add(f"`{workflow}` input `{name}` removed", f"a caller of `{workflow}` that passes `{name}` fails")
            else:
                if was[2] != now[2]:
                    add(
                        f"`{workflow}` input `{name}`: type={was[2]} → type={now[2]}",
                        f"a caller of `{workflow}` that passes `{name}` must pass a {now[2]}",
                    )
                if was[:2] != now[:2]:
                    add(
                        f"`{workflow}` input `{name}`: required={was[0]} default={was[1]} → required={now[0]} default={now[1]}",
                        f"`{workflow}` input `{name}` changed its default or became required",
                    )
        for name in sorted(set(before["secret"]) | set(after["secret"])):
            was, now = before["secret"].get(name), after["secret"].get(name)
            if now is None:
                add(f"`{workflow}` secret `{name}` removed", f"a caller of `{workflow}` that passes the secret `{name}` fails")
            elif was is None:
                add(
                    f"`{workflow}` secret `{name}` added" + (" (required)" if now else ""),
                    f"every caller of `{workflow}` must pass the new required secret `{name}`" if now else None,
                )
            elif now and not was:
                add(
                    f"`{workflow}` secret `{name}` became required",
                    f"every caller of `{workflow}` must pass the secret `{name}`, which is now required",
                )
            elif was and not now:
                add(f"`{workflow}` secret `{name}` is no longer required")
        for scope in sorted(set(before["permission"]) | set(after["permission"])):
            was, now = before["permission"].get(scope, 0), after["permission"].get(scope, 0)
            if now > was:
                add(
                    f"`{workflow}` needs `{scope}: {LEVEL_NAME[now]}` (was {LEVEL_NAME[was]})",
                    f"every caller of `{workflow}` must grant `{scope}: {LEVEL_NAME[now]}`",
                )
            elif now < was:
                add(f"`{workflow}` no longer needs `{scope}` at its former level")
    return changes


def bom_from_text(text):
    """Parsuje importy platform() i constrainty api(...) z gradle/bom/build.gradle.kts."""
    if not text:
        return {"imports": {}, "constraints": {}}
    imports = {}
    constraints = {}
    in_constraints = False
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("//"):
            continue
        if stripped.startswith("constraints {"):
            in_constraints = True
            continue
        if in_constraints and stripped == "}":
            in_constraints = False
            continue
        m_plat_alias = re.search(r"api\(platform\((libs\.[A-Za-z0-9_.]+)\)\)", stripped)
        if m_plat_alias:
            ref = m_plat_alias.group(1)
            imports[ref] = ("alias", ref)
            continue
        m_plat_coord = re.search(r'api\(platform\("([^":]+:[^":]+):([^"]+)"\)\)', stripped)
        if m_plat_coord:
            coord, ver = m_plat_coord.group(1), m_plat_coord.group(2)
            imports[coord] = ("expr", ver)
            continue
        if in_constraints:
            m_coord = re.search(r'api\("([^":]+:[^":]+):([^"]+)"\)', stripped)
            if m_coord:
                coord, ver = m_coord.group(1), m_coord.group(2)
                if "$artifact" in coord:
                    continue
                constraints[coord] = ("expr", ver)
                continue
            m_alias = re.search(r"api\((libs\.[A-Za-z0-9_.]+)\)", stripped)
            if m_alias:
                ref = m_alias.group(1)
                constraints[ref] = ("alias", ref)
    return {"imports": imports, "constraints": constraints}


def _resolve_bom_version(entry, catalog):
    kind, raw = entry
    if kind == "alias":
        # np. libs.spring.boot.bom -> libraries["spring-boot-bom"] -> version.ref
        key = raw.removeprefix("libs.").replace(".", "-")
        lib = catalog.get("libraries", {}).get(key)
        if isinstance(lib, dict):
            ver = lib.get("version")
            if isinstance(ver, dict) and "ref" in ver:
                return str(catalog.get("versions", {}).get(ver["ref"], ver["ref"]))
            if ver is not None:
                return str(ver)
        return raw
    m = re.search(r"\$\{libs\.versions\.([A-Za-z0-9_]+)\.get\(\)\}", raw)
    if m:
        vkey = m.group(1)
        return str(catalog.get("versions", {}).get(vkey, vkey))
    return raw


def bom_changes(old_bom, new_bom, old_catalog, new_catalog):
    changes = []
    for section, label in (("imports", "BOM import"), ("constraints", "BOM constraint")):
        old_map = old_bom.get(section, {})
        new_map = new_bom.get(section, {})
        for key in sorted(set(old_map) | set(new_map)):
            before, after = old_map.get(key), new_map.get(key)
            if before is None:
                ver = _resolve_bom_version(after, new_catalog)
                changes.append(Change("bom", key, f"{label} `{key}` added: {ver}"))
            elif after is None:
                changes.append(
                    Change(
                        "bom",
                        key,
                        f"{label} `{key}` removed",
                        f"{label} `{key}` was removed from `platform-bom`; verify builds that relied on it",
                    )
                )
            else:
                v_before = _resolve_bom_version(before, old_catalog)
                v_after = _resolve_bom_version(after, new_catalog)
                if v_before != v_after:
                    action = None
                    if section == "imports" and not _is_patch_bump(v_before, v_after):
                        m_old, m_new = _major_of(v_before), _major_of(v_after)
                        if m_old is not None and m_new is not None and m_new > m_old:
                            action = f"{label} `{key}` moved to major {v_after}: review compatibility"
                    changes.append(Change("bom", key, f"{label} `{key}`: {v_before} → {v_after}", action))
    return changes
