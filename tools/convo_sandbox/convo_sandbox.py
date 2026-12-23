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
from typing import Any, Optional

HERE = Path(__file__).resolve().parent
CORE_REPO = HERE.parents[1]
WORKSHOP = CORE_REPO.parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from save_loader import list_saves, load_save_snapshot  # noqa: E402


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
    head = f"{result['npcName']}: {result['reply']}"
    lines = [head]
    if show_trace:
        tr = result.get("trace") or {}
        lines.append(
            f"  [trace] pool={tr.get('chosenPool')} var={tr.get('variant')} "
            f"intent={tr.get('intent')} stance={tr.get('stance')} mood={tr.get('mood')} "
            f"approval={tr.get('approval')} src={tr.get('source')}"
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
    parser.add_argument("--npc", help="NPC name or actor ID to talk to")
    parser.add_argument("--say", action="append", default=[], help="non-interactive utterance (repeatable)")
    parser.add_argument("--set", action="append", default=[], dest="sets", help="RAM-only edit scope.field=value")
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
        if args.state:
            st = client.send({"cmd": "STATE", "npcId": active_npc["id"]})
            print(json.dumps({"meta": st["meta"], "loaded": client.loaded, "world": st["world"], "player": st["player"], "npc": st["npc"]}, indent=2))
            return 0
        if args.say:
            for utterance in args.say:
                res = client.send({"cmd": "SAY", "npcId": active_npc["id"], "text": utterance, "explain": args.explain})
                if args.json:
                    print(json.dumps(res["result"]))
                else:
                    print(_format_reply(res["result"], not args.no_trace, args.explain))
            return 0
        return _repl(client, snapshot, active_npc)
    finally:
        client.close()


if __name__ == "__main__":
    raise SystemExit(main())
