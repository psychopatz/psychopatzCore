"""In-memory Dual-Actor Draft store, Undo/Redo, live IK solver, and 2-actor spatial metrics."""

from __future__ import annotations

import copy
import math
from pathlib import Path
import threading
from typing import Any

from .composer import compose_clip, create_keyframe_clip
from .config import StudioConfig, discover_config
from .math3d import Vec3, v_dist
from .session import record_active_clip
from .skeleton import (
    RENDER_SEGMENTS,
    WorldPose,
    compute_world_pose,
    inspect_clip,
    transform_pose,
)
from .xformat import XClip, write_x_clip

SKIN_BONES_HINT: tuple[str, ...] = (
    "Bip01", "Bip01_Pelvis", "Bip01_Spine", "Bip01_Spine1", "Bip01_Neck", "Bip01_Head",
    "Bip01_L_Clavicle", "Bip01_L_UpperArm", "Bip01_L_Forearm", "Bip01_L_Hand", "Bip01_L_Finger0", "Bip01_L_Finger1",
    "Bip01_R_Clavicle", "Bip01_R_UpperArm", "Bip01_R_Forearm", "Bip01_R_Hand", "Bip01_R_Finger0", "Bip01_R_Finger1",
    "Bip01_L_Thigh", "Bip01_L_Calf", "Bip01_L_Foot", "Bip01_L_Toe0",
    "Bip01_R_Thigh", "Bip01_R_Calf", "Bip01_R_Foot", "Bip01_R_Toe0",
    "Bip01_BackPack", "Bip01_DressFront", "Bip01_DressBack",
)

TORSO_CLIPPING_THRESHOLD = 0.16
# From decompiled PZ 42.23 zombie.core.skinnedmodel.model.Model.worldToModel:
#   model_xz = world_tile_xy / 1.5F  =>  world_tile_xy = model_xz * 1.5
#   model_y  = world_z / 0.6F        =>  world_z       = model_y * 0.6
PZ_WORLD_TILE_PER_MODEL_XZ = 1.5
PZ_WORLD_Z_PER_MODEL_Y = 0.6


def compute_puppet_opera_coupling(
    offset_b: list[float] | tuple[float, float, float],
    yaw_b_deg: float,
) -> dict[str, Any]:
    """Convert studio 3D placement (+X=Left, +Y=Up, -Z=Forward in model units) to PZ Tether world tiles."""
    ox = float(offset_b[0]) if len(offset_b) > 0 else 0.0
    oy = float(offset_b[1]) if len(offset_b) > 1 else 0.0
    oz = float(offset_b[2]) if len(offset_b) > 2 else 0.0
    yaw_norm = ((float(yaw_b_deg) + 180.0) % 360.0) - 180.0
    if abs(abs(yaw_norm) - 180.0) <= 25.0:
        facing_mode = "opposite"
    elif abs(yaw_norm) <= 25.0:
        facing_mode = "match"
    else:
        facing_mode = "face_target"
    return {
        "attachTo": "actor_1",
        "offsetRight": round(-ox * PZ_WORLD_TILE_PER_MODEL_XZ, 3),
        "offsetForward": round(-oz * PZ_WORLD_TILE_PER_MODEL_XZ, 3),
        "offsetZ": round(oy * PZ_WORLD_Z_PER_MODEL_Y, 3),
        "facingMode": facing_mode,
        "disableCollision": True,
        "groundedCheck": abs(oy) < 0.08,
    }


def compute_pair_frame_metrics(pose_a: WorldPose, pose_b: WorldPose) -> dict[str, Any]:
    """Compute live 2-actor contact distances, torso clearance, and ground-foot heights."""
    pa = pose_a.positions
    pb = pose_b.positions

    def _dist(ba: str, bb: str) -> float | None:
        if ba in pa and bb in pb:
            return round(v_dist(pa[ba], pb[bb]), 4)
        return None

    head_dist = _dist("Bip01_Head", "Bip01_Head")
    head_nub_dist = _dist("Bip01_HeadNub", "Bip01_HeadNub")
    torso_clearance = _dist("Bip01_Spine1", "Bip01_Spine1")
    pelvis_dist = _dist("Bip01_Pelvis", "Bip01_Pelvis")

    partner_targets = ("Bip01_Spine1", "Bip01_Spine", "Bip01_Pelvis", "Bip01_L_UpperArm", "Bip01_R_UpperArm", "Bip01_Head")

    def _closest_hand_dist(hand_pos: Vec3 | None, target_positions: dict[str, Vec3]) -> dict[str, Any] | None:
        if hand_pos is None:
            return None
        best_bone = None
        best_d = 999.0
        for tb in partner_targets:
            if tb in target_positions:
                d = v_dist(hand_pos, target_positions[tb])
                if d < best_d:
                    best_d = d
                    best_bone = tb
        if best_bone is None:
            return None
        return {"bone": best_bone, "dist": round(best_d, 4)}

    a_min_foot = min(
        pa.get("Bip01_L_Foot", (0.0, 0.065, 0.0))[1],
        pa.get("Bip01_R_Foot", (0.0, 0.065, 0.0))[1],
    )
    b_min_foot = min(
        pb.get("Bip01_L_Foot", (0.0, 0.065, 0.0))[1],
        pb.get("Bip01_R_Foot", (0.0, 0.065, 0.0))[1],
    )

    warnings: list[str] = []
    torso_clipping = torso_clearance is not None and torso_clearance < TORSO_CLIPPING_THRESHOLD
    if torso_clipping:
        warnings.append(f"torso_clipping({torso_clearance:.3f}<{TORSO_CLIPPING_THRESHOLD})")
    if a_min_foot < -0.02:
        warnings.append(f"actor_a_foot_below_ground({a_min_foot:.3f})")
    if b_min_foot < -0.02:
        warnings.append(f"actor_b_foot_below_ground({b_min_foot:.3f})")

    return {
        "head_dist": head_dist,
        "head_nub_dist": head_nub_dist,
        "torso_clearance": torso_clearance,
        "torso_clipping": torso_clipping,
        "pelvis_dist": pelvis_dist,
        "a_l_hand_contact": _closest_hand_dist(pa.get("Bip01_L_Hand"), pb),
        "a_r_hand_contact": _closest_hand_dist(pa.get("Bip01_R_Hand"), pb),
        "b_l_hand_contact": _closest_hand_dist(pb.get("Bip01_L_Hand"), pa),
        "b_r_hand_contact": _closest_hand_dist(pb.get("Bip01_R_Hand"), pa),
        "a_min_foot_y": round(a_min_foot, 4),
        "b_min_foot_y": round(b_min_foot, 4),
        "warnings": warnings,
    }


def clip_to_sampled_payload(
    clip: XClip,
    sample_fps: float = 24.0,
    path_str: str = "",
    mtime: float = 0.0,
) -> dict[str, Any]:
    """Build compact sampled world-pose + skinning matrix payload for the 3D frontend."""
    info = inspect_clip(clip, sample_count=3)
    dur = max(clip.duration_sec, 0.01)
    n_frames = max(2, min(180, int(round(dur * sample_fps)) + 1))

    bones_pos: set[str] = set()
    for pb, cb, _, _ in RENDER_SEGMENTS:
        bones_pos.add(pb)
        bones_pos.add(cb)
    skin_bones = [b for b in SKIN_BONES_HINT if b in clip.frames]

    frames: list[dict[str, Any]] = []
    for i in range(n_frames):
        u = i / float(n_frames - 1)
        pose = compute_world_pose(clip, u * clip.max_tick)
        pos_map = {
            b: [round(pose.positions[b][0], 4), round(pose.positions[b][1], 4), round(pose.positions[b][2], 4)]
            for b in bones_pos
            if b in pose.positions
        }
        mat_map: dict[str, list[float]] = {}
        for b in skin_bones:
            M = pose.matrices.get(b)
            if M is not None:
                mat_map[b] = [
                    round(M[0][0], 5), round(M[0][1], 5), round(M[0][2], 5), round(M[0][3], 5),
                    round(M[1][0], 5), round(M[1][1], 5), round(M[1][2], 5), round(M[1][3], 5),
                    round(M[2][0], 5), round(M[2][1], 5), round(M[2][2], 5), round(M[2][3], 5),
                ]
        frames.append({"pos": pos_map, "mats": mat_map})

    return {
        "name": clip.name,
        "path": path_str,
        "mtime": mtime,
        "duration_sec": round(dur, 4),
        "segments": [list(seg) for seg in RENDER_SEGMENTS],
        "frames": frames,
        "info": info,
    }


def _default_actor_draft(clip_name: str, base_clip: str = "Bob_Idle", duration_sec: float = 2.0) -> dict[str, Any]:
    return {
        "clip_name": clip_name,
        "base_clip": base_clip,
        "fps": 30.0,
        "loop": False,
        "ground_feet": True,
        "zero_root_xy": False,
        "mirror": False,
        "keyframes": [
            {"t_sec": 0.0, "easing": "smoothstep", "rotations": [], "ik": []},
            {"t_sec": round(duration_sec, 3), "easing": "smoothstep", "rotations": [], "ik": []},
        ],
    }


def default_draft_state() -> dict[str, Any]:
    return {
        "actor_a": _default_actor_draft("PNC_CustomA", "Bob_Idle", 2.0),
        "actor_b": {
            "enabled": False,
            **_default_actor_draft("PNC_CustomB", "Bob_Idle", 2.0),
        },
        "offset_b": [0.0, 0.0, -0.42],
        "yaw_b_deg": 180.0,
        "body_a": "male",
        "body_b": "female",
    }


def _compile_actor_draft(actor: dict[str, Any], cfg: StudioConfig) -> XClip:
    clip_name = str(actor.get("clip_name") or "DraftClip")
    base_clip = str(actor.get("base_clip") or "Bob_Idle")
    fps = max(5.0, min(60.0, float(actor.get("fps") or 30.0)))
    loop = bool(actor.get("loop", False))
    ground_feet = bool(actor.get("ground_feet", False))
    kfs = actor.get("keyframes") or []
    if not kfs:
        kfs = [{"t_sec": 0.0, "easing": "smoothstep"}, {"t_sec": 1.0, "easing": "smoothstep"}]

    clip = create_keyframe_clip(
        clip_name=clip_name,
        keyframes=kfs,
        base_clip=base_clip,
        fps=fps,
        loop=loop,
        ground_feet=ground_feet,
        cfg=cfg,
    )

    if bool(actor.get("mirror", False)) or bool(actor.get("zero_root_xy", False)):
        # Apply post-transforms via compose_clip in memory by writing/re-composing or direct helper
        from .composer import _apply_world_translation_delta, _bake_dense_frames, _frames_to_clip, _ground_feet_frames, _mirror_frames
        from .math3d import VEC3_ZERO
        from .skeleton import compute_world_pose_from_locals
        ticks = clip.keyframe_ticks
        frames = _bake_dense_frames(clip, ticks, [float(t) for t in ticks])
        if bool(actor.get("mirror", False)):
            frames = _mirror_frames(clip, frames)
        if bool(actor.get("zero_root_xy", False)):
            p0 = compute_world_pose_from_locals(clip, frames[0]).positions.get("Bip01_Pelvis", VEC3_ZERO)
            for i in range(len(frames)):
                pi = compute_world_pose_from_locals(clip, frames[i]).positions.get("Bip01_Pelvis", VEC3_ZERO)
                _apply_world_translation_delta(clip, frames[i], "Bip01", (p0[0] - pi[0], 0.0, p0[2] - pi[2]))
        if ground_feet:
            _ground_feet_frames(clip, frames)
        clip = _frames_to_clip(clip, clip_name, ticks, frames, clip.ticks_per_second)
    return clip


class DraftManager:
    """Thread-safe in-memory dual-actor draft manager with Undo/Redo & live preview."""

    def __init__(self, cfg: StudioConfig | None = None, max_history: int = 50) -> None:
        self.cfg = cfg or discover_config()
        self._lock = threading.Lock()
        self._state: dict[str, Any] = default_draft_state()
        self._undo_stack: list[dict[str, Any]] = []
        self._redo_stack: list[dict[str, Any]] = []
        self._max_history = max_history

    def _push_undo_locked(self) -> None:
        self._undo_stack.append(copy.deepcopy(self._state))
        if len(self._undo_stack) > self._max_history:
            self._undo_stack.pop(0)
        self._redo_stack.clear()

    def get_state(self) -> dict[str, Any]:
        with self._lock:
            return {
                "draft": copy.deepcopy(self._state),
                "can_undo": len(self._undo_stack) > 0,
                "can_redo": len(self._redo_stack) > 0,
                "coupling": compute_puppet_opera_coupling(
                    self._state.get("offset_b", [0.0, 0.0, 0.0]),
                    float(self._state.get("yaw_b_deg", 0.0)),
                ),
            }

    def set_draft(self, new_state: dict[str, Any], push_undo: bool = True) -> dict[str, Any]:
        with self._lock:
            if push_undo:
                self._push_undo_locked()
            merged = copy.deepcopy(self._state)
            for key in ("actor_a", "actor_b", "offset_b", "yaw_b_deg", "body_a", "body_b"):
                if key in new_state:
                    merged[key] = copy.deepcopy(new_state[key])
            self._state = merged
        return self.preview()

    def update_keyframe(
        self,
        actor_key: str,
        kf_index: int,
        patch: dict[str, Any],
        push_undo: bool = True,
    ) -> dict[str, Any]:
        with self._lock:
            ak = "actor_b" if actor_key in ("b", "actor_b", "B") else "actor_a"
            actor = self._state[ak]
            kfs: list[dict[str, Any]] = actor.setdefault("keyframes", [])
            if kf_index < 0 or kf_index >= len(kfs):
                raise IndexError(f"Keyframe index {kf_index} out of range (0..{len(kfs)-1})")
            if push_undo:
                self._push_undo_locked()
            kf = copy.deepcopy(kfs[kf_index])

            # Merge bone rotation delta by bone name if single 'rotation' provided
            if "rotation" in patch and isinstance(patch["rotation"], dict):
                rot = patch["rotation"]
                bone = str(rot["bone"])
                rots = [r for r in (kf.get("rotations") or []) if r.get("bone") != bone]
                if any(abs(float(rot.get(k, 0.0))) > 1e-4 for k in ("pitch_deg", "yaw_deg", "roll_deg")):
                    rots.append({
                        "bone": bone,
                        "pitch_deg": round(float(rot.get("pitch_deg", 0.0)), 2),
                        "yaw_deg": round(float(rot.get("yaw_deg", 0.0)), 2),
                        "roll_deg": round(float(rot.get("roll_deg", 0.0)), 2),
                        "space": str(rot.get("space", "world")),
                    })
                kf["rotations"] = rots

            if "ik_entry" in patch and isinstance(patch["ik_entry"], dict):
                ik = patch["ik_entry"]
                limb = str(ik["limb"])
                iks = [x for x in (kf.get("ik") or []) if x.get("limb") != limb]
                if ik.get("target") is not None:
                    entry: dict[str, Any] = {
                        "limb": limb,
                        "target": [round(float(v), 4) for v in ik["target"][:3]],
                        "weight": round(float(ik.get("weight", 1.0)), 3),
                    }
                    if ik.get("pole"):
                        entry["pole"] = [round(float(v), 4) for v in ik["pole"][:3]]
                    iks.append(entry)
                kf["ik"] = iks

            for field in ("t_sec", "easing", "base_pose", "base_t_sec", "pelvis_offset", "root_yaw_deg", "look_at", "rotations", "ik"):
                if field in patch:
                    if patch[field] is None and field in kf:
                        del kf[field]
                    elif patch[field] is not None:
                        kf[field] = copy.deepcopy(patch[field])

            kfs[kf_index] = kf
            kfs.sort(key=lambda item: float(item.get("t_sec", 0.0)))
        return self.preview()

    def solve_ik(
        self,
        actor_key: str,
        kf_index: int,
        limb: str,
        target_world: list[float],
        pole: list[float] | None = None,
        weight: float = 1.0,
        push_undo: bool = False,
    ) -> dict[str, Any]:
        """Update a keyframe's IK target (converting world-space drag to actor-local space for Actor B) and preview."""
        with self._lock:
            ak = "actor_b" if actor_key in ("b", "actor_b", "B") else "actor_a"
            tx, ty, tz = float(target_world[0]), float(target_world[1]), float(target_world[2])
            if ak == "actor_b":
                off = self._state.get("offset_b") or [0.0, 0.0, 0.0]
                yaw_rad = math.radians(-float(self._state.get("yaw_b_deg") or 0.0))
                dx = tx - float(off[0])
                dy = ty - float(off[1])
                dz = tz - float(off[2])
                c, s = math.cos(yaw_rad), math.sin(yaw_rad)
                lx = c * dx + s * dz
                lz = -s * dx + c * dz
                local_target = [round(lx, 4), round(dy, 4), round(lz, 4)]
            else:
                local_target = [round(tx, 4), round(ty, 4), round(tz, 4)]

        if limb == "head_look_at":
            return self.update_keyframe(actor_key, kf_index, {"look_at": local_target}, push_undo=push_undo)
        return self.update_keyframe(
            actor_key,
            kf_index,
            {"ik_entry": {"limb": limb, "target": local_target, "pole": pole, "weight": weight}},
            push_undo=push_undo,
        )

    def undo(self) -> dict[str, Any]:
        with self._lock:
            if not self._undo_stack:
                return self.preview()
            self._redo_stack.append(copy.deepcopy(self._state))
            self._state = self._undo_stack.pop()
        return self.preview()

    def redo(self) -> dict[str, Any]:
        with self._lock:
            if not self._redo_stack:
                return self.preview()
            self._undo_stack.append(copy.deepcopy(self._state))
            self._state = self._redo_stack.pop()
        return self.preview()

    def compile_clips(self) -> tuple[XClip, XClip | None, dict[str, Any]]:
        with self._lock:
            st = copy.deepcopy(self._state)
        clip_a = _compile_actor_draft(st["actor_a"], self.cfg)
        clip_b = _compile_actor_draft(st["actor_b"], self.cfg) if st["actor_b"].get("enabled") else None
        return clip_a, clip_b, st

    def preview(self, sample_fps: float = 24.0) -> dict[str, Any]:
        clip_a, clip_b, st = self.compile_clips()
        payload_a = clip_to_sampled_payload(clip_a, sample_fps=sample_fps)
        payload_b = clip_to_sampled_payload(clip_b, sample_fps=sample_fps) if clip_b is not None else None

        offset_b = st.get("offset_b") or [0.0, 0.0, 0.0]
        yaw_b_deg = float(st.get("yaw_b_deg") or 0.0)
        coupling = compute_puppet_opera_coupling(offset_b, yaw_b_deg)

        pair_metrics: list[dict[str, Any]] = []
        if clip_b is not None:
            n_frames = len(payload_a["frames"])
            off_tuple: Vec3 = (float(offset_b[0]), float(offset_b[1]), float(offset_b[2]))
            for i in range(n_frames):
                u = i / float(max(1, n_frames - 1))
                pa = compute_world_pose(clip_a, u * clip_a.max_tick)
                pb = transform_pose(
                    compute_world_pose(clip_b, u * clip_b.max_tick),
                    offset=off_tuple,
                    yaw_deg=yaw_b_deg,
                )
                pair_metrics.append(compute_pair_frame_metrics(pa, pb))

        with self._lock:
            can_undo = len(self._undo_stack) > 0
            can_redo = len(self._redo_stack) > 0

        return {
            "draft": st,
            "clip_a": payload_a,
            "clip_b": payload_b,
            "pair_metrics": pair_metrics,
            "coupling": coupling,
            "can_undo": can_undo,
            "can_redo": can_redo,
        }

    def save_clips(
        self,
        out_path_a: str | Path,
        out_path_b: str | Path | None = None,
    ) -> dict[str, Any]:
        clip_a, clip_b, st = self.compile_clips()
        saved_a = write_x_clip(clip_a, Path(out_path_a).expanduser().resolve())
        saved_b: Path | None = None
        if clip_b is not None and out_path_b:
            saved_b = write_x_clip(clip_b, Path(out_path_b).expanduser().resolve())
        record_active_clip(
            saved_a,
            clip_b=saved_b,
            offset_b=st.get("offset_b"),
            yaw_b_deg=st.get("yaw_b_deg"),
            note="Saved from 3D Studio draft",
            cfg=self.cfg,
        )
        return {
            "written_a": str(saved_a),
            "written_b": str(saved_b) if saved_b else None,
            "telemetry_a": inspect_clip(clip_a, sample_count=3),
            "telemetry_b": inspect_clip(clip_b, sample_count=3) if clip_b else None,
        }
