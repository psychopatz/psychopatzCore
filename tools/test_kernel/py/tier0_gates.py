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
from .kahlua_load_order_guard import audit_kahlua_load_order
from .cross_mod_contract_audit import (
    BAD_UI_GLYPHS,
    GLYPH_ALLOWLIST,
    KNOWN_SPLIT_TRAPS,
    STRING_RE,
    strip_line_comment,
    strip_string_literals,
)

def _discover_pz_verify() -> Path:
    env = os.environ.get("PZ_VERIFY_SCRIPT")
    if env:
        return Path(env).expanduser()
    candidates = (
        Path.home() / "Desktop/Projects/Zomboid-devSkills/.agents/skills/pz-verify/scripts/pz_verify.py",
        Path.home() / "Desktop/Projects/Zomboid-devSkills/skills/pz-verify/scripts/pz_verify.py",
    )
    for cand in candidates:
        if cand.is_file():
            return cand
    return candidates[0]


DEFAULT_PZ_VERIFY = _discover_pz_verify()

BARE_SORT_RE = re.compile(r"\btable\.sort\s*\(\s*[^,)\n]+\s*\)")
HARDCODED_VER_RE = re.compile(r"""["'/]42\.(?:[0-9]{1,2})["'/]""")
PHASE_NAME_RE = re.compile(
    r"(?:^|_)(?:u\d+|w\d+|m\d+[a-z]?|l\d+|phase\d+|step\d+|milestone\d+|legacy|old|deprecated|v\d+)(?:_|\.)",
    re.IGNORECASE,
)
FIRST_PARTY_MOCK_RE = re.compile(
    r"^\s*(?:_G\.)?(?:PsychopatzCore|PNC|DTCommon|DTAbstract|DTLive|DynamicTrading)\.[A-Za-z0-9_.]+\s*=\s*(?:\{|function)",
    re.MULTILINE,
)
EVENT_HOOK_RE = re.compile(r"\bEvents\.([A-Za-z0-9_]+)\.(?:Add|Remove)\b")
CUSTOM_EVENT_RE = re.compile(r"""\bAddEvent\s*\(\s*["']([A-Za-z0-9_]+)["']""")
INSTANCEOF_RE = re.compile(r"""\binstanceof\s*\([^,]+,\s*["']([A-Za-z0-9_.]+)["']\s*\)""")
HIGH_RISK_GLOBAL_ARITY_RE = re.compile(
    r"""(?<![:.\w])(sendServerCommand|sendClientCommand|getSpecificPlayer|getPlayer|getOnlinePlayers|addVariableToSyncList|triggerEvent)\s*\("""
)
SORT_INLINE_COMP_RE = re.compile(
    r"""\b(?:table\.sort|Util\.sort|PC_Util\.sort|Core\.Sort|PNC\.Core\.Sort)\s*\([^,]+,\s*function\s*\(\s*([A-Za-z_]\w*)\s*,\s*([A-Za-z_]\w*)\s*\)"""
)
ALLOW_FAULT_INJECTION_TOKEN = "@allow-fault-injection"
HARNESS_LEAK_RE = re.compile(
    r"""\b(?:convo_sandbox|sandbox_worker|semantic_harness|test_kernel|offline_harness)\b|["']tools/"""
)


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
    events_path = core_repo / "tools/test_kernel/lua/b42_events.lua"
    if not snapshot_path.is_file() or not exposed_path.is_file() or not events_path.is_file():
        return GateResult(
            "b42_contract_freshness",
            False,
            "missing b42_contract_snapshot.json, b42_exposed_classes.lua, or b42_events.lua",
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


def _changed_mod_lua_files(repo_root: Path, target_files: list[Path] | None) -> tuple[bool, list[Path]]:
    mods_dir = repo_root / "Contents/mods"
    if not mods_dir.is_dir():
        return False, []
    if not target_files:
        return True, []
    lua_targets = [
        p for p in target_files
        if p.suffix == ".lua" and p.is_file() and mods_dir in p.resolve().parents
    ]
    return True, lua_targets


def _count_single_line_call_args(line: str, open_paren_idx: int) -> int | None:
    depth = 0
    in_quote: str | None = None
    escaped = False
    has_tokens = False
    commas = 0
    for idx in range(open_paren_idx, len(line)):
        ch = line[idx]
        if in_quote is not None:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == in_quote:
                in_quote = None
            continue
        if ch in ("'", '"'):
            in_quote = ch
            has_tokens = True
            continue
        if ch in "([{":
            depth += 1
            if idx > open_paren_idx:
                has_tokens = True
        elif ch in ")]}":
            depth -= 1
            if depth == 0 and ch == ")":
                return (commas + 1) if has_tokens else 0
            if depth < 0:
                return None
        elif ch == "," and depth == 1:
            commas += 1
        elif depth >= 1 and not ch.isspace():
            has_tokens = True
    return None


def check_b42_event_names(
    repo_root: Path,
    core_repo: Path,
    target_files: list[Path] | None = None,
) -> GateResult:
    has_mods, lua_targets = _changed_mod_lua_files(repo_root, target_files)
    if not has_mods:
        return GateResult("b42_event_names", True, "no Contents/mods directory")
    if not lua_targets:
        return GateResult("b42_event_names", True, "0 changed mod Lua files")

    snapshot_path = core_repo / "tools/test_kernel/b42_contract_snapshot.json"
    if not snapshot_path.is_file():
        return GateResult("b42_event_names", True, "SKIP (b42_contract_snapshot.json not found)")

    snap = json.loads(snapshot_path.read_text(encoding="utf-8"))
    known_events: set[str] = set(snap.get("events", []))
    for mod_lua in (repo_root / "Contents/mods").rglob("*.lua"):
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


def check_b42_instanceof_exposure(
    repo_root: Path,
    core_repo: Path,
    target_files: list[Path] | None = None,
) -> GateResult:
    has_mods, lua_targets = _changed_mod_lua_files(repo_root, target_files)
    if not has_mods:
        return GateResult("b42_instanceof_exposure", True, "no Contents/mods directory")
    if not lua_targets:
        return GateResult("b42_instanceof_exposure", True, "0 changed mod Lua files")

    snapshot_path = core_repo / "tools/test_kernel/b42_contract_snapshot.json"
    if not snapshot_path.is_file():
        return GateResult("b42_instanceof_exposure", True, "SKIP (b42_contract_snapshot.json not found)")
    exposed = set(json.loads(snapshot_path.read_text(encoding="utf-8")).get("exposed_classes", []))

    violations: list[str] = []
    for fp in lua_targets:
        rel = str(fp.relative_to(repo_root))
        lines = fp.read_text(encoding="utf-8", errors="ignore").splitlines()
        for idx, line in enumerate(lines, 1):
            if line.lstrip().startswith("--"):
                continue
            for m in INSTANCEOF_RE.finditer(line):
                cls = m.group(1).split(".")[-1]
                if cls not in exposed:
                    win = "\n".join(lines[max(0, idx - 7) : min(len(lines), idx + 6)])
                    if "getClassSimpleName" not in win and "typeof" not in win:
                        violations.append(
                            f"{rel}:{idx}: instanceof(..., '{cls}') is not in B42 exposed_classes without typeof/getClassSimpleName fallback"
                        )
    return GateResult(
        "b42_instanceof_exposure",
        len(violations) == 0,
        f"PASS {len(lua_targets)} changed mod file(s)" if not violations else f"FAIL {len(violations)} unexposed instanceof",
        tuple(violations[:20]),
    )


def check_b42_global_arity(
    repo_root: Path,
    core_repo: Path,
    target_files: list[Path] | None = None,
) -> GateResult:
    has_mods, lua_targets = _changed_mod_lua_files(repo_root, target_files)
    if not has_mods:
        return GateResult("b42_global_arity", True, "no Contents/mods directory")
    if not lua_targets:
        return GateResult("b42_global_arity", True, "0 changed mod Lua files")

    snapshot_path = core_repo / "tools/test_kernel/b42_contract_snapshot.json"
    if not snapshot_path.is_file():
        return GateResult("b42_global_arity", True, "SKIP (b42_contract_snapshot.json not found)")
    global_api = json.loads(snapshot_path.read_text(encoding="utf-8")).get("global_api", {})

    violations: list[str] = []
    for fp in lua_targets:
        rel = str(fp.relative_to(repo_root))
        text = fp.read_text(encoding="utf-8", errors="ignore")
        local_fns = set(
            re.findall(
                r"^\s*local\s+function\s+([A-Za-z_][A-Za-z0-9_]*)\b",
                text,
                re.MULTILINE,
            )
        )
        lines = text.splitlines()
        for idx, line in enumerate(lines, 1):
            stripped = line.lstrip()
            if stripped.startswith("--") or stripped.startswith("function ") or stripped.startswith("local function "):
                continue
            code = line.split("--", 1)[0]
            for m in HIGH_RISK_GLOBAL_ARITY_RE.finditer(code):
                fn = m.group(1)
                if fn in local_fns:
                    continue
                allowed = global_api.get(fn)
                if not allowed:
                    continue
                arity = _count_single_line_call_args(code, m.end() - 1)
                if arity is not None and arity not in allowed:
                    violations.append(f"{rel}:{idx}: {fn}() called with {arity} arg(s); B42 allows {allowed}")
    return GateResult(
        "b42_global_arity",
        len(violations) == 0,
        f"PASS {len(lua_targets)} changed mod file(s)" if not violations else f"FAIL {len(violations)} arity mismatch(es)",
        tuple(violations[:20]),
    )


def check_strict_sort_comparators(repo_root: Path, target_files: list[Path] | None = None) -> GateResult:
    has_mods, lua_targets = _changed_mod_lua_files(repo_root, target_files)
    if not has_mods:
        return GateResult("strict_sort_comparators", True, "no Contents/mods directory")
    if not lua_targets:
        return GateResult("strict_sort_comparators", True, "0 changed mod Lua files")

    violations: list[str] = []
    for fp in lua_targets:
        rel = str(fp.relative_to(repo_root))
        lines = fp.read_text(encoding="utf-8", errors="ignore").splitlines()
        for idx, line in enumerate(lines):
            m = SORT_INLINE_COMP_RE.search(line)
            if not m:
                continue
            a, b = m.group(1), m.group(2)
            body: list[str] = []
            depth = 1
            for off in range(min(30, len(lines) - idx)):
                bl = lines[idx + off]
                body.append(bl)
                clean = bl.split("--", 1)[0]
                clean = re.sub(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'', "", clean)
                openers = len(re.findall(r"\b(?:function|then|do|repeat)\b", clean))
                closers = len(re.findall(r"\b(?:end|until)\b", clean))
                if off == 0:
                    depth = 1 + (openers - 1) - closers
                else:
                    depth += openers - closers
                if depth <= 0:
                    break
            has_eq_guard = any(re.search(rf"\b{re.escape(a)}\s*==\s*{re.escape(b)}\b", bl) for bl in body)
            for off, bl in enumerate(body):
                s = bl.lstrip()
                if s.startswith("--"):
                    continue
                if re.search(r"\breturn\b[^-\n]*(?:<=|>=)", bl):
                    violations.append(f"{rel}:{idx + 1 + off}: non-strict <=/>= comparator")
                if (
                    not has_eq_guard
                    and re.search(rf"\bif\s+{re.escape(a)}\b[^\n]*\bthen\s+return\s+true\b", bl)
                    and not re.search(rf"\b{re.escape(b)}\b", bl)
                ):
                    violations.append(f"{rel}:{idx + 1 + off}: reflexive sort comparator returns true before checking {b}")
    return GateResult(
        "strict_sort_comparators",
        len(violations) == 0,
        f"PASS {len(lua_targets)} changed mod file(s)" if not violations else f"FAIL {len(violations)} bad comparator(s)",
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


def check_ascii_ui_glyphs(repo_root: Path, target_files: list[Path] | None = None) -> GateResult:
    has_mods, lua_targets = _changed_mod_lua_files(repo_root, target_files)
    if not has_mods:
        return GateResult("ascii_ui_glyphs", True, "no Contents/mods directory")
    if not lua_targets:
        return GateResult("ascii_ui_glyphs", True, "0 changed mod Lua files")

    violations: list[str] = []
    for fp in lua_targets:
        rel = str(fp.relative_to(repo_root))
        for idx, raw in enumerate(fp.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
            line = strip_line_comment(raw)
            if not any(g in line for g in BAD_UI_GLYPHS):
                continue
            for sm in STRING_RE.finditer(line):
                sval = sm.group(2)
                if (fp.name, sval) in GLYPH_ALLOWLIST:
                    continue
                found = [g for g in BAD_UI_GLYPHS if g in sval]
                if found:
                    violations.append(f"{rel}:{idx}: {''.join(found)} in {sval[:60]!r}")
    return GateResult(
        "ascii_ui_glyphs",
        len(violations) == 0,
        f"PASS {len(lua_targets)} changed mod file(s)" if not violations else f"FAIL {len(violations)} non-ASCII UI glyph(s)",
        tuple(violations[:20]),
    )


def check_split_system_traps(repo_root: Path, target_files: list[Path] | None = None) -> GateResult:
    has_mods, lua_targets = _changed_mod_lua_files(repo_root, target_files)
    if not has_mods:
        return GateResult("split_system_traps", True, "no Contents/mods directory")
    if not lua_targets:
        return GateResult("split_system_traps", True, "0 changed mod Lua files")

    violations: list[str] = []
    for fp in lua_targets:
        rel = str(fp.relative_to(repo_root))
        for idx, raw in enumerate(fp.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
            code = strip_string_literals(strip_line_comment(raw))
            for pattern, hint in KNOWN_SPLIT_TRAPS:
                if pattern in code:
                    violations.append(f"{rel}:{idx}: {pattern} ({hint})")
    return GateResult(
        "split_system_traps",
        len(violations) == 0,
        f"PASS {len(lua_targets)} changed mod file(s)" if not violations else f"FAIL {len(violations)} split-system trap(s)",
        tuple(violations[:20]),
    )


def check_mod_isolation(repo_root: Path, target_files: list[Path] | None = None) -> GateResult:
    """Ensure production code under Contents/mods/ never references test/harness tooling."""
    mods_dir = repo_root / "Contents/mods"
    if not mods_dir.is_dir():
        return GateResult("mod_isolation", True, "no Contents/mods directory")
    if target_files is not None:
        _, candidates = _changed_mod_lua_files(repo_root, target_files)
    else:
        candidates = sorted(mods_dir.rglob("*.lua"))
    violations: list[str] = []
    for fp in candidates:
        rel = str(fp.relative_to(repo_root))
        try:
            text = fp.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        for idx, line in enumerate(text.splitlines(), 1):
            code = strip_line_comment(line)
            if not code:
                continue
            m = HARNESS_LEAK_RE.search(code)
            if m:
                violations.append(f"{rel}:{idx}: {m.group(0)}")
    return GateResult(
        "mod_isolation",
        len(violations) == 0,
        f"PASS {len(candidates)} mod Lua file(s)" if not violations else f"FAIL {len(violations)} harness reference(s) in Contents/mods/",
        tuple(violations[:20]),
    )


def check_dialogue_quality(
    repo_root: Path,
    core_repo: Path,
    env: dict[str, str],
    lua_bin: str = "lua5.1",
) -> GateResult:
    gate_script = core_repo / "tools/test_kernel/lua/dialogue_quality_gate.lua"
    if not gate_script.is_file():
        return GateResult("dialogue_quality", True, "SKIP (dialogue_quality_gate.lua not found)")
    mods_dir = repo_root / "Contents/mods"
    if not mods_dir.is_dir():
        return GateResult("dialogue_quality", True, "no Contents/mods directory")

    gate_env = dict(env)
    gate_env.setdefault("PZ_TEST_REPOSITORY", str(repo_root))
    gate_env.setdefault("PZ_TEST_CORE_REPOSITORY", str(core_repo))
    # Scope repo-specific runtime folder name cleanly
    repo_name = repo_root.name
    if repo_name == "ProjectHoomans" and gate_env.get("PZ_TEST_HOOMANS_RUNTIME"):
        gate_env["PZ_TEST_REPO_RUNTIME"] = gate_env["PZ_TEST_HOOMANS_RUNTIME"]
    elif repo_name == "DynamicTrading" and gate_env.get("PZ_TEST_DYNAMIC_RUNTIME"):
        gate_env["PZ_TEST_REPO_RUNTIME"] = gate_env["PZ_TEST_DYNAMIC_RUNTIME"]
    else:
        gate_env["PZ_TEST_REPO_RUNTIME"] = gate_env.get("PZ_TEST_CORE_RUNTIME", "42.23")

    try:
        proc = subprocess.run(
            [lua_bin, str(gate_script)],
            cwd=str(repo_root),
            env=gate_env,
            capture_output=True,
            text=True,
            timeout=30,
        )
    except subprocess.TimeoutExpired:
        return GateResult("dialogue_quality", False, "TIMEOUT dialogue_quality_gate.lua")

    lines = [l.strip() for l in (proc.stdout + "\n" + proc.stderr).splitlines() if l.strip()]
    summary = lines[0] if lines else ("PASS" if proc.returncode == 0 else "FAIL")
    details = tuple(lines[1:26]) if proc.returncode != 0 else ()
    return GateResult("dialogue_quality", proc.returncode == 0, summary, details)


def check_kahlua_load_order(
    repo_root: Path,
    core_repo: Path,
    target_files: list[Path] | None = None,
) -> GateResult:
    """Enforce PZ Build 42 Kahlua2 boot-order safety on changed Lua files (and report full-repo counts)."""
    if not (repo_root / "Contents/mods").is_dir():
        return GateResult("kahlua_load_order", True, "no Contents/mods directory")
    # When running targeted/changed checks, fail on any hazard in target_files.
    # On full-suite runs, check git-changed files so new/edited code can never
    # introduce a Kahlua2 load-order crash (while existing legacy debt is surfaced
    # via `kahlua_load_order_guard.py <repo>`).
    effective_targets = target_files
    if effective_targets is None:
        try:
            proc = subprocess.run(
                ["git", "status", "--porcelain"],
                cwd=str(repo_root),
                capture_output=True,
                text=True,
                timeout=10,
            )
            if proc.returncode == 0:
                changed: list[Path] = []
                for ln in proc.stdout.splitlines():
                    if len(ln) >= 4:
                        rel = ln[3:].strip().split(" -> ")[-1]
                        if rel.endswith(".lua") and rel.startswith("Contents/mods/"):
                            p = (repo_root / rel).resolve()
                            if p.is_file():
                                changed.append(p)
                effective_targets = changed
        except Exception:
            effective_targets = []
    if not effective_targets:
        return GateResult("kahlua_load_order", True, "PASS 0 changed mod Lua files")
    hazards = audit_kahlua_load_order(repo_root, core_repo=core_repo, target_files=effective_targets)
    return GateResult(
        "kahlua_load_order",
        len(hazards) == 0,
        f"PASS {len(effective_targets)} changed Lua file(s)" if not hazards else f"FAIL {len(hazards)} Kahlua2 load-order hazard(s)",
        tuple(hazards[:20]),
    )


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
    results.append(check_b42_instanceof_exposure(repo_root, core_repo, target_files=changed_files))
    results.append(check_b42_global_arity(repo_root, core_repo, target_files=changed_files))
    results.append(check_strict_sort_comparators(repo_root, target_files=changed_files))
    results.append(check_ascii_ui_glyphs(repo_root, target_files=changed_files))
    results.append(check_split_system_traps(repo_root, target_files=changed_files))
    results.append(check_mod_isolation(repo_root, target_files=changed_files))
    results.append(check_kahlua_load_order(repo_root, core_repo, target_files=changed_files))
    results.append(check_pz_verify(repo_root, target_files=changed_files))
    results.append(check_contract_matrix(repo_root, core_repo, env, lua_bin=lua_bin))
    results.append(check_dialogue_quality(repo_root, core_repo, env, lua_bin=lua_bin))
    return results
