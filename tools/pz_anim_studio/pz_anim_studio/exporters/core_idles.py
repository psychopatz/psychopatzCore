"""Unified CoreIdles exporter for pz-anim-studio.

Emits a synchronized Build 42 idle/posture/consumable bundle shared by
PsychopatzCore portraits / SquadStage and ProjectHoomans live bodies:
  1. Core Portrait AnimSet XML (`AnimSets/zombie/idle/PNC_Portrait<Pascal>[_<Weapon>].xml`)
  2. Optional ProjectHoomans Live Bumped AnimSet XML (`AnimSets/zombie/bumped/PNC_Anim_<Bump>.xml`)
  3. Drop-in self-registering Lua file registering into `PsychopatzCore.Performance.Animations`
     with `pool`, `tags`, `portrait`, `live`, `facial`, and `voiceEvent` metadata.

Supports `dry_run=True` via the caller's `_plan_text` hook; never places
`<m_TrackTimeToVariable>` on `<m_Looped>true</m_Looped>` nodes.
"""

from __future__ import annotations

from pathlib import Path
from typing import Any, Callable

from ..scaffolder import build_animset_xml
from ..xformat import XClip

WEAPON_SUFFIX = {
    "firearm": "Rifle",
    "handgun": "Handgun",
    "2handed": "2H",
}


def _lua_str(val: str) -> str:
    esc = val.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    return f'"{esc}"'


def _lua_str_list(items: list[str]) -> str:
    return "{ " + ", ".join(_lua_str(str(x)) for x in items) + " }"


def resolve_core_and_ph_common(mod_root: str | Path, fallback_common: Path) -> tuple[Path, Path]:
    """Resolve PsychopatzCore and ProjectHoomans `common/media` directories from workspace siblings."""
    root = Path(mod_root).expanduser().resolve()
    core_common = fallback_common
    ph_common = fallback_common
    for base in (root, root.parent):
        cand_core = base / "psychopatzCore" / "Contents" / "mods" / "PsychopatzCore" / "common" / "media"
        cand_ph = base / "ProjectHoomans" / "Contents" / "mods" / "ProjectHoomans" / "common" / "media"
        if cand_core.is_dir():
            core_common = cand_core
        if cand_ph.is_dir():
            ph_common = cand_ph
    if (root / "Contents" / "mods" / "PsychopatzCore" / "common" / "media").is_dir():
        core_common = root / "Contents" / "mods" / "PsychopatzCore" / "common" / "media"
    if (root / "Contents" / "mods" / "ProjectHoomans" / "common" / "media").is_dir():
        ph_common = root / "Contents" / "mods" / "ProjectHoomans" / "common" / "media"
    return core_common, ph_common


def plan_core_idle_bundle(
    loaded_clip: XClip,
    core_common: Path,
    ph_common: Path,
    plan_text: Callable[[Path, str, str], None],
    *,
    portrait_state: str | None = None,
    style: str = "custom_idle",
    xml_prefix: str | None = None,
    blueprint_id: str | None = None,
    label: str | None = None,
    description: str | None = None,
    looped: bool | None = None,
    priority: int = 6,
    write_lua: bool = True,
    lua_filename: str | None = None,
    pool: str = "idle.standing",
    tags: list[str] | None = None,
    weapon_pose: str | None = None,
    stow_weapon: bool = False,
    prop_hand: str | None = None,
    voice_event: str | None = None,
    facial_activity: str | None = None,
    facial_reflex: str | None = None,
    emit_live_xml: bool = True,
) -> dict[str, Any]:
    """Plan Core portrait XML, PH live XML, and self-registering CoreIdles Lua file."""
    p_state = (portrait_state or style or loaded_clip.name).strip()
    pascal = "".join(part.capitalize() for part in p_state.replace("-", "_").split("_") if part)
    weapon_l = (weapon_pose or "").strip().lower() or None
    weapon_suffix = WEAPON_SUFFIX.get(weapon_l) if weapon_l else None

    portrait_node = f"PNC_Portrait{pascal}"
    if weapon_suffix:
        portrait_node = f"{portrait_node}_{weapon_suffix}"
    is_loop = bool(looped) if looped is not None else False
    dur_ms = int(round(loaded_clip.duration_sec * 1000.0)) or 2400
    anim_id = blueprint_id or f"idle.{p_state}"
    effective_prio = max(int(priority or 6), 10 if weapon_l else 6)

    conditions: list[dict[str, Any]] = [
        {"name": "PNCPortrait", "type": "BOOL", "value": True},
        {"name": "bMoving", "type": "BOOL", "value": False},
        {"name": "PNCPortraitState", "type": "STRING", "value": p_state},
    ]
    if weapon_l:
        conditions.append({"name": "PNCPortraitWeapon", "type": "STRING", "value": weapon_l})

    portrait_xml = build_animset_xml(
        node_name=portrait_node,
        anim_name=loaded_clip.name,
        conditions=conditions,
        looped=is_loop,
        priority=effective_prio,
        blend_time=0.20,
        speed_scale="0.95",
        deferred_bone_axis="Y",
        early_transition_out=not is_loop,
    )
    plan_text(
        core_common / "AnimSets" / "zombie" / "idle" / f"{portrait_node}.xml",
        portrait_xml,
        "core_portrait_xml",
    )

    bump_name = xml_prefix or pascal
    bump_node = bump_name if bump_name.startswith("PNC_Anim_") else f"PNC_Anim_{bump_name}"
    if emit_live_xml:
        live_xml = build_animset_xml(
            node_name=bump_node,
            anim_name=loaded_clip.name,
            conditions=[
                {"name": "PNCActor", "type": "BOOL", "value": True},
                {"name": "BumpType", "type": "STRING", "value": f"PNC_{bump_name}"},
            ],
            looped=is_loop,
            priority=max(effective_prio, 100),
            blend_time=0.22,
            speed_scale="0.95",
            deferred_bone_axis="Y",
            early_transition_out=not is_loop,
            events=None if is_loop else [{"name": "SetVariable", "time": "End", "param": "BumpAnimFinished=true"}],
        )
        plan_text(
            ph_common / "AnimSets" / "zombie" / "bumped" / f"{bump_node}.xml",
            live_xml,
            "ph_live_xml",
        )

    if write_lua:
        tag_list = tags if tags is not None else ["standing", "baseline"]
        portrait_fields = [
            f"        state = {_lua_str(p_state)},",
            f"        looped = {'true' if is_loop else 'false'},",
            f"        weaponAware = {'true' if weapon_l is not None else 'false'},",
        ]
        if stow_weapon:
            portrait_fields.append("        stowWeapon = true,")
        if prop_hand:
            portrait_fields.append(f"        propHand = {_lua_str(prop_hand)},")

        lines = [
            "-- Auto-exported unified CoreIdle bundle by pz-anim-studio.",
            "-- Kahlua2-safe Lua 5.1.",
            'local Animations = (PsychopatzCore and PsychopatzCore.Performance and PsychopatzCore.Performance.Animations)',
            '    or require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"',
            'if not Animations or type(Animations.Register) ~= "function" then return false end',
            "",
            f"Animations.Register({_lua_str(anim_id)}, {{",
            '    kind = "solo",',
            f"    label = {_lua_str(label or loaded_clip.name)},",
            f"    description = {_lua_str(description or f'Unified Core idle ({loaded_clip.name}).')},",
            f"    aliases = {{ {_lua_str(p_state)} }},",
            f"    pool = {_lua_str(pool)},",
            f"    durationMs = {dur_ms},",
            "    weight = 1.0,",
            f"    tags = {_lua_str_list(tag_list)},",
        ]
        if voice_event:
            lines.append(f"    voiceEvent = {_lua_str(voice_event)},")
        lines.append("    portrait = {")
        lines.extend(portrait_fields)
        lines.append("    },")
        if emit_live_xml:
            lines.extend([
                "    live = {",
                f"        bump = {_lua_str(bump_name)},",
                '        category = "idle",',
                '        pool = "idle",',
                "        weight = 1.0,",
                "    },",
            ])
        if facial_activity or facial_reflex:
            lines.append("    facial = {")
            if facial_activity:
                lines.append(f"        activity = {_lua_str(facial_activity)},")
            if facial_reflex:
                lines.append(f"        reflex = {_lua_str(facial_reflex)},")
            lines.append("    },")
        lines.extend(["})", "", "return true", ""])

        stem = lua_filename or f"CoreIdle_{pascal}.lua"
        plan_text(
            core_common / "lua" / "shared" / "PsychopatzCore" / "Definitions" / "Animations" / stem,
            "\n".join(lines),
            "core_idle_lua",
        )

    return {
        "kind": "core_idle",
        "anim_id": anim_id,
        "portrait_state": p_state,
        "portrait_node": portrait_node,
        "live_bump": bump_name if emit_live_xml else None,
        "pool": pool,
    }
