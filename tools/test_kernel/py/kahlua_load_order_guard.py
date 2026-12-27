#!/usr/bin/env python3
"""PZ Build 42 Kahlua2 Boot-Order Simulator & Load-Order Hazard Detector.

Simulates Project Zomboid Build 42's real Lua file loading order:
  1. Dependency mods first (PsychopatzCore -> current repo)
  2. Layer order: shared -> client / server
  3. Version folder order: common/media/lua/ BEFORE 42.xx/media/lua/
  4. Lexicographical relative path order within each (layer, version)
  5. Exact top-level statement execution order within each file (tracking
     `require` calls, namespace definitions, and top-level captures in sequence).

Flags any top-level capture (`local X = Root.Sub`) where `Root.Sub` has NOT yet
been defined at the moment that line executes in PZ's real boot order, IS defined
somewhere later in the mod, and `X` is later dereferenced without a nil guard
(guaranteed `attempted index: <Method> of non-table: null` runtime crash).
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

ROOT_PREFIXES = ("PNC", "PsychopatzCore", "DTCommon", "DTAbstract", "DTLive", "DynamicTrading")
_ROOT_ALT = "|".join(ROOT_PREFIXES)

DEF_ASSIGN_RE = re.compile(
    rf"^\s*({_ROOT_ALT})\.([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\s*=",
)
DEF_FUNC_RE = re.compile(
    rf"^\s*function\s+({_ROOT_ALT})\.([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)[.:][A-Za-z_]\w*",
)
TOP_CAPTURE_RE = re.compile(
    rf"^local\s+([A-Za-z_]\w*)\s*=\s*({_ROOT_ALT})\.([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\s*(?:--.*)?$"
)
REQUIRE_RE = re.compile(r"""\brequire\s*(?:\(\s*)?["']([^"']+)["']""")

LAYER_RANK = {"shared": 0, "client": 1, "server": 1}


@dataclass(frozen=True)
class TopStmt:
    kind: str  # "require" | "define" | "capture"
    line_no: int
    a: str     # req_path | ns_expr | local_name
    b: str = ""  # "" | "" | ns_expr


@dataclass(frozen=True)
class LuaFileInfo:
    path: Path
    rel_mod_path: str
    layer: str
    is_common: bool
    mod_name: str
    load_key: tuple[int, int, int, str]
    stmts: tuple[TopStmt, ...]
    defines: frozenset[str]
    text: str


def _mod_order(mod_name: str) -> int:
    low = mod_name.lower()
    if low == "psychopatzcore":
        return 0
    if low == "dtcommon":
        return 1
    if low in ("projecthoomans", "dtabstract"):
        return 2
    return 3


def _parse_lua_layout(path: Path) -> tuple[str, bool, str, str] | None:
    parts = path.parts
    try:
        mods_i = parts.index("mods")
        lua_i = parts.index("lua")
    except ValueError:
        return None
    if mods_i + 2 >= lua_i or lua_i + 2 >= len(parts):
        return None
    mod_name = parts[mods_i + 1]
    ver_folder = parts[mods_i + 2]
    layer = parts[lua_i + 1]
    if layer not in LAYER_RANK:
        return None
    rel_no_ext = "/".join(parts[lua_i + 2 :])
    if rel_no_ext.endswith(".lua"):
        rel_no_ext = rel_no_ext[:-4]
    is_common = ver_folder.lower() == "common"
    return mod_name, is_common, layer, rel_no_ext


def _scan_file(path: Path) -> LuaFileInfo | None:
    meta = _parse_lua_layout(path)
    if meta is None:
        return None
    mod_name, is_common, layer, rel_mod_path = meta
    try:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return None

    stmts: list[TopStmt] = []
    defines: set[str] = set()

    depth = 0
    in_block_comment = False
    for line_no, raw_line in enumerate(text.splitlines(), 1):
        stripped = raw_line.strip()
        if in_block_comment:
            if "]]" in stripped:
                in_block_comment = False
            continue
        if stripped.startswith("--[["):
            if "]]" not in stripped[4:]:
                in_block_comment = True
            continue
        if stripped.startswith("--") or not stripped:
            continue

        code_no_str = re.sub(r'"[^"\\]*(?:\\.[^"\\]*)*"|\'[^\'\\]*(?:\\.[^\'\\]*)*\'', "", stripped)
        code_no_str = code_no_str.split("--", 1)[0]

        # Track definitions anywhere (top-level or inside do..end blocks)
        for m in DEF_ASSIGN_RE.finditer(raw_line):
            full_ns = f"{m.group(1)}.{m.group(2)}"
            defines.add(full_ns)
            stmts.append(TopStmt("define", line_no, full_ns))
            segs = full_ns.split(".")
            if len(segs) >= 2:
                parent_ns = f"{segs[0]}.{segs[1]}"
                defines.add(parent_ns)
                stmts.append(TopStmt("define", line_no, parent_ns))

        for m in DEF_FUNC_RE.finditer(raw_line):
            full_ns = f"{m.group(1)}.{m.group(2)}"
            defines.add(full_ns)
            stmts.append(TopStmt("define", line_no, full_ns))

        if depth == 0:
            for m in REQUIRE_RE.finditer(raw_line):
                stmts.append(TopStmt("require", line_no, m.group(1).replace("\\", "/")))
            cap = TOP_CAPTURE_RE.match(raw_line)
            if cap:
                stmts.append(TopStmt("capture", line_no, cap.group(1), f"{cap.group(2)}.{cap.group(3)}"))

        opens = len(re.findall(r"\b(?:function|if|for|while|repeat)\b", code_no_str))
        closes = len(re.findall(r"\b(?:end|until)\b", code_no_str))
        depth = max(0, depth + opens - closes)

    load_key = (_mod_order(mod_name), LAYER_RANK[layer], 0 if is_common else 1, rel_mod_path.lower())
    return LuaFileInfo(
        path=path,
        rel_mod_path=rel_mod_path,
        layer=layer,
        is_common=is_common,
        mod_name=mod_name,
        load_key=load_key,
        stmts=tuple(stmts),
        defines=frozenset(defines),
        text=text,
    )


def _is_dereferenced_unguarded(text: str, local_name: str, def_line: int) -> bool:
    deref_re = re.compile(rf"(?<![.\w]){re.escape(local_name)}[.:][A-Za-z_]\w*")
    guard_re = re.compile(
        rf"\b(?:if\s+{re.escape(local_name)}\b|if\s+not\s+{re.escape(local_name)}\b|{re.escape(local_name)}\s+and\b|type\s*\(\s*{re.escape(local_name)}\s*\))"
    )
    for idx, line in enumerate(text.splitlines(), 1):
        if idx <= def_line:
            continue
        code = line.split("--", 1)[0]
        if deref_re.search(code) and not guard_re.search(code):
            return True
    return False


def audit_kahlua_load_order(
    repo_root: Path,
    core_repo: Path | None = None,
    target_files: list[Path] | None = None,
) -> list[str]:
    """Simulate PZ Build 42 boot order and report unguarded premature top-level captures."""
    search_roots: list[Path] = []
    if core_repo and core_repo.resolve() != repo_root.resolve() and (core_repo / "Contents/mods").is_dir():
        search_roots.append(core_repo / "Contents/mods")
    if (repo_root / "Contents/mods").is_dir():
        search_roots.append(repo_root / "Contents/mods")

    all_infos: list[LuaFileInfo] = []
    for root in search_roots:
        for p in sorted(root.rglob("*.lua")):
            info = _scan_file(p)
            if info:
                all_infos.append(info)

    all_infos.sort(key=lambda i: i.load_key)
    by_rel: dict[str, LuaFileInfo] = {i.rel_mod_path: i for i in all_infos}
    definers_by_ns: dict[str, list[LuaFileInfo]] = {}
    for info in all_infos:
        for ns in info.defines:
            definers_by_ns.setdefault(ns, []).append(info)

    # Simulate client boot (shared + client) and server boot (shared + server) separately
    target_set = {p.resolve() for p in target_files} if target_files is not None else None
    repo_resolved = repo_root.resolve()
    violations: set[str] = set()

    for side in ("client", "server"):
        loaded: set[str] = set()
        defined_ns: set[str] = set()

        def _sim_load(info: LuaFileInfo) -> None:
            if info.rel_mod_path in loaded:
                return
            loaded.add(info.rel_mod_path)

            in_repo = False
            rel_repo = ""
            try:
                rel_repo = str(info.path.resolve().relative_to(repo_resolved))
                in_repo = True
            except ValueError:
                in_repo = False

            check_this = in_repo and (target_set is None or info.path.resolve() in target_set)

            for st in info.stmts:
                if st.kind == "require":
                    dep = by_rel.get(st.a)
                    if dep and (dep.layer == "shared" or dep.layer == side):
                        _sim_load(dep)
                elif st.kind == "define":
                    defined_ns.add(st.a)
                elif st.kind == "capture" and check_this:
                    local_name, ns_expr = st.a, st.b
                    if ns_expr in defined_ns or ns_expr in info.defines:
                        continue
                    definers = [
                        d for d in definers_by_ns.get(ns_expr, ())
                        if (d.layer == "shared" or d.layer == side)
                        and d.rel_mod_path != info.rel_mod_path
                    ]
                    if not definers:
                        continue
                    if not _is_dereferenced_unguarded(info.text, local_name, st.line_no):
                        continue
                    earliest = min(definers, key=lambda d: d.load_key)
                    violations.add(
                        f"{rel_repo}:{st.line_no} [{side}]: `local {local_name} = {ns_expr}` "
                        f"executes before `{earliest.rel_mod_path}.lua` without `require`"
                    )

        for info in all_infos:
            if info.layer == "shared" or info.layer == side:
                _sim_load(info)

    return sorted(violations)


if __name__ == "__main__":
    import sys
    repo = Path(sys.argv[1]).resolve()
    core = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else None
    hits = audit_kahlua_load_order(repo, core)
    print(f"[{repo.name}] Kahlua2 boot-order hazards: {len(hits)}")
    for h in hits[:30]:
        print(" ", h)
