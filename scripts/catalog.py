#!/usr/bin/env python3
"""Validate bedrock's catalogs and edit the distro package cache safely.

The package cache is machine-owned (`catalog/_packages.toml`) and committed for
review. Agents may propose changes with `set`; the command edits only the
requested key, preserves every other line, validates the result with tomllib,
and writes atomically. It never queries package registries at runtime.
"""

import argparse
from pathlib import Path
import re
import sys
import tempfile
import tomllib

from render_aliases import TARGET as ALIASES, render as render_aliases

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "catalog/tools.toml"
PACKAGES = ROOT / "catalog/_packages.toml"
MISE = ROOT / "home/chezmoi/dot_config/mise/config.toml"

DISTROS = ("apt", "pacman", "apk", "dnf", "brew")
NAME = re.compile(r"[a-z0-9][a-z0-9+.-]*")
NIX = re.compile(r"[A-Za-z0-9_+.-]+")
PACKAGE = re.compile(r"[A-Za-z0-9][A-Za-z0-9+.:_~-]*")


class CatalogError(ValueError):
    pass


def load(path: Path) -> dict:
    try:
        with path.open("rb") as stream:
            return tomllib.load(stream)
    except (OSError, tomllib.TOMLDecodeError) as exc:
        raise CatalogError(f"{path.relative_to(ROOT)}: {exc}") from exc


def validate_packages(text: str | None = None) -> dict:
    try:
        document = tomllib.loads(text) if text is not None else load(PACKAGES)
    except tomllib.TOMLDecodeError as exc:
        raise CatalogError(f"catalog/_packages.toml: {exc}") from exc
    if not document:
        raise CatalogError("catalog/_packages.toml: at least one tool is required")
    for tool, entry in document.items():
        where = f"catalog/_packages.toml [{tool}]"
        if not NAME.fullmatch(tool):
            raise CatalogError(f"{where}: invalid tool id")
        if not isinstance(entry, dict):
            raise CatalogError(f"{where}: expected a table")
        unknown = entry.keys() - {"layer", *DISTROS, "note"}
        if unknown:
            raise CatalogError(f"{where}: unknown keys: {', '.join(sorted(unknown))}")
        if entry.get("layer") not in {"base", "dev"}:
            raise CatalogError(f"{where}: layer must be base or dev")
        if not any(key in entry for key in DISTROS):
            raise CatalogError(f"{where}: at least one package manager is required")
        for key in (*DISTROS, "note"):
            if key in entry and (not isinstance(entry[key], str) or not entry[key]):
                raise CatalogError(f"{where}: {key} must be a non-empty string")
        for key in DISTROS:
            if key in entry and not PACKAGE.fullmatch(entry[key]):
                raise CatalogError(f"{where}: suspicious {key} package name: {entry[key]!r}")
    return document


def validate_tools() -> tuple[dict, dict]:
    document = load(TOOLS)
    if document.keys() - {"l1", "l2"}:
        raise CatalogError("catalog/tools.toml: only [l1] and [l2] tables are supported")
    l1 = document.get("l1")
    l2 = document.get("l2")
    if not isinstance(l1, dict) or not l1 or not isinstance(l2, dict) or not l2:
        raise CatalogError("catalog/tools.toml: both [l1] and [l2] are required")
    if set(l1) & set(l2):
        raise CatalogError("catalog/tools.toml: a tool cannot be in both layers")

    for tool, entry in l1.items():
        where = f"catalog/tools.toml [l1] {tool}"
        if not NAME.fullmatch(tool) or not isinstance(entry, dict):
            raise CatalogError(f"{where}: invalid entry")
        if entry.keys() - {"nix", "note", "config"}:
            raise CatalogError(f"{where}: only nix, note and config are supported")
        if not isinstance(entry.get("nix"), str) or not NIX.fullmatch(entry["nix"]):
            raise CatalogError(f"{where}: nix must be a nixpkgs attribute name")
        config = entry.get("config")
        if config is not None and (not isinstance(config, str) or config.startswith("/")
                                   or ".." in config.split("/")):
            raise CatalogError(f"{where}: config must be a relative home/chezmoi path")

    for tool, entry in l2.items():
        where = f"catalog/tools.toml [l2] {tool}"
        if not NAME.fullmatch(tool) or not isinstance(entry, dict):
            raise CatalogError(f"{where}: invalid entry")
        if entry.keys() - {"mise", "note", "exec", "aliases"}:
            raise CatalogError(f"{where}: only mise, note, exec and aliases are supported")
        if entry.get("mise") != tool:
            raise CatalogError(f"{where}: mise must equal the tool id")
        if "exec" in entry and (not isinstance(entry["exec"], str)
                               or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.+-]*", entry["exec"])):
            raise CatalogError(f"{where}: exec must be an executable name")

    try:
        expected_aliases = render_aliases(l2)
    except (OSError, ValueError, tomllib.TOMLDecodeError) as exc:
        raise CatalogError(f"catalog/tools.toml aliases: {exc}") from exc
    actual_aliases = ALIASES.read_text(encoding="utf-8") if ALIASES.exists() else ""
    if actual_aliases != expected_aliases:
        raise CatalogError("home/chezmoi/dot_config/shell/aliases.sh is stale; "
                           "run scripts/render_aliases.py")

    mise = load(MISE).get("tools")
    if not isinstance(mise, dict) or not mise:
        raise CatalogError("mise config: [tools] table required")
    if set(mise) != set(l2):
        only_tools = sorted(set(l2) - set(mise))
        only_mise = sorted(set(mise) - set(l2))
        raise CatalogError(
            "L2 and mise [tools] differ"
            f" (tools.toml only: {only_tools}; mise only: {only_mise})"
        )

    cache = validate_packages()
    for tool in l2:
        mapping = cache.get(tool)
        if not isinstance(mapping, dict) or not any(key in mapping for key in DISTROS):
            raise CatalogError(
                f"catalog/_packages.toml [{tool}]: at least one package manager is required"
            )
    return l1, l2


def validate_all() -> tuple[dict, dict, dict]:
    packages = validate_packages()
    l1, l2 = validate_tools()
    return packages, l1, l2


def section_bounds(lines: list[str], tool: str) -> tuple[int, int] | None:
    header = f"[{tool}]"
    start = next((i for i, line in enumerate(lines) if line.strip() == header), None)
    if start is None:
        return None
    end = next((i for i in range(start + 1, len(lines)) if lines[i].lstrip().startswith("[")), len(lines))
    return start, end


def set_package(tool: str, manager: str, name: str, layer: str) -> None:
    if not NAME.fullmatch(tool):
        raise CatalogError(f"invalid tool id: {tool!r}")
    if manager not in DISTROS:
        raise CatalogError(f"manager must be one of: {', '.join(DISTROS)}")
    if not PACKAGE.fullmatch(name):
        raise CatalogError(f"suspicious package name: {name!r}")

    original = PACKAGES.read_text(encoding="utf-8")
    lines = original.splitlines(keepends=True)
    bounds = section_bounds(lines, tool)
    if bounds is None:
        if lines and lines[-1].strip():
            lines.append("\n")
        lines.extend([f"[{tool}]\n", f'layer = "{layer}"\n', f'{manager} = "{name}"\n'])
    else:
        start, end = bounds
        prefix = re.compile(rf"^(\s*){re.escape(manager)}\s*=")
        index = next((i for i in range(start + 1, end) if prefix.match(lines[i])), None)
        if index is not None:
            indent = prefix.match(lines[index]).group(1)
            lines[index] = f'{indent}{manager} = "{name}"\n'
        else:
            layer = next((i for i in range(start + 1, end) if lines[i].lstrip().startswith("layer")), None)
            at = (layer + 1) if layer is not None else start + 1
            lines.insert(at, f'{manager} = "{name}"\n')

    updated = "".join(lines)
    validate_packages(updated)
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=PACKAGES.parent, prefix=".packages-", delete=False
    ) as stream:
        temporary = Path(stream.name)
        try:
            stream.write(updated)
            stream.close()
            temporary.replace(PACKAGES)
        finally:
            temporary.unlink(missing_ok=True)
    print(f"catalog/_packages.toml: [{tool}] {manager} = {name}")


def list_packages() -> None:
    packages, l1, l2 = validate_all()
    for tool, entry in packages.items():
        values = " ".join(f"{key}={entry[key]}" for key in DISTROS if key in entry)
        print(f"{tool}\t{entry['layer']}\t{values}")
    print(f"\nL1: {', '.join(l1)}")
    print(f"L2: {', '.join(l2)}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check", help="validate _packages.toml, tools.toml, mise and apt mapping")
    edit = sub.add_parser("set", help="set one package-manager name in _packages.toml")
    edit.add_argument("tool")
    edit.add_argument("manager", choices=DISTROS)
    edit.add_argument("name")
    edit.add_argument("--layer", choices=("base", "dev"), default="dev",
                      help="layer for a newly added tool (default: dev)")
    sub.add_parser("list", help="print the cache and layer inventory")
    args = parser.parse_args()

    try:
        if args.command == "check":
            packages, l1, l2 = validate_all()
            print(f"OK: {len(packages)} cached packages, L1={len(l1)}, L2={len(l2)}")
        elif args.command == "set":
            set_package(args.tool, args.manager, args.name, args.layer)
        else:
            list_packages()
    except CatalogError as exc:
        print(f"catalog: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
