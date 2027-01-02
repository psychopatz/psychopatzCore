#!/usr/bin/env python3
"""convo_sandbox — Save-as-Fixture CLI & REPL for chatting with real PZ save NPCs.

Strictly read-only against save files and ModStorage. All edits and chat history
live strictly in the isolated Lua 5.1 sandbox RAM.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from typing import Any, Optional

HERE = Path(__file__).resolve().parent
CORE_REPO = HERE.parents[1]
WORKSHOP = CORE_REPO.parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from save_loader import list_saves, load_save_snapshot  # noqa: E402
from ui_perspective_audit import audit_live_choices, run_static_ui_audit  # noqa: E402
from branch_auditor import run_branch_audit  # noqa: E402
from nlu_eval import format_nlu_eval_text, run_nlu_eval  # noqa: E402
from stress_lab import (  # noqa: E402
    format_stress_report,
    run_eval_emotion,
    run_eval_scripts,
    run_stress_autocomplete,
    run_stress_bot,
    run_stress_fuzz,
    run_stress_ood,
    run_stress_shortcuts,
    run_stress_soak,
    run_stress_surface,
    run_triage_misses,
)
from transcript_crawler import (  # noqa: E402
    check_turn_invariants,
    format_context_card,
    run_affordance_audit,
    run_ui_crawl,
)


class SandboxClient:
    """Fail-fast stdio JSON-lines bridge to sandbox_worker.lua."""

    def __init__(self, snapshot: dict[str, Any]) -> None:
        env = os.environ.copy()
        env["CONVO_SANDBOX_CORE_REPO"] = str(CORE_REPO)
        env["CONVO_SANDBOX_WORKSHOP"] = str(WORKSHOP)
        self.proc = subprocess.Popen(
            ["lua5.1", str(HERE / "sandbox_worker.lua")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
            env=env,
        )
        init = self.send({"cmd": "INIT", "snapshot": snapshot})
        self.loaded = init.get("loaded") or {}

    def send(self, payload: dict[str, Any]) -> dict[str, Any]:
        if self.proc.poll() is not None:
            err = (self.proc.stderr.read() if self.proc.stderr else "").strip()
            raise RuntimeError(f"lua sandbox exited (code={self.proc.returncode}): {err}")
        assert self.proc.stdin and self.proc.stdout
        self.proc.stdin.write(json.dumps(payload) + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            err = (self.proc.stderr.read() if self.proc.stderr else "").strip()
            raise RuntimeError(f"lua sandbox closed stdout: {err}")
        data = json.loads(line)
        if not data.get("ok"):
            raise RuntimeError(str(data.get("error") or "sandbox error"))
        return data

    def close(self) -> None:
        if self.proc.poll() is None:
            try:
                self.send({"cmd": "QUIT"})
            except Exception:
                self.proc.terminate()
            try:
                self.proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.proc.kill()


def _find_npc(snapshot: dict[str, Any], selector: Optional[str]) -> dict[str, Any]:
    npcs = snapshot.get("npcs") or {}
    if not npcs:
        raise ValueError("save contains 0 NPCs")
    if not selector:
        first_id = sorted(npcs.keys())[0]
        return npcs[first_id]
    needle = selector.strip().lower()
    if selector in npcs:
        return npcs[selector]
    for nid, npc in npcs.items():
        if nid.lower() == needle or str(npc.get("name") or "").lower() == needle:
            return npc
    for nid, npc in npcs.items():
        if needle in nid.lower() or needle in str(npc.get("name") or "").lower():
            return npc
    raise ValueError(f"NPC not found in save: {selector}")


def _print_npcs(snapshot: dict[str, Any], limit: int = 30) -> None:
    npcs = sorted((snapshot.get("npcs") or {}).values(), key=lambda r: (str(r.get("name") or ""), str(r.get("id") or "")))
    print(f"NPCs in save ({len(npcs)} total, showing up to {limit}):")
    for npc in npcs[:limit]:
        print(f"  {npc['id']:22s}  {npc.get('name', '?'):22s}  {npc.get('archetypeID', 'general'):12s}  {npc.get('role', '')}")


def _format_reply(result: dict[str, Any], show_trace: bool, show_explain: bool = False) -> str:
    lines = []
    if result.get("playerSay"):
        lines.append(f"You: {result['playerSay']}")
    if result.get("reply"):
        lines.append(f"{result['npcName']}: {result['reply']}")
    elif result.get("systemNote"):
        lines.append(f"[sys] {result['systemNote']}")
    if show_trace:
        tr = result.get("trace") or {}
        pinfo = tr.get("parse")
        ptag = ""
        if isinstance(pinfo, dict):
            pct = int(round(float(pinfo.get("confidence") or 0) * 100))
            ptag = f" parse={pinfo.get('action') or pinfo.get('intent') or '?'}({pct}%)"
        dtag = ""
        deltas = tr.get("deltas") or result.get("deltas")
        if isinstance(deltas, dict) and any(deltas.get(k) for k in ("approval", "respect", "familiarity")):
            parts = [f"{k[:3]}={deltas[k]:+d}" for k in ("approval", "respect", "familiarity") if deltas.get(k)]
            if parts:
                dtag = " delta(" + ",".join(parts) + ")"
        ltag = ""
        linfo = tr.get("lex") if isinstance(tr, dict) else None
        if isinstance(linfo, dict) and linfo.get("canonical"):
            ltag = (
                f" lex=({linfo.get('canonical')}|{linfo.get('form')}|"
                f"{linfo.get('kind')}|{linfo.get('severity')}|"
                f"mirror={str(bool(linfo.get('mirrorable'))).lower()})"
            )
        ctag = f" CLOSED({tr.get('closedReason') or 'end'})" if tr.get("closed") else ""
        lines.append(
            f"  [trace] branch={tr.get('branch') or '-'} pool={tr.get('chosenPool')} var={tr.get('variant')} "
            f"stance={tr.get('stance')} mood={tr.get('mood')} "
            f"approval={tr.get('approval')} src={tr.get('source')}{ptag}{dtag}{ltag}{ctag}"
        )
    if show_explain and isinstance(result.get("explain"), dict):
        ex = result["explain"]
        for sp in ex.get("skippedPools") or []:
            lines.append(f"  [skip]  pool={sp.get('pool')} ({sp.get('reason')})")
        matched = [f"{m.get('id')}(s={m.get('autoScore')})" for m in (ex.get("matched") or [])]
        if matched:
            lines.append(f"  [match] {', '.join(matched)}")
        for rej in ex.get("rejected") or []:
            lines.append(f"  [rej]   {rej.get('id')} ({rej.get('reason')})")
    return "\n".join(lines)


def _repl(client: SandboxClient, snapshot: dict[str, Any], active_npc: dict[str, Any]) -> int:
    show_trace = True
    ld = client.loaded
    print(
        f"Loaded save '{snapshot['meta']['saveName']}' "
        f"({snapshot['meta']['npcCount']} NPCs, READ-ONLY) | "
        f"packs={ld.get('packs')} pools={ld.get('pools')} stories={ld.get('stories')} "
        f"errs={len(ld.get('loadErrors') or [])}"
    )
    print(f"Active NPC: {active_npc['name']} ({active_npc['id']}) | Type :help for commands.")
    while True:
        try:
            line = input("you> ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            return 0
        if not line:
            continue
        if line in (":q", ":quit", ":exit"):
            return 0
        if line == ":help":
            print(
                "Commands:\n"
                "  :saves                list available saves\n"
                "  :npcs                 list NPCs in current save\n"
                "  :npc <name|id>        switch active NPC\n"
                "  :state                show player, world, and active NPC state\n"
                "  :set <scope.k=val>    edit in RAM (npc.*, player.*, world.*, bond.*)\n"
                "  :reset                revert sandbox back to original save snapshot\n"
                "  :trace on|off         toggle selection trace line\n"
                "  :quit                 exit"
            )
            continue
        if line == ":saves":
            for s in list_saves()[:15]:
                print(f"  {s.save_name:24s}  {s.world_uuid}  shards={s.shard_count}")
            continue
        if line == ":npcs":
            _print_npcs(snapshot)
            continue
        if line.startswith(":npc "):
            try:
                active_npc = _find_npc(snapshot, line[5:].strip())
                print(f"Switched to {active_npc['name']} ({active_npc['id']})")
            except ValueError as exc:
                print(f"error: {exc}")
            continue
        if line == ":state":
            st = client.send({"cmd": "STATE", "npcId": active_npc["id"]})
            print(json.dumps({"world": st["world"], "player": st["player"], "npc": st["npc"]}, indent=2))
            continue
        if line.startswith(":set "):
            expr = line[5:].strip()
            if "=" not in expr:
                print("usage: :set npc.mood=panicked  (or bond.approval=60, world.power=false)")
                continue
            path, val = expr.split("=", 1)
            try:
                res = client.send({"cmd": "SET", "npcId": active_npc["id"], "path": path.strip(), "value": val.strip()})
                print(f"updated (RAM only): {res['updated']['path']} = {res['updated']['value']!r}")
            except RuntimeError as exc:
                print(f"error: {exc}")
            continue
        if line == ":reset":
            client.send({"cmd": "RESET"})
            print("sandbox reverted to original save snapshot.")
            continue
        if line.startswith(":trace "):
            show_trace = line[7:].strip().lower() in ("on", "true", "1", "yes")
            print(f"trace={'on' if show_trace else 'off'}")
            continue
        try:
            res = client.send({"cmd": "SAY", "npcId": active_npc["id"], "text": line})
            print(_format_reply(res["result"], show_trace))
        except RuntimeError as exc:
            print(f"error: {exc}")


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Save-as-Fixture NPC Conversation Sandbox (read-only)")
    parser.add_argument("--list-saves", action="store_true", help="list available ModStorage saves")
    parser.add_argument("--gui", action="store_true", help="launch the dark-mode Tkinter GUI")
    parser.add_argument("--save", help="save name, worldUuid, or save directory (default: newest)")
    parser.add_argument("--list-npcs", action="store_true", help="list NPCs in the selected save")
    parser.add_argument("--list-events", action="store_true", help="list auto-discovered event presets and real enum fields")
    parser.add_argument("--list-fields", action="store_true", help="list all auto-discovered dynamic when.* schema fields & tokens")
    parser.add_argument("--audit-pool", help="audit one Dialogue pool for empty/duplicate lines, unknown when.* keys, missing fallback")
    parser.add_argument("--audit-all", action="store_true", help="audit all auto-discovered Dialogue pools")
    parser.add_argument("--audit-lexicon", nargs="?", const="all", default=None, help="audit compiled LexiconRegistry domain (or 'all')")
    parser.add_argument("--audit-shortcuts", action="store_true", help="audit TopicRegistry shortcuts (semanticKey collisions, 5-variant palette, surfaces, 3rd-person meta labels)")
    parser.add_argument("--preview-surface", default=None, help="sample deterministic expanded {lex.*} lines across tones/moods for a poolID")
    parser.add_argument("--inspect-lexicon", help="inspect a word or phrase against LexiconRegistry")
    parser.add_argument("--audit-ui", action="store_true", help="audit static 1st-person perspective & [Tag] contract across UI/Story choice sources")
    parser.add_argument("--audit-branches", action="store_true", help="exhaustively click every root, hub, and peer follow-up choice across all archetypes x surfaces")
    parser.add_argument("--audit-affordances", action="store_true", help="audit post-turn button coherence across speech acts")
    parser.add_argument("--eval-nlu", nargs="?", const="", default=None, help="run held-out NLU evaluation suite(s) + confusion matrix (optional JSON file/dir)")
    parser.add_argument("--eval-roleplay", action="store_true", help="run 6 unscripted multi-turn roleplay quality scenarios")
    parser.add_argument("--eval-emotion", action="store_true", help="run 9-scenario emotional continuity, live TV/radio broadcast reactions, promises/hooks/unmount & 1,000-NPC sparse RAM proof")
    parser.add_argument("--eval-scripts", action="store_true", help="run 8-scenario E8A 12-primitive scripts, spoken gifts, DT_STANDALONE autocomplete & compliance/introspection proof")
    parser.add_argument("--stress-fuzz", action="store_true", help="run 2,000+ deterministic mutated golden turns with per-stage attribution")
    parser.add_argument("--seed", type=int, default=42, help="deterministic PRNG seed for --stress-fuzz (default: 42)")
    parser.add_argument("--stress-ood", action="store_true", help="run 1,000 CC-BY 3.0 CLINC150 OOS queries through TurnPipeline")
    parser.add_argument("--stress-soak", action="store_true", help="run 100 turns x 8 personas x 3 channels lua5.1 heap/latency soak")
    parser.add_argument("--stress-surface", action="store_true", help="exhaustively expand all {lex.*} templates across feeling/role/style/bond")
    parser.add_argument("--stress-bot", action="store_true", help="run automated multi-turn state-machine player journeys")
    parser.add_argument("--stress-autocomplete", action="store_true", help="round-trip every concrete Autocomplete suggestion through TurnPipeline")
    parser.add_argument("--stress-shortcuts", action="store_true", help="test every dynamic shortcut button across 7 live NPC states (1st-person, 0 OOD, 0 state contradictions)")
    parser.add_argument("--ci-full", action="store_true", help="run all static audits, --eval-nlu, --eval-roleplay, --eval-emotion, and all 7 Stress Lab modes on one warm sandbox_worker process")
    parser.add_argument("--cluster-misses", default=None, help="group missed-utterance JSONL/log lines by role, channel, and normalized phrase")
    parser.add_argument("--triage-misses", default=None, help="replay missed-utterance JSONL/log through sandbox_worker and auto-bucket into PARAPHRASE_GAP/PRECEDENCE_COLLISION/REPLY_POOL_GAP/TRUE_OOD")
    parser.add_argument("--crawl-ui", action="store_true", help="crawl persona x surface landing/hub/story UI and emit Context-Card transcript pack")
    parser.add_argument("--out-dir", help="directory to write Markdown + JSONL transcript packs for --crawl-ui (keep outside media/)")
    parser.add_argument("--repo", default="all", help="filter audit/eval/crawl scope: core|hoomans|dt|all (default: all)")
    parser.add_argument("--surface", default="all", help="filter surface: full|inline|radio|all (default: all)")
    parser.add_argument("--persona", default="all", help="filter crawl persona preset ID or 'all'")
    parser.add_argument("--suite", default="all", help="filter --eval-nlu category or suite stem (default: all)")
    parser.add_argument("--audit-context", action="store_true", help="attach/print grounded situation + selection + next-choice Context Card")
    parser.add_argument("--strict", action="store_true", help="exit non-zero when --audit-all/--audit-pool/--audit-ui/--audit-affordances/--eval-nlu/--crawl-ui finds issues")
    parser.add_argument("--run-scenarios", help="run saved scenario JSON file or directory")
    parser.add_argument("--sweep", help="synthesize when.* contexts to check hit vs shadowed variants in a pool")
    parser.add_argument("--list-stories", action="store_true", help="list auto-discovered DialogueStories")
    parser.add_argument("--story", help="open a DialogueStory by ID (optionally pass --choose <id|index> repeatable)")
    parser.add_argument("--choose", action="append", default=[], help="step a choice ID or 1-based index inside --story (repeatable)")
    parser.add_argument("--list-pools", nargs="?", const="", default=None, help="list auto-discovered Dialogue pool IDs (optional prefix filter)")
    parser.add_argument("--npc", help="NPC name or actor ID to talk to")
    parser.add_argument("--open", action="store_true", help="open a live conversation session (shows role-based opening greeting + landing choices)")
    parser.add_argument("--click", action="append", default=[], help="click a live landing/story choice by ID or 1-based index (repeatable)")
    parser.add_argument("--end", action="store_true", help="end the conversation with role/stance-aware farewell exchange")
    parser.add_argument("--say", action="append", default=[], help="non-interactive utterance (repeatable)")
    parser.add_argument("--beat", choices=["spatial_contact", "door_breach", "house_alarm"], help="inject a synthetic overhead beat into WorkingMemory before --say")
    parser.add_argument("--broadcast", nargs=2, metavar=("CHANNEL", "LINE"), help="inject a live TV/radio broadcast line into Core BroadcastDigest before --open/--say")
    parser.add_argument("--suggest", action="append", default=[], help="run live NLU Autocomplete.Suggest on prefix (repeatable)")
    parser.add_argument("--limit", type=int, default=4, help="max autocomplete suggestions (1..6, default 4)")
    parser.add_argument("--event", help="fire a semantic event (e.g. zombie_kill_witnessed, house_alarm, zombie_horde_detected)")
    parser.add_argument("--pool", help="directly target a Dialogue pool ID")
    parser.add_argument("--emote", help="simulate a player emote action (e.g. clap, wave, salute)")
    parser.add_argument("--role", help="set combatReactionRole override for the turn/event")
    parser.add_argument("--zombies", type=int, help="set world.nearbyZombies")
    parser.add_argument("--horde", help="set world.hordePhase (none, started, escalated, deescalated)")
    parser.add_argument("--hour", type=float, help="set world.timeOfDay (0..24; auto-sets day/night)")
    parser.add_argument("--group", type=int, help="set world.groupSize (1..8)")
    parser.add_argument("--set", action="append", default=[], dest="sets", help="RAM-only edit scope.field=value (npc, bond, world, player, ctx, tok)")
    parser.add_argument("--unset", action="append", default=[], dest="unsets", help="clear an override back to save default")
    parser.add_argument("--no-trace", action="store_true", help="hide selection trace line")
    parser.add_argument("--explain", action="store_true", help="include matched/rejected variant reasons")
    parser.add_argument("--json", action="store_true", help="emit machine-readable JSONL for agent/script use")
    parser.add_argument("--state", action="store_true", help="print compact state JSON and exit")
    args = parser.parse_args(argv)

    if args.gui:
        from convo_sandbox_gui import main as gui_main
        return gui_main(args.save)

    if args.list_saves:
        saves = list_saves()
        if args.json:
            for s in saves:
                print(json.dumps({
                    "saveName": s.save_name,
                    "worldUuid": s.world_uuid,
                    "shardCount": s.shard_count,
                    "saveDir": s.save_dir,
                }))
        else:
            for s in saves:
                print(f"{s.save_name:24s}  {s.world_uuid}  shards={s.shard_count:3d}  dir={s.save_dir or '-'}")
        return 0

    if args.eval_emotion:
        rep = run_eval_emotion(SandboxClient, HERE / "eval_suites")
        if args.json:
            print(json.dumps(rep))
        else:
            print(format_stress_report(rep))
        return 0 if rep.get("gatePass") else 1

    if args.eval_scripts:
        rep = run_eval_scripts(SandboxClient, HERE / "eval_suites")
        if args.json:
            print(json.dumps(rep))
        else:
            print(format_stress_report(rep))
        return 0 if rep.get("gatePass") else 1

    ui_audit_failed = False
    if args.audit_ui:
        rep = run_static_ui_audit(WORKSHOP, args.repo)
        if args.json:
            print(json.dumps(rep))
        else:
            print(
                f"UI Perspective Audit (repo={args.repo}, files={rep['scannedFiles']}): "
                f"findings={rep['findingCount']} | byOwner={rep['byOwner']} | byCode={rep['byCode']}"
            )
            for row in rep["topFiles"][:12]:
                print(f"  {row['count']:3d}  {row['file']}")
            if rep["findings"]:
                print("Sample findings:")
                for f in rep["findings"][:20]:
                    print(f"  [{f['owner']}] {f['source']} ({f['code']}): {f['text']!r}")
        ui_audit_failed = bool(args.strict and rep["findingCount"] > 0)
        if not args.audit_affordances and not args.audit_all and not args.audit_pool:
            return 1 if ui_audit_failed else 0

    if args.run_scenarios:
        target = Path(args.run_scenarios)
        files = [target] if target.is_file() else sorted(target.glob("*.json")) if target.is_dir() else []
        if not files:
            print(f"No scenario files found at: {target}", file=sys.stderr)
            return 1
        snap_cache: dict[str, dict[str, Any]] = {}
        client_cache: dict[str, SandboxClient] = {}
        passed, failed = 0, 0
        try:
            for fp in files:
                data = json.loads(fp.read_text(encoding="utf-8"))
                cases = data if isinstance(data, list) else [data]
                for idx, sc in enumerate(cases):
                    cname = str(sc.get("name") or f"{fp.stem}[{idx}]")
                    sv = str(sc.get("save") or args.save or "")
                    if sv not in snap_cache:
                        snap_cache[sv] = load_save_snapshot(sv or None)
                        client_cache[sv] = SandboxClient(snap_cache[sv])
                    sc_snap = snap_cache[sv]
                    sc_cli = client_cache[sv]
                    sc_cli.send({"cmd": "RESET"})
                    npc = _find_npc(sc_snap, sc.get("npc") or args.npc)
                    for path, val in (sc.get("sets") or {}).items():
                        val_str = "true" if val is True else "false" if val is False else str(val)
                        sc_cli.send({"cmd": "SET", "npcId": npc["id"], "path": path, "value": val_str})
                    for path in (sc.get("unsets") or []):
                        sc_cli.send({"cmd": "UNSET", "npcId": npc["id"], "path": path})
                    errs: list[str] = []
                    reply_text = ""
                    got_pool = None
                    got_var = None
                    got_intent = None
                    got_branch = None
                    last_rr: dict[str, Any] = {}
                    prev_replies: list[str] = []
                    prev_choice_ids: set[str] = set()
                    if isinstance(sc.get("turns"), list):
                        last_choices_sc: list[dict[str, Any]] = []
                        for tidx, turn in enumerate(sc["turns"]):
                            tstep = turn if isinstance(turn, dict) else {"say": str(turn)}
                            if tstep.get("set"):
                                for sp, sv2 in tstep["set"].items():
                                    vs = "true" if sv2 is True else "false" if sv2 is False else str(sv2)
                                    sc_cli.send({"cmd": "SET", "npcId": npc["id"], "path": sp, "value": vs})
                            if tstep.get("open"):
                                last_rr = sc_cli.send({"cmd": "OPEN_SESSION", "npcId": npc["id"], "auditContext": True}).get("result") or {}
                            elif tstep.get("end"):
                                last_rr = sc_cli.send({"cmd": "END_SESSION", "npcId": npc["id"]}).get("result") or {}
                            elif tstep.get("click") is not None:
                                pick = str(tstep["click"])
                                chosen = None
                                if pick.isdigit() and 0 <= int(pick) - 1 < len(last_choices_sc):
                                    chosen = last_choices_sc[int(pick) - 1]
                                else:
                                    for ch in last_choices_sc:
                                        if str(ch.get("id") or "") == pick or pick.lower() in str(ch.get("label") or "").lower():
                                            chosen = ch
                                            break
                                if chosen is None:
                                    errs.append(f"turn[{tidx}] choice not found: {pick}")
                                    break
                                last_rr = sc_cli.send({"cmd": "CLICK_CHOICE", "npcId": npc["id"], "choice": chosen, "auditContext": True}).get("result") or {}
                            else:
                                last_rr = sc_cli.send({"cmd": "SAY", "npcId": npc["id"], "text": str(tstep.get("say") or ""), "auditContext": True}).get("result") or {}
                            last_choices_sc = last_rr.get("choices") or []
                            tr = last_rr.get("trace") or {}
                            reply_text = str(last_rr.get("reply") or "")
                            got_pool = tr.get("chosenPool")
                            got_var = tr.get("variant")
                            got_intent = (tr.get("parse") or {}).get("intent") or tr.get("intent")
                            got_branch = tr.get("branch")
                            if tstep.get("expectBranch") and got_branch != tstep["expectBranch"]:
                                errs.append(f"turn[{tidx}] branch={got_branch!r} != {tstep['expectBranch']!r}")
                            if tstep.get("forbidBranch") and got_branch == tstep["forbidBranch"]:
                                errs.append(f"turn[{tidx}] forbidden branch={got_branch!r}")
                            if tstep.get("expectNoRepeatReply") and reply_text in prev_replies:
                                errs.append(f"turn[{tidx}] repeated reply {reply_text!r}")
                            if tstep.get("expectNotFallback") and ((last_rr.get("auditContext") or {}).get("selection") or {}).get("isFallback"):
                                errs.append(f"turn[{tidx}] hit fallback variant {got_var!r}")
                            if tstep.get("expectBondTarget"):
                                bkey = str(((last_rr.get("auditContext") or {}).get("situation") or {}).get("bondTargetKey") or "")
                                if not bkey.startswith(str(tstep["expectBondTarget"])):
                                    errs.append(f"turn[{tidx}] bondTargetKey={bkey!r} !~ {tstep['expectBondTarget']!r}")
                            if tstep.get("expectNoThirdPersonChoices"):
                                ui_iss = [u for u in audit_live_choices(last_choices_sc, cname) if u["code"] != "label_utterance_mismatch"]
                                if ui_iss:
                                    errs.append(f"turn[{tidx}] 3rd-person choice(s): {[u['label'] for u in ui_iss[:3]]}")
                            cur_ids = {str(c.get("id") or "") for c in last_choices_sc}
                            for rem in (tstep.get("expectChoicesRemoved") or []):
                                if str(rem) in cur_ids:
                                    errs.append(f"turn[{tidx}] choice {rem!r} still present")
                            for add in (tstep.get("expectChoicesAdded") or []):
                                if str(add) not in cur_ids:
                                    errs.append(f"turn[{tidx}] expected choice {add!r} missing")
                            prev_replies.append(reply_text)
                            prev_choice_ids = cur_ids
                    elif sc.get("story"):
                        op = sc_cli.send({"cmd": "STORY_OPEN", "npcId": npc["id"], "storyID": sc["story"]}).get("story") or {}
                        reply_text = str(op.get("opening") or "")
                        got_var = op.get("variantID")
                        for ch in (sc.get("choose") or []):
                            st = sc_cli.send({"cmd": "STORY_CHOOSE", "npcId": npc["id"], "choiceID": str(ch)}).get("story") or {}
                            reply_text = str(st.get("reply") or "")
                            got_var = st.get("variantID")
                            got_pool = st.get("endingID") or got_pool
                    elif sc.get("emote"):
                        sc_cli.send({"cmd": "SET", "npcId": npc["id"], "path": "player.lastEmote", "value": sc["emote"]})
                        ov = {"action": sc["emote"]}
                        if sc.get("role"):
                            ov["combatReactionRole"] = sc["role"]
                        rr = sc_cli.send({"cmd": "EVENT", "npcId": npc["id"], "poolID": sc.get("pool") or "semantic.emote.reply", "eventType": "emote", "overrides": ov}).get("result") or {}
                        tr = rr.get("trace") or {}
                        reply_text, got_pool, got_var, got_intent = str(rr.get("reply") or ""), tr.get("chosenPool"), tr.get("variant"), tr.get("intent")
                    elif sc.get("pool") or sc.get("event"):
                        ov = {"combatReactionRole": sc["role"]} if sc.get("role") else {}
                        rr = sc_cli.send({"cmd": "EVENT", "npcId": npc["id"], "poolID": sc.get("pool"), "eventType": sc.get("event") or "direct_pool", "overrides": ov, "strictPool": bool(sc.get("strictPool"))}).get("result") or {}
                        tr = rr.get("trace") or {}
                        reply_text, got_pool, got_var, got_intent = str(rr.get("reply") or ""), tr.get("chosenPool"), tr.get("variant"), tr.get("intent")
                    else:
                        rr = sc_cli.send({"cmd": "SAY", "npcId": npc["id"], "text": str(sc.get("say") or ""), "auditContext": True}).get("result") or {}
                        last_rr = rr
                        tr = rr.get("trace") or {}
                        reply_text, got_pool, got_var, got_intent = str(rr.get("reply") or ""), tr.get("chosenPool"), tr.get("variant"), (tr.get("parse") or {}).get("intent") or tr.get("intent")
                        got_branch = tr.get("branch")
                    if sc.get("expectPool") and got_pool != sc["expectPool"]:
                        errs.append(f"pool={got_pool!r} != {sc['expectPool']!r}")
                    if sc.get("expectVariant") and got_var != sc["expectVariant"]:
                        errs.append(f"variant={got_var!r} != {sc['expectVariant']!r}")
                    if sc.get("expectIntent") and got_intent != sc["expectIntent"]:
                        errs.append(f"intent={got_intent!r} != {sc['expectIntent']!r}")
                    if sc.get("expectBranch") and got_branch != sc["expectBranch"]:
                        errs.append(f"branch={got_branch!r} != {sc['expectBranch']!r}")
                    if sc.get("forbidBranch") and got_branch == sc["forbidBranch"]:
                        errs.append(f"forbidden branch={got_branch!r}")
                    if sc.get("expectNoThirdPersonChoices") and last_rr:
                        ui_iss = [u for u in audit_live_choices(last_rr.get("choices") or [], cname) if u["code"] != "label_utterance_mismatch"]
                        if ui_iss:
                            errs.append(f"3rd-person choice(s): {[u['label'] for u in ui_iss[:3]]}")
                    for needle in (sc.get("expectContains") or []):
                        if str(needle) not in reply_text:
                            errs.append(f"missing {needle!r} in {reply_text!r}")
                    for needle in (sc.get("expectNotContains") or []):
                        if str(needle) in reply_text:
                            errs.append(f"unexpected {needle!r} in {reply_text!r}")
                    if errs:
                        failed += 1
                    else:
                        passed += 1
                    if args.json:
                        print(json.dumps({"name": cname, "ok": not errs, "pool": got_pool, "variant": got_var, "intent": got_intent, "reply": reply_text, "errors": errs}))
                    else:
                        tag = "PASS" if not errs else "FAIL"
                        print(f"[{tag}] {cname:32s} pool={got_pool} var={got_var}" + (f" | {'; '.join(errs)}" if errs else ""))
        finally:
            for c in client_cache.values():
                c.close()
        if not args.json:
            print(f"Scenarios: {passed} passed, {failed} failed")
        return 0 if failed == 0 else 1

    snapshot = load_save_snapshot(args.save)
    if args.list_npcs:
        if args.json:
            for npc in sorted((snapshot.get("npcs") or {}).values(), key=lambda r: (str(r.get("name") or ""), str(r.get("id") or ""))):
                print(json.dumps({
                    "id": npc["id"],
                    "name": npc.get("name"),
                    "archetypeID": npc.get("archetypeID"),
                    "role": npc.get("role"),
                    "factionID": npc.get("factionID"),
                }))
        else:
            _print_npcs(snapshot, limit=100)
        return 0

    active_npc = _find_npc(snapshot, args.npc)
    client = SandboxClient(snapshot)
    try:
        for expr in args.sets:
            if "=" in expr:
                path, val = expr.split("=", 1)
                client.send({"cmd": "SET", "npcId": active_npc["id"], "path": path.strip(), "value": val.strip()})
        for path in args.unsets:
            client.send({"cmd": "UNSET", "npcId": active_npc["id"], "path": path.strip()})
        if args.zombies is not None:
            client.send({"cmd": "SET", "npcId": active_npc["id"], "path": "world.nearbyZombies", "value": str(args.zombies)})
        if args.horde is not None:
            client.send({"cmd": "SET", "npcId": active_npc["id"], "path": "world.hordePhase", "value": args.horde})
        if args.hour is not None:
            client.send({"cmd": "SET", "npcId": active_npc["id"], "path": "world.timeOfDay", "value": str(args.hour)})
            client.send({"cmd": "SET", "npcId": active_npc["id"], "path": "world.isNight", "value": "true" if (args.hour >= 20 or args.hour < 6) else "false"})
        if args.group is not None:
            client.send({"cmd": "SET", "npcId": active_npc["id"], "path": "world.groupSize", "value": str(args.group)})
        if args.list_events or args.list_fields or args.list_pools is not None:
            cat = client.send({"cmd": "CATALOG"})["catalog"]
            if args.list_fields:
                schema = cat.get("schema") or []
                tokens = cat.get("allTokens") or []
                if args.pool:
                    allowed = set((cat.get("fieldsByPool") or {}).get(args.pool) or [])
                    schema = [f for f in schema if f["key"] in allowed]
                    tokens = (cat.get("tokensByPool") or {}).get(args.pool) or []
                if args.json:
                    print(json.dumps({"pool": args.pool, "fieldCount": len(schema), "fields": schema, "tokens": tokens}))
                else:
                    print(f"Dynamic Schema Fields ({len(schema)}):")
                    for f in schema:
                        opts = f", opts={','.join(f['options'][:6])}" if f.get("options") else ""
                        print(f"  [{f['group']:17s}] {f['key']:26s} {f['kind']:6s} pools={f['poolCount']:3d}{opts}")
                    print(f"Tokens ({len(tokens)}): {', '.join(tokens[:20])}")
            if args.list_events:
                if args.json:
                    print(json.dumps({"eventPresets": cat.get("eventPresets"), "enums": cat.get("enums")}))
                else:
                    print("Event presets:")
                    for ep in cat.get("eventPresets") or []:
                        print(f"  {ep['id']:28s}  {ep['label']:24s}  pool={ep.get('pool')}")
                    print("Auto-discovered enum counts:")
                    for k, vs in sorted((cat.get("enums") or {}).items()):
                        print(f"  {k:22s} ({len(vs)}): {', '.join(vs[:10])}")
            if args.list_pools is not None:
                pfx = args.list_pools.strip().lower()
                pools = [p for p in (cat.get("pools") or []) if not pfx or pfx in p.lower()]
                if args.json:
                    print(json.dumps({"count": len(pools), "pools": pools}))
                else:
                    print(f"Pools ({len(pools)}):")
                    for p in pools[:120]:
                        print(f"  {p}")
            return 0
        if args.list_stories:
            stories = client.send({"cmd": "LIST_STORIES", "owner": args.repo}).get("stories") or []
            if args.json:
                print(json.dumps({"count": len(stories), "stories": stories}))
            else:
                print(f"DialogueStories ({len(stories)}, repo={args.repo}):")
                for s in stories:
                    print(f"  [{s.get('owner', '?'):14s}] {s['id']:36s} choices={s.get('choiceCount', 0):2d}  open={s.get('openingPoolID') or '-'}")
            return 0
        if args.triage_misses is not None:
            miss_path = Path(args.triage_misses)
            if not miss_path.exists():
                print(f"error: miss logfile not found: {miss_path}")
                return 2
            rep = run_triage_misses(client, active_npc["id"], miss_path)
            if args.json:
                print(json.dumps(rep))
            else:
                print(format_stress_report(rep))
            return 0
        if args.cluster_misses is not None:
            miss_path = Path(args.cluster_misses)
            if not miss_path.exists():
                print(f"error: miss logfile not found: {miss_path}")
                return 2
            clusters: dict[tuple[str, str, str], int] = {}
            for raw in miss_path.read_text(encoding="utf-8", errors="ignore").splitlines():
                raw = raw.strip()
                if not raw:
                    continue
                try:
                    obj = json.loads(raw)
                    role = str(obj.get("role") or "unknown")
                    ch = str(obj.get("channel") or "face_to_face")
                    txt = str(obj.get("text") or "").strip().lower()
                except Exception:
                    role, ch, txt = "unknown", "face_to_face", raw.lower()
                if txt:
                    key = (role, ch, txt)
                    clusters[key] = clusters.get(key, 0) + 1
            ordered = sorted(clusters.items(), key=lambda kv: (-kv[1], kv[0]))
            if args.json:
                print(json.dumps({"clusters": [{"role": k[0], "channel": k[1], "text": k[2], "count": v} for k, v in ordered]}))
            else:
                print(f"Missed-Utterance Clusters ({len(ordered)} unique):")
                for (role, ch, txt), cnt in ordered:
                    print(f"  [{cnt:3d}] ({role}/{ch}) {txt}")
            return 0
        if args.ci_full:
            t_start = time.monotonic()
            gates: list[tuple[str, bool, str]] = []
            # 1. Static UI perspective audit (Python, zero worker calls)
            ui_rep = run_static_ui_audit(WORKSHOP, args.repo)
            ui_ok = int(ui_rep.get("findingCount", 1)) == 0
            gates.append(("audit_ui", ui_ok, f"files={ui_rep.get('scannedFiles')} findings={ui_rep.get('findingCount')}"))
            # 2. Lexicon audit
            lex_a = client.send({"cmd": "AUDIT_LEXICON", "domain": "all"}).get("audit") or {}
            lex_cnt = lex_a.get("counts") or {}
            lex_ok = bool(lex_a.get("ok")) and len(lex_a.get("errors") or []) == 0
            gates.append(("audit_lexicon", lex_ok, f"domains={lex_cnt.get('domains', 0)} entries={lex_cnt.get('entries', 0)} errors={len(lex_a.get('errors') or [])}"))
            # 3. Shortcut audit (strict)
            sh_a = client.send({"cmd": "AUDIT_SHORTCUTS"}).get("audit") or {}
            sh_ok = int(sh_a.get("errorCount", 1)) == 0 and int(sh_a.get("warningCount", 1)) == 0
            gates.append(("audit_shortcuts", sh_ok, f"errors={sh_a.get('errorCount', 0)} warnings={sh_a.get('warningCount', 0)}"))
            # 4. All-pools Dialogue audit (strict)
            pl_a = client.send({"cmd": "AUDIT_POOL", "poolID": "", "owner": args.repo}).get("audit") or {}
            pl_ok = int(pl_a.get("totalFindings", 1)) == 0
            gates.append(("audit_all", pl_ok, f"pools={pl_a.get('poolCount', 0)} findings={pl_a.get('totalFindings', 0)}"))
            # 5. Affordances audit (strict)
            client.send({"cmd": "RESET"})
            af_rep = run_affordance_audit(client, active_npc["id"], repo_filter=args.repo)
            af_ok = int(af_rep.get("failed", 1)) == 0
            gates.append(("audit_affordances", af_ok, f"{af_rep.get('passed', 0)}/{af_rep.get('total', 0)}"))
            # 5b. Exhaustive Root/Hub/Peer Branch Click-Crawler (strict)
            client.send({"cmd": "RESET"})
            br_rep = run_branch_audit(client, active_npc["id"], repo_filter=args.repo)
            br_ok = bool(br_rep.get("gatePass"))
            gates.append(("audit_branches", br_ok, f"combos={br_rep.get('combosAudited', 0)} clicked={br_rep.get('choicesClicked', 0)} hubs={br_rep.get('hubsAudited', 0)} findings={br_rep.get('findingCount', 0)}"))
            # 6. Eval NLU (strict)
            client.send({"cmd": "RESET"})
            nlu_rep = run_nlu_eval(client, active_npc["id"], HERE / "eval_suites", repo_filter=args.repo, suite_filter=args.suite)
            nlu_ok = int(nlu_rep.get("failed", 1)) == 0
            gates.append(("eval_nlu", nlu_ok, f"{nlu_rep.get('passed', 0)}/{nlu_rep.get('total', 0)} ({nlu_rep.get('accuracyPct', 0)}%)"))
            # 7. Eval Roleplay
            rp_file = HERE / "eval_suites" / "roleplay_scenarios.json"
            rp_data = json.loads(rp_file.read_text(encoding="utf-8"))
            forbidden_replies = set(rp_data.get("forbiddenReplies") or [])
            rp_scenarios = rp_data.get("scenarios") or []
            rp_passed, rp_fails = 0, []
            for sc in rp_scenarios:
                client.send({"cmd": "RESET"})
                for path, val in (sc.get("sets") or {}).items():
                    client.send({"cmd": "SET", "npcId": active_npc["id"], "path": path, "value": val})
                client.send({"cmd": "OPEN_SESSION", "npcId": active_npc["id"]})
                if sc.get("beat"):
                    client.send({"cmd": "INJECT_BEAT", "npcId": active_npc["id"], "beat": sc["beat"]})
                sc_ok, prev_ood = True, None
                for turn in sc.get("turns") or []:
                    res = client.send({"cmd": "SAY", "npcId": active_npc["id"], "text": turn["text"]})["result"]
                    reply = str(res.get("reply") or "").strip()
                    tr = res.get("trace") or {}
                    branch = str(tr.get("branch") or "")
                    pool = str(tr.get("chosenPool") or "")
                    parse_obj = tr.get("parse") or {}
                    intent = str(parse_obj.get("intent") or "")
                    conf = float(parse_obj.get("confidence") or 0.0)
                    if not reply or reply in forbidden_replies or "{lex." in reply:
                        sc_ok = False
                        rp_fails.append(f"{sc['id']}: bad reply {reply!r}")
                    if turn.get("expectNotOOD") and (branch in ("ASK_CLARIFICATION", "OOD_DEFLECT") or pool.startswith("social.clarify.") or (conf == 0.0 and intent in ("", "?", "ASK_CLARIFICATION"))):
                        sc_ok = False
                        rp_fails.append(f"{sc['id']}: OOD on {turn['text']!r}")
                    if turn.get("forbidBranch") and branch == turn["forbidBranch"]:
                        sc_ok = False
                        rp_fails.append(f"{sc['id']}: forbidBranch {branch}")
                    if turn.get("forbidPool") and pool == turn["forbidPool"]:
                        sc_ok = False
                        rp_fails.append(f"{sc['id']}: forbidPool {pool}")
                    if turn.get("forbidIntent") and intent == turn["forbidIntent"]:
                        sc_ok = False
                        rp_fails.append(f"{sc['id']}: forbidIntent {intent}")
                    if turn.get("forbidReplyPrefix") and reply.startswith(turn["forbidReplyPrefix"]):
                        sc_ok = False
                        rp_fails.append(f"{sc['id']}: forbidReplyPrefix {reply!r}")
                    if branch in ("ASK_CLARIFICATION", "OOD_DEFLECT"):
                        if prev_ood == reply:
                            sc_ok = False
                            rp_fails.append(f"{sc['id']}: duplicate OOD {reply!r}")
                        prev_ood = reply
                    else:
                        prev_ood = None
                if sc_ok:
                    rp_passed += 1
            gates.append(("eval_roleplay", rp_passed == len(rp_scenarios), f"{rp_passed}/{len(rp_scenarios)}" + (f" ({rp_fails[0]})" if rp_fails else "")))
            # 8. Stress Lab (all 7 modes on the same warm worker, RESET between each)
            client.send({"cmd": "RESET"})
            soak_rep = run_stress_soak(client, active_npc["id"], turns=100)
            gates.append(("stress_soak", bool(soak_rep.get("gatePass")), f"bootRAM={soak_rep.get('bootRamKB')}KB maxDrift={soak_rep.get('maxDriftKB')}KB p50={soak_rep.get('p50Ms')}ms p95={soak_rep.get('p95Ms')}ms"))
            client.send({"cmd": "RESET"})
            sh_rep = run_stress_shortcuts(client, active_npc["id"])
            gates.append(("stress_shortcuts", bool(sh_rep.get("gatePass")), f"{sh_rep.get('passed')}/{sh_rep.get('total')} ({sh_rep.get('parityPct')}%) 3rd={sh_rep.get('thirdPersonCount')} ood={sh_rep.get('oodBounceCount')} coh={sh_rep.get('coherenceViolationCount')}"))
            client.send({"cmd": "RESET"})
            oos_path = CORE_REPO / "tools" / "nlp_datasets" / "lexicons" / "upstream" / "clinc150_oos.json"
            ood_rep = run_stress_ood(client, active_npc["id"], oos_path)
            gates.append(("stress_ood", bool(ood_rep.get("gatePass")), f"{ood_rep.get('falsePositives')}/{ood_rep.get('total')} ({ood_rep.get('fpPct')}%) danger={ood_rep.get('dangerousFpCount')}"))
            client.send({"cmd": "RESET"})
            fuzz_rep = run_stress_fuzz(client, active_npc["id"], HERE / "eval_suites", seed=args.seed, repo_filter=args.repo)
            gates.append(("stress_fuzz", bool(fuzz_rep.get("gatePass")), f"{fuzz_rep.get('passed')}/{fuzz_rep.get('total')} ({fuzz_rep.get('stabilityPct')}%) danger={fuzz_rep.get('falseDangerCount')}"))
            client.send({"cmd": "RESET"})
            surf_rep = run_stress_surface(client)
            gates.append(("stress_surface", bool(surf_rep.get("gatePass")), f"expansions={surf_rep.get('linesExpanded')} issues={surf_rep.get('issueCount')}"))
            client.send({"cmd": "RESET"})
            bot_rep = run_stress_bot(client, active_npc["id"])
            gates.append(("stress_bot", bool(bot_rep.get("gatePass")), f"{bot_rep.get('journeysPassed')}/{bot_rep.get('journeysTotal')} turns={bot_rep.get('totalTurns')} fails={bot_rep.get('failureCount')}"))
            client.send({"cmd": "RESET"})
            ac_rep = run_stress_autocomplete(client, active_npc["id"])
            gates.append(("stress_autocomplete", bool(ac_rep.get("gatePass")), f"{ac_rep.get('passed')}/{ac_rep.get('total')} ({ac_rep.get('parityPct')}%)"))
            # 9. Eval Emotion (reuses the SAME warm worker via LOAD_SNAPSHOT!)
            emo_rep = run_eval_emotion(SandboxClient, HERE / "eval_suites", shared_client=client)
            gates.append(("eval_emotion", bool(emo_rep.get("gatePass")), f"{emo_rep.get('passed')}/{emo_rep.get('total')}"))
            # 10. Eval Scripts & Gifts (16/16 gate, reuses SAME warm worker via LOAD_SNAPSHOT!)
            scr_rep = run_eval_scripts(SandboxClient, HERE / "eval_suites", shared_client=client)
            gates.append(("eval_scripts", bool(scr_rep.get("gatePass")), f"{scr_rep.get('passed')}/{scr_rep.get('total')}"))
            # Restore original snapshot so worker state stays clean
            client.send({"cmd": "LOAD_SNAPSHOT", "snapshot": snapshot})

            elapsed = round(time.monotonic() - t_start, 2)
            passed_cnt = sum(1 for _, ok, _ in gates if ok)
            all_ok = passed_cnt == len(gates)
            if args.json:
                print(json.dumps({
                    "mode": "ci_full",
                    "ok": all_ok,
                    "passed": passed_cnt,
                    "total": len(gates),
                    "elapsedSec": elapsed,
                    "gates": [{"name": n, "ok": ok, "summary": s} for n, ok, s in gates],
                }))
            else:
                tag = "PASS" if all_ok else "FAIL"
                print(f"CI-FULL [{tag}] {passed_cnt}/{len(gates)} gates passed in {elapsed:.2f}s (1 warm lua5.1 worker)")
                for gname, gok, gsum in gates:
                    print(f"  [{'PASS' if gok else 'FAIL'}] {gname:20s} {gsum}")
                if not emo_rep.get("gatePass"):
                    print(format_stress_report(emo_rep))
                if not scr_rep.get("gatePass"):
                    print(format_stress_report(scr_rep))
                if not sh_rep.get("gatePass"):
                    print(format_stress_report(sh_rep))
                if not soak_rep.get("gatePass"):
                    print(format_stress_report(soak_rep))
                if not nlu_ok:
                    print(format_nlu_eval_text(nlu_rep))
            return 0 if all_ok else 1
        if args.eval_roleplay:
            rp_file = HERE / "eval_suites" / "roleplay_scenarios.json"
            rp_data = json.loads(rp_file.read_text(encoding="utf-8"))
            forbidden_replies = set(rp_data.get("forbiddenReplies") or [])
            scenarios = rp_data.get("scenarios") or []
            passed_sc = 0
            failures = []
            for sc in scenarios:
                sc_id = sc["id"]
                client.send({"cmd": "RESET"})
                for path, val in (sc.get("sets") or {}).items():
                    client.send({"cmd": "SET", "npcId": active_npc["id"], "path": path, "value": val})
                client.send({"cmd": "OPEN_SESSION", "npcId": active_npc["id"]})
                if sc.get("beat"):
                    client.send({"cmd": "INJECT_BEAT", "npcId": active_npc["id"], "beat": sc["beat"]})
                sc_ok = True
                prev_ood = None
                for turn in sc.get("turns") or []:
                    res = client.send({"cmd": "SAY", "npcId": active_npc["id"], "text": turn["text"]})["result"]
                    reply = str(res.get("reply") or "").strip()
                    tr = res.get("trace") or {}
                    branch = str(tr.get("branch") or "")
                    pool = str(tr.get("chosenPool") or "")
                    parse_obj = tr.get("parse") or {}
                    intent = str(parse_obj.get("intent") or "")
                    conf = float(parse_obj.get("confidence") or 0.0)
                    if not reply:
                        sc_ok = False
                        failures.append(f"{sc_id}: empty reply for {turn['text']!r}")
                    if reply in forbidden_replies:
                        sc_ok = False
                        failures.append(f"{sc_id}: forbidden reply {reply!r} for {turn['text']!r}")
                    if "{lex." in reply:
                        sc_ok = False
                        failures.append(f"{sc_id}: unexpanded token in {reply!r} for {turn['text']!r}")
                    if turn.get("expectNotOOD") and (
                        branch in ("ASK_CLARIFICATION", "OOD_DEFLECT")
                        or pool.startswith("social.clarify.")
                        or (conf == 0.0 and intent in ("", "?", "ASK_CLARIFICATION"))
                    ):
                        sc_ok = False
                        failures.append(f"{sc_id}: OOD/clarify ({branch}/{pool}/{intent}@{int(conf*100)}%) for {turn['text']!r} -> {reply!r}")
                    if turn.get("forbidBranch") and branch == turn["forbidBranch"]:
                        sc_ok = False
                        failures.append(f"{sc_id}: forbidden branch {branch} for {turn['text']!r}")
                    if turn.get("forbidPool") and pool == turn["forbidPool"]:
                        sc_ok = False
                        failures.append(f"{sc_id}: forbidden pool {pool} for {turn['text']!r}")
                    if turn.get("forbidIntent") and intent == turn["forbidIntent"]:
                        sc_ok = False
                        failures.append(f"{sc_id}: forbidden intent {intent} for {turn['text']!r}")
                    if turn.get("forbidReplyPrefix") and reply.startswith(turn["forbidReplyPrefix"]):
                        sc_ok = False
                        failures.append(f"{sc_id}: forbidden reply prefix {turn['forbidReplyPrefix']!r} in {reply!r} for {turn['text']!r}")
                    if branch in ("ASK_CLARIFICATION", "OOD_DEFLECT"):
                        if prev_ood == reply:
                            sc_ok = False
                            failures.append(f"{sc_id}: duplicate consecutive OOD reply {reply!r}")
                        prev_ood = reply
                    else:
                        prev_ood = None
                if sc_ok:
                    passed_sc += 1
                    if not args.json:
                        print(f"  PASS {sc_id}: {sc['title']}")
                else:
                    if not args.json:
                        print(f"  FAIL {sc_id}: {sc['title']}")
            if args.json:
                print(json.dumps({"passed": passed_sc, "total": len(scenarios), "failures": failures}))
            else:
                print(f"Roleplay Eval: {passed_sc}/{len(scenarios)} scenarios PASS")
                for fmsg in failures:
                    print(f"  FAIL {fmsg}")
            return 0 if passed_sc == len(scenarios) else 1
        if args.eval_nlu is not None:
            rep = run_nlu_eval(
                client,
                active_npc["id"],
                HERE / "eval_suites",
                explicit_path=args.eval_nlu or None,
                repo_filter=args.repo,
                suite_filter=args.suite,
            )
            if args.json:
                print(json.dumps(rep))
            else:
                print(format_nlu_eval_text(rep))
            return 1 if (args.strict and rep["failed"] > 0) else 0
        if args.stress_fuzz or args.stress_ood or args.stress_soak or args.stress_surface or args.stress_bot or args.stress_autocomplete or args.stress_shortcuts:
            any_fail = False
            reports = []
            if args.stress_shortcuts:
                reports.append(run_stress_shortcuts(client, active_npc["id"]))
            if args.stress_fuzz:
                reports.append(run_stress_fuzz(client, active_npc["id"], HERE / "eval_suites", seed=args.seed, repo_filter=args.repo))
            if args.stress_ood:
                oos_path = CORE_REPO / "tools" / "nlp_datasets" / "lexicons" / "upstream" / "clinc150_oos.json"
                reports.append(run_stress_ood(client, active_npc["id"], oos_path))
            if args.stress_soak:
                reports.append(run_stress_soak(client, active_npc["id"], turns=100))
            if args.stress_surface:
                reports.append(run_stress_surface(client))
            if args.stress_bot:
                reports.append(run_stress_bot(client, active_npc["id"]))
            if args.stress_autocomplete:
                reports.append(run_stress_autocomplete(client, active_npc["id"]))
            for rep in reports:
                if not rep.get("gatePass"):
                    any_fail = True
                if args.json:
                    print(json.dumps(rep))
                else:
                    print(format_stress_report(rep))
            return 1 if any_fail else 0
        if args.audit_branches:
            rep = run_branch_audit(client, active_npc["id"], repo_filter=args.repo)
            if args.json:
                print(json.dumps(rep))
            else:
                tag = "PASS" if rep["gatePass"] else "FAIL"
                print(
                    f"Branch Audit [{tag}] (repo={args.repo}): "
                    f"combos={rep['combosAudited']} clicked={rep['choicesClicked']} "
                    f"hubs={rep['hubsAudited']} findings={rep['findingCount']}"
                )
                for f in rep["findings"][:30]:
                    print(f"  [{f['persona']}/{f['surface']}] {f['context']} ({f['code']}): {f['detail']}")
            return 0 if rep["gatePass"] else 1
        if args.audit_affordances:
            rep = run_affordance_audit(client, active_npc["id"], repo_filter=args.repo)
            if args.json:
                print(json.dumps(rep))
            else:
                print(f"Affordance Audit (repo={args.repo}): {rep['passed']}/{rep['total']} passed, {rep['failed']} failed")
                for p in rep["probes"]:
                    tag = "PASS" if p["ok"] else "FAIL"
                    print(f"  [{tag}] {p['id']:28s} ({p['owner']}) branch={p['branch']}" + (f" | {'; '.join(p['errors'])}" if p["errors"] else ""))
            return 1 if (ui_audit_failed or (args.strict and rep["failed"] > 0)) else 0
        if args.crawl_ui:
            rep = run_ui_crawl(
                client,
                active_npc["id"],
                repo_filter=args.repo,
                surface_filter=args.surface,
                persona_filter=args.persona,
                out_dir=Path(args.out_dir) if args.out_dir else None,
            )
            if args.json:
                print(json.dumps(rep))
            else:
                print(
                    f"UI Crawl (repo={args.repo}, surface={args.surface}, persona={args.persona}): "
                    f"turns={rep['turnsCrawled']} (stories={rep['storiesCrawled']}), "
                    f"errors={rep['errorCount']}, warnings={rep['warningCount']}"
                )
                for k, v in rep["flagCounts"].items():
                    print(f"  {k:38s} {v}")
                for wf in rep["writtenFiles"]:
                    print(f"  wrote: {wf}")
            return 1 if (args.strict and rep["errorCount"] > 0) else 0
        if args.story:
            res = client.send({"cmd": "STORY_OPEN", "npcId": active_npc["id"], "storyID": args.story})
            st = res.get("story") or {}
            if args.json:
                print(json.dumps({"step": "open", "story": st}))
            else:
                print(f"[{st.get('storyID')}] ({st.get('variantID') or '-'}): {st.get('opening')}")
                for ch in st.get("choices") or []:
                    print(f"  {ch['index']}. {ch['id']} — {ch['label']}")
            for choice in args.choose:
                sr = client.send({"cmd": "STORY_CHOOSE", "npcId": active_npc["id"], "choiceID": choice})
                step = sr.get("story") or {}
                if args.json:
                    print(json.dumps({"step": "choose", "story": step}))
                else:
                    print(f"> You ({step.get('choiceID')}): {step.get('playerSay') or ''}")
                    print(f"< NPC ({step.get('variantID') or '-'}): {step.get('reply')}")
                    if step.get("endingID"):
                        print(f"  [ending={step.get('endingID')} effects={step.get('effects')} action={step.get('action')}]")
                    for ch in step.get("choices") or []:
                        print(f"  {ch['index']}. {ch['id']} — {ch['label']}")
            return 0
        if args.preview_surface:
            res = client.send({"cmd": "PREVIEW_SURFACE", "poolID": args.preview_surface, "count": args.limit or 12})
            if not res.get("ok"):
                print(f"ERROR: {res.get('error')}", file=sys.stderr)
                return 2
            samples = res.get("samples") or []
            stats = res.get("stats") or {}
            print(f"Surface Preview [{res.get('poolID')}] ({len(samples)} samples | keys={stats.get('keys', 0)} words={stats.get('words', 0)})")
            for s in samples:
                print(f"  [{s.get('tone'):18s}] {s.get('text')}")
            return 0
        if args.audit_shortcuts:
            res = client.send({"cmd": "AUDIT_SHORTCUTS"})
            audit = res.get("audit") or {}
            if args.json:
                print(json.dumps(audit))
            else:
                status = "OK" if audit.get("ok") else "FAIL"
                print(
                    f"Shortcut Audit [{status}]: "
                    f"errors={audit.get('errorCount', 0)} warnings={audit.get('warningCount', 0)}"
                )
                for iss in audit.get("issues") or []:
                    print(f"  [{iss.get('severity')}] {iss.get('kind')} id={iss.get('id')} {iss.get('detail')}")
            if args.strict:
                return 0 if (audit.get("errorCount", 0) == 0 and audit.get("warningCount", 0) == 0) else 1
            return 0 if audit.get("ok") else 1
        if args.audit_lexicon is not None:
            res = client.send({"cmd": "AUDIT_LEXICON", "domain": args.audit_lexicon or "all"})
            audit = res.get("audit") or {}
            if args.json:
                print(json.dumps(audit))
            else:
                cnt = audit.get("counts") or {}
                status = "OK" if audit.get("ok") else "FAIL"
                print(
                    f"Lexicon Audit [{status}] domain={args.audit_lexicon}: "
                    f"domains={cnt.get('domains', 0)} entries={cnt.get('entries', 0)} "
                    f"aliases={cnt.get('aliases', 0)} hate_speech={cnt.get('hate_speech', 0)} "
                    f"mirrorable={cnt.get('mirrorable', 0)} errors={len(audit.get('errors') or [])}"
                )
                for err in audit.get("errors") or []:
                    print(f"  ERROR: {err}")
            return 0 if audit.get("ok") else 1
        if args.inspect_lexicon:
            res = client.send({"cmd": "INSPECT_LEXICON", "text": args.inspect_lexicon, "domain": "profanity", "lang": "EN"})
            if args.json:
                print(json.dumps(res))
            elif res.get("matched"):
                e = res.get("entry") or {}
                print(
                    f"MATCH '{res.get('matchedText')}' -> canonical={e.get('canonical')} "
                    f"form={e.get('form')} kind={e.get('kind')} severity={e.get('severity')} "
                    f"mirrorable={str(bool(e.get('mirrorable'))).lower()} lang={e.get('lang')}"
                )
            else:
                print(f"NO MATCH for '{args.inspect_lexicon}'")
            return 0
        if args.audit_all or args.audit_pool:
            res = client.send({"cmd": "AUDIT_POOL", "poolID": args.audit_pool or "", "owner": args.repo})
            audit = res.get("audit") or {}
            if args.json:
                print(json.dumps(audit))
            elif args.audit_pool:
                print(f"Audit {audit.get('poolID')}: variants={audit.get('variantCount', 0)}, findings={audit.get('findingCount', 0)}")
                for f in audit.get("findings") or []:
                    print(f"  - {f.get('kind')} var={f.get('variant', '-')} { {k: v for k, v in f.items() if k not in ('kind', 'variant')} or '' }")
            else:
                print(
                    f"Audit ALL (repo={args.repo}, {audit.get('poolCount', 0)} pools, "
                    f"ambientStories={audit.get('ambientStoryCount', 0)}, "
                    f"ambientProviders={audit.get('ambientProviderCount', 0)}): "
                    f"flagged={audit.get('flaggedPools', 0)}, findings={audit.get('totalFindings', 0)}, info={audit.get('totalInfo', 0)}"
                )
                for k, cnt in sorted((audit.get("byKind") or {}).items()):
                    print(f"  {k:24s} {cnt}")
                for item in (audit.get("topFlagged") or [])[:10]:
                    print(f"  top: {item['poolID']} ({item['findingCount']})")
            return 1 if (ui_audit_failed or (args.strict and (audit.get("findingCount", 0) or audit.get("totalFindings", 0)) > 0)) else 0
        if args.sweep:
            res = client.send({"cmd": "SWEEP_POOL", "npcId": active_npc["id"], "poolID": args.sweep})
            sw = res.get("sweep") or {}
            if args.json:
                print(json.dumps(sw))
            else:
                print(f"Sweep {sw.get('poolID')}: variants={sw.get('variantCount', 0)}, hit={sw.get('hitCount', 0)}, shadowed={sw.get('shadowedCount', 0)}, issues={len(sw.get('issues') or [])}")
                print(f"  fallback: {sw.get('fallbackID')} -> {sw.get('fallbackSample')!r}")
                for sh in (sw.get("shadowed") or [])[:12]:
                    print(f"  SHADOWED {sh.get('id')} ({sh.get('reason')})")
                for iss in (sw.get("issues") or [])[:12]:
                    print(f"  ISSUE {iss.get('variant')} {iss.get('kind')} {iss.get('tokens')}")
            return 0
        if args.suggest:
            for probe in args.suggest:
                res = client.send({
                    "cmd": "AUTOCOMPLETE",
                    "npcId": active_npc["id"],
                    "text": probe,
                    "limit": max(1, min(6, int(args.limit))),
                })
                ac = res.get("autocomplete") or {}
                if args.json:
                    print(json.dumps({"query": probe, "autocomplete": ac, "nlu": client.loaded.get("nlu")}))
                else:
                    pinfo = ac.get("parse")
                    ptxt = (
                        f"  parse: {pinfo.get('intent') or pinfo.get('action')} "
                        f"({int(round(float(pinfo.get('confidence') or 0) * 100))}%, {pinfo.get('patternID')})"
                        if isinstance(pinfo, dict) else "  parse: (none)"
                    )
                    print(f"Suggest {probe!r} (v{ac.get('version', '?')}, inv={ac.get('inventoryCount', 0)}, sug={ac.get('activeSuggestionCount', 0)}):{ptxt}")
                    for it in ac.get("items") or []:
                        pct = int(round(float(it.get("confidence") or 0) * 100))
                        tag = it.get("action") or it.get("intent") or it.get("kind") or ""
                        print(f"  [{it.get('kind', '?'):11s}] {it.get('label', ''):28s} -> {it.get('replacement', '')!r}  ({pct}% {tag})")
                    if not (ac.get("items") or []):
                        print("  (no suggestions)")
            return 0
        overrides: dict[str, Any] = {}
        if args.role:
            overrides["combatReactionRole"] = args.role
        if args.emote:
            client.send({"cmd": "SET", "npcId": active_npc["id"], "path": "player.lastEmote", "value": args.emote})
            overrides["action"] = args.emote
            res = client.send({
                "cmd": "EVENT",
                "npcId": active_npc["id"],
                "poolID": args.pool or "semantic.emote.reply",
                "eventType": "emote",
                "label": f"emote:{args.emote}",
                "overrides": overrides,
                "explain": args.explain,
            })
            if args.json:
                print(json.dumps(res["result"]))
            else:
                print(_format_reply(res["result"], not args.no_trace, args.explain))
            return 0
        if args.event or args.pool:
            cat = client.send({"cmd": "CATALOG"})["catalog"]
            pool_id = args.pool
            event_type = args.event
            for ep in cat.get("eventPresets") or []:
                if ep["id"] == args.event:
                    pool_id = pool_id or ep.get("pool")
                    event_type = ep.get("eventType") or ep["id"]
                    for k in ("role", "hordePhase", "action", "assaultKind", "interjectionKind"):
                        if k in ep:
                            target_k = "combatReactionRole" if k == "role" else k
                            overrides.setdefault(target_k, ep[k])
                    break
            res = client.send({
                "cmd": "EVENT",
                "npcId": active_npc["id"],
                "poolID": pool_id,
                "eventType": event_type,
                "label": args.event or args.pool,
                "overrides": overrides,
                "explain": args.explain,
            })
            if args.json:
                print(json.dumps(res["result"]))
            else:
                print(_format_reply(res["result"], not args.no_trace, args.explain))
            return 0
        if args.state:
            st = client.send({"cmd": "STATE", "npcId": active_npc["id"]})
            print(json.dumps({"meta": st["meta"], "loaded": client.loaded, "world": st["world"], "player": st["player"], "npc": st["npc"]}, indent=2))
            return 0
        if args.beat or args.broadcast or args.open or args.click or args.end or args.say:
            last_choices: list[dict[str, Any]] = []
            if args.broadcast:
                b_ch, b_line = args.broadcast[0], args.broadcast[1]
                br_res = client.send({
                    "cmd": "INJECT_BROADCAST",
                    "npcId": active_npc["id"],
                    "channel": b_ch,
                    "line": b_line,
                    "immediate": True,
                })
                dig = br_res.get("digest") or {}
                reacts = br_res.get("reactions") or {}
                r0 = reacts.get(active_npc["id"]) if isinstance(reacts, dict) else None
                if args.json:
                    print(json.dumps(br_res))
                else:
                    pad_str = ""
                    if isinstance(r0, dict) and isinstance(r0.get("pad"), dict):
                        p = r0["pad"]
                        pad_str = f" | feel={r0.get('feeling') or r0.get('hintFeeling')} PAD({float(p.get('v') or 0):+.1f},{float(p.get('a') or 0):.0f},{float(p.get('d') or 0):+.1f})"
                    print(
                        f"[BROADCAST {dig.get('channel') or b_ch}] theme={dig.get('theme')} "
                        f"place={dig.get('place') or '-'} claim={dig.get('claim')!r} "
                        f"excerpt={dig.get('excerpt')!r}{pad_str}"
                    )
            if args.beat:
                b_res = client.send({"cmd": "INJECT_BEAT", "npcId": active_npc["id"], "beat": args.beat})
                b = b_res.get("result") or {}
                if args.json:
                    print(json.dumps(b))
                else:
                    print(f"[BEAT {b.get('eventType')}] {b.get('callout')} (bearing={b.get('threatBearing')}, count={b.get('threatCount')})")
            if args.open:
                res = client.send({"cmd": "OPEN_SESSION", "npcId": active_npc["id"], "overrides": overrides or None, "auditContext": args.audit_context})
                r = res["result"]
                last_choices = r.get("choices") or []
                if args.json:
                    print(json.dumps(r))
                elif args.audit_context:
                    print(format_context_card(r, flags=check_turn_invariants(r, "open")))
                else:
                    print(f"[OPEN route={r.get('route')}]")
                    print(_format_reply(r, not args.no_trace, args.explain))
                    if last_choices:
                        print("  [choices]")
                        for idx, ch in enumerate(last_choices, 1):
                            print(f"    {idx}. [{ch.get('kind')}] {ch.get('id')} — {ch.get('label')} ({ch.get('source')})")
            for utterance in args.say:
                res = client.send({"cmd": "SAY", "npcId": active_npc["id"], "text": utterance, "explain": args.explain, "overrides": overrides or None, "auditContext": args.audit_context})
                r = res["result"]
                last_choices = r.get("choices") or []
                if args.json:
                    print(json.dumps(r))
                elif args.audit_context:
                    print(format_context_card(r, flags=check_turn_invariants(r, f"say:{utterance}")))
                else:
                    print(_format_reply(r, not args.no_trace, args.explain))
            for pick in args.click:
                if not last_choices:
                    last_choices = client.send({"cmd": "GET_CHOICES", "npcId": active_npc["id"]}).get("choices") or []
                chosen = None
                if str(pick).isdigit():
                    i = int(pick) - 1
                    if 0 <= i < len(last_choices):
                        chosen = last_choices[i]
                if chosen is None:
                    for ch in last_choices:
                        if str(ch.get("id") or "") == str(pick) or str(pick).lower() in str(ch.get("label") or "").lower():
                            chosen = ch
                            break
                if chosen is None:
                    raise RuntimeError(f"choice not found: {pick}")
                res = client.send({"cmd": "CLICK_CHOICE", "npcId": active_npc["id"], "choice": chosen, "explain": args.explain, "auditContext": args.audit_context})
                r = res["result"]
                last_choices = r.get("choices") or []
                if args.json:
                    print(json.dumps(r))
                elif args.audit_context:
                    print(format_context_card(r, chosen.get("label"), flags=check_turn_invariants(r, f"click:{chosen.get('id')}")))
                else:
                    print(_format_reply(r, not args.no_trace, args.explain))
                    if last_choices:
                        print("  [choices]")
                        for idx, ch in enumerate(last_choices, 1):
                            print(f"    {idx}. [{ch.get('kind')}] {ch.get('id')} — {ch.get('label')}")
            if args.end:
                res = client.send({"cmd": "END_SESSION", "npcId": active_npc["id"], "overrides": overrides or None})
                r = res["result"]
                if args.json:
                    print(json.dumps(r))
                else:
                    print(_format_reply(r, not args.no_trace, args.explain))
            return 0
        return _repl(client, snapshot, active_npc)
    finally:
        client.close()


if __name__ == "__main__":
    raise SystemExit(main())
