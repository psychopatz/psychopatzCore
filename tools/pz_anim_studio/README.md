# PZ Anim Studio

Zero-dependency **Project Zomboid Build 42 Animation MCP Server & Isometric Workbench** built for AI-assisted and human-in-the-loop authoring of DirectX ASCII `.x` animations (`xof 0303txt 0032`) and `AnimSets/*.xml` state definitions.

## Features

- **Exact PZ Build 42 `.x` Core (`xformat.py` + `math3d.py`):** Reads and writes vanilla `Bob_*.x` and mod `.x` files with automatic DirectX row-major/conjugate-quaternion conversion, quaternion hemisphere continuity enforcement, and filename-to-`AnimationSet` sync.
- **High-Level AI Authoring (`composer.py`):**
  - `compose_clip`: Bone-masked splicing/layering (`upper_body`, `lower_body`, `left_arm`, `right_arm`, `legs`, `torso`, `head`, `props`), trimming, speed scaling, exact sagittal L<->R mirroring, seamless loop closing, `zero_root_xy`, pelvis offsets, and automatic foot grounding.
  - `apply_pose_edits`: World/local Euler bone deltas with time envelopes, **analytical 2-bone limb IK** (`left_arm`, `right_arm`, `left_leg`, `right_leg`), head `look_at`, and procedural secondary motion (`breath`, `sway`, `bob`).
  - `create_keyframe_clip`: Author brand-new `.x` clips from a declarative JSON keyframe storyboard.
- **Spatial & 2-Actor Diagnostics (`skeleton.py`):** Loop seam errors, pelvis drift, hemisphere flip checks, active bone rankings, and 2-actor contact/clipping analysis.
- **Offline Visual Eyes (`renderer.py` + `workbench.py`):**
  - Headless pure-Python multi-view PNG contact sheets (PZ 45° Isometric + Front + Side) for 1 or 2 actors.
  - Local offline HTML5 Canvas 3D Workbench (`localhost:8765`) with live playback, scrubbing, orbit camera, and 2-actor offset/yaw controls.
- **Build 42 XML Scaffolder & Verifier (`scaffolder.py`):** Generates validated `AnimSets/{player,zombie}/<state>/*.xml` nodes (with upper-body `m_SubStateBoneWeights` presets) and runs `pz_anim_verify.py` + `.x` math sanity audits.

## Quick Usage

```bash
# Start the interactive 3D Skinned Workbench & open browser (auto-syncs AI MCP edits)
./run.sh

# Pre-load a pair of animations right away
./run.sh --clip PNC_CarryIdle --pair PNC_Carried

# Run full test suite
./run.sh test

# Run as stdio MCP server (used by FolderPass)
./run.sh mcp

# Search available vanilla + Workshop clips
./run.sh list Carry

# Inspect a clip
./run.sh inspect PNC_CarryIdle

# Render a 2-actor multi-view PNG contact sheet
./run.sh render PNC_CarryIdle --pair PNC_Carried -o /tmp/carry_preview.png

# Verify a mod's animation chain
./run.sh verify /home/psychopatz/Zomboid/Workshop/ProjectHoomans
```

## FolderPass MCP Registration

Configured in `folderpass-mcp/workspaces.json`:

```json
"pz-anim-studio": {
  "command": "/home/psychopatz/Desktop/Projects/pz-anim-studio/bin/pz-anim-studio",
  "args": ["mcp"]
}
```
