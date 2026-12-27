"""Shared cross-process live session state between MCP edits and the Workbench player."""

from __future__ import annotations

import json
import os
from pathlib import Path
import time
from typing import Any

from .config import StudioConfig, discover_config


def session_file_path(cfg: StudioConfig | None = None) -> Path:
    cfg = cfg or discover_config()
    return cfg.preview_dir.parent / "live_session.json"


def _file_mtime(path_str: str | None) -> float:
    if not path_str:
        return 0.0
    try:
        return Path(path_str).stat().st_mtime
    except OSError:
        return 0.0


def _is_missing_local_path(path_str: str | None) -> bool:
    if not path_str or not isinstance(path_str, str):
        return True
    s = path_str.strip()
    if not s:
        return True
    # Only treat as a filesystem path if it looks like an absolute/relative path or has .x suffix
    if "/" in s or "\\" in s or s.lower().endswith(".x"):
        return not Path(s).expanduser().is_file()
    return False


def read_live_session(cfg: StudioConfig | None = None) -> dict[str, Any]:
    path = session_file_path(cfg)
    empty: dict[str, Any] = {
        "revision": 0,
        "clip_a": None,
        "clip_b": None,
        "offset_b": [0.0, 0.0, 0.0],
        "yaw_b_deg": 0.0,
        "note": "",
        "updated_at": 0.0,
        "clip_a_mtime": 0.0,
        "clip_b_mtime": 0.0,
        "recent_clips": [],
    }
    if not path.is_file():
        return empty
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            raise ValueError("Invalid session JSON")
    except Exception:
        return empty

    clip_a = data.get("clip_a")
    if _is_missing_local_path(clip_a):
        clip_a = None
    clip_b = data.get("clip_b")
    if _is_missing_local_path(clip_b):
        clip_b = None

    raw_recent = data.get("recent_clips") or []
    clean_recent: list[dict[str, Any]] = []
    seen: set[str] = set()
    for item in raw_recent:
        if not isinstance(item, dict):
            continue
        p = item.get("path")
        if _is_missing_local_path(p):
            continue
        p_str = str(p)
        if p_str in seen:
            continue
        seen.add(p_str)
        clean_recent.append(item)

    data["clip_a"] = clip_a
    data["clip_b"] = clip_b
    data["recent_clips"] = clean_recent[:16]
    data["clip_a_mtime"] = _file_mtime(clip_a)
    data["clip_b_mtime"] = _file_mtime(clip_b)
    return data


def record_active_clip(
    clip_a: str | Path,
    clip_b: str | Path | None = None,
    offset_b: list[float] | tuple[float, float, float] | None = None,
    yaw_b_deg: float | None = None,
    note: str = "",
    cfg: StudioConfig | None = None,
) -> dict[str, Any]:
    """Update live_session.json atomically so an open Workbench auto-loads & plays the latest edit."""
    cfg = cfg or discover_config()
    cur = read_live_session(cfg)
    a_str = str(Path(clip_a).expanduser().resolve()) if Path(clip_a).expanduser().exists() else str(clip_a)
    b_str: str | None = None
    if clip_b:
        bp = Path(clip_b).expanduser()
        b_str = str(bp.resolve()) if bp.exists() else str(clip_b)

    recent: list[dict[str, Any]] = [
        r for r in (cur.get("recent_clips") or [])
        if isinstance(r, dict) and r.get("path") != a_str
    ]
    recent.insert(0, {
        "name": Path(a_str).stem,
        "path": a_str,
        "note": note,
        "updated_at": round(time.time(), 2),
    })
    recent = recent[:16]

    payload: dict[str, Any] = {
        "revision": int(cur.get("revision") or 0) + 1,
        "clip_a": a_str,
        "clip_b": b_str,
        "offset_b": [float(v) for v in offset_b] if offset_b is not None else [0.0, 0.0, 0.0],
        "yaw_b_deg": float(yaw_b_deg) if yaw_b_deg is not None else 0.0,
        "note": note,
        "updated_at": round(time.time(), 3),
        "clip_a_mtime": _file_mtime(a_str),
        "clip_b_mtime": _file_mtime(b_str),
        "recent_clips": recent,
    }

    target = session_file_path(cfg)
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix(".tmp")
    tmp.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    os.replace(tmp, target)
    return payload
