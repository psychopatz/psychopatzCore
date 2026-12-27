# PZ Anim Studio

Three.js 3D **Project Zomboid Build 42 Animation Studio, MCP Server & Mod Exporter** located in `psychopatzCore/tools/pz_anim_studio`. Built for AI-assisted and human-in-the-loop authoring of DirectX ASCII `.x` animations (`xof 0303txt 0032`), `AnimSets/*.xml` nodes, ProjectHoomans Puppet Opera / Animation Scenes, and PsychopatzCore Portraits.

> **For AI Agents / Future LLMs:** Read [LLM_GUIDE.md](LLM_GUIDE.md) first for exact PZ Build 42 coordinate conventions (`-Z` forward, `1.5×` world-to-model coupling scale), zero-clipping IK rules, native Jassimp requirements, and the mandatory verification checklist.

## Features

- **Three.js 3D Web Studio (`frontend/` + `workbench.py`):**
  - Real `THREE.SkinnedMesh` (`MaleBody.x` / `FemaleBody.x`) with **In-Game PZ Skin Textures** (`MaleBody01.png`, `FemaleBody01.png`, zombie skins), hardware depth buffer, orbit/pan/zoom, camera presets (`PZ Iso`, `Front`, `Side`, `Back`, `Top`, `Close-Up`), and `TransformControls` (`Rotate [E]`, `IK [G]`, `Place B [P]`).
  - **Unified Multi-Mod Animations Library:** Dynamically indexes `.x` clips and XML-only `AnimSets` across all Workshop mods and vanilla PZ with **Newest / Oldest / A → Z** sorting, relative age tags, and one-click `↻` disk refresh.
  - **Live Puppet Opera Parity & 2-Actor Playback:** Reads live `PNC.Choreography.Blueprints` directly from ProjectHoomans Lua, auto-pairs complementary roles with exact `1.5×` PZ tile coupling, and includes Walk-In Approach preview.
  - **Dual-Actor Dope-Sheet Timeline:** Lockstep scrubbing, Undo/Redo, Onion-Skinning, Mirror L↔R, Seamless Loop, Ground Feet, and live bidirectional `LIVE SYNC` with MCP edits.
- **Exact PZ Build 42 `.x` Core (`xformat.py` + `math3d.py` + `pz_engine_validator.py`):**
  - Exact FK round-trip (`< 1e-4`), quaternion hemisphere continuity, Jassimp-compliant `Mesh` + `XSkinMeshHeader` + `SkinWeights`, and native `libjassimp64.so` validation against PZ's own JVM.
- **High-Level AI Authoring (`composer.py` + `drafts.py`):**
  - `create_keyframe_clip`, `compose_clip`, `apply_pose_edits`, analytical 2-bone limb IK, head `look_at`, procedural secondary motion, and 2-actor contact/clearance diagnostics.
- **Mod Exporter (`exporters/project_hoomans.py`):**
  - Exports directly to `ProjectHoomans` (`puppet_opera`, `animation_scene`, `upper_action`, `animation_pack`) and `PsychopatzCore` (`portrait`).

## Quick Usage

```bash
# Start the interactive 3D Web Studio (auto-builds frontend if needed)
./run.sh

# Pre-load a 2-actor pair right away
./run.sh --clip PNC_KissInitiator --pair PNC_KissPartner

# Run full test suite (including native PZ Jassimp validation)
./run.sh test

# Run as stdio MCP server (used by FolderPass)
./run.sh mcp

# Verify a mod's animation chain
./run.sh verify /home/psychopatz/Zomboid/Workshop/ProjectHoomans
```

## FolderPass MCP Registration

Configured in `/home/psychopatz/Desktop/Apps/folderpass-mcp/workspaces.json`:

```json
"pz-anim-studio": {
  "command": "/home/psychopatz/Zomboid/Workshop/psychopatzCore/tools/pz_anim_studio/bin/pz-anim-studio",
  "args": ["mcp"]
}
```
