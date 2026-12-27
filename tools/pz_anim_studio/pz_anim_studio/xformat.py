"""Exact DirectX ASCII .x (xof 0303txt 0032) parser & writer for Project Zomboid Build 42."""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
import re

from .math3d import (
    Mat4,
    Quat,
    Vec3,
    QUAT_ID,
    VEC3_ONE,
    VEC3_ZERO,
    mat4_from_trs,
    mat4_from_xfile_row_major,
    mat4_mul,
    mat4_to_trs,
    mat4_to_xfile_row_major,
    q_conj,
    q_dot,
    q_neg,
    q_norm,
    q_rot_vec,
    q_slerp,
    v_lerp,
)

DEFAULT_TICKS_PER_SECOND = 4800
DEFAULT_FPS = 30.0


@dataclass
class FrameNode:
    name: str
    parent: str | None
    children: list[str] = field(default_factory=list)
    rest_matrix: Mat4 = (
        (1.0, 0.0, 0.0, 0.0),
        (0.0, 1.0, 0.0, 0.0),
        (0.0, 0.0, 1.0, 0.0),
        (0.0, 0.0, 0.0, 1.0),
    )

    @property
    def rest_trs(self) -> tuple[Vec3, Quat, Vec3]:
        return mat4_to_trs(self.rest_matrix)


@dataclass
class BoneTrack:
    bone: str
    # Sorted lists of (tick: int, value)
    rotations: list[tuple[int, Quat]] = field(default_factory=list)  # internal col-vec (w, x, y, z)
    scales: list[tuple[int, Vec3]] = field(default_factory=list)
    positions: list[tuple[int, Vec3]] = field(default_factory=list)

    def max_tick(self) -> int:
        m = 0
        if self.rotations:
            m = max(m, self.rotations[-1][0])
        if self.scales:
            m = max(m, self.scales[-1][0])
        if self.positions:
            m = max(m, self.positions[-1][0])
        return m

    def sample(self, tick: float, fallback_trs: tuple[Vec3, Quat, Vec3]) -> tuple[Vec3, Quat, Vec3]:
        fb_t, fb_q, fb_s = fallback_trs
        q = _sample_quat_keys(self.rotations, tick, fb_q)
        s = _sample_vec3_keys(self.scales, tick, fb_s)
        t = _sample_vec3_keys(self.positions, tick, fb_t)
        return t, q, s


@dataclass
class XClip:
    name: str
    ticks_per_second: int
    frame_order: list[str]
    frames: dict[str, FrameNode]
    tracks: dict[str, BoneTrack]
    source_path: Path | None = None

    @property
    def max_tick(self) -> int:
        m = 0
        for tr in self.tracks.values():
            m = max(m, tr.max_tick())
        return m

    @property
    def duration_sec(self) -> float:
        if self.ticks_per_second <= 0:
            return 0.0
        return self.max_tick / float(self.ticks_per_second)

    @property
    def keyframe_ticks(self) -> list[int]:
        ticks: set[int] = set()
        for tr in self.tracks.values():
            for tk, _ in tr.rotations:
                ticks.add(tk)
            for tk, _ in tr.positions:
                ticks.add(tk)
        return sorted(ticks) or [0]

    def sample_local_trs(self, bone: str, tick: float) -> tuple[Vec3, Quat, Vec3]:
        node = self.frames[bone]
        fb = node.rest_trs
        tr = self.tracks.get(bone)
        if tr is None:
            return fb
        return tr.sample(tick, fb)

    def clone(self, new_name: str | None = None) -> XClip:
        frames_copy = {
            k: FrameNode(
                name=v.name,
                parent=v.parent,
                children=list(v.children),
                rest_matrix=v.rest_matrix,
            )
            for k, v in self.frames.items()
        }
        tracks_copy = {
            k: BoneTrack(
                bone=v.bone,
                rotations=list(v.rotations),
                scales=list(v.scales),
                positions=list(v.positions),
            )
            for k, v in self.tracks.items()
        }
        return XClip(
            name=new_name or self.name,
            ticks_per_second=self.ticks_per_second,
            frame_order=list(self.frame_order),
            frames=frames_copy,
            tracks=tracks_copy,
            source_path=self.source_path,
        )


def _sample_vec3_keys(keys: list[tuple[int, Vec3]], tick: float, fallback: Vec3) -> Vec3:
    if not keys:
        return fallback
    if len(keys) == 1 or tick <= keys[0][0]:
        return keys[0][1]
    if tick >= keys[-1][0]:
        return keys[-1][1]
    # Binary search
    lo, hi = 0, len(keys) - 1
    while lo + 1 < hi:
        mid = (lo + hi) // 2
        if keys[mid][0] <= tick:
            lo = mid
        else:
            hi = mid
    t0, v0 = keys[lo]
    t1, v1 = keys[hi]
    if t1 <= t0:
        return v0
    alpha = (tick - t0) / float(t1 - t0)
    return v_lerp(v0, v1, alpha)


def _sample_quat_keys(keys: list[tuple[int, Quat]], tick: float, fallback: Quat) -> Quat:
    if not keys:
        return fallback
    if len(keys) == 1 or tick <= keys[0][0]:
        return keys[0][1]
    if tick >= keys[-1][0]:
        return keys[-1][1]
    lo, hi = 0, len(keys) - 1
    while lo + 1 < hi:
        mid = (lo + hi) // 2
        if keys[mid][0] <= tick:
            lo = mid
        else:
            hi = mid
    t0, q0 = keys[lo]
    t1, q1 = keys[hi]
    if t1 <= t0:
        return q0
    alpha = (tick - t0) / float(t1 - t0)
    return q_slerp(q0, q1, alpha)


# --- Brace-balanced DirectX ASCII .x parser ---

_HEADER_TOKEN_RE = re.compile(
    r"(template\s+[A-Za-z0-9_]+\s*\{)"
    r"|(Frame\s+([A-Za-z0-9_.\-]+)\s*\{)"
    r"|(FrameTransformMatrix\s*\{)"
    r"|(AnimTicksPerSecond\s*\{\s*(\d+)\s*;\s*\})"
    r"|(AnimationSet\s+([A-Za-z0-9_.\-]+)\s*\{)"
    r"|(\{)"
    r"|(\})"
)

_ANIM_BLOCK_RE = re.compile(r"Animation\s*(?:[A-Za-z0-9_.\-]+)?\s*\{")
_ANIM_KEY_RE = re.compile(r"AnimationKey\s*(?:[A-Za-z0-9_.\-]+)?\s*\{")
_KEY_ENTRY_RE = re.compile(r"(-?\d+)\s*;\s*(\d+)\s*;\s*([^;]+);")
_BONE_REF_RE = re.compile(r"\{\s*([A-Za-z0-9_.\-]+)\s*\}")


def _find_matching_brace(text: str, open_brace_idx: int) -> int:
    depth = 0
    n = len(text)
    i = open_brace_idx
    while i < n:
        ch = text[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return n - 1


def parse_x_file(path: str | Path) -> XClip:
    p = Path(path).expanduser().resolve()
    text = p.read_text(encoding="utf-8", errors="ignore")
    clip = parse_x_text(text, default_name=p.stem)
    clip.source_path = p
    return clip


def parse_x_text(text: str, default_name: str = "Clip") -> XClip:
    # Strip // comments if any
    if "//" in text:
        text = re.sub(r"//[^\n]*", "", text)

    ticks_per_sec = DEFAULT_TICKS_PER_SECOND
    clip_name = default_name
    frames: dict[str, FrameNode] = {}
    frame_order: list[str] = []
    tracks: dict[str, BoneTrack] = {}

    pos = 0
    n = len(text)
    stack: list[tuple[str, str]] = []

    while pos < n:
        m = _HEADER_TOKEN_RE.search(text, pos)
        if not m:
            break
        pos = m.end()

        if m.group(1):
            # template ... { -> skip entire template block
            close_idx = _find_matching_brace(text, m.end() - 1)
            pos = close_idx + 1
            continue

        if m.group(2):
            # Frame <name> {
            fname = m.group(3)
            # Skip non-skeleton mesh wrapper frames if present (e.g., "Body")
            parent = next((v for k, v in reversed(stack) if k == "Frame"), None)
            if fname not in frames:
                node = FrameNode(name=fname, parent=parent)
                frames[fname] = node
                frame_order.append(fname)
                if parent and parent in frames and fname not in frames[parent].children:
                    frames[parent].children.append(fname)
            stack.append(("Frame", fname))
            continue

        if m.group(4):
            # FrameTransformMatrix { ... }
            close_idx = _find_matching_brace(text, m.end() - 1)
            body = text[m.end():close_idx]
            cur_frame = next((v for k, v in reversed(stack) if k == "Frame"), None)
            if cur_frame and cur_frame in frames:
                nums = [float(x) for x in re.findall(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", body)]
                if len(nums) >= 16:
                    frames[cur_frame].rest_matrix = mat4_from_xfile_row_major(nums[:16])
            pos = close_idx + 1
            continue

        if m.group(5):
            ticks_per_sec = int(m.group(6))
            continue

        if m.group(7):
            # AnimationSet <name> { ... }
            clip_name = m.group(8)
            close_idx = _find_matching_brace(text, m.end() - 1)
            aset_body = text[m.end():close_idx]
            _parse_animation_set_body(aset_body, tracks)
            pos = close_idx + 1
            continue

        if m.group(9):
            stack.append(("Other", ""))
            continue

        if m.group(10):
            if stack:
                stack.pop()
            continue

    return XClip(
        name=clip_name,
        ticks_per_second=ticks_per_sec,
        frame_order=frame_order,
        frames=frames,
        tracks=tracks,
    )


def _parse_animation_set_body(aset_body: str, tracks: dict[str, BoneTrack]) -> None:
    pos = 0
    n = len(aset_body)
    while pos < n:
        am = _ANIM_BLOCK_RE.search(aset_body, pos)
        if not am:
            break
        open_idx = am.end() - 1
        close_idx = _find_matching_brace(aset_body, open_idx)
        block = aset_body[open_idx + 1:close_idx]
        pos = close_idx + 1

        bm = _BONE_REF_RE.search(block)
        if not bm:
            continue
        bone = bm.group(1)
        track = tracks.setdefault(bone, BoneTrack(bone=bone))

        kpos = bm.end()
        while kpos < len(block):
            km = _ANIM_KEY_RE.search(block, kpos)
            if not km:
                break
            kopen = km.end() - 1
            kclose = _find_matching_brace(block, kopen)
            kbody = block[kopen + 1:kclose]
            kpos = kclose + 1

            # Header: keyType; nKeys; ...
            hm = re.match(r"\s*(\d+)\s*;\s*(\d+)\s*;", kbody)
            if not hm:
                continue
            key_type = int(hm.group(1))
            rest = kbody[hm.end():]
            for em in _KEY_ENTRY_RE.finditer(rest):
                tk = int(em.group(1))
                vals = [float(x) for x in em.group(3).split(",")]
                if key_type == 0 and len(vals) >= 4:
                    # DirectX .x stores conjugate quaternion (w, -x, -y, -z) relative to col-vec math
                    q_col = q_norm(q_conj((vals[0], vals[1], vals[2], vals[3])))
                    track.rotations.append((tk, q_col))
                elif key_type == 1 and len(vals) >= 3:
                    track.scales.append((tk, (vals[0], vals[1], vals[2])))
                elif key_type == 2 and len(vals) >= 3:
                    track.positions.append((tk, (vals[0], vals[1], vals[2])))

        track.rotations.sort(key=lambda kv: kv[0])
        track.scales.sort(key=lambda kv: kv[0])
        track.positions.sort(key=lambda kv: kv[0])


# --- DirectX ASCII .x serializer ---

def enforce_hemisphere_continuity(rotations: list[tuple[int, Quat]]) -> list[tuple[int, Quat]]:
    """Ensure adjacent quaternion keys lie in the same hemisphere (dot >= 0) to avoid 360-deg flips."""
    if not rotations:
        return []
    out: list[tuple[int, Quat]] = []
    prev = q_norm(rotations[0][1])
    out.append((rotations[0][0], prev))
    for tk, q in rotations[1:]:
        qn = q_norm(q)
        if q_dot(prev, qn) < 0.0:
            qn = q_neg(qn)
        out.append((tk, qn))
        prev = qn
    return out


def serialize_x_clip(clip: XClip, exclude_mesh_frames: bool = True) -> str:
    """Serialize XClip into clean PZ Build 42 compatible DirectX ASCII .x text."""
    lines: list[str] = ["xof 0303txt 0032", ""]

    # Skip pure mesh holder frames like "Body" (matches PNC_Carry/*.x lean format)
    skip_set = {"Body"} if exclude_mesh_frames else set()

    def write_frame(fname: str, indent: int) -> None:
        if fname in skip_set:
            return
        node = clip.frames[fname]
        pad = " " * indent
        lines.append(f"{pad}Frame {fname} {{")
        lines.append(f"{pad} FrameTransformMatrix {{")
        vals = mat4_to_xfile_row_major(node.rest_matrix)
        vals_str = ",".join(f"{v:.8f}" for v in vals)
        lines.append(f"{pad}  {vals_str};;")
        lines.append(f"{pad} }}")
        for child in node.children:
            if child in clip.frames:
                write_frame(child, indent + 1)
        lines.append(f"{pad}}}")

    roots = [fn for fn in clip.frame_order if clip.frames[fn].parent is None and fn not in skip_set]
    for r in roots:
        write_frame(r, 0)

    # Emit lightweight dummy Mesh + XSkinMeshHeader + SkinWeights so Project Zomboid's Jassimp
    # loader (FileTask_LoadAnimation.loadX) never throws `IOException: No materials remaining`.
    skin_bones = [
        fn for fn in clip.frame_order
        if fn not in skip_set and fn not in ("Dummy01", "Translation_Data")
    ]
    if skin_bones:
        world_rest: dict[str, Mat4] = {}
        for fn in clip.frame_order:
            node = clip.frames[fn]
            p = node.parent
            world_rest[fn] = mat4_mul(world_rest[p], node.rest_matrix) if (p and p in world_rest) else node.rest_matrix

        mesh_name = re.sub(r"[^A-Za-z0-9_]", "_", f"{clip.name}_Rig")
        n_bones = len(skin_bones)
        n_verts = n_bones * 3
        lines.append(f"Mesh {mesh_name} {{")
        lines.append(f" {n_verts};")
        for bi in range(n_bones):
            lines.append(" 0;0;0;,")
            lines.append(" 1e-05;0;0;,")
            v_end = ";;" if bi == n_bones - 1 else ";,"
            lines.append(f" 0;1e-05;0{v_end}")
        lines.append(f" {n_bones};")
        for bi in range(n_bones):
            i0 = bi * 3
            f_end = ";;" if bi == n_bones - 1 else ";,"
            lines.append(f" 3;{i0},{i0 + 1},{i0 + 2}{f_end}")
        lines.append(f" XSkinMeshHeader {{ 1; 1; {n_bones}; }}")
        for bi, bname in enumerate(skin_bones):
            i0 = bi * 3
            wt, wq, _ = mat4_to_trs(world_rest[bname])
            q_inv = q_conj(q_norm(wq))
            t_inv = q_rot_vec(q_inv, (-wt[0], -wt[1], -wt[2]))
            inv_m = mat4_from_trs(t_inv, q_inv)
            inv_vals = ",".join(f"{v:.8f}" for v in mat4_to_xfile_row_major(inv_m))
            lines.append(" SkinWeights {")
            lines.append(f'  "{bname}";')
            lines.append("  3;")
            lines.append(f"  {i0},{i0 + 1},{i0 + 2};")
            lines.append("  1.000000,1.000000,1.000000;")
            lines.append(f"  {inv_vals};;")
            lines.append(" }")
        lines.append("}")

    lines.append(f"AnimTicksPerSecond {{ {int(clip.ticks_per_second)}; }}")
    lines.append(f"AnimationSet {clip.name} {{")

    # Emit animation tracks in frame_order so skeleton ordering is deterministic
    ordered_bones = [b for b in clip.frame_order if b in clip.tracks and b not in skip_set]
    for b in clip.tracks:
        if b not in ordered_bones and b not in skip_set:
            ordered_bones.append(b)

    for bone in ordered_bones:
        tr = clip.tracks[bone]
        rots = enforce_hemisphere_continuity(tr.rotations)
        scales = tr.scales
        posns = tr.positions
        if not (rots or scales or posns):
            continue
        lines.append(" Animation {")
        lines.append(f"  {{ {bone} }}")

        if rots:
            lines.append(f"  AnimationKey {{ 0; {len(rots)};")
            for idx, (tk, q_col) in enumerate(rots):
                # Convert internal col-vec quaternion back to DirectX .x conjugate
                qx = q_conj(q_norm(q_col))
                term = ";;;" if idx == len(rots) - 1 else ";;,"
                lines.append(f"   {int(tk)};4;{qx[0]:.8f},{qx[1]:.8f},{qx[2]:.8f},{qx[3]:.8f}{term}")
            lines.append("  }")

        if scales:
            lines.append(f"  AnimationKey {{ 1; {len(scales)};")
            for idx, (tk, sc) in enumerate(scales):
                term = ";;;" if idx == len(scales) - 1 else ";;,"
                lines.append(f"   {int(tk)};3;{sc[0]:.8f},{sc[1]:.8f},{sc[2]:.8f}{term}")
            lines.append("  }")

        if posns:
            lines.append(f"  AnimationKey {{ 2; {len(posns)};")
            for idx, (tk, ps) in enumerate(posns):
                term = ";;;" if idx == len(posns) - 1 else ";;,"
                lines.append(f"   {int(tk)};3;{ps[0]:.8f},{ps[1]:.8f},{ps[2]:.8f}{term}")
            lines.append("  }")

        lines.append(" }")

    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def write_x_clip(clip: XClip, output_path: str | Path, sync_name_to_stem: bool = True) -> Path:
    out = Path(output_path).expanduser().resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    if sync_name_to_stem:
        clip.name = out.stem
    text = serialize_x_clip(clip)
    out.write_text(text, encoding="utf-8")
    clip.source_path = out
    return out
