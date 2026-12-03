#!/usr/bin/env python3
"""Deterministic benchmark report parser and baseline comparator for Tier 3 suites."""

from __future__ import annotations

import json
from pathlib import Path

BENCH_MARKER = "@@BENCH_JSON@@"

DETERMINISTIC_CHECKS: list[tuple[tuple[str, ...], float]] = [
    (("javaCalls", "perTick"), 5.0),
    (("wire", "bytesPerTick"), 64.0),
    (("wire", "packetsPerTick"), 0.5),
    (("wire", "maxPacketBytes"), 128.0),
    (("memory", "allocKbPerTick"), 4.0),
]


def _dig(obj: dict, path: tuple[str, ...]) -> float | None:
    cur: object = obj
    for key in path:
        if not isinstance(cur, dict) or key not in cur:
            return None
        cur = cur[key]
    try:
        return float(cur)  # type: ignore[arg-type]
    except (TypeError, ValueError):
        return None


def parse_bench_reports(output: str) -> list[dict]:
    """Extract all @@BENCH_JSON@@ payloads from stdout/stderr text."""
    reports: list[dict] = []
    for raw_line in (output or "").splitlines():
        idx = raw_line.find(BENCH_MARKER)
        if idx < 0:
            continue
        payload_str = raw_line[idx + len(BENCH_MARKER) :].strip()
        if not payload_str:
            continue
        parsed = json.loads(payload_str)
        if isinstance(parsed, dict) and parsed.get("suite"):
            reports.append(parsed)
    return reports


def baseline_path_for(repo_root: Path, suite: str) -> Path:
    return repo_root / "tests" / "benchmarks" / "baselines" / f"{suite}.json"


def save_baselines(repo_root: Path, reports: list[dict]) -> list[Path]:
    """Persist structured benchmark reports under tests/benchmarks/baselines/<suite>.json."""
    saved: list[Path] = []
    for report in reports:
        suite = str(report.get("suite") or "bench")
        out_path = baseline_path_for(repo_root, suite)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        saved.append(out_path)
    return saved


def _exceeds(base_val: float, cur_val: float, threshold_pct: float, floor: float) -> bool:
    limit = max(base_val * (1.0 + threshold_pct / 100.0), base_val + floor)
    return cur_val > limit


def _format_pct(base_val: float, cur_val: float) -> str:
    if base_val <= 0:
        return "+inf%" if cur_val > 0 else "0.0%"
    pct = ((cur_val - base_val) / base_val) * 100.0
    sign = "+" if pct >= 0 else ""
    return f"{sign}{pct:.1f}%"


def compare_reports(
    repo_root: Path,
    reports: list[dict],
    threshold_pct: float = 15.0,
) -> tuple[bool, list[str]]:
    """Compare current benchmark reports against saved baselines."""
    if not reports:
        return False, ["No @@BENCH_JSON@@ benchmark reports found in Tier 3 output."]

    failures: list[str] = []
    notes: list[str] = []

    for report in reports:
        suite = str(report.get("suite") or "bench")
        bpath = baseline_path_for(repo_root, suite)
        if not bpath.is_file():
            failures.append(
                f"[{suite}] missing baseline {bpath}; run with --bench-save-baseline first"
            )
            continue

        baseline = json.loads(bpath.read_text(encoding="utf-8"))
        base_scenarios = {
            str(s.get("name")): s
            for s in (baseline.get("scenarios") or [])
            if isinstance(s, dict) and s.get("name")
        }
        cur_scenarios = {
            str(s.get("name")): s
            for s in (report.get("scenarios") or [])
            if isinstance(s, dict) and s.get("name")
        }

        for sname, cur_s in cur_scenarios.items():
            base_s = base_scenarios.get(sname)
            if not base_s:
                notes.append(f"[{suite}.{sname}] new scenario (no baseline entry)")
                continue

            for metric_path, floor in DETERMINISTIC_CHECKS:
                bval = _dig(base_s, metric_path)
                cval = _dig(cur_s, metric_path)
                if bval is None or cval is None:
                    continue
                if _exceeds(bval, cval, threshold_pct, floor):
                    failures.append(
                        f"[{suite}.{sname}] {'.'.join(metric_path)}: "
                        f"{bval:.3f} -> {cval:.3f} ({_format_pct(bval, cval)}, "
                        f"limit +{threshold_pct:.1f}% / floor +{floor})"
                    )

            base_p95 = _dig(base_s, ("cpu", "p95Ms"))
            cur_p95 = _dig(cur_s, ("cpu", "p95Ms"))
            if base_p95 is not None and cur_p95 is not None:
                if cur_p95 > max(base_p95 * 4.0, 10.0):
                    failures.append(
                        f"[{suite}.{sname}] cpu.p95Ms catastrophic slowdown: "
                        f"{base_p95:.3f}ms -> {cur_p95:.3f}ms ({_format_pct(base_p95, cur_p95)})"
                    )
                else:
                    notes.append(
                        f"[{suite}.{sname}] p95 {base_p95:.3f}ms -> {cur_p95:.3f}ms ({_format_pct(base_p95, cur_p95)})"
                    )

        base_scaling = {
            str(s.get("name")): s
            for s in (baseline.get("scaling") or [])
            if isinstance(s, dict) and s.get("name")
        }
        cur_scaling = {
            str(s.get("name")): s
            for s in (report.get("scaling") or [])
            if isinstance(s, dict) and s.get("name")
        }
        for sc_name, cur_sc in cur_scaling.items():
            base_sc = base_scaling.get(sc_name)
            if not base_sc:
                continue
            b_ratio = _dig(base_sc, ("scaling", "javaCallsRatio"))
            c_ratio = _dig(cur_sc, ("scaling", "javaCallsRatio"))
            if b_ratio is not None and c_ratio is not None and _exceeds(b_ratio, c_ratio, threshold_pct, 0.25):
                failures.append(
                    f"[{suite}.{sc_name}] scaling.javaCallsRatio: "
                    f"{b_ratio:.3f}x -> {c_ratio:.3f}x ({_format_pct(b_ratio, c_ratio)})"
                )

    return len(failures) == 0, (failures if failures else notes)
