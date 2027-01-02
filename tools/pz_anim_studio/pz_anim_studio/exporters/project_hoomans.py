"""First-class ProjectHoomans (Build 42) Exporter for Puppet Opera & Animation Studio.

Supports:
  1. `puppet_opera`: Paired/multi-actor `.x` clips + `AnimSets/{player,zombie}/idle/` (and
     `movement/` + `walktoward/` for locomotive beats) + Kahlua2-safe `PNC.Choreography.Blueprints.Register(...)` Lua.
  2. `animation_scene`: Single-NPC `.x` clip + `AnimSets/zombie/bumped/PNC_<Name>.xml` + `PNC.AnimationScenes.Register(...)`.
  3. `upper_action`: Upper-body masked `.x` clip + `AnimSets/zombie/pnc-upper-action/PNC_<Name>.xml` with `m_SubStateBoneWeights`.
  4. `animation_pack`: `.x` clip + `PNC.AnimationPacks.RegisterPack(...)` Lua module.

All modes support `dry_run=True` to preview exact target paths and unified diffs before writing.
"""

from __future__ import annotations

import difflib
from pathlib import Path
from typing import Any
import xml.sax.saxutils as sax

from ..config import StudioConfig, discover_config, resolve_clip_path
from ..drafts import compute_puppet_opera_coupling
from ..scaffolder import UPPER_BODY_MASK_PRESETS, build_animset_xml
from ..session import record_active_clip
from ..xformat import XClip, parse_x_file, write_x_clip
from .core_idles import plan_core_idle_bundle, resolve_core_and_ph_common


def _resolve_hoomans_layers(mod_root: str | Path) -> tuple[Path, Path, Path]:
    root = Path(mod_root).expanduser().resolve()
    mod_dir = root
    mods_parent = root / "Contents" / "mods"
    if mods_parent.is_dir():
        for preferred in ("ProjectHoomans", "PsychopatzCore"):
            if (mods_parent / preferred).is_dir():
                mod_dir = mods_parent / preferred
                break
        else:
            subs = [d for d in sorted(mods_parent.iterdir()) if d.is_dir()]
            if subs:
                mod_dir = subs[0]
    common_media = mod_dir / "common" / "media"
    lua_42 = mod_dir / "42.23" / "media" / "lua" / "shared"
    if not lua_42.is_dir():
        for cand in sorted(mod_dir.glob("42.*/media/lua/shared")):
            if cand.is_dir():
                lua_42 = cand
                break
    return mod_dir, common_media, lua_42


def build_opera_animset_xml(
    node_name: str,
    anim_name: str,
    style: str,
    role: str,
    phase: str,
    looped: bool = False,
    priority: int = 110,
    blend_time: float = 0.12,
    moving: bool | None = None,
) -> str:
    """Build exact ProjectHoomans Puppet Opera AnimSet XML node (zero TrackTimeToVariable loop trap)."""
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        "<animNode>",
        f"  <m_Name>{sax.escape(node_name)}</m_Name>",
        f"  <m_AnimName>{sax.escape(anim_name)}</m_AnimName>",
        f"  <m_Priority>{int(priority)}</m_Priority>",
        "  <m_ConditionPriority>1000</m_ConditionPriority>",
        f"  <m_Looped>{'true' if looped else 'false'}</m_Looped>",
        f"  <m_BlendTime>{float(blend_time):.2f}</m_BlendTime>",
        "  <m_SpeedScale>1.0</m_SpeedScale>",
        "  <m_SyncTrackingEnabled>false</m_SyncTrackingEnabled>",
        "  <m_maxTorsoTwist>0.0</m_maxTorsoTwist>",
        "  <m_useDeferredMovement>false</m_useDeferredMovement>",
        '  <m_Conditions><m_Name>PNC_AnimActive</m_Name><m_Type>BOOL</m_Type><m_BoolValue>true</m_BoolValue></m_Conditions>',
        f'  <m_Conditions><m_Name>PNC_AnimStyle</m_Name><m_Type>STRING</m_Type><m_Value>{sax.escape(style)}</m_Value></m_Conditions>',
        f'  <m_Conditions><m_Name>PNC_AnimRole</m_Name><m_Type>STRING</m_Type><m_Value>{sax.escape(role)}</m_Value></m_Conditions>',
        f'  <m_Conditions><m_Name>PNC_AnimPhase</m_Name><m_Type>STRING</m_Type><m_Value>{sax.escape(phase)}</m_Value></m_Conditions>',
    ]
    if moving is not None:
        mval = "true" if moving else "false"
        lines.append(
            f'  <m_Conditions><m_Name>PNC_AnimMoving</m_Name><m_Type>BOOL</m_Type><m_BoolValue>{mval}</m_BoolValue></m_Conditions>'
        )
    lines.append("</animNode>")
    lines.append("")
    return "\n".join(lines)


def _lua_str(val: str) -> str:
    esc = val.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    return f'"{esc}"'


def build_opera_blueprint_lua(
    blueprint_id: str,
    label: str,
    description: str,
    scene_type: str,
    style: str,
    role_a: str,
    role_b: str,
    phase: str,
    clip_a_name: str,
    clip_b_name: str,
    duration_ms: int,
    coupling: dict[str, Any],
    actor_a_kinds: list[str] | None = None,
    actor_b_kinds: list[str] | None = None,
    beat_mode: str = "timed",
    default_playback_mode: str = "once",
) -> str:
    """Emit a Kahlua2-safe PNC.Choreography.Blueprints.Register(...) Lua module."""
    ak = actor_a_kinds or ["local_player", "nearby_live_npc"]
    bk = actor_b_kinds or ["local_player", "nearby_live_npc"]
    ak_lua = "{ " + ", ".join(_lua_str(k) for k in ak) + " }"
    bk_lua = "{ " + ", ".join(_lua_str(k) for k in bk) + " }"
    off_r = float(coupling.get("offsetRight", 0.0))
    off_f = float(coupling.get("offsetForward", 0.45))
    off_z = float(coupling.get("offsetZ", 0.0))
    facing = str(coupling.get("facingMode", "opposite"))
    disable_col = "true" if coupling.get("disableCollision", True) else "false"
    grounded = "true" if coupling.get("groundedCheck", True) else "false"

    return f"""-- Auto-exported by pz-anim-studio for ProjectHoomans Puppet Opera.
PNC = PNC or {{}}
PNC.Choreography = PNC.Choreography or {{}}

local Registry = PNC.Choreography.Blueprints
    or require "PNC/Core/Choreography/PNC_Choreography_Blueprints"
if type(Registry) ~= "table" or type(Registry.Register) ~= "function" then
    return false
end

local blueprint = {{
    id = {_lua_str(blueprint_id)},
    version = 3,
    definitionType = "opera",
    sceneType = {_lua_str(scene_type)},
    label = {_lua_str(label)},
    description = {_lua_str(description)},
    actors = {{
        actor_1 = {{
            allowedKinds = {ak_lua},
            required = true,
            anchor = "actor_1",
            label = {_lua_str(role_a)},
        }},
        actor_2 = {{
            allowedKinds = {bk_lua},
            required = true,
            anchor = "actor_2",
            label = {_lua_str(role_b)},
            coupling = {{
                attachTo = "actor_1",
                offsetRight = {off_r:.3f},
                offsetForward = {off_f:.3f},
                offsetZ = {off_z:.3f},
                facingMode = {_lua_str(facing)},
                disableCollision = {disable_col},
                groundedCheck = {grounded},
            }},
        }},
    }},
    anchorFrame = {{
        origin = "lead_actor",
        orientation = "lead_facing",
        tolerance = 0.75,
        allowOverlap = true,
        searchRadius = 3,
        interactionDistance = {max(0.35, round(abs(off_f), 3)):.3f},
        movementStopDistance = 0.20,
        arrivalTolerance = 0.25,
        anchors = {{
            actor_1 = {{ right = 0, forward = 0, z = 0, faceTarget = "actor_2" }},
            actor_2 = {{ right = {off_r:.3f}, forward = {off_f:.3f}, z = {off_z:.3f}, faceTarget = "actor_1" }},
        }},
    }},
    beats = {{
        {{
            id = {_lua_str(phase)},
            durationMs = {int(duration_ms)},
            mode = {_lua_str(beat_mode)},
            tetherActive = true,
            disableCollision = true,
            synchronization = "arrival_and_start_barrier",
            tracks = {{
                actor_1 = {{
                    route = "anim_vars",
                    style = {_lua_str(style)},
                    role = {_lua_str(role_a)},
                    phase = {_lua_str(phase)},
                    clip = {_lua_str(clip_a_name)},
                    nonCombat = true,
                }},
                actor_2 = {{
                    route = "anim_vars",
                    style = {_lua_str(style)},
                    role = {_lua_str(role_b)},
                    phase = {_lua_str(phase)},
                    clip = {_lua_str(clip_b_name)},
                    nonCombat = true,
                }},
            }},
        }},
    }},
    playback = {{
        defaultMode = {_lua_str(default_playback_mode)},
        allowLoop = true,
        gapMs = 200,
    }},
}}

Registry.Register(blueprint.id, blueprint)
return blueprint
"""


def build_animation_scene_lua(
    scene_id: str,
    label: str,
    description: str,
    bump_name: str,
    category: str = "social",
    repeat_mode: str = "once",
    priority: int = 35,
) -> str:
    return f"""-- Auto-exported by pz-anim-studio for ProjectHoomans Animation Studio (Single-NPC Scene).
PNC = PNC or {{}}
PNC.AnimationScenes = PNC.AnimationScenes or {{}}

local Scenes = PNC.AnimationScenes
    or require "PNC/Core/Visuals/PNC_AnimationScenes"
if type(Scenes) ~= "table" or type(Scenes.Register) ~= "function" then
    return false
end

Scenes.Register({_lua_str(scene_id)}, {{
    label = {_lua_str(label)},
    description = {_lua_str(description)},
    category = {_lua_str(category)},
    bump = {_lua_str(bump_name)},
    priority = {int(priority)},
    repeatMode = {_lua_str(repeat_mode)},
    blocking = true,
    interrupts = {{
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    }},
}})

return true
"""


def build_animation_pack_lua(
    pack_id: str,
    label: str,
    scene_id: str,
    bump_name: str,
    priority: int = 100,
) -> str:
    return f"""-- Auto-exported by pz-anim-studio for ProjectHoomans Animation Packs.
PNC = PNC or {{}}
PNC.AnimationPacks = PNC.AnimationPacks or {{}}

local Packs = PNC.AnimationPacks
    or require "PNC/Core/Visuals/PNC_AnimationPacks"
if type(Packs) ~= "table" or type(Packs.RegisterPack) ~= "function" then
    return false
end

Packs.RegisterPack({_lua_str(pack_id)}, {{
    label = {_lua_str(label)},
    priority = {int(priority)},
    enabled = true,
    scenes = {{
        [{_lua_str(scene_id)}] = {{
            mode = "replace",
            label = {_lua_str(label)},
            bump = {_lua_str(bump_name)},
            repeatMode = "once",
            blocking = true,
        }},
    }},
}})

return true
"""


def _unified_diff(path: Path, new_text: str) -> str:
    if path.is_file():
        old_lines = path.read_text(encoding="utf-8", errors="ignore").splitlines(keepends=True)
    else:
        old_lines = []
    new_lines = new_text.splitlines(keepends=True)
    diff = list(difflib.unified_diff(
        old_lines,
        new_lines,
        fromfile=f"a/{path.name}" if old_lines else "/dev/null",
        tofile=f"b/{path.name}",
        n=2,
    ))
    return "".join(diff[:120])


def _load_clip_arg(clip_or_ref: XClip | str | Path, clip_name: str, cfg: StudioConfig) -> XClip:
    if isinstance(clip_or_ref, XClip):
        c = clip_or_ref.clone(new_name=clip_name)
        return c
    p = resolve_clip_path(str(clip_or_ref), cfg=cfg)
    c = parse_x_file(p)
    c.name = clip_name
    return c


def export_to_project_hoomans(
    mod_root: str | Path,
    mode: str = "puppet_opera",
    clip_a: XClip | str | Path | None = None,
    clip_a_name: str = "PNC_CustomA",
    clip_b: XClip | str | Path | None = None,
    clip_b_name: str | None = None,
    subfolder: str = "PNC_Custom",
    style: str = "custom_scene",
    role_a: str = "Initiator",
    role_b: str = "Partner",
    phase: str = "play",
    xml_prefix: str | None = None,
    beat_mode: str = "timed",
    looped: bool | None = None,
    priority: int = 110,
    actor_sets: list[str] | None = None,
    offset_b: list[float] | tuple[float, float, float] = (0.0, 0.0, 0.45),
    yaw_b_deg: float = 180.0,
    blueprint_id: str | None = None,
    label: str | None = None,
    description: str | None = None,
    scene_type: str | None = None,
    write_lua: bool = True,
    lua_filename: str | None = None,
    bone_mask_preset: str = "upper_body",
    portrait_state: str | None = None,
    dry_run: bool = False,
    cfg: StudioConfig | None = None,
) -> dict[str, Any]:
    """Export `.x` clips, Build 42 AnimSet XMLs, and optional Lua registration into ProjectHoomans."""
    cfg = cfg or discover_config()
    _, common_media, lua_shared = _resolve_hoomans_layers(mod_root)
    mode_l = (mode or "puppet_opera").strip().lower()

    planned_files: list[dict[str, Any]] = []
    written_clips: list[Path] = []

    def _plan_text(path: Path, content: str, kind: str) -> None:
        exists = path.is_file()
        diff = _unified_diff(path, content)
        planned_files.append({
            "path": str(path),
            "kind": kind,
            "action": "update" if exists else "create",
            "bytes": len(content.encode("utf-8")),
            "diff_preview": diff,
        })
        if not dry_run:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")

    def _plan_x_clip(clip_obj: XClip, target_path: Path) -> None:
        exists = target_path.is_file()
        planned_files.append({
            "path": str(target_path),
            "kind": "x_clip",
            "action": "update" if exists else "create",
            "clip_name": clip_obj.name,
            "duration_sec": round(clip_obj.duration_sec, 4),
            "diff_preview": f"AnimationSet {clip_obj.name} ({len(clip_obj.tracks)} bones, {clip_obj.duration_sec:.2f}s)",
        })
        if not dry_run:
            saved = write_x_clip(clip_obj, target_path)
            written_clips.append(saved)

    if clip_a is None:
        raise ValueError("clip_a is required for export_to_project_hoomans")

    loaded_a = _load_clip_arg(clip_a, clip_a_name, cfg)
    loaded_b = _load_clip_arg(clip_b, clip_b_name or f"{clip_a_name}_Partner", cfg) if clip_b is not None else None

    core_common = common_media
    ph_common = common_media
    if mode_l in ("unified_expression", "core_idle"):
        core_common, ph_common = resolve_core_and_ph_common(mod_root, common_media)
    if mode_l == "unified_expression":
        # Resolve Core & PH roots cleanly before planning clips, whether mod_root is
        # PsychopatzCore or ProjectHoomans, so shared solo .x clips always land in PC_Social.
        resolved_root = Path(mod_root).expanduser().resolve()
        if (resolved_root / "Contents" / "mods" / "PsychopatzCore").is_dir():
            core_common = resolved_root / "Contents" / "mods" / "PsychopatzCore" / "common" / "media"
            ph_common = resolved_root.parent / "ProjectHoomans" / "Contents" / "mods" / "ProjectHoomans" / "common" / "media"
        else:
            ph_common = common_media
            sibling_core = resolved_root.parent / "psychopatzCore" / "Contents" / "mods" / "PsychopatzCore" / "common" / "media"
            if not sibling_core.is_dir():
                sibling_core = resolved_root.parent / "PsychopatzCore" / "Contents" / "mods" / "PsychopatzCore" / "common" / "media"
            core_common = sibling_core if sibling_core.is_dir() else common_media
        anims_dir = core_common / "anims_X" / "Bob" / "PC_Social"
    else:
        anims_dir = common_media / "anims_X" / "Bob" / subfolder.strip("/")

    _plan_x_clip(loaded_a, anims_dir / f"{loaded_a.name}.x")
    if loaded_b is not None:
        _plan_x_clip(loaded_b, anims_dir / f"{loaded_b.name}.x")

    coupling = compute_puppet_opera_coupling(offset_b, yaw_b_deg)

    if mode_l == "puppet_opera":
        is_loop = bool(looped) if looped is not None else (beat_mode in ("sustained", "locomotive"))
        sets = actor_sets or ["player", "zombie"]
        prefix = xml_prefix or f"PNC_{''.join(p.capitalize() for p in style.split('_'))}"

        role_clips: list[tuple[str, XClip]] = [(role_a, loaded_a)]
        if loaded_b is not None:
            role_clips.append((role_b, loaded_b))

        for actor_set in sets:
            state_dirs = ["idle"]
            if beat_mode == "locomotive":
                state_dirs.append("movement" if actor_set == "player" else "walktoward")
            for state_dir in state_dirs:
                for role_name, c_obj in role_clips:
                    suffix = f"_{state_dir.capitalize()}" if len(state_dirs) > 1 else ""
                    node_name = f"{prefix}_{role_name}{suffix}"
                    moving_flag = (state_dir != "idle") if beat_mode == "locomotive" else None
                    xml_text = build_opera_animset_xml(
                        node_name=node_name,
                        anim_name=c_obj.name,
                        style=style,
                        role=role_name,
                        phase=phase,
                        looped=is_loop,
                        priority=priority,
                        moving=moving_flag,
                    )
                    xml_path = common_media / "AnimSets" / actor_set / state_dir / f"{node_name}.xml"
                    _plan_text(xml_path, xml_text, "animset_xml")

        if write_lua:
            bp_id = blueprint_id or f"social.{style}"
            lua_text = build_opera_blueprint_lua(
                blueprint_id=bp_id,
                label=label or bp_id,
                description=description or f"Paired Puppet Opera scene ({style}).",
                scene_type=scene_type or style,
                style=style,
                role_a=role_a,
                role_b=role_b,
                phase=phase,
                clip_a_name=loaded_a.name,
                clip_b_name=loaded_b.name if loaded_b else loaded_a.name,
                duration_ms=int(round(loaded_a.duration_sec * 1000.0)),
                coupling=coupling,
                beat_mode=beat_mode,
                default_playback_mode="loop" if is_loop else "once",
            )
            stem = lua_filename or f"PNC_Choreography_Blueprints_{''.join(p.capitalize() for p in style.split('_'))}.lua"
            lua_path = lua_shared / "PNC" / "Core" / "Choreography" / stem
            _plan_text(lua_path, lua_text, "lua_blueprint")

    elif mode_l == "animation_scene":
        bump_name = xml_prefix or loaded_a.name
        node_name = bump_name if bump_name.startswith("PNC_") else f"PNC_{bump_name}"
        is_loop = bool(looped) if looped is not None else False
        xml_text = build_animset_xml(
            node_name=node_name,
            anim_name=loaded_a.name,
            conditions=[
                {"name": "BumpType", "type": "STRING", "value": bump_name},
            ],
            looped=is_loop,
            priority=priority,
            blend_time=0.15,
            events=None if is_loop else [{"name": "SetVariable", "time": "End", "param": "BumpAnimFinished=true"}],
        )
        xml_path = common_media / "AnimSets" / "zombie" / "bumped" / f"{node_name}.xml"
        _plan_text(xml_path, xml_text, "animset_xml")
        if write_lua:
            sid = blueprint_id or f"custom.{style}"
            lua_text = build_animation_scene_lua(
                scene_id=sid,
                label=label or loaded_a.name,
                description=description or f"Custom Animation Studio scene ({loaded_a.name}).",
                bump_name=bump_name,
                repeat_mode="loop" if looped else "once",
            )
            stem = lua_filename or f"PNC_AnimationScene_{loaded_a.name}.lua"
            lua_path = lua_shared / "PNC" / "Core" / "Visuals" / stem
            _plan_text(lua_path, lua_text, "lua_scene")

    elif mode_l == "upper_action":
        action_name = xml_prefix or loaded_a.name
        node_name = action_name if action_name.startswith("PNC_Upper_") else f"PNC_Upper_{action_name}"
        preset = bone_mask_preset if bone_mask_preset in UPPER_BODY_MASK_PRESETS else "upper_body"
        xml_text = build_animset_xml(
            node_name=node_name,
            anim_name=loaded_a.name,
            conditions=[
                {"name": "PNCActor", "type": "BOOL", "value": True},
                {"name": "PNCUpperAction", "type": "STRING", "value": action_name},
            ],
            looped=bool(looped) if looped is not None else False,
            priority=20,
            blend_time=0.15,
            bone_mask_preset=preset,
        )
        xml_path = common_media / "AnimSets" / "zombie" / "pnc-upper-action" / f"{node_name}.xml"
        _plan_text(xml_path, xml_text, "animset_xml")

    elif mode_l == "animation_pack":
        bump_name = xml_prefix or loaded_a.name
        node_name = bump_name if bump_name.startswith("PNC_") else f"PNC_{bump_name}"
        xml_text = build_animset_xml(
            node_name=node_name,
            anim_name=loaded_a.name,
            conditions=[{"name": "BumpType", "type": "STRING", "value": bump_name}],
            looped=bool(looped) if looped is not None else False,
            priority=priority,
        )
        xml_path = common_media / "AnimSets" / "zombie" / "bumped" / f"{node_name}.xml"
        _plan_text(xml_path, xml_text, "animset_xml")
        if write_lua:
            pid = blueprint_id or f"pack.{style}"
            lua_text = build_animation_pack_lua(
                pack_id=pid,
                label=label or loaded_a.name,
                scene_id=f"custom.{style}",
                bump_name=bump_name,
            )
            stem = lua_filename or f"PNC_AnimationPack_{loaded_a.name}.lua"
            lua_path = lua_shared / "PNC" / "Core" / "Visuals" / stem
            _plan_text(lua_path, lua_text, "lua_pack")
    elif mode_l == "portrait":
        p_state = (portrait_state or style or loaded_a.name).strip()
        pascal = "".join(part.capitalize() for part in p_state.replace("-", "_").split("_") if part)
        node_name = xml_prefix or f"PNC_Portrait{pascal}"
        is_loop = bool(looped) if looped is not None else False
        xml_text = build_animset_xml(
            node_name=node_name,
            anim_name=loaded_a.name,
            conditions=[
                {"name": "PNCPortrait", "type": "BOOL", "value": True},
                {"name": "bMoving", "type": "BOOL", "value": False},
                {"name": "PNCPortraitState", "type": "STRING", "value": p_state},
            ],
            looped=is_loop,
            priority=priority,
            blend_time=0.20,
            speed_scale="1.00",
            deferred_bone_axis="Y",
            early_transition_out=not is_loop,
        )
        xml_path = common_media / "AnimSets" / "zombie" / "idle" / f"{node_name}.xml"
        _plan_text(xml_path, xml_text, "animset_xml")

    elif mode_l == "unified_expression":
        # Emits a self-registering solo expression bundle:
        # 1. Core Portrait AnimSet XML (zombie/idle/PNC_Portrait<Pascal>.xml)
        # 2. ProjectHoomans Live Bumped AnimSet XML (zombie/bumped/PNC_Anim_<Bump>.xml)
        # 3. Drop-in self-registering Lua file calling PsychopatzCore.Performance.Animations.Register(...)
        p_state = (portrait_state or style or loaded_a.name).strip()
        pascal = "".join(part.capitalize() for part in p_state.replace("-", "_").split("_") if part)
        portrait_node = f"PNC_Portrait{pascal}"
        bump_name = xml_prefix or pascal
        bump_node = bump_name if bump_name.startswith("PNC_Anim_") else f"PNC_Anim_{bump_name}"
        is_loop = bool(looped) if looped is not None else False
        dur_ms = int(round(loaded_a.duration_sec * 1000.0)) or 2200
        anim_id = blueprint_id or f"social.{p_state}"

        portrait_xml = build_animset_xml(
            node_name=portrait_node,
            anim_name=loaded_a.name,
            conditions=[
                {"name": "PNCPortrait", "type": "BOOL", "value": True},
                {"name": "bMoving", "type": "BOOL", "value": False},
                {"name": "PNCPortraitState", "type": "STRING", "value": p_state},
            ],
            looped=is_loop,
            priority=priority,
            blend_time=0.20,
            speed_scale="1.00",
            deferred_bone_axis="Y",
            early_transition_out=not is_loop,
        )
        _plan_text(core_common / "AnimSets" / "zombie" / "idle" / f"{portrait_node}.xml", portrait_xml, "portrait_xml")

        live_xml = build_animset_xml(
            node_name=bump_node,
            anim_name=loaded_a.name,
            conditions=[
                {"name": "PNCActor", "type": "BOOL", "value": True},
                {"name": "BumpType", "type": "STRING", "value": f"PNC_{bump_name}"},
            ],
            looped=is_loop,
            priority=priority,
            blend_time=0.25,
            speed_scale="1.00",
            deferred_bone_axis="Y",
            early_transition_out=not is_loop,
            events=None if is_loop else [{"name": "SetVariable", "time": "End", "param": "BumpAnimFinished=true"}],
        )
        _plan_text(ph_common / "AnimSets" / "zombie" / "bumped" / f"{bump_node}.xml", live_xml, "live_xml")

        player_node = f"PNC_Emo_{pascal}" if not pascal.startswith("Emo") else f"PNC_{pascal}"
        player_style = p_state
        player_phase = "play"
        if "_" in p_state and p_state.startswith("emo_"):
            parts = p_state.rsplit("_", 1)
            if len(parts) == 2 and parts[1].startswith("v") and parts[1][1:].isdigit():
                player_style = parts[0]
                player_phase = parts[1]
        player_xml = build_animset_xml(
            node_name=player_node,
            anim_name=loaded_a.name,
            conditions=[
                {"name": "PNC_AnimActive", "type": "BOOL", "value": True},
                {"name": "PNC_AnimStyle", "type": "STRING", "value": player_style},
                {"name": "PNC_AnimRole", "type": "STRING", "value": "Solo"},
                {"name": "PNC_AnimPhase", "type": "STRING", "value": player_phase},
            ],
            looped=is_loop,
            priority=100,
            blend_time=0.15,
            speed_scale="1.00",
            early_transition_out=not is_loop,
        )
        _plan_text(ph_common / "AnimSets" / "player" / "idle" / f"{player_node}.xml", player_xml, "player_xml")

        if write_lua:
            lua_reg = (
                "-- Auto-exported self-registering expression bundle by pz-anim-studio.\n"
                'local Animations = require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"\n'
                'if not Animations or type(Animations.Register) ~= "function" then return false end\n\n'
                f"Animations.Register({_lua_str(anim_id)}, {{\n"
                '    kind = "solo",\n'
                f"    label = {_lua_str(label or loaded_a.name)},\n"
                f"    description = {_lua_str(description or f'Unified expression ({loaded_a.name}).')},\n"
                f"    aliases = {{ {_lua_str(p_state)} }},\n"
                f"    durationMs = {dur_ms},\n"
                "    portrait = {\n"
                f"        state = {_lua_str(p_state)},\n"
                f"        looped = {'true' if is_loop else 'false'},\n"
                "    },\n"
                "    live = {\n"
                f"        bump = {_lua_str(bump_name)},\n"
                f"        sceneId = {_lua_str(anim_id)},\n"
                '        category = "social",\n'
                f"        durationMs = {dur_ms},\n"
                "        priority = 35,\n"
                f"        repeatMode = {_lua_str('loop' if is_loop else 'once')},\n"
                f"        blocking = {'true' if is_loop else 'false'},\n"
                f"        keepManagedUseless = {'true' if is_loop else 'false'},\n"
                "    },\n"
                "    player = {\n"
                f"        style = {_lua_str(player_style)},\n"
                '        role = "Solo",\n'
                f"        phase = {_lua_str(player_phase)},\n"
                "    },\n"
                "})\n\n"
                "return true\n"
            )
            stem = lua_filename or f"{pascal}.lua"
            _plan_text(core_common / "lua" / "shared" / "PsychopatzCore" / "Definitions" / "Animations" / stem, lua_reg, "lua_expression")

    elif mode_l == "core_idle":
        plan_core_idle_bundle(
            loaded_a,
            core_common=core_common,
            ph_common=ph_common,
            plan_text=_plan_text,
            portrait_state=portrait_state,
            style=style,
            xml_prefix=xml_prefix,
            blueprint_id=blueprint_id,
            label=label,
            description=description,
            looped=looped,
            priority=priority,
            write_lua=write_lua,
            lua_filename=lua_filename,
        )

    else:
        raise ValueError(f"Unsupported export mode '{mode}'. Expected puppet_opera, animation_scene, upper_action, animation_pack, portrait, unified_expression, or core_idle.")

    if not dry_run and written_clips:
        record_active_clip(
            written_clips[0],
            clip_b=written_clips[1] if len(written_clips) > 1 else None,
            offset_b=offset_b,
            yaw_b_deg=yaw_b_deg,
            note=f"Exported to ProjectHoomans ({mode_l})",
            cfg=cfg,
        )

    convo_hook: dict[str, Any] | None = None
    if mode_l == "puppet_opera":
        convo_hook = {
            "kind": "puppet_opera",
            "trigger_event": style,
            "blueprint_id": blueprint_id or f"social.{style}",
            "cue_snippet": f'performance = {{ choreographyEvent = "{style}" }}',
            "trigger_registry_hint": f'Add "{style}" to VALID_EVENTS in PNC_Choreography_TriggerRegistry.lua',
        }
    elif mode_l == "animation_scene":
        bump_key = xml_prefix or loaded_a.name
        convo_hook = {
            "kind": "animation_scene",
            "scene_id": blueprint_id or f"social.{style}",
            "bump": bump_key,
            "cue_snippet": f'performance = {{ bodyAnim = "{style}" }}',
            "presentation_hint": f'Register "{style}" -> bump="{bump_key}" in PNC_PresentationAnimations.lua',
        }

    return {
        "ok": True,
        "dry_run": dry_run,
        "mode": mode_l,
        "mod_root": str(Path(mod_root).expanduser().resolve()),
        "coupling": coupling,
        "convo_hook": convo_hook,
        "files_count": len(planned_files),
        "files": planned_files,
    }
