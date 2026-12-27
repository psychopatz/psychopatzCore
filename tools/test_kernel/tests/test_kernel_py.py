#!/usr/bin/env python3
"""Unit and negative guardrail tests for psychopatzCore/tools/test_kernel/py/."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CORE_ROOT = Path(__file__).resolve().parents[3]
if str(CORE_ROOT) not in sys.path:
    sys.path.insert(0, str(CORE_ROOT))

from tools.test_kernel.py.b42_contract_extractor import extract_contract
from tools.test_kernel.py.b42_signature_guard import DEFAULT_JAVA_ROOT, validate_signatures
from tools.test_kernel.py.b42_update_audit import diff_contracts, scan_impact
from tools.test_kernel.py.bench_compare import compare_reports, parse_bench_reports, save_baselines
from tools.test_kernel.py.manifest_builder import build_manifest
from tools.test_kernel.py.tier0_gates import (
    check_b42_contract_freshness,
    check_b42_event_names,
    check_b42_global_arity,
    check_b42_instanceof_exposure,
    check_domain_test_hygiene,
    check_strict_sort_comparators,
)
from tools.test_kernel.py.unified_runner import build_test_env, resolve_lua_binary, run_repo_tests


class TestKernelPythonSuite(unittest.TestCase):
    def test_lua_kernel_selftest_passes_under_lua51(self) -> None:
        lua_bin = resolve_lua_binary(None)
        env = build_test_env(CORE_ROOT, CORE_ROOT, verbose=True, profile="all")
        selftest = CORE_ROOT / "tools/test_kernel/tests/test_kernel_lua_selftest.lua"
        proc = subprocess.run(
            [lua_bin, str(selftest)],
            cwd=str(CORE_ROOT),
            env=env,
            capture_output=True,
            text=True,
            timeout=20,
        )
        self.assertEqual(proc.returncode, 0, msg=f"Lua selftest failed:\n{proc.stdout}\n{proc.stderr}")

    def test_b42_signature_guard_passes_real_fakes_against_decompiler(self) -> None:
        fakes = CORE_ROOT / "tools/test_kernel/lua/pz_boundary_fakes.lua"
        ok, checked, violations, status = validate_signatures(fakes, DEFAULT_JAVA_ROOT)
        self.assertTrue(ok, msg=f"B42 signature mismatch: {status} | {violations}")
        if DEFAULT_JAVA_ROOT.is_dir():
            self.assertGreater(checked, 40, "expected real B42 Java method validation coverage")

    def test_b42_signature_guard_catches_injected_invalid_method(self) -> None:
        if not DEFAULT_JAVA_ROOT.is_dir():
            self.skipTest("Decompiled B42 Java baseline not present on this host")
        with tempfile.TemporaryDirectory() as tmp:
            bad_fakes = Path(tmp) / "bad_fakes.lua"
            bad_fakes.write_text(
                "-- @b42-class GameTime.java\n"
                "function Fakes.BadGameTime()\n"
                "    return {\n"
                "        getWorldAgeHours = function() return 1 end,\n"
                "        getTotallyFakeNonExistentB42Method = function() return 0 end,\n"
                "    }\n"
                "end\n",
                encoding="utf-8",
            )
            ok, checked, violations, _status = validate_signatures(bad_fakes, DEFAULT_JAVA_ROOT)
            self.assertFalse(ok)
            self.assertEqual(checked, 2)
            self.assertEqual(len(violations), 1)
            self.assertEqual(violations[0].method, "getTotallyFakeNonExistentB42Method")

    def test_tier0_hygiene_gates_catch_all_forbidden_patterns(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            dom = repo / "tests/domains/work"
            dom.mkdir(parents=True)
            bad = dom / "pnc_w2_bad_test.lua"
            bad.write_text(
                'local p = "Contents/mods/ProjectHoomans/42.20/media/lua/shared/X.lua"\n'
                "table.sort(items)\n"
                "PNC.Tasking = {}\n",
                encoding="utf-8",
            )
            results = {r.name: r for r in check_domain_test_hygiene(repo)}
            self.assertFalse(results["bare_table_sort"].passed)
            self.assertFalse(results["hardcoded_runtime_version"].passed)
            self.assertFalse(results["phase_named_files"].passed)
            self.assertFalse(results["first_party_mocks"].passed)

            # Annotated fault-injection file should pass first_party_mocks
            allowed = dom / "clean_fault_test.lua"
            allowed.write_text(
                "-- @allow-fault-injection: test error handling seam\n"
                "PNC.Tasking = {}\n"
                "table.sort(items, function(a, b) return a < b end)\n",
                encoding="utf-8",
            )
            results_clean = {r.name: r for r in check_domain_test_hygiene(repo, [allowed])}
            self.assertTrue(results_clean["bare_table_sort"].passed)
            self.assertTrue(results_clean["hardcoded_runtime_version"].passed)
            self.assertTrue(results_clean["phase_named_files"].passed)
            self.assertTrue(results_clean["first_party_mocks"].passed)

    def test_manifest_builder_indexes_domains_and_modules(self) -> None:
        manifest = build_manifest(CORE_ROOT)
        self.assertEqual(manifest["schema"], "psychopatz.test-manifest.v1")
        self.assertEqual(manifest["repo"], "psychopatzCore")
        self.assertRegex(manifest["active_runtime"], r"^42\.\d+$")
        self.assertGreater(len(manifest["module_index"]), 50)
        self.assertGreater(len(manifest.get("case_index", {})), 100)

    def test_locate_and_case_filter_and_quiet_log_capture(self) -> None:
        lua_bin = resolve_lua_binary(None)
        env = build_test_env(CORE_ROOT, CORE_ROOT, verbose=False, profile="all")

        # --locate finds a known test case in psychopatzCore
        rc_locate = run_repo_tests(CORE_ROOT, ["--locate", "actor_identity"])
        self.assertEqual(rc_locate, 0)

        # --case runs only matching domain suite cleanly
        rc_case = run_repo_tests(CORE_ROOT, ["--case", "actor_identity", "--skip-tier0"])
        self.assertEqual(rc_case, 0)

        # Quiet per-case capture suppresses passing print noise and emits failing logs
        with tempfile.TemporaryDirectory() as tmp:
            suite_file = Path(tmp) / "capture_check_test.lua"
            suite_file.write_text(
                'local T = require("tools.test_kernel.lua.kernel")\n'
                'T.suite("capture_check", function()\n'
                '    T.test("passing_noisy_case", function()\n'
                '        print("NOISY_PASS_LOG_LINE")\n'
                '        T.equal(1, 1)\n'
                '    end)\n'
                '    T.test("failing_noisy_case", function()\n'
                '        print("FAIL_CONTEXT_LOG_LINE")\n'
                '        T.equal(1, 2, "forced failure")\n'
                '    end)\n'
                'end)\n'
                'T.finish("capture_check")\n',
                encoding="utf-8",
            )
            proc = subprocess.run(
                [lua_bin, str(suite_file)],
                cwd=str(CORE_ROOT),
                env=env,
                capture_output=True,
                text=True,
                timeout=20,
            )
            self.assertNotEqual(proc.returncode, 0)
            combined = proc.stdout + "\n" + proc.stderr
            self.assertNotIn("NOISY_PASS_LOG_LINE", combined)
            self.assertIn("FAIL_CONTEXT_LOG_LINE", combined)

    def test_b42_contract_extractor_audit_and_freshness_gate(self) -> None:
        fresh = check_b42_contract_freshness(CORE_ROOT)
        self.assertTrue(fresh.passed, msg=fresh.summary)
        if not DEFAULT_JAVA_ROOT.is_dir():
            self.skipTest("Decompiled B42 Java baseline not present on this host")

        contract = extract_contract(DEFAULT_JAVA_ROOT, CORE_ROOT / "tools/test_kernel/lua/pz_boundary_fakes.lua")
        self.assertGreater(len(contract["exposed_classes"]), 900)
        self.assertGreater(len(contract["events"]), 200)
        self.assertGreater(len(contract["global_api"]), 500)
        self.assertEqual(contract["global_mod_data_block_size"], 524288)

        # Negative audit proof: removing a mod-used global API classifies as BREAKING
        fake_new = {
            **contract,
            "global_api": {k: v for k, v in contract["global_api"].items() if k != "sendServerCommand"},
        }
        diff = diff_contracts(contract, fake_new)
        self.assertIn("sendServerCommand", diff["global_api"]["removed"])
        impact = scan_impact(diff, CORE_ROOT.parent)
        breaking_syms = {entry["symbol"] for entry in impact["breaking"]}
        self.assertIn("sendServerCommand", breaking_syms)

        # Tier 0 b42_event_names catches non-existent Events.OnGameExit while allowing real/custom events
        with tempfile.TemporaryDirectory() as tmp:
            fake_repo = Path(tmp)
            mod_file = fake_repo / "Contents/mods/TestMod/media/lua/shared/BadEvent.lua"
            mod_file.parent.mkdir(parents=True)
            mod_file.write_text("Events.OnGameExit.Add(function() end)\n", encoding="utf-8")
            bad_res = check_b42_event_names(fake_repo, CORE_ROOT, target_files=[mod_file])
            self.assertFalse(bad_res.passed)
            self.assertTrue(any("OnGameExit" in d for d in bad_res.details))

            mod_file.write_text(
                'LuaEventManager.AddEvent("OnCustomTestEvent")\n'
                "Events.OnMainMenuEnter.Add(function() end)\n"
                "Events.OnCustomTestEvent.Add(function() end)\n",
                encoding="utf-8",
            )
            good_res = check_b42_event_names(fake_repo, CORE_ROOT, target_files=[mod_file])
            self.assertTrue(good_res.passed, msg=good_res.details)

            # Tier 0 b42_instanceof_exposure flags unexposed Alarm without typeof/getClassSimpleName
            mod_file.write_text('if instanceof(x, "Alarm") then return true end\n', encoding="utf-8")
            self.assertFalse(check_b42_instanceof_exposure(fake_repo, CORE_ROOT, target_files=[mod_file]).passed)
            mod_file.write_text(
                'if instanceof(x, "Alarm") or getClassSimpleName(x) == "Alarm" then return true end\n',
                encoding="utf-8",
            )
            self.assertTrue(check_b42_instanceof_exposure(fake_repo, CORE_ROOT, target_files=[mod_file]).passed)

            # Tier 0 b42_global_arity catches wrong argument count on sendServerCommand
            mod_file.write_text('sendServerCommand("onlyOneArg")\n', encoding="utf-8")
            self.assertFalse(check_b42_global_arity(fake_repo, CORE_ROOT, target_files=[mod_file]).passed)
            mod_file.write_text('sendServerCommand(player, "Mod", "Cmd", { ok = true })\n', encoding="utf-8")
            self.assertTrue(check_b42_global_arity(fake_repo, CORE_ROOT, target_files=[mod_file]).passed)
            mod_file.write_text(
                "local function getPlayer(window) return window end\n"
                "local p = getPlayer(win)\n",
                encoding="utf-8",
            )
            self.assertTrue(check_b42_global_arity(fake_repo, CORE_ROOT, target_files=[mod_file]).passed)

            # Tier 0 strict_sort_comparators flags reflexive sort comparator
            mod_file.write_text(
                "table.sort(items, function(left, right)\n"
                '    if left.id == "root" then return true end\n'
                '    if right.id == "root" then return false end\n'
                "    return left.id < right.id\n"
                "end)\n",
                encoding="utf-8",
            )
            self.assertFalse(check_strict_sort_comparators(fake_repo, target_files=[mod_file]).passed)
            mod_file.write_text(
                "table.sort(items, function(left, right)\n"
                "    local lr = left.id == 'root'; local rr = right.id == 'root'\n"
                "    if lr ~= rr then return lr end\n"
                "    return left.id < right.id\n"
                "end)\n",
                encoding="utf-8",
            )
            self.assertTrue(check_strict_sort_comparators(fake_repo, target_files=[mod_file]).passed)
            mod_file.write_text(
                "table.sort(items, function(a, b)\n"
                "    return a.id < b.id\n"
                "end)\n"
                "return false, count <= 0\n",
                encoding="utf-8",
            )
            self.assertTrue(check_strict_sort_comparators(fake_repo, target_files=[mod_file]).passed)

    def test_bench_compare_parse_save_and_regression_gate(self) -> None:
        sample = {
            "suite": "selftest_bench",
            "scenarios": [
                {
                    "name": "s1",
                    "cpu": {"p95Ms": 0.4},
                    "memory": {"allocKbPerTick": 20.0},
                    "javaCalls": {"perTick": 100.0},
                    "wire": {"bytesPerTick": 1000.0, "packetsPerTick": 4.0, "maxPacketBytes": 512},
                }
            ],
            "scaling": [{"name": "scale1", "scaling": {"javaCallsRatio": 4.0}}],
        }
        raw = "line1\n@@BENCH_JSON@@" + json.dumps(sample) + "\nline2\n"
        parsed = parse_bench_reports(raw)
        self.assertEqual(len(parsed), 1)
        with tempfile.TemporaryDirectory() as tmp:
            fake_repo = Path(tmp)
            save_baselines(fake_repo, parsed)

            # Within 15% threshold (even with +40% p95Ms jitter) -> PASS
            within = json.loads(json.dumps(sample))
            within["scenarios"][0]["cpu"]["p95Ms"] = 0.56
            within["scenarios"][0]["javaCalls"]["perTick"] = 110.0
            ok_within, _ = compare_reports(fake_repo, [within], threshold_pct=15.0)
            self.assertTrue(ok_within)

            # +30% regression on javaCalls and wireBytes -> FAIL
            regressed = json.loads(json.dumps(sample))
            regressed["scenarios"][0]["javaCalls"]["perTick"] = 130.0
            regressed["scenarios"][0]["wire"]["bytesPerTick"] = 1300.0
            ok_fail, msgs = compare_reports(fake_repo, [regressed], threshold_pct=15.0)
            self.assertFalse(ok_fail)
            self.assertTrue(any("javaCalls.perTick" in m for m in msgs))
            self.assertTrue(any("wire.bytesPerTick" in m for m in msgs))

    def test_kahlua_load_order_guard_catches_alpha_and_common_first_hazards(self) -> None:
        from tools.test_kernel.py.kahlua_load_order_guard import audit_kahlua_load_order

        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            # 1. Alphabetical client hazard: Hub loads before Surfaces without require
            ctx_dir = repo / "Contents/mods/TestMod/42.23/media/lua/client/PNC/UI/Context"
            ctx_dir.mkdir(parents=True)
            hub = ctx_dir / "PNC_ContextHub.lua"
            surf = ctx_dir / "PNC_ContextSurfaces.lua"
            hub.write_text(
                "PNC = PNC or {}\n"
                "local Selection = PNC.NPCSelection\n"
                "function PNC.Build() return Selection.CollectNearbyNPCs() end\n",
                encoding="utf-8",
            )
            surf.write_text(
                "PNC = PNC or {}\n"
                "PNC.NPCSelection = PNC.NPCSelection or {}\n"
                "function PNC.NPCSelection.CollectNearbyNPCs() return {} end\n",
                encoding="utf-8",
            )

            # 2. common/ loads BEFORE 42.23/ hazard
            common_dir = repo / "Contents/mods/TestMod/common/media/lua/shared/PsychopatzCore/Definitions"
            ver_dir = repo / "Contents/mods/TestMod/42.23/media/lua/shared/PsychopatzCore/Performance"
            common_dir.mkdir(parents=True)
            ver_dir.mkdir(parents=True)
            gestures = common_dir / "CoreGestures.lua"
            registry = ver_dir / "PsychopatzPerformanceAnimations.lua"
            gestures.write_text(
                "local Animations = PsychopatzCore.Performance.Animations\n"
                "Animations.Register('wavehi', {})\n",
                encoding="utf-8",
            )
            registry.write_text(
                "PsychopatzCore = PsychopatzCore or {}\n"
                "PsychopatzCore.Performance = PsychopatzCore.Performance or {}\n"
                "PsychopatzCore.Performance.Animations = {}\n"
                "function PsychopatzCore.Performance.Animations.Register() end\n",
                encoding="utf-8",
            )

            hits = audit_kahlua_load_order(repo)
            self.assertTrue(any("PNC_ContextHub.lua" in h and "PNC.NPCSelection" in h for h in hits), hits)
            self.assertTrue(any("CoreGestures.lua" in h and "PsychopatzCore.Performance.Animations" in h for h in hits), hits)

            # Adding explicit `require` resolves both cleanly
            hub.write_text(
                'require "PNC/UI/Context/PNC_ContextSurfaces"\n'
                "PNC = PNC or {}\n"
                "local Selection = PNC.NPCSelection\n"
                "function PNC.Build() return Selection.CollectNearbyNPCs() end\n",
                encoding="utf-8",
            )
            gestures.write_text(
                'require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"\n'
                "local Animations = PsychopatzCore.Performance.Animations\n"
                "Animations.Register('wavehi', {})\n",
                encoding="utf-8",
            )
            hits_after = audit_kahlua_load_order(repo)
            self.assertEqual(hits_after, [], f"Expected 0 hazards after adding require, got: {hits_after}")


if __name__ == "__main__":
    unittest.main()
