"""DirectX ASCII .x skinned character mesh parser for PZ MaleBody.x and FemaleBody.x.

Extracts bind-pose vertices, triangulated faces, and per-vertex linear-blend skinning
weights + bone inverse-bind offset matrices so the Workbench renders real Project Zomboid
survivor models at 60 FPS offline.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import re
from typing import Any

from .config import StudioConfig, discover_config
from .math3d import Mat4, mat4_from_xfile_row_major

_VEC3_RE = re.compile(
    r"([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?);([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?);([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?);"
)
_VEC2_RE = re.compile(
    r"([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?);([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?);"
)
_FACE_RE = re.compile(r"(\d+)\s*;\s*([\d,\s]+);")
_SKIN_RE = re.compile(r'SkinWeights\s*\{\s*"([^"]+)"\s*;\s*(\d+)\s*;(.*?)\}', re.S)


@dataclass(frozen=True)
class SkinnedBodyMesh:
    name: str
    vertices: list[tuple[float, float, float]]
    uvs: list[tuple[float, float]]
    triangles: list[tuple[int, int, int]]
    skin_bones: list[str]
    offset_matrices: list[Mat4]
    # Per-vertex list of (bone_slot_idx, weight)
    vertex_weights: list[list[tuple[int, float]]]

    def to_payload(self) -> dict[str, Any]:
        """Compact JSON-serializable payload for the browser Three.js renderer."""
        flat_verts: list[float] = []
        for vx, vy, vz in self.vertices:
            flat_verts.extend((round(vx, 5), round(vy, 5), round(vz, 5)))
        flat_uvs: list[float] = []
        for u, v in self.uvs:
            flat_uvs.extend((round(u, 5), round(v, 5)))
        flat_tris: list[int] = []
        for a, b, c in self.triangles:
            flat_tris.extend((a, b, c))
        # Row-major 12-float (3x4 affine) inverse-bind matrices per skin bone
        off_mats: list[list[float]] = []
        for m in self.offset_matrices:
            off_mats.append([
                round(m[0][0], 6), round(m[0][1], 6), round(m[0][2], 6), round(m[0][3], 6),
                round(m[1][0], 6), round(m[1][1], 6), round(m[1][2], 6), round(m[1][3], 6),
                round(m[2][0], 6), round(m[2][1], 6), round(m[2][2], 6), round(m[2][3], 6),
            ])
        weights_compact = [
            [[bi, round(w, 4)] for bi, w in vw]
            for vw in self.vertex_weights
        ]
        return {
            "name": self.name,
            "vertex_count": len(self.vertices),
            "triangle_count": len(self.triangles),
            "vertices": flat_verts,
            "uvs": flat_uvs,
            "triangles": flat_tris,
            "skin_bones": self.skin_bones,
            "offset_matrices": off_mats,
            "weights": weights_compact,
        }


_MESH_CACHE: dict[str, SkinnedBodyMesh] = {}


def parse_skinned_body_mesh(path: Path) -> SkinnedBodyMesh:
    txt = path.read_text(encoding="utf-8", errors="ignore")
    body_idx = txt.find("Mesh Body")
    if body_idx < 0:
        m_any = re.search(r"(?m)^\s*Mesh\s+[A-Za-z0-9_]+\s*\{", txt)
        if not m_any:
            raise ValueError(f"No Mesh block found in {path}")
        body_idx = m_any.start()
    sub = txt[body_idx:]
    m = re.search(r"Mesh\s+[A-Za-z0-9_]*\s*\{\s*(\d+)\s*;", sub)
    if not m:
        raise ValueError(f"Could not parse vertex count in {path}")
    n_verts = int(m.group(1))
    pos = m.end()

    verts: list[tuple[float, float, float]] = []
    for _ in range(n_verts):
        vm = _VEC3_RE.search(sub, pos)
        if not vm:
            break
        verts.append((float(vm.group(1)), float(vm.group(2)), float(vm.group(3))))
        pos = vm.end()

    fm = re.search(r";\s*(\d+)\s*;", sub[pos:])
    if not fm:
        raise ValueError(f"Could not parse face count in {path}")
    n_faces = int(fm.group(1))
    pos += fm.end()

    tris: list[tuple[int, int, int]] = []
    for _ in range(n_faces):
        ff = _FACE_RE.search(sub, pos)
        if not ff:
            break
        idx = [int(x) for x in ff.group(2).split(",") if x.strip()]
        for k in range(1, len(idx) - 1):
            tris.append((idx[0], idx[k], idx[k + 1]))
        pos = ff.end()

    skin_bones: list[str] = []
    offset_matrices: list[Mat4] = []
    vertex_weights: list[list[tuple[int, float]]] = [[] for _ in range(len(verts))]

    for swm in _SKIN_RE.finditer(sub):
        bone = swm.group(1)
        cnt = int(swm.group(2))
        if cnt == 0:
            continue
        parts = [s.strip() for s in swm.group(3).split(";") if s.strip()]
        if len(parts) < 3:
            continue
        indices = [int(x) for x in parts[0].split(",") if x.strip()]
        weights = [float(x) for x in parts[1].split(",") if x.strip()]
        mat_vals = [float(x) for x in parts[2].split(",") if x.strip()]
        if len(mat_vals) < 16:
            continue
        slot = len(skin_bones)
        skin_bones.append(bone)
        offset_matrices.append(mat4_from_xfile_row_major(mat_vals[:16]))
        for vi, w in zip(indices, weights):
            if 0 <= vi < len(verts) and w > 1e-5:
                vertex_weights[vi].append((slot, w))

    # Normalize per-vertex weights
    for vi, vw in enumerate(vertex_weights):
        total = sum(w for _, w in vw)
        if total > 1e-5 and abs(total - 1.0) > 1e-4:
            vertex_weights[vi] = [(bi, w / total) for bi, w in vw]

    uvs: list[tuple[float, float]] = []
    tc_m = re.search(r"MeshTextureCoords\s+[A-Za-z0-9_]*\s*\{\s*(\d+)\s*;", sub)
    if tc_m:
        n_uv = int(tc_m.group(1))
        upos = tc_m.end()
        for _ in range(n_uv):
            uvm = _VEC2_RE.search(sub, upos)
            if not uvm:
                break
            # DirectX .x V=0 is top; flip to OpenGL/Three.js V=1 top
            uvs.append((float(uvm.group(1)), 1.0 - float(uvm.group(2))))
            upos = uvm.end()
    if len(uvs) != len(verts):
        uvs = [(0.0, 0.0)] * len(verts)

    return SkinnedBodyMesh(
        name=path.stem,
        vertices=verts,
        uvs=uvs,
        triangles=tris,
        skin_bones=skin_bones,
        offset_matrices=offset_matrices,
        vertex_weights=vertex_weights,
    )


def load_body_mesh(body: str = "male", cfg: StudioConfig | None = None) -> SkinnedBodyMesh | None:
    """Load cached MaleBody.x or FemaleBody.x from the Project Zomboid Steam install."""
    key = "female" if (body or "").strip().lower().startswith("f") else "male"
    if key in _MESH_CACHE:
        return _MESH_CACHE[key]

    cfg = cfg or discover_config()
    if not cfg.vanilla_models_dir:
        return None
    filename = "FemaleBody.x" if key == "female" else "MaleBody.x"
    cand = cfg.vanilla_models_dir / "Skinned" / filename
    if not cand.is_file():
        return None

    mesh = parse_skinned_body_mesh(cand)
    _MESH_CACHE[key] = mesh
    return mesh
