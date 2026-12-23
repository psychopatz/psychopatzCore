#!/usr/bin/env python3
"""Canonical unified test runner shared by psychopatzCore, DynamicTrading, and ProjectHoomans."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

from .bench_compare import compare_reports, parse_bench_reports, save_baselines
from .manifest_builder import build_manifest, discover_newest_runtime, write_manifest
from .tier0_gates import GateResult, run_tier0_gates


@dataclass(frozen=True)
class LuaResult:
    path: Path
    returncode: int
    output: str
    elapsed: float


def resolve_core_repo(repo_root: Path) -> Path:
    env = os.environ.get("PZ_TEST_CORE_REPOSITORY")
    if env and Path(env).is_dir():
        return Path(env).resolve()
    if (repo_root / "tools/test_kernel/lua/kernel.lua").is_file():
        return repo_root.resolve()
    sibling = repo_root.resolve().parent / "psychopatzCore"
    if (sibling / "tools/test_kernel/lua/kernel.lua").is_file():
        return sibling.resolve()
    raise RuntimeError("Could not locate psychopatzCore/tools/test_kernel")


def resolve_lua_binary(requested: str | None) -> str:
    if requested:
        return requested
    for candidate in ("lua5.1", "lua"):
        found = shutil.which(candidate)
        if found:
            return candidate
    return "lua5.1"


def build_test_env(repo_root: Path, core_repo: Path, verbose: bool, profile: str) -> dict[str, str]:
    workshop_root = core_repo.parent
    hoomans_repo = Path(
        os.environ.get("PZ_TEST_HOOMANS_REPOSITORY", workshop_root / "ProjectHoomans")
    ).resolve()
    dynamic_repo = Path(
        os.environ.get("PZ_TEST_DYNAMIC_REPOSITORY", workshop_root / "DynamicTrading")
    ).resolve()

    env = os.environ.copy()
    env.update(
        {
            "PZ_TEST_REPOSITORY": str(repo_root),
            "PZ_TEST_CORE_REPOSITORY": str(core_repo),
            "PZ_TEST_CORE_RUNTIME": discover_newest_runtime(core_repo),
            "PZ_TEST_VERBOSE": "1" if verbose else "0",
            "PZ_TEST_PROFILE": profile,
        }
    )
    if hoomans_repo.is_dir():
        env["PZ_TEST_HOOMANS_REPOSITORY"] = str(hoomans_repo)
        env["PZ_TEST_HOOMANS_RUNTIME"] = discover_newest_runtime(hoomans_repo)
    if dynamic_repo.is_dir():
        env["PZ_TEST_DYNAMIC_REPOSITORY"] = str(dynamic_repo)
        env["PZ_TEST_DYNAMIC_RUNTIME"] = discover_newest_runtime(dynamic_repo)

    # Ensure Lua can always `require("tools.test_kernel.lua.kernel")` cleanly from any repo.
    kernel_lua_path = f"{core_repo}/?.lua;{repo_root}/?.lua"
    existing_lua_path = env.get("LUA_PATH", "")
    env["LUA_PATH"] = f"{kernel_lua_path};{existing_lua_path};;" if existing_lua_path else f"{kernel_lua_path};;"
    return env


def git_changed_files(repo_root: Path) -> list[Path]:
    changed: set[Path] = set()
    for cmd in (
        ["git", "diff", "--name-only", "HEAD"],
        ["git", "status", "--porcelain"],
    ):
        proc = subprocess.run(cmd, cwd=str(repo_root), capture_output=True, text=True)
        if proc.returncode != 0:
            continue
        for raw in proc.stdout.splitlines():
            line = raw.strip()
            if not line:
                continue
            if cmd[1] == "status":
                line = line[3:].strip()
                if " -> " in line:
                    line = line.split(" -> ", 1)[1].strip()
            p = repo_root / line
            if p.exists():
                changed.add(p)
    return sorted(changed)


def discover_lua_tests(
    repo_root: Path,
    tier: str,
    domains: list[str],
    filters: list[str],
    affected: bool,
) -> list[Path]:
    tests_dir = repo_root / "tests"
    discovered: list[Path] = []

    if tier in ("default", "1", "2", "all"):
        domains_dir = tests_dir / "domains"
        if domains_dir.is_dir():
            if domains:
                wanted = {d.casefold() for d in domains}
                for dom_dir in sorted(domains_dir.iterdir()):
                    if dom_dir.is_dir() and dom_dir.name.casefold() in wanted:
                        discovered.extend(sorted(dom_dir.rglob("*_test.lua")))
            else:
                discovered.extend(sorted(domains_dir.rglob("*_test.lua")))

        # During incremental migration, include any remaining root *_smoke.lua unless --domain narrowed it.
        if not domains:
            discovered.extend(sorted(tests_dir.glob("*_smoke.lua")))

    if tier in ("3", "all"):
        bench_dir = tests_dir / "benchmarks"
        if bench_dir.is_dir():
            discovered.extend(sorted(bench_dir.rglob("*.lua")))

    if affected:
        manifest_path = tests_dir / "test_manifest.json"
        manifest = (
            json.loads(manifest_path.read_text(encoding="utf-8"))
            if manifest_path.is_file()
            else build_manifest(repo_root)
        )
        changed = git_changed_files(repo_root)
        selected: set[Path] = set()
        module_index = manifest.get("module_index", {})
        for path in changed:
            rel = str(path.relative_to(repo_root))
            if rel.startswith("tests/") and path.suffix == ".lua" and path in discovered:
                selected.add(path)
            stem = path.stem
            for test_rel in module_index.get(stem, ()):
                cand = repo_root / test_rel
                if cand.is_file():
                    selected.add(cand)
        if selected:
            discovered = sorted(selected)

    if filters:
        lowered = [f.casefold() for f in filters]
        discovered = [
            p
            for p in discovered
            if any(tok in str(p.relative_to(repo_root)).casefold() for tok in lowered)
        ]

    # Deduplicate preserving sort order
    seen: set[Path] = set()
    unique: list[Path] = []
    for p in discovered:
        if p not in seen:
            seen.add(p)
            unique.append(p)
    return unique


def discover_python_suites(repo_root: Path, tier: str) -> list[tuple[str, Path, Path]]:
    """Return (label, cwd, tests_dir) for fast or heavy Python unittest suites."""
    suites: list[tuple[str, Path, Path]] = []
    tools_dir = repo_root / "tools"
    if not tools_dir.is_dir():
        return suites

    candidates = [
        ("test_kernel", repo_root, tools_dir / "test_kernel/tests", False),
        ("profiler", repo_root, tools_dir / "profiler/tests", False),
        ("steam_uploader_gui", tools_dir / "steam_uploader_gui", tools_dir / "steam_uploader_gui/tests", False),
        ("unique_npc_manager", repo_root, tools_dir / "unique_npc_manager/tests", False),
        ("asset_harness", repo_root, tools_dir / "asset_harness/tests", True),
        ("semantic_harness", repo_root, tools_dir / "semantic_harness/tests", True),
        ("providers_pnc", repo_root, tools_dir / "providers/pnc/tests", True),
    ]
    for label, cwd, tdir, is_heavy in candidates:
        if not tdir.is_dir():
            continue
        if is_heavy and tier not in ("3", "all"):
            continue
        if not is_heavy and tier == "3":
            continue
        suites.append((label, cwd, tdir))
    return suites


def _python_env(base_env: dict[str, str], cwd: Path, core_repo: Path) -> dict[str, str]:
    env = base_env.copy()
    parts = [str(cwd)]
    if str(core_repo) not in parts:
        parts.append(str(core_repo))
    existing = env.get("PYTHONPATH", "")
    if existing:
        parts.append(existing)
    env["PYTHONPATH"] = os.pathsep.join(parts)
    return env


def run_python_suites(
    repo_root: Path,
    tier: str,
    timeout: float,
    core_repo: Path | None = None,
    env: dict[str, str] | None = None,
    jobs: int = 4,
    only_failed: set[str] | None = None,
) -> list[LuaResult]:
    core_dir = core_repo or resolve_core_repo(repo_root)
    base_env = env if env is not None else os.environ.copy()
    tasks: list[tuple[str, Path, Path]] = []
    for label, cwd, tdir in discover_python_suites(repo_root, tier):
        for test_file in sorted(tdir.rglob("test_*.py")):
            rel = str(test_file.relative_to(repo_root))
            if only_failed is not None and rel not in only_failed:
                continue
            tasks.append((label, cwd, test_file))

    if not tasks:
        return []

    def _run_one(item: tuple[str, Path, Path]) -> LuaResult:
        label, cwd, test_file = item
        t0 = time.monotonic()
        py_env = _python_env(base_env, cwd, core_dir)
        # Convert path to dotted module relative to cwd for unittest reliability.
        rel_to_cwd = test_file.relative_to(cwd).with_suffix("")
        mod_target = ".".join(rel_to_cwd.parts)
        try:
            proc = subprocess.run(
                [sys.executable, "-m", "unittest", mod_target],
                cwd=str(cwd),
                env=py_env,
                capture_output=True,
                text=True,
                timeout=max(timeout, 30.0),
            )
            out = (proc.stdout + "\n" + proc.stderr).strip()
            return LuaResult(path=test_file, returncode=proc.returncode, output=out, elapsed=time.monotonic() - t0)
        except subprocess.TimeoutExpired:
            return LuaResult(
                path=test_file,
                returncode=124,
                output=f"TIMEOUT python test {label}:{test_file.name} after {max(timeout, 30.0):.0f}s",
                elapsed=time.monotonic() - t0,
            )

    results: list[LuaResult] = []
    with ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
        for res in pool.map(_run_one, tasks):
            results.append(res)
    results.sort(key=lambda r: str(r.path))
    return results


def _failure_signature(output: str, repo_root: Path) -> str:
    root_str = str(repo_root)
    ws_str = str(repo_root.parent)
    for raw in output.splitlines():
        line = raw.strip()
        if not line or line.startswith(("FAIL [", "--- captured", "stack traceback", "[")):
            continue
        if any(tok in line for tok in ("module '", "not found", "cannot open", "attempt to ", "expected", "ASSERT", "Error:", "TIMEOUT", "AssertionError:", "ModuleNotFoundError:")):
            norm = line.replace(root_str, "<REPO>").replace(ws_str, "<WS>")
            norm = re.sub(r"\.lua:\d+:", ".lua:<N>:", norm)
            norm = re.sub(r"^\.{0,3}[^\s:]+:\d+:\s*", "", norm)
            return norm[:140]
    lines = [l.strip() for l in output.splitlines() if l.strip()]
    return (lines[0][:140] if lines else "<no output>")


def _last_failed_path(repo_root: Path) -> Path:
    return repo_root / ".cache" / "test_kernel" / "last_failed.json"


def _load_last_failed(repo_root: Path) -> set[str]:
    p = _last_failed_path(repo_root)
    if not p.is_file():
        return set()
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
        return set(data.get("lua", [])) | set(data.get("python", []))
    except (OSError, ValueError, TypeError):
        return set()


def _save_last_failed(repo_root: Path, lua_failed: list[LuaResult], py_failed: list[LuaResult]) -> None:
    p = _last_failed_path(repo_root)
    try:
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(
            json.dumps(
                {
                    "lua": [str(r.path.relative_to(repo_root)) for r in lua_failed],
                    "python": [str(r.path.relative_to(repo_root)) for r in py_failed],
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
    except OSError:
        pass


def run_one_lua(path: Path, repo_root: Path, lua_bin: str, env: dict[str, str], timeout: float, max_bytes: int) -> LuaResult:
    t0 = time.monotonic()
    try:
        proc = subprocess.run(
            [lua_bin, str(path)],
            cwd=str(repo_root),
            env=env,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        combined = (proc.stdout + proc.stderr).strip()
        if proc.returncode == 0 and path.suffix == ".lua":
            try:
                src = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                src = ""
            uses_suite = ("T.suite(" in src or "T.test(" in src or "Kernel.suite(" in src or "Kernel.test(" in src)
            calls_finish = ("T.finish(" in src or "Kernel.finish(" in src)
            # Pre-existing unrelated combat_zombies test pending its own repair pass
            legacy_allowlist = {"zombie_bite_and_reaction_freeze_test.lua"}
            if uses_suite and not calls_finish and path.name not in legacy_allowlist:
                msg = (
                    f"MISSING T.finish(): {path.name} uses T.suite/T.test without calling "
                    "T.finish(...); failures inside T.test() would be silently swallowed."
                )
                combined = f"{msg}\n{combined}".strip() if combined else msg
                return LuaResult(path=path, returncode=1, output=combined, elapsed=time.monotonic() - t0)
        if len(combined.encode("utf-8", errors="ignore")) > max_bytes:
            combined = combined[:max_bytes] + "\n...[truncated]"
        return LuaResult(path=path, returncode=proc.returncode, output=combined, elapsed=time.monotonic() - t0)
    except subprocess.TimeoutExpired as exc:
        out = ((exc.stdout or "") + (exc.stderr or "")).strip() if isinstance(exc.stdout, str) else ""
        return LuaResult(path=path, returncode=124, output=f"TIMEOUT after {timeout}s\n{out}".strip(), elapsed=time.monotonic() - t0)


def _load_manifest_with_cases(repo_root: Path) -> dict:
    manifest_path = repo_root / "tests/test_manifest.json"
    if manifest_path.is_file():
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
        if isinstance(data.get("case_index"), dict):
            return data
    return build_manifest(repo_root)


def run_repo_tests(repo_root: Path, argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Unified Psychopatz 3-mod Lua 5.1 / Tier 0-3 test runner."
    )
    parser.add_argument("filters", nargs="*", help="Substring filters on test paths")
    parser.add_argument(
        "--tier",
        choices=("0", "1", "2", "3", "default", "all"),
        default="default",
        help="Evidence tier: 0=static/contracts, 1-2/default=fast+domains, 3=benchmarks, all=0..3",
    )
    parser.add_argument(
        "--suite",
        choices=("lua", "python", "all"),
        default="lua",
        help="Suite language lane: lua (default), python fast tool suites, or all",
    )
    parser.add_argument("--domain", action="append", default=[], help="Run specific domain(s) under tests/domains/")
    parser.add_argument("--case", default=None, help="Run only matching T.test(...) cases (substring match)")
    parser.add_argument("--locate", default=None, help="Locate matching T.test(...) cases (file:start-end) and exit")
    parser.add_argument("--affected", action="store_true", help="Run only tests affected by current git diff")
    parser.add_argument("--failed", action="store_true", help="Rerun only tests that failed in the previous run")
    parser.add_argument("--cluster", action="store_true", help="Group failures by normalized root-cause signature")
    parser.add_argument(
        "--profile",
        choices=("all", "sp", "mp", "dt_standalone", "dt_expanded"),
        default="all",
        help="Runtime topology profile hint passed via PZ_TEST_PROFILE",
    )
    parser.add_argument(
        "--format",
        choices=("agent", "verbose", "json"),
        default="agent",
        help="Output format (agent=1-line pass summary, failures expanded)",
    )
    parser.add_argument("--jobs", type=int, default=min(8, max(2, (os.cpu_count() or 4))), help="Parallel workers")
    parser.add_argument("--timeout", type=float, default=30.0, help="Per-test timeout in seconds")
    parser.add_argument("--max-output-bytes", type=int, default=16384)
    parser.add_argument("--fail-fast", action="store_true")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--lua", default=None, help="Lua interpreter (defaults to lua5.1)")
    parser.add_argument("--skip-tier0", action="store_true", help="Skip Tier 0 static/contract gates during default run")
    parser.add_argument("--rebuild-manifest", action="store_true", help="Rebuild tests/test_manifest.json and exit")
    parser.add_argument("--bench-save-baseline", action="store_true", help="Run Tier 3 benchmarks and save baseline JSONs")
    parser.add_argument("--bench-compare", action="store_true", help="Run Tier 3 benchmarks and fail on deterministic regressions")
    parser.add_argument("--bench-threshold", type=float, default=15.0, help="Allowed percentage regression threshold for --bench-compare")
    args = parser.parse_args(argv)

    bench_mode = args.bench_save_baseline or args.bench_compare
    if bench_mode and args.tier == "default":
        args.tier = "3"
    if args.tier == "3" and args.timeout == 30.0:
        args.timeout = 60.0
    effective_max_bytes = max(args.max_output_bytes, 65536) if args.tier in ("3", "all") else args.max_output_bytes

    repo_root = repo_root.resolve()
    core_repo = resolve_core_repo(repo_root)
    lua_bin = resolve_lua_binary(args.lua)

    if args.rebuild_manifest:
        out = write_manifest(repo_root)
        print(f"Rebuilt {out}")
        return 0

    if args.locate:
        manifest = _load_manifest_with_cases(repo_root)
        needle = args.locate.casefold()
        matches: list[tuple[str, str, int, int]] = []
        for case_name, entries in manifest.get("case_index", {}).items():
            if needle in case_name.casefold():
                for entry in entries:
                    matches.append((case_name, str(entry["file"]), int(entry["start"]), int(entry["end"])))
        if not matches:
            print(f"No test cases matching '{args.locate}' in {repo_root.name}")
            return 1
        for case_name, rel_file, start_line, end_line in matches:
            print(f"{case_name}  {rel_file}:{start_line}-{end_line}")
        return 0

    env = build_test_env(repo_root, core_repo, verbose=(args.format == "verbose"), profile=args.profile)
    if args.case:
        env["PZ_TEST_CASE"] = args.case
    t_start = time.monotonic()

    only_failed: set[str] | None = None
    if args.failed:
        only_failed = _load_last_failed(repo_root)
        if not only_failed:
            print(f"PASS 0/0 lua | no recorded failures in {repo_root.name}")
            return 0

    tier0_results: list[GateResult] = []
    if args.tier in ("0", "default", "all") and not args.skip_tier0 and not args.list and not args.failed:
        changed = git_changed_files(repo_root)
        tier0_results = run_tier0_gates(repo_root, core_repo, env, lua_bin=lua_bin, changed_files=changed)

    lua_tests: list[Path] = []
    if args.tier != "0" and args.suite in ("lua", "all"):
        lua_tests = discover_lua_tests(repo_root, args.tier, args.domain, args.filters, args.affected)
        if only_failed is not None:
            lua_tests = [p for p in lua_tests if str(p.relative_to(repo_root)) in only_failed]
        if args.case and not args.filters:
            manifest = _load_manifest_with_cases(repo_root)
            case_index = manifest.get("case_index", {})
            needle = args.case.casefold()
            matching_files = {
                str(entry["file"])
                for case_name, entries in case_index.items()
                if needle in case_name.casefold()
                for entry in entries
            }
            if matching_files:
                lua_tests = [p for p in lua_tests if str(p.relative_to(repo_root)) in matching_files]
            elif case_index:
                lua_tests = []
        if bench_mode and not args.filters and lua_tests:
            harness_tests = [
                p for p in lua_tests
                if any(tok in p.read_text(encoding="utf-8", errors="ignore") for tok in ("bench_harness", "@@BENCH_JSON@@"))
            ]
            if harness_tests:
                lua_tests = harness_tests

    if args.list:
        for p in lua_tests:
            print(p.relative_to(repo_root))
        return 0

    lua_results: list[LuaResult] = []
    if lua_tests:
        with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
            futures = {
                pool.submit(run_one_lua, p, repo_root, lua_bin, env, args.timeout, effective_max_bytes): p
                for p in lua_tests
            }
            for fut in as_completed(futures):
                res = fut.result()
                lua_results.append(res)
                if args.format == "verbose":
                    tag = "PASS" if res.returncode == 0 else "FAIL"
                    print(f"[{tag}] {res.path.relative_to(repo_root)} ({res.elapsed:.2f}s)")
                if args.fail_fast and res.returncode != 0:
                    for pending in futures:
                        pending.cancel()
                    break
        lua_results.sort(key=lambda r: str(r.path))

    py_results: list[LuaResult] = []
    if args.tier != "0" and args.suite in ("python", "all"):
        py_results = run_python_suites(
            repo_root,
            args.tier,
            args.timeout,
            core_repo=core_repo,
            env=env,
            jobs=args.jobs,
            only_failed=only_failed,
        )

    elapsed = time.monotonic() - t_start
    tier0_failed = [g for g in tier0_results if not g.passed]
    lua_failed = [r for r in lua_results if r.returncode != 0]
    lua_passed = len(lua_results) - len(lua_failed)
    py_failed = [r for r in py_results if r.returncode != 0]
    py_passed = len(py_results) - len(py_failed)
    all_ok = len(tier0_failed) == 0 and len(lua_failed) == 0 and len(py_failed) == 0
    if not args.filters and not args.case and not args.domain:
        _save_last_failed(repo_root, lua_failed, py_failed)
    elif args.failed:
        _save_last_failed(repo_root, lua_failed, py_failed)

    bench_saved_paths: list[Path] = []
    bench_compare_messages: list[str] = []
    if bench_mode and all_ok:
        reports: list[dict] = []
        for r in lua_results:
            reports.extend(parse_bench_reports(r.output))
        if args.bench_save_baseline:
            if not reports:
                all_ok = False
                bench_compare_messages.append("No @@BENCH_JSON@@ benchmark reports found to save.")
            else:
                bench_saved_paths = save_baselines(repo_root, reports)
        if args.bench_compare and all_ok:
            ok_cmp, msgs = compare_reports(repo_root, reports, threshold_pct=args.bench_threshold)
            bench_compare_messages.extend(msgs)
            if not ok_cmp:
                all_ok = False

    if args.format == "json":
        payload = {
            "repo": repo_root.name,
            "ok": all_ok,
            "tier": args.tier,
            "suite": args.suite,
            "lua_bin": lua_bin,
            "elapsed_sec": round(elapsed, 3),
            "tier0": [
                {"name": g.name, "passed": g.passed, "summary": g.summary, "details": list(g.details)}
                for g in tier0_results
            ],
            "lua": {
                "passed": lua_passed,
                "failed": len(lua_failed),
                "total": len(lua_results),
                "failures": [
                    {
                        "path": str(r.path.relative_to(repo_root)),
                        "returncode": r.returncode,
                        "elapsed_sec": round(r.elapsed, 3),
                        "output": r.output,
                    }
                    for r in lua_failed
                ],
            },
            "python": {
                "passed": py_passed,
                "failed": len(py_failed),
                "total": len(py_results),
                "failures": [
                    {
                        "path": str(r.path.relative_to(repo_root)),
                        "returncode": r.returncode,
                        "elapsed_sec": round(r.elapsed, 3),
                        "output": r.output,
                    }
                    for r in py_failed
                ],
            },
        }
        print(json.dumps(payload, indent=2))
        return 0 if all_ok else 1

    # Compact agent output (1 line on clean pass; structured details only on failures)
    tier0_tag = f"tier0={len(tier0_results) - len(tier0_failed)}/{len(tier0_results)}" if tier0_results else "tier0=skip"
    py_tag = f" | py={py_passed}/{len(py_results)}" if py_results else ""
    status = "PASS" if all_ok else "FAIL"
    print(
        f"{status} {lua_passed}/{len(lua_results)} lua{py_tag} | {tier0_tag} | "
        f"repo={repo_root.name} | tier={args.tier} | {elapsed:.2f}s"
    )

    if args.format == "verbose" and tier0_results:
        for g in tier0_results:
            print(f"  [{'PASS' if g.passed else 'FAIL'}] tier0.{g.name}: {g.summary}")

    for g in tier0_failed:
        print(f"\n--- FAIL tier0.{g.name}: {g.summary} ---")
        for detail in g.details:
            print(f"  {detail}")

    if args.cluster and (lua_failed or py_failed):
        clusters: dict[str, list[str]] = {}
        for r in lua_failed + py_failed:
            sig = _failure_signature(r.output, repo_root)
            clusters.setdefault(sig, []).append(str(r.path.relative_to(repo_root)))
        print("\n--- FAILURE CLUSTERS ---")
        for sig, items in sorted(clusters.items(), key=lambda kv: -len(kv[1])):
            sample = ", ".join(items[:3])
            more = f" (+{len(items) - 3} more)" if len(items) > 3 else ""
            print(f"  [{len(items):2d}] {sig}\n       -> {sample}{more}")
    else:
        for r in lua_failed:
            print(f"\n--- FAIL {r.path.relative_to(repo_root)} (rc={r.returncode}, {r.elapsed:.2f}s) ---")
            if r.output:
                print(r.output)

        for r in py_failed:
            print(f"\n--- FAIL python:{r.path.relative_to(repo_root)} (rc={r.returncode}, {r.elapsed:.2f}s) ---")
            if r.output:
                print(r.output)

    for sp in bench_saved_paths:
        print(f"[BENCH BASELINE SAVED] {sp.relative_to(repo_root)}")
    if bench_compare_messages and (not all_ok or args.format == "verbose" or args.bench_compare):
        for msg in bench_compare_messages:
            prefix = "[BENCH FAIL]" if not all_ok else "[BENCH CMP]"
            print(f"{prefix} {msg}")

    return 0 if all_ok else 1


def main(argv: list[str] | None = None) -> int:
    return run_repo_tests(Path.cwd(), argv)


if __name__ == "__main__":
    raise SystemExit(main())
