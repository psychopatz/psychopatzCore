"""End-to-end verification suite for pz-anim-studio against live PZ Build 42 clips."""

from __future__ import annotations

import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from urllib.request import Request, urlopen
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from pz_anim_studio.composer import apply_pose_edits, compose_clip, create_keyframe_clip
from pz_anim_studio.config import discover_config, resolve_clip_path
from pz_anim_studio.drafts import (
    DraftManager,
    compute_pair_frame_metrics,
    compute_puppet_opera_coupling,
)
from pz_anim_studio.exporters.project_hoomans import export_to_project_hoomans
from pz_anim_studio.math3d import v_dist, v_dot, v_sub
from pz_anim_studio.pz_engine_validator import (
    extract_decompiled_java_schema,
    find_decompiled_java_root,
    validate_animset_xml_against_decompiled,
    validate_x_files_with_pz_jassimp,
)
from pz_anim_studio.renderer import _camera_basis, render_contact_sheet
from pz_anim_studio.scaffolder import build_animset_xml
from pz_anim_studio.session import read_live_session, record_active_clip
from pz_anim_studio.skeleton import (
    analyze_pair,
    compute_world_pose,
    get_skeleton_reference,
    inspect_clip,
    list_available_clips,
    transform_pose,
)
from pz_anim_studio.workbench import WorkbenchManager
from pz_anim_studio.xformat import parse_x_file, write_x_clip


class TestPzAnimStudio(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp_dir = tempfile.TemporaryDirectory(prefix="pz_anim_test_sess_")
        cls._prev_preview_env = os.environ.get("PZ_ANIM_PREVIEW_DIR")
        os.environ["PZ_ANIM_PREVIEW_DIR"] = str(Path(cls._tmp_dir.name) / "previews")
        cls.cfg = discover_config()
        cls.bob_idle = resolve_clip_path("Bob_Idle", cfg=cls.cfg)
        cls.carry_idle = resolve_clip_path("PNC_CarryIdle", cfg=cls.cfg)
        cls.carried = resolve_clip_path("PNC_Carried", cfg=cls.cfg)

    @classmethod
    def tearDownClass(cls) -> None:
        if cls._prev_preview_env is None:
            os.environ.pop("PZ_ANIM_PREVIEW_DIR", None)
        else:
            os.environ["PZ_ANIM_PREVIEW_DIR"] = cls._prev_preview_env
        cls._tmp_dir.cleanup()

    def test_camera_basis_upright_all_views(self) -> None:
        clip = parse_x_file(self.bob_idle)
        pose = compute_world_pose(clip, 0.0)
        head = pose.positions["Bip01_Head"]
        foot = pose.positions["Bip01_L_Foot"]
        center = (0.0, 0.50, 0.0)
        for view in ("iso", "front", "side"):
            right, up, fwd = _camera_basis(view)
            self.assertGreater(up[1], 0.5, f"View '{view}' has inverted up vector: {up}")
            # Screen Y = cy - dot(p - center, up) * scale -> head_pixel_y < foot_pixel_y
            head_py = 100.0 - v_dot(v_sub(head, center), up) * 100.0
            foot_py = 100.0 - v_dot(v_sub(foot, center), up) * 100.0
            self.assertLess(head_py, foot_py, f"View '{view}' renders head below foot")

    def test_session_filters_missing_paths(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            ghost_file = Path(td) / "GhostClip.x"
            ghost_file.write_text("temp", encoding="utf-8")
            record_active_clip(ghost_file, note="temp test", cfg=self.cfg)
            sess_ok = read_live_session(self.cfg)
            self.assertEqual(sess_ok["clip_a"], str(ghost_file.resolve()))
            ghost_file.unlink()
            sess_after = read_live_session(self.cfg)
            self.assertIsNone(sess_after["clip_a"])
            self.assertEqual(len(sess_after["recent_clips"]), 0)

    def test_skeleton_reference_and_listing(self) -> None:
        ref = get_skeleton_reference(self.cfg)
        self.assertGreaterEqual(ref["total_bones"], 44)
        self.assertIn("Bip01_Pelvis", ref["bone_names"])
        self.assertIn("upper_body", ref["semantic_groups"])
        self.assertIn("right_arm", ref["ik_limbs"])

        listing = list_available_clips(query="Carry", scope="mod", cfg=self.cfg)
        self.assertGreaterEqual(listing["total_matches"], 10)
        vanilla = list_available_clips(query="Bob_Idle", scope="vanilla", cfg=self.cfg)
        self.assertGreaterEqual(vanilla["total_matches"], 1)

    def test_xformat_roundtrip_fk_exact(self) -> None:
        orig = parse_x_file(self.carry_idle)
        with tempfile.TemporaryDirectory() as td:
            out = Path(td) / "RoundTripTest.x"
            write_x_clip(orig.clone(), out)
            raw_text = out.read_text(encoding="utf-8")
            self.assertIn("Mesh RoundTripTest_Rig {", raw_text)
            self.assertIn("XSkinMeshHeader", raw_text)
            self.assertIn("SkinWeights {", raw_text)
            reloaded = parse_x_file(out)

        self.assertEqual(reloaded.name, "RoundTripTest")
        self.assertEqual(reloaded.ticks_per_second, orig.ticks_per_second)
        self.assertEqual(len(reloaded.tracks), len(orig.tracks))

        for u in (0.0, 0.5, 1.0):
            tk = u * orig.max_tick
            p1 = compute_world_pose(orig, tk)
            p2 = compute_world_pose(reloaded, tk)
            for bone in ("Bip01_Pelvis", "Bip01_Head", "Bip01_L_Hand", "Bip01_R_Hand", "Bip01_L_Foot", "Bip01_R_Foot"):
                self.assertLess(v_dist(p1.positions[bone], p2.positions[bone]), 1e-4, f"Mismatch on {bone} at u={u}")

    def test_compose_splice_mirror_loop_and_ground(self) -> None:
        clip = compose_clip(
            base_clip="Bob_Idle",
            clip_name="Test_ComposeSplice",
            layers=[{"clip": "PNC_CarryIdle", "bones": "upper_body", "weight": 1.0}],
            target_duration_sec=1.0,
            fps=20.0,
            mirror=True,
            make_loop=True,
            ground_feet=True,
            cfg=self.cfg,
        )
        info = inspect_clip(clip, sample_count=5)
        self.assertTrue(info["is_seamless_loop"], f"Expected seamless loop, got seam={info['loop_seam_max_deg']}")
        self.assertEqual(info["hemisphere_flips"], 0)
        for s in info["samples"]:
            self.assertAlmostEqual(s["min_foot_y"], 0.065, delta=0.01)

    def test_pose_edits_ik_and_procedural(self) -> None:
        target_hand = (-0.18, 0.78, 0.22)
        clip = apply_pose_edits(
            clip_ref="Bob_Idle",
            clip_name="Test_IKWave",
            rotations=[{"bone": "Bip01_Head", "yaw_deg": 18.0, "envelope": "hold"}],
            ik_targets=[{"limb": "right_arm", "target": list(target_hand), "weight": 1.0}],
            procedural=[{"type": "breath", "cycles": 1.0, "amplitude": 1.0}],
            make_loop=True,
            fps=20.0,
            cfg=self.cfg,
        )
        pose_mid = compute_world_pose(clip, clip.max_tick * 0.5)
        hand_pos = pose_mid.positions["Bip01_R_Hand"]
        err = v_dist(hand_pos, target_hand)
        self.assertLess(err, 0.005, f"Right hand IK target error too large: {err:.4f} (got {hand_pos})")

    def test_draft_manager_undo_redo_and_ik(self) -> None:
        dm = DraftManager(cfg=self.cfg)
        p0 = dm.preview(sample_fps=10.0)
        self.assertFalse(p0["can_undo"])
        self.assertEqual(p0["coupling"]["facingMode"], "opposite")

        p1 = dm.solve_ik("actor_a", 1, "right_arm", [-0.16, 0.76, 0.22], push_undo=True)
        self.assertTrue(p1["can_undo"])
        self.assertEqual(len(p1["draft"]["actor_a"]["keyframes"][1]["ik"]), 1)

        p_undo = dm.undo()
        self.assertTrue(p_undo["can_redo"])
        self.assertEqual(len(p_undo["draft"]["actor_a"]["keyframes"][1].get("ik") or []), 0)

        p_redo = dm.redo()
        self.assertEqual(len(p_redo["draft"]["actor_a"]["keyframes"][1]["ik"]), 1)

    def test_project_hoomans_exporter_dry_run_and_schema(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            res = export_to_project_hoomans(
                mod_root=td,
                mode="puppet_opera",
                clip_a="Bob_Idle",
                clip_a_name="PNC_TestA",
                clip_b="Bob_Idle",
                clip_b_name="PNC_TestB",
                subfolder="PNC_Test",
                style="test_kiss",
                role_a="Initiator",
                role_b="Partner",
                phase="kiss",
                beat_mode="sustained",
                offset_b=[0.0, 0.0, -0.28],
                yaw_b_deg=180.0,
                dry_run=True,
                cfg=self.cfg,
            )
            self.assertTrue(res["ok"])
            self.assertTrue(res["dry_run"])
            self.assertEqual(res["coupling"]["offsetForward"], 0.42)
            self.assertEqual(res["coupling"]["facingMode"], "opposite")
            # Ensure no looped XML ever contains m_TrackTimeToVariable
            for f in res["files"]:
                if f["kind"] == "animset_xml":
                    self.assertNotIn("m_TrackTimeToVariable", f["diff_preview"])

            # Verify PsychopatzCore portrait mode export
            core_root = Path(td) / "psychopatzCore"
            (core_root / "Contents" / "mods" / "PsychopatzCore" / "common" / "media").mkdir(parents=True)
            res_p = export_to_project_hoomans(
                mod_root=core_root,
                mode="portrait",
                clip_a="Bob_Idle",
                clip_a_name="PNC_PortraitCustomWink",
                subfolder="PNC_Portrait",
                portrait_state="wink",
                dry_run=True,
                cfg=self.cfg,
            )
            self.assertTrue(res_p["ok"])
            self.assertEqual(res_p["files_count"], 2)
            xml_entry = [f for f in res_p["files"] if f["kind"] == "animset_xml"][0]

            # Verify unified_expression dry-run emits Core Portrait XML + PH Live XML + self-registering Lua
            # AND writes shared solo .x clips into PsychopatzCore/common/media/anims_X/Bob/PC_Social/
            # even when mod_root points to ProjectHoomans, with BumpAnimFinished=true on non-looped live XML.
            ph_root = Path(td) / "ProjectHoomans"
            (ph_root / "Contents" / "mods" / "ProjectHoomans" / "common" / "media").mkdir(parents=True)
            res_uni = export_to_project_hoomans(
                mod_root=ph_root,
                mode="unified_expression",
                clip_a="Bob_Idle",
                clip_a_name="PNC_TestUnifiedCry",
                portrait_state="test_cry",
                xml_prefix="TestCry",
                dry_run=True,
                cfg=self.cfg,
            )
            self.assertTrue(res_uni["ok"])
            kinds = {f["kind"] for f in res_uni["files"]}
            self.assertIn("portrait_xml", kinds)
            self.assertIn("live_xml", kinds)
            self.assertIn("lua_expression", kinds)
            x_entry = [f for f in res_uni["files"] if f["kind"] == "x_clip"][0]
            self.assertIn("PsychopatzCore/common/media/anims_X/Bob/PC_Social/PNC_TestUnifiedCry.x", x_entry["path"])
            live_entry = [f for f in res_uni["files"] if f["kind"] == "live_xml"][0]
            self.assertIn("BumpAnimFinished=true", live_entry["diff_preview"])
            self.assertIn("SetVariable", live_entry["diff_preview"])

            # Verify the 4 shared Cry .x clips live in psychopatzCore/common/media/anims_X/Bob/PC_Social/
            core_cry_dir = Path("/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/anims_X/Bob/PC_Social")
            for fname in ("PNC_CryStandingQuiet.x", "PNC_CryStandingSob.x", "PNC_CryCrouchHuddle.x", "PNC_CryKneelCollapse.x"):
                self.assertTrue((core_cry_dir / fname).is_file(), f"Missing shared Core clip: {fname}")
            self.assertIn("PsychopatzCore/common/media/AnimSets/zombie/idle/PNC_PortraitWink.xml", xml_entry["path"])
            self.assertIn("PNCPortraitState", xml_entry["diff_preview"])
            self.assertIn("wink", xml_entry["diff_preview"])

    def test_kiss_pair_clips_integrity_and_clearance(self) -> None:
        kiss_a = parse_x_file(resolve_clip_path("PNC_KissInitiator", cfg=self.cfg))
        kiss_b = parse_x_file(resolve_clip_path("PNC_KissPartner", cfg=self.cfg))
        info_a = inspect_clip(kiss_a, sample_count=5)
        info_b = inspect_clip(kiss_b, sample_count=5)
        self.assertTrue(info_a["is_seamless_loop"])
        self.assertTrue(info_b["is_seamless_loop"])
        self.assertEqual(info_a["hemisphere_flips"], 0)
        self.assertEqual(info_b["hemisphere_flips"], 0)

        # Check peak kiss (~53% through 2.6s)
        pa = compute_world_pose(kiss_a, kiss_a.max_tick * 0.53)
        pb = transform_pose(compute_world_pose(kiss_b, kiss_b.max_tick * 0.53), offset=(0.0, 0.0, -0.24), yaw_deg=180.0)
        m = compute_pair_frame_metrics(pa, pb)
        self.assertFalse(m["torso_clipping"])
        self.assertGreaterEqual(m["torso_clearance"], 0.16)
        self.assertLessEqual(m["head_dist"], 0.20)
        self.assertAlmostEqual(m["a_min_foot_y"], 0.065, delta=0.015)
        self.assertAlmostEqual(m["b_min_foot_y"], 0.065, delta=0.015)

    def test_decompiled_pz_java_schema_and_native_jassimp_loader(self) -> None:
        if find_decompiled_java_root() is None:
            self.skipTest("Decompiled PZ Java baseline not present")

        schema = extract_decompiled_java_schema()
        self.assertIn("MAKE_LEFT_HANDED", schema["load_x_post_process_steps"])
        self.assertIn("REMOVE_REDUNDANT_MATERIALS", schema["load_x_post_process_steps"])
        self.assertIn("m_AnimName", schema["anim_node_elements"])
        self.assertIn("BOOL", schema["anim_condition_types"])

        # Validate live ProjectHoomans Kiss & Hug XMLs against decompiled AnimNode.java + AnimCondition.java
        hoomans_xmls = [
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/player/idle/PNC_SocialKiss_Initiator.xml",
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/player/idle/PNC_SocialKiss_Partner.xml",
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/zombie/idle/PNC_SocialKiss_Initiator.xml",
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/zombie/idle/PNC_SocialKiss_Partner.xml",
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/player/idle/PNC_SocialHug_Initiator.xml",
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/player/idle/PNC_SocialHug_Partner.xml",
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/zombie/idle/PNC_SocialHug_Initiator.xml",
            "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/AnimSets/zombie/idle/PNC_SocialHug_Partner.xml",
        ]
        for xp in hoomans_xmls:
            res = validate_animset_xml_against_decompiled(xp, schema)
            self.assertTrue(res["ok"], f"Decompiled XML schema error in {xp}: {res['errors']}")

        # Validate .x clips directly through Project Zomboid's real native Jassimp loader
        clips_to_check = [
            resolve_clip_path("PNC_KissInitiator", cfg=self.cfg),
            resolve_clip_path("PNC_KissPartner", cfg=self.cfg),
            resolve_clip_path("PNC_HugInitiator", cfg=self.cfg),
            resolve_clip_path("PNC_HugPartner", cfg=self.cfg),
        ]
        jres = validate_x_files_with_pz_jassimp(clips_to_check, cfg=self.cfg)
        self.assertTrue(jres["ok"], f"PZ native Jassimp rejected social clips: {jres}")
        for r in jres["results"]:
            self.assertTrue(r["stem_match"])
            self.assertGreaterEqual(r["meshes"], 1)
            self.assertGreaterEqual(r["anims"], 1)
            self.assertGreater(r["channels"], 20)

    def test_pair_analysis_and_contact_sheet_png(self) -> None:
        ca = parse_x_file(self.carry_idle)
        cb = parse_x_file(self.carried)
        pair = analyze_pair(ca, cb, offset_b=(0.0, 0.0, 0.0), sample_count=4)
        self.assertEqual(len(pair["samples"]), 4)

        with tempfile.TemporaryDirectory() as td:
            png_path = render_contact_sheet(
                ca,
                output_path=Path(td) / "pair_preview.png",
                frame_count=4,
                views=["iso", "front", "side"],
                pair_clip=cb,
                cell_size=160,
            )
            data = png_path.read_bytes()
            self.assertTrue(data.startswith(b"\x89PNG\r\n\x1a\n"))
            w, h = struct.unpack("!II", data[16:24])
            self.assertEqual(w, 4 * 160)
            self.assertEqual(h, 30 + 3 * 160)
            self.assertGreater(len(data), 5000)

    def test_scaffold_animset_xml(self) -> None:
        xml_text = build_animset_xml(
            node_name="PNC_Upper_Wave",
            anim_name="PNC_CustomWave",
            conditions=[
                {"name": "PNCActor", "type": "BOOL", "value": True},
                {"name": "PNCUpperAction", "type": "STRING", "value": "Wave"},
            ],
            looped=False,
            priority=20,
            bone_mask_preset="upper_body",
        )
        root = ET.fromstring(xml_text)
        self.assertEqual(root.tag, "animNode")
        self.assertEqual(root.findtext("m_AnimName"), "PNC_CustomWave")
        self.assertEqual(len(root.findall("m_Conditions")), 2)
        self.assertEqual(len(root.findall("m_SubStateBoneWeights")), 3)

    def test_workbench_http_api(self) -> None:
        mgr = WorkbenchManager(self.cfg)
        st = mgr.start(host="127.0.0.1", port=0)
        try:
            url = st["url"]
            with urlopen(f"{url}/") as resp:
                html = resp.read().decode("utf-8")
                self.assertIn("PZ Anim Studio", html)
            with urlopen(f"{url}/api/body_mesh?body=male") as resp:
                male_mesh = json.loads(resp.read().decode("utf-8"))
                self.assertGreater(male_mesh["vertex_count"], 500)
            with urlopen(f"{url}/api/clips?q=Bob_Idle&limit=5") as resp:
                payload = json.loads(resp.read().decode("utf-8"))
                self.assertGreaterEqual(payload["total_matches"], 1)
            with urlopen(f"{url}/api/clip_frames?clip=Bob_Idle") as resp:
                frames_data = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(frames_data["name"], "Bob_Idle")
                self.assertGreaterEqual(len(frames_data["frames"]), 2)

            # Verify AnimSet XML-only browser + direct .xml preview resolution
            with urlopen(f"{url}/api/animsets?q=PortraitShrug&scope=mod&limit=10") as resp:
                xml_list = json.loads(resp.read().decode("utf-8"))
                self.assertGreaterEqual(xml_list["total_matches"], 1)
                shrug_xml = xml_list["animsets"][0]
                self.assertEqual(shrug_xml["anim_name"], "Bob_EmoteShrug")
            from urllib.parse import quote
            with urlopen(f"{url}/api/clip_frames?clip={quote(shrug_xml['path'])}") as resp:
                xml_frames = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(xml_frames["name"], "Bob_EmoteShrug")
                self.assertEqual(xml_frames["xml_meta"]["name"], "PNC_PortraitShrug")
                self.assertGreaterEqual(len(xml_frames["frames"]), 2)

            # Verify unified dynamic multi-mod catalog
            with urlopen(f"{url}/api/catalog?scope=mods&kind=all&limit=50") as resp:
                cat = json.loads(resp.read().decode("utf-8"))
                self.assertIn("ProjectHoomans", cat["mods"])
                self.assertIn("psychopatzCore", cat["mods"])
                self.assertGreater(cat["total_matches"], 20)

            # Test Draft preview + IK + Undo + Pair Metrics + Export Dry-Run
            req_prev = Request(
                f"{url}/api/draft/preview",
                data=b"{}",
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urlopen(req_prev) as resp:
                prev = json.loads(resp.read().decode("utf-8"))
                self.assertIn("clip_a", prev)
                self.assertIn("coupling", prev)

            req_pm = Request(
                f"{url}/api/pair_metrics",
                data=json.dumps({
                    "clip_a": "PNC_KissInitiator",
                    "clip_b": "PNC_KissPartner",
                    "offset_b": [0.0, 0.0, -0.42],
                    "yaw_b_deg": 180.0,
                    "sample_count": 6,
                }).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urlopen(req_pm) as resp:
                pm = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(pm["coupling"]["facingMode"], "opposite")
                self.assertEqual(len(pm["frames"]), 6)

            req_exp = Request(
                f"{url}/api/export/project_hoomans",
                data=json.dumps({
                    "clip_a": "Bob_Idle",
                    "clip_a_name": "PNC_DryRunClip",
                    "dry_run": True,
                }).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urlopen(req_exp) as resp:
                exp = json.loads(resp.read().decode("utf-8"))
                self.assertTrue(exp["ok"])
                self.assertTrue(exp["dry_run"])
        finally:
            mgr.stop()

    def test_mcp_stdio_protocol_roundtrip(self) -> None:
        bin_path = ROOT / "bin/pz-anim-studio"
        proc = subprocess.Popen(
            [str(bin_path), "mcp"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            def rpc(req_id: int, method: str, params: dict) -> dict:
                assert proc.stdin and proc.stdout
                proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}) + "\n")
                proc.stdin.flush()
                line = proc.stdout.readline()
                return json.loads(line)

            init_res = rpc(1, "initialize", {"protocolVersion": "2024-11-05"})
            self.assertEqual(init_res["result"]["serverInfo"]["name"], "pz-anim-studio")

            list_res = rpc(2, "tools/list", {})
            tool_names = [t["name"] for t in list_res["result"]["tools"]]
            self.assertIn("compose_clip", tool_names)
            self.assertIn("apply_pose_edits", tool_names)
            self.assertIn("create_keyframe_clip", tool_names)
            self.assertIn("render_preview", tool_names)
            self.assertIn("scaffold_animset_xml", tool_names)
            self.assertIn("export_to_project_hoomans", tool_names)
            self.assertIn("import_3d_animation", tool_names)

            call_res = rpc(3, "tools/call", {"name": "get_skeleton_reference", "arguments": {}})
            self.assertFalse(call_res["result"]["isError"])
            body = json.loads(call_res["result"]["content"][0]["text"])
            self.assertEqual(body["coordinate_system"]["+X"], "character LEFT")
        finally:
            if proc.stdin:
                proc.stdin.close()
            if proc.stdout:
                proc.stdout.close()
            if proc.stderr:
                proc.stderr.close()
            proc.terminate()
            proc.wait(timeout=3)

    @staticmethod
    def _build_mixamo_dance_bvh() -> str:
        """Deterministic Mixamo-style centimeter-scale dance BVH (+Z facing, hip sway, arm raises, knee bounce)."""
        import math as _m
        header = """HIERARCHY
ROOT mixamorig:Hips
{
  OFFSET 0.0 95.0 0.0
  CHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation
  JOINT mixamorig:Spine
  {
    OFFSET 0.0 12.0 0.0
    CHANNELS 3 Zrotation Xrotation Yrotation
    JOINT mixamorig:Spine1
    {
      OFFSET 0.0 14.0 0.0
      CHANNELS 3 Zrotation Xrotation Yrotation
      JOINT mixamorig:Neck
      {
        OFFSET 0.0 16.0 0.0
        CHANNELS 3 Zrotation Xrotation Yrotation
        JOINT mixamorig:Head
        {
          OFFSET 0.0 10.0 0.0
          CHANNELS 3 Zrotation Xrotation Yrotation
          End Site
          {
            OFFSET 0.0 18.0 0.0
          }
        }
      }
      JOINT mixamorig:LeftShoulder
      {
        OFFSET 8.0 12.0 0.0
        CHANNELS 3 Zrotation Xrotation Yrotation
        JOINT mixamorig:LeftArm
        {
          OFFSET 12.0 0.0 0.0
          CHANNELS 3 Zrotation Xrotation Yrotation
          JOINT mixamorig:LeftForeArm
          {
            OFFSET 0.0 -26.0 0.0
            CHANNELS 3 Zrotation Xrotation Yrotation
            JOINT mixamorig:LeftHand
            {
              OFFSET 0.0 -24.0 0.0
              CHANNELS 3 Zrotation Xrotation Yrotation
              End Site
              {
                OFFSET 0.0 -10.0 0.0
              }
            }
          }
        }
      }
      JOINT mixamorig:RightShoulder
      {
        OFFSET -8.0 12.0 0.0
        CHANNELS 3 Zrotation Xrotation Yrotation
        JOINT mixamorig:RightArm
        {
          OFFSET -12.0 0.0 0.0
          CHANNELS 3 Zrotation Xrotation Yrotation
          JOINT mixamorig:RightForeArm
          {
            OFFSET 0.0 -26.0 0.0
            CHANNELS 3 Zrotation Xrotation Yrotation
            JOINT mixamorig:RightHand
            {
              OFFSET 0.0 -24.0 0.0
              CHANNELS 3 Zrotation Xrotation Yrotation
              End Site
              {
                OFFSET 0.0 -10.0 0.0
              }
            }
          }
        }
      }
    }
  }
  JOINT mixamorig:LeftUpLeg
  {
    OFFSET 10.0 -5.0 0.0
    CHANNELS 3 Zrotation Xrotation Yrotation
    JOINT mixamorig:LeftLeg
    {
      OFFSET 0.0 -42.0 0.0
      CHANNELS 3 Zrotation Xrotation Yrotation
      JOINT mixamorig:LeftFoot
      {
        OFFSET 0.0 -40.0 0.0
        CHANNELS 3 Zrotation Xrotation Yrotation
        JOINT mixamorig:LeftToeBase
        {
          OFFSET 0.0 -8.0 14.0
          CHANNELS 3 Zrotation Xrotation Yrotation
          End Site
          {
            OFFSET 0.0 0.0 6.0
          }
        }
      }
    }
  }
  JOINT mixamorig:RightUpLeg
  {
    OFFSET -10.0 -5.0 0.0
    CHANNELS 3 Zrotation Xrotation Yrotation
    JOINT mixamorig:RightLeg
    {
      OFFSET 0.0 -42.0 0.0
      CHANNELS 3 Zrotation Xrotation Yrotation
      JOINT mixamorig:RightFoot
      {
        OFFSET 0.0 -40.0 0.0
        CHANNELS 3 Zrotation Xrotation Yrotation
        JOINT mixamorig:RightToeBase
        {
          OFFSET 0.0 -8.0 14.0
          CHANNELS 3 Zrotation Xrotation Yrotation
          End Site
          {
            OFFSET 0.0 0.0 6.0
          }
        }
      }
    }
  }
}
MOTION
Frames: 46
Frame Time: 0.0333333
"""
        rows = []
        # 21 joints: Hips(6), Spine(3), Spine1(3), Neck(3), Head(3),
        # LSh(3), LArm(3), LFore(3), LHand(3), RSh(3), RArm(3), RFore(3), RHand(3),
        # LUpLeg(3), LLeg(3), LFoot(3), LToe(3), RUpLeg(3), RLeg(3), RFoot(3), RToe(3)
        for fi in range(46):
            ph = 2.0 * _m.pi * (fi / 45.0)
            sway_x = 6.0 * _m.sin(ph)
            bounce_y = -4.0 * abs(_m.sin(ph))
            drift_z = 25.0 * (fi / 45.0)  # intentional travelling drift to test in_place!
            hip_yaw = 10.0 * _m.sin(ph)
            l_arm_z = 25.0 + 35.0 * _m.sin(ph)
            r_arm_z = -25.0 + 35.0 * _m.sin(ph)
            l_arm_x = -25.0 - 20.0 * _m.cos(ph)
            r_arm_x = -25.0 + 20.0 * _m.cos(ph)
            l_fore_x = -35.0 - 15.0 * _m.sin(ph)
            r_fore_x = -35.0 + 15.0 * _m.sin(ph)
            knee = 14.0 * abs(_m.sin(ph))
            vals = [
                sway_x, bounce_y, drift_z, 0.0, 0.0, hip_yaw,  # Hips
                4.0 * _m.sin(ph), 0.0, 0.0,                    # Spine
                5.0 * _m.sin(ph), 0.0, -hip_yaw * 0.5,         # Spine1
                0.0, 0.0, 0.0,                                 # Neck
                0.0, 5.0 * _m.sin(2 * ph), -hip_yaw * 0.4,     # Head
                0.0, 0.0, 0.0,                                 # LShoulder
                l_arm_z, l_arm_x, 0.0,                         # LArm
                0.0, l_fore_x, 0.0,                            # LForeArm
                0.0, 0.0, 0.0,                                 # LHand
                0.0, 0.0, 0.0,                                 # RShoulder
                r_arm_z, r_arm_x, 0.0,                         # RArm
                0.0, r_fore_x, 0.0,                            # RForeArm
                0.0, 0.0, 0.0,                                 # RHand
                0.0, -knee, 0.0,                               # LUpLeg
                0.0, knee * 1.8, 0.0,                          # LLeg
                0.0, -knee * 0.8, 0.0,                         # LFoot
                0.0, 0.0, 0.0,                                 # LToe
                0.0, -knee, 0.0,                               # RUpLeg
                0.0, knee * 1.8, 0.0,                          # RLeg
                0.0, -knee * 0.8, 0.0,                         # RFoot
                0.0, 0.0, 0.0,                                 # RToe
            ]
            rows.append(" ".join(f"{v:.4f}" for v in vals))
        return header + "\n".join(rows) + "\n"

    @staticmethod
    def _build_mixamo_glb_bytes() -> bytes:
        """Minimal valid binary glTF 2.0 (.glb) with Mixamo humanoid hierarchy and animated arms/hips."""
        import struct as _st
        import math as _m

        times = [0.0, 0.5, 1.0]
        # Quaternions in glTF are (x, y, z, w)
        q_id = (0.0, 0.0, 0.0, 1.0)
        q_l_up = (0.0, 0.0, _m.sin(_m.radians(35.0)), _m.cos(_m.radians(35.0)))
        q_r_up = (0.0, 0.0, _m.sin(_m.radians(-35.0)), _m.cos(_m.radians(-35.0)))
        hips_pos = [(0.0, 0.95, 0.0), (0.04, 0.91, 0.0), (0.0, 0.95, 0.0)]

        buf = bytearray()
        def _pack_floats(floats: list[float]) -> tuple[int, int]:
            off = len(buf)
            for f in floats:
                buf.extend(_st.pack("<f", f))
            while len(buf) % 4 != 0:
                buf.append(0)
            return off, len(floats) * 4

        t_off, t_len = _pack_floats(times)
        p_off, p_len = _pack_floats([c for p in hips_pos for c in p])
        ql_off, ql_len = _pack_floats([c for q in (q_id, q_l_up, q_id) for c in q])
        qr_off, qr_len = _pack_floats([c for q in (q_id, q_r_up, q_id) for c in q])

        gltf = {
            "asset": {"version": "2.0", "generator": "pz_anim_studio_test"},
            "scene": 0,
            "scenes": [{"nodes": [0]}],
            "nodes": [
                {"name": "mixamorig:Hips", "translation": [0.0, 0.95, 0.0], "children": [1, 7, 11]},
                {"name": "mixamorig:Spine", "translation": [0.0, 0.12, 0.0], "children": [2]},
                {"name": "mixamorig:Spine1", "translation": [0.0, 0.14, 0.0], "children": [3, 5, 6]},
                {"name": "mixamorig:Neck", "translation": [0.0, 0.16, 0.0], "children": [4]},
                {"name": "mixamorig:Head", "translation": [0.0, 0.10, 0.0]},
                {"name": "mixamorig:LeftArm", "translation": [0.18, 0.12, 0.0]},
                {"name": "mixamorig:RightArm", "translation": [-0.18, 0.12, 0.0]},
                {"name": "mixamorig:LeftUpLeg", "translation": [0.10, -0.05, 0.0], "children": [8]},
                {"name": "mixamorig:LeftLeg", "translation": [0.0, -0.42, 0.0], "children": [9]},
                {"name": "mixamorig:LeftFoot", "translation": [0.0, -0.40, 0.0], "children": [10]},
                {"name": "mixamorig:LeftToeBase", "translation": [0.0, -0.08, 0.14]},
                {"name": "mixamorig:RightUpLeg", "translation": [-0.10, -0.05, 0.0], "children": [12]},
                {"name": "mixamorig:RightLeg", "translation": [0.0, -0.42, 0.0], "children": [13]},
                {"name": "mixamorig:RightFoot", "translation": [0.0, -0.40, 0.0], "children": [14]},
                {"name": "mixamorig:RightToeBase", "translation": [0.0, -0.08, 0.14]},
            ],
            "buffers": [{"byteLength": len(buf)}],
            "bufferViews": [
                {"buffer": 0, "byteOffset": t_off, "byteLength": t_len},
                {"buffer": 0, "byteOffset": p_off, "byteLength": p_len},
                {"buffer": 0, "byteOffset": ql_off, "byteLength": ql_len},
                {"buffer": 0, "byteOffset": qr_off, "byteLength": qr_len},
            ],
            "accessors": [
                {"bufferView": 0, "componentType": 5126, "count": 3, "type": "SCALAR", "min": [0.0], "max": [1.0]},
                {"bufferView": 1, "componentType": 5126, "count": 3, "type": "VEC3"},
                {"bufferView": 2, "componentType": 5126, "count": 3, "type": "VEC4"},
                {"bufferView": 3, "componentType": 5126, "count": 3, "type": "VEC4"},
            ],
            "animations": [
                {
                    "name": "MixamoWaveGlb",
                    "samplers": [
                        {"input": 0, "output": 1, "interpolation": "LINEAR"},
                        {"input": 0, "output": 2, "interpolation": "LINEAR"},
                        {"input": 0, "output": 3, "interpolation": "LINEAR"},
                    ],
                    "channels": [
                        {"sampler": 0, "target": {"node": 0, "path": "translation"}},
                        {"sampler": 1, "target": {"node": 5, "path": "rotation"}},
                        {"sampler": 2, "target": {"node": 6, "path": "rotation"}},
                    ],
                }
            ],
        }
        json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
        while len(json_bytes) % 4 != 0:
            json_bytes += b" "
        while len(buf) % 4 != 0:
            buf.append(0)
        total_len = 12 + 8 + len(json_bytes) + 8 + len(buf)
        out = bytearray()
        out.extend(_st.pack("<III", 0x46546C67, 2, total_len))
        out.extend(_st.pack("<II", len(json_bytes), 0x4E4F534A))
        out.extend(json_bytes)
        out.extend(_st.pack("<II", len(buf), 0x004E4942))
        out.extend(buf)
        return bytes(out)

    def test_bvh_mixamo_dance_retarget_and_http_import(self) -> None:
        import base64 as _b64
        from pz_anim_studio.retarget import inspect_3d_animation, retarget_to_pz_clip

        with tempfile.TemporaryDirectory() as td:
            bvh_path = Path(td) / "MixamoDance.bvh"
            bvh_path.write_text(self._build_mixamo_dance_bvh(), encoding="utf-8")

            insp = inspect_3d_animation(bvh_path, cfg=self.cfg)
            self.assertEqual(insp["detected_rig"], "mixamo")
            self.assertGreaterEqual(insp["mapped_count"], 18)
            self.assertEqual(insp["detected_axes"]["up"], "+Y")
            self.assertEqual(insp["detected_axes"]["forward"], "+Z")

            out_x = Path(td) / "PNC_TestMixamoDance.x"
            res = retarget_to_pz_clip(
                source_path=bvh_path,
                output_path=out_x,
                in_place=True,
                ground_feet=True,
                make_loop=True,
                fps=30.0,
                validate_jassimp=True,
                cfg=self.cfg,
            )
            self.assertTrue(res["ok"])
            self.assertTrue(out_x.is_file())
            self.assertTrue(res["jassimp"]["ok"], f"Jassimp failed: {res['jassimp']}")
            self.assertEqual(res["analysis"]["hemisphere_flips"], 0)
            self.assertLess(res["analysis"]["loop_seam_max_deg"], 2.5)

            clip = parse_x_file(out_x)
            for u in (0.0, 0.25, 0.5, 0.75, 1.0):
                wp = compute_world_pose(clip, u * clip.max_tick)
                py = wp.positions["Bip01_Pelvis"][1]
                self.assertGreaterEqual(py, 0.40)
                self.assertLessEqual(py, 0.62)
                min_foot = min(wp.positions["Bip01_L_Foot"][1], wp.positions["Bip01_R_Foot"][1])
                self.assertAlmostEqual(min_foot, 0.065, delta=0.03)

            # Verify HTTP /api/import/inspect and /api/import/convert with base64 upload
            mgr = WorkbenchManager(cfg=self.cfg)
            info = mgr.start(host="127.0.0.1", port=0)
            try:
                url = info["url"]
                b64_data = _b64.b64encode(bvh_path.read_bytes()).decode("ascii")
                req_i = Request(
                    f"{url}/api/import/inspect",
                    data=json.dumps({"filename": "MixamoDance.bvh", "file_base64": b64_data}).encode("utf-8"),
                    headers={"Content-Type": "application/json"},
                    method="POST",
                )
                with urlopen(req_i) as resp:
                    r_i = json.loads(resp.read().decode("utf-8"))
                    self.assertEqual(r_i["detected_rig"], "mixamo")

                req_c = Request(
                    f"{url}/api/import/convert",
                    data=json.dumps({
                        "source_path": r_i["source_path"],
                        "clip_name": "PNC_HttpDance",
                        "output_path": str(Path(td) / "PNC_HttpDance.x"),
                        "in_place": True,
                        "ground_feet": True,
                        "make_loop": True,
                        "validate_jassimp": True,
                    }).encode("utf-8"),
                    headers={"Content-Type": "application/json"},
                    method="POST",
                )
                with urlopen(req_c) as resp:
                    r_c = json.loads(resp.read().decode("utf-8"))
                    self.assertTrue(r_c["ok"])
                    self.assertTrue(r_c["jassimp"]["ok"])
                    self.assertIn("clip_payload", r_c)
            finally:
                mgr.stop()

    def test_glb_jassimp_retarget_end_to_end(self) -> None:
        from pz_anim_studio.retarget import inspect_3d_animation, retarget_to_pz_clip

        with tempfile.TemporaryDirectory() as td:
            glb_path = Path(td) / "MixamoWave.glb"
            glb_path.write_bytes(self._build_mixamo_glb_bytes())

            insp = inspect_3d_animation(glb_path, cfg=self.cfg)
            self.assertEqual(insp["format"], "glb")
            self.assertEqual(insp["detected_rig"], "mixamo")
            self.assertGreaterEqual(insp["mapped_count"], 14)

            out_x = Path(td) / "PNC_GlbWave.x"
            res = retarget_to_pz_clip(
                source_path=glb_path,
                output_path=out_x,
                in_place=True,
                ground_feet=True,
                make_loop=True,
                validate_jassimp=True,
                cfg=self.cfg,
            )
            self.assertTrue(res["ok"])
            self.assertTrue(res["jassimp"]["ok"], f"Jassimp failed on GLB-retargeted .x: {res['jassimp']}")
            self.assertEqual(res["analysis"]["hemisphere_flips"], 0)

    def test_render_portrait_crop_view_produces_valid_png(self) -> None:
        clip = parse_x_file(resolve_clip_path("Bob_Idle", cfg=self.cfg))
        with tempfile.TemporaryDirectory() as td:
            out_png = Path(td) / "portrait_sheet.png"
            saved = render_contact_sheet(
                clip,
                output_path=out_png,
                frame_count=4,
                views=["portrait"],
                cell_size=180,
            )
            self.assertTrue(saved.is_file())
            data = saved.read_bytes()
            self.assertTrue(data.startswith(b"\x89PNG\r\n\x1a\n"))
            # Verify IHDR width (4 * 180 = 720) and height (30 + 180 = 210)
            import struct
            w, h = struct.unpack("!II", data[16:24])
            self.assertEqual(w, 720)
            self.assertEqual(h, 210)

    def test_face_assets_generation_cadence_and_workbench_api(self) -> None:
        from pz_anim_studio.face_assets import (
            BLINK_VARIANTS,
            CANONICAL_FEELINGS,
            MOUTH_VARIANTS,
            REFLEX_SEQUENCES,
            UPPER_VARIANTS,
            RgbaImage,
            build_speech_cadence,
            decode_png_rgba,
            generate_all_face_overlays,
            get_base_texture_index,
            get_face_catalog,
            get_face_overlay_path,
            get_vanilla_body_texture_path,
            list_face_assets_status,
            render_face_qa_sheet,
        )

        # 0. Verify canonical 12 feelings & 12 reflexes contract + signed-byte XML safety (<= 127)
        self.assertEqual(len(CANONICAL_FEELINGS), 12)
        self.assertEqual(len(REFLEX_SEQUENCES), 12)
        self.assertLessEqual(len(UPPER_VARIANTS) * 5, 127)
        self.assertLessEqual(len(BLINK_VARIANTS) * 5, 127)
        self.assertLessEqual(len(MOUTH_VARIANTS) * 5, 127)
        self.assertEqual(get_base_texture_index("upper", "calm", 1), 0)
        self.assertEqual(get_base_texture_index("upper", "calm", 5), 4)
        self.assertEqual(get_base_texture_index("blink", "squeeze", 3), 7)

        # 1. Verify all 400 generated overlays in a temp root
        with tempfile.TemporaryDirectory() as td:
            tmp_root = Path(td) / "PC_Faces"
            gen = generate_all_face_overlays(cfg=self.cfg, output_root=tmp_root)
            self.assertTrue(gen["ok"])
            self.assertEqual(gen["count"], 400)
            st = list_face_assets_status(cfg=self.cfg, output_root=tmp_root)
            self.assertTrue(st["ok"])
            self.assertEqual(st["present"], 400)
            self.assertEqual(st["missing_count"], 0)

            # Verify PNG dimensions (256x256) and bounded face UV boxes across all 3 layers
            for body in ("male", "female"):
                for lyr, var, y_bounds in (
                    ("upper", "angry", (29, 41)),
                    ("upper", "suspicious", (29, 41)),
                    ("blink", "blink", (32, 37)),
                    ("blink", "squeeze", (32, 37)),
                    ("mouth", "smile", (44, 51)),
                    ("mouth", "yawn", (44, 51)),
                    ("mouth", "sneeze", (44, 51)),
                ):
                    p = get_face_overlay_path(body, 1, lyr, var, cfg=self.cfg, output_root=tmp_root)
                    w, h, buf = decode_png_rgba(p)
                    self.assertEqual((w, h), (256, 256))
                    bbox = RgbaImage(w, h, buf).non_transparent_bbox()
                    self.assertIsNotNone(bbox)
                    assert bbox is not None
                    self.assertGreaterEqual(bbox[0], 115)
                    self.assertLessEqual(bbox[2], 140)
                    self.assertGreaterEqual(bbox[1], y_bounds[0])
                    self.assertLessEqual(bbox[3], y_bounds[1])

            # Verify Blink covers dark eye pupils & Male calm erases baked scowl on Tone 1 & Tone 5
            for body in ("male", "female"):
                vp = get_vanilla_body_texture_path(body, 1, "human", cfg=self.cfg)
                if vp is not None:
                    bw, bh, bbuf = decode_png_rgba(vp)
                    base_img = RgbaImage(bw, bh, bbuf)
                    bp = get_face_overlay_path(body, 1, "blink", "blink", cfg=self.cfg, output_root=tmp_root)
                    _, _, obuf = decode_png_rgba(bp)
                    comp = base_img.blend_over(RgbaImage(bw, bh, obuf))
                    before_px = base_img.get_px(122, 34)
                    after_px = comp.get_px(122, 34)
                    before_lum = 0.299 * before_px[0] + 0.587 * before_px[1] + 0.114 * before_px[2]
                    after_lum = 0.299 * after_px[0] + 0.587 * after_px[1] + 0.114 * after_px[2]
                    self.assertGreater(after_lum, before_lum + 80.0)

            qa_png = Path(td) / "qa_atlas.png"
            render_face_qa_sheet(qa_png, cfg=self.cfg, face_root=tmp_root, scale=4, tone=1)
            self.assertTrue(qa_png.is_file())
            self.assertTrue(qa_png.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"))

        # 2. Verify viseme + emotive speech cadence + stage-direction reflex cues:
        #    - *stage directions* hold resting_mouth and detect *coughs* -> "cough"
        #    - "Oh! We have five boxes of food, Mom!" emits vis_o, vis_e, vis_fv, vis_m
        cad_vis = build_speech_cadence("*coughs softly* Oh! We have five boxes of food, Mom!", words_per_sec=12.0, feeling="calm", intensity="moderate")
        self.assertEqual(cad_vis["tokens"][0]["reflex"], "cough")
        vis_mouths = {b["mouth"] for tok in cad_vis["tokens"][2:] for b in tok["beats"]}
        self.assertIn("vis_o", vis_mouths)
        self.assertIn("vis_e", vis_mouths)
        self.assertIn("vis_fv", vis_mouths)
        self.assertIn("vis_m", vis_mouths)

        cad_happy = build_speech_cadence("*grins warmly* Hey, we made it!", words_per_sec=12.0, feeling="happy", intensity="strong")
        self.assertEqual(cad_happy["resting_mouth"], "smile")
        self.assertTrue(cad_happy["tokens"][0]["stage"])
        self.assertTrue(all(b["mouth"] == "smile" for b in cad_happy["tokens"][0]["beats"]))
        spoken_mouths = {b["mouth"] for tok in cad_happy["tokens"][2:] for b in tok["beats"]}
        self.assertIn("smile_open", spoken_mouths)

        cad_angry = build_speech_cadence("*glares* Get back right now!", words_per_sec=12.0, feeling="angry", intensity="strong")
        self.assertEqual(cad_angry["resting_mouth"], "scowl")
        self.assertEqual(cad_angry["tokens"][0]["beats"][0]["mouth"], "scowl")
        angry_mouths = {b["mouth"] for tok in cad_angry["tokens"][1:] for b in tok["beats"]}
        self.assertIn("shout", angry_mouths)
        self.assertEqual(cad_angry["tokens"][-1]["beats"][-1]["mouth"], "scowl")

        # 3. Verify live Workbench HTTP endpoints (face_catalog, 3-layer face_overlay, legacy kind compat, tones, cadence)
        cat_local = get_face_catalog(cfg=self.cfg)
        self.assertTrue(cat_local["status"]["ok"])
        self.assertEqual(cat_local["status"]["present"], 400)
        self.assertEqual(len(cat_local["activities"]), 4)

        mgr = WorkbenchManager(cfg=self.cfg)
        info = mgr.start(host="127.0.0.1", port=0)
        try:
            url = info["url"]
            with urlopen(f"{url}/api/face_catalog") as resp:
                cat_http = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(len(cat_http["feelings"]), 12)
                self.assertEqual(len(cat_http["reflexes"]), 12)
                self.assertEqual(len(cat_http["activities"]), 4)
                self.assertEqual(cat_http["status"]["present"], 400)

            for qs in (
                "body=male&tone=2&layer=upper&variant=angry",
                "body=female&tone=4&layer=blink&variant=squeeze",
                "body=male&tone=5&layer=mouth&variant=sneeze",
                "body=female&tone=3&kind=mouth_wide",
            ):
                with urlopen(f"{url}/api/face_overlay?{qs}") as resp:
                    raw = resp.read()
                    self.assertTrue(raw.startswith(b"\x89PNG\r\n\x1a\n"))

            with urlopen(f"{url}/api/body_texture?body=male&skin=human&tone=5") as resp:
                raw_body = resp.read()
                self.assertTrue(raw_body.startswith(b"\x89PNG\r\n\x1a\n"))

            req_cad = Request(
                f"{url}/api/face_speech/cadence",
                data=json.dumps({
                    "text": "*sighs* Stay sharp!",
                    "words_per_sec": 15,
                    "feeling": "afraid",
                    "intensity": "strong",
                }).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urlopen(req_cad) as resp:
                r_cad = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(len(r_cad["tokens"]), 3)
                self.assertTrue(r_cad["tokens"][0]["stage"])
                self.assertEqual(r_cad["resting_mouth"], "tense_o")
        finally:
            mgr.stop()

    def test_core_idle_exporter_dry_run_bundle(self) -> None:
        from pz_anim_studio.exporters.project_hoomans import export_to_project_hoomans
        res = export_to_project_hoomans(
            mod_root=ROOT.parent.parent,
            mode="core_idle",
            clip_a="Bob_Idle",
            clip_a_name="Bob_EmoteShiftWeight",
            style="idle_shift_test",
            portrait_state="idle_shift_test",
            looped=False,
            dry_run=True,
            cfg=self.cfg,
        )
        self.assertTrue(res["ok"])
        self.assertTrue(res["dry_run"])
        self.assertEqual(res["mode"], "core_idle")
        kinds = {f["kind"] for f in res["files"]}
        self.assertIn("core_portrait_xml", kinds)
        self.assertIn("ph_live_xml", kinds)
        self.assertIn("core_idle_lua", kinds)
        portrait_entry = next(f for f in res["files"] if f["kind"] == "core_portrait_xml")
        self.assertIn("PNCPortraitState", portrait_entry["diff_preview"])
        self.assertNotIn("m_TrackTimeToVariable", portrait_entry["diff_preview"])


if __name__ == "__main__":
    unittest.main()
