#!/usr/bin/env python3
"""Copy selected Chezmoi source paths into a target home without chezmoi.

This is a small bootstrap for containers: it understands only the static
attribute prefixes `dot_`, `private_`, and `executable_`. Templates, scripts,
and symlinks are rejected rather than guessed at.
"""

import argparse
from pathlib import Path
import shutil
import sys
import tomllib

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "catalog/tools.toml"
DEFAULT_SOURCE = ROOT / "home/chezmoi"


def load_config_paths(tool: str) -> list[str]:
    with TOOLS.open("rb") as stream:
        document = tomllib.load(stream)
    for layer in ("l1", "l2"):
        entry = document.get(layer, {}).get(tool)
        if isinstance(entry, dict) and isinstance(entry.get("config"), str):
            return [entry["config"]]
    raise ValueError(f"tool has no config path in catalog/tools.toml: {tool}")


def target_component(component: str) -> tuple[str, int | None]:
    name = component
    mode = None
    while True:
        if name.startswith("private_"):
            mode = 0o600
            name = name.removeprefix("private_")
        elif name.startswith("executable_"):
            mode = (mode or 0o644) | 0o111
            name = name.removeprefix("executable_")
        elif name.startswith("dot_"):
            name = "." + name.removeprefix("dot_")
            break
        else:
            break
    if name in {"", ".", ".."} or name.startswith("."):
        if not name.startswith(".") or name in {".", ".."}:
            raise ValueError(f"unsafe target name: {component!r}")
    return name, mode


def walk(source_root: Path, relative: str, target_root: Path, force: bool, dry_run: bool) -> int:
    source = source_root / relative
    if not source.exists():
        raise ValueError(f"source path does not exist: {source}")
    if source.is_symlink():
        raise ValueError(f"refusing a symlink: {source}")
    if source.is_file():
        raise ValueError(f"expected a directory or file naming, got a file: {source}")

    changed = 0
    for entry in sorted(source.rglob("*")):
        if entry.name.startswith(".chezmoi"):
            continue
        if entry.is_symlink():
            raise ValueError(f"refusing a symlink: {entry}")
        if entry.name.endswith(".tmpl"):
            raise ValueError(f"template is not supported here: {entry}")
        if entry.name.startswith("run_"):
            raise ValueError(f"chezmoi script is not a dotfile: {entry}")

        rel = Path(relative) / entry.relative_to(source)
        parts = []
        for component in rel.parts:
            name, mode = target_component(component)
            parts.append((name, mode))
        destination = target_root.joinpath(*(name for name, _ in parts))
        if entry.is_dir():
            if not dry_run:
                destination.mkdir(parents=True, exist_ok=True)
            continue

        if destination.exists() or destination.is_symlink():
            if not force:
                print(f"skip existing: {destination}")
                continue
            if destination.is_symlink():
                raise ValueError(f"refusing to overwrite a symlink: {destination}")
        print(f"copy {entry.relative_to(source_root)} -> {destination}")
        if not dry_run:
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(entry, destination)
            mode = parts[-1][1]
            if mode is not None:
                destination.chmod(mode)
        changed += 1
    return changed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--target", type=Path, required=True)
    parser.add_argument("--tool", help="read config path from catalog/tools.toml")
    parser.add_argument("--path", action="append", default=[], help="source-relative path")
    parser.add_argument("--force", action="store_true", help="overwrite existing files")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    try:
        paths = list(args.path)
        if args.tool:
            paths.extend(load_config_paths(args.tool))
        if not paths:
            raise ValueError("provide --tool or --path")
        target = args.target
        if not target.is_absolute():
            raise ValueError("--target must be absolute")
        if target.exists() and target.is_symlink():
            raise ValueError("--target must not be a symlink")
        if not target.is_dir():
            raise ValueError("--target must be an existing directory")
        changed = 0
        for relative in paths:
            print(f"source: {args.source / relative}")
            changed += walk(args.source.resolve(), relative, target, args.force, args.dry_run)
        print(f"{'would copy' if args.dry_run else 'copied'} {changed} file(s)")
    except (OSError, ValueError, tomllib.TOMLDecodeError) as exc:
        print(f"seed-home: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
