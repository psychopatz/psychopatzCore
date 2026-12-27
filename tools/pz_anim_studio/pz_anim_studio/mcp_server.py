"""Zero-dependency JSON-RPC 2.0 stdio MCP server for Project Zomboid Build 42 animation authoring."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import traceback
from typing import Any
from urllib.parse import urlencode

from . import SERVER_NAME, __version__
from .composer import apply_pose_edits, compose_clip, create_keyframe_clip
from .config import StudioConfig, discover_config, resolve_clip_path
from .exporters.project_hoomans import export_to_project_hoomans
from .renderer import render_contact_sheet
from .retarget import inspect_3d_animation, retarget_to_pz_clip
from .scaffolder import (
    UPPER_BODY_MASK_PRESETS,
    build_animset_xml,
    verify_mod_animations,
    write_animset_xml,
)
from .session import record_active_clip
from .skeleton import (
    analyze_pair,
    get_skeleton_reference,
    inspect_clip,
    list_available_clips,
)
from .workbench import WorkbenchManager
from .xformat import parse_x_file, write_x_clip

PROTOCOL_VERSION = "2024-11-05"

TOOLS: list[dict[str, Any]] = [
    {
        "name": "get_skeleton_reference",
        "description": (
            "Return the canonical Project Zomboid Build 42 Bob/Kate skeleton coordinate system "
            "(+X=left, +Y=up, +Z=forward), rest bone positions, limb lengths, semantic bone masks "
            "(upper_body, lower_body, left_arm, right_arm, legs, torso, head, props), and 2-bone IK limbs."
        ),
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "list_clips",
        "description": (
            "Search available Project Zomboid vanilla (Bob_*.x) and Workshop mod .x animation clips by substring."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "query": {"type": "string", "description": "Case-insensitive substring filter (e.g. 'Carry', 'Idle', 'Reload', 'Sit')."},
                "scope": {"type": "string", "enum": ["all", "vanilla", "mod"], "default": "all"},
                "mod_root": {"type": "string", "description": "Optional explicit mod root directory to search."},
                "limit": {"type": "integer", "default": 40, "minimum": 1, "maximum": 200},
            },
        },
    },
    {
        "name": "inspect_clip",
        "description": (
            "Parse any vanilla or mod .x animation and return duration, FPS, loop seam error, pelvis drift, "
            "most active bones, hemisphere-flip count, and sampled 3D world bone positions + posture warnings."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "clip": {"type": "string", "description": "Clip stem (e.g. 'Bob_Idle', 'PNC_CarryIdle') or file path."},
                "mod_root": {"type": "string", "description": "Optional mod root hint for resolving clip names."},
                "sample_count": {"type": "integer", "default": 5, "minimum": 1, "maximum": 12},
            },
            "required": ["clip"],
        },
    },
    {
        "name": "analyze_pair",
        "description": (
            "Analyze spatial alignment, contact distances, foot ground height, and torso clipping between "
            "two synchronized PZ animation clips (e.g. carrier + carried, hug, grapple, revive)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "clip_a": {"type": "string", "description": "Actor A clip name or path."},
                "clip_b": {"type": "string", "description": "Actor B clip name or path."},
                "offset_b": {
                    "type": "array",
                    "items": {"type": "number"},
                    "minItems": 3,
                    "maxItems": 3,
                    "default": [0.0, 0.0, 0.0],
                    "description": "Actor B world [x, y, z] offset relative to Actor A.",
                },
                "yaw_b_deg": {"type": "number", "default": 0.0, "description": "Actor B yaw rotation in degrees (+ = left)."},
                "sample_count": {"type": "integer", "default": 5, "minimum": 1, "maximum": 12},
                "contacts": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {"a": {"type": "string"}, "b": {"type": "string"}},
                        "required": ["a", "b"],
                    },
                    "description": "Optional list of bone pairs {a, b} to measure distances between.",
                },
                "mod_root": {"type": "string"},
            },
            "required": ["clip_a", "clip_b"],
        },
    },
    {
        "name": "compose_clip",
        "description": (
            "Create or remix a PZ Build 42 .x animation by layering bone masks from multiple clips "
            "(e.g. lower body from Bob_Walk + upper body from Bob_Carry), trimming, retiming, "
            "exact L<->R mirroring, closing loops seamlessly, zeroing root XY drift, offsetting pelvis, "
            "and grounding feet. Writes a verified .x file and returns full telemetry."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "base_clip": {"type": "string", "description": "Base clip name/path or 'rest'."},
                "output_path": {"type": "string", "description": "Destination .x file path (AnimationSet name syncs to filename stem)."},
                "layers": {
                    "type": "array",
                    "description": "Optional bone-masked clip layers blended on top of base_clip.",
                    "items": {
                        "type": "object",
                        "properties": {
                            "clip": {"type": "string"},
                            "bones": {"description": "Group name ('upper_body', 'left_arm', 'right_arm', 'legs', 'head', 'torso') or list of bone names."},
                            "weight": {"type": "number", "default": 1.0},
                            "trim_start_sec": {"type": "number"},
                            "trim_end_sec": {"type": "number"},
                            "phase_offset": {"type": "number", "default": 0.0},
                        },
                        "required": ["clip"],
                    },
                },
                "trim_start_sec": {"type": "number"},
                "trim_end_sec": {"type": "number"},
                "speed_scale": {"type": "number", "default": 1.0},
                "target_duration_sec": {"type": "number"},
                "fps": {"type": "number", "default": 30.0},
                "mirror": {"type": "boolean", "default": False, "description": "Exact sagittal X=0 left<->right mirror."},
                "make_loop": {"type": "boolean", "default": False, "description": "Smoothly blend end frames into frame 0 for a seamless loop."},
                "loop_blend_fraction": {"type": "number", "default": 0.18},
                "zero_root_xy": {"type": "boolean", "default": False, "description": "Remove horizontal root translation drift."},
                "pelvis_offset": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                "root_yaw_deg": {"type": "number", "default": 0.0},
                "ground_feet": {"type": "boolean", "default": False, "description": "Snap lowest foot to ground plane per frame."},
                "mod_root": {"type": "string"},
                "render_preview": {"type": "boolean", "default": False, "description": "Also render a multi-view PNG contact sheet."},
            },
            "required": ["base_clip", "output_path"],
        },
    },
    {
        "name": "apply_pose_edits",
        "description": (
            "Edit an existing .x animation with intuitive world/local bone Euler rotations (with time envelopes), "
            "analytical 2-bone limb IK targets (left_arm, right_arm, left_leg, right_leg), head look_at, "
            "and procedural secondary motion (breath, sway, bob)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "clip": {"type": "string", "description": "Source clip name/path or 'rest'."},
                "output_path": {"type": "string", "description": "Destination .x file path."},
                "rotations": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "bone": {"type": "string"},
                            "pitch_deg": {"type": "number", "default": 0.0, "description": "+ tilts forward/down around +X."},
                            "yaw_deg": {"type": "number", "default": 0.0, "description": "+ turns left around +Y."},
                            "roll_deg": {"type": "number", "default": 0.0, "description": "+ tilts right around +Z."},
                            "space": {"type": "string", "enum": ["world", "local"], "default": "world"},
                            "start_u": {"type": "number", "default": 0.0},
                            "end_u": {"type": "number", "default": 1.0},
                            "envelope": {"type": "string", "enum": ["hold", "ease_in_out", "sine", "pulse", "ramp_in", "ramp_out", "linear"], "default": "hold"},
                        },
                        "required": ["bone"],
                    },
                },
                "ik_targets": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "limb": {"type": "string", "enum": ["left_arm", "right_arm", "left_leg", "right_leg"]},
                            "target": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                            "pole": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                            "weight": {"type": "number", "default": 1.0},
                            "start_u": {"type": "number", "default": 0.0},
                            "end_u": {"type": "number", "default": 1.0},
                            "envelope": {"type": "string", "default": "hold"},
                        },
                        "required": ["limb", "target"],
                    },
                },
                "look_at": {
                    "type": "object",
                    "properties": {
                        "target": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                        "weight": {"type": "number", "default": 1.0},
                        "start_u": {"type": "number", "default": 0.0},
                        "end_u": {"type": "number", "default": 1.0},
                        "envelope": {"type": "string", "default": "hold"},
                    },
                    "required": ["target"],
                },
                "procedural": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "type": {"type": "string", "enum": ["breath", "sway", "bob"]},
                            "cycles": {"type": "number", "default": 1.0},
                            "amplitude": {"type": "number", "default": 1.0},
                            "phase": {"type": "number", "default": 0.0},
                        },
                        "required": ["type"],
                    },
                },
                "pelvis_offset": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                "ground_feet": {"type": "boolean", "default": False},
                "make_loop": {"type": "boolean", "default": False},
                "fps": {"type": "number", "default": 30.0},
                "mod_root": {"type": "string"},
                "render_preview": {"type": "boolean", "default": False},
            },
            "required": ["clip", "output_path"],
        },
    },
    {
        "name": "create_keyframe_clip",
        "description": (
            "Author a brand-new Project Zomboid .x animation from a declarative JSON storyboard of timed keyframes. "
            "Each keyframe can sample a base_pose (vanilla clip or 'rest'), offset pelvis, rotate bones, "
            "aim head with look_at, and place hands/feet via 2-bone IK, with smooth easing between keyframes."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "output_path": {"type": "string", "description": "Destination .x file path."},
                "base_clip": {"type": "string", "default": "Bob_Idle", "description": "Default pose template ('Bob_Idle', 'rest', or any clip)."},
                "keyframes": {
                    "type": "array",
                    "minItems": 1,
                    "items": {
                        "type": "object",
                        "properties": {
                            "t_sec": {"type": "number"},
                            "base_pose": {"type": "string"},
                            "base_t_sec": {"type": "number", "default": 0.0},
                            "pelvis_offset": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                            "root_yaw_deg": {"type": "number", "default": 0.0},
                            "rotations": {"type": "array", "items": {"type": "object"}},
                            "ik": {"type": "array", "items": {"type": "object"}},
                            "look_at": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                            "easing": {"type": "string", "enum": ["smoothstep", "smootherstep", "linear", "ease_in", "ease_out", "sine", "overshoot"], "default": "smoothstep"},
                        },
                        "required": ["t_sec"],
                    },
                },
                "fps": {"type": "number", "default": 30.0},
                "loop": {"type": "boolean", "default": False},
                "ground_feet": {"type": "boolean", "default": False},
                "mod_root": {"type": "string"},
                "render_preview": {"type": "boolean", "default": True},
            },
            "required": ["output_path", "keyframes"],
        },
    },
    {
        "name": "render_preview",
        "description": (
            "Render a multi-view PNG contact sheet (PZ 45° Isometric, Front, Side across N frames) "
            "for 1 or 2 PZ .x animation clips. Returns the PNG file path and spatial telemetry."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "clip": {"type": "string", "description": "Primary clip name or path."},
                "pair_clip": {"type": "string", "description": "Optional second actor clip name or path."},
                "pair_offset": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3, "default": [0.0, 0.0, 0.0]},
                "pair_yaw_deg": {"type": "number", "default": 0.0},
                "output_path": {"type": "string", "description": "Optional PNG path (defaults to ~/.cache/pz-anim-studio/previews/<name>.png)."},
                "frame_count": {"type": "integer", "default": 6, "minimum": 1, "maximum": 10},
                "views": {"type": "array", "items": {"type": "string", "enum": ["iso", "front", "side"]}, "default": ["iso", "front", "side"]},
                "cell_size": {"type": "integer", "default": 210, "minimum": 120, "maximum": 420},
                "mod_root": {"type": "string"},
            },
            "required": ["clip"],
        },
    },
    {
        "name": "scaffold_animset_xml",
        "description": (
            "Generate (and optionally write) a validated Build 42 AnimSets/{player,zombie}/<state>/<node_name>.xml "
            "with valid AnimCondition tags and optional upper-body bone-weight presets."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "node_name": {"type": "string"},
                "anim_name": {"type": "string", "description": "Exact .x clip stem name (without .x)."},
                "conditions": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "name": {"type": "string"},
                            "type": {"type": "string", "enum": ["STRING", "STRNEQ", "BOOL", "EQU", "NEQ", "LESS", "GTR", "ABSLESS", "ABSGTR", "OR"], "default": "STRING"},
                            "value": {},
                        },
                        "required": ["name", "value"],
                    },
                },
                "looped": {"type": "boolean", "default": True},
                "priority": {"type": "integer", "default": 10},
                "blend_time": {"type": "number", "default": 0.2},
                "blend_out_time": {"type": "number"},
                "speed_scale": {"type": "string"},
                "deferred_bone_axis": {"type": "string", "default": "Y"},
                "early_transition_out": {"type": "boolean", "default": False},
                "bone_mask_preset": {"type": "string", "enum": list(UPPER_BODY_MASK_PRESETS.keys())},
                "bone_weights": {"type": "array", "items": {"type": "object"}},
                "events": {"type": "array", "items": {"type": "object"}},
                "mod_media_dir": {"type": "string", "description": "If set, writes directly to <mod_media_dir>/AnimSets/<actor_set>/<state_dir>/<node_name>.xml."},
                "actor_sets": {
                    "type": "array",
                    "items": {"type": "string", "enum": ["player", "zombie"]},
                    "default": ["player"],
                },
                "state_dir": {"type": "string", "default": "idle"},
            },
            "required": ["node_name", "anim_name", "conditions"],
        },
    },
    {
        "name": "export_to_project_hoomans",
        "description": (
            "Export 1 or 2 PZ .x clips, Build 42 AnimSet XMLs, and Kahlua2-safe Lua registrations directly into "
            "ProjectHoomans (supports puppet_opera, animation_scene, upper_action, and animation_pack modes, plus dry_run diff preview)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "mod_root": {"type": "string", "default": "/home/psychopatz/Zomboid/Workshop/ProjectHoomans"},
                "mode": {"type": "string", "enum": ["puppet_opera", "animation_scene", "upper_action", "animation_pack", "portrait", "unified_expression"], "default": "puppet_opera"},
                "clip_a": {"type": "string", "description": "Source clip name or path for Actor A."},
                "clip_a_name": {"type": "string", "description": "Exported stem name for Actor A (without .x)."},
                "clip_b": {"type": "string", "description": "Optional source clip name or path for Actor B."},
                "clip_b_name": {"type": "string", "description": "Optional exported stem name for Actor B (without .x)."},
                "subfolder": {"type": "string", "default": "PNC_Social"},
                "style": {"type": "string", "default": "custom_scene"},
                "role_a": {"type": "string", "default": "Initiator"},
                "role_b": {"type": "string", "default": "Partner"},
                "phase": {"type": "string", "default": "play"},
                "xml_prefix": {"type": "string"},
                "beat_mode": {"type": "string", "enum": ["timed", "sustained", "locomotive"], "default": "timed"},
                "looped": {"type": "boolean"},
                "priority": {"type": "integer", "default": 110},
                "actor_sets": {"type": "array", "items": {"type": "string", "enum": ["player", "zombie"]}, "default": ["player", "zombie"]},
                "offset_b": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3, "default": [0.0, 0.0, 0.45]},
                "yaw_b_deg": {"type": "number", "default": 180.0},
                "blueprint_id": {"type": "string"},
                "label": {"type": "string"},
                "description": {"type": "string"},
                "scene_type": {"type": "string"},
                "write_lua": {"type": "boolean", "default": True},
                "lua_filename": {"type": "string"},
                "bone_mask_preset": {"type": "string", "default": "upper_body"},
                "portrait_state": {"type": "string", "description": "PNCPortraitState value for PsychopatzCore portrait mode (e.g. 'kiss', 'wink', 'salute')."},
                "dry_run": {"type": "boolean", "default": False},
            },
            "required": ["clip_a", "clip_a_name"],
        },
    },
    {
        "name": "import_3d_animation",
        "description": (
            "Import and auto-retarget a 3D humanoid animation (.fbx, .glb, .gltf, .bvh, .dae) onto Project Zomboid "
            "Build 42 Bip01 (.x) using aligned world-space delta retargeting, automatic Mixamo/Unity/UE/BVH rig "
            "detection, optional in-place / ground-feet / seamless-loop dance post-processing, and native PZ Jassimp validation."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "source_path": {"type": "string", "description": "Path to .fbx, .glb, .gltf, .bvh, or .dae animation file."},
                "inspect_only": {"type": "boolean", "default": False, "description": "If true, inspect takes/rig/axes without writing .x."},
                "output_path": {"type": "string", "description": "Optional destination .x path (defaults to ~/.cache/pz-anim-studio/imports/<stem>.x)."},
                "clip_name": {"type": "string", "description": "Optional exported AnimationSet name / stem."},
                "take_index": {"type": "integer", "default": 0},
                "rig_profile": {"type": "string", "enum": ["auto", "mixamo", "unity_vrm", "unreal", "bvh_cmu", "pz_bip01"], "default": "auto"},
                "source_up": {"type": "string", "enum": ["auto", "Y", "Z", "+Y", "-Y", "+Z", "-Z"], "default": "auto"},
                "source_forward": {"type": "string", "enum": ["auto", "+Z", "-Z", "+X", "-X"], "default": "auto"},
                "arm_rest_roll_deg": {"type": "number", "default": 0.0},
                "root_scale": {"type": "number", "description": "Optional manual root translation scale override (auto-normalized by hips height if omitted)."},
                "in_place": {"type": "boolean", "default": True},
                "ground_feet": {"type": "boolean", "default": True},
                "make_loop": {"type": "boolean", "default": False},
                "loop_blend_fraction": {"type": "number", "default": 0.12},
                "trim_start_sec": {"type": "number", "default": 0.0},
                "trim_end_sec": {"type": "number"},
                "speed_scale": {"type": "number", "default": 1.0},
                "fps": {"type": "number", "default": 30.0},
                "mirror": {"type": "boolean", "default": False},
                "root_yaw_deg": {"type": "number", "default": 0.0},
                "bone_map_overrides": {"type": "object", "additionalProperties": {"type": "string"}},
                "render_preview": {"type": "boolean", "default": False},
                "validate_jassimp": {"type": "boolean", "default": True},
            },
            "required": ["source_path"],
        },
    },
    {
        "name": "verify_mod_animations",
        "description": (
            "Run pz_anim_verify.py plus .x math sanity checks (AnimationSet header match, hemisphere flips, "
            "animated track integrity) across a Project Zomboid mod root."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "mod_root": {"type": "string", "description": "Path to Workshop mod root (e.g. /home/psychopatz/Zomboid/Workshop/ProjectHoomans)."},
                "run_tests": {"type": "boolean", "default": False},
                "check_console": {"type": "boolean", "default": False},
                "check_x_math": {"type": "boolean", "default": True},
            },
            "required": ["mod_root"],
        },
    },
    {
        "name": "workbench",
        "description": (
            "Start, inspect, or stop the local offline 3D Isometric Workbench browser UI "
            "(interactive live playback, scrubbing, orbit camera, and 2-actor offset tuning)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "action": {"type": "string", "enum": ["start", "status", "stop"], "default": "start"},
                "port": {"type": "integer", "default": 8765},
                "clip_a": {"type": "string", "description": "Optional clip to pre-select in the returned URL."},
                "clip_b": {"type": "string", "description": "Optional partner clip to pre-select in the returned URL."},
            },
        },
    },
]


class PzAnimStudioServer:
    def __init__(self, cfg: StudioConfig | None = None) -> None:
        self.cfg = cfg or discover_config()
        self.workbench = WorkbenchManager(self.cfg)

    def dispatch(self, name: str, args: dict[str, Any]) -> dict[str, Any]:
        if name == "get_skeleton_reference":
            return get_skeleton_reference(self.cfg)

        if name == "list_clips":
            return list_available_clips(
                query=str(args.get("query") or ""),
                scope=str(args.get("scope") or "all"),
                mod_root=args.get("mod_root"),
                limit=int(args.get("limit") or 40),
                cfg=self.cfg,
            )

        if name == "inspect_clip":
            p = resolve_clip_path(str(args["clip"]), cfg=self.cfg, mod_root=args.get("mod_root"))
            clip = parse_x_file(p)
            return inspect_clip(clip, sample_count=int(args.get("sample_count") or 5))

        if name == "analyze_pair":
            pa = resolve_clip_path(str(args["clip_a"]), cfg=self.cfg, mod_root=args.get("mod_root"))
            pb = resolve_clip_path(str(args["clip_b"]), cfg=self.cfg, mod_root=args.get("mod_root"))
            off = args.get("offset_b") or [0.0, 0.0, 0.0]
            return analyze_pair(
                parse_x_file(pa),
                parse_x_file(pb),
                offset_b=(float(off[0]), float(off[1]), float(off[2])),
                yaw_b_deg=float(args.get("yaw_b_deg") or 0.0),
                sample_count=int(args.get("sample_count") or 5),
                contacts=args.get("contacts"),
            )

        if name == "compose_clip":
            out_path = Path(str(args["output_path"])).expanduser().resolve()
            clip = compose_clip(
                base_clip=str(args["base_clip"]),
                clip_name=out_path.stem,
                layers=args.get("layers"),
                trim_start_sec=args.get("trim_start_sec"),
                trim_end_sec=args.get("trim_end_sec"),
                speed_scale=float(args.get("speed_scale") or 1.0),
                target_duration_sec=args.get("target_duration_sec"),
                fps=float(args.get("fps") or 30.0),
                mirror=bool(args.get("mirror", False)),
                make_loop=bool(args.get("make_loop", False)),
                loop_blend_fraction=float(args.get("loop_blend_fraction") or 0.18),
                zero_root_xy=bool(args.get("zero_root_xy", False)),
                pelvis_offset=args.get("pelvis_offset"),
                root_yaw_deg=float(args.get("root_yaw_deg") or 0.0),
                ground_feet=bool(args.get("ground_feet", False)),
                cfg=self.cfg,
                mod_root=args.get("mod_root"),
            )
            saved = write_x_clip(clip, out_path)
            record_active_clip(saved, note=f"compose_clip from {args['base_clip']}", cfg=self.cfg)
            res: dict[str, Any] = {"written_path": str(saved), "telemetry": inspect_clip(clip, sample_count=5)}
            if args.get("render_preview"):
                png = render_contact_sheet(clip, self.cfg.preview_dir / f"{saved.stem}.png")
                res["preview_png"] = str(png)
            return res

        if name == "apply_pose_edits":
            out_path = Path(str(args["output_path"])).expanduser().resolve()
            clip = apply_pose_edits(
                clip_ref=str(args["clip"]),
                clip_name=out_path.stem,
                rotations=args.get("rotations"),
                ik_targets=args.get("ik_targets"),
                look_at=args.get("look_at"),
                procedural=args.get("procedural"),
                pelvis_offset=args.get("pelvis_offset"),
                ground_feet=bool(args.get("ground_feet", False)),
                make_loop=bool(args.get("make_loop", False)),
                fps=float(args.get("fps") or 30.0),
                cfg=self.cfg,
                mod_root=args.get("mod_root"),
            )
            saved = write_x_clip(clip, out_path)
            record_active_clip(saved, note=f"apply_pose_edits on {args['clip']}", cfg=self.cfg)
            res = {"written_path": str(saved), "telemetry": inspect_clip(clip, sample_count=5)}
            if args.get("render_preview"):
                png = render_contact_sheet(clip, self.cfg.preview_dir / f"{saved.stem}.png")
                res["preview_png"] = str(png)
            return res

        if name == "create_keyframe_clip":
            out_path = Path(str(args["output_path"])).expanduser().resolve()
            clip = create_keyframe_clip(
                clip_name=out_path.stem,
                keyframes=list(args["keyframes"]),
                base_clip=str(args.get("base_clip") or "Bob_Idle"),
                fps=float(args.get("fps") or 30.0),
                loop=bool(args.get("loop", False)),
                ground_feet=bool(args.get("ground_feet", False)),
                cfg=self.cfg,
                mod_root=args.get("mod_root"),
            )
            saved = write_x_clip(clip, out_path)
            record_active_clip(saved, note=f"create_keyframe_clip ({len(args['keyframes'])} keys)", cfg=self.cfg)
            res = {"written_path": str(saved), "telemetry": inspect_clip(clip, sample_count=5)}
            if args.get("render_preview", True):
                png = render_contact_sheet(clip, self.cfg.preview_dir / f"{saved.stem}.png")
                res["preview_png"] = str(png)
            return res

        if name == "render_preview":
            pa = resolve_clip_path(str(args["clip"]), cfg=self.cfg, mod_root=args.get("mod_root"))
            clip_a = parse_x_file(pa)
            clip_b = None
            if args.get("pair_clip"):
                pb = resolve_clip_path(str(args["pair_clip"]), cfg=self.cfg, mod_root=args.get("mod_root"))
                clip_b = parse_x_file(pb)
            off = args.get("pair_offset") or [0.0, 0.0, 0.0]
            default_name = f"{clip_a.name}" + (f"__{clip_b.name}" if clip_b else "") + ".png"
            out_png = Path(str(args["output_path"])) if args.get("output_path") else (self.cfg.preview_dir / default_name)
            saved_png = render_contact_sheet(
                clip_a,
                output_path=out_png,
                frame_count=int(args.get("frame_count") or 6),
                views=args.get("views"),
                pair_clip=clip_b,
                pair_offset=(float(off[0]), float(off[1]), float(off[2])),
                pair_yaw_deg=float(args.get("pair_yaw_deg") or 0.0),
                cell_size=int(args.get("cell_size") or 210),
            )
            out: dict[str, Any] = {
                "preview_png": str(saved_png),
                "size_bytes": saved_png.stat().st_size,
                "telemetry_a": inspect_clip(clip_a, sample_count=4),
            }
            record_active_clip(
                pa,
                clip_b=pb if clip_b is not None else None,
                offset_b=(float(off[0]), float(off[1]), float(off[2])),
                yaw_b_deg=float(args.get("pair_yaw_deg") or 0.0),
                note="render_preview",
                cfg=self.cfg,
            )
            if clip_b is not None:
                out["pair_analysis"] = analyze_pair(
                    clip_a,
                    clip_b,
                    offset_b=(float(off[0]), float(off[1]), float(off[2])),
                    yaw_b_deg=float(args.get("pair_yaw_deg") or 0.0),
                    sample_count=4,
                )
            return out

        if name == "scaffold_animset_xml":
            xml_text = build_animset_xml(
                node_name=str(args["node_name"]),
                anim_name=str(args["anim_name"]),
                conditions=list(args["conditions"]),
                looped=bool(args.get("looped", True)),
                priority=int(args.get("priority") or 10),
                blend_time=float(args.get("blend_time") if args.get("blend_time") is not None else 0.2),
                blend_out_time=args.get("blend_out_time"),
                speed_scale=args.get("speed_scale"),
                deferred_bone_axis=str(args.get("deferred_bone_axis") or "Y"),
                early_transition_out=bool(args.get("early_transition_out", False)),
                bone_mask_preset=args.get("bone_mask_preset"),
                bone_weights=args.get("bone_weights"),
                events=args.get("events"),
            )
            written: list[str] = []
            if args.get("mod_media_dir"):
                state_dir = str(args.get("state_dir") or "idle")
                for actor_set in args.get("actor_sets") or ["player"]:
                    p = write_animset_xml(str(args["mod_media_dir"]), str(actor_set), state_dir, str(args["node_name"]), xml_text)
                    written.append(str(p))
            return {"written_files": written, "xml": xml_text}

        if name == "export_to_project_hoomans":
            return export_to_project_hoomans(
                mod_root=str(args.get("mod_root") or "/home/psychopatz/Zomboid/Workshop/ProjectHoomans"),
                mode=str(args.get("mode") or "puppet_opera"),
                clip_a=str(args["clip_a"]),
                clip_a_name=str(args["clip_a_name"]),
                clip_b=args.get("clip_b"),
                clip_b_name=args.get("clip_b_name"),
                subfolder=str(args.get("subfolder") or "PNC_Social"),
                style=str(args.get("style") or "custom_scene"),
                role_a=str(args.get("role_a") or "Initiator"),
                role_b=str(args.get("role_b") or "Partner"),
                phase=str(args.get("phase") or "play"),
                xml_prefix=args.get("xml_prefix"),
                beat_mode=str(args.get("beat_mode") or "timed"),
                looped=args.get("looped"),
                priority=int(args.get("priority") or 110),
                actor_sets=args.get("actor_sets"),
                offset_b=args.get("offset_b") or [0.0, 0.0, 0.45],
                yaw_b_deg=float(args.get("yaw_b_deg") if args.get("yaw_b_deg") is not None else 180.0),
                blueprint_id=args.get("blueprint_id"),
                label=args.get("label"),
                description=args.get("description"),
                scene_type=args.get("scene_type"),
                write_lua=bool(args.get("write_lua", True)),
                lua_filename=args.get("lua_filename"),
                bone_mask_preset=str(args.get("bone_mask_preset") or "upper_body"),
                portrait_state=args.get("portrait_state"),
                dry_run=bool(args.get("dry_run", False)),
                cfg=self.cfg,
            )

        if name == "import_3d_animation":
            if bool(args.get("inspect_only", False)):
                return inspect_3d_animation(
                    path=str(args["source_path"]),
                    take_index=int(args.get("take_index") or 0),
                    rig_profile=str(args.get("rig_profile") or "auto"),
                    source_up=str(args.get("source_up") or "auto"),
                    source_forward=str(args.get("source_forward") or "auto"),
                    bone_map_overrides=args.get("bone_map_overrides"),
                    cfg=self.cfg,
                )
            res = retarget_to_pz_clip(
                source_path=str(args["source_path"]),
                clip_name=args.get("clip_name"),
                take_index=int(args.get("take_index") or 0),
                rig_profile=str(args.get("rig_profile") or "auto"),
                source_up=str(args.get("source_up") or "auto"),
                source_forward=str(args.get("source_forward") or "auto"),
                arm_rest_roll_deg=float(args.get("arm_rest_roll_deg") or 0.0),
                root_scale=float(args["root_scale"]) if args.get("root_scale") is not None else None,
                in_place=bool(args.get("in_place", True)),
                ground_feet=bool(args.get("ground_feet", True)),
                make_loop=bool(args.get("make_loop", False)),
                loop_blend_fraction=float(args.get("loop_blend_fraction") or 0.12),
                trim_start_sec=float(args.get("trim_start_sec") or 0.0),
                trim_end_sec=float(args["trim_end_sec"]) if args.get("trim_end_sec") is not None else None,
                speed_scale=float(args.get("speed_scale") or 1.0),
                fps=float(args.get("fps") or 30.0),
                mirror=bool(args.get("mirror", False)),
                root_yaw_deg=float(args.get("root_yaw_deg") or 0.0),
                bone_map_overrides=args.get("bone_map_overrides"),
                output_path=args.get("output_path"),
                validate_jassimp=bool(args.get("validate_jassimp", True)),
                cfg=self.cfg,
            )
            record_active_clip(res["output_path"], note=f"MCP import ({res['detected_rig']})", cfg=self.cfg)
            if bool(args.get("render_preview", False)):
                clip_obj = parse_x_file(res["output_path"])
                preview_png = self.cfg.preview_dir / f"{clip_obj.name}_import_preview.png"
                render_contact_sheet(clip_obj, output_path=preview_png, frame_count=6)
                res["preview_png"] = str(preview_png)
            return res

        if name == "verify_mod_animations":
            return verify_mod_animations(
                mod_root=str(args["mod_root"]),
                run_tests=bool(args.get("run_tests", False)),
                check_console=bool(args.get("check_console", False)),
                check_x_math=bool(args.get("check_x_math", True)),
                cfg=self.cfg,
            )

        if name == "workbench":
            action = str(args.get("action") or "start").lower()
            if args.get("clip_a"):
                pa = resolve_clip_path(str(args["clip_a"]), cfg=self.cfg)
                pb = resolve_clip_path(str(args["clip_b"]), cfg=self.cfg) if args.get("clip_b") else None
                record_active_clip(pa, clip_b=pb, note="pushed to workbench", cfg=self.cfg)
            if action == "stop":
                return self.workbench.stop()
            if action == "status":
                st = self.workbench.status()
            else:
                st = self.workbench.start(port=int(args.get("port") or 8765))
            if st.get("url") and (args.get("clip_a") or args.get("clip_b")):
                q = {}
                if args.get("clip_a"):
                    q["clipA"] = str(args["clip_a"])
                if args.get("clip_b"):
                    q["clipB"] = str(args["clip_b"])
                st["open_url"] = f"{st['url']}/?{urlencode(q)}"
            return st

        raise ValueError(f"Unknown tool '{name}'")


def _write_msg(payload: dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def run_stdio_mcp() -> None:
    server = PzAnimStudioServer()
    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue
        if not isinstance(req, dict):
            continue

        req_id = req.get("id")
        method = str(req.get("method") or "")
        params = req.get("params") or {}

        # Notifications have no id and require no response
        if req_id is None:
            continue

        try:
            if method == "initialize":
                _write_msg({
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "result": {
                        "protocolVersion": params.get("protocolVersion") or PROTOCOL_VERSION,
                        "capabilities": {"tools": {}},
                        "serverInfo": {"name": SERVER_NAME, "version": __version__},
                    },
                })
            elif method == "ping":
                _write_msg({"jsonrpc": "2.0", "id": req_id, "result": {}})
            elif method == "tools/list":
                _write_msg({"jsonrpc": "2.0", "id": req_id, "result": {"tools": TOOLS}})
            elif method == "tools/call":
                tool_name = str(params.get("name") or "")
                tool_args = params.get("arguments") or {}
                try:
                    data = server.dispatch(tool_name, tool_args)
                    text = json.dumps(data, indent=2, ensure_ascii=False)
                    _write_msg({
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "result": {"content": [{"type": "text", "text": text}], "isError": False},
                    })
                except Exception as exc:
                    err_text = f"Error in {tool_name}: {exc}\n{traceback.format_exc(limit=3)}"
                    _write_msg({
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "result": {"content": [{"type": "text", "text": err_text}], "isError": True},
                    })
            else:
                _write_msg({
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "error": {"code": -32601, "message": f"Method not found: {method}"},
                })
        except Exception as exc:
            _write_msg({
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32603, "message": str(exc)},
            })
