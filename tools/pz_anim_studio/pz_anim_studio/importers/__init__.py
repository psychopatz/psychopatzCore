"""Universal 3D humanoid animation source decoders (.bvh, .fbx, .glb, .gltf, .dae)
producing one unified SourceAnimation IR for world-space retargeting onto PZ Bip01.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from ..config import StudioConfig
from ..math3d import Mat4, Quat, Vec3, QUAT_ID, VEC3_ONE, VEC3_ZERO, mat4_to_trs, q_slerp, v_lerp

SUPPORTED_IMPORT_EXTS = {".bvh", ".fbx", ".glb", ".gltf", ".dae"}


@dataclass
class SourceNode:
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
class SourceTrack:
    bone: str
    # Sorted lists of (time_sec: float, value)
    positions: list[tuple[float, Vec3]] = field(default_factory=list)
    rotations: list[tuple[float, Quat]] = field(default_factory=list)
    scales: list[tuple[float, Vec3]] = field(default_factory=list)

    def sample(
        self,
        t_sec: float,
        fallback_trs: tuple[Vec3, Quat, Vec3],
    ) -> tuple[Vec3, Quat, Vec3]:
        fb_t, fb_q, fb_s = fallback_trs
        pos = _sample_vec3(self.positions, t_sec, fb_t)
        rot = _sample_quat(self.rotations, t_sec, fb_q)
        scl = _sample_vec3(self.scales, t_sec, fb_s)
        return pos, rot, scl


@dataclass
class SourceTakeInfo:
    index: int
    name: str
    duration_sec: float
    fps: float
    channel_count: int


@dataclass
class SourceAnimation:
    name: str
    format: str  # "bvh" | "fbx" | "glb" | "gltf" | "dae"
    duration_sec: float
    fps: float
    node_order: list[str]
    nodes: dict[str, SourceNode]
    tracks: dict[str, SourceTrack]
    takes: list[SourceTakeInfo] = field(default_factory=list)
    take_index: int = 0
    source_path: Path | None = None

    def sample_local_trs(self, node_name: str, t_sec: float) -> tuple[Vec3, Quat, Vec3]:
        node = self.nodes[node_name]
        fb = node.rest_trs
        tr = self.tracks.get(node_name)
        if tr is None:
            return fb
        return tr.sample(t_sec, fb)


def _sample_vec3(keys: list[tuple[float, Vec3]], t: float, fallback: Vec3) -> Vec3:
    if not keys:
        return fallback
    if len(keys) == 1 or t <= keys[0][0]:
        return keys[0][1]
    if t >= keys[-1][0]:
        return keys[-1][1]
    lo, hi = 0, len(keys) - 1
    while lo + 1 < hi:
        mid = (lo + hi) // 2
        if keys[mid][0] <= t:
            lo = mid
        else:
            hi = mid
    t0, v0 = keys[lo]
    t1, v1 = keys[hi]
    span = t1 - t0
    u = 0.0 if span <= 1e-9 else (t - t0) / span
    return v_lerp(v0, v1, u)


def _sample_quat(keys: list[tuple[float, Quat]], t: float, fallback: Quat) -> Quat:
    if not keys:
        return fallback
    if len(keys) == 1 or t <= keys[0][0]:
        return keys[0][1]
    if t >= keys[-1][0]:
        return keys[-1][1]
    lo, hi = 0, len(keys) - 1
    while lo + 1 < hi:
        mid = (lo + hi) // 2
        if keys[mid][0] <= t:
            lo = mid
        else:
            hi = mid
    t0, q0 = keys[lo]
    t1, q1 = keys[hi]
    span = t1 - t0
    u = 0.0 if span <= 1e-9 else (t - t0) / span
    return q_slerp(q0, q1, u)


def load_source_animation(
    path: str | Path,
    take_index: int = 0,
    cfg: StudioConfig | None = None,
) -> SourceAnimation:
    p = Path(path).expanduser().resolve()
    if not p.is_file():
        raise FileNotFoundError(f"Source 3D animation file not found: {p}")
    ext = p.suffix.lower()
    if ext == ".bvh":
        from .bvh_reader import parse_bvh_file
        return parse_bvh_file(p)
    if ext in (".fbx", ".glb", ".gltf", ".dae"):
        from .jassimp_reader import parse_jassimp_file
        return parse_jassimp_file(p, take_index=take_index, cfg=cfg)
    raise ValueError(
        f"Unsupported 3D animation format '{ext}'. Supported: {', '.join(sorted(SUPPORTED_IMPORT_EXTS))}"
    )


def inspect_source_file(
    path: str | Path,
    take_index: int = 0,
    cfg: StudioConfig | None = None,
) -> SourceAnimation:
    return load_source_animation(path, take_index=take_index, cfg=cfg)
