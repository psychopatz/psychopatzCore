#!/usr/bin/env python3
"""One-command plug-and-play expansion validator for the PsychopatzCore ecosystem.

Validates any third-party or first-party expansion folder for:
  1. Lua 5.1 syntax (`luac5.1 -p`)
  2. Kahlua2 & Build 42 runtime rules (no bare table.sort, no next()/goto/bit32,
     no parenthesized string require("..."), pure-ASCII source, server role guard)
  3. Headless live registration against PsychopatzCore (and optional downstream
     mods), verifying zero rejected PC_Registry entries, zero unresolved
     pendingExtensions, zero Dialogue compile errors, and zero DialogueStories errors.

Usage:
  python3 tools/validate_expansion.py /path/to/MyExpansion
  python3 tools/validate_expansion.py /path/to/MyExpansion --with-all
  python3 tools/validate_expansion.py --self-test
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

WORKSHOP_ROOT = Path(__file__).resolve().parents[2]
CORE_ROOT = Path(__file__).resolve().parents[1]

RE_BARE_SORT = re.compile(r"\btable\.sort\s*\(")
RE_PAREN_REQ = re.compile(r'\brequire\s*\(\s*["\']')
RE_KAHLUA_HAZARD = re.compile(r"\b(next\s*\(|bit32\b|table\.unpack\b|goto\s+[A-Za-z_])")
RE_SERVER_GUARD = re.compile(r"AllowsServerCode\s*\(")


def strip_lua_comment(line: str) -> str:
    idx = line.find("--")
    return line[:idx] if idx >= 0 else line


def static_check_lua(file_path: Path, root: Path, luac_bin: str | None) -> list[str]:
    issues: list[str] = []
    rel = str(file_path.relative_to(root))

    if luac_bin:
        proc = subprocess.run(
            [luac_bin, "-p", str(file_path)],
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            err = (proc.stderr or proc.stdout).strip().splitlines()[0]
            issues.append(f"{rel}: syntax_error: {err}")

    raw_bytes = file_path.read_bytes()
    text = raw_bytes.decode("utf-8", errors="replace")

    for lineno, line in enumerate(text.splitlines(), 1):
        code = strip_lua_comment(line)
        if RE_BARE_SORT.search(code):
            issues.append(f"{rel}:{lineno}: bare table.sort() forbidden (use PC_Util.sort)")
        if RE_PAREN_REQ.search(code):
            issues.append(f"{rel}:{lineno}: parenthesized require(\"...\") forbidden (use bare require \"...\")")
        m_haz = RE_KAHLUA_HAZARD.search(code)
        if m_haz:
            issues.append(f"{rel}:{lineno}: Kahlua2 hazard '{m_haz.group(1).strip()}'")
        for ch in line:
            if ord(ch) > 127:
                issues.append(f"{rel}:{lineno}: non-ASCII character U+{ord(ch):04X}")
                break

    norm = rel.replace("\\", "/")
    if "/lua/server/" in norm or norm.startswith("server/"):
        if not RE_SERVER_GUARD.search(text):
            issues.append(f"{rel}: server file missing RuntimeRole.AllowsServerCode() guard")

    return issues


def collect_shared_lua(target: Path) -> list[Path]:
    files = sorted(target.rglob("*.lua"))
    shared = []
    for f in files:
        norm = f.as_posix()
        if "/lua/client/" in norm or "/lua/server/" in norm:
            continue
        shared.append(f)
    return shared


def runtime_check_lua(
    target: Path,
    lua_bin: str,
    with_marketsense: bool = False,
    with_dt: bool = False,
    with_hoomans: bool = False,
) -> tuple[bool, list[str], list[str]]:
    shared_files = collect_shared_lua(target)
    if not shared_files:
        return True, ["No shared Lua files to execute headlessly."], []

    pkg_paths = [
        f"{CORE_ROOT}/Contents/mods/PsychopatzCore/42.23/media/lua/shared/?.lua",
        f"{CORE_ROOT}/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua",
    ]
    if with_marketsense:
        pkg_paths += [
            f"{WORKSHOP_ROOT}/MarketSense/Contents/mods/MarketSense/42.23/media/lua/shared/?.lua",
            f"{WORKSHOP_ROOT}/MarketSense/Contents/mods/MarketSense/common/media/lua/shared/?.lua",
        ]
    if with_dt:
        pkg_paths += [
            f"{WORKSHOP_ROOT}/DynamicTrading/Contents/mods/DTCommon/42.23/media/lua/shared/?.lua",
            f"{WORKSHOP_ROOT}/DynamicTrading/Contents/mods/DTCommon/common/media/lua/shared/?.lua",
        ]
    if with_hoomans:
        pkg_paths += [
            f"{WORKSHOP_ROOT}/ProjectHoomans/Contents/mods/ProjectHoomans/42.23/media/lua/shared/?.lua",
            f"{WORKSHOP_ROOT}/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/?.lua",
        ]

    # Also include expansion's own shared root(s)
    for sub in ("media/lua/shared", "42.23/media/lua/shared", "common/media/lua/shared"):
        for cand in target.rglob(sub):
            if cand.is_dir():
                pkg_paths.append(f"{cand.as_posix()}/?.lua")
    pkg_paths.append(f"{target.as_posix()}/?.lua")

    file_list_lua = ",\n".join(f"    {f.as_posix()!r}" for f in shared_files)
    bootstrap_extra = []
    if with_marketsense:
        bootstrap_extra.append('pcall(require, "MarketSense/Pricing/MS_PricingRegistry")')
        bootstrap_extra.append('pcall(require, "MarketSense/signatures/tags/MS_SignatureRegistry")')
    if with_dt:
        bootstrap_extra.append('pcall(require, "DTCommon/Registries/FluidCommerceRegistry")')
        bootstrap_extra.append('pcall(require, "DTCommon/Registries/MarketProfileRegistry")')
        bootstrap_extra.append('pcall(require, "DTCommon/Registries/MarketEventRegistry")')
    if with_hoomans:
        bootstrap_extra.append('pcall(require, "PNC/Core/Relationships/PNC_SocialEventRegistry")')
        bootstrap_extra.append('pcall(require, "PNC/Core/Behaviors/PNC_BehaviorRegistry")')

    driver = f"""
package.path = {(';'.join(pkg_paths) + ';')!r} .. package.path
Events = setmetatable({{}}, {{
    __index = function(t, k)
        local ev = {{ Add = function() end, Remove = function() end }}
        rawset(t, k, ev)
        return ev
    end
}})
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
require "PsychopatzCore/ConvoEngine/FoundationRegistry"
{chr(10).join(bootstrap_extra)}

local files = {{
{file_list_lua}
}}

local errors = {{}}
for _, f in ipairs(files) do
    local ok, err = pcall(dofile, f)
    if not ok then
        errors[#errors + 1] = "LOAD_ERROR " .. f .. ": " .. tostring(err)
    end
end

local audit = PC_Registry.AuditAll()
local regCount = 0
local entryCount = 0
for name, rep in pairs(audit) do
    regCount = regCount + 1
    entryCount = entryCount + (tonumber(rep.count) or 0)
    for _, rej in ipairs(rep.rejected or {{}}) do
        errors[#errors + 1] = string.format(
            "REGISTRY_REJECTED [%s] id=%s owner=%s reason=%s",
            name, tostring(rej.id), tostring(rej.owner), tostring(rej.reason)
        )
    end
    for targetId, cnt in pairs(rep.pendingExtensions or {{}}) do
        errors[#errors + 1] = string.format(
            "UNRESOLVED_EXTENSION [%s] target=%s queued=%d",
            name, tostring(targetId), tonumber(cnt) or 0
        )
    end
end

local dDiag = Dialogue._diagnostics or {{}}
for _, err in ipairs(dDiag.errors or {{}}) do
    errors[#errors + 1] = "DIALOGUE_ERROR: " .. tostring(err)
end

local sDiag = Stories._diagnostics or {{}}
for _, err in ipairs(sDiag.errors or {{}}) do
    errors[#errors + 1] = "STORY_ERROR: " .. tostring(err)
end

print(string.format("SUMMARY registries=%d entries=%d loaded_files=%d errors=%d",
    regCount, entryCount, #files, #errors))
for _, e in ipairs(errors) do
    print("ERROR: " .. e)
end
if #errors > 0 then os.exit(1) end
"""

    proc = subprocess.run([lua_bin, "-e", driver], capture_output=True, text=True)
    info: list[str] = []
    errors: list[str] = []
    for line in (proc.stdout + "\n" + proc.stderr).splitlines():
        line = line.strip()
        if line.startswith("SUMMARY "):
            info.append(line)
        elif line.startswith("ERROR: "):
            errors.append(line[7:])
        elif proc.returncode != 0 and line and not line.startswith("[PsychopatzCore]"):
            errors.append(line)
    return proc.returncode == 0 and not errors, info, errors


def validate_expansion(
    target: Path,
    with_marketsense: bool = False,
    with_dt: bool = False,
    with_hoomans: bool = False,
) -> tuple[bool, list[str], list[str]]:
    if not target.exists():
        return False, [], [f"Target path does not exist: {target}"]
    luac_bin = shutil.which("luac5.1") or shutil.which("luac")
    lua_bin = shutil.which("lua5.1") or shutil.which("lua")
    if not lua_bin:
        return False, [], ["lua5.1 not found on PATH"]

    lua_files = sorted(target.rglob("*.lua"))
    issues: list[str] = []
    for f in lua_files:
        issues.extend(static_check_lua(f, target, luac_bin))

    rt_ok, info, rt_errors = runtime_check_lua(
        target,
        lua_bin,
        with_marketsense=with_marketsense,
        with_dt=with_dt,
        with_hoomans=with_hoomans,
    )
    issues.extend(rt_errors)
    info.insert(0, f"STATIC checked_files={len(lua_files)} static_issues={len(issues) - len(rt_errors)}")
    return (len(issues) == 0 and rt_ok), info, issues


def run_self_test() -> int:
    with tempfile.TemporaryDirectory(prefix="pc_exp_selftest_") as td:
        good = Path(td) / "GoodExpansion"
        good.mkdir()
        (good / "GoodInit.lua").write_text(
            'local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"\n'
            'local Foundation = require "PsychopatzCore/ConvoEngine/FoundationRegistry"\n'
            'Dialogue.Define({\n'
            '    owner = "GoodExpansion",\n'
            '    pools = {\n'
            '        ["good.greet"] = { { id = "good_hi", tier = "fallback", lines = { "Howdy!" } } },\n'
            '    },\n'
            '})\n'
            'Foundation.DefinePatterns({\n'
            '    owner = "GoodExpansion",\n'
            '    domain = "greeting",\n'
            '    idPrefix = "good.",\n'
            '    emit = { intent = "GREET", speechAct = "GREET" },\n'
            '    phrases = { { "howdy", "howdy partner" } },\n'
            '})\n',
            encoding="utf-8",
        )
        ok_good, info_good, errs_good = validate_expansion(good)
        if not ok_good:
            print("SELF-TEST FAIL (expected GoodExpansion PASS):", errs_good)
            return 1

        bad = Path(td) / "BadExpansion"
        bad.mkdir()
        (bad / "BadInit.lua").write_text(
            'local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"\n'
            'local t = { 3, 1, 2 }\n'
            'table.sort(t)\n'
            'local reg = PC_Registry.New("BadTest", { validate = function() return false, "bad_schema" end })\n'
            'reg:Register("x", {}, { owner = "BadExpansion" })\n'
            'reg:Extend("nonexistent_base", { a = 1 }, { owner = "BadExpansion" })\n',
            encoding="utf-8",
        )
        ok_bad, _, errs_bad = validate_expansion(bad)
        if ok_bad:
            print("SELF-TEST FAIL (expected BadExpansion FAIL)")
            return 1
        has_sort = any("table.sort" in e for e in errs_bad)
        has_rej = any("REGISTRY_REJECTED" in e for e in errs_bad)
        has_ext = any("UNRESOLVED_EXTENSION" in e for e in errs_bad)
        if not (has_sort and has_rej and has_ext):
            print("SELF-TEST FAIL (missing expected diagnostics):", errs_bad)
            return 1

    print("PASS validate_expansion.py --self-test (good=PASS, bad=caught table.sort + rejected + unresolved Extend)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate a PsychopatzCore ecosystem expansion mod.")
    parser.add_argument("target", nargs="?", help="Path to expansion mod directory")
    parser.add_argument("--with-marketsense", action="store_true")
    parser.add_argument("--with-dt", action="store_true")
    parser.add_argument("--with-hoomans", action="store_true")
    parser.add_argument("--with-all", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()
    if not args.target:
        parser.error("Provide a target directory or --self-test")

    ok, info, issues = validate_expansion(
        Path(args.target).resolve(),
        with_marketsense=args.with_marketsense or args.with_all,
        with_dt=args.with_dt or args.with_all,
        with_hoomans=args.with_hoomans or args.with_all,
    )
    for line in info:
        print(line)
    if ok:
        print("VERDICT: PASS")
        return 0
    print(f"VERDICT: FAIL ({len(issues)} issue(s))")
    for issue in issues:
        print(f"  - {issue}")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
