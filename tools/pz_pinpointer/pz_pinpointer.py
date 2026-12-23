#!/usr/bin/env python3
"""Unified PZ Build 42 update pinpointer across all Workshop mods.

Runs three zero-regex-false-positive checks:
  1. Real PZ Kahlua2 LuaCompiler bytecode check (syntax + near-limit warnings)
  2. emmylua_check type/method/global/syntax check against auto-generated javap B42 stubs
  3. Translation Java Formatter '%' audit (prevents UnknownFormatConversionException)
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
CORE_ROOT = HERE.parents[1]
WORKSHOP_ROOT = CORE_ROOT.parent
CACHE_DIR = CORE_ROOT / ".cache" / "pz_pinpointer"
REPORTS_DIR = CACHE_DIR / "reports"
JAVA_SRC = HERE / "KahluaSyntaxCheck.java"
CLASS_OUT = CACHE_DIR / "classes"

DEFAULT_PZ_DIR = Path(
    os.environ.get(
        "PZ_GAME_DIR",
        "/home/psychopatz/.steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid",
    )
)
DEFAULT_DECOMPILED_ZOMBIE = Path(
    os.environ.get(
        "PZ_DECOMPILER_JAVA_ROOT",
        "/home/psychopatz/Desktop/Projects/ZomboidDecompiler/output/source/zombie",
    )
)

ACTIVE_MODS = ("psychopatzCore", "DynamicTrading", "MarketSense", "ProjectHoomans")
BUILDS_DIR = CACHE_DIR / "builds"
NOISY_EMMY_RULES = (
    "need-check-nil",
    "unnecessary-if",
    "call-non-callable",
    "cast-local-type",
    "redundant-value",
    "duplicate-set-field",
    "redefined-local",
)
VALID_PCT_RE = re.compile(r"%(?:%|[0-9]+(?:\.[0-9]+)?[a-zA-Z]?|\.[0-9]+[fFeEgG]|[a-zA-Z])")
ALLOWED_CONV_CHARS = set("bBhHsScCdoxXeEfgGaAtTn")
TRANSLATION_ENTRY_RE = re.compile(r'^\s*([A-Za-z0-9_.\-]+)\s*=\s*"((?:\\.|[^"\\])*)"')


def ensure_kahlua_checker(pz_dir: Path) -> Path:
    class_file = CLASS_OUT / "KahluaSyntaxCheck.class"
    if not class_file.is_file() or class_file.stat().st_mtime < JAVA_SRC.stat().st_mtime:
        CLASS_OUT.mkdir(parents=True, exist_ok=True)
        # No compile-time dependency on projectzomboid.jar (uses reflection so javac 17 compiles cleanly).
        proc = subprocess.run(
            ["javac", "-d", str(CLASS_OUT), str(JAVA_SRC)],
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(f"Failed to compile KahluaSyntaxCheck.java:\n{proc.stderr}")
    return class_file


def _resolve_pz_java(pz_dir: Path) -> str:
    bundled = pz_dir / "jre64" / "bin" / "java"
    if bundled.is_file() and os.access(bundled, os.X_OK):
        return str(bundled)
    return shutil.which("java") or "java"


def ensure_stubs(pz_dir: Path, decompiled: Path, force: bool = False) -> tuple[Path, Path]:
    from generate_b42_stubs import generate_stubs, read_steam_build_id

    stubs_path = CACHE_DIR / "b42_stubs.d.lua"
    api_path = CACHE_DIR / "b42_full_api.json"
    current_build = read_steam_build_id(pz_dir, decompiled)
    needs_build = force or not stubs_path.is_file() or not api_path.is_file()
    if not needs_build:
        try:
            cached = json.loads(api_path.read_text(encoding="utf-8"))
            if cached.get("steam_build_id") != current_build:
                needs_build = True
        except (OSError, ValueError):
            needs_build = True
    if needs_build:
        info = generate_stubs(pz_dir, decompiled, CACHE_DIR)
        BUILDS_DIR.mkdir(parents=True, exist_ok=True)
        archived = BUILDS_DIR / f"b42_{info['steam_build_id']}.json"
        if not archived.is_file():
            archived.write_bytes(api_path.read_bytes())
        print(
            f"[stubs] generated build={info['steam_build_id']} "
            f"classes={info['classes']} methods={info['total_methods']} "
            f"globals={info['globals']} events={info['events']}"
        )
    return stubs_path, api_path


def diff_api_snapshots(old_path: Path, new_path: Path) -> dict[str, Any]:
    old = json.loads(old_path.read_text(encoding="utf-8"))
    new = json.loads(new_path.read_text(encoding="utf-8"))

    old_ev, new_ev = set(old.get("events", [])), set(new.get("events", []))
    old_g, new_g = old.get("globals", {}), new.get("globals", {})
    old_c, new_c = old.get("classes", {}), new.get("classes", {})

    removed_globals = sorted(set(old_g) - set(new_g))
    added_globals = sorted(set(new_g) - set(old_g))
    changed_globals = {
        name: {"old": old_g[name], "new": new_g[name]}
        for name in sorted(set(old_g) & set(new_g))
        if old_g[name] != new_g[name]
    }

    removed_classes = sorted(set(old_c) - set(new_c))
    added_classes = sorted(set(new_c) - set(old_c))
    removed_methods: dict[str, list[str]] = {}
    changed_methods: dict[str, list[str]] = {}
    for cls in sorted(set(old_c) & set(new_c)):
        om, nm = old_c[cls].get("methods", {}), new_c[cls].get("methods", {})
        rem = sorted(set(om) - set(nm))
        if rem:
            removed_methods[cls] = rem
        chg = sorted(m for m in (set(om) & set(nm)) if om[m] != nm[m])
        if chg:
            changed_methods[cls] = chg

    return {
        "old_build": old.get("steam_build_id"),
        "new_build": new.get("steam_build_id"),
        "events_removed": sorted(old_ev - new_ev),
        "events_added": sorted(new_ev - old_ev),
        "globals_removed": removed_globals,
        "globals_added": added_globals,
        "globals_signature_changed": changed_globals,
        "classes_removed": removed_classes,
        "classes_added": added_classes,
        "methods_removed": removed_methods,
        "methods_signature_changed": changed_methods,
    }


def find_mod_lua_roots(mod_repo: Path) -> list[Path]:
    contents = mod_repo / "Contents" / "mods"
    if not contents.is_dir():
        return []
    roots: list[Path] = []
    for mod_dir in sorted(contents.iterdir()):
        if not mod_dir.is_dir():
            continue
        for child in sorted(mod_dir.iterdir()):
            if child.is_dir() and (child.name == "common" or re.match(r"^\d+\.\d+$", child.name)):
                lua_dir = child / "media" / "lua"
                if lua_dir.is_dir():
                    roots.append(lua_dir)
    return roots


def run_kahlua_check(mod_repo: Path, pz_dir: Path) -> dict[str, Any]:
    lua_roots = find_mod_lua_roots(mod_repo)
    if not lua_roots:
        return {"scanned": 0, "failed": 0, "warned": 0, "errors": [], "warnings": []}
    jar_path = pz_dir / "projectzomboid.jar"
    java_bin = _resolve_pz_java(pz_dir)
    proc = subprocess.run(
        [java_bin, "-cp", f"{CLASS_OUT}{os.pathsep}{jar_path}", "KahluaSyntaxCheck", "--json", *[str(p) for p in lua_roots]],
        capture_output=True,
        text=True,
        check=False,
    )
    out = proc.stdout.strip()
    try:
        return json.loads(out)
    except ValueError:
        return {
            "scanned": 0,
            "failed": 1,
            "warned": 0,
            "errors": [{"file": str(mod_repo), "type": "RunnerError", "message": (out + " " + proc.stderr).strip()[:300]}],
            "warnings": [],
        }


def _check_pct_value(rel: str, ln: int, key: str, val: str, errors: list[dict[str, str]]) -> None:
    i = 0
    while i < len(val):
        if val[i] != "%":
            i += 1
            continue
        if i + 1 >= len(val):
            errors.append({"file": f"{rel}:{ln}", "key": key, "message": "trailing bare '%' in translation value"})
            break
        nxt = val[i + 1]
        if nxt == "%" or nxt.isdigit():
            i += 2
            continue
        if nxt in (" ", "\t", ")", ",", ".", ";", ":", "]", "}"):
            errors.append({"file": f"{rel}:{ln}", "key": key, "message": f"bare '%{nxt}' may crash Java Formatter"})
            i += 2
            continue
        if nxt not in ALLOWED_CONV_CHARS:
            errors.append({"file": f"{rel}:{ln}", "key": key, "message": f"invalid format conversion '%{nxt}' (Java Formatter risk)"})
        i += 2


def run_translation_percent_check(mod_repo: Path) -> dict[str, Any]:
    contents = mod_repo / "Contents" / "mods"
    if not contents.is_dir():
        return {"scanned": 0, "failed": 0, "errors": []}
    scanned = 0
    errors: list[dict[str, str]] = []
    for path in sorted(contents.rglob("*")):
        if not path.is_file() or path.suffix.lower() not in (".txt", ".json"):
            continue
        if "/Translate/" not in str(path).replace("\\", "/"):
            continue
        scanned += 1
        rel = str(path.relative_to(mod_repo))
        if path.suffix.lower() == ".json":
            try:
                payload = json.loads(path.read_text(encoding="utf-8", errors="replace"))
            except (OSError, ValueError) as exc:
                errors.append({"file": rel, "key": "<json>", "message": f"invalid JSON: {exc}"})
                continue
            if isinstance(payload, dict):
                for key, val in payload.items():
                    if isinstance(val, str) and "%" in val:
                        _check_pct_value(rel, 0, str(key), val, errors)
            continue
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for ln, raw in enumerate(lines, 1):
            stripped = raw.strip()
            if stripped.startswith("--") or stripped.startswith("//"):
                continue
            m = TRANSLATION_ENTRY_RE.match(raw)
            if not m or "%" not in m.group(2):
                continue
            _check_pct_value(rel, ln, m.group(1), m.group(2), errors)
    return {"scanned": scanned, "failed": len(errors), "errors": errors}


def run_emmylua_check(mod_repo: Path, stubs_path: Path, pz_dir: Path, include_style: bool = False) -> dict[str, Any]:
    if not shutil.which("emmylua_check"):
        return {"available": False, "errors": 0, "warnings": 0, "by_code": {}, "items": []}
    lua_roots = find_mod_lua_roots(mod_repo)
    if not lua_roots:
        return {"available": True, "errors": 0, "warnings": 0, "by_code": {}, "items": []}

    # Include generated javap B42 stubs + vanilla PZ media/lua + sibling active-mod libraries.
    libraries = [str(stubs_path)]
    vanilla_lua = pz_dir / "media" / "lua"
    if vanilla_lua.is_dir():
        libraries.append(str(vanilla_lua))
    for sib in ACTIVE_MODS:
        sib_repo = WORKSHOP_ROOT / sib
        if sib_repo.is_dir() and sib_repo.resolve() != mod_repo.resolve():
            libraries.extend(str(p) for p in find_mod_lua_roots(sib_repo))

    disabled = [] if include_style else list(NOISY_EMMY_RULES)
    cfg = {
        "runtime": {"version": "Lua5.1"},
        "workspace": {
            "library": libraries,
            "ignoreDir": [".git", "tests", "tools", ".cache"],
        },
        "diagnostics": {
            "disable": disabled,
            "severity": {
                "undefined-global": "warning",
                "undefined-field": "warning",
                "param-type-mismatch": "warning",
                "redundant-parameter": "warning",
                "missing-parameter": "warning",
                "unresolved-require": "error",
                "syntax-error": "error",
            },
        },
    }
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as tf:
        json.dump(cfg, tf)
        cfg_path = Path(tf.name)

    try:
        proc = subprocess.run(
            [
                "emmylua_check",
                "-c", str(cfg_path),
                "-f", "json",
                "--severity", "warn",
                *[str(p) for p in lua_roots],
            ],
            capture_output=True,
            text=True,
            check=False,
            timeout=120,
        )
        raw = proc.stdout.strip()
        if not raw:
            return {"available": True, "errors": 0, "warnings": 0, "by_code": {}, "items": []}
        try:
            data = json.loads(raw)
        except ValueError:
            return {"available": True, "errors": 0, "warnings": 0, "by_code": {"parse_error": 1}, "items": [{"message": raw[:200]}]}
        raw_items = data if isinstance(data, list) else data.get("diagnostics", data.get("issues", data.get("results", [])))
        items: list[dict[str, Any]] = []
        if isinstance(raw_items, list):
            for entry in raw_items:
                if not isinstance(entry, dict):
                    continue
                # emmylua_check emits [{ "file": "...", "diagnostics": [...] }, ...]
                if isinstance(entry.get("diagnostics"), list):
                    fpath = entry.get("file", "")
                    for diag in entry["diagnostics"]:
                        if isinstance(diag, dict):
                            diag.setdefault("file", fpath)
                            items.append(diag)
                else:
                    items.append(entry)
        elif isinstance(data, dict):
            for k, v in data.items():
                if isinstance(v, list):
                    for diag in v:
                        if isinstance(diag, dict):
                            diag.setdefault("file", k)
                            items.append(diag)
        by_code: Counter[str] = Counter()
        err_count = 0
        warn_count = 0
        for d in items:
            code = str(d.get("code") or d.get("rule") or "unknown")
            sev = str(d.get("severity") or "").lower()
            by_code[code] += 1
            if "err" in sev or sev == "1":
                err_count += 1
            else:
                warn_count += 1
        # Keep errors first, then sample warnings for compact reports
        sorted_items = sorted(items, key=lambda d: (0 if "err" in str(d.get("severity", "")).lower() or str(d.get("severity", "")) == "1" else 1))
        return {
            "available": True,
            "errors": err_count,
            "warnings": warn_count,
            "by_code": dict(by_code.most_common(12)),
            "items": sorted_items[:50],
        }
    except subprocess.TimeoutExpired:
        return {"available": True, "errors": 1, "warnings": 0, "by_code": {"timeout": 1}, "items": [{"message": "emmylua_check timed out (120s)"}]}
    finally:
        cfg_path.unlink(missing_ok=True)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="PZ Build 42 update pinpointer across Workshop mods.")
    parser.add_argument("--all", action="store_true", help="Scan all Workshop mods (default: 4 active mods)")
    parser.add_argument("--mod", action="append", default=[], help="Specific mod folder name(s) under Workshop")
    parser.add_argument("--rebuild-stubs", action="store_true", help="Force regenerate javap EmmyLua stubs")
    parser.add_argument("--fast", action="store_true", help="Skip emmylua_check (Kahlua2 + I18N-% only)")
    parser.add_argument("--skip-emmylua", action="store_true", help="Alias for --fast")
    parser.add_argument("--strict-style", action="store_true", help="Include noisy EmmyLua style/nil-guard warnings")
    parser.add_argument("--diff-build", nargs="+", metavar="API_JSON", help="Diff old_api.json [new_api.json] snapshots")
    parser.add_argument("--jobs", type=int, default=4, help="Parallel mod workers")
    parser.add_argument("--pz-dir", type=Path, default=DEFAULT_PZ_DIR)
    parser.add_argument("--decompiled", type=Path, default=DEFAULT_DECOMPILED_ZOMBIE)
    parser.add_argument("--json", action="store_true", help="Emit JSON summary")
    args = parser.parse_args(argv)

    t0 = time.monotonic()
    ensure_kahlua_checker(args.pz_dir)
    stubs_path, api_path = ensure_stubs(args.pz_dir, args.decompiled, force=args.rebuild_stubs)

    if args.diff_build:
        old_p = Path(args.diff_build[0])
        new_p = Path(args.diff_build[1]) if len(args.diff_build) > 1 else api_path
        diff = diff_api_snapshots(old_p, new_p)
        print(json.dumps(diff, indent=2))
        return 0

    if args.mod:
        mods = [WORKSHOP_ROOT / name for name in args.mod]
    elif args.all:
        mods = [p for p in sorted(WORKSHOP_ROOT.iterdir()) if p.is_dir() and (p / "Contents/mods").is_dir()]
    else:
        mods = [WORKSHOP_ROOT / name for name in ACTIVE_MODS if (WORKSHOP_ROOT / name / "Contents/mods").is_dir()]

    skip_emmy = args.skip_emmylua or args.fast
    REPORTS_DIR.mkdir(parents=True, exist_ok=True)

    def _scan_mod(mod_repo: Path) -> dict[str, Any]:
        kahlua = run_kahlua_check(mod_repo, args.pz_dir)
        i18n = run_translation_percent_check(mod_repo)
        emmy = (
            {"available": False, "errors": 0, "warnings": 0, "by_code": {}, "items": []}
            if skip_emmy
            else run_emmylua_check(mod_repo, stubs_path, args.pz_dir, include_style=args.strict_style)
        )
        row = {
            "mod": mod_repo.name,
            "kahlua": kahlua,
            "i18n_pct": i18n,
            "emmylua": emmy,
        }
        (REPORTS_DIR / f"{mod_repo.name}.json").write_text(json.dumps(row, indent=2), encoding="utf-8")
        return row

    with ThreadPoolExecutor(max_workers=max(1, min(args.jobs, len(mods)))) as pool:
        summary = list(pool.map(_scan_mod, mods))

    elapsed = time.monotonic() - t0
    if args.json:
        print(json.dumps({"elapsed_sec": round(elapsed, 2), "mods": summary}, indent=2))
        return 0

    print(f"PZ PINPOINTER ({elapsed:.2f}s) | reports -> {REPORTS_DIR}")
    print(f"{'MOD':20s} {'KAHLUA':>14s} {'I18N-%':>8s} {'EMMY(E/W)':>12s}  TOP EMMY CODES")
    print("-" * 88)
    for row in summary:
        k = row["kahlua"]
        i = row["i18n_pct"]
        e = row["emmylua"]
        k_str = f"{k['failed']}E/{k['warned']}W ({k['scanned']})"
        i_str = f"{i['failed']} ({i['scanned']})"
        e_str = f"{e['errors']}E/{e['warnings']}W" if e["available"] else "skip"
        top_codes = ", ".join(f"{c}:{n}" for c, n in list(e["by_code"].items())[:4])
        print(f"{row['mod']:20s} {k_str:>14s} {i_str:>8s} {e_str:>12s}  {top_codes}")
        for err in k["errors"][:5]:
            print(f"  [KAHLUA] {err['file']}: {err['message']}")
        for err in i["errors"][:5]:
            print(f"  [I18N-%] {err['file']} ({err['key']}): {err['message']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
