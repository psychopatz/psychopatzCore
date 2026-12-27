"""Build 42 AnimSet XML scaffolder and pz-anim-verify / .x math integrity runner."""

from __future__ import annotations

from pathlib import Path
import subprocess
import sys
from typing import Any
import xml.sax.saxutils as sax

from .config import StudioConfig, discover_config
from .skeleton import inspect_clip
from .xformat import parse_x_file

VALID_COND_TYPES = {
    "STRING", "STRNEQ", "BOOL", "EQU", "NEQ", "LESS", "GTR", "ABSLESS", "ABSGTR", "OR",
}

UPPER_BODY_MASK_PRESETS: dict[str, list[dict[str, Any]]] = {
    "upper_body": [
        {"bone": "Bip01", "weight": 0.0},
        {"bone": "Bip01_Spine", "weight": 0.35, "include_descendants": False},
        {"bone": "Bip01_Spine1", "weight": 1.0},
    ],
    "arms_only": [
        {"bone": "Bip01", "weight": 0.0},
        {"bone": "Bip01_L_Clavicle", "weight": 1.0},
        {"bone": "Bip01_R_Clavicle", "weight": 1.0},
    ],
    "right_arm": [
        {"bone": "Bip01", "weight": 0.0},
        {"bone": "Bip01_R_Clavicle", "weight": 1.0},
    ],
    "left_arm": [
        {"bone": "Bip01", "weight": 0.0},
        {"bone": "Bip01_L_Clavicle", "weight": 1.0},
    ],
    "head_only": [
        {"bone": "Bip01", "weight": 0.0},
        {"bone": "Bip01_Neck", "weight": 1.0},
    ],
}


def build_animset_xml(
    node_name: str,
    anim_name: str,
    conditions: list[dict[str, Any]],
    looped: bool = True,
    priority: int = 10,
    blend_time: float = 0.20,
    blend_out_time: float | None = None,
    speed_scale: str | float | None = None,
    deferred_bone_axis: str = "Y",
    sync_tracking_enabled: bool = False,
    early_transition_out: bool = False,
    bone_mask_preset: str | None = None,
    bone_weights: list[dict[str, Any]] | None = None,
    events: list[dict[str, Any]] | None = None,
) -> str:
    """Generate a validated Build 42 AnimSet XML node string."""
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        "<animNode>",
        f"\t<m_Name>{sax.escape(node_name)}</m_Name>",
        f"\t<m_AnimName>{sax.escape(anim_name)}</m_AnimName>",
        f"\t<m_Priority>{int(priority)}</m_Priority>",
        f"\t<m_deferredBoneAxis>{sax.escape(deferred_bone_axis)}</m_deferredBoneAxis>",
        f"\t<m_Looped>{'true' if looped else 'false'}</m_Looped>",
        f"\t<m_SyncTrackingEnabled>{'true' if sync_tracking_enabled else 'false'}</m_SyncTrackingEnabled>",
    ]
    if early_transition_out:
        lines.append("\t<m_EarlyTransitionOut>true</m_EarlyTransitionOut>")
    if speed_scale is not None and str(speed_scale).strip():
        lines.append(f"\t<m_SpeedScale>{sax.escape(str(speed_scale))}</m_SpeedScale>")
    lines.append(f"\t<m_BlendTime>{float(blend_time):.2f}</m_BlendTime>")
    if blend_out_time is not None:
        lines.append(f"\t<m_BlendOutTime>{float(blend_out_time):.2f}</m_BlendOutTime>")

    for cond in conditions:
        cname = str(cond["name"]).strip()
        ctype = str(cond.get("type", "STRING")).strip().upper()
        if ctype not in VALID_COND_TYPES:
            raise ValueError(f"Invalid B42 AnimCondition type '{ctype}'")
        val = cond.get("value")
        lines.append("\t<m_Conditions>")
        lines.append(f"\t\t<m_Name>{sax.escape(cname)}</m_Name>")
        lines.append(f"\t\t<m_Type>{ctype}</m_Type>")
        if ctype == "BOOL":
            bval = "true" if str(val).lower() in ("true", "1", "yes") else "false"
            lines.append(f"\t\t<m_BoolValue>{bval}</m_BoolValue>")
        elif ctype in ("STRING", "STRNEQ"):
            lines.append(f"\t\t<m_StringValue>{sax.escape(str(val))}</m_StringValue>")
        elif ctype in ("EQU", "NEQ", "LESS", "GTR", "ABSLESS", "ABSGTR"):
            lines.append(f"\t\t<m_FloatValue>{float(val):.4f}</m_FloatValue>")
        lines.append("\t</m_Conditions>")

    weights = list(bone_weights or [])
    if not weights and bone_mask_preset:
        preset_key = bone_mask_preset.strip().lower()
        if preset_key not in UPPER_BODY_MASK_PRESETS:
            raise ValueError(f"Unknown bone_mask_preset '{bone_mask_preset}'. Valid: {list(UPPER_BODY_MASK_PRESETS)}")
        weights = list(UPPER_BODY_MASK_PRESETS[preset_key])

    for bw in weights:
        lines.append("\t<m_SubStateBoneWeights>")
        lines.append(f"\t\t<boneName>{sax.escape(str(bw['bone']))}</boneName>")
        lines.append(f"\t\t<weight>{float(bw['weight']):.2f}</weight>")
        if bw.get("include_descendants") is False:
            lines.append("\t\t<includeDescendants>false</includeDescendants>")
        lines.append("\t</m_SubStateBoneWeights>")

    for ev in events or []:
        lines.append("\t<m_Events>")
        lines.append(f"\t\t<m_EventName>{sax.escape(str(ev['name']))}</m_EventName>")
        lines.append(f"\t\t<m_Time>{sax.escape(str(ev.get('time', 'End')))}</m_Time>")
        if ev.get("param") is not None:
            lines.append(f"\t\t<m_ParameterValue>{sax.escape(str(ev['param']))}</m_ParameterValue>")
        lines.append("\t</m_Events>")

    lines.append("</animNode>")
    lines.append("")
    return "\n".join(lines)


def write_animset_xml(
    mod_media_dir: str | Path,
    actor_set: str,
    state_dir: str,
    node_name: str,
    xml_text: str,
) -> Path:
    actor = actor_set.strip().lower()
    if actor not in ("player", "zombie", "player-vehicle", "zombie-vehicle"):
        raise ValueError(f"Unexpected actor_set '{actor_set}'. Expected player or zombie.")
    out = Path(mod_media_dir).expanduser().resolve() / "AnimSets" / actor / state_dir.strip() / f"{node_name}.xml"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(xml_text, encoding="utf-8")
    return out


def verify_mod_animations(
    mod_root: str | Path,
    run_tests: bool = False,
    check_console: bool = False,
    check_x_math: bool = True,
    cfg: StudioConfig | None = None,
) -> dict[str, Any]:
    """Run pz_anim_verify.py plus optional .x math sanity audits across a mod root."""
    cfg = cfg or discover_config()
    root = Path(mod_root).expanduser().resolve()
    result: dict[str, Any] = {"mod_root": str(root), "verify_script": None, "math_audit": []}

    if cfg.verify_script and cfg.verify_script.is_file():
        cmd = [sys.executable, str(cfg.verify_script), "--mod-root", str(root)]
        if not run_tests:
            cmd.append("--no-tests")
        if check_console:
            cmd.append("--console")
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
        result["verify_script"] = {
            "exit_code": proc.returncode,
            "ok": proc.returncode == 0,
            "stdout": proc.stdout[-4000:],
            "stderr": proc.stderr[-1000:],
        }

    if check_x_math:
        x_issues: list[dict[str, Any]] = []
        x_files = sorted(root.rglob("*.x"))
        checked = 0
        for xf in x_files:
            if "anims_x" not in str(xf.parent).lower():
                continue
            checked += 1
            try:
                clip = parse_x_file(xf)
                info = inspect_clip(clip, sample_count=3)
                notes = []
                if clip.name != xf.stem:
                    notes.append(f"AnimationSet '{clip.name}' != filename stem '{xf.stem}'")
                if info["hemisphere_flips"] > 0:
                    notes.append(f"{info['hemisphere_flips']} quaternion hemisphere sign flips")
                if info["animated_bones"] == 0:
                    notes.append("0 animated bone tracks")
                if notes:
                    x_issues.append({"file": str(xf.relative_to(root)), "issues": notes})
            except Exception as exc:
                x_issues.append({"file": str(xf.relative_to(root)), "issues": [f"parse error: {exc}"]})
        result["math_audit"] = {
            "checked_clips": checked,
            "issues_count": len(x_issues),
            "issues": x_issues[:30],
        }

    return result
