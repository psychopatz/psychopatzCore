#!/usr/bin/env python3
"""Tier 0 static, Kahlua2, B42 signature, anti-drift, ownership, and contract gates."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

from .b42_contract_extractor import read_baseline_manifest
from .b42_signature_guard import DEFAULT_JAVA_ROOT, validate_signatures

DEFAULT_PZ_VERIFY = Path(
    os.environ.get(
        "PZ_VERIFY_SCRIPT",
        "/home/psychopatz/Desktop/Projects/Zomboid-devSkills/skills/pz-verify/scripts/pz_verify.py",
    )
)

BARE_SORT_RE = re.compile(r"\btable\.sort\s*\(\s*[^,)\n]+\s*\)")
HARDCODED_VER_RE = re.compile(r"""["'/]42\.(?:[0-9]{1,2})["'/]""")
PHASE_NAME_RE = re.compile(
    r"(?:^|_)(?:u\d+|w\d+|m\d+[a-z]?|l\d+|phase\d+|step\d+|milestone\d+|legacy|old|deprecated|v\d+)(?:_|\.)",
    re.IGNORECASE,
)
FIRST_PARTY_MOCK_RE = re.compile(
    r"^\s*(?:_G\.)?(?:PsychopatzCore|PNC|DTCommon|DTAbstract|DTHoomans|DynamicTrading)\.[A-Za-z0-9_.]+\s*=\s*(?:\{|function)",
    re.MULTILINE,
)
EVENT_HOOK_RE = re.compile(r"\bEvents\.([A-Za-z0-9_]+)\.(?:Add|Remove)\b")
CUSTOM_EVENT_RE = re.compile(r"""\bAddEvent\s*\(\s*["']([A-Za-z0-9_]+)["']""")
ALLOW_FAULT_INJECTION_TOKEN = "@allow-fault-injection"


@dataclass(frozen=True)
class GateResult:
    name: str
    passed: bool
    summary: str
    details: tuple[str, ...] = ()


def check_root_ownership(tests_dir: Path) -> GateResult:
    if not tests_dir.is_dir():
        return GateResult("root_ownership", True, "no tests/ dir")
    bad: list[str] = []
    for path in tests_dir.rglob("*"):
        try:
            if path.stat().st_uid == 0:
                bad.append(str(path.relative_to(tests_dir.parent)))
        except OSError:
            pass
    if bad:
        return GateResult(
            "root_ownership",
            False,
            f"{len(bad)} root-owned file(s) in tests/",
            tuple(bad[:20]),
        )
    return GateResult("root_ownership", True, "0 root-owned files")


def check_domain_test_hygiene(repo_root: Path, domain_files: list[Path] | None = None) -> list[GateResult]:
    """Enforce strict anti-drift rules on migrated tests under tests/domains/."""
    domains_dir = repo_root / "tests/domains"
    if domain_files is None:
        domain_files = sorted(domains_dir.rglob("*.lua")) if domains_dir.is_dir() else []

    bare_sorts: list[str] = []
    hardcoded_vers: list[str] = []
    phase_names: list[str] = []
    fp_mocks: list[str] = []

    for fp in domain_files:
        rel = str(fp.relative_to(repo_root))
        if PHASE_NAME_RE.search(fp.name):
            phase_names.append(rel)

        text = fp.read_text(encoding="utf-8", errors="ignore")
        lines = text.splitlines()
        for idx, line in enumerate(lines, 1):
            stripped = line.lstrip()
            if stripped.startswith("--"):
                continue
            if BARE_SORT_RE.search(line):
                bare_sorts.append(f"{rel}:{idx}")
            if HARDCODED_VER_RE.search(line):
                hardcoded_vers.append(f"{rel}:{idx}")

        if ALLOW_FAULT_INJECTION_TOKEN not in text:
            for match in FIRST_PARTY_MOCK_RE.finditer(text):
                line_no = text.count("\n", 0, match.start()) + 1
                fp_mocks.append(f"{rel}:{line_no}: {match.group(0).strip()}")

    return [
        GateResult(
            "bare_table_sort",
            len(bare_sorts) == 0,
            f"0 bare table.sort in {len(domain_files)} domain tests" if not bare_sorts else f"{len(bare_sorts)} bare table.sort violation(s)",
            tuple(bare_sorts[:20]),
        ),
        GateResult(
            "hardcoded_runtime_version",
            len(hardcoded_vers) == 0,
            f"0 hardcoded 42.xx paths in {len(domain_files)} domain tests" if not hardcoded_vers else f"{len(hardcoded_vers)} hardcoded 42.xx violation(s)",
            tuple(hardcoded_vers[:20]),
        ),
        GateResult(
            "phase_named_files",
            len(phase_names) == 0,
            "0 phase/milestone-named files in tests/domains/" if not phase_names else f"{len(phase_names)} phase-named file(s)",
            tuple(phase_names[:20]),
        ),
        GateResult(
            "first_party_mocks",
            len(fp_mocks) == 0,
            f"0 unapproved first-party mocks in {len(domain_files)} domain tests" if not fp_mocks else f"{len(fp_mocks)} unapproved first-party mock(s)",
            tuple(fp_mocks[:20]),
        ),
    ]


def check_b42_signatures(core_repo: Path, java_root: Path = DEFAULT_JAVA_ROOT) -> GateResult:
    fakes = core_repo / "tools/test_kernel/lua/pz_boundary_fakes.lua"
    ok, _checked, violations, status = validate_signatures(fakes, java_root)
    details = tuple(f"{v.factory}.{v.method}: {v.reason}" for v in violations[:20])
    return GateResult("b42_signatures", ok, status, details)


def check_b42_contract_freshness(core_repo: Path, java_root: Path = DEFAULT_JAVA_ROOT) -> GateResult:
    snapshot_path = core_repo / "tools/test_kernel/b42_contract_snapshot.json"
    exposed_path = core_repo / "tools/test_kernel/lua/b42_exposed_classes.lua"
    if not snapshot_path.is_file() or not exposed_path.is_file():
        return GateResult(
            "b42_contract_freshness",
            False,
            "missing b42_contract_snapshot.json or b42_exposed_classes.lua",
        )
    if not java_root.is_dir():
        return GateResult("b42_contract_freshness", True, f"SKIP_NO_DECOMPILER ({java_root})")
    try:
        snap = json.loads(snapshot_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return GateResult("b42_contract_freshness", False, f"invalid b42_contract_snapshot.json: {exc}")

    live_meta = read_baseline_manifest(java_root)
    mismatches: list[str] = []
    if live_meta.get("steam_build_id") and snap.get("steam_build_id") != live_meta.get("steam_build_id"):
        mismatches.append(f"steam_build_id snapshot={snap.get('steam_build_id')} live={live_meta.get('steam_build_id')}")
    if live_meta.get("jar_sha256") and snap.get("jar_sha256") != live_meta.get("jar_sha256"):
        mismatches.append("projectzomboid.jar sha256 changed; run b42_update_audit.py --write-snapshot")
    if mismatches:
        return GateResult("b42_contract_freshness", False, "B42 contract snapshot stale", tuple(mismatches))
    return GateResult(
        "b42_contract_freshness",
        True,
        f"PASS build={snap.get('steam_build_id')} exposed={len(snap.get('exposed_classes', []))}",
    )


def check_b42_event_names(
    repo_root: Path,
    core_repo: Path,
    target_files: list[Path] | None = None,
) -> GateResult:
    mods_dir = repo_root / "Contents/mods"
    if not mods_dir.is_dir():
        return GateResult("b42_event_names", True, "no Contents/mods directory")
    if not target_files:
        return GateResult("b42_event_names", True, "0 changed mod Lua files")

    lua_targets = [
        p for p in target_files
        if p.suffix == ".lua" and p.is_file() and mods_dir in p.resolve().parents
    ]
    if not lua_targets:
        return GateResult("b42_event_names", True, "0 changed mod Lua files")

    snapshot_path = core_repo / "tools/test_kernel/b42_contract_snapshot.json"
    if not snapshot_path.is_file():
        return GateResult("b42_event_names", True, "SKIP (b42_contract_snapshot.json not found)")

    snap = json.loads(snapshot_path.read_text(encoding="utf-8"))
    known_events: set[str] = set(snap.get("events", []))
    for mod_lua in mods_dir.rglob("*.lua"):
        txt = mod_lua.read_text(encoding="utf-8", errors="ignore")
        for m in CUSTOM_EVENT_RE.finditer(txt):
            known_events.add(m.group(1))

    violations: list[str] = []
    for fp in lua_targets:
        rel = str(fp.relative_to(repo_root))
        lines = fp.read_text(encoding="utf-8", errors="ignore").splitlines()
        for idx, line in enumerate(lines, 1):
            if line.lstrip().startswith("--"):
                continue
            for m in EVENT_HOOK_RE.finditer(line):
                ev = m.group(1)
                if ev not in known_events:
                    violations.append(f"{rel}:{idx}: Events.{ev} not found in Build 42 LuaEventManager")

    return GateResult(
        "b42_event_names",
        len(violations) == 0,
        f"PASS {len(lua_targets)} changed mod file(s)" if not violations else f"FAIL {len(violations)} unknown event(s)",
        tuple(violations[:20]),
    )


def check_pz_verify(repo_root: Path, target_files: list[Path] | None = None) -> GateResult:
    if not DEFAULT_PZ_VERIFY.is_file():
        return GateResult("pz_verify_kahlua", True, "SKIP (pz_verify.py not found)")

    mods_dir = repo_root / "Contents/mods"
    if not mods_dir.is_dir():
        return GateResult("pz_verify_kahlua", True, "no Contents/mods directory")

    if target_files is None:
        return GateResult("pz_verify_kahlua", True, "0 changed mod Lua files")

    lua_targets = [
        p for p in target_files
        if p.suffix == ".lua" and p.is_file() and mods_dir in p.resolve().parents
    ]
    if not lua_targets:
        return GateResult("pz_verify_kahlua", True, "0 changed mod Lua files")
    errors: list[str] = []
    for fp in lua_targets:
        proc = subprocess.run(
            [
                sys.executable,
                str(DEFAULT_PZ_VERIFY),
                "--file",
                str(fp),
                "--kahlua",
                "--severity",
                "ERROR",
                "--no-snippets",
            ],
            capture_output=True,
            text=True,
            timeout=30,
        )
        if proc.returncode != 0:
            errors.append(f"{fp.name}: {(proc.stdout + proc.stderr).strip()[:300]}")
    return GateResult(
        "pz_verify_kahlua",
        len(errors) == 0,
        f"PASS {len(lua_targets)} changed mod file(s)" if not errors else f"FAIL {len(errors)}/{len(lua_targets)} file(s)",
        tuple(errors[:10]),
    )


def check_contract_matrix(repo_root: Path, core_repo: Path, env: dict[str, str], lua_bin: str = "lua5.1") -> GateResult:
    contract_file = repo_root / "tests/contracts/api_boundaries.lua"
    if not contract_file.is_file():
        return GateResult("contract_matrix", True, "no tests/contracts/api_boundaries.lua")
    proc = subprocess.run(
        [lua_bin, str(contract_file)],
        cwd=str(repo_root),
        env=env,
        capture_output=True,
        text=True,
        timeout=60,
    )
    if proc.returncode != 0:
        out = [l for l in (proc.stdout + "\n" + proc.stderr).splitlines() if l.strip()]
        return GateResult("contract_matrix", False, "contract matrix failed", tuple(out[:25]))
    return GateResult("contract_matrix", True, "PASS api_boundaries.lua")


def run_tier0_gates(
    repo_root: Path,
    core_repo: Path,
    env: dict[str, str],
    lua_bin: str = "lua5.1",
    changed_files: list[Path] | None = None,
) -> list[GateResult]:
    results: list[GateResult] = []
    results.append(check_root_ownership(repo_root / "tests"))
    results.extend(check_domain_test_hygiene(repo_root))
    results.append(check_b42_signatures(core_repo))
    results.append(check_b42_contract_freshness(core_repo))
    results.append(check_b42_event_names(repo_root, core_repo, target_files=changed_files))
    results.append(check_pz_verify(repo_root, target_files=changed_files))
    results.append(check_contract_matrix(repo_root, core_repo, env, lua_bin=lua_bin))
    return results
