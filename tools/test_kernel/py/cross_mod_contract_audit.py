#!/usr/bin/env python3
"""Read-only cross-mod static contract & nonexistent-symbol audit.

Scans PsychopatzCore, DynamicTrading, and ProjectHoomans (plus optional
vanilla Project Zomboid media/lua for require resolution) to report:
  1. Missing or wrong-side require("...") targets
  2. Nonexistent first-party namespace symbols & required-module exports
  3. Dot (.) vs colon (:) call-style mismatches on unambiguous definitions
  4. Known split-system references & non-ASCII UI glyphs (·, —, –)
  5. Subsystem test-coverage gaps & test mock-style drift

Pure standard library, read-only on all mod repos.
"""
from __future__ import annotations

import argparse
import json
import re
from collections import defaultdict
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

DEFAULT_REPOS = {
    "PsychopatzCore": Path("/home/psychopatz/Zomboid/Workshop/psychopatzCore"),
    "DynamicTrading": Path("/home/psychopatz/Zomboid/Workshop/DynamicTrading"),
    "ProjectHoomans": Path("/home/psychopatz/Zomboid/Workshop/ProjectHoomans"),
}
DEFAULT_VANILLA = Path(
    "/home/psychopatz/.steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid/media/lua"
)
NAMESPACES = ("PsychopatzCore", "DTCommon", "DTAbstract", "DTHoomans", "PNC")
NS_ALT = "|".join(NAMESPACES)

MOD_PATH_RE = re.compile(
    r"Contents/mods/[^/]+/[^/]+/media/lua/(shared|client|server)/(.+)\.lua$"
)
REQUIRE_RE = re.compile(
    r"""(?:\bpcall\s*\(\s*require\s*,\s*|\brequire\s*\(\s*|\brequire\s+)(["'])([^"']+)\1"""
)
# Skip comments naively while preserving string contents on the same line
COMMENT_RE = re.compile(r"""--(?:\[=*\[.*?\]=*\]|[^\n]*)""")
STRING_RE = re.compile(r"""(["'])((?:\\.|(?!\1).)*)\1""")
ALIAS_NS_RE = re.compile(
    rf"""^\s*local\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*((?:{NS_ALT})(?:\.[A-Za-z_][A-Za-z0-9_]*)*)(?:\s+or\s+\{{\s*\}})?\s*$"""
)
ALIAS_REQ_RE = re.compile(
    r"""^\s*local\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?:require\s*\(?\s*(["'])([^"']+)\2\s*\)?)\s*$"""
)
GLOBAL_DEF_RE = re.compile(
    rf"""\b({NS_ALT})((?:\.[A-Za-z_][A-Za-z0-9_]*)+)\s*="""
)
GLOBAL_FN_RE = re.compile(
    rf"""\bfunction\s+({NS_ALT})((?:\.[A-Za-z_][A-Za-z0-9_]*)?)([:\.])([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)"""
)
GLOBAL_DEEP_FN_RE = re.compile(
    rf"""\bfunction\s+({NS_ALT})((?:\.[A-Za-z_][A-Za-z0-9_]*)+)([:\.])([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)"""
)
LOCAL_FN_RE = re.compile(
    r"""\bfunction\s+([A-Za-z_][A-Za-z0-9_]*)([:\.])([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)"""
)
LOCAL_FIELD_DEF_RE = re.compile(
    r"""^\s*([A-Za-z_][A-Za-z0-9_]*)\.([A-Za-z_][A-Za-z0-9_]*)\s*="""
)
GLOBAL_REF_RE = re.compile(
    rf"""\b({NS_ALT})\.([A-Za-z_][A-Za-z0-9_]*)(?:([:\.])([A-Za-z_][A-Za-z0-9_]*))?"""
)
LOCAL_CALL_RE = re.compile(
    r"""\b([A-Za-z_][A-Za-z0-9_]*)([:\.])([A-Za-z_][A-Za-z0-9_]*)\s*\("""
)
RETURN_MOD_RE = re.compile(r"""^\s*return\s+([A-Za-z_][A-Za-z0-9_]*)\s*$""")
RETURN_TABLE_KEY_RE = re.compile(r"""^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=""")

KNOWN_SPLIT_TRAPS = [
    ("PsychopatzCore.ActorRegistry", "Use PsychopatzCore.Actors.DefaultRegistry"),
    ("PsychopatzCore.WorldFactionRegistry", "Use SurvivorWorld.GetRuntimeRegistry()"),
    ("PlayerIdentity.GetKey", "Use PlayerIdentity.GetCharacterUUID(player)"),
]
BAD_UI_GLYPHS = ("\u00b7", "\u2014", "\u2013")  # ·, —, –
GLYPH_ALLOWLIST = {
    ("PsychopatzConversationSquadStage.lua", "^(.-)%s*\u00b7%s*(.+)$"),
}
LOCAL_TABLE_DECL_RE = re.compile(r"""^\s*local\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\{""")
TABLE_KEY_ENTRY_RE = re.compile(r"""([A-Za-z_][A-Za-z0-9_]*)\s*=""")
ALIAS_CHAIN_RE = re.compile(
    r"""^\s*local\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*([A-Za-z_][A-Za-z0-9_]*)((?:\.[A-Za-z_][A-Za-z0-9_]*)+)(?:\s+or\s+\{\s*\})?\s*$"""
)
NS_SET = set(NAMESPACES)
IGNORE_DYNAMIC_KEYS = {
    "new", "derive", "instance", "INSTANCE", "super", "__index",
    "__tostring", "__eq", "__call", "__metatable",
}
IGNORE_NON_UI_DIRS = {"Docs", "docs", "tests", "tools"}


@dataclass
class FuncSig:
    styles: Set[str] = field(default_factory=set)  # ".", ":"
    arities: Set[int] = field(default_factory=set)
    has_vararg: bool = False
    locs: List[str] = field(default_factory=list)


def strip_line_comment(line: str) -> str:
    # Fast quote-aware comment stripper for single lines
    in_q = None
    i = 0
    n = len(line)
    while i < n:
        ch = line[i]
        if in_q:
            if ch == "\\":
                i += 2
                continue
            if ch == in_q:
                in_q = None
        else:
            if ch in ('"', "'"):
                in_q = ch
            elif ch == "-" and i + 1 < n and line[i + 1] == "-":
                return line[:i]
        i += 1
    return line


def strip_string_literals(line: str) -> str:
    # Replace quoted string literal contents with spaces so namespace/symbol regexes
    # never mistake human-readable labels or safeBoundary names for live references.
    return STRING_RE.sub(lambda m: m.group(1) + (" " * len(m.group(2))) + m.group(1), line)


def param_info(raw: str) -> Tuple[int, bool]:
    raw = raw.strip()
    if not raw:
        return 0, False
    parts = [p.strip() for p in raw.split(",") if p.strip()]
    has_vararg = any(p == "..." for p in parts)
    count = sum(1 for p in parts if p != "...")
    return count, has_vararg


def file_side(path_str: str) -> Optional[str]:
    m = MOD_PATH_RE.search(path_str.replace("\\", "/"))
    return m.group(1) if m else None


def rel_label(repo: str, root: Path, p: Path) -> str:
    return f"{repo}/{p.relative_to(root)}"


def collect_vanilla_modules(vanilla_root: Path) -> Dict[str, Set[str]]:
    mods: Dict[str, Set[str]] = defaultdict(set)
    if not vanilla_root.exists():
        return mods
    for side in ("shared", "client", "server"):
        sdir = vanilla_root / side
        if not sdir.exists():
            continue
        for p in sdir.rglob("*.lua"):
            rel = p.relative_to(sdir).as_posix()[:-4]
            mods[rel].add(side)
    return mods


def audit(repos: Dict[str, Path], vanilla_root: Path) -> dict:
    # 1. Index all Lua module paths across the 3 mods + vanilla
    mod_modules: Dict[str, Set[str]] = defaultdict(set)
    mod_module_files: Dict[str, List[Tuple[str, Path]]] = defaultdict(list)
    mod_module_lower: Dict[str, str] = {}
    all_mod_files: List[Tuple[str, Path, Path]] = []

    for repo_name, root in repos.items():
        cdir = root / "Contents"
        if not cdir.exists():
            continue
        for p in cdir.rglob("*.lua"):
            ps = p.as_posix()
            m = MOD_PATH_RE.search(ps)
            if m:
                side, vpath = m.group(1), m.group(2)
                mod_modules[vpath].add(side)
                mod_module_files[vpath].append((repo_name, p))
                mod_module_lower[vpath.lower()] = vpath
            all_mod_files.append((repo_name, root, p))

    vanilla_modules = collect_vanilla_modules(vanilla_root)
    vanilla_lower = {k.lower(): k for k in vanilla_modules}

    # 2. First pass: collect global symbols, module exports, and function signatures
    ns_top: Set[str] = set()
    ns_fields: Dict[str, Set[str]] = defaultdict(set)  # "A.B" -> {child_field}
    ns_funcs: Dict[str, FuncSig] = defaultdict(FuncSig)  # "A.B.fn" -> FuncSig
    mod_exports: Dict[str, Set[str]] = defaultdict(set)  # "vpath" -> {export}
    mod_funcs: Dict[str, Dict[str, FuncSig]] = defaultdict(lambda: defaultdict(FuncSig))
    mod_requires: Dict[str, Set[str]] = defaultdict(set)
    file_mod_map: Dict[Path, str] = {}
    file_returned_ns: Dict[str, str] = {}
    # Deferred require-alias definitions: (ns_req_target, style, fn_name, n_args, has_v, loc)
    pending_req_defs: List[Tuple[str, str, str, int, bool, str]] = []
    pending_req_fields: List[Tuple[str, str]] = []
    # Installer pattern: module vpath -> {field_name} attached to first arg of *.Install(target, ...)
    installer_fields: Dict[str, Set[str]] = defaultdict(set)
    # Calls to *.Install(var, ...) where var maps to a known global namespace
    pending_installs: List[Tuple[str, str]] = []  # (target_ns, req_vpath)
    INSTALL_FN_RE = re.compile(r"""\bfunction\s+[A-Za-z_]\w*\.Install\s*\(\s*([A-Za-z_]\w*)""")
    INSTALL_CALL_RE = re.compile(r"""\b([A-Za-z_]\w*)\.Install\s*\(\s*([A-Za-z_]\w*)""")

    for vpath, entries in mod_module_files.items():
        for _, p in entries:
            file_mod_map[p] = vpath

    for repo_name, root, p in all_mod_files:
        loc_base = rel_label(repo_name, root, p)
        vpath = file_mod_map.get(p)
        try:
            lines = p.read_text(encoding="utf-8", errors="ignore").splitlines()
        except OSError:
            continue

        # Local aliases: local X = PsychopatzCore.Foo.Bar
        local_ns: Dict[str, str] = {}
        local_req: Dict[str, str] = {}
        local_table_keys: Dict[str, Set[str]] = defaultdict(set)
        active_local_table: Optional[str] = None
        active_table_depth = 0
        returned_var: Optional[str] = None
        in_return_tbl = False
        install_target_var: Optional[str] = None

        for i, raw in enumerate(lines, 1):
            line = strip_line_comment(raw)
            if not line.strip():
                continue

            ifm = INSTALL_FN_RE.search(line)
            if ifm:
                install_target_var = ifm.group(1)
            icm = INSTALL_CALL_RE.search(line)
            if icm and icm.group(1) in local_req and icm.group(2) in local_ns:
                pending_installs.append((local_ns[icm.group(2)], local_req[icm.group(1)]))

            if active_local_table is not None:
                code_only = strip_string_literals(line)
                if active_table_depth == 1:
                    km = RETURN_TABLE_KEY_RE.match(code_only)
                    if km:
                        local_table_keys[active_local_table].add(km.group(1))
                active_table_depth += code_only.count("{") - code_only.count("}")
                if active_table_depth <= 0:
                    active_local_table = None
                    active_table_depth = 0
            else:
                ltm = LOCAL_TABLE_DECL_RE.match(line)
                if ltm:
                    tname = ltm.group(1)
                    rest = strip_string_literals(line[ltm.end() - 1:])
                    depth = rest.count("{") - rest.count("}")
                    if depth == 0:
                        for km in TABLE_KEY_ENTRY_RE.finditer(rest):
                            local_table_keys[tname].add(km.group(1))
                    else:
                        active_local_table = tname
                        active_table_depth = depth
                        after_brace = rest[1:]
                        for km in TABLE_KEY_ENTRY_RE.finditer(after_brace):
                            local_table_keys[tname].add(km.group(1))

            if in_return_tbl:
                if "}" in line:
                    in_return_tbl = False
                km = RETURN_TABLE_KEY_RE.match(line)
                if km and vpath:
                    mod_exports[vpath].add(km.group(1))

            if re.match(r"^\s*return\s*\{", line):
                in_return_tbl = "}" not in line
                if not in_return_tbl and vpath:
                    for km in re.finditer(r"([A-Za-z_][A-Za-z0-9_]*)\s*=", line):
                        mod_exports[vpath].add(km.group(1))

            am = ALIAS_NS_RE.match(line)
            if am:
                local_ns[am.group(1)] = am.group(2)
            else:
                acm = ALIAS_CHAIN_RE.match(line)
                if acm and acm.group(2) in local_ns:
                    base_ns = local_ns[acm.group(2)]
                    chain_segs = acm.group(3).lstrip(".").split(".")
                    parent = base_ns
                    for seg in chain_segs:
                        if parent in NS_SET:
                            ns_top.add(f"{parent}.{seg}")
                        ns_fields[parent].add(seg)
                        parent = f"{parent}.{seg}"
                    local_ns[acm.group(1)] = parent

            rm = ALIAS_REQ_RE.match(line)
            if rm:
                local_req[rm.group(1)] = rm.group(3)
                if vpath:
                    mod_requires[vpath].add(rm.group(3))
            elif vpath:
                for qm in REQUIRE_RE.finditer(line):
                    mod_requires[vpath].add(qm.group(2))

            retm = RETURN_MOD_RE.match(line)
            if retm:
                returned_var = retm.group(1)

            for dm in GLOBAL_DEF_RE.finditer(line):
                ns = dm.group(1)
                chain = dm.group(2).lstrip(".").split(".")
                parent = ns
                for seg in chain:
                    if parent == ns:
                        ns_top.add(f"{ns}.{seg}")
                    ns_fields[parent].add(seg)
                    parent = f"{parent}.{seg}"

            for fm in GLOBAL_DEEP_FN_RE.finditer(line):
                ns, mid, style, fn_name, params = (
                    fm.group(1), fm.group(2), fm.group(3), fm.group(4), fm.group(5)
                )
                chain = mid.lstrip(".").split(".")
                parent = ns
                for seg in chain:
                    if parent == ns:
                        ns_top.add(f"{ns}.{seg}")
                    ns_fields[parent].add(seg)
                    parent = f"{parent}.{seg}"
                ns_fields[parent].add(fn_name)
                fq = f"{parent}.{fn_name}"
                n_args, has_v = param_info(params)
                sig = ns_funcs[fq]
                sig.styles.add(style)
                sig.arities.add(n_args)
                sig.has_vararg = sig.has_vararg or has_v
                if len(sig.locs) < 3:
                    sig.locs.append(f"{loc_base}:{i}")

            lfm = LOCAL_FN_RE.search(line)
            if lfm:
                var, style, fn_name, params = (
                    lfm.group(1), lfm.group(2), lfm.group(3), lfm.group(4)
                )
                n_args, has_v = param_info(params)
                if var in local_ns:
                    parent = local_ns[var]
                    if parent in NS_SET:
                        ns_top.add(f"{parent}.{fn_name}")
                    ns_fields[parent].add(fn_name)
                    fq = f"{parent}.{fn_name}"
                    sig = ns_funcs[fq]
                    sig.styles.add(style)
                    sig.arities.add(n_args)
                    sig.has_vararg = sig.has_vararg or has_v
                    if len(sig.locs) < 3:
                        sig.locs.append(f"{loc_base}:{i}")
                elif var in local_req:
                    pending_req_defs.append((local_req[var], style, fn_name, n_args, has_v, f"{loc_base}:{i}"))
                if install_target_var and var == install_target_var and vpath:
                    installer_fields[vpath].add(fn_name)
                if vpath:
                    msig = mod_funcs[vpath][fn_name]
                    msig.styles.add(style)
                    msig.arities.add(n_args)
                    msig.has_vararg = msig.has_vararg or has_v
                    if len(msig.locs) < 3:
                        msig.locs.append(f"{loc_base}:{i}")
                    mod_exports[vpath].add(fn_name)

            ldm = LOCAL_FIELD_DEF_RE.match(line)
            if ldm:
                var, fld = ldm.group(1), ldm.group(2)
                if var in local_ns:
                    parent = local_ns[var]
                    if parent in NS_SET:
                        ns_top.add(f"{parent}.{fld}")
                    ns_fields[parent].add(fld)
                elif var in local_req:
                    pending_req_fields.append((local_req[var], fld))
                if install_target_var and var == install_target_var and vpath:
                    installer_fields[vpath].add(fld)
                if vpath and (returned_var is None or var == returned_var or var in local_ns):
                    mod_exports[vpath].add(fld)

        # Mirror local table-constructor keys onto returned module & aliased namespace
        if vpath and returned_var and returned_var in local_table_keys:
            mod_exports[vpath].update(local_table_keys[returned_var])
        if vpath and returned_var and returned_var in local_ns:
            file_returned_ns[vpath] = local_ns[returned_var]
            mod_exports[vpath].update(ns_fields.get(local_ns[returned_var], set()))
        if returned_var and returned_var in local_ns and returned_var in local_table_keys:
            ns_fields[local_ns[returned_var]].update(local_table_keys[returned_var])
        for vname, ns_target in local_ns.items():
            if vname in local_table_keys:
                ns_fields[ns_target].update(local_table_keys[vname])
                if vpath:
                    mod_exports[vpath].update(local_table_keys[vname])
        if vpath and returned_var and returned_var in local_req:
            target = local_req[returned_var]
            mod_exports[vpath].update(mod_exports.get(target, set()))

    # Resolve deferred require-alias defs & installer fields now that file_returned_ns is populated
    for req_target, style, fn_name, n_args, has_v, loc_str in pending_req_defs:
        ns_target = file_returned_ns.get(req_target)
        if ns_target:
            if ns_target in NS_SET:
                ns_top.add(f"{ns_target}.{fn_name}")
            ns_fields[ns_target].add(fn_name)
            fq = f"{ns_target}.{fn_name}"
            sig = ns_funcs[fq]
            sig.styles.add(style)
            sig.arities.add(n_args)
            sig.has_vararg = sig.has_vararg or has_v
            if len(sig.locs) < 3:
                sig.locs.append(loc_str)
    for req_target, fld in pending_req_fields:
        ns_target = file_returned_ns.get(req_target)
        if ns_target:
            if ns_target in NS_SET:
                ns_top.add(f"{ns_target}.{fld}")
            ns_fields[ns_target].add(fld)
    for target_ns, req_vpath in pending_installs:
        ns_fields[target_ns].update(installer_fields.get(req_vpath, set()))

    # Propagate exports across composition roots AND mirror exports of modules
    # that return a namespace table back into ns_fields (e.g. `local OrderSystem = require "..._Base"`).
    for _ in range(2):
        for vpath, ns_target in file_returned_ns.items():
            ns_fields[ns_target].update(mod_exports.get(vpath, set()))
            mod_exports[vpath].update(ns_fields.get(ns_target, set()))
            for req in mod_requires.get(vpath, ()):
                if file_returned_ns.get(req) == ns_target:
                    mod_exports[vpath].update(mod_exports.get(req, set()))
                    ns_fields[ns_target].update(mod_exports.get(req, set()))
                elif vpath.rsplit("/", 1)[0] in req:
                    mod_exports[vpath].update(mod_exports.get(req, set()))
                    ns_fields[ns_target].update(mod_exports.get(req, set()))

    # 3. Second pass: scan for issues
    missing_requires: List[dict] = []
    wrong_side_requires: List[dict] = []
    case_mismatch_requires: List[dict] = []
    missing_ns_symbols: Dict[str, List[str]] = defaultdict(list)
    missing_mod_exports: Dict[str, List[str]] = defaultdict(list)
    unguarded_ns_calls: Dict[str, List[str]] = defaultdict(list)
    unguarded_mod_calls: Dict[str, List[str]] = defaultdict(list)
    style_mismatches: List[dict] = []
    split_traps: List[dict] = []
    bad_glyphs: List[dict] = []

    def is_guarded(cur_line: str, prev_line: str, symbol_leaf: str) -> bool:
        ctx = prev_line + " " + cur_line
        return bool(
            re.search(rf"\b(?:if|elseif|and)\b[^(\n]*\b{re.escape(symbol_leaf)}\b", ctx)
            or re.search(rf"type\s*\([^)]*\b{re.escape(symbol_leaf)}\b[^)]*\)", ctx)
            or re.search(rf"\b{re.escape(symbol_leaf)}\s*(?:~=|==)\s*nil\b", ctx)
            or re.search(rf"\b{re.escape(symbol_leaf)}\s+and\b", ctx)
        )

    for repo_name, root, p in all_mod_files:
        loc_base = rel_label(repo_name, root, p)
        src_side = file_side(p.as_posix())
        try:
            lines = p.read_text(encoding="utf-8", errors="ignore").splitlines()
        except OSError:
            continue

        local_ns: Dict[str, str] = {}
        local_req: Dict[str, str] = {}
        prev_code_line = ""

        for i, raw in enumerate(lines, 1):
            line = strip_line_comment(raw)
            if not line.strip():
                continue
            loc = f"{loc_base}:{i}"

            code_line = strip_string_literals(line)

            # Split traps
            for pattern, hint in KNOWN_SPLIT_TRAPS:
                if pattern in code_line:
                    split_traps.append({"pattern": pattern, "hint": hint, "loc": loc})

            # Non-ASCII UI glyphs in string literals (skip allowlisted regex fallbacks)
            if any(g in line for g in BAD_UI_GLYPHS):
                for sm in STRING_RE.finditer(line):
                    sval = sm.group(2)
                    if (p.name, sval) in GLYPH_ALLOWLIST:
                        continue
                    found = [g for g in BAD_UI_GLYPHS if g in sval]
                    if found:
                        bad_glyphs.append({
                            "glyphs": found,
                            "text": sval[:80],
                            "loc": loc,
                        })

            # Track local aliases (including chained local aliases)
            am = ALIAS_NS_RE.match(line)
            if am:
                local_ns[am.group(1)] = am.group(2)
            else:
                acm = ALIAS_CHAIN_RE.match(line)
                if acm and acm.group(2) in local_ns:
                    local_ns[acm.group(1)] = local_ns[acm.group(2)] + acm.group(3)
            rm = ALIAS_REQ_RE.match(line)
            if rm:
                local_req[rm.group(1)] = rm.group(3)

            # Check require paths
            for qm in REQUIRE_RE.finditer(line):
                target = qm.group(2)
                if ".." in target or "%" in target:
                    continue
                if target in mod_modules:
                    tsides = mod_modules[target]
                    if src_side == "client" and tsides == {"server"}:
                        wrong_side_requires.append({
                            "target": target, "src_side": src_side, "loc": loc
                        })
                    elif src_side == "server" and tsides == {"client"}:
                        wrong_side_requires.append({
                            "target": target, "src_side": src_side, "loc": loc
                        })
                elif target in vanilla_modules:
                    pass
                elif target.lower() in mod_module_lower:
                    case_mismatch_requires.append({
                        "target": target, "actual": mod_module_lower[target.lower()], "loc": loc
                    })
                elif target.lower() in vanilla_lower:
                    case_mismatch_requires.append({
                        "target": target, "actual": vanilla_lower[target.lower()], "loc": loc
                    })
                else:
                    missing_requires.append({"target": target, "loc": loc})

            # Check direct first-party namespace references (ignore quoted strings)
            for gm in GLOBAL_REF_RE.finditer(code_line):
                ns, a, sep, b = gm.group(1), gm.group(2), gm.group(3), gm.group(4)
                top = f"{ns}.{a}"
                # Skip definitions on LHS of assignment
                after = code_line[gm.end():].lstrip()
                if after.startswith("=") and not after.startswith("=="):
                    continue
                if top not in ns_top and a not in IGNORE_DYNAMIC_KEYS:
                    missing_ns_symbols[top].append(loc)
                    if after.startswith("(") and not is_guarded(code_line, prev_code_line, a):
                        unguarded_ns_calls[top].append(loc)
                elif b and b not in IGNORE_DYNAMIC_KEYS:
                    known_children = ns_fields.get(top, set())
                    if known_children and b not in known_children:
                        missing_ns_symbols[f"{top}.{b}"].append(loc)
                        if after.startswith("(") and not is_guarded(code_line, prev_code_line, b):
                            unguarded_ns_calls[f"{top}.{b}"].append(loc)
                    # Check dot/colon mismatch on direct call
                    fq = f"{top}.{b}"
                    if sep in (".", ":") and fq in ns_funcs and after.startswith("("):
                        sig = ns_funcs[fq]
                        if len(sig.styles) == 1 and sep not in sig.styles:
                            expected = next(iter(sig.styles))
                            style_mismatches.append({
                                "symbol": fq,
                                "used": sep,
                                "expected": expected,
                                "loc": loc,
                                "defined_at": sig.locs[0] if sig.locs else "",
                            })

            # Check calls on local aliases bound to require(...) or global namespaces
            for cm in LOCAL_CALL_RE.finditer(code_line):
                var, sep, fn_name = cm.group(1), cm.group(2), cm.group(3)
                if fn_name in IGNORE_DYNAMIC_KEYS:
                    continue
                if var in local_ns:
                    parent = local_ns[var]
                    known_children = ns_fields.get(parent, set())
                    if known_children and fn_name not in known_children:
                        missing_ns_symbols[f"{parent}.{fn_name}"].append(loc)
                        if not is_guarded(code_line, prev_code_line, fn_name):
                            unguarded_ns_calls[f"{parent}.{fn_name}"].append(loc)
                    fq = f"{parent}.{fn_name}"
                    if fq in ns_funcs:
                        sig = ns_funcs[fq]
                        if len(sig.styles) == 1 and sep not in sig.styles:
                            expected = next(iter(sig.styles))
                            style_mismatches.append({
                                "symbol": fq,
                                "used": sep,
                                "expected": expected,
                                "loc": loc,
                                "defined_at": sig.locs[0] if sig.locs else "",
                            })
                elif var in local_req:
                    target = local_req[var]
                    if target in mod_modules:
                        exports = mod_exports.get(target, set())
                        if exports and fn_name not in exports:
                            missing_mod_exports[f"{target}::{fn_name}"].append(loc)
                            if not is_guarded(code_line, prev_code_line, fn_name):
                                unguarded_mod_calls[f"{target}::{fn_name}"].append(loc)
                        msig = mod_funcs.get(target, {}).get(fn_name)
                        if msig and len(msig.styles) == 1 and sep not in msig.styles:
                            expected = next(iter(msig.styles))
                            style_mismatches.append({
                                "symbol": f"{target}::{fn_name}",
                                "used": sep,
                                "expected": expected,
                                "loc": loc,
                                "defined_at": msig.locs[0] if msig.locs else "",
                            })
            prev_code_line = code_line

    # 4. Test inventory & mock drift
    test_gaps: Dict[str, List[dict]] = {}
    mock_drift: List[dict] = []
    for repo_name, root in repos.items():
        # Top-level subsystems under Contents/mods/*/42.23|common/media/lua/*/<Mod>/
        subsystems: Dict[str, int] = defaultdict(int)
        cdir = root / "Contents"
        if cdir.exists():
            for p in cdir.rglob("*.lua"):
                m = MOD_PATH_RE.search(p.as_posix())
                if not m:
                    continue
                parts = m.group(2).split("/")
                key = "/".join(parts[:2]) if len(parts) >= 2 else parts[0]
                subsystems[key] += 1
        tdir = root / "tests" / "domains"
        test_blobs = []
        if tdir.exists():
            for tp in tdir.rglob("*.lua"):
                txt = tp.read_text(encoding="utf-8", errors="ignore")
                test_blobs.append((tp, txt))
                # Check mock drift on first-party functions in tests
                for i, raw in enumerate(txt.splitlines(), 1):
                    line = strip_line_comment(raw)
                    fm = GLOBAL_DEEP_FN_RE.search(line)
                    if fm:
                        ns, mid, style, fn_name, params = (
                            fm.group(1), fm.group(2), fm.group(3), fm.group(4), fm.group(5)
                        )
                        fq = f"{ns}{mid}.{fn_name}"
                        if fq in ns_funcs:
                            sig = ns_funcs[fq]
                            n_args, has_v = param_info(params)
                            if (len(sig.styles) == 1 and style not in sig.styles) or (
                                not sig.has_vararg and not has_v and sig.arities and n_args not in sig.arities
                            ):
                                mock_drift.append({
                                    "symbol": fq,
                                    "test_style": style,
                                    "test_arity": n_args,
                                    "real_styles": sorted(sig.styles),
                                    "real_arities": sorted(sig.arities),
                                    "loc": f"{rel_label(repo_name, root, tp)}:{i}",
                                    "defined_at": sig.locs[0] if sig.locs else "",
                                })
        all_test_text = "\n".join(b for _, b in test_blobs)
        unreferenced = []
        for sub, count in sorted(subsystems.items(), key=lambda x: -x[1]):
            token = sub.split("/")[-1]
            if len(token) >= 4 and token not in all_test_text:
                unreferenced.append({"subsystem": sub, "lua_files": count})
        test_gaps[repo_name] = unreferenced[:25]

    return {
        "counts": {
            "missing_requires": len(missing_requires),
            "wrong_side_requires": len(wrong_side_requires),
            "case_mismatch_requires": len(case_mismatch_requires),
            "missing_ns_symbols": len(missing_ns_symbols),
            "missing_mod_exports": len(missing_mod_exports),
            "unguarded_ns_calls": len(unguarded_ns_calls),
            "unguarded_mod_calls": len(unguarded_mod_calls),
            "style_mismatches": len(style_mismatches),
            "split_traps": len(split_traps),
            "bad_glyphs": len(bad_glyphs),
            "mock_drift": len(mock_drift),
        },
        "missing_requires": missing_requires,
        "wrong_side_requires": wrong_side_requires,
        "case_mismatch_requires": case_mismatch_requires,
        "missing_ns_symbols": [
            {"symbol": k, "count": len(v), "examples": v[:3]}
            for k, v in sorted(missing_ns_symbols.items(), key=lambda x: -len(x[1]))
        ],
        "missing_mod_exports": [
            {"symbol": k, "count": len(v), "examples": v[:3]}
            for k, v in sorted(missing_mod_exports.items(), key=lambda x: -len(x[1]))
        ],
        "unguarded_ns_calls": [
            {"symbol": k, "count": len(v), "examples": v[:3]}
            for k, v in sorted(unguarded_ns_calls.items(), key=lambda x: -len(x[1]))
        ],
        "unguarded_mod_calls": [
            {"symbol": k, "count": len(v), "examples": v[:3]}
            for k, v in sorted(unguarded_mod_calls.items(), key=lambda x: -len(x[1]))
        ],
        "style_mismatches": style_mismatches,
        "split_traps": split_traps,
        "bad_glyphs": bad_glyphs,
        "test_gaps": test_gaps,
        "mock_drift": mock_drift,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--json-out", type=Path, default=None)
    ap.add_argument("--top", type=int, default=25)
    ap.add_argument("--strict", action="store_true", help="Exit 1 if any zero-tolerance ratchet fails")
    ap.add_argument("--max-bad-glyphs", type=int, default=0, help="Allowed bad_glyphs ceiling under --strict")
    args = ap.parse_args()

    report = audit(DEFAULT_REPOS, DEFAULT_VANILLA)
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(report, indent=2), encoding="utf-8")

    print("=== SUMMARY ===")
    for k, v in report["counts"].items():
        print(f"  {k}: {v}")

    for sec in ("wrong_side_requires", "case_mismatch_requires", "split_traps"):
        items = report[sec]
        if items:
            print(f"\n=== {sec.upper()} ({len(items)}) ===")
            for it in items[: args.top]:
                print(" ", it)

    print(f"\n=== MISSING REQUIRES (top {args.top} of {len(report['missing_requires'])}) ===")
    for it in report["missing_requires"][: args.top]:
        print(f"  {it['target']} @ {it['loc']}")

    print(f"\n=== UNGUARDED MISSING NS CALLS (top {args.top} of {len(report['unguarded_ns_calls'])}) ===")
    for it in report["unguarded_ns_calls"][: args.top]:
        print(f"  {it['symbol']} ({it['count']}x) e.g. {it['examples'][0]}")

    print(f"\n=== UNGUARDED MISSING MOD CALLS (top {args.top} of {len(report['unguarded_mod_calls'])}) ===")
    for it in report["unguarded_mod_calls"][: args.top]:
        print(f"  {it['symbol']} ({it['count']}x) e.g. {it['examples'][0]}")

    print(f"\n=== MISSING NS SYMBOLS (top {args.top} of {len(report['missing_ns_symbols'])}) ===")
    for it in report["missing_ns_symbols"][: args.top]:
        print(f"  {it['symbol']} ({it['count']}x) e.g. {it['examples'][0]}")

    print(f"\n=== MISSING MODULE EXPORTS (top {args.top} of {len(report['missing_mod_exports'])}) ===")
    for it in report["missing_mod_exports"][: args.top]:
        print(f"  {it['symbol']} ({it['count']}x) e.g. {it['examples'][0]}")

    print(f"\n=== DOT/COLON MISMATCHES (top {args.top} of {len(report['style_mismatches'])}) ===")
    for it in report["style_mismatches"][: args.top]:
        print(f"  {it['symbol']}: used '{it['used']}' expected '{it['expected']}' @ {it['loc']} (def {it['defined_at']})")

    print(f"\n=== BAD UI GLYPHS (top {args.top} of {len(report['bad_glyphs'])}) ===")
    for it in report["bad_glyphs"][: args.top]:
        print(f"  {it['glyphs']} '{it['text']}' @ {it['loc']}")

    print(f"\n=== MOCK DRIFT (top {args.top} of {len(report['mock_drift'])}) ===")
    for it in report["mock_drift"][: args.top]:
        print(f"  {it['symbol']}: test={it['test_style']}({it['test_arity']}) real={it['real_styles']}({it['real_arities']}) @ {it['loc']}")

    print("\n=== UNTESTED SUBSYSTEMS (top 10 per repo) ===")
    for repo_name, items in report["test_gaps"].items():
        print(f"  [{repo_name}] {len(items)} shown:")
        for it in items[:10]:
            print(f"    {it['subsystem']} ({it['lua_files']} lua)")

    if args.strict:
        c = report["counts"]
        limits = {
            "missing_requires": 0,
            "wrong_side_requires": 0,
            "case_mismatch_requires": 0,
            "style_mismatches": 0,
            "split_traps": 0,
            "mock_drift": 0,
            "bad_glyphs": args.max_bad_glyphs,
        }
        failures = [f"{k}={c[k]}>{limit}" for k, limit in limits.items() if c[k] > limit]
        if failures:
            print("\n=== STRICT RATCHET FAIL ===")
            for f in failures:
                print(f"  {f}")
            return 1
        print("\n=== STRICT RATCHET PASS ===")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
