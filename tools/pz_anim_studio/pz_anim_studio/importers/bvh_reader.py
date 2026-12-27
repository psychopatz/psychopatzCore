"""Pure-Python Biovision Hierarchy (.bvh) animation decoder.

Supports:
  - Arbitrary CHANNELS order (Xposition/Yposition/Zposition + any Euler rotation order:
    ZXY, XYZ, YXZ, ZYX, YZX, XZY, etc.)
  - OFFSET, End Site, Frames, Frame Time
  - Outputs unified SourceAnimation IR (right-handed column-vector convention).
"""

from __future__ import annotations

import math
from pathlib import Path

from ..math3d import (
    QUAT_ID,
    VEC3_ONE,
    mat4_from_trs,
    q_from_axis_angle,
    q_mul,
    q_norm,
    v_add,
)
from . import SourceAnimation, SourceNode, SourceTakeInfo, SourceTrack

_AXIS_MAP = {
    "xrotation": (1.0, 0.0, 0.0),
    "yrotation": (0.0, 1.0, 0.0),
    "zrotation": (0.0, 0.0, 1.0),
}


def parse_bvh_text(text: str, name: str = "BVH_Clip", source_path: Path | None = None) -> SourceAnimation:
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    if not lines or not lines[0].upper().startswith("HIERARCHY"):
        raise ValueError("Invalid BVH file: missing HIERARCHY header")

    node_order: list[str] = []
    nodes: dict[str, SourceNode] = {}
    channels_by_node: list[tuple[str, list[str]]] = []
    offsets_by_node: dict[str, tuple[float, float, float]] = {}

    stack: list[str] = []
    end_site_counter = 0
    idx = 1
    in_end_site = False
    motion_idx = -1

    while idx < len(lines):
        ln = lines[idx]
        up = ln.upper()
        if up == "MOTION":
            motion_idx = idx + 1
            break
        parts = ln.split()
        kw = parts[0].upper()

        if kw in ("ROOT", "JOINT"):
            raw_name = " ".join(parts[1:]).strip() or f"Joint_{len(node_order)}"
            node_name = raw_name
            suffix = 1
            while node_name in nodes:
                suffix += 1
                node_name = f"{raw_name}_{suffix}"
            parent_name = stack[-1] if stack else None
            node = SourceNode(name=node_name, parent=parent_name)
            nodes[node_name] = node
            node_order.append(node_name)
            if parent_name:
                nodes[parent_name].children.append(node_name)
            stack.append(node_name)
            in_end_site = False
        elif kw == "END" and len(parts) >= 2 and parts[1].upper() == "SITE":
            parent_name = stack[-1] if stack else None
            end_site_counter += 1
            node_name = f"{parent_name}_End" if parent_name else f"EndSite_{end_site_counter}"
            if node_name in nodes:
                node_name = f"{node_name}_{end_site_counter}"
            node = SourceNode(name=node_name, parent=parent_name)
            nodes[node_name] = node
            node_order.append(node_name)
            if parent_name:
                nodes[parent_name].children.append(node_name)
            stack.append(node_name)
            in_end_site = True
        elif kw == "OFFSET" and len(parts) >= 4 and stack:
            ox, oy, oz = float(parts[1]), float(parts[2]), float(parts[3])
            cur = stack[-1]
            offsets_by_node[cur] = (ox, oy, oz)
            nodes[cur].rest_matrix = mat4_from_trs((ox, oy, oz), QUAT_ID, VEC3_ONE)
        elif kw == "CHANNELS" and len(parts) >= 3 and stack and not in_end_site:
            n_ch = int(parts[1])
            ch_names = [c.lower() for c in parts[2 : 2 + n_ch]]
            channels_by_node.append((stack[-1], ch_names))
        elif kw == "}":
            if stack:
                stack.pop()
            in_end_site = False
        idx += 1

    if not node_order:
        raise ValueError("Invalid BVH file: no joints found in HIERARCHY")

    n_frames = 0
    frame_time = 1.0 / 30.0
    frame_rows: list[list[float]] = []

    if motion_idx >= 0:
        mi = motion_idx
        while mi < len(lines):
            ln = lines[mi]
            low = ln.lower()
            if low.startswith("frames:"):
                n_frames = int(ln.split(":", 1)[1].strip())
            elif low.startswith("frame time:"):
                frame_time = max(1e-5, float(ln.split(":", 1)[1].strip()))
            else:
                vals = [float(x) for x in ln.split()]
                if vals:
                    frame_rows.append(vals)
            mi += 1

    if not frame_rows:
        raise ValueError("BVH file contains 0 motion frames")
    if n_frames > 0:
        frame_rows = frame_rows[:n_frames]

    fps = round(1.0 / frame_time, 3) if frame_time > 0 else 30.0
    total_channels = sum(len(ch) for _, ch in channels_by_node)
    tracks: dict[str, SourceTrack] = {bn: SourceTrack(bone=bn) for bn, _ in channels_by_node}

    for fi, row in enumerate(frame_rows):
        if len(row) < total_channels:
            raise ValueError(f"BVH frame {fi} has {len(row)} values, expected {total_channels}")
        t_sec = fi * frame_time
        col = 0
        for bn, ch_list in channels_by_node:
            has_pos = False
            px, py, pz = 0.0, 0.0, 0.0
            has_rot = False
            q = QUAT_ID
            for ch in ch_list:
                v = row[col]
                col += 1
                if ch == "xposition":
                    px = v
                    has_pos = True
                elif ch == "yposition":
                    py = v
                    has_pos = True
                elif ch == "zposition":
                    pz = v
                    has_pos = True
                elif ch in _AXIS_MAP:
                    # BVH rotations are intrinsic in the listed channel order:
                    # R = R_ch0 * R_ch1 * R_ch2 (post-multiply each subsequent local axis)
                    q = q_mul(q, q_from_axis_angle(_AXIS_MAP[ch], math.radians(v)))
                    has_rot = True
            tr = tracks[bn]
            if has_pos:
                # For root/animated position joints, BVH position channels replace/add to offset:
                # Standard BVH: root position channels specify world/parent-space position directly
                # (when root OFFSET is 0,0,0), or offset + channel if non-zero.
                base_off = offsets_by_node.get(bn, (0.0, 0.0, 0.0))
                if nodes[bn].parent is None:
                    tr.positions.append((t_sec, v_add(base_off, (px, py, pz)) if base_off != (0.0, 0.0, 0.0) else (px, py, pz)))
                else:
                    tr.positions.append((t_sec, (px, py, pz)))
            if has_rot:
                tr.rotations.append((t_sec, q_norm(q)))

    duration_sec = (len(frame_rows) - 1) * frame_time if len(frame_rows) > 1 else 0.0
    take = SourceTakeInfo(
        index=0,
        name=name,
        duration_sec=duration_sec,
        fps=fps,
        channel_count=len(tracks),
    )
    return SourceAnimation(
        name=name,
        format="bvh",
        duration_sec=duration_sec,
        fps=fps,
        node_order=node_order,
        nodes=nodes,
        tracks=tracks,
        takes=[take],
        take_index=0,
        source_path=source_path,
    )


def parse_bvh_file(path: str | Path) -> SourceAnimation:
    p = Path(path).expanduser().resolve()
    text = p.read_text(encoding="utf-8", errors="replace")
    return parse_bvh_text(text, name=p.stem, source_path=p)
