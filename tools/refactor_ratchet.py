#!/usr/bin/env python3
"""Cross-Repo Architecture Refactor Ratchet for the Psychopatz PZ B42 Ecosystem.

Scans psychopatzCore, MarketSense, DynamicTrading, and ProjectHoomans in ~2-3s
to measure structural health and enforce monotonic simplification across
refactor waves (A0 -> A7).

Usage:
    python3 tools/refactor_ratchet.py
    python3 tools/refactor_ratchet.py --save-baseline Docs/Jobs/ArchitectureSimplificationRefactor/ratchet_baseline.json
    python3 tools/refactor_ratchet.py --compare Docs/Jobs/ArchitectureSimplificationRefactor/ratchet_baseline.json --strict
    python3 tools/refactor_ratchet.py --dump orphans --repo ProjectHoomans --limit 40
    python3 tools/refactor_ratchet.py --dump stubs --dump monoliths --dump legacy
"""

from __future__ import annotations

import argparse
import collections
import datetime
import json
import os
import re
import subprocess
from pathlib import Path
from typing import Any

REPOS = ("psychopatzCore", "MarketSense", "DynamicTrading", "ProjectHoomans")

# Captures require "x", require("x"), pcall(require, "x"), safeRequire("x"),
# PsychopatzCore.Require("x"), Kernel.Require("x"), and plain path strings.
REQUIRE_RE = re.compile(
    r"""(?:\brequire\s*\(?\s*|\bpcall\s*\(\s*require\s*,\s*|\b[A-Za-z0-9_]*[Rr]equire\s*\(\s*)['"]([^'"]+)['"]"""
)
BARE_SORT_RE = re.compile(r"""\btable\.sort\s*\(""")
INLINE_SORT_CLOSURE_RE = re.compile(r"""\btable\.sort\s*\([^,\n]+,\s*function\s*\(""")
RAW_ROLE_CALL_RE = re.compile(r"""\b(?:isServer|isClient)\s*\(\s*\)""")
RAW_SEND_CLIENT_RE = re.compile(r"""(?<![.:])\bsendClientCommand\s*\(""")
RAW_SEND_SERVER_RE = re.compile(r"""(?<![.:])\bsendServerCommand\s*\(""")
RETIRED_CONVO_RE = re.compile(
    r"""\b(?:PsychopatzConversationRegistry|PNC_DialogueMicroBeatDirector|"""
    r"""CONTEXT_INDEX_GROUP_ID|CategoryOwnership|PNC_ConversationSelector|"""
    r"""PNC_ConversationRules|PNC_ConversationAuthority_Choice|"""
    r"""PNC_ConversationAuthority_Category|PNC_ConversationComposer_Outcomes)\b"""
)
PROD_TEST_HELPER_RE = re.compile(r"""(?:Tester|_Test|TestHelper)\.lua$""")
LEGACY_TERM_RE = re.compile(
    r"""\b(LEGACY|legacy|deprecated|DEPRECATED|compat|Compat|shim|Shim|renamedFrom)\b"""
)
LEGACY_FILENAME_RE = re.compile(
    r"""(legacy|compat|deprecated|shim|backup|unused|_old\b|old_|_v1\b)""", re.IGNORECASE
)
AUTOLOAD_CODE_RE = re.compile(
    r"""(Events\.[A-Za-z0-9_]+\.Add\s*\(|"""
    r"""\b_?[Tt]ick[Bb]us\.Subscribe\s*\(|"""
    r"""\.Register[A-Za-z0-9_]*\s*\(|"""
    r"""Dialogue\.(Register|Add|Pack|Story|Topic|Overlay|Set)|"""
    r"""DialogueStories\.|DialogueCircle\.|"""
    r"""PsychopatzCore\.Gossip\.Register|"""
    r"""CoreGossip\.Register|"""
    r"""PopulationRegistry\.Register|"""
    r"""MarketEventRegistry\.Register|"""
    r"""SpecialtyRegistry\.Register|"""
    r"""MarketProfileRegistry\.Register|"""
    r"""FluidCommerceRegistry\.Register)"""
)

# Top-level exported global/namespace symbols attached by PZ auto-loaded files
EXPORTED_GLOBAL_RE = re.compile(
    r"""^(?:(?:PNC|PsychopatzCore|DTCommon|DTAbstract|DTLive|MarketSense)\.([A-Za-z0-9_]+)"""
    r"""|((?:IS|Psychopatz|PNC_|DTCommon_|DTAbstract_|DTLive_|MS_)[A-Za-z0-9_]+))\s*=""",
    re.MULTILINE,
)

DATA_PACK_DIR_HINTS = (
    "/Definitions/",
    "/Dialogue/",
    "/Translate/",
    "/Patterns/",
    "/Topics/",
    "/SocialPolicy/",
    "/LoadoutPools/",
    "/PopulationEntries/",
    "/FactionProfiles/",
    "/Archetypes/",
    "/Gossip/",
    "/PortraitBackgrounds/",
)

DIALOGUE_DIR_HINTS = ("/ConvoEngine/", "/Conversation/", "/Dialogue/")
MOD_COMPAT_ADAPTER_HINTS = ("/Compatibility/Mods/", "/Dialogue/Compat/")

STRAY_MEDIA_NAMES = {".codebase-memory", ".DS_Store", "Thumbs.db"}
STRAY_MEDIA_SUFFIXES = (".tmpdir", ".bak", ".orig", ".swp", "~")

RATCHET_METRICS = (
    "lua_files",
    "lua_loc",
    "tiny_files",
    "forwarding_stubs",
    "monoliths",
    "suspect_orphans",
    "legacy_marker_files",
    "bare_table_sort_hits",
    "stray_media_artifacts",
    "duplicate_mod_paths",
    "raw_isServer_isClient",
    "raw_sendClientCommand",
    "raw_sendServerCommand",
    "retired_convo_block_refs",
    "prod_test_helpers",
)

ZERO_GUARD_METRICS = (
    "forwarding_stubs",
    "duplicate_mod_paths",
    "raw_isServer_isClient",
    "raw_sendClientCommand",
    "raw_sendServerCommand",
    "retired_convo_block_refs",
    "prod_test_helpers",
)


def detect_workshop_root() -> Path:
    here = Path(__file__).resolve()
    for parent in here.parents:
        if all((parent / r).is_dir() for r in REPOS):
            return parent
    fallback = Path("/home/psychopatz/Zomboid/Workshop")
    if fallback.is_dir():
        return fallback
    raise SystemExit("Unable to locate Workshop root containing all 4 repos.")


def git_head(repo_dir: Path) -> str:
    try:
        out = subprocess.check_output(
            ["git", "-C", str(repo_dir), "rev-parse", "--short", "HEAD"],
            stderr=subprocess.DEVNULL,
            text=True,
        )
        return out.strip()
    except Exception:
        return "unknown"


def strip_lua_comments(text: str) -> str:
    text = re.sub(r"--\[(=*)\[.*?\]\1\]", "", text, flags=re.DOTALL)
    lines = []
    for line in text.splitlines():
        idx = line.find("--")
        if idx != -1:
            prefix = line[:idx]
            if prefix.count('"') % 2 == 0 and prefix.count("'") % 2 == 0:
                line = prefix
        lines.append(line)
    return "\n".join(lines)


def extract_modpath(file_path: str) -> tuple[str, str] | None:
    norm = file_path.replace("\\", "/")
    marker = "/media/lua/"
    idx = norm.find(marker)
    if idx == -1:
        return None
    rel = norm[idx + len(marker) :]
    parts = rel.split("/", 1)
    if len(parts) < 2 or not parts[1].endswith(".lua"):
        return None
    return parts[0], parts[1][:-4]


def is_data_pack(rel_path: str) -> bool:
    norm = "/" + rel_path.replace("\\", "/")
    return any(hint in norm for hint in DATA_PACK_DIR_HINTS)


def is_init_entrypoint(rel_path: str) -> bool:
    name = os.path.basename(rel_path)
    return name.startswith("00_") or name.endswith("_Init.lua")


def is_composition_root(rel_path: str, code_no_comments: str, raw_loc: int) -> bool:
    if raw_loc >= 35 or is_init_entrypoint(rel_path):
        return False
    code_lines = [ln.strip() for ln in code_no_comments.splitlines() if ln.strip()]
    if not code_lines or len(code_lines) > 25:
        return False
    joined = "\n".join(code_lines)
    if re.search(r"\bfunction\b", joined):
        return False
    return len(REQUIRE_RE.findall(joined)) >= 2


def is_forwarding_stub(rel_path: str, code_no_comments: str, raw_loc: int) -> bool:
    if raw_loc >= 35 or is_init_entrypoint(rel_path):
        return False
    if AUTOLOAD_CODE_RE.search(code_no_comments):
        return False
    code_lines = [ln.strip() for ln in code_no_comments.splitlines() if ln.strip()]
    if not code_lines:
        return True
    if len(code_lines) > 6:
        return False
    joined = "\n".join(code_lines)
    if re.search(r"\b(?:function|if|for|while)\b", joined):
        return False
    reqs = REQUIRE_RE.findall(joined)
    return len(reqs) == 1


def build_global_index(
    workshop_root: Path,
) -> tuple[set[str], set[str], collections.Counter[str], dict[str, set[str]]]:
    """Scan all 4 repos once to build cross-repo require & symbol reference indexes."""
    prod_requires: set[str] = set()
    test_requires: set[str] = set()
    # Map token -> set of relative file paths in Contents/ referencing it
    prod_token_files: dict[str, set[str]] = collections.defaultdict(set)
    prod_string_refs: collections.Counter[str] = collections.Counter()

    ident_re = re.compile(r"\b[A-Za-z_][A-Za-z0-9_]{3,}\b")
    path_str_re = re.compile(r"""['"]([A-Za-z0-9_./\\-]{4,})['"]""")

    for repo in REPOS:
        repo_dir = workshop_root / repo
        for sub, is_prod in (("Contents", True), ("tests", False)):
            base = repo_dir / sub
            if not base.is_dir():
                continue
            bucket = prod_requires if is_prod else test_requires
            for root, _, fns in os.walk(base):
                for fn in fns:
                    if not fn.endswith(".lua"):
                        continue
                    full = os.path.join(root, fn)
                    rel_key = f"{repo}/{os.path.relpath(full, repo_dir)}".replace("\\", "/")
                    try:
                        txt = Path(full).read_text(encoding="utf-8", errors="ignore")
                    except OSError:
                        continue
                    code = strip_lua_comments(txt)
                    for m in REQUIRE_RE.finditer(code):
                        raw_target = m.group(1).replace("\\", "/")
                        bucket.add(raw_target)
                        bucket.add(raw_target.replace(".", "/"))
                    if is_prod:
                        for m in path_str_re.finditer(code):
                            s = m.group(1).replace("\\", "/")
                            if "/" in s or s.endswith(".lua"):
                                prod_string_refs[s[:-4] if s.endswith(".lua") else s] += 1
                        for tok in set(ident_re.findall(code)):
                            # Only track likely namespace/class tokens to keep memory small
                            if len(prod_token_files[tok]) < 3:
                                prod_token_files[tok].add(rel_key)
    return prod_requires, test_requires, prod_string_refs, prod_token_files


def has_external_global_caller(
    rel_key: str,
    code_no_comments: str,
    prod_token_files: dict[str, set[str]],
) -> bool:
    """Check if any exported global/namespace symbol in this file is used in another prod file."""
    for m in EXPORTED_GLOBAL_RE.finditer(code_no_comments):
        sym = m.group(1) or m.group(2)
        if not sym or len(sym) < 4:
            continue
        users = prod_token_files.get(sym)
        if users and any(u != rel_key for u in users):
            return True
    return False


def find_stray_media_artifacts(repo_dir: Path) -> list[str]:
    strays: list[str] = []
    contents = repo_dir / "Contents"
    if not contents.is_dir():
        return strays
    for root, dirs, files in os.walk(contents):
        norm_root = root.replace("\\", "/")
        if "/media" not in norm_root:
            continue
        for d in list(dirs):
            if d in STRAY_MEDIA_NAMES or d.endswith(STRAY_MEDIA_SUFFIXES):
                strays.append(str((Path(root) / d).relative_to(repo_dir)))
                dirs.remove(d)
        for f in files:
            if f in STRAY_MEDIA_NAMES or f.endswith(STRAY_MEDIA_SUFFIXES):
                strays.append(str((Path(root) / f).relative_to(repo_dir)))
    strays.sort()
    return strays


def count_job_docs(repo_dir: Path) -> int:
    for rel in ("docs/Jobs", "Docs/Jobs"):
        p = repo_dir / rel
        if p.is_dir():
            return sum(1 for child in p.iterdir() if child.is_dir())
    return 0


def scan_repo(
    workshop_root: Path,
    repo: str,
    prod_requires: set[str],
    test_requires: set[str],
    prod_string_refs: collections.Counter[str],
    prod_token_files: dict[str, set[str]],
    tiny_loc: int,
    monolith_loc: int,
    warn_loc: int,
) -> dict[str, Any]:
    repo_dir = workshop_root / repo
    contents_dir = repo_dir / "Contents"

    metrics: dict[str, int] = {
        "lua_files": 0,
        "lua_loc": 0,
        "lua_code_loc": 0,
        "common_files": 0,
        "versioned_files": 0,
        "tiny_files": 0,
        "forwarding_stubs": 0,
        "composition_roots": 0,
        "tiny_data_packs": 0,
        "micro_helpers": 0,
        "warn_large_files": 0,
        "monoliths": 0,
        "unrequired_total": 0,
        "autoload_expected": 0,
        "suspect_orphans": 0,
        "test_only_required": 0,
        "legacy_marker_files": 0,
        "legacy_marker_hits": 0,
        "mod_compat_adapter_files": 0,
        "bare_table_sort_hits": 0,
        "inline_sort_closure_hits": 0,
        "stray_media_artifacts": 0,
        "duplicate_mod_paths": 0,
        "raw_isServer_isClient": 0,
        "raw_sendClientCommand": 0,
        "raw_sendServerCommand": 0,
        "retired_convo_block_refs": 0,
        "prod_test_helpers": 0,
        "dialogue_files": 0,
        "dialogue_loc": 0,
        "pnc_core_shared_files": 0,
        "pnc_core_shared_loc": 0,
        "pnc_ui_files": 0,
        "pnc_ui_loc": 0,
        "jobs_doc_folders": count_job_docs(repo_dir),
    }

    details: dict[str, list[dict[str, Any]]] = {
        "orphans": [],
        "stubs": [],
        "micro": [],
        "monoliths": [],
        "legacy": [],
        "sorts": [],
        "stray": [],
        "guards": [],
    }

    strays = find_stray_media_artifacts(repo_dir)
    metrics["stray_media_artifacts"] = len(strays)
    details["stray"] = [{"path": s} for s in strays]

    all_requires = prod_requires | test_requires
    mod_path_owners: dict[tuple[str, str], list[tuple[str, str]]] = collections.defaultdict(list)

    if contents_dir.is_dir():
        for root, _, fns in os.walk(contents_dir):
            for fn in sorted(fns):
                if not fn.endswith(".lua"):
                    continue
                full_path = Path(root) / fn
                rel_path = str(full_path.relative_to(repo_dir)).replace("\\", "/")
                rel_key = f"{repo}/{rel_path}"
                try:
                    raw_text = full_path.read_text(encoding="utf-8", errors="ignore")
                except OSError:
                    continue

                lines = raw_text.splitlines()
                loc = len(lines)
                code_no_comments = strip_lua_comments(raw_text)
                code_loc = sum(1 for ln in code_no_comments.splitlines() if ln.strip())

                metrics["lua_files"] += 1
                metrics["lua_loc"] += loc
                metrics["lua_code_loc"] += code_loc

                if "/common/" in rel_path:
                    metrics["common_files"] += 1
                else:
                    metrics["versioned_files"] += 1

                if any(h in rel_path for h in DIALOGUE_DIR_HINTS):
                    metrics["dialogue_files"] += 1
                    metrics["dialogue_loc"] += loc

                if "/shared/PNC/Core/" in rel_path:
                    metrics["pnc_core_shared_files"] += 1
                    metrics["pnc_core_shared_loc"] += loc

                if "/client/PNC/UI/" in rel_path:
                    metrics["pnc_ui_files"] += 1
                    metrics["pnc_ui_loc"] += loc

                # Size buckets
                if loc < tiny_loc:
                    metrics["tiny_files"] += 1
                    if is_data_pack(rel_path) or is_init_entrypoint(rel_path):
                        metrics["tiny_data_packs"] += 1
                    elif is_composition_root(rel_path, code_no_comments, loc):
                        metrics["composition_roots"] += 1
                    elif is_forwarding_stub(rel_path, code_no_comments, loc):
                        metrics["forwarding_stubs"] += 1
                        details["stubs"].append({"path": rel_path, "loc": loc, "code_loc": code_loc})
                    else:
                        metrics["micro_helpers"] += 1
                        details["micro"].append({"path": rel_path, "loc": loc, "code_loc": code_loc})

                if warn_loc < loc <= monolith_loc:
                    metrics["warn_large_files"] += 1
                elif loc > monolith_loc:
                    metrics["monoliths"] += 1
                    details["monoliths"].append({"path": rel_path, "loc": loc, "code_loc": code_loc})

                # Require / orphan check
                extracted = extract_modpath(rel_path)
                if extracted is not None:
                    side, modpath = extracted
                    parts_norm = rel_path.split("/")
                    if len(parts_norm) >= 3 and parts_norm[0] == "Contents" and parts_norm[1] == "mods":
                        mod_path_owners[(side, modpath)].append((parts_norm[2], rel_path))
                    in_prod = (modpath in prod_requires) or (prod_string_refs.get(modpath, 0) > 0)
                    in_any = in_prod or (modpath in all_requires)
                    if not in_prod and not modpath.startswith("Translate/"):
                        metrics["unrequired_total"] += 1
                        has_autoload = bool(AUTOLOAD_CODE_RE.search(code_no_comments))
                        has_global = has_external_global_caller(
                            rel_key, code_no_comments, prod_token_files
                        )
                        if in_any and not in_prod:
                            metrics["test_only_required"] += 1
                        if is_init_entrypoint(rel_path) or has_autoload or is_data_pack(rel_path) or has_global:
                            metrics["autoload_expected"] += 1
                        else:
                            metrics["suspect_orphans"] += 1
                            details["orphans"].append(
                                {
                                    "path": rel_path,
                                    "side": side,
                                    "modpath": modpath,
                                    "loc": loc,
                                    "test_only": in_any and not in_prod,
                                }
                            )

                # Legacy / compat markers (separate third-party mod compat adapters)
                if any(h in rel_path for h in MOD_COMPAT_ADAPTER_HINTS):
                    metrics["mod_compat_adapter_files"] += 1
                else:
                    hits = LEGACY_TERM_RE.findall(raw_text)
                    fn_hit = bool(LEGACY_FILENAME_RE.search(fn))
                    if hits or fn_hit:
                        metrics["legacy_marker_files"] += 1
                        metrics["legacy_marker_hits"] += len(hits) + (1 if fn_hit and not hits else 0)
                        details["legacy"].append(
                            {
                                "path": rel_path,
                                "loc": loc,
                                "hits": len(hits),
                                "filename_match": fn_hit,
                            }
                        )

                # Bare table.sort check (ignoring comments)
                sort_lines = []
                closure_count = 0
                raw_role_lines = []
                raw_send_client_lines = []
                raw_send_server_lines = []
                retired_convo_hits: list[str] = []
                is_runtime_role_owner = fn == "PC_RuntimeRole.lua"
                is_transport_owner = fn == "PC_Transport.lua"
                for idx, line in enumerate(code_no_comments.splitlines(), start=1):
                    if BARE_SORT_RE.search(line):
                        sort_lines.append(idx)
                        if INLINE_SORT_CLOSURE_RE.search(line):
                            closure_count += 1
                    if not is_runtime_role_owner and RAW_ROLE_CALL_RE.search(line):
                        raw_role_lines.append(idx)
                    if not is_transport_owner and RAW_SEND_CLIENT_RE.search(line):
                        raw_send_client_lines.append(idx)
                    if not is_transport_owner and RAW_SEND_SERVER_RE.search(line):
                        raw_send_server_lines.append(idx)
                    for m in RETIRED_CONVO_RE.finditer(line):
                        retired_convo_hits.append(f"{m.group(0)}@{idx}")
                if sort_lines:
                    metrics["bare_table_sort_hits"] += len(sort_lines)
                    metrics["inline_sort_closure_hits"] += closure_count
                    details["sorts"].append(
                        {"path": rel_path, "lines": sort_lines, "closures": closure_count}
                    )
                if raw_role_lines:
                    metrics["raw_isServer_isClient"] += len(raw_role_lines)
                    details["guards"].append(
                        {"guard": "raw_isServer_isClient", "path": rel_path, "hits": raw_role_lines}
                    )
                if raw_send_client_lines:
                    metrics["raw_sendClientCommand"] += len(raw_send_client_lines)
                    details["guards"].append(
                        {"guard": "raw_sendClientCommand", "path": rel_path, "hits": raw_send_client_lines}
                    )
                if raw_send_server_lines:
                    metrics["raw_sendServerCommand"] += len(raw_send_server_lines)
                    details["guards"].append(
                        {"guard": "raw_sendServerCommand", "path": rel_path, "hits": raw_send_server_lines}
                    )
                if retired_convo_hits:
                    metrics["retired_convo_block_refs"] += len(retired_convo_hits)
                    details["guards"].append(
                        {"guard": "retired_convo_block_refs", "path": rel_path, "hits": retired_convo_hits}
                    )
                if PROD_TEST_HELPER_RE.search(fn):
                    metrics["prod_test_helpers"] += 1
                    details["guards"].append(
                        {"guard": "prod_test_helpers", "path": rel_path, "hits": [fn]}
                    )

    for (side, modpath), owners in sorted(mod_path_owners.items()):
        distinct_mods = sorted({m for m, _ in owners})
        if len(distinct_mods) > 1:
            metrics["duplicate_mod_paths"] += 1
            details["guards"].append(
                {
                    "guard": "duplicate_mod_paths",
                    "path": f"{side}/{modpath}.lua",
                    "hits": distinct_mods,
                }
            )

    details["monoliths"].sort(key=lambda x: (-x["loc"], x["path"]))
    details["stubs"].sort(key=lambda x: (x["loc"], x["path"]))
    details["micro"].sort(key=lambda x: (x["loc"], x["path"]))
    details["orphans"].sort(key=lambda x: (-x["loc"], x["path"]))
    details["legacy"].sort(key=lambda x: (-x["hits"], x["path"]))
    details["sorts"].sort(key=lambda x: (-len(x["lines"]), x["path"]))

    return {
        "repo": repo,
        "head": git_head(repo_dir),
        "metrics": metrics,
        "details": details,
    }


def compute_totals(repo_results: dict[str, dict[str, Any]]) -> dict[str, int]:
    totals: dict[str, int] = collections.Counter()
    for data in repo_results.values():
        for k, v in data["metrics"].items():
            totals[k] += v
    return dict(totals)


def format_delta(old: int, new: int) -> str:
    diff = new - old
    if diff == 0:
        return "0"
    sign = "+" if diff > 0 else ""
    pct = (diff / old * 100.0) if old else 0.0
    return f"{sign}{diff:,} ({sign}{pct:.1f}%)"


def print_summary_table(snapshot: dict[str, Any]) -> None:
    print(f"# Refactor Ratchet Snapshot ({snapshot['timestamp']})\n")
    headers = [
        "Repo",
        "HEAD",
        "Lua Files",
        "Lua LOC",
        "<35 LOC",
        "Fwd Stubs",
        "Micro",
        ">600 LOC",
        "Orphans?",
        "Legacy",
        "table.sort",
        "Closures",
        "Stray",
        "Dialogue LOC",
        "Jobs/",
    ]
    print("| " + " | ".join(headers) + " |")
    print("| " + " | ".join(["---", "---"] + ["---:"] * (len(headers) - 2)) + " |")
    for repo in snapshot["repos"]:
        entry = snapshot["repos"][repo]
        m = entry["metrics"]
        row = [
            f"**{repo}**",
            f"`{entry['head']}`",
            f"{m['lua_files']:,}",
            f"{m['lua_loc']:,}",
            f"{m['tiny_files']:,}",
            f"{m['forwarding_stubs']:,}",
            f"{m['micro_helpers']:,}",
            f"{m['monoliths']:,}",
            f"{m['suspect_orphans']:,}",
            f"{m['legacy_marker_files']:,}",
            f"{m['bare_table_sort_hits']:,}",
            f"{m['inline_sort_closure_hits']:,}",
            f"{m['stray_media_artifacts']:,}",
            f"{m['dialogue_loc']:,}",
            f"{m['jobs_doc_folders']:,}",
        ]
        print("| " + " | ".join(row) + " |")

    t = snapshot["totals"]
    total_row = [
        "**TOTAL**",
        "-",
        f"**{t['lua_files']:,}**",
        f"**{t['lua_loc']:,}**",
        f"**{t['tiny_files']:,}**",
        f"**{t['forwarding_stubs']:,}**",
        f"**{t['micro_helpers']:,}**",
        f"**{t['monoliths']:,}**",
        f"**{t['suspect_orphans']:,}**",
        f"**{t['legacy_marker_files']:,}**",
        f"**{t['bare_table_sort_hits']:,}**",
        f"**{t['inline_sort_closure_hits']:,}**",
        f"**{t['stray_media_artifacts']:,}**",
        f"**{t['dialogue_loc']:,}**",
        f"**{t['jobs_doc_folders']:,}**",
    ]
    print("| " + " | ".join(total_row) + " |")
    print(
        f"\n_Notes: `Orphans?` excludes `Translate/`, `00_*` inits, data-pack dirs, files with "
        f"`Events.*.Add`/`.Register*`/`Dialogue.*`, and auto-loaded files whose exported global is referenced elsewhere. "
        f"`Legacy` excludes third-party mod compat adapters under `Compatibility/Mods/` & `Dialogue/Compat/` "
        f"({t['mod_compat_adapter_files']} files)._"
    )


def print_comparison(baseline: dict[str, Any], current: dict[str, Any]) -> list[str]:
    print("\n## Ratchet Delta (Baseline -> Current)\n")
    print("| Metric | Baseline | Current | Delta | Status |")
    print("| --- | ---: | ---: | ---: | --- |")
    regressions: list[str] = []
    bt = baseline["totals"]
    ct = current["totals"]
    for key in RATCHET_METRICS:
        old = int(bt.get(key, 0))
        new = int(ct.get(key, 0))
        if new > old:
            status = "REGRESSED"
            regressions.append(f"{key}: {old} -> {new} (+{new - old})")
        elif new < old:
            status = "IMPROVED"
        else:
            status = "UNCHANGED"
        print(f"| `{key}` | {old:,} | {new:,} | {format_delta(old, new)} | {status} |")
    return regressions


def print_dumps(snapshot: dict[str, Any], dumps: list[str], limit: int) -> None:
    categories = (
        ["orphans", "stubs", "micro", "monoliths", "legacy", "sorts", "stray", "guards"]
        if "all" in dumps
        else dumps
    )
    for cat in categories:
        print(f"\n## Dump: `{cat}` (top {limit} per repo)\n")
        for repo, entry in snapshot["repos"].items():
            items = entry["details"].get(cat, [])
            if not items:
                continue
            print(f"### {repo} ({len(items)} total)")
            for item in items[:limit]:
                if cat == "orphans":
                    tag = " [test-only]" if item["test_only"] else ""
                    print(f"- `{item['path']}` ({item['loc']} LOC, {item['side']}){tag}")
                elif cat in ("stubs", "micro", "monoliths"):
                    print(f"- `{item['path']}` ({item['loc']} LOC / {item['code_loc']} code)")
                elif cat == "legacy":
                    fn_tag = " [filename]" if item["filename_match"] else ""
                    print(f"- `{item['path']}` ({item['loc']} LOC, {item['hits']} hits){fn_tag}")
                elif cat == "sorts":
                    lns = ",".join(str(x) for x in item["lines"][:10])
                    extra = f",+{len(item['lines']) - 10}" if len(item["lines"]) > 10 else ""
                    cl = f", {item['closures']} inline closures" if item["closures"] else ""
                    print(f"- `{item['path']}` ({len(item['lines'])}x lines: {lns}{extra}{cl})")
                elif cat == "stray":
                    print(f"- `{item['path']}`")
                elif cat == "guards":
                    print(f"- `[{item['guard']}]` `{item['path']}` ({', '.join(str(x) for x in item['hits'][:8])})")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Cross-repo PZ B42 Architecture Refactor Ratchet")
    parser.add_argument(
        "--repo",
        action="append",
        choices=REPOS,
        help="Limit output to specific repo(s) (cross-repo require graph still scans all 4).",
    )
    parser.add_argument("--tiny-loc", type=int, default=35, help="Threshold for tiny files (default: 35).")
    parser.add_argument("--warn-loc", type=int, default=350, help="Target cohesive upper bound (default: 350).")
    parser.add_argument("--monolith-loc", type=int, default=600, help="Threshold for monoliths (default: 600).")
    parser.add_argument("--save-baseline", type=Path, help="Write JSON snapshot to this path.")
    parser.add_argument("--compare", type=Path, help="Compare current scan against a saved baseline JSON.")
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Exit with code 1 if any ratcheted metric regressed vs --compare.",
    )
    parser.add_argument(
        "--dump",
        action="append",
        choices=("orphans", "stubs", "micro", "monoliths", "legacy", "sorts", "stray", "guards", "all"),
        default=[],
        help="Print detailed offender lists.",
    )
    parser.add_argument("--limit", type=int, default=25, help="Max items per repo per dump (default: 25).")
    parser.add_argument("--json", action="store_true", help="Emit full JSON snapshot to stdout.")
    args = parser.parse_args(argv)

    workshop_root = detect_workshop_root()
    prod_requires, test_requires, prod_string_refs, prod_token_files = build_global_index(workshop_root)
    selected_repos = tuple(args.repo) if args.repo else REPOS

    repo_results: dict[str, dict[str, Any]] = {}
    for repo in selected_repos:
        repo_results[repo] = scan_repo(
            workshop_root=workshop_root,
            repo=repo,
            prod_requires=prod_requires,
            test_requires=test_requires,
            prod_string_refs=prod_string_refs,
            prod_token_files=prod_token_files,
            tiny_loc=args.tiny_loc,
            monolith_loc=args.monolith_loc,
            warn_loc=args.warn_loc,
        )

    snapshot = {
        "schema": "psychopatz.refactor-ratchet.v1",
        "timestamp": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "workshop_root": str(workshop_root),
        "thresholds": {
            "tiny_loc": args.tiny_loc,
            "warn_loc": args.warn_loc,
            "monolith_loc": args.monolith_loc,
        },
        "repos": repo_results,
        "totals": compute_totals(repo_results),
    }

    if args.save_baseline:
        out_path = args.save_baseline
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(snapshot, indent=2) + "\n", encoding="utf-8")

    if args.json:
        print(json.dumps(snapshot, indent=2))
        return 0

    print_summary_table(snapshot)

    if args.dump:
        print_dumps(snapshot, args.dump, args.limit)

    if args.compare:
        baseline = json.loads(args.compare.read_text(encoding="utf-8"))
        regressions = print_comparison(baseline, snapshot)
        for guard_key in ZERO_GUARD_METRICS:
            val = int(snapshot["totals"].get(guard_key, 0))
            if val > 0:
                regressions.append(f"{guard_key}: {val} (must be 0)")
        if args.strict and regressions:
            print("\nRatchet FAILED due to regressions:")
            for r in regressions:
                print(f"- {r}")
            return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
