"""Auto-Rig Detector & World-Space Delta Retargeter (Mixamo / glTF / UE / BVH -> PZ Build 42 Bip01).

Retargets in aligned character world space using exact orthogonal basis conjugation:
    R_delta_pz(t) = M * (R_src_world(t) * R_src_rest_world^T) * M^T
    R_pz_world(t) = R_delta_pz(t) * R_pz_rest_world
where M maps (src_left, src_up, src_forward) -> PZ (+X=left, +Y=up, -Z=forward).
Because M is orthogonal, det(M * R * M^T) = +1 ALWAYS — cleanly handling both right-handed
sources (Mixamo, glTF, BVH) and left-handed sources (direct Bip01) with zero inverted arms/yaw.
"""

from __future__ import annotations

import math
from pathlib import Path
import re
from typing import Any

from .composer import compose_clip
from .config import StudioConfig, discover_config, resolve_clip_path
from .importers import SourceAnimation, load_source_animation
from .math3d import (
    Mat3,
    Quat,
    Vec3,
    QUAT_ID,
    VEC3_ONE,
    mat3_to_q,
    mat4_from_trs,
    mat4_mul,
    mat4_to_trs,
    q_conj,
    q_from_axis_angle,
    q_mul,
    q_norm,
    q_rot_vec,
    q_slerp,
    q_to_mat3,
    v_add,
    v_cross,
    v_dot,
    v_len,
    v_norm,
    v_scale,
    v_sub,
)
from .pz_engine_validator import validate_x_files_with_pz_jassimp
from .skeleton import compute_world_pose, inspect_clip
from .xformat import BoneTrack, DEFAULT_TICKS_PER_SECOND, XClip, enforce_hemisphere_continuity, parse_x_file, serialize_x_clip


def _mat3_transpose(m: Mat3) -> Mat3:
    return (
        (m[0][0], m[1][0], m[2][0]),
        (m[0][1], m[1][1], m[2][1]),
        (m[0][2], m[1][2], m[2][2]),
    )


def _mat3_mul(a: Mat3, b: Mat3) -> Mat3:
    return tuple(
        tuple(
            a[r][0] * b[0][c] + a[r][1] * b[1][c] + a[r][2] * b[2][c]
            for c in range(3)
        )
        for r in range(3)
    )  # type: ignore[return-value]


def _mat3_mul_vec(m: Mat3, v: Vec3) -> Vec3:
    return (
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    )

# Canonical PZ Bip01 target bones in top-down hierarchy order
CORE_PZ_BONES: tuple[str, ...] = (
    "Bip01_Pelvis",
    "Bip01_Spine",
    "Bip01_Spine1",
    "Bip01_Neck",
    "Bip01_Head",
    "Bip01_L_Clavicle",
    "Bip01_L_UpperArm",
    "Bip01_L_Forearm",
    "Bip01_L_Hand",
    "Bip01_L_Finger0",
    "Bip01_L_Finger1",
    "Bip01_R_Clavicle",
    "Bip01_R_UpperArm",
    "Bip01_R_Forearm",
    "Bip01_R_Hand",
    "Bip01_R_Finger0",
    "Bip01_R_Finger1",
    "Bip01_L_Thigh",
    "Bip01_L_Calf",
    "Bip01_L_Foot",
    "Bip01_L_Toe0",
    "Bip01_R_Thigh",
    "Bip01_R_Calf",
    "Bip01_R_Foot",
    "Bip01_R_Toe0",
)

# Built-in rig profiles: canonical_normalized_source_name -> PZ Bip01 bone name
RIG_PROFILES: dict[str, dict[str, str]] = {
    "mixamo": {
        "hips": "Bip01_Pelvis",
        "spine": "Bip01_Spine",
        "spine1": "Bip01_Spine1",
        "spine2": "Bip01_Spine1",
        "neck": "Bip01_Neck",
        "head": "Bip01_Head",
        "leftshoulder": "Bip01_L_Clavicle",
        "leftarm": "Bip01_L_UpperArm",
        "leftforearm": "Bip01_L_Forearm",
        "lefthand": "Bip01_L_Hand",
        "lefthandthumb1": "Bip01_L_Finger0",
        "lefthandindex1": "Bip01_L_Finger1",
        "lefthandmiddle1": "Bip01_L_Finger1",
        "rightshoulder": "Bip01_R_Clavicle",
        "rightarm": "Bip01_R_UpperArm",
        "rightforearm": "Bip01_R_Forearm",
        "righthand": "Bip01_R_Hand",
        "righthandthumb1": "Bip01_R_Finger0",
        "righthandindex1": "Bip01_R_Finger1",
        "righthandmiddle1": "Bip01_R_Finger1",
        "leftupleg": "Bip01_L_Thigh",
        "leftleg": "Bip01_L_Calf",
        "leftfoot": "Bip01_L_Foot",
        "lefttoebase": "Bip01_L_Toe0",
        "rightupleg": "Bip01_R_Thigh",
        "rightleg": "Bip01_R_Calf",
        "rightfoot": "Bip01_R_Foot",
        "righttoebase": "Bip01_R_Toe0",
    },
    "unity_vrm": {
        "hips": "Bip01_Pelvis",
        "spine": "Bip01_Spine",
        "chest": "Bip01_Spine1",
        "upperchest": "Bip01_Spine1",
        "neck": "Bip01_Neck",
        "head": "Bip01_Head",
        "leftshoulder": "Bip01_L_Clavicle",
        "leftupperarm": "Bip01_L_UpperArm",
        "leftlowerarm": "Bip01_L_Forearm",
        "lefthand": "Bip01_L_Hand",
        "leftthumbproximal": "Bip01_L_Finger0",
        "leftindexproximal": "Bip01_L_Finger1",
        "leftmiddleproximal": "Bip01_L_Finger1",
        "rightshoulder": "Bip01_R_Clavicle",
        "rightupperarm": "Bip01_R_UpperArm",
        "rightlowerarm": "Bip01_R_Forearm",
        "righthand": "Bip01_R_Hand",
        "rightthumbproximal": "Bip01_R_Finger0",
        "rightindexproximal": "Bip01_R_Finger1",
        "rightmiddleproximal": "Bip01_R_Finger1",
        "leftupperleg": "Bip01_L_Thigh",
        "leftlowerleg": "Bip01_L_Calf",
        "leftfoot": "Bip01_L_Foot",
        "lefttoes": "Bip01_L_Toe0",
        "rightupperleg": "Bip01_R_Thigh",
        "rightlowerleg": "Bip01_R_Calf",
        "rightfoot": "Bip01_R_Foot",
        "righttoes": "Bip01_R_Toe0",
    },
    "unreal": {
        "pelvis": "Bip01_Pelvis",
        "spine01": "Bip01_Spine",
        "spine02": "Bip01_Spine1",
        "spine03": "Bip01_Spine1",
        "neck01": "Bip01_Neck",
        "head": "Bip01_Head",
        "claviclel": "Bip01_L_Clavicle",
        "upperarml": "Bip01_L_UpperArm",
        "lowerarml": "Bip01_L_Forearm",
        "handl": "Bip01_L_Hand",
        "thumb01l": "Bip01_L_Finger0",
        "index01l": "Bip01_L_Finger1",
        "middle01l": "Bip01_L_Finger1",
        "clavicler": "Bip01_R_Clavicle",
        "upperarmr": "Bip01_R_UpperArm",
        "lowerarmr": "Bip01_R_Forearm",
        "handr": "Bip01_R_Hand",
        "thumb01r": "Bip01_R_Finger0",
        "index01r": "Bip01_R_Finger1",
        "middle01r": "Bip01_R_Finger1",
        "thighl": "Bip01_L_Thigh",
        "calfl": "Bip01_L_Calf",
        "footl": "Bip01_L_Foot",
        "balll": "Bip01_L_Toe0",
        "thighr": "Bip01_R_Thigh",
        "calfr": "Bip01_R_Calf",
        "footr": "Bip01_R_Foot",
        "ballr": "Bip01_R_Toe0",
    },
    "bvh_cmu": {
        "hip": "Bip01_Pelvis",
        "hips": "Bip01_Pelvis",
        "abdomen": "Bip01_Spine",
        "lowerback": "Bip01_Spine",
        "chest": "Bip01_Spine1",
        "upperback": "Bip01_Spine1",
        "neck": "Bip01_Neck",
        "head": "Bip01_Head",
        "lcollar": "Bip01_L_Clavicle",
        "lshldr": "Bip01_L_UpperArm",
        "lshoulder": "Bip01_L_UpperArm",
        "lforearm": "Bip01_L_Forearm",
        "lhand": "Bip01_L_Hand",
        "lthumb": "Bip01_L_Finger0",
        "lindex": "Bip01_L_Finger1",
        "rcollar": "Bip01_R_Clavicle",
        "rshldr": "Bip01_R_UpperArm",
        "rshoulder": "Bip01_R_UpperArm",
        "rforearm": "Bip01_R_Forearm",
        "rhand": "Bip01_R_Hand",
        "rthumb": "Bip01_R_Finger0",
        "rindex": "Bip01_R_Finger1",
        "lthigh": "Bip01_L_Thigh",
        "lshin": "Bip01_L_Calf",
        "lfoot": "Bip01_L_Foot",
        "ltoe": "Bip01_L_Toe0",
        "rthigh": "Bip01_R_Thigh",
        "rshin": "Bip01_R_Calf",
        "rfoot": "Bip01_R_Foot",
        "rtoe": "Bip01_R_Toe0",
    },
    "pz_bip01": {
        "bip01pelvis": "Bip01_Pelvis",
        "bip01spine": "Bip01_Spine",
        "bip01spine1": "Bip01_Spine1",
        "bip01neck": "Bip01_Neck",
        "bip01head": "Bip01_Head",
        "bip01lclavicle": "Bip01_L_Clavicle",
        "bip01lupperarm": "Bip01_L_UpperArm",
        "bip01lforearm": "Bip01_L_Forearm",
        "bip01lhand": "Bip01_L_Hand",
        "bip01lfinger0": "Bip01_L_Finger0",
        "bip01lfinger1": "Bip01_L_Finger1",
        "bip01rclavicle": "Bip01_R_Clavicle",
        "bip01rupperarm": "Bip01_R_UpperArm",
        "bip01rforearm": "Bip01_R_Forearm",
        "bip01rhand": "Bip01_R_Hand",
        "bip01rfinger0": "Bip01_R_Finger0",
        "bip01rfinger1": "Bip01_R_Finger1",
        "bip01lthigh": "Bip01_L_Thigh",
        "bip01lcalf": "Bip01_L_Calf",
        "bip01lfoot": "Bip01_L_Foot",
        "bip01ltoe0": "Bip01_L_Toe0",
        "bip01rthigh": "Bip01_R_Thigh",
        "bip01rcalf": "Bip01_R_Calf",
        "bip01rfoot": "Bip01_R_Foot",
        "bip01rtoe0": "Bip01_R_Toe0",
    },
}

_PREFIX_RE = re.compile(
    r"^(?:mixamorig\d*:|mixamorig\d*_|armature[|.:/]|character\d+_|valvebiped\.|root[|.:/]|skeleton[|.:/]|def-|org-|j_bip_[clr]_)",
    re.IGNORECASE,
)


def normalize_bone_key(name: str) -> str:
    s = name.strip()
    # Strip trailing namespaces before colon if not Mixamo (e.g. "Avatar:Hips")
    if ":" in s:
        s = s.split(":", 1)[1]
    s = _PREFIX_RE.sub("", s)
    s = re.sub(r"[^a-zA-Z0-9]+", "", s).lower()
    return s


def detect_rig_and_map(
    src: SourceAnimation,
    rig_profile: str = "auto",
    bone_map_overrides: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Detect source rig profile and build PZ_bone -> list[source_bone] mapping (supports finger collapse)."""
    best_profile = "mixamo"
    best_score = -1

    profiles_to_check = (
        [rig_profile.lower()]
        if (rig_profile and rig_profile.lower() in RIG_PROFILES)
        else list(RIG_PROFILES.keys())
    )

    norm_to_nodes: dict[str, list[str]] = {}
    for n in src.node_order:
        k = normalize_bone_key(n)
        if k:
            norm_to_nodes.setdefault(k, []).append(n)

    for prof in profiles_to_check:
        pmap = RIG_PROFILES[prof]
        matched_pz: set[str] = set()
        for src_k, pz_b in pmap.items():
            if src_k in norm_to_nodes:
                matched_pz.add(pz_b)
        score = len(matched_pz)
        if prof == "pz_bip01" and score >= 12:
            score += 5
        if score > best_score:
            best_score = score
            best_profile = prof

    # Build source_bone -> pz_bone using best profile + fallback across all profiles
    src_to_pz: dict[str, str] = {}
    pz_to_srcs: dict[str, list[str]] = {}

    def _assign(src_node: str, pz_bone: str) -> None:
        if src_node in src_to_pz:
            return
        # Allow multiple source bones ONLY for finger curl averaging or spine collapse
        if pz_bone in pz_to_srcs and pz_bone not in (
            "Bip01_L_Finger1",
            "Bip01_R_Finger1",
            "Bip01_Spine1",
        ):
            return
        src_to_pz[src_node] = pz_bone
        pz_to_srcs.setdefault(pz_bone, []).append(src_node)

    # First pass: exact best profile
    for n in src.node_order:
        k = normalize_bone_key(n)
        pz_b = RIG_PROFILES[best_profile].get(k)
        if pz_b:
            _assign(n, pz_b)

    # Second pass: fallback across all profiles for any missing PZ bones
    for n in src.node_order:
        if n in src_to_pz:
            continue
        k = normalize_bone_key(n)
        for prof, pmap in RIG_PROFILES.items():
            if prof == best_profile:
                continue
            pz_b = pmap.get(k)
            if pz_b and pz_b not in pz_to_srcs:
                _assign(n, pz_b)
                break

    # Apply explicit user overrides (either {src_bone: pz_bone} or {pz_bone: src_bone})
    if bone_map_overrides:
        valid_pz = set(CORE_PZ_BONES)
        for k, v in bone_map_overrides.items():
            if not k or not v:
                continue
            if v in valid_pz and k in src.nodes:
                src_b, pz_b = k, v
            elif k in valid_pz and v in src.nodes:
                pz_b, src_b = k, v
            else:
                continue
            # Remove previous binding for this PZ bone
            for old_s in pz_to_srcs.pop(pz_b, []):
                src_to_pz.pop(old_s, None)
            src_to_pz[src_b] = pz_b
            pz_to_srcs[pz_b] = [src_b]

    # For Spine1, keep the highest (most-chest-like) single spine bone so rotations don't double-average
    if "Bip01_Spine1" in pz_to_srcs and len(pz_to_srcs["Bip01_Spine1"]) > 1:
        pz_to_srcs["Bip01_Spine1"] = [pz_to_srcs["Bip01_Spine1"][-1]]

    mapped_src = {s for lst in pz_to_srcs.values() for s in lst}
    unmapped_src = [n for n in src.node_order if n not in mapped_src and n in src.tracks]
    missing_pz = [b for b in CORE_PZ_BONES if b not in pz_to_srcs]

    return {
        "detected_rig": best_profile,
        "pz_to_srcs": pz_to_srcs,
        "mapped_bones": {pz: lst[0] for pz, lst in pz_to_srcs.items()},
        "mapped_count": len(pz_to_srcs),
        "total_core_pz_bones": len(CORE_PZ_BONES),
        "unmapped_animated_source_bones": unmapped_src,
        "missing_pz_bones": missing_pz,
    }


def _compute_source_world_pose(
    src: SourceAnimation,
    t_sec: float | None = None,
) -> tuple[dict[str, Vec3], dict[str, Quat]]:
    world_mats: dict[str, Any] = {}
    positions: dict[str, Vec3] = {}
    rotations: dict[str, Quat] = {}
    for n in src.node_order:
        node = src.nodes[n]
        if t_sec is None:
            local_m = node.rest_matrix
        else:
            pos, rot, scl = src.sample_local_trs(n, t_sec)
            local_m = mat4_from_trs(pos, rot, scl)
        wm = mat4_mul(world_mats[node.parent], local_m) if (node.parent and node.parent in world_mats) else local_m
        world_mats[n] = wm
        wp, wq, _ = mat4_to_trs(wm)
        positions[n] = wp
        rotations[n] = q_norm(wq)
    return positions, rotations


def _snap_axis(v: Vec3) -> tuple[str, Vec3]:
    ax, ay, az = abs(v[0]), abs(v[1]), abs(v[2])
    if ay >= ax and ay >= az:
        return ("+Y", (0.0, 1.0, 0.0)) if v[1] >= 0 else ("-Y", (0.0, -1.0, 0.0))
    if az >= ax and az >= ay:
        return ("+Z", (0.0, 0.0, 1.0)) if v[2] >= 0 else ("-Z", (0.0, 0.0, -1.0))
    return ("+X", (1.0, 0.0, 0.0)) if v[0] >= 0 else ("-X", (-1.0, 0.0, 0.0))


def _axis_vec(label: str) -> Vec3:
    table = {
        "+X": (1.0, 0.0, 0.0),
        "X": (1.0, 0.0, 0.0),
        "-X": (-1.0, 0.0, 0.0),
        "+Y": (0.0, 1.0, 0.0),
        "Y": (0.0, 1.0, 0.0),
        "-Y": (0.0, -1.0, 0.0),
        "+Z": (0.0, 0.0, 1.0),
        "Z": (0.0, 0.0, 1.0),
        "-Z": (0.0, 0.0, -1.0),
    }
    return table.get(label.strip().upper(), (0.0, 1.0, 0.0))


def detect_source_axes(
    rest_pos: dict[str, Vec3],
    pz_to_srcs: dict[str, list[str]],
    source_up: str = "auto",
    source_forward: str = "auto",
) -> dict[str, Any]:
    """Detect source (left, up, forward) orthogonal basis and build M mapping source -> PZ (+X=left, +Y=up, -Z=fwd)."""

    def _p(pz_b: str) -> Vec3 | None:
        lst = pz_to_srcs.get(pz_b)
        return rest_pos.get(lst[0]) if lst else None

    hips = _p("Bip01_Pelvis")
    head = _p("Bip01_Head") or _p("Bip01_Neck") or _p("Bip01_Spine1")
    l_arm = _p("Bip01_L_UpperArm") or _p("Bip01_L_Thigh")
    r_arm = _p("Bip01_R_UpperArm") or _p("Bip01_R_Thigh")
    l_foot = _p("Bip01_L_Foot")
    l_toe = _p("Bip01_L_Toe0")

    # 1. Up axis
    if source_up and source_up.lower() != "auto":
        up_label = source_up.strip().upper()
        if not up_label.startswith(("+", "-")):
            up_label = "+" + up_label
        up_vec = _axis_vec(up_label)
    elif hips and head and v_len(v_sub(head, hips)) > 1e-4:
        up_label, up_vec = _snap_axis(v_sub(head, hips))
    else:
        up_label, up_vec = "+Y", (0.0, 1.0, 0.0)

    # 2. Left axis
    if l_arm and r_arm and v_len(v_sub(l_arm, r_arm)) > 1e-4:
        # Project out up component
        raw_l = v_sub(l_arm, r_arm)
        raw_l = v_sub(raw_l, v_scale(up_vec, v_dot(raw_l, up_vec)))
        left_label, left_vec = _snap_axis(raw_l)
    else:
        left_label, left_vec = "+X", (1.0, 0.0, 0.0)

    # 3. Forward axis
    if source_forward and source_forward.lower() != "auto":
        fwd_label = source_forward.strip().upper()
        if not fwd_label.startswith(("+", "-")):
            fwd_label = "+" + fwd_label
        fwd_vec = _axis_vec(fwd_label)
    elif l_foot and l_toe and v_len(v_sub(l_toe, l_foot)) > 1e-4:
        raw_f = v_sub(l_toe, l_foot)
        raw_f = v_sub(raw_f, v_scale(up_vec, v_dot(raw_f, up_vec)))
        if v_len(raw_f) > 1e-4:
            fwd_label, fwd_vec = _snap_axis(raw_f)
        else:
            fwd_label, fwd_vec = _snap_axis(v_cross(left_vec, up_vec))
    else:
        # Standard right-handed humanoid: left x up = forward (+X x +Y = +Z)
        fwd_label, fwd_vec = _snap_axis(v_cross(left_vec, up_vec))

    # Ensure orthogonality (if user overrode forward equal to left/up)
    if abs(v_dot(fwd_vec, up_vec)) > 0.5:
        fwd_label, fwd_vec = _snap_axis(v_cross(left_vec, up_vec))
    if abs(v_dot(left_vec, fwd_vec)) > 0.5:
        left_label, left_vec = _snap_axis(v_cross(up_vec, fwd_vec))

    # Build 3x3 orthogonal matrix M where:
    #   M * left_vec = (+1, 0, 0)  [PZ +X = left]
    #   M * up_vec   = (0, +1, 0)  [PZ +Y = up]
    #   M * fwd_vec  = (0, 0, -1)  [PZ -Z = forward]
    # Therefore rows of M are [left_vec, up_vec, -fwd_vec]!
    neg_fwd = (-fwd_vec[0], -fwd_vec[1], -fwd_vec[2])
    M: Mat3 = (left_vec, up_vec, neg_fwd)

    # Compute hips height above lowest foot in source units along up_vec
    src_hips_h = 1.0
    if hips:
        foot_ys = [v_dot(rest_pos[n], up_vec) for pz_b in ("Bip01_L_Foot", "Bip01_R_Foot", "Bip01_L_Toe0", "Bip01_R_Toe0") for n in pz_to_srcs.get(pz_b, []) if n in rest_pos]
        min_foot = min(foot_ys) if foot_ys else 0.0
        h = v_dot(hips, up_vec) - min_foot
        if h > 1e-3:
            src_hips_h = h
        elif abs(v_dot(hips, up_vec)) > 1e-3:
            src_hips_h = abs(v_dot(hips, up_vec))

    return {
        "source_up": up_label,
        "source_left": left_label,
        "source_forward": fwd_label,
        "basis_matrix": M,
        "source_hips_height": round(src_hips_h, 4),
    }


def inspect_3d_animation(
    path: str | Path,
    take_index: int = 0,
    rig_profile: str = "auto",
    source_up: str = "auto",
    source_forward: str = "auto",
    bone_map_overrides: dict[str, str] | None = None,
    cfg: StudioConfig | None = None,
) -> dict[str, Any]:
    src = load_source_animation(path, take_index=take_index, cfg=cfg)
    mapping = detect_rig_and_map(src, rig_profile=rig_profile, bone_map_overrides=bone_map_overrides)
    rest_pos, _ = _compute_source_world_pose(src, t_sec=None)
    axes = detect_source_axes(
        rest_pos,
        mapping["pz_to_srcs"],
        source_up=source_up,
        source_forward=source_forward,
    )
    return {
        "ok": True,
        "source_path": str(src.source_path or path),
        "name": src.name,
        "format": src.format,
        "duration_sec": round(src.duration_sec, 4),
        "fps": round(src.fps, 2),
        "take_index": src.take_index,
        "takes": [
            {
                "index": tk.index,
                "name": tk.name,
                "duration_sec": round(tk.duration_sec, 4),
                "fps": round(tk.fps, 2),
                "channel_count": tk.channel_count,
            }
            for tk in src.takes
        ],
        "detected_rig": mapping["detected_rig"],
        "mapped_count": mapping["mapped_count"],
        "total_core_pz_bones": mapping["total_core_pz_bones"],
        "mapped_bones": mapping["mapped_bones"],
        "unmapped_animated_source_bones": mapping["unmapped_animated_source_bones"][:30],
        "missing_pz_bones": mapping["missing_pz_bones"],
        "source_bones": src.node_order,
        "detected_axes": {
            "up": axes["source_up"],
            "left": axes["source_left"],
            "forward": axes["source_forward"],
            "source_hips_height": axes["source_hips_height"],
        },
    }


def retarget_to_pz_clip(
    source_path: str | Path,
    clip_name: str | None = None,
    take_index: int = 0,
    rig_profile: str = "auto",
    source_up: str = "auto",
    source_forward: str = "auto",
    arm_rest_roll_deg: float = 0.0,
    root_scale: float | None = None,
    in_place: bool = True,
    ground_feet: bool = True,
    make_loop: bool = False,
    loop_blend_fraction: float = 0.12,
    trim_start_sec: float = 0.0,
    trim_end_sec: float | None = None,
    speed_scale: float = 1.0,
    fps: float = 30.0,
    mirror: bool = False,
    root_yaw_deg: float = 0.0,
    bone_map_overrides: dict[str, str] | None = None,
    output_path: str | Path | None = None,
    validate_jassimp: bool = True,
    cfg: StudioConfig | None = None,
) -> dict[str, Any]:
    """Decode a 3D humanoid animation (.fbx/.glb/.gltf/.bvh), retarget to PZ Bip01, post-process, and save .x."""
    cfg = cfg or discover_config()
    src = load_source_animation(source_path, take_index=take_index, cfg=cfg)
    mapping = detect_rig_and_map(src, rig_profile=rig_profile, bone_map_overrides=bone_map_overrides)
    pz_to_srcs: dict[str, list[str]] = mapping["pz_to_srcs"]
    if mapping["mapped_count"] == 0:
        raise ValueError(
            f"Could not map any humanoid bones from '{Path(source_path).name}' (rig={mapping['detected_rig']}). "
            "Provide bone_map_overrides or check skeleton naming."
        )

    # Load canonical PZ Bip01 rest template from Bob_Idle.x
    bob_idle_path = resolve_clip_path("Bob_Idle", cfg=cfg)
    template = parse_x_file(bob_idle_path)
    pz_rest = compute_world_pose(template, 0.0)
    pz_pelvis_rest = pz_rest.positions.get("Bip01_Pelvis", (0.0, 0.505, 0.0))

    # Compute source rest pose and orthogonal basis alignment M
    src_rest_pos, src_rest_rot = _compute_source_world_pose(src, t_sec=None)
    axes = detect_source_axes(
        src_rest_pos,
        pz_to_srcs,
        source_up=source_up,
        source_forward=source_forward,
    )
    M: Mat3 = axes["basis_matrix"]
    Mt: Mat3 = _mat3_transpose(M)
    src_rest_mats_T: dict[str, Mat3] = {
        n: _mat3_transpose(q_to_mat3(q)) for n, q in src_rest_rot.items()
    }

    # Auto root scale: normalize source hips height to PZ Bip01_Pelvis height (~0.505)
    src_hips_h = float(axes["source_hips_height"]) or 1.0
    scale = float(root_scale) if (root_scale is not None and float(root_scale) > 0.0) else (pz_pelvis_rest[1] / src_hips_h)

    # Time range & sampling grid
    t0 = max(0.0, float(trim_start_sec or 0.0))
    t1 = float(trim_end_sec) if (trim_end_sec is not None and float(trim_end_sec) > t0) else src.duration_sec
    if t1 <= t0:
        t1 = max(t0 + 1.0 / max(1.0, fps), src.duration_sec)
    spd = max(0.05, float(speed_scale or 1.0))
    out_dur = max(1.0 / max(1.0, fps), (t1 - t0) / spd)
    out_fps = max(5.0, min(60.0, float(fps or 30.0)))
    n_frames = max(2, int(round(out_dur * out_fps)) + 1)
    tps = DEFAULT_TICKS_PER_SECOND

    # Optional arm rest-pose calibration (e.g. Mixamo T-pose -> Bob_Idle A-pose offset)
    arm_cal_l = q_from_axis_angle((0.0, 0.0, 1.0), math.radians(float(arm_rest_roll_deg or 0.0)))
    arm_cal_r = q_from_axis_angle((0.0, 0.0, 1.0), math.radians(-float(arm_rest_roll_deg or 0.0)))
    yaw_q = q_from_axis_angle((0.0, 1.0, 0.0), math.radians(float(root_yaw_deg or 0.0))) if abs(root_yaw_deg) > 1e-4 else QUAT_ID

    stem_clean = re.sub(r"[^A-Za-z0-9_]+", "_", (clip_name or Path(source_path).stem)).strip("_") or "Imported_Anim"
    out_clip = template.clone(new_name=stem_clean)
    out_clip.ticks_per_second = tps
    out_clip.tracks = {b: BoneTrack(bone=b) for b in out_clip.frame_order}

    hips_src_node = pz_to_srcs.get("Bip01_Pelvis", [None])[0]
    hips_src_rest = src_rest_pos.get(hips_src_node, (0.0, 0.0, 0.0)) if hips_src_node else (0.0, 0.0, 0.0)

    # Pre-cache PZ rest local TRS for every bone
    pz_rest_local: dict[str, tuple[Vec3, Quat, Vec3]] = {
        b: out_clip.frames[b].rest_trs for b in out_clip.frame_order
    }

    for fi in range(n_frames):
        u = fi / float(max(1, n_frames - 1))
        src_t = t0 + u * (t1 - t0)
        tick = int(round(u * out_dur * tps))

        src_pos, src_rot = _compute_source_world_pose(src, t_sec=src_t)
        pz_world_q: dict[str, Quat] = {}

        for b in out_clip.frame_order:
            node = out_clip.frames[b]
            rest_t, rest_q, rest_s = pz_rest_local[b]
            parent_wq = pz_world_q.get(node.parent, QUAT_ID) if node.parent else QUAT_ID

            mapped_srcs = pz_to_srcs.get(b)
            if mapped_srcs:
                # Compute world-space rotation delta(s) in PZ space via orthogonal conjugation
                deltas: list[Quat] = []
                for sn in mapped_srcs:
                    if sn in src_rot and sn in src_rest_mats_T:
                        r_src = q_to_mat3(src_rot[sn])
                        r_delta_src = _mat3_mul(r_src, src_rest_mats_T[sn])
                        r_delta_pz = _mat3_mul(_mat3_mul(M, r_delta_src), Mt)
                        deltas.append(q_norm(mat3_to_q(r_delta_pz)))
                if deltas:
                    q_delta = deltas[0]
                    for extra in deltas[1:]:
                        q_delta = q_slerp(q_delta, extra, 0.5)
                    if abs(arm_rest_roll_deg) > 1e-4:
                        if b == "Bip01_L_UpperArm":
                            q_delta = q_mul(q_delta, arm_cal_l)
                        elif b == "Bip01_R_UpperArm":
                            q_delta = q_mul(q_delta, arm_cal_r)
                    if yaw_q != QUAT_ID:
                        q_delta = q_mul(yaw_q, q_delta)
                    wq = q_norm(q_mul(q_delta, pz_rest.rotations.get(b, QUAT_ID)))
                else:
                    wq = q_norm(q_mul(parent_wq, rest_q))
            else:
                wq = q_norm(q_mul(parent_wq, rest_q))

            pz_world_q[b] = wq
            local_q = q_norm(q_mul(q_conj(parent_wq), wq))

            # Position: only animate Bip01_Pelvis displacement (scaled from source hips);
            # keep exact PZ Bip01 bone lengths on all child bones!
            if b == "Bip01_Pelvis" and hips_src_node and hips_src_node in src_pos:
                raw_disp = v_sub(src_pos[hips_src_node], hips_src_rest)
                pz_disp = v_scale(_mat3_mul_vec(M, raw_disp), scale)
                if yaw_q != QUAT_ID:
                    pz_disp = q_rot_vec(yaw_q, pz_disp)
                pelvis_pos = v_add(rest_t, pz_disp)
                out_clip.tracks[b].positions.append((tick, pelvis_pos))
            else:
                out_clip.tracks[b].positions.append((tick, rest_t))

            out_clip.tracks[b].rotations.append((tick, local_q))
            out_clip.tracks[b].scales.append((tick, rest_s))

    # Post-processing chain reusing composer.py
    if mirror or in_place or ground_feet or make_loop:
        out_clip = compose_clip(
            base_clip=out_clip,
            clip_name=stem_clean,
            fps=out_fps,
            mirror=mirror,
            zero_root_xy=in_place,
            ground_feet=ground_feet,
            make_loop=make_loop,
            loop_blend_fraction=float(loop_blend_fraction or 0.12),
            cfg=cfg,
        )
    else:
        enforce_hemisphere_continuity(out_clip)

    # Write .x file
    if output_path is not None:
        out_file = Path(output_path).expanduser().resolve()
    else:
        imports_dir = cfg.preview_dir / "imports"
        imports_dir.mkdir(parents=True, exist_ok=True)
        out_file = imports_dir / f"{stem_clean}.x"
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_clip.name = out_file.stem
    out_file.write_text(serialize_x_clip(out_clip), encoding="utf-8")
    out_clip.source_path = out_file

    analysis = inspect_clip(out_clip)
    jassimp_res: dict[str, Any] | None = None
    if validate_jassimp:
        try:
            jassimp_res = validate_x_files_with_pz_jassimp([out_file], cfg=cfg)
        except Exception as exc:
            jassimp_res = {"ok": False, "error": str(exc)}

    return {
        "ok": True,
        "clip_name": out_clip.name,
        "output_path": str(out_file),
        "source_path": str(src.source_path or source_path),
        "format": src.format,
        "duration_sec": round(out_clip.duration_sec, 4),
        "fps": out_fps,
        "frame_count": n_frames,
        "detected_rig": mapping["detected_rig"],
        "mapped_count": mapping["mapped_count"],
        "total_core_pz_bones": mapping["total_core_pz_bones"],
        "mapped_bones": mapping["mapped_bones"],
        "missing_pz_bones": mapping["missing_pz_bones"],
        "detected_axes": {
            "up": axes["source_up"],
            "left": axes["source_left"],
            "forward": axes["source_forward"],
            "source_hips_height": axes["source_hips_height"],
            "applied_scale": round(scale, 5),
        },
        "analysis": analysis,
        "jassimp": jassimp_res,
    }
