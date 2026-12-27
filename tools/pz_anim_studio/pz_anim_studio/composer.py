"""High-level PZ Build 42 animation authoring, remixing, mirroring, IK, and storyboard engine."""

from __future__ import annotations

import math
from typing import Any

from .config import StudioConfig, discover_config, resolve_clip_path
from .math3d import (
    Mat3,
    Quat,
    Vec3,
    QUAT_ID,
    VEC3_ONE,
    VEC3_ZERO,
    ease,
    mat3_to_q,
    q_conj,
    q_from_axis_angle,
    q_from_euler_deg,
    q_from_two_vectors,
    q_mul,
    q_norm,
    q_rot_vec,
    q_slerp,
    q_to_mat3,
    solve_two_bone_ik,
    v_add,
    v_lerp,
    v_norm,
    v_sub,
)
from .skeleton import (
    IK_CHAINS,
    REST_FOOT_Y,
    compute_rest_world_pose,
    compute_world_pose_from_locals,
    load_canonical_template_clip,
    mirror_bone_name,
    resolve_bone_mask,
)
from .xformat import (
    DEFAULT_FPS,
    DEFAULT_TICKS_PER_SECOND,
    BoneTrack,
    XClip,
    enforce_hemisphere_continuity,
    parse_x_file,
)


def _mirror_mat3_x(R: Mat3) -> Mat3:
    """Reflect a proper rotation matrix across the sagittal X=0 plane: S * R * S, S=diag(-1,1,1)."""
    return (
        (R[0][0], -R[0][1], -R[0][2]),
        (-R[1][0], R[1][1], R[1][2]),
        (-R[2][0], R[2][1], R[2][2]),
    )


def _mirror_quat_world_x(q: Quat) -> Quat:
    return mat3_to_q(_mirror_mat3_x(q_to_mat3(q)))


def _make_rest_clip(name: str, duration_sec: float = 1.0, fps: float = DEFAULT_FPS, cfg: StudioConfig | None = None) -> XClip:
    tpl = load_canonical_template_clip(cfg)
    tpl.name = name
    tpl.ticks_per_second = DEFAULT_TICKS_PER_SECOND
    n_frames = max(2, int(round(duration_sec * fps)) + 1)
    step_ticks = max(1, int(round(DEFAULT_TICKS_PER_SECOND / fps)))
    ticks = [i * step_ticks for i in range(n_frames)]

    tracks: dict[str, BoneTrack] = {}
    for b in tpl.frame_order:
        if b == "Body":
            continue
        t, q, s = tpl.frames[b].rest_trs
        tracks[b] = BoneTrack(
            bone=b,
            rotations=[(tk, q) for tk in ticks],
            scales=[(tk, s) for tk in ticks],
            positions=[(tk, t) for tk in ticks],
        )
    tpl.tracks = tracks
    return tpl


def _load_source_clip(ref: str | XClip, cfg: StudioConfig | None = None, mod_root: str | None = None) -> XClip:
    if isinstance(ref, XClip):
        return ref.clone()
    if ref.strip().lower() in ("rest", "tpose", "bind", "canonical"):
        return _make_rest_clip("Rest", duration_sec=1.0, fps=DEFAULT_FPS, cfg=cfg)
    return parse_x_file(resolve_clip_path(ref, cfg=cfg, mod_root=mod_root))


def _bake_dense_frames(
    clip: XClip,
    ticks: list[int],
    sample_src_ticks: list[float],
) -> list[dict[str, tuple[Vec3, Quat, Vec3]]]:
    frames: list[dict[str, tuple[Vec3, Quat, Vec3]]] = []
    for src_tk in sample_src_ticks:
        frame_trs: dict[str, tuple[Vec3, Quat, Vec3]] = {}
        for b in clip.frame_order:
            if b == "Body":
                continue
            frame_trs[b] = clip.sample_local_trs(b, src_tk)
        frames.append(frame_trs)
    return frames


def _frames_to_clip(
    template: XClip,
    clip_name: str,
    ticks: list[int],
    frames: list[dict[str, tuple[Vec3, Quat, Vec3]]],
    ticks_per_second: int = DEFAULT_TICKS_PER_SECOND,
) -> XClip:
    out = template.clone(new_name=clip_name)
    out.ticks_per_second = ticks_per_second
    tracks: dict[str, BoneTrack] = {}
    for b in out.frame_order:
        if b == "Body":
            continue
        rots = enforce_hemisphere_continuity([(ticks[i], frames[i][b][1]) for i in range(len(ticks))])
        scales = [(ticks[i], frames[i][b][2]) for i in range(len(ticks))]
        posns = [(ticks[i], frames[i][b][0]) for i in range(len(ticks))]
        tracks[b] = BoneTrack(bone=b, rotations=rots, scales=scales, positions=posns)
    out.tracks = tracks
    return out


def _apply_world_bone_rotation(
    template: XClip,
    frame_trs: dict[str, tuple[Vec3, Quat, Vec3]],
    bone: str,
    q_delta_world: Quat,
) -> None:
    """Apply a world-space delta rotation to `bone`, preserving children naturally via FK."""
    if bone not in frame_trs:
        return
    pose = compute_world_pose_from_locals(template, frame_trs)
    parent = template.frames[bone].parent
    q_parent_w = pose.rotations[parent] if (parent and parent in pose.rotations) else QUAT_ID
    t_loc, q_loc, s_loc = frame_trs[bone]
    # q_new_world = q_delta_world * q_parent_w * q_loc
    # q_new_local = q_parent_w^-1 * q_delta_world * q_parent_w * q_loc
    q_new_local = q_norm(q_mul(q_conj(q_parent_w), q_mul(q_delta_world, q_mul(q_parent_w, q_loc))))
    frame_trs[bone] = (t_loc, q_new_local, s_loc)


def _apply_world_translation_delta(
    template: XClip,
    frame_trs: dict[str, tuple[Vec3, Quat, Vec3]],
    bone: str,
    delta_world: Vec3,
) -> None:
    if bone not in frame_trs:
        return
    pose = compute_world_pose_from_locals(template, frame_trs)
    parent = template.frames[bone].parent
    q_parent_w = pose.rotations[parent] if (parent and parent in pose.rotations) else QUAT_ID
    delta_local = q_rot_vec(q_conj(q_parent_w), delta_world)
    t_loc, q_loc, s_loc = frame_trs[bone]
    frame_trs[bone] = (v_add(t_loc, delta_local), q_loc, s_loc)


def _apply_ik_target(
    template: XClip,
    frame_trs: dict[str, tuple[Vec3, Quat, Vec3]],
    limb: str,
    target_world: Vec3,
    weight: float = 1.0,
    pole_hint: Vec3 | None = None,
) -> None:
    chain = IK_CHAINS.get(limb.lower())
    if not chain:
        raise ValueError(f"Unknown IK limb '{limb}'. Expected one of: {list(IK_CHAINS.keys())}")
    upper_b, mid_b, end_b, default_pole = chain
    if upper_b not in frame_trs or mid_b not in frame_trs or end_b not in frame_trs:
        return

    pose = compute_world_pose_from_locals(template, frame_trs)
    cur_end = pose.positions[end_b]
    blended_target = v_lerp(cur_end, target_world, max(0.0, min(1.0, weight)))
    pole = pole_hint if pole_hint is not None else default_pole

    q_du, q_dl = solve_two_bone_ik(
        pose.positions[upper_b],
        pose.positions[mid_b],
        pose.positions[end_b],
        blended_target,
        pole_hint=pole,
    )
    _apply_world_bone_rotation(template, frame_trs, upper_b, q_du)
    _apply_world_bone_rotation(template, frame_trs, mid_b, q_dl)


def _apply_look_at(
    template: XClip,
    frame_trs: dict[str, tuple[Vec3, Quat, Vec3]],
    target_world: Vec3,
    weight: float = 1.0,
) -> None:
    """Aim Bip01_Neck (35%) and Bip01_Head (65%) forward (+Z gaze) toward target_world."""
    for bone, share in (("Bip01_Neck", 0.35), ("Bip01_Head", 0.65)):
        if bone not in frame_trs:
            continue
        pose = compute_world_pose_from_locals(template, frame_trs)
        head_pos = pose.positions.get("Bip01_Head", pose.positions[bone])
        desired_dir = v_norm(v_sub(target_world, head_pos))
        if desired_dir == (0.0, 0.0, 0.0):
            continue
        # Compute current forward gaze direction from rest forward (+Z)
        rest_pose = compute_rest_world_pose(template)
        q_delta_from_rest = q_mul(pose.rotations[bone], q_conj(rest_pose.rotations[bone]))
        cur_fwd = q_rot_vec(q_delta_from_rest, (0.0, 0.0, 1.0))
        q_aim = q_from_two_vectors(cur_fwd, desired_dir)
        q_step = q_slerp(QUAT_ID, q_aim, max(0.0, min(1.0, weight * share)))
        _apply_world_bone_rotation(template, frame_trs, bone, q_step)


def _mirror_frames(template: XClip, frames: list[dict[str, tuple[Vec3, Quat, Vec3]]]) -> list[dict[str, tuple[Vec3, Quat, Vec3]]]:
    """Exact sagittal X=0 reflection of an entire skeleton animation."""
    rest = compute_rest_world_pose(template)
    mirrored_all: list[dict[str, tuple[Vec3, Quat, Vec3]]] = []

    for frame_trs in frames:
        pose = compute_world_pose_from_locals(template, frame_trs)
        new_world_rot: dict[str, Quat] = {}
        new_world_pos: dict[str, Vec3] = {}

        for b_dst in template.frame_order:
            if b_dst == "Body":
                continue
            b_src = mirror_bone_name(b_dst)
            if b_src not in pose.rotations:
                b_src = b_dst
            q_delta_src = q_mul(pose.rotations[b_src], q_conj(rest.rotations[b_src]))
            q_delta_mir = _mirror_quat_world_x(q_delta_src)
            new_world_rot[b_dst] = q_norm(q_mul(q_delta_mir, rest.rotations[b_dst]))

            p_src = pose.positions[b_src]
            new_world_pos[b_dst] = (-p_src[0], p_src[1], p_src[2])

        # Reconstruct local TRS top-down
        new_local: dict[str, tuple[Vec3, Quat, Vec3]] = {}
        for b in template.frame_order:
            if b == "Body":
                continue
            parent = template.frames[b].parent
            t_rest, _, s_rest = template.frames[b].rest_trs
            if parent and parent in new_world_rot:
                q_p = new_world_rot[parent]
                q_loc = q_norm(q_mul(q_conj(q_p), new_world_rot[b]))
                # Keep bone rest local translation for non-root limbs so bone lengths stay exact;
                # mirror world translation for root/pelvis/Translation_Data
                if b in ("Dummy01", "Bip01", "Bip01_Pelvis", "Translation_Data"):
                    p_parent = new_world_pos[parent]
                    t_loc = q_rot_vec(q_conj(q_p), v_sub(new_world_pos[b], p_parent))
                else:
                    t_loc = t_rest
            else:
                q_loc = new_world_rot[b]
                t_loc = new_world_pos[b]
            new_local[b] = (t_loc, q_loc, s_rest)
        mirrored_all.append(new_local)
    return mirrored_all


def _close_loop(frames: list[dict[str, tuple[Vec3, Quat, Vec3]]], blend_fraction: float = 0.18) -> None:
    """Smoothly blend the trailing frames into frame 0 so frame[-1] == frame[0] with zero pop."""
    n = len(frames)
    if n < 3:
        return
    blend_n = max(2, min(n // 2, int(round(n * blend_fraction))))
    start_idx = n - blend_n
    first = frames[0]
    for i in range(start_idx, n):
        u = (i - start_idx) / float(max(1, n - 1 - start_idx))
        w = ease(u, "smoothstep")
        cur = frames[i]
        for b in cur:
            t_cur, q_cur, s_cur = cur[b]
            t_0, q_0, s_0 = first[b]
            cur[b] = (v_lerp(t_cur, t_0, w), q_slerp(q_cur, q_0, w), v_lerp(s_cur, s_0, w))


def _ground_feet_frames(
    template: XClip,
    frames: list[dict[str, tuple[Vec3, Quat, Vec3]]],
    target_foot_y: float = REST_FOOT_Y,
) -> None:
    """Shift Bip01 vertically per frame so the lowest foot rests cleanly on the ground plane."""
    for frame_trs in frames:
        pose = compute_world_pose_from_locals(template, frame_trs)
        if "Bip01_L_Foot" not in pose.positions or "Bip01_R_Foot" not in pose.positions:
            continue
        min_y = min(pose.positions["Bip01_L_Foot"][1], pose.positions["Bip01_R_Foot"][1])
        dy = target_foot_y - min_y
        if abs(dy) > 1e-4:
            _apply_world_translation_delta(template, frame_trs, "Bip01", (0.0, dy, 0.0))


def compose_clip(
    base_clip: str,
    clip_name: str,
    layers: list[dict[str, Any]] | None = None,
    trim_start_sec: float | None = None,
    trim_end_sec: float | None = None,
    speed_scale: float = 1.0,
    target_duration_sec: float | None = None,
    fps: float = DEFAULT_FPS,
    mirror: bool = False,
    make_loop: bool = False,
    loop_blend_fraction: float = 0.18,
    zero_root_xy: bool = False,
    pelvis_offset: list[float] | tuple[float, float, float] | None = None,
    root_yaw_deg: float = 0.0,
    ground_feet: bool = False,
    cfg: StudioConfig | None = None,
    mod_root: str | None = None,
) -> XClip:
    """Remix, splice, trim, retime, mirror, loop-close, and offset PZ .x animations."""
    cfg = cfg or discover_config()
    base = _load_source_clip(base_clip, cfg=cfg, mod_root=mod_root)
    base_dur = max(base.duration_sec, 1.0 / max(fps, 1.0))

    t0 = max(0.0, float(trim_start_sec)) if trim_start_sec is not None else 0.0
    t1 = min(base_dur, float(trim_end_sec)) if trim_end_sec is not None else base_dur
    if t1 <= t0:
        t1 = min(base_dur, t0 + 0.1)

    trimmed_dur = t1 - t0
    if target_duration_sec is not None and target_duration_sec > 0.0:
        out_dur = float(target_duration_sec)
    else:
        out_dur = trimmed_dur / max(0.05, float(speed_scale))

    n_frames = max(2, int(round(out_dur * fps)) + 1)
    step_ticks = max(1, int(round(DEFAULT_TICKS_PER_SECOND / fps)))
    out_ticks = [i * step_ticks for i in range(n_frames)]

    src_ticks = [
        (t0 + (i / float(n_frames - 1)) * (t1 - t0)) * base.ticks_per_second
        for i in range(n_frames)
    ]
    frames = _bake_dense_frames(base, out_ticks, src_ticks)

    # Apply bone-masked clip layers (e.g., upper_body from Bob_Reload + lower_body from Bob_Walk)
    for layer in layers or []:
        lclip = _load_source_clip(str(layer["clip"]), cfg=cfg, mod_root=mod_root)
        mask = resolve_bone_mask(layer.get("bones", "upper_body"), base.frame_order)
        weight = max(0.0, min(1.0, float(layer.get("weight", 1.0))))
        lt0 = max(0.0, float(layer.get("trim_start_sec", 0.0)))
        ldur = max(lclip.duration_sec, 1e-4)
        lt1 = min(ldur, float(layer["trim_end_sec"])) if layer.get("trim_end_sec") is not None else ldur
        if lt1 <= lt0:
            lt1 = ldur
        phase = float(layer.get("phase_offset", 0.0))

        for i in range(n_frames):
            u = ((i / float(n_frames - 1)) + phase) % 1.0 if n_frames > 1 else 0.0
            ltk = (lt0 + u * (lt1 - lt0)) * lclip.ticks_per_second
            for b in mask:
                if b not in frames[i] or b not in lclip.frames:
                    continue
                bt, bq, bs = frames[i][b]
                lt, lq, ls = lclip.sample_local_trs(b, ltk)
                frames[i][b] = (
                    v_lerp(bt, lt, weight),
                    q_slerp(bq, lq, weight),
                    v_lerp(bs, ls, weight),
                )

    if mirror:
        frames = _mirror_frames(base, frames)

    if zero_root_xy:
        pose0 = compute_world_pose_from_locals(base, frames[0])
        ref_x = pose0.positions.get("Bip01_Pelvis", VEC3_ZERO)[0]
        ref_z = pose0.positions.get("Bip01_Pelvis", VEC3_ZERO)[2]
        for i in range(n_frames):
            pose_i = compute_world_pose_from_locals(base, frames[i])
            p_i = pose_i.positions.get("Bip01_Pelvis", VEC3_ZERO)
            _apply_world_translation_delta(base, frames[i], "Bip01", (ref_x - p_i[0], 0.0, ref_z - p_i[2]))
            if "Translation_Data" in frames[i]:
                _, q_td, s_td = frames[i]["Translation_Data"]
                frames[i]["Translation_Data"] = (VEC3_ZERO, q_td, s_td)

    if abs(root_yaw_deg) > 1e-4:
        q_yaw = q_from_axis_angle((0.0, 1.0, 0.0), math.radians(root_yaw_deg))
        for i in range(n_frames):
            _apply_world_bone_rotation(base, frames[i], "Bip01", q_yaw)

    if pelvis_offset is not None and len(pelvis_offset) == 3:
        off = (float(pelvis_offset[0]), float(pelvis_offset[1]), float(pelvis_offset[2]))
        for i in range(n_frames):
            _apply_world_translation_delta(base, frames[i], "Bip01", off)

    if ground_feet:
        _ground_feet_frames(base, frames)

    if make_loop:
        _close_loop(frames, blend_fraction=loop_blend_fraction)

    return _frames_to_clip(base, clip_name, out_ticks, frames)


def _envelope_weight(
    u: float,
    start_u: float,
    end_u: float,
    envelope: str = "ease_in_out",
    fade_frac: float = 0.2,
) -> float:
    if u < start_u or u > end_u:
        return 0.0
    span = max(1e-5, end_u - start_u)
    local_u = (u - start_u) / span
    env = (envelope or "ease_in_out").lower()
    if env == "hold":
        return 1.0
    if env == "sine" or env == "pulse":
        return math.sin(math.pi * local_u)
    if env == "ramp_in":
        return ease(local_u, "smoothstep")
    if env == "ramp_out":
        return 1.0 - ease(local_u, "smoothstep")
    if env == "linear":
        return local_u
    # ease_in_out plateau
    ff = max(0.01, min(0.5, fade_frac))
    if local_u < ff:
        return ease(local_u / ff, "smoothstep")
    if local_u > 1.0 - ff:
        return ease((1.0 - local_u) / ff, "smoothstep")
    return 1.0


def apply_pose_edits(
    clip_ref: str,
    clip_name: str,
    rotations: list[dict[str, Any]] | None = None,
    ik_targets: list[dict[str, Any]] | None = None,
    look_at: dict[str, Any] | None = None,
    procedural: list[dict[str, Any]] | None = None,
    pelvis_offset: list[float] | None = None,
    ground_feet: bool = False,
    make_loop: bool = False,
    fps: float = DEFAULT_FPS,
    cfg: StudioConfig | None = None,
    mod_root: str | None = None,
) -> XClip:
    """Apply intuitive world/local bone rotations, 2-bone limb IK, look-at, and procedural motion."""
    cfg = cfg or discover_config()
    src = _load_source_clip(clip_ref, cfg=cfg, mod_root=mod_root)
    dur = max(src.duration_sec, 1.0 / max(fps, 1.0))
    n_frames = max(2, int(round(dur * fps)) + 1)
    step_ticks = max(1, int(round(DEFAULT_TICKS_PER_SECOND / fps)))
    out_ticks = [i * step_ticks for i in range(n_frames)]
    src_ticks = [(i / float(n_frames - 1)) * src.max_tick for i in range(n_frames)]
    frames = _bake_dense_frames(src, out_ticks, src_ticks)

    for i in range(n_frames):
        u = i / float(max(1, n_frames - 1))
        t_sec = u * dur

        # 1. Pelvis offset
        if pelvis_offset is not None and len(pelvis_offset) == 3:
            _apply_world_translation_delta(
                src, frames[i], "Bip01",
                (float(pelvis_offset[0]), float(pelvis_offset[1]), float(pelvis_offset[2])),
            )

        # 2. Procedural secondary motion (breath, sway, bob)
        for proc in procedural or []:
            kind = str(proc.get("type", "breath")).lower()
            cycles = float(proc.get("cycles", 1.0))
            amp = float(proc.get("amplitude", 1.0))
            phase = float(proc.get("phase", 0.0))
            s_val = math.sin(2.0 * math.pi * (cycles * u + phase))
            if kind == "breath":
                _apply_world_bone_rotation(src, frames[i], "Bip01_Spine1", q_from_euler_deg(pitch_deg=-2.2 * amp * s_val))
                _apply_world_bone_rotation(src, frames[i], "Bip01_Head", q_from_euler_deg(pitch_deg=1.4 * amp * s_val))
                _apply_world_bone_rotation(src, frames[i], "Bip01_L_Clavicle", q_from_euler_deg(roll_deg=-1.8 * amp * s_val))
                _apply_world_bone_rotation(src, frames[i], "Bip01_R_Clavicle", q_from_euler_deg(roll_deg=1.8 * amp * s_val))
            elif kind == "sway":
                _apply_world_translation_delta(src, frames[i], "Bip01", (0.015 * amp * s_val, 0.0, 0.0))
                _apply_world_bone_rotation(src, frames[i], "Bip01_Spine", q_from_euler_deg(roll_deg=2.5 * amp * s_val))
            elif kind == "bob":
                _apply_world_translation_delta(src, frames[i], "Bip01", (0.0, 0.018 * amp * abs(s_val), 0.0))

        # 3. Bone rotations (ordered top-down along hierarchy automatically if applied in list order)
        for rot in rotations or []:
            bone = str(rot["bone"])
            start_u = float(rot.get("start_u", (rot.get("start_sec", 0.0) / dur) if "start_sec" in rot else 0.0))
            end_u = float(rot.get("end_u", (rot.get("end_sec", dur) / dur) if "end_sec" in rot else 1.0))
            w = _envelope_weight(u, start_u, end_u, str(rot.get("envelope", "hold")), float(rot.get("fade_frac", 0.2)))
            if w <= 1e-5:
                continue
            pitch = float(rot.get("pitch_deg", 0.0)) * w
            yaw = float(rot.get("yaw_deg", 0.0)) * w
            roll = float(rot.get("roll_deg", 0.0)) * w
            q_d = q_from_euler_deg(pitch_deg=pitch, yaw_deg=yaw, roll_deg=roll)
            space = str(rot.get("space", "world")).lower()
            if space == "local" and bone in frames[i]:
                t_loc, q_loc, s_loc = frames[i][bone]
                frames[i][bone] = (t_loc, q_norm(q_mul(q_loc, q_d)), s_loc)
            else:
                _apply_world_bone_rotation(src, frames[i], bone, q_d)

        # 4. Head look-at
        if look_at and "target" in look_at:
            tgt = look_at["target"]
            lw = float(look_at.get("weight", 1.0))
            start_u = float(look_at.get("start_u", 0.0))
            end_u = float(look_at.get("end_u", 1.0))
            env_w = _envelope_weight(u, start_u, end_u, str(look_at.get("envelope", "hold")))
            if lw * env_w > 1e-5:
                _apply_look_at(src, frames[i], (float(tgt[0]), float(tgt[1]), float(tgt[2])), weight=lw * env_w)

        # 5. Analytical 2-bone limb IK targets
        for ik in ik_targets or []:
            limb = str(ik["limb"])
            tgt = ik["target"]
            start_u = float(ik.get("start_u", (ik.get("start_sec", 0.0) / dur) if "start_sec" in ik else 0.0))
            end_u = float(ik.get("end_u", (ik.get("end_sec", dur) / dur) if "end_sec" in ik else 1.0))
            w = float(ik.get("weight", 1.0)) * _envelope_weight(u, start_u, end_u, str(ik.get("envelope", "hold")))
            if w <= 1e-5:
                continue
            pole = tuple(float(v) for v in ik["pole"]) if ik.get("pole") else None
            _apply_ik_target(src, frames[i], limb, (float(tgt[0]), float(tgt[1]), float(tgt[2])), weight=w, pole_hint=pole)

    if ground_feet:
        _ground_feet_frames(src, frames)
    if make_loop:
        _close_loop(frames)

    return _frames_to_clip(src, clip_name, out_ticks, frames)


def create_keyframe_clip(
    clip_name: str,
    keyframes: list[dict[str, Any]],
    base_clip: str = "Bob_Idle",
    fps: float = DEFAULT_FPS,
    loop: bool = False,
    ground_feet: bool = False,
    cfg: StudioConfig | None = None,
    mod_root: str | None = None,
) -> XClip:
    """Create a brand-new PZ .x animation from a declarative JSON keyframe storyboard.

    Each keyframe dict supports:
      - t_sec (float): timestamp in seconds
      - base_pose (optional str): vanilla/mod clip or "rest" to sample pose from (at base_t_sec)
      - base_t_sec (optional float): timestamp in base_pose (default 0.0)
      - pelvis_offset (optional [dx, dy, dz]): world offset on Bip01
      - root_yaw_deg (optional float): world facing rotation
      - rotations (optional list): [{bone, pitch_deg, yaw_deg, roll_deg, space="world"}]
      - ik (optional list): [{limb, target: [x,y,z], pole?: [x,y,z], weight?: 1.0}]
      - look_at (optional [x, y, z]): world gaze target
      - easing (optional str): curve used when interpolating INTO this keyframe (smoothstep, linear, ease_in, ease_out, sine, overshoot)
    """
    if not keyframes:
        raise ValueError("keyframes list must contain at least 1 keyframe")

    cfg = cfg or discover_config()
    template = _load_source_clip(base_clip, cfg=cfg, mod_root=mod_root)
    sorted_kfs = sorted(keyframes, key=lambda k: float(k.get("t_sec", 0.0)))

    # Build resolved local TRS pose for every keyframe
    resolved_kfs: list[tuple[float, str, dict[str, tuple[Vec3, Quat, Vec3]]]] = []
    pose_cache: dict[str, XClip] = {base_clip: template}

    for kf in sorted_kfs:
        t_sec = float(kf.get("t_sec", 0.0))
        easing_name = str(kf.get("easing", "smoothstep"))
        bp_ref = str(kf.get("base_pose", base_clip))
        if bp_ref not in pose_cache:
            pose_cache[bp_ref] = _load_source_clip(bp_ref, cfg=cfg, mod_root=mod_root)
        bp_clip = pose_cache[bp_ref]
        bp_tk = float(kf.get("base_t_sec", 0.0)) * bp_clip.ticks_per_second

        frame_trs: dict[str, tuple[Vec3, Quat, Vec3]] = {}
        for b in template.frame_order:
            if b == "Body":
                continue
            if b in bp_clip.frames:
                frame_trs[b] = bp_clip.sample_local_trs(b, bp_tk)
            else:
                frame_trs[b] = template.frames[b].rest_trs

        if abs(float(kf.get("root_yaw_deg", 0.0))) > 1e-4:
            q_yaw = q_from_axis_angle((0.0, 1.0, 0.0), math.radians(float(kf["root_yaw_deg"])))
            _apply_world_bone_rotation(template, frame_trs, "Bip01", q_yaw)

        poff = kf.get("pelvis_offset")
        if poff and len(poff) == 3:
            _apply_world_translation_delta(template, frame_trs, "Bip01", (float(poff[0]), float(poff[1]), float(poff[2])))

        for rot in kf.get("rotations") or []:
            bone = str(rot["bone"])
            q_d = q_from_euler_deg(
                pitch_deg=float(rot.get("pitch_deg", 0.0)),
                yaw_deg=float(rot.get("yaw_deg", 0.0)),
                roll_deg=float(rot.get("roll_deg", 0.0)),
            )
            space = str(rot.get("space", "world")).lower()
            if space == "local" and bone in frame_trs:
                tl, ql, sl = frame_trs[bone]
                frame_trs[bone] = (tl, q_norm(q_mul(ql, q_d)), sl)
            else:
                _apply_world_bone_rotation(template, frame_trs, bone, q_d)

        la = kf.get("look_at")
        if la and len(la) == 3:
            _apply_look_at(template, frame_trs, (float(la[0]), float(la[1]), float(la[2])), weight=1.0)

        for ik in kf.get("ik") or []:
            tgt = ik["target"]
            pole = tuple(float(v) for v in ik["pole"]) if ik.get("pole") else None
            _apply_ik_target(
                template, frame_trs, str(ik["limb"]),
                (float(tgt[0]), float(tgt[1]), float(tgt[2])),
                weight=float(ik.get("weight", 1.0)),
                pole_hint=pole,
            )

        for rot in kf.get("post_rotations") or []:
            bone = str(rot["bone"])
            q_d = q_from_euler_deg(
                pitch_deg=float(rot.get("pitch_deg", 0.0)),
                yaw_deg=float(rot.get("yaw_deg", 0.0)),
                roll_deg=float(rot.get("roll_deg", 0.0)),
            )
            space = str(rot.get("space", "local")).lower()
            if space == "local" and bone in frame_trs:
                tl, ql, sl = frame_trs[bone]
                frame_trs[bone] = (tl, q_norm(q_mul(ql, q_d)), sl)
            else:
                _apply_world_bone_rotation(template, frame_trs, bone, q_d)

        resolved_kfs.append((t_sec, easing_name, frame_trs))

    # If single keyframe, hold it for 1.0s
    if len(resolved_kfs) == 1:
        t0, ez, trs0 = resolved_kfs[0]
        resolved_kfs.append((t0 + 1.0, ez, dict(trs0)))

    t_start = resolved_kfs[0][0]
    t_end = resolved_kfs[-1][0]
    dur = max(0.05, t_end - t_start)

    n_frames = max(2, int(round(dur * fps)) + 1)
    step_ticks = max(1, int(round(DEFAULT_TICKS_PER_SECOND / fps)))
    out_ticks = [i * step_ticks for i in range(n_frames)]

    baked_frames: list[dict[str, tuple[Vec3, Quat, Vec3]]] = []
    for i in range(n_frames):
        t = t_start + (i / float(n_frames - 1)) * dur
        # Find enclosing keyframe segment
        seg = 0
        while seg + 1 < len(resolved_kfs) - 1 and resolved_kfs[seg + 1][0] <= t:
            seg += 1
        ta, _, trs_a = resolved_kfs[seg]
        tb, ez_b, trs_b = resolved_kfs[seg + 1]
        u = (t - ta) / max(1e-6, tb - ta)
        w = ease(u, ez_b)

        interp: dict[str, tuple[Vec3, Quat, Vec3]] = {}
        for b in trs_a:
            t1, q1, s1 = trs_a[b]
            t2, q2, s2 = trs_b[b]
            interp[b] = (v_lerp(t1, t2, w), q_slerp(q1, q2, w), v_lerp(s1, s2, w))
        baked_frames.append(interp)

    if ground_feet:
        _ground_feet_frames(template, baked_frames)
    if loop:
        # Ensure exact frame-0 match on last frame
        baked_frames[-1] = dict(baked_frames[0])

    return _frames_to_clip(template, clip_name, out_ticks, baked_frames)
