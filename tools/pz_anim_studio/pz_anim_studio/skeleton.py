"""Forward kinematics, semantic bone masks, mirror mapping, clip analysis, and 2-actor alignment."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import math
from typing import Any

from .config import StudioConfig, discover_config
from .math3d import (
    Mat4,
    Quat,
    Vec3,
    mat4_from_trs,
    mat4_mul,
    mat4_to_trs,
    q_angle_deg,
    q_conj,
    q_from_axis_angle,
    q_mul,
    q_rot_vec,
    v_add,
    v_dist,
    v_len,
    v_sub,
)
from .xformat import XClip, parse_x_file

# Canonical Project Zomboid Bob/Kate semantic bone masks
BONE_GROUPS: dict[str, tuple[str, ...]] = {
    "root": ("Dummy01", "Bip01", "Bip01_Pelvis", "Translation_Data"),
    "torso": ("Bip01_Spine", "Bip01_Spine1"),
    "head": ("Bip01_Neck", "Bip01_Head", "Bip01_HeadNub"),
    "left_arm": (
        "Bip01_L_Clavicle", "Bip01_L_UpperArm", "Bip01_L_Forearm",
        "Bip01_L_Hand", "Bip01_L_Finger0", "Bip01_L_Finger0Nub",
        "Bip01_L_Finger1", "Bip01_L_Finger1Nub",
    ),
    "right_arm": (
        "Bip01_R_Clavicle", "Bip01_R_UpperArm", "Bip01_R_Forearm",
        "Bip01_R_Hand", "Bip01_R_Finger0", "Bip01_R_Finger0Nub",
        "Bip01_R_Finger1", "Bip01_R_Finger1Nub",
    ),
    "left_leg": (
        "Bip01_L_Thigh", "Bip01_L_Calf", "Bip01_L_Foot", "Bip01_L_Toe0", "Bip01_L_Toe0Nub",
    ),
    "right_leg": (
        "Bip01_R_Thigh", "Bip01_R_Calf", "Bip01_R_Foot", "Bip01_R_Toe0", "Bip01_R_Toe0Nub",
    ),
    "props": ("Bip01_Prop1", "Bip01_Prop2", "Bip01_BackPack"),
    "dress": (
        "Bip01_DressFront", "Bip01_DressFront02", "Bip01_DressFrontNub",
        "Bip01_DressBack", "Bip01_DressBack02", "Bip01_DressBackNub",
    ),
}

BONE_GROUP_ALIASES: dict[str, tuple[str, ...]] = {
    "full_body": tuple(b for g in BONE_GROUPS.values() for b in g),
    "upper_body": BONE_GROUPS["torso"] + BONE_GROUPS["head"] + BONE_GROUPS["left_arm"] + BONE_GROUPS["right_arm"] + BONE_GROUPS["props"],
    "lower_body": ("Bip01", "Bip01_Pelvis") + BONE_GROUPS["left_leg"] + BONE_GROUPS["right_leg"] + BONE_GROUPS["dress"],
    "both_arms": BONE_GROUPS["left_arm"] + BONE_GROUPS["right_arm"],
    "arms": BONE_GROUPS["left_arm"] + BONE_GROUPS["right_arm"],
    "both_legs": BONE_GROUPS["left_leg"] + BONE_GROUPS["right_leg"],
    "legs": BONE_GROUPS["left_leg"] + BONE_GROUPS["right_leg"],
    "upper_and_pelvis": ("Bip01_Pelvis",) + BONE_GROUPS["torso"] + BONE_GROUPS["head"] + BONE_GROUPS["left_arm"] + BONE_GROUPS["right_arm"] + BONE_GROUPS["props"],
}

# 2-bone IK limb chains: (upper_bone, mid_bone, end_bone, default_pole_world_dir)
IK_CHAINS: dict[str, tuple[str, str, str, Vec3]] = {
    "left_arm": ("Bip01_L_UpperArm", "Bip01_L_Forearm", "Bip01_L_Hand", (0.35, -0.2, -0.9)),
    "right_arm": ("Bip01_R_UpperArm", "Bip01_R_Forearm", "Bip01_R_Hand", (-0.35, -0.2, -0.9)),
    "left_leg": ("Bip01_L_Thigh", "Bip01_L_Calf", "Bip01_L_Foot", (0.15, 0.0, 1.0)),
    "right_leg": ("Bip01_R_Thigh", "Bip01_R_Calf", "Bip01_R_Foot", (-0.15, 0.0, 1.0)),
}

# Renderable skeleton segments (parent -> child, side tag, radius)
RENDER_SEGMENTS: tuple[tuple[str, str, str, float], ...] = (
    ("Bip01_Pelvis", "Bip01_Spine", "center", 0.055),
    ("Bip01_Spine", "Bip01_Spine1", "center", 0.068),
    ("Bip01_Spine1", "Bip01_Neck", "center", 0.062),
    ("Bip01_Neck", "Bip01_Head", "center", 0.036),
    ("Bip01_Head", "Bip01_HeadNub", "head", 0.072),
    ("Bip01_Spine1", "Bip01_L_UpperArm", "left", 0.036),
    ("Bip01_L_UpperArm", "Bip01_L_Forearm", "left", 0.034),
    ("Bip01_L_Forearm", "Bip01_L_Hand", "left", 0.028),
    ("Bip01_L_Hand", "Bip01_L_Finger1", "left", 0.022),
    ("Bip01_Spine1", "Bip01_R_UpperArm", "right", 0.036),
    ("Bip01_R_UpperArm", "Bip01_R_Forearm", "right", 0.034),
    ("Bip01_R_Forearm", "Bip01_R_Hand", "right", 0.028),
    ("Bip01_R_Hand", "Bip01_R_Finger1", "right", 0.022),
    ("Bip01_Pelvis", "Bip01_L_Thigh", "left", 0.044),
    ("Bip01_L_Thigh", "Bip01_L_Calf", "left", 0.042),
    ("Bip01_L_Calf", "Bip01_L_Foot", "left", 0.032),
    ("Bip01_L_Foot", "Bip01_L_Toe0", "left", 0.024),
    ("Bip01_Pelvis", "Bip01_R_Thigh", "right", 0.044),
    ("Bip01_R_Thigh", "Bip01_R_Calf", "right", 0.042),
    ("Bip01_R_Calf", "Bip01_R_Foot", "right", 0.032),
    ("Bip01_R_Foot", "Bip01_R_Toe0", "right", 0.024),
)

KEY_TELEMETRY_BONES = (
    "Bip01_Pelvis",
    "Bip01_Spine1",
    "Bip01_Head",
    "Bip01_HeadNub",
    "Bip01_L_UpperArm",
    "Bip01_L_Forearm",
    "Bip01_L_Hand",
    "Bip01_R_UpperArm",
    "Bip01_R_Forearm",
    "Bip01_R_Hand",
    "Bip01_L_Foot",
    "Bip01_R_Foot",
    "Bip01_Prop1",
    "Bip01_Prop2",
)

REST_FOOT_Y = 0.0653


def resolve_bone_mask(spec: str | list[str] | set[str], available_bones: list[str] | None = None) -> set[str]:
    """Expand a semantic group name or explicit bone list into a set of PZ bone names."""
    if isinstance(spec, str):
        items = [s.strip() for s in spec.split(",") if s.strip()]
    else:
        items = [str(s).strip() for s in spec if str(s).strip()]

    out: set[str] = set()
    for item in items:
        low = item.lower()
        if low in BONE_GROUPS:
            out.update(BONE_GROUPS[low])
        elif low in BONE_GROUP_ALIASES:
            out.update(BONE_GROUP_ALIASES[low])
        elif low == "all" and available_bones is not None:
            out.update(available_bones)
        else:
            out.add(item)
    if available_bones is not None:
        avail = set(available_bones)
        out = {b for b in out if b in avail}
    return out


def mirror_bone_name(bone: str) -> str:
    """Map left <-> right PZ bone names (and Prop1 <-> Prop2)."""
    if "_L_" in bone:
        return bone.replace("_L_", "_R_", 1)
    if "_R_" in bone:
        return bone.replace("_R_", "_L_", 1)
    if bone == "Bip01_Prop1":
        return "Bip01_Prop2"
    if bone == "Bip01_Prop2":
        return "Bip01_Prop1"
    return bone


@dataclass
class WorldPose:
    matrices: dict[str, Mat4]
    positions: dict[str, Vec3]
    rotations: dict[str, Quat]


def compute_rest_world_pose(clip: XClip) -> WorldPose:
    mats: dict[str, Mat4] = {}
    pos: dict[str, Vec3] = {}
    rots: dict[str, Quat] = {}
    for b in clip.frame_order:
        node = clip.frames[b]
        M = node.rest_matrix
        p = node.parent
        W = mat4_mul(mats[p], M) if (p and p in mats) else M
        mats[b] = W
        t, q, _ = mat4_to_trs(W)
        pos[b] = t
        rots[b] = q
    return WorldPose(matrices=mats, positions=pos, rotations=rots)


def compute_world_pose(clip: XClip, tick: float) -> WorldPose:
    mats: dict[str, Mat4] = {}
    pos: dict[str, Vec3] = {}
    rots: dict[str, Quat] = {}
    for b in clip.frame_order:
        t, q, s = clip.sample_local_trs(b, tick)
        M = mat4_from_trs(t, q, s)
        p = clip.frames[b].parent
        W = mat4_mul(mats[p], M) if (p and p in mats) else M
        mats[b] = W
        wt, wq, _ = mat4_to_trs(W)
        pos[b] = wt
        rots[b] = wq
    return WorldPose(matrices=mats, positions=pos, rotations=rots)


def compute_world_pose_from_locals(
    clip: XClip,
    local_trs: dict[str, tuple[Vec3, Quat, Vec3]],
) -> WorldPose:
    mats: dict[str, Mat4] = {}
    pos: dict[str, Vec3] = {}
    rots: dict[str, Quat] = {}
    for b in clip.frame_order:
        if b not in local_trs:
            continue
        t, q, s = local_trs[b]
        M = mat4_from_trs(t, q, s)
        p = clip.frames[b].parent
        W = mat4_mul(mats[p], M) if (p and p in mats) else M
        mats[b] = W
        wt, wq, _ = mat4_to_trs(W)
        pos[b] = wt
        rots[b] = wq
    return WorldPose(matrices=mats, positions=pos, rotations=rots)


def transform_pose(pose: WorldPose, offset: Vec3 = (0.0, 0.0, 0.0), yaw_deg: float = 0.0) -> WorldPose:
    """Apply a world-space actor placement (yaw around +Y then translate by offset)."""
    if offset == (0.0, 0.0, 0.0) and abs(yaw_deg) < 1e-6:
        return pose
    q_yaw = q_from_axis_angle((0.0, 1.0, 0.0), math.radians(yaw_deg))
    M_xform = mat4_from_trs(offset, q_yaw)
    mats: dict[str, Mat4] = {}
    pos: dict[str, Vec3] = {}
    rots: dict[str, Quat] = {}
    for b, W in pose.matrices.items():
        W2 = mat4_mul(M_xform, W)
        mats[b] = W2
        pos[b] = v_add(q_rot_vec(q_yaw, pose.positions[b]), offset)
        rots[b] = q_mul(q_yaw, pose.rotations[b])
    return WorldPose(matrices=mats, positions=pos, rotations=rots)


def summarize_pose(pose: WorldPose) -> dict[str, Any]:
    """Compact human- & AI-readable spatial telemetry for one frame."""
    pts: dict[str, list[float]] = {}
    for b in KEY_TELEMETRY_BONES:
        if b in pose.positions:
            x, y, z = pose.positions[b]
            pts[b] = [round(x, 3), round(y, 3), round(z, 3)]

    pelvis = pose.positions.get("Bip01_Pelvis", (0.0, 0.5, 0.0))
    spine1 = pose.positions.get("Bip01_Spine1", (0.0, 0.66, 0.0))
    head = pose.positions.get("Bip01_Head", (0.0, 0.82, 0.0))
    l_foot = pose.positions.get("Bip01_L_Foot", (0.07, REST_FOOT_Y, 0.04))
    r_foot = pose.positions.get("Bip01_R_Foot", (-0.07, REST_FOOT_Y, 0.04))

    torso_vec = v_sub(spine1, pelvis)
    # Forward pitch (+ = leaning forward toward +Z), side roll (+ = leaning toward -X right)
    lean_fwd_deg = math.degrees(math.atan2(torso_vec[2], max(1e-5, abs(torso_vec[1]))))
    lean_side_deg = math.degrees(math.atan2(-torso_vec[0], max(1e-5, abs(torso_vec[1]))))
    min_foot_y = min(l_foot[1], r_foot[1])

    warnings: list[str] = []
    if min_foot_y < -0.02:
        warnings.append(f"foot_below_ground(min_foot_y={min_foot_y:.3f})")
    elif min_foot_y > 0.18:
        warnings.append(f"feet_airborne(min_foot_y={min_foot_y:.3f})")

    return {
        "pelvis_y": round(pelvis[1], 3),
        "head_y": round(head[1], 3),
        "min_foot_y": round(min_foot_y, 3),
        "torso_lean_fwd_deg": round(lean_fwd_deg, 1),
        "torso_lean_right_deg": round(lean_side_deg, 1),
        "bones": pts,
        "warnings": warnings,
    }


def inspect_clip(clip: XClip, sample_count: int = 5) -> dict[str, Any]:
    """Return full diagnostic report for a single .x clip."""
    max_tk = clip.max_tick
    tps = clip.ticks_per_second
    dur = clip.duration_sec
    ticks = clip.keyframe_ticks

    # Active bones by total angular motion
    bone_motion: list[tuple[float, str]] = []
    max_seam_angle = 0.0
    max_seam_pos = 0.0
    seam_worst_bone = ""

    for b, tr in clip.tracks.items():
        if b in ("Dummy01", "Translation_Data"):
            continue
        ang_sum = 0.0
        for i in range(1, len(tr.rotations)):
            ang_sum += q_angle_deg(tr.rotations[i - 1][1], tr.rotations[i][1])
        bone_motion.append((ang_sum, b))

        if len(tr.rotations) >= 2:
            sa = q_angle_deg(tr.rotations[0][1], tr.rotations[-1][1])
            if sa > max_seam_angle:
                max_seam_angle = sa
                seam_worst_bone = b
        if len(tr.positions) >= 2:
            sp = v_dist(tr.positions[0][1], tr.positions[-1][1])
            if sp > max_seam_pos:
                max_seam_pos = sp

    bone_motion.sort(reverse=True)
    most_active = [{"bone": b, "total_deg": round(a, 1)} for a, b in bone_motion[:8] if a > 0.5]

    # Root displacement (start -> end)
    p0 = compute_world_pose(clip, 0.0)
    p1 = compute_world_pose(clip, float(max_tk))
    pelvis_delta = v_sub(p1.positions.get("Bip01_Pelvis", (0, 0, 0)), p0.positions.get("Bip01_Pelvis", (0, 0, 0)))

    # Sample keyframes evenly
    n_samples = max(1, min(sample_count, 12))
    samples = []
    for i in range(n_samples):
        u = (i / float(n_samples - 1)) if n_samples > 1 else 0.0
        tk = u * max_tk
        pose = compute_world_pose(clip, tk)
        samples.append({
            "t_sec": round(tk / float(tps) if tps > 0 else 0.0, 3),
            "tick": round(tk, 1),
            **summarize_pose(pose),
        })

    # Detect hemisphere flips in raw tracks
    hemisphere_flips = 0
    for tr in clip.tracks.values():
        for i in range(1, len(tr.rotations)):
            a, bq = tr.rotations[i - 1][1], tr.rotations[i][1]
            if (a[0] * bq[0] + a[1] * bq[1] + a[2] * bq[2] + a[3] * bq[3]) < -0.1:
                hemisphere_flips += 1

    return {
        "name": clip.name,
        "source_path": str(clip.source_path) if clip.source_path else None,
        "frame_count": len(clip.frame_order),
        "animated_bones": len(clip.tracks),
        "ticks_per_second": tps,
        "max_tick": max_tk,
        "duration_sec": round(dur, 4),
        "keyframe_count": len(ticks),
        "approx_fps": round((len(ticks) - 1) / dur, 1) if (dur > 1e-5 and len(ticks) > 1) else 0.0,
        "loop_seam_max_deg": round(max_seam_angle, 2),
        "loop_seam_max_pos": round(max_seam_pos, 4),
        "loop_seam_worst_bone": seam_worst_bone,
        "is_seamless_loop": max_seam_angle < 2.5 and max_seam_pos < 0.015,
        "pelvis_drift_xyz": [round(pelvis_delta[0], 4), round(pelvis_delta[1], 4), round(pelvis_delta[2], 4)],
        "hemisphere_flips": hemisphere_flips,
        "most_active_bones": most_active,
        "samples": samples,
    }


def analyze_pair(
    clip_a: XClip,
    clip_b: XClip,
    offset_b: Vec3 = (0.0, 0.0, 0.0),
    yaw_b_deg: float = 0.0,
    sample_count: int = 5,
    contacts: list[dict[str, str]] | None = None,
) -> dict[str, Any]:
    """Analyze spatial alignment, hand contacts, and potential clipping between two actors."""
    dur = max(clip_a.duration_sec, clip_b.duration_sec, 0.001)
    n_samples = max(1, min(sample_count, 12))
    contact_pairs = contacts or [
        {"a": "Bip01_L_Hand", "b": "Bip01_Pelvis"},
        {"a": "Bip01_R_Hand", "b": "Bip01_Spine1"},
        {"a": "Bip01_Pelvis", "b": "Bip01_Pelvis"},
        {"a": "Bip01_Head", "b": "Bip01_Head"},
    ]

    frames_out = []
    min_torso_dist = 999.0
    for i in range(n_samples):
        u = (i / float(n_samples - 1)) if n_samples > 1 else 0.0
        tk_a = u * clip_a.max_tick
        tk_b = u * clip_b.max_tick
        pose_a = compute_world_pose(clip_a, tk_a)
        pose_b = transform_pose(compute_world_pose(clip_b, tk_b), offset=offset_b, yaw_deg=yaw_b_deg)

        dists = {}
        for pair in contact_pairs:
            ba = pair.get("a", "Bip01_Pelvis")
            bb = pair.get("b", "Bip01_Pelvis")
            if ba in pose_a.positions and bb in pose_b.positions:
                pa = pose_a.positions[ba]
                pb = pose_b.positions[bb]
                d = v_dist(pa, pb)
                delta = v_sub(pb, pa)
                dists[f"{ba}->{bb}"] = {
                    "dist": round(d, 4),
                    "delta_xyz": [round(delta[0], 3), round(delta[1], 3), round(delta[2], 3)],
                }

        if "Bip01_Spine1" in pose_a.positions and "Bip01_Spine1" in pose_b.positions:
            td = v_dist(pose_a.positions["Bip01_Spine1"], pose_b.positions["Bip01_Spine1"])
            min_torso_dist = min(min_torso_dist, td)

        frames_out.append({
            "u": round(u, 3),
            "t_sec": round(u * dur, 3),
            "actor_a_pelvis": [round(v, 3) for v in pose_a.positions.get("Bip01_Pelvis", (0, 0, 0))],
            "actor_b_pelvis": [round(v, 3) for v in pose_b.positions.get("Bip01_Pelvis", (0, 0, 0))],
            "actor_b_min_foot_y": round(
                min(
                    pose_b.positions.get("Bip01_L_Foot", (0, 0, 0))[1],
                    pose_b.positions.get("Bip01_R_Foot", (0, 0, 0))[1],
                ),
                3,
            ),
            "distances": dists,
        })

    warnings = []
    if min_torso_dist < 0.14:
        warnings.append(f"possible_torso_clipping(min_spine1_dist={min_torso_dist:.3f})")

    return {
        "actor_a": clip_a.name,
        "actor_b": clip_b.name,
        "offset_b": list(offset_b),
        "yaw_b_deg": yaw_b_deg,
        "min_spine1_dist": round(min_torso_dist, 4),
        "warnings": warnings,
        "samples": frames_out,
    }


def get_skeleton_reference(cfg: StudioConfig | None = None) -> dict[str, Any]:
    """Return canonical PZ Bob skeleton bone tree, rest positions, segment lengths, and groups."""
    cfg = cfg or discover_config()
    ref_clip = load_canonical_template_clip(cfg)
    rest = compute_rest_world_pose(ref_clip)

    bone_lengths = {}
    for parent, child, _, _ in RENDER_SEGMENTS:
        if parent in rest.positions and child in rest.positions:
            bone_lengths[f"{parent}->{child}"] = round(v_dist(rest.positions[parent], rest.positions[child]), 4)

    rest_coords = {
        b: [round(rest.positions[b][0], 4), round(rest.positions[b][1], 4), round(rest.positions[b][2], 4)]
        for b in KEY_TELEMETRY_BONES
        if b in rest.positions
    }

    return {
        "coordinate_system": {
            "+X": "character LEFT",
            "-X": "character RIGHT",
            "+Y": "UP (ground=0.0, feet=0.065, pelvis=0.505, shoulder=0.738, head_top=0.991)",
            "+Z": "character FORWARD (facing direction)",
            "euler_world_deg": {
                "+pitch_deg": "nod/lean FORWARD/DOWN around +X",
                "-pitch_deg": "lean/raise BACK/UP around +X",
                "+yaw_deg": "turn LEFT around +Y",
                "-yaw_deg": "turn RIGHT around +Y",
                "+roll_deg": "tilt RIGHT around +Z",
                "-roll_deg": "tilt LEFT around +Z",
            },
        },
        "total_bones": len(ref_clip.frame_order),
        "bone_names": [b for b in ref_clip.frame_order if b != "Body"],
        "semantic_groups": {**{k: list(v) for k, v in BONE_GROUPS.items()}, **{k: list(v) for k, v in BONE_GROUP_ALIASES.items()}},
        "ik_limbs": {k: {"upper": v[0], "mid": v[1], "end": v[2], "default_pole": list(v[3])} for k, v in IK_CHAINS.items()},
        "rest_positions_xyz": rest_coords,
        "segment_lengths": bone_lengths,
    }


_TEMPLATE_CACHE: XClip | None = None


def load_canonical_template_clip(cfg: StudioConfig | None = None) -> XClip:
    """Load canonical PZ Bob skeleton rest hierarchy from vanilla Bob_Idle.x (or first available Bob clip)."""
    global _TEMPLATE_CACHE
    if _TEMPLATE_CACHE is not None:
        return _TEMPLATE_CACHE.clone()

    cfg = cfg or discover_config()
    candidates: list[Path] = []
    if cfg.vanilla_anims_dir:
        candidates.append(cfg.vanilla_anims_dir / "Bob/Bob_Idle.x")
        if (cfg.vanilla_anims_dir / "Bob").is_dir():
            candidates.extend(sorted((cfg.vanilla_anims_dir / "Bob").glob("Bob_Idle*.x"))[:3])
            candidates.extend(sorted((cfg.vanilla_anims_dir / "Bob").glob("*.x"))[:3])
    if cfg.workshop_root:
        candidates.extend(sorted(cfg.workshop_root.rglob("PNC_CarryIdle.x"))[:1])

    for p in candidates:
        if p.is_file():
            clip = parse_x_file(p)
            if "Bip01_Pelvis" in clip.frames:
                _TEMPLATE_CACHE = clip
                return clip.clone()
    raise FileNotFoundError("Could not locate a canonical PZ Bob .x template clip on disk.")


def list_available_clips(
    query: str = "",
    scope: str = "all",
    mod_root: str | None = None,
    limit: int = 50,
    cfg: StudioConfig | None = None,
) -> dict[str, Any]:
    """List/search vanilla and/or Workshop mod .x animation clips."""
    cfg = cfg or discover_config()
    q = query.strip().lower()
    sc = (scope or "all").lower()
    results: list[dict[str, Any]] = []

    def scan_dir(base: Path, source_label: str) -> None:
        if not base.is_dir():
            return
        for p in sorted(base.rglob("*.x")):
            if "models_x" in str(p.parent).lower():
                continue
            stem = p.stem
            rel = str(p.relative_to(base))
            if q and q not in stem.lower() and q not in rel.lower():
                continue
            results.append({
                "name": stem,
                "source": source_label,
                "rel_path": rel,
                "path": str(p),
                "size_kb": round(p.stat().st_size / 1024.0, 1),
            })

    if mod_root:
        scan_dir(Path(mod_root).expanduser(), "mod")
    else:
        if sc in ("all", "mod", "mods", "workshop") and cfg.workshop_root:
            for anim_dir in sorted(cfg.workshop_root.rglob("anims_X")):
                if anim_dir.is_dir():
                    mod_name = anim_dir.relative_to(cfg.workshop_root).parts[0]
                    scan_dir(anim_dir, f"mod:{mod_name}")
        if sc in ("all", "vanilla") and cfg.vanilla_anims_dir:
            scan_dir(cfg.vanilla_anims_dir, "vanilla")

    total = len(results)
    return {
        "query": query,
        "scope": sc,
        "total_matches": total,
        "returned": min(total, limit),
        "clips": results[:limit],
    }
