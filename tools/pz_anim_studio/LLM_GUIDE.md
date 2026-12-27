# PZ Anim Studio — LLM Authoring & Integration Guide

This guide documents the verified ground truth, coordinate math, engine constraints, and mod integration contracts for authoring Project Zomboid Build 42 animations with `pz_anim_studio` (`psychopatzCore/tools/pz_anim_studio`).

> **Core Principle (Downstream Parity):** `ProjectHoomans` (and `PsychopatzCore`) Lua definitions are the **single source of truth**. `pz_anim_studio` acts as a downstream harness that reads live Puppet Opera blueprints directly from Lua (`_load_live_opera_blueprints`) and exports engine-verified `.x` + `AnimSets/*.xml` + Lua definitions back into the mods.

---

## 1. Verified Coordinate & Scale Ground Truth

Verified directly against `MaleBody.x`, `FemaleBody.x`, `Bob_Idle.x`, and decompiled `zombie/core/skinnedmodel/model/Model.java`:

| Axis / Metric | Exact PZ Build 42 Value | Notes |
|---|---|---|
| `+X` | Character **LEFT** | `Bip01_L_UpperArm ≈ +0.101`, `Bip01_R_UpperArm ≈ -0.095` |
| `+Y` | **UP** | `feet ≈ 0.065`, `pelvis ≈ 0.505`, `spine1 ≈ 0.663`, `head ≈ 0.825` |
| **`-Z`** | Character **FORWARD** | Toes, chest, and face point toward **`-Z`** (NOT `+Z`!). |
| Opposite-facing Actor B | `offset_b = (0, 0, -d)`, `yaw_b_deg = 180.0` | Places Actor B directly in front of Actor A facing back toward Actor A. |
| World-to-Model Scale | `model_xz = pz_tiles / 1.5`, `model_y = pz_z / 0.6` | Therefore `coupling.offsetForward (PZ tiles) = -offset_b[2] * 1.5` and `coupling.offsetRight = -offset_b[0] * 1.5`. |

### Quick Coupling Reference (`offset_b` ↔ Puppet Opera `coupling.offsetForward`)
- **Intimate / Kiss (`0.24` model units):** `offset_b = (0, 0, -0.24)` ↔ `offsetForward = 0.36` PZ tiles (`Head Dist ≈ 0.138`, `Torso Clear ≈ 0.205 OK`).
- **Warm Hug (`0.26` model units):** `offset_b = (0, 0, -0.26)` ↔ `offsetForward = 0.39` PZ tiles.
- **Standard Social (`0.36` model units):** `offset_b = (0, 0, -0.36)` ↔ `offsetForward = 0.54` PZ tiles.

---

## 2. Bone Rotation Axes & Natural Posing Rules

### `Bip01_Head` Local Axes (`composer.py`)
- **`pitch_deg > 0`**: Nods chin **UP** (counter-pitch `+21°..+23.5°` when `Spine + Spine1 + Neck` lean forward so faces stay level instead of bonking foreheads).
- **`yaw_deg > 0`**: Turns head to character's **RIGHT**.
- **`roll_deg > 0`**: Tilts head **SIDEWAYS** toward character's **RIGHT** shoulder.
  - **2-Actor Kiss Rule:** Apply **same-sign** `roll_deg` (`+17°..+25°` on `Bip01_Head` + `+4°..+7°` on `Bip01_Neck`) on **both** opposite-facing actors. Because Actor B is rotated `180°`, both tilting to their own right produces **opposite world tilts (`/ \`)**, clearing noses naturally!

### Zero-Clipping 2-Bone IK Rules
- **IK targets the WRIST (`Bip01_L_Hand` / `Bip01_R_Hand`), NOT the fingertips.** The palm and fingers extend another `~0.06–0.07m` beyond the wrist.
- Always leave **`0.035–0.045m` clearance** in front of the target body surface and angle the wrist (`pitch_deg: +16..+20`, `yaw_deg: ∓12..16`) so the palm lays flat on the surface instead of stabbing into it:
  - **Partner hands on Initiator's shoulders** (at `offZ = -0.24`): `x = ±0.138`, `y = 0.735..0.742`, `z = -0.114..-0.116`.
  - **Initiator hands on Partner's hips** (at `offZ = -0.24`): `x = ±0.138`, `y = 0.525..0.532`, `z = -0.172..-0.176`.
  - **Hands covering own face (crying):** keep wrists `~0.095–0.110m` in front of `Bip01_Head` (`z ≈ head_z - 0.105`, `x ≈ ±0.088`).

### Choosing Authentic Vanilla Base Clips
Prefer grounding custom animations on real vanilla Build 42 base clips so legs, knees, and ankles stay anatomically authentic:
- **Standing:** `Bob_Idle` (`ground_feet=True`, `feet_y = 0.065`)
- **Low Crouch:** `Bob_IdleLowSneak` (`ground_feet=False`, already grounded at `Pelvis y = 0.192`)
- **Kneeling:** `Bob_IdleHammering_Kneel` (`ground_feet=False`, already grounded at `Pelvis y = 0.213`, right knee on floor, left foot planted)
- **Sitting:** `Bob_SitGround_Idle` (`ground_feet=False`)

---

## 3. Native PZ Engine & Format Constraints (Non-Negotiable)

1. **Jassimp Material Requirement (`xformat.py`):** PZ's `FileTask_LoadAnimation.loadX` calls `Jassimp.importFile` with `MAKE_LEFT_HANDED | REMOVE_REDUNDANT_MATERIALS`. Every exported `.x` file **must** contain a lightweight `Mesh <ClipName>_Rig` + `XSkinMeshHeader` + `SkinWeights` block (automatically emitted by `serialize_x_clip`), otherwise PZ throws `java.io.IOException: No materials remaining`.
2. **Quaternion & Header Hygiene:** Keep `AnimationSet <Name>` synced to the filename stem, enforce quaternion hemisphere continuity (`0` flips), and maintain exact FK round-trip fidelity (`< 1e-4`).
3. **AnimSet XML Loop Trap:** **Never** put `<m_TrackTimeToVariable>` on a `<m_Looped>true</m_Looped>` AnimSet node.
4. **Kahlua2 (Lua 5.1) Safety:** Any edited/generated Lua must have `0` errors in `pz_verify.py --kahlua --severity ERROR` (no `goto`, no bitwise ops, no unavailable sandbox globals like `next`, lazy-resolve cross-mod globals).

---

## 4. Export Contracts by Pipeline

### A. 2-Actor Paired Scenes (ProjectHoomans Puppet Opera)
- **Clips:** `ProjectHoomans/Contents/mods/ProjectHoomans/common/media/anims_X/Bob/PNC_Social/<ClipName>.x`
- **AnimSets:** `common/media/AnimSets/{player,zombie}/idle/<XmlPrefix>_<Role>.xml`
  - Conditions: `PNC_AnimActive=true`, `PNC_AnimStyle=<style>`, `PNC_AnimRole=<Initiator|Partner>`, `PNC_AnimPhase=<phase>`, `m_Priority=110`, `m_Looped=false` (for timed/once beats).
- **Lua Registration:** `42.23/media/lua/shared/PNC/Core/Choreography/PNC_Choreography_Blueprints_Builtins.lua`
  - Register both `player_npc` (`local_player` + `nearby_live_npc`) and `npc_npc` (`nearby_live_npc` + `nearby_live_npc`) using `dedicatedSocialPairBlueprint(...)` with exact `offsetForward`, `durationMs`, `style`, `phase`, `initiatorClip`, `partnerClip`.
  - Helper: `export_to_project_hoomans(..., mode="puppet_opera")`.

### B. Single-NPC Reactions & Conversation Scenes (ProjectHoomans AnimationScenes)
- **Clips:** `common/media/anims_X/Bob/PNC_Social/<ClipName>.x`
- **AnimSets:** `common/media/AnimSets/zombie/bumped/PNC_Anim_<BumpName>.xml`
  - Conditions: `PNCActor` (`BOOL = true`) and `BumpType` (`STRING = PNC_<BumpName>`).
  - **One-shot (`repeatMode = "once"`):** `<m_Looped>false</m_Looped>` + `<m_Events>` setting `BumpAnimFinished=true` at `End`.
  - **Sustained loop (`repeatMode = "loop"`):** `<m_Looped>true</m_Looped>`, no `BumpAnimFinished` end event, and `keepManagedUseless = true` + `interrupts = { movement = true, combat = true, externalBump = true, abstract = true }` in Lua.
- **Lua Registration:** `42.23/media/lua/shared/PNC/Core/Visuals/PNC_AnimationSceneDefinitions_Base.lua` (`PNC.AnimationScenes.Register("social.<id>", { bump = "<BumpName>", pool = "...", ... })`).

### C. Portrait Animations (PsychopatzCore)
- Export target `psychopatzCore` via `mode="portrait"` using `PNCPortrait` / `PNCPortraitState` AnimSet conditions.

### D. Conversation ↔ Live-Body & Puppet Opera Bridge
- **Channel Gating (`PsychopatzConversationChannel.lua`):** `in_person` grants `physicalContact = true`; `radio` sets `physicalContact = false`. Never allow 2-actor physical acts or live-body world gestures over radio.
- **Core Performance Contract (`PsychopatzPerformanceCues.lua` / `PsychopatzPerformancePipeline.lua`):** Cues may carry `choreographyEvent` (+ optional `choreographyContext`). `Pipeline` invokes `sink.performChoreography(actorID, body, cue, ctx)` only when `Channel.HasCapability(channel, "physicalContact") == true`, gracefully falling back to solo `performBody` or portrait + voice if declined or on radio.
- **ProjectHoomans Bridge (`PNC_Choreography_ConversationBridge.lua`):** Single authority called by both `PNC_NPCVoice` (`performChoreography`) and `Input_Actions_Social` (`SOCIAL_HUG` / `SOCIAL_KISS` from `SocialProvider.lua`). Picks affinity-appropriate variants via `TriggerRegistry.PickBest`, hides the conversation window while the 2-actor act plays, and restores it via `PNC_Choreography_Client_Transport` on `COMPLETED`/`ABORTED`.
- **Studio Exporter `convo_hook`:** `export_to_project_hoomans` returns a `convo_hook` snippet for `puppet_opera` and `animation_scene` modes with the exact `TriggerRegistry` / `PNC_PresentationAnimations` registration key.

---

## 5. Importing & Auto-Retargeting 3D Animations (`.fbx`, `.glb`/`.gltf`, `.bvh`, `.dae`)

`pz_anim_studio` converts standard humanoid animations into PZ Build 42 `.x` **without Blender** or pip dependencies:
- **Decoders (`pz_anim_studio/importers/`):**
  - `bvh_reader.py` — Pure-Python `.bvh` decoder (arbitrary `CHANNELS` Euler order, `OFFSET`, `End Site`).
  - `jassimp_reader.py` — Cached `PzJassimpExtract.java` runner against PZ's `jre64/bin/java` + `projectzomboid.jar` + `natives/libjassimp64.so` for `.fbx`, `.glb`, `.gltf`, `.dae` (multi-take aware).
- **World-Space Retargeting (`pz_anim_studio/retarget.py`):**
  - Auto-strips prefixes (`mixamorig:`, `Armature|`, `Character1_`, `ValveBiped.`, etc.) and detects `mixamo`, `unity_vrm`, `unreal`, `bvh_cmu`, or `pz_bip01` (with `bone_map_overrides` support and 5-finger → `Finger0`/`Finger1` collapse).
  - Builds orthogonal basis matrix $M$ mapping `(src_left, src_up, src_forward)` → PZ `(+X, +Y, -Z)` and conjugates world deltas via $R_{\Delta,\text{pz}}(t) = M \cdot (R_{\text{src}}(t) R_{\text{src,rest}}^T) \cdot M^T$ (always $\det = +1$, preserving left-arm abduction and yaw across right-handed Mixamo/glTF/BVH and left-handed PZ rigs).
  - Scales root displacement by `0.505 / src_hips_y` and chains `composer.py` post-processing (`in_place`, `ground_feet`, `make_loop`, `mirror`, `arm_rest_roll_deg`) + native PZ Jassimp validation.
- **Entrypoints:**
  - **Web UI:** Click **Import 3D** in the top toolbar (`ImportDrawer.tsx`, drag-and-drop or local path, **Dance Loop Preset**, instant preview, one-click **Export to ProjectHoomans →**).
  - **MCP:** `import_3d_animation` (supports `inspect_only=true`, full retarget, `render_preview`, `validate_jassimp`).
  - **CLI:** `./run.sh import <file.fbx|file.glb|file.bvh> -o out.x --in-place --ground-feet --loop` (or `--inspect`).

---

## 6. Mandatory Verification Workflow (Before Finishing Any Animation)

Run **all 5 checks** after authoring or modifying animations:

1. **Native PZ Jassimp Validation** (runs PZ's actual `jre64/bin/java` + `projectzomboid.jar` + `libjassimp64.so`):
   ```bash
   PYTHONPATH=/home/psychopatz/Zomboid/Workshop/psychopatzCore/tools/pz_anim_studio python3 -c "
   from pathlib import Path
   from pz_anim_studio.pz_engine_validator import validate_x_files_with_pz_jassimp
   res = validate_x_files_with_pz_jassimp([Path('/path/to/Clip.x')])
   assert res['ok'], res
   "
   ```
2. **Mod Animation Chain & Blueprint Verification** (`0` errors):
   ```bash
   python3 /home/psychopatz/Desktop/Projects/Zomboid-devSkills/.agents/skills/pz-anim-verify/scripts/pz_anim_verify.py \
     --mod-root /home/psychopatz/Zomboid/Workshop/ProjectHoomans
   ```
3. **Kahlua2 Lint** on any edited Lua (`0` errors):
   ```bash
   python3 /home/psychopatz/.agents/skills/pz-verify/scripts/pz_verify.py \
     --file /path/to/EditedFile.lua --kahlua --severity ERROR
   ```
4. **Studio Test Suite** (`16/16` passing):
   ```bash
   /home/psychopatz/Zomboid/Workshop/psychopatzCore/tools/pz_anim_studio/run.sh test
   ```
5. **Visual 3D Studio Inspection (with Textured Skins ON):**
   - Launch `./run.sh --no-browser --port 8766` (or reuse running server).
   - Open `http://127.0.0.1:8766/?clipA=<ClipA>&clipB=<ClipB>&offZ=-0.24&yawB=180` (omit `clipB` for single-actor).
   - Enable **In-Game PZ Skin Texture (Face & Body)**, pause at peak frame, inspect **PZ Iso**, **Side**, and **Close-Up** views for:
     - Upright grounded feet (`Feet Y ≈ 0.065`)
     - Zero hand/finger/arm/torso mesh clipping
     - Clear silhouette from PZ's 45° isometric camera
     - `0` browser console errors

---

## 7. Studio Architecture Quick Map

- `pz_anim_studio/importers/` — `bvh_reader.py` (pure-Python `.bvh`) & `jassimp_reader.py` (native PZ `libjassimp64.so` extractor for `.fbx`/`.glb`/`.gltf`/`.dae`).
- `pz_anim_studio/retarget.py` — Auto-rig detector (`mixamo`/`unity_vrm`/`unreal`/`bvh_cmu`/`pz_bip01`) and world-space delta retargeter onto `Bip01`.
- `pz_anim_studio/xformat.py` — Exact DirectX `.x` parser/serializer (+ Jassimp dummy `Mesh`/`SkinWeights`).
- `pz_anim_studio/composer.py` — `create_keyframe_clip`, `compose_clip`, `apply_pose_edits`, analytical 2-bone IK.
- `pz_anim_studio/drafts.py` — In-memory Dual-Actor drafts, Undo/Redo, live metrics, `1.5×` PZ coupling conversion.
- `pz_anim_studio/workbench.py` — HTTP server, live Lua blueprint parity, newest-first multi-mod catalog (`/api/catalog`), `/api/import/{inspect,convert}`, cached sampled frames, body textures (`/api/body_texture`).
- `pz_anim_studio/exporters/project_hoomans.py` — Exporters for Puppet Opera, Animation Scenes, Upper-Body Actions, Packs, and PsychopatzCore Portraits (with `convo_hook` hints).
- `pz_anim_studio/pz_engine_validator.py` — Decompiled PZ Java XML schema checker + native `libjassimp64.so` `.x` validator.
- `frontend/src/{App,Viewport3D,Timeline,ExportDrawer,ImportDrawer,skinning,api,types}.tsx|ts` — Vite + React + TypeScript + Three.js 3D Web Studio (`npm run build` outputs to `frontend/dist/`).
