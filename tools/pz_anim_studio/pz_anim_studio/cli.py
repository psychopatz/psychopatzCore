"""CLI entrypoint for pz-anim-studio (MCP server, workbench UI, inspect, render, verify)."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys
import threading
import time
import webbrowser

from .config import discover_config, resolve_clip_path
from .mcp_server import run_stdio_mcp
from .renderer import render_contact_sheet
from .scaffolder import verify_mod_animations
from .skeleton import inspect_clip, list_available_clips
from .workbench import create_workbench_server
from .xformat import parse_x_file


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="pz-anim-studio",
        description="Project Zomboid Build 42 Animation MCP Server & Isometric Workbench",
    )
    sub = parser.add_subparsers(dest="cmd")

    sub.add_parser("mcp", help="Run JSON-RPC 2.0 stdio MCP server (default if no subcommand).")

    p_wb = sub.add_parser("workbench", help="Start local 3D Isometric browser workbench.")
    p_wb.add_argument("--host", default="127.0.0.1")
    p_wb.add_argument("--port", type=int, default=8765)
    p_wb.add_argument("--open", action="store_true", help="Open Workbench automatically in default browser.")
    p_wb.add_argument("--clip", default=None, help="Optional initial clip to load.")
    p_wb.add_argument("--pair", default=None, help="Optional partner clip to load.")

    p_list = sub.add_parser("list", help="Search vanilla and mod .x animation clips.")
    p_list.add_argument("query", nargs="?", default="")
    p_list.add_argument("--scope", choices=["all", "vanilla", "mod"], default="all")
    p_list.add_argument("--limit", type=int, default=40)

    p_insp = sub.add_parser("inspect", help="Inspect a .x clip and print JSON telemetry.")
    p_insp.add_argument("clip")
    p_insp.add_argument("--samples", type=int, default=5)

    p_ren = sub.add_parser("render", help="Render multi-view PNG contact sheet for 1 or 2 clips.")
    p_ren.add_argument("clip")
    p_ren.add_argument("--pair", default=None, help="Optional second actor clip.")
    p_ren.add_argument("--offset", nargs=3, type=float, default=[0.0, 0.0, 0.0])
    p_ren.add_argument("--yaw", type=float, default=0.0)
    p_ren.add_argument("--frames", type=int, default=6)
    p_ren.add_argument("-o", "--output", required=True)

    p_ver = sub.add_parser("verify", help="Verify mod animations via pz_anim_verify + .x math audit.")
    p_ver.add_argument("mod_root")
    p_ver.add_argument("--tests", action="store_true")
    p_ver.add_argument("--console", action="store_true")

    args = parser.parse_args(argv)
    cmd = args.cmd or "mcp"
    cfg = discover_config()

    if cmd == "mcp":
        run_stdio_mcp()
        return 0

    if cmd == "workbench":
        port = args.port
        srv = None
        for offset in range(15):
            try:
                srv = create_workbench_server(host=args.host, port=port + offset, cfg=cfg)
                break
            except OSError:
                continue
        if srv is None:
            srv = create_workbench_server(host=args.host, port=0, cfg=cfg)
        actual_port = srv.server_address[1]
        url = f"http://{args.host}:{actual_port}"
        if args.clip:
            from urllib.parse import urlencode
            q = {"clipA": args.clip}
            if args.pair:
                q["clipB"] = args.pair
            url = f"{url}/?{urlencode(q)}"
        print(f"PZ Anim Studio Workbench running at {url}", flush=True)
        print("  Live AI-sync: ON (edits from MCP or disk hot-reload automatically)", flush=True)
        print("  Press Ctrl+C to stop.", flush=True)
        if args.open:
            def _open_later() -> None:
                time.sleep(0.35)
                try:
                    webbrowser.open(url)
                except Exception:
                    pass
            threading.Thread(target=_open_later, daemon=True).start()
        try:
            srv.serve_forever()
        except KeyboardInterrupt:
            pass
        return 0

    if cmd == "list":
        print(json.dumps(list_available_clips(query=args.query, scope=args.scope, limit=args.limit, cfg=cfg), indent=2))
        return 0

    if cmd == "inspect":
        clip = parse_x_file(resolve_clip_path(args.clip, cfg=cfg))
        print(json.dumps(inspect_clip(clip, sample_count=args.samples), indent=2))
        return 0

    if cmd == "render":
        ca = parse_x_file(resolve_clip_path(args.clip, cfg=cfg))
        cb = parse_x_file(resolve_clip_path(args.pair, cfg=cfg)) if args.pair else None
        out = render_contact_sheet(
            ca,
            output_path=Path(args.output),
            frame_count=args.frames,
            pair_clip=cb,
            pair_offset=(args.offset[0], args.offset[1], args.offset[2]),
            pair_yaw_deg=args.yaw,
        )
        print(f"Rendered: {out}")
        return 0

    if cmd == "verify":
        res = verify_mod_animations(args.mod_root, run_tests=args.tests, check_console=args.console, cfg=cfg)
        print(json.dumps(res, indent=2))
        vs = res.get("verify_script")
        return 0 if (not vs or vs.get("ok")) else 1

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
