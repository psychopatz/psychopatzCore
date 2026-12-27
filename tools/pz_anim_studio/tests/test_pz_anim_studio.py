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


if __name__ == "__main__":
    unittest.main()
