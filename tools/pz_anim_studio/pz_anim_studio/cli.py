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
from .face_assets import export_mod_facial_assets, generate_all_face_overlays, render_face_qa_sheet
from .mcp_server import run_stdio_mcp
from .renderer import render_contact_sheet
from .retarget import inspect_3d_animation, retarget_to_pz_clip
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
    p_ren.add_argument("--views", default=None, help="Comma-separated camera views (e.g. portrait,front,side or iso,front,side).")
    p_ren.add_argument("--view", default=None, help="Single camera view shorthand (e.g. portrait).")
    p_ren.add_argument("-o", "--output", required=True)

    p_ver = sub.add_parser("verify", help="Verify mod animations via pz_anim_verify + .x math audit.")
    p_ver.add_argument("mod_root")
    p_ver.add_argument("--tests", action="store_true")
    p_ver.add_argument("--console", action="store_true")

    p_imp = sub.add_parser("import", help="Import & auto-retarget .fbx/.glb/.gltf/.bvh into PZ Build 42 .x.")
    p_imp.add_argument("source", help="Path to source 3D animation (.fbx, .glb, .gltf, .bvh, .dae).")
    p_imp.add_argument("-o", "--output", default=None, help="Output .x file path.")
    p_imp.add_argument("--name", default=None, help="Clip / AnimationSet name.")
    p_imp.add_argument("--take", type=int, default=0, help="Animation take index (default: 0).")
    p_imp.add_argument("--rig", default="auto", choices=["auto", "mixamo", "unity_vrm", "unreal", "bvh_cmu", "pz_bip01"])
    p_imp.add_argument("--up", default="auto", help="Source up axis (auto, Y, Z).")
    p_imp.add_argument("--forward", default="auto", help="Source forward axis (auto, +Z, -Z, +X, -X).")
    p_imp.add_argument("--arm-roll", type=float, default=0.0, help="Arm rest-pose roll calibration in degrees.")
    p_imp.add_argument("--in-place", action="store_true", default=False, help="Zero travelling XY root motion.")
    p_imp.add_argument("--ground-feet", action="store_true", default=False, help="Pin lowest foot to Y=0.065.")
    p_imp.add_argument("--loop", action="store_true", default=False, help="Make seamless loop.")
    p_imp.add_argument("--mirror", action="store_true", default=False, help="Mirror left <-> right.")
    p_imp.add_argument("--speed", type=float, default=1.0, help="Playback speed multiplier.")
    p_imp.add_argument("--fps", type=float, default=30.0, help="Output sample FPS.")
    p_imp.add_argument("--inspect", action="store_true", help="Inspect takes/rig/axes only (do not write .x).")
    p_imp.add_argument("--no-jassimp", action="store_true", help="Skip native PZ Jassimp validation.")

    p_faces = sub.add_parser("faces", help="Generate original 256x256 facial overlay PNGs into PsychopatzCore.")
    p_faces.add_argument("--qa-sheet", default=None, help="Optional path to save a zoomed 2D face QA contact sheet PNG.")
    p_faces.add_argument("--scale", type=int, default=6, help="Zoom factor for --qa-sheet (default: 6).")
    p_faces.add_argument("--export-mod", action="store_true", help="Also emit Build 42 ClothingItem XMLs, fileGuidTable.xml, and PC_FacialExpressions.txt.")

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
        views = None
        if args.views:
            views = [v.strip() for v in args.views.split(",") if v.strip()]
        elif args.view:
            views = [args.view.strip()]
        out = render_contact_sheet(
            ca,
            output_path=Path(args.output),
            frame_count=args.frames,
            views=views,
            pair_clip=cb,
            pair_offset=(args.offset[0], args.offset[1], args.offset[2]),
            pair_yaw_deg=args.yaw,
        )
        print(f"Rendered: {out}")
        return 0

    if cmd == "import":
        if args.inspect:
            res = inspect_3d_animation(
                path=args.source,
                take_index=args.take,
                rig_profile=args.rig,
                source_up=args.up,
                source_forward=args.forward,
                cfg=cfg,
            )
            print(json.dumps(res, indent=2))
            return 0
        res = retarget_to_pz_clip(
            source_path=args.source,
            clip_name=args.name,
            take_index=args.take,
            rig_profile=args.rig,
            source_up=args.up,
            source_forward=args.forward,
            arm_rest_roll_deg=args.arm_roll,
            in_place=args.in_place,
            ground_feet=args.ground_feet,
            make_loop=args.loop,
            mirror=args.mirror,
            speed_scale=args.speed,
            fps=args.fps,
            output_path=args.output,
            validate_jassimp=not args.no_jassimp,
            cfg=cfg,
        )
        print(json.dumps(res, indent=2))
        return 0 if (res.get("ok") and (args.no_jassimp or (res.get("jassimp") or {}).get("ok"))) else 1

    if cmd == "faces":
        res = generate_all_face_overlays(cfg=cfg)
        if args.export_mod:
            res["mod_export"] = export_mod_facial_assets(cfg=cfg)
        if args.qa_sheet:
            qa_path = render_face_qa_sheet(Path(args.qa_sheet), cfg=cfg, scale=max(2, int(args.scale)))
            res["qa_sheet"] = str(qa_path)
        print(json.dumps(res, indent=2))
        return 0 if res.get("ok") else 1

    if cmd == "verify":
        res = verify_mod_animations(args.mod_root, run_tests=args.tests, check_console=args.console, cfg=cfg)
        print(json.dumps(res, indent=2))
        vs = res.get("verify_script")
        return 0 if (not vs or vs.get("ok")) else 1

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
