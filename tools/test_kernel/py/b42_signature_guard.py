#!/usr/bin/env python3
"""Verify pz_boundary_fakes.lua method names against decompiled Build 42 Java classes."""

from __future__ import annotations

import argparse
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path

DEFAULT_JAVA_ROOT = Path(
    os.environ.get(
        "PZ_DECOMPILER_JAVA_ROOT",
        "/home/psychopatz/Desktop/Projects/ZomboidDecompiler/output/source/zombie",
    )
)

ANNOTATION_RE = re.compile(r"^\s*--\s*@b42-class\s+(.+)$")
FACTORY_RE = re.compile(r"^\s*function\s+([A-Za-z0-9_.]+)\s*\(")
FIELD_FUNC_RE = re.compile(r"^\s*([A-Za-z][A-Za-z0-9_]*)\s*=\s*function\s*\(")
JAVA_METHOD_RE = re.compile(
    r"(?:public|protected|default)\s+(?:static\s+)?(?:final\s+)?(?:synchronized\s+)?"
    r"[A-Za-z0-9_<>\[\].,?\s]+\s+([A-Za-z_][A-Za-z0-9_]*)\s*\("
)


@dataclass(frozen=True)
class SignatureViolation:
    factory: str
    method: str
    classes: tuple[str, ...]
    reason: str


def extract_java_methods(java_path: Path) -> set[str]:
    text = java_path.read_text(encoding="utf-8", errors="ignore")
    return set(JAVA_METHOD_RE.findall(text))


def parse_annotated_factories(fakes_path: Path) -> list[tuple[str, tuple[str, ...], list[str]]]:
    """Parse `@b42-class` annotated Lua fake factories and their non-helper method names."""
    lines = fakes_path.read_text(encoding="utf-8", errors="ignore").splitlines()
    blocks: list[tuple[str, tuple[str, ...], list[str]]] = []

    pending_classes: tuple[str, ...] | None = None
    in_factory = False
    current_factory = ""
    current_classes: tuple[str, ...] = ()
    current_methods: list[str] = []
    in_return = False

    for line in lines:
        ann = ANNOTATION_RE.match(line)
        if ann:
            if in_factory and current_classes:
                blocks.append((current_factory, current_classes, current_methods))
            pending_classes = tuple(
                part.strip() for part in ann.group(1).split(",") if part.strip()
            )
            in_factory = False
            in_return = False
            current_methods = []
            continue

        fac = FACTORY_RE.match(line)
        if fac:
            if in_factory and current_classes:
                blocks.append((current_factory, current_classes, current_methods))
            if pending_classes:
                in_factory = True
                current_factory = fac.group(1)
                current_classes = pending_classes
                current_methods = []
                in_return = False
                pending_classes = None
            else:
                in_factory = False
            continue

        if in_factory:
            if re.match(r"^\s*(?:return|local\s+obj\s*=)\s*\{", line):
                in_return = True
                continue
            if in_return:
                if re.match(r"^\s*\}\s*$", line):
                    blocks.append((current_factory, current_classes, current_methods))
                    in_factory = False
                    in_return = False
                    continue
                if "-- @lua-helper" in line:
                    continue
                m = FIELD_FUNC_RE.match(line)
                if m:
                    name = m.group(1)
                    if not name.startswith("_"):
                        current_methods.append(name)

    if in_factory and current_classes:
        blocks.append((current_factory, current_classes, current_methods))

    return blocks


def validate_signatures(
    fakes_path: Path,
    java_root: Path = DEFAULT_JAVA_ROOT,
) -> tuple[bool, int, list[SignatureViolation], str]:
    """Validate all `@b42-class` fake methods against real Build 42 Java classes."""
    if not java_root.is_dir():
        return (True, 0, [], f"SKIP_NO_DECOMPILER ({java_root})")

    blocks = parse_annotated_factories(fakes_path)
    method_cache: dict[Path, set[str]] = {}
    violations: list[SignatureViolation] = []
    checked_methods = 0

    for factory, classes, methods in blocks:
        available: set[str] = set()
        missing_files: list[str] = []
        for cls_rel in classes:
            java_file = java_root / cls_rel
            if not java_file.is_file():
                missing_files.append(cls_rel)
                continue
            if java_file not in method_cache:
                method_cache[java_file] = extract_java_methods(java_file)
            available.update(method_cache[java_file])

        if missing_files:
            violations.append(
                SignatureViolation(
                    factory=factory,
                    method="<class>",
                    classes=classes,
                    reason=f"missing decompiled Java file(s): {', '.join(missing_files)}",
                )
            )
            continue

        for method in methods:
            checked_methods += 1
            if method not in available:
                violations.append(
                    SignatureViolation(
                        factory=factory,
                        method=method,
                        classes=classes,
                        reason=f"method '{method}' not found in {', '.join(classes)}",
                    )
                )

    ok = len(violations) == 0
    status = f"PASS {checked_methods} methods across {len(blocks)} B42 classes" if ok else f"FAIL {len(violations)} mismatch(es)"
    return (ok, checked_methods, violations, status)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--fakes",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "lua/pz_boundary_fakes.lua",
    )
    parser.add_argument("--java-root", type=Path, default=DEFAULT_JAVA_ROOT)
    args = parser.parse_args(argv)

    ok, _checked, violations, status = validate_signatures(args.fakes, args.java_root)
    print(f"[b42_signature_guard] {status}")
    for v in violations:
        print(f"  - {v.factory}.{v.method}: {v.reason}", file=sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
