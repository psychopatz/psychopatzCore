#!/usr/bin/env python3
"""Generate compact per-repository tests/test_manifest.json for fast --affected routing."""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

REQUIRE_RE = re.compile(r"""(?:require|load|read)\s*\(?\s*["']([^"']+)["']""")
LOAD_TRIPLE_RE = re.compile(
    r"""(?:load|read|path)\s*\(\s*["'][^"']+["']\s*,\s*["'][^"']+["']\s*,\s*["']([^"']+)["']"""
)
TEST_CASE_RE = re.compile(r"""^(\s*)(?:T|Kernel)\.test\s*\(\s*(["'])([^"']+)\2""")
CLOSE_PAREN_RE = re.compile(r"""^(\s*)end\s*\)\s*$""")


def discover_newest_runtime(repo_root: Path) -> str:
    mods_dir = repo_root / "Contents/mods"
    best = (-1, -1, "42.23")
    if mods_dir.is_dir():
        for mod_dir in mods_dir.iterdir():
            if not mod_dir.is_dir():
                continue
            for child in mod_dir.iterdir():
                if not child.is_dir():
                    continue
                m = re.match(r"^(\d+)\.(\d+)$", child.name)
                if m:
                    cand = (int(m.group(1)), int(m.group(2)), child.name)
                    if cand > best:
                        best = cand
    return best[2]


def _extract_referenced_stems(path: Path) -> set[str]:
    text = path.read_text(encoding="utf-8", errors="ignore")
    stems: set[str] = set()
    for match in REQUIRE_RE.findall(text) + LOAD_TRIPLE_RE.findall(text):
        norm = match.replace("\\", "/").replace(".", "/")
        leaf = norm.split("/")[-1]
        if leaf.endswith(".lua"):
            leaf = leaf[:-4]
        if leaf and len(leaf) >= 3:
            stems.add(leaf)
    return stems


def _extract_test_cases(path: Path) -> list[tuple[str, int, int]]:
    lines = path.read_text(encoding="utf-8", errors="ignore").splitlines()
    found: list[tuple[str, int, int]] = []
    for idx, line in enumerate(lines, 1):
        m = TEST_CASE_RE.match(line)
        if m:
            found.append((m.group(3), idx, len(m.group(1))))

    cases: list[tuple[str, int, int]] = []
    for pos, (name, start_line, indent_len) in enumerate(found):
        limit = found[pos + 1][1] - 1 if pos + 1 < len(found) else len(lines)
        end_line = limit
        for ln in range(limit, start_line, -1):
            cm = CLOSE_PAREN_RE.match(lines[ln - 1])
            if cm and len(cm.group(1)) == indent_len:
                end_line = ln
                break
        cases.append((name, start_line, end_line))
    return cases


def build_manifest(repo_root: Path) -> dict:
    repo_root = repo_root.resolve()
    tests_dir = repo_root / "tests"

    domains: dict[str, list[str]] = {}
    legacy_smokes: list[str] = []
    contracts: list[str] = []
    benchmarks: list[str] = []
    module_index: dict[str, list[str]] = {}
    case_index: dict[str, list[dict[str, object]]] = {}

    if (tests_dir / "contracts").is_dir():
        for fp in sorted((tests_dir / "contracts").rglob("*.lua")):
            contracts.append(str(fp.relative_to(repo_root)))

    if (tests_dir / "domains").is_dir():
        for fp in sorted((tests_dir / "domains").rglob("*_test.lua")):
            rel = str(fp.relative_to(repo_root))
            dom = fp.parent.name
            domains.setdefault(dom, []).append(rel)
            for stem in _extract_referenced_stems(fp):
                module_index.setdefault(stem, []).append(rel)
            for case_name, start_line, end_line in _extract_test_cases(fp):
                case_index.setdefault(case_name, []).append(
                    {"file": rel, "start": start_line, "end": end_line}
                )

    if tests_dir.is_dir():
        for fp in sorted(tests_dir.glob("*_smoke.lua")):
            rel = str(fp.relative_to(repo_root))
            legacy_smokes.append(rel)
            for stem in _extract_referenced_stems(fp):
                module_index.setdefault(stem, []).append(rel)

    if (tests_dir / "benchmarks").is_dir():
        for fp in sorted((tests_dir / "benchmarks").rglob("*.lua")):
            benchmarks.append(str(fp.relative_to(repo_root)))

    # Deduplicate and sort module index entries
    compact_index = {k: sorted(set(v)) for k, v in sorted(module_index.items())}
    sorted_case_index = {k: v for k, v in sorted(case_index.items())}

    # Discover Python tool tests
    python_fast: list[str] = []
    python_heavy: list[str] = []
    tools_dir = repo_root / "tools"
    if tools_dir.is_dir():
        for fp in sorted(tools_dir.rglob("test_*.py")):
            if ".venv" in fp.parts or "__pycache__" in fp.parts:
                continue
            rel = str(fp.relative_to(repo_root))
            if any(tok in rel for tok in ("asset_harness", "observatory", "sweep")):
                python_heavy.append(rel)
            else:
                python_fast.append(rel)

    return {
        "schema": "psychopatz.test-manifest.v1",
        "repo": repo_root.name,
        "active_runtime": discover_newest_runtime(repo_root),
        "contracts": contracts,
        "domains": domains,
        "legacy_smokes": legacy_smokes,
        "benchmarks": benchmarks,
        "python_fast": python_fast,
        "python_heavy": python_heavy,
        "module_index": compact_index,
        "case_index": sorted_case_index,
    }


def write_manifest(repo_root: Path) -> Path:
    manifest = build_manifest(repo_root)
    out = repo_root / "tests/test_manifest.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return out


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    args = parser.parse_args(argv)
    out = write_manifest(args.repo)
    data = json.loads(out.read_text(encoding="utf-8"))
    print(
        f"Manifest written: {out} "
        f"(domains={len(data['domains'])}, legacy_smokes={len(data['legacy_smokes'])}, "
        f"contracts={len(data['contracts'])}, indexed_modules={len(data['module_index'])})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
