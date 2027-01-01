"""Local HTTP server for the PZ Anim Studio Three.js 3D Web Workbench.

Serves the compiled React + TypeScript + Three.js frontend (`frontend/dist/`) alongside
REST endpoints for:
  - Skinned MaleBody.x / FemaleBody.x mesh payloads
  - Clip search, sampled pose + skinning matrix payloads, and live 2-actor spatial metrics
  - In-memory Dual-Actor Drafts with Undo/Redo, live bone rotation, and 2-bone IK solving
  - Live AI <-> Browser session sync (MCP edits auto-load without resetting camera)
  - ProjectHoomans Puppet Opera & Animation Studio exporter (with dry-run diff preview)
"""

from __future__ import annotations

import base64
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import mimetypes
from pathlib import Path
import re
import shutil
import subprocess
import threading
from typing import Any
from urllib.parse import parse_qs, urlparse
import xml.etree.ElementTree as ET

from .composer import apply_pose_edits, compose_clip
from .config import StudioConfig, discover_config, resolve_clip_path
from .drafts import (
    DraftManager,
    clip_to_sampled_payload,
    compute_pair_frame_metrics,
    compute_puppet_opera_coupling,
)
from .exporters.project_hoomans import export_to_project_hoomans
from .face_assets import (
    build_speech_cadence,
    generate_all_face_overlays,
    generate_face_overlay_image,
    get_face_catalog,
    get_face_overlay_path,
    get_vanilla_body_texture_path,
    list_face_assets_status,
    normalize_body,
    normalize_layer_and_variant,
    normalize_tone,
)
from .mesh import load_body_mesh
from .retarget import inspect_3d_animation, retarget_to_pz_clip
from .session import read_live_session, record_active_clip


def _resolve_import_source_path(body: dict[str, Any], cfg: StudioConfig) -> Path:
    """Resolve either a local source_path or a base64-uploaded 3D file cached under preview_dir/imports/uploads."""
    if body.get("file_base64"):
        raw_name = str(body.get("filename") or "uploaded.bvh")
        safe_name = re.sub(r"[^A-Za-z0-9._-]+", "_", Path(raw_name).name).strip("_") or "uploaded.bvh"
        up_dir = cfg.preview_dir / "imports" / "uploads"
        up_dir.mkdir(parents=True, exist_ok=True)
        dest = up_dir / safe_name
        raw_b64 = str(body["file_base64"])
        if "," in raw_b64 and raw_b64.startswith("data:"):
            raw_b64 = raw_b64.split(",", 1)[1]
        dest.write_bytes(base64.b64decode(raw_b64))
        return dest
    src = str(body.get("source_path") or "").strip()
    if not src:
        raise ValueError("Provide either 'source_path' or 'file_base64' + 'filename'")
    p = Path(src).expanduser().resolve()
    if not p.is_file():
        raise FileNotFoundError(f"Source 3D file not found: {p}")
    return p
from .skeleton import (
    compute_world_pose,
    get_skeleton_reference,
    inspect_clip,
    list_available_clips,
    transform_pose,
)
from .xformat import parse_x_file, write_x_clip

_REPO_ROOT = Path(__file__).resolve().parents[1]
_FRONTEND_DIST = _REPO_ROOT / "frontend" / "dist"

_FALLBACK_HTML = """<!doctype html>
<html lang="en">
<head><meta charset="utf-8" /><title>PZ ANIM STUDIO — Frontend Build Required</title></head>
<body style="background:#0f131b;color:#e4eaf5;font-family:system-ui,sans-serif;padding:32px;">
  <h1>PZ ANIM STUDIO</h1>
  <p>The Three.js frontend bundle has not been built yet. Run <code>./run.sh</code> or <code>cd frontend &amp;&amp; npm install &amp;&amp; npm run build</code>.</p>
</body>
</html>
"""


_ANIMSET_CACHE: list[dict[str, Any]] | None = None


def _parse_animset_node_meta(xml_path: Path, source_label: str) -> dict[str, Any] | None:
    try:
        root = ET.parse(xml_path).getroot()
    except Exception:
        return None
    if root.tag != "animNode":
        return None
    anim_name = (root.findtext("m_AnimName") or "").strip()
    if not anim_name:
        blend_anim = root.findtext("m_2DBlends/m_AnimName")
        if blend_anim:
            anim_name = blend_anim.strip()
    if not anim_name:
        return None
    node_name = (root.findtext("m_Name") or xml_path.stem).strip()
    looped = (root.findtext("m_Looped") or "true").strip().lower() == "true"
    speed_raw = (root.findtext("m_SpeedScale") or "1.0").strip()
    try:
        speed_val = float(speed_raw)
    except ValueError:
        speed_val = 1.0
    conds: list[str] = []
    for c in root.findall("m_Conditions"):
        cn = (c.findtext("m_Name") or "").strip()
        if not cn:
            continue
        cv = (c.findtext("m_BoolValue") or c.findtext("m_StringValue") or c.findtext("m_Value") or c.findtext("m_FloatValue") or "").strip()
        conds.append(f"{cn}={cv}" if cv else cn)

    parts = xml_path.parts
    actor_set = "unknown"
    state_dir = "unknown"
    for i, part in enumerate(parts):
        if part.lower() == "animsets":
            if i + 1 < len(parts):
                actor_set = parts[i + 1]
            if i + 2 < len(parts):
                state_dir = parts[i + 2]
            break

    return {
        "name": node_name,
        "anim_name": anim_name,
        "source": source_label,
        "actor_set": actor_set,
        "state_dir": state_dir,
        "looped": looped,
        "speed_scale": speed_val,
        "conditions": conds[:6],
        "path": str(xml_path.resolve()),
    }


def list_animset_xmls(
    query: str = "",
    scope: str = "all",
    limit: int = 80,
    cfg: StudioConfig | None = None,
    refresh: bool = False,
) -> dict[str, Any]:
    global _ANIMSET_CACHE
    cfg = cfg or discover_config()
    if _ANIMSET_CACHE is None or refresh:
        items: list[dict[str, Any]] = []
        if cfg.workshop_root and cfg.workshop_root.is_dir():
            for xml_p in sorted(cfg.workshop_root.rglob("AnimSets/**/*.xml")):
                # Identify workshop mod folder name
                rel = xml_p.relative_to(cfg.workshop_root)
                mod_label = rel.parts[0] if rel.parts else "mod"
                meta = _parse_animset_node_meta(xml_p, mod_label)
                if meta:
                    items.append(meta)
        if cfg.pz_media_dir and (cfg.pz_media_dir / "AnimSets").is_dir():
            for xml_p in sorted((cfg.pz_media_dir / "AnimSets").rglob("*.xml")):
                meta = _parse_animset_node_meta(xml_p, "vanilla")
                if meta:
                    items.append(meta)
        _ANIMSET_CACHE = items

    q = query.strip().lower()
    sc = (scope or "all").strip().lower()
    matches: list[dict[str, Any]] = []
    for item in _ANIMSET_CACHE:
        is_van = item["source"] == "vanilla"
        if sc == "mod" and is_van:
            continue
        if sc == "vanilla" and not is_van:
            continue
        if q:
            hay = f"{item['name']} {item['anim_name']} {item['source']} {item['state_dir']} {' '.join(item['conditions'])}".lower()
            if q not in hay:
                continue
        matches.append(item)
    return {
        "total_matches": len(matches),
        "animsets": matches[: max(1, min(limit, 10000))],
    }


def _safe_mtime(path_str: str) -> float:
    try:
        return float(Path(path_str).stat().st_mtime)
    except OSError:
        return 0.0


def list_unified_catalog(
    query: str = "",
    scope: str = "mods",
    kind: str = "all",
    mod_filter: str = "",
    sort: str = "newest",
    limit: int = 150,
    cfg: StudioConfig | None = None,
    refresh: bool = False,
) -> dict[str, Any]:
    """Unified dynamic animation catalog combining .x clips and AnimSet .xml nodes across all Workshop mods & vanilla."""
    cfg = cfg or discover_config()
    sc = (scope or "mods").strip().lower()
    kd = (kind or "all").strip().lower()
    mf = mod_filter.strip().lower()
    q = query.strip().lower()

    discovered_mods: set[str] = set()
    items: list[dict[str, Any]] = []

    # 1. Gather .x clips
    if kd in ("all", "x"):
        clip_scope = "mod" if sc == "mods" else sc
        clip_res = list_available_clips(query="", scope=clip_scope, limit=5000, cfg=cfg)
        for c in clip_res["clips"]:
            src = str(c.get("source") or "vanilla")
            if src.startswith("mod:"):
                mod_name = src.split(":", 1)[1]
                discovered_mods.add(mod_name)
            else:
                mod_name = "vanilla"
            items.append({
                "name": c["name"],
                "kind": "x",
                "mod": mod_name,
                "anim_name": c["name"],
                "rel_path": c.get("rel_path", ""),
                "path": c["path"],
            })

    # 2. Gather AnimSet .xml nodes
    if kd in ("all", "xml"):
        xml_scope = "mod" if sc == "mods" else sc
        xml_res = list_animset_xmls(query="", scope=xml_scope, limit=5000, cfg=cfg, refresh=refresh)
        for x in xml_res["animsets"]:
            mod_name = str(x.get("source") or "vanilla")
            if mod_name != "vanilla":
                discovered_mods.add(mod_name)
            items.append({
                "name": x["name"],
                "kind": "xml",
                "mod": mod_name,
                "anim_name": x["anim_name"],
                "actor_set": x.get("actor_set", ""),
                "state_dir": x.get("state_dir", ""),
                "looped": x.get("looped", True),
                "speed_scale": x.get("speed_scale", 1.0),
                "conditions": x.get("conditions", []),
                "path": x["path"],
            })

    # Also ensure discovered_mods includes all workshop mods even when filtered by kind
    if not discovered_mods and cfg.workshop_root and cfg.workshop_root.is_dir():
        for anim_dir in cfg.workshop_root.rglob("anims_X"):
            if anim_dir.is_dir():
                discovered_mods.add(anim_dir.relative_to(cfg.workshop_root).parts[0])

    filtered: list[dict[str, Any]] = []
    for it in items:
        if mf and it["mod"].lower() != mf:
            continue
        if q:
            hay = f"{it['name']} {it['anim_name']} {it['mod']} {it.get('state_dir', '')} {' '.join(it.get('conditions') or [])}".lower()
            if q not in hay:
                continue
        it["mtime"] = _safe_mtime(it["path"])
        filtered.append(it)

    sort_mode = (sort or "newest").strip().lower()
    if sort_mode == "newest":
        filtered.sort(key=lambda r: (-float(r.get("mtime") or 0.0), 0 if r["kind"] == "x" else 1, r["name"].lower()))
    elif sort_mode == "oldest":
        filtered.sort(key=lambda r: (float(r.get("mtime") or 0.0), 0 if r["kind"] == "x" else 1, r["name"].lower()))
    else:
        filtered.sort(key=lambda r: (0 if r["mod"] != "vanilla" else 1, r["mod"].lower(), 0 if r["kind"] == "x" else 1, r["name"].lower()))
    return {
        "mods": sorted(discovered_mods, key=str.lower),
        "sort": sort_mode,
        "total_matches": len(filtered),
        "items": filtered[: max(1, min(limit, 300))],
    }


_COMPLEMENTARY_ROLES: dict[str, str] = {
    "carrier": "passenger",
    "passenger": "carrier",
    "initiator": "partner",
    "partner": "initiator",
    "lead": "follow",
    "follow": "lead",
    "attacker": "victim",
    "victim": "attacker",
    "actor1": "actor2",
    "actor2": "actor1",
}


def _infer_pair_placement(hint: str) -> tuple[list[float], float]:
    """Return studio model-unit offset_b and yaw_b_deg (model_xz = pz_world_tiles / 1.5)."""
    h = hint.lower()
    if "handhold" in h:
        return [0.42, 0.0, 0.0], 0.0
    if "assist" in h:
        return [0.28, 0.0, 0.0], 0.0
    if "drag" in h:
        return [0.15, 0.0, 0.32], 180.0
    if "hug" in h:
        return [0.0, 0.0, -0.26], 180.0
    if "kiss" in h:
        return [0.0, 0.0, -0.28], 180.0
    if "dance" in h:
        return [0.0, 0.0, -0.40], 180.0
    # Princess / piggyback / shoulder carry share origin & facing
    return [0.0, 0.0, 0.0], 0.0


_OPERA_BLUEPRINTS_CACHE: tuple[float, list[dict[str, Any]]] | None = None


def _load_live_opera_blueprints(cfg: StudioConfig) -> list[dict[str, Any]]:
    """Read live Puppet Opera blueprints directly from ProjectHoomans Lua so the studio stays 1:1 downstream."""
    global _OPERA_BLUEPRINTS_CACHE
    if not cfg.workshop_root or not cfg.workshop_root.is_dir():
        return []
    ph_root = cfg.workshop_root / "ProjectHoomans"
    bp_file = ph_root / "Contents/mods/ProjectHoomans/42.23/media/lua/shared/PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
    builtins_file = bp_file.parent / "PNC_Choreography_Blueprints_Builtins.lua"
    carry_file = bp_file.parent / "PNC_Choreography_Blueprints_PlayerCarry.lua"
    if not bp_file.is_file():
        return []

    max_mtime = max(
        (f.stat().st_mtime for f in (bp_file, builtins_file, carry_file) if f.is_file()),
        default=0.0,
    )
    if _OPERA_BLUEPRINTS_CACHE is not None and _OPERA_BLUEPRINTS_CACHE[0] == max_mtime:
        return _OPERA_BLUEPRINTS_CACHE[1]

    lua_paths: list[str] = []
    for eroot in (ph_root, cfg.workshop_root / "psychopatzCore", cfg.workshop_root / "PsychopatzCore"):
        if eroot.is_dir():
            for cand in sorted(eroot.glob("Contents/mods/*/*/media/lua/shared")):
                lua_paths.append(f"{cand}/?.lua")
    pkg = ";".join(lua_paths)
    lua_code = f"""
package.path = "{pkg};" .. package.path
local B = require "PNC/Core/Choreography/PNC_Choreography_Blueprints"
for _, bp in ipairs(B.List() or {{}}) do
    local a2 = bp.actors and bp.actors.actor_2 or nil
    local c = a2 and a2.coupling or nil
    local offR = c and tonumber(c.offsetRight) or 0
    local offF = c and tonumber(c.offsetForward) or 0
    local offZ = c and tonumber(c.offsetZ) or 0
    local fm = c and tostring(c.facingMode or "match") or "match"
    for _, beat in ipairs(bp.beats or {{}}) do
        local a1d = bp.actors and bp.actors.actor_1 or {{}}
        local a2d = bp.actors and bp.actors.actor_2 or {{}}
        local k1 = (a1d.allowedKinds and a1d.allowedKinds[1]) or a1d.kind or "nearby_live_npc"
        local k2 = (a2d.allowedKinds and a2d.allowedKinds[1]) or a2d.kind or "nearby_live_npc"
        local t1 = B.GetTrack(beat, "actor_1", k1)
        local t2 = B.GetTrack(beat, "actor_2", k2)
        if type(t1) == "table" and type(t2) == "table" and t1.route == "anim_vars" and t2.route == "anim_vars" then
            print(table.concat({{
                tostring(bp.id or ""),
                tostring(t1.style or ""),
                tostring(t1.phase or beat.id or ""),
                tostring(t1.role or ""),
                tostring(t1.clip or ""),
                tostring(t2.role or ""),
                tostring(t2.clip or ""),
                string.format("%.4f", offR),
                string.format("%.4f", offF),
                string.format("%.4f", offZ),
                fm,
            }}, "\\t"))
        end
    end
end
"""
    pairs_out: list[dict[str, Any]] = []
    try:
        proc = subprocess.run(["lua", "-e", lua_code], capture_output=True, text=True, timeout=8)
        if proc.returncode == 0:
            for line in proc.stdout.splitlines():
                parts = line.split("\t")
                if len(parts) == 11:
                    off_r, off_f, off_z = float(parts[7]), float(parts[8]), float(parts[9])
                    fm = parts[10]
                    # Inverse of Model.worldToModel: model_xz = world_tile / 1.5, model_y = world_z / 0.6
                    model_off = [round(-off_r / 1.5, 4), round(off_z / 0.6, 4), round(-off_f / 1.5, 4)]
                    yaw_b = 180.0 if fm == "opposite" else 0.0
                    pairs_out.append({
                        "bp_id": parts[0],
                        "style": parts[1],
                        "phase": parts[2],
                        "role_a": parts[3],
                        "clip_a": parts[4],
                        "role_b": parts[5],
                        "clip_b": parts[6],
                        "offset_b": model_off,
                        "yaw_b_deg": yaw_b,
                    })
    except Exception:
        pass
    _OPERA_BLUEPRINTS_CACHE = (max_mtime, pairs_out)
    return pairs_out


def _detect_partner_for_clip(
    clip_ref: str,
    xml_meta: dict[str, Any] | None,
    clip_name: str,
    cfg: StudioConfig,
) -> dict[str, Any] | None:
    """Agnostically detect a complementary 2nd-actor clip using live ProjectHoomans blueprints first (1:1 parity)."""
    live_bps = _load_live_opera_blueprints(cfg)

    # 0. Exact live ProjectHoomans blueprint match (by style+phase+role or clip stem)
    if xml_meta and xml_meta.get("conditions"):
        cond_map: dict[str, str] = {}
        for entry in xml_meta["conditions"]:
            if "=" in entry:
                k, v = entry.split("=", 1)
                cond_map[k.strip()] = v.strip()
        style = cond_map.get("PNC_AnimStyle", "").lower()
        phase = cond_map.get("PNC_AnimPhase", "").lower()
        role = cond_map.get("PNC_AnimRole", "").lower()
        if style and phase and role:
            for bp in live_bps:
                if bp["style"].lower() == style and bp["phase"].lower() == phase:
                    if bp["role_a"].lower() == role:
                        partner_clip = bp["clip_b"]
                        off_b, yaw_b = bp["offset_b"], bp["yaw_b_deg"]
                    elif bp["role_b"].lower() == role:
                        partner_clip = bp["clip_a"]
                        off_b, yaw_b = bp["offset_b"], bp["yaw_b_deg"]
                    else:
                        continue
                    try:
                        p_b = resolve_clip_path(partner_clip, cfg=cfg)
                        return {
                            "clip_b": str(p_b),
                            "name_b": partner_clip,
                            "offset_b": off_b,
                            "yaw_b_deg": yaw_b,
                            "source_blueprint": bp["bp_id"],
                        }
                    except FileNotFoundError:
                        pass

    for bp in live_bps:
        if bp["clip_a"].lower() == clip_name.lower() or bp["clip_b"].lower() == clip_name.lower():
            partner_clip = bp["clip_b"] if bp["clip_a"].lower() == clip_name.lower() else bp["clip_a"]
            try:
                p_b = resolve_clip_path(partner_clip, cfg=cfg)
                return {
                    "clip_b": str(p_b),
                    "name_b": partner_clip,
                    "offset_b": bp["offset_b"],
                    "yaw_b_deg": bp["yaw_b_deg"],
                    "source_blueprint": bp["bp_id"],
                }
            except FileNotFoundError:
                pass

    # 1. Generic XML condition-based pairing fallback (for non-blueprint custom XMLs)
    if xml_meta and xml_meta.get("conditions"):
        cond_map: dict[str, str] = {}
        for entry in xml_meta["conditions"]:
            if "=" in entry:
                k, v = entry.split("=", 1)
                cond_map[k.strip()] = v.strip()
        role = cond_map.get("PNC_AnimRole")
        style = cond_map.get("PNC_AnimStyle")
        phase = cond_map.get("PNC_AnimPhase")
        if role and style and phase:
            comp_role = _COMPLEMENTARY_ROLES.get(role.lower())
            if comp_role:
                all_xmls = list_animset_xmls(query="", scope="mod", limit=10000, cfg=cfg)["animsets"]
                moving = cond_map.get("PNC_AnimMoving")
                for cand in all_xmls:
                    if cand["path"] == xml_meta["path"]:
                        continue
                    if cand["actor_set"] != xml_meta["actor_set"] and cand["state_dir"] != xml_meta["state_dir"]:
                        continue
                    cmap = {}
                    for ce in cand.get("conditions") or []:
                        if "=" in ce:
                            ck, cv = ce.split("=", 1)
                            cmap[ck.strip()] = cv.strip()
                    if (
                        cmap.get("PNC_AnimStyle", "").lower() == style.lower()
                        and cmap.get("PNC_AnimPhase", "").lower() == phase.lower()
                        and cmap.get("PNC_AnimRole", "").lower() == comp_role
                        and (moving is None or cmap.get("PNC_AnimMoving") == moving)
                    ):
                        off_b, yaw_b = _infer_pair_placement(f"{style} {xml_meta['name']}")
                        return {
                            "clip_b": cand["path"],
                            "name_b": cand["name"],
                            "offset_b": off_b,
                            "yaw_b_deg": yaw_b,
                        }

    # 2. Stem-based pairing for .x clips (Carry <-> Carried, Initiator <-> Partner, Lead <-> Follow)
    stem_pairs = [
        ("Carry", "Carried"),
        ("Carried", "Carry"),
        ("Initiator", "Partner"),
        ("Partner", "Initiator"),
        ("Lead", "Follow"),
        ("Follow", "Lead"),
    ]
    for a_tok, b_tok in stem_pairs:
        if a_tok in clip_name:
            cand_stem = clip_name.replace(a_tok, b_tok, 1)
            if cand_stem == clip_name:
                continue
            try:
                p_b = resolve_clip_path(cand_stem, cfg=cfg)
                off_b, yaw_b = _infer_pair_placement(clip_name)
                return {
                    "clip_b": str(p_b),
                    "name_b": cand_stem,
                    "offset_b": off_b,
                    "yaw_b_deg": yaw_b,
                }
            except FileNotFoundError:
                pass
    return None


_SAMPLED_CLIP_CACHE: dict[tuple[str, float, float], dict[str, Any]] = {}


def _build_sampled_clip_payload(clip_ref: str, cfg: StudioConfig, sample_fps: float = 24.0) -> dict[str, Any]:
    xml_meta: dict[str, Any] | None = None
    ref_path = Path(clip_ref).expanduser()
    if clip_ref.lower().endswith(".xml") and ref_path.is_file():
        xml_meta = _parse_animset_node_meta(ref_path, "xml")
        if not xml_meta or not xml_meta.get("anim_name"):
            raise ValueError(f"AnimSet XML '{clip_ref}' has no <m_AnimName> to preview")
        path = resolve_clip_path(xml_meta["anim_name"], cfg=cfg)
    else:
        path = resolve_clip_path(clip_ref, cfg=cfg)
    mtime = path.stat().st_mtime if path.is_file() else 0.0
    cache_key = (str(path), mtime, sample_fps)
    cached = _SAMPLED_CLIP_CACHE.get(cache_key)
    if cached is not None:
        payload = dict(cached)
    else:
        clip = parse_x_file(path)
        payload = clip_to_sampled_payload(clip, sample_fps=sample_fps, path_str=str(path), mtime=mtime)
        if len(_SAMPLED_CLIP_CACHE) > 64:
            _SAMPLED_CLIP_CACHE.clear()
        _SAMPLED_CLIP_CACHE[cache_key] = payload
        payload = dict(payload)
    if xml_meta:
        payload["xml_meta"] = xml_meta
    auto_pair = _detect_partner_for_clip(clip_ref, xml_meta, payload["name"], cfg)
    if auto_pair:
        payload["auto_pair"] = auto_pair
    return payload


def _backup_if_overwriting(path: Path) -> None:
    if path.is_file():
        bak = path.with_suffix(path.suffix + ".bak")
        if not bak.exists():
            shutil.copy2(path, bak)


def create_workbench_server(
    host: str = "127.0.0.1",
    port: int = 8765,
    cfg: StudioConfig | None = None,
    dist_dir: Path | None = None,
) -> ThreadingHTTPServer:
    cfg = cfg or discover_config()
    static_root = (dist_dir or _FRONTEND_DIST).resolve()
    drafts = DraftManager(cfg=cfg)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format: str, *args: Any) -> None:
            return

        def _send_bytes(self, raw: bytes, content_type: str, status: int = 200) -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(raw)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(raw)

        def _send_json(self, payload: Any, status: int = 200) -> None:
            raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self._send_bytes(raw, "application/json; charset=utf-8", status=status)

        def _read_json_body(self) -> dict[str, Any]:
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length > 0 else b"{}"
            data = json.loads(raw.decode("utf-8"))
            return data if isinstance(data, dict) else {}

        def _serve_static(self, req_path: str) -> bool:
            if not static_root.is_dir():
                return False
            rel = req_path.lstrip("/") or "index.html"
            target = (static_root / rel).resolve()
            # Prevent directory traversal outside static_root
            try:
                target.relative_to(static_root)
            except ValueError:
                return False
            if target.is_file():
                ctype, _ = mimetypes.guess_type(str(target))
                if not ctype:
                    if target.suffix == ".js":
                        ctype = "application/javascript; charset=utf-8"
                    elif target.suffix == ".css":
                        ctype = "text/css; charset=utf-8"
                    else:
                        ctype = "application/octet-stream"
                elif ctype.startswith("text/") or ctype in ("application/javascript", "application/json"):
                    ctype = f"{ctype}; charset=utf-8"
                self._send_bytes(target.read_bytes(), ctype)
                return True
            return False

        def do_GET(self) -> None:
            parsed = urlparse(self.path)
            qs = parse_qs(parsed.query)
            p = parsed.path

            if p in ("/", "/index.html"):
                if self._serve_static("index.html"):
                    return
                self._send_bytes(_FALLBACK_HTML.encode("utf-8"), "text/html; charset=utf-8")
                return

            if p.startswith("/assets/") or p in ("/favicon.ico", "/vite.svg"):
                if self._serve_static(p):
                    return
                self._send_json({"error": "Asset not found"}, status=404)
                return

            if p == "/api/skeleton":
                self._send_json(get_skeleton_reference(cfg))
                return

            if p == "/api/body_mesh":
                body = (qs.get("body") or ["male"])[0]
                mesh = load_body_mesh(body, cfg=cfg)
                if mesh is None:
                    self._send_json({"error": f"Body mesh '{body}' not found in PZ install"}, status=404)
                    return
                self._send_json(mesh.to_payload())
                return

            if p == "/api/body_texture":
                body = normalize_body((qs.get("body") or ["male"])[0])
                skin = (qs.get("skin") or ["human"])[0].lower()
                tone = normalize_tone((qs.get("tone") or ["1"])[0])
                tex_path = get_vanilla_body_texture_path(body=body, tone=tone, skin=skin, cfg=cfg)
                if tex_path is None:
                    self._send_json({"error": f"Texture for {body}/{skin}/tone={tone} not found"}, status=404)
                    return
                self._send_bytes(tex_path.read_bytes(), "image/png")
                return

            if p == "/api/face_overlay":
                body = normalize_body((qs.get("body") or ["male"])[0])
                tone = normalize_tone((qs.get("tone") or ["1"])[0])
                layer_q = (qs.get("layer") or [""])[0] or None
                variant_q = (qs.get("variant") or [""])[0] or None
                kind_q = (qs.get("kind") or [""])[0] or None
                try:
                    lyr, var = normalize_layer_and_variant(layer=layer_q, variant=variant_q, legacy_kind=kind_q)
                except ValueError as exc:
                    self._send_json({"error": str(exc)}, status=400)
                    return
                ov_path = get_face_overlay_path(body=body, tone=tone, layer=lyr, variant=var, cfg=cfg)
                if not ov_path.is_file():
                    img = generate_face_overlay_image(body=body, tone=tone, layer=lyr, variant=var, cfg=cfg)
                    img.save_png(ov_path)
                self._send_bytes(ov_path.read_bytes(), "image/png")
                return

            if p == "/api/face_catalog":
                self._send_json(get_face_catalog(cfg=cfg))
                return

            if p == "/api/face_assets/status":
                self._send_json(list_face_assets_status(cfg=cfg))
                return

            if p == "/api/clips":
                q = (qs.get("q") or [""])[0]
                scope = (qs.get("scope") or ["all"])[0]
                limit = int((qs.get("limit") or ["80"])[0])
                self._send_json(list_available_clips(query=q, scope=scope, limit=limit, cfg=cfg))
                return

            if p == "/api/animsets":
                q = (qs.get("q") or [""])[0]
                scope = (qs.get("scope") or ["all"])[0]
                limit = int((qs.get("limit") or ["80"])[0])
                refresh = (qs.get("refresh") or ["0"])[0] in ("1", "true")
                self._send_json(list_animset_xmls(query=q, scope=scope, limit=limit, cfg=cfg, refresh=refresh))
                return

            if p == "/api/catalog":
                q = (qs.get("q") or [""])[0]
                scope = (qs.get("scope") or ["mods"])[0]
                kind = (qs.get("kind") or ["all"])[0]
                mod_filter = (qs.get("mod") or [""])[0]
                sort = (qs.get("sort") or ["newest"])[0]
                limit = int((qs.get("limit") or ["150"])[0])
                refresh = (qs.get("refresh") or ["0"])[0] in ("1", "true")
                self._send_json(
                    list_unified_catalog(
                        query=q,
                        scope=scope,
                        kind=kind,
                        mod_filter=mod_filter,
                        sort=sort,
                        limit=limit,
                        cfg=cfg,
                        refresh=refresh,
                    )
                )
                return

            if p == "/api/clip_frames":
                clip_ref = (qs.get("clip") or [""])[0]
                if not clip_ref:
                    self._send_json({"error": "Missing 'clip' query parameter"}, status=400)
                    return
                try:
                    self._send_json(_build_sampled_clip_payload(clip_ref, cfg))
                except Exception as exc:
                    self._send_json({"error": str(exc)}, status=404)
                return

            if p == "/api/live_status":
                sess = read_live_session(cfg)
                a_path = (qs.get("clipA") or [""])[0]
                b_path = (qs.get("clipB") or [""])[0]
                sess["watched_a_mtime"] = Path(a_path).stat().st_mtime if (a_path and Path(a_path).is_file()) else 0.0
                sess["watched_b_mtime"] = Path(b_path).stat().st_mtime if (b_path and Path(b_path).is_file()) else 0.0
                self._send_json(sess)
                return

            if p == "/api/draft/state":
                self._send_json(drafts.get_state())
                return

            self._send_json({"error": "Not found"}, status=404)

        def do_POST(self) -> None:
            parsed = urlparse(self.path)
            p = parsed.path
            try:
                body = self._read_json_body()

                if p == "/api/pair_metrics":
                    clip_a_ref = str(body["clip_a"])
                    clip_b_ref = str(body["clip_b"])
                    offset_b = body.get("offset_b") or [0.0, 0.0, 0.0]
                    yaw_b_deg = float(body.get("yaw_b_deg") or 0.0)
                    sample_count = max(2, min(120, int(body.get("sample_count") or 30)))
                    ca = parse_x_file(resolve_clip_path(clip_a_ref, cfg=cfg))
                    cb = parse_x_file(resolve_clip_path(clip_b_ref, cfg=cfg))
                    off_t = (float(offset_b[0]), float(offset_b[1]), float(offset_b[2]))
                    frames_m = []
                    for i in range(sample_count):
                        u = i / float(max(1, sample_count - 1))
                        pa = compute_world_pose(ca, u * ca.max_tick)
                        pb = transform_pose(compute_world_pose(cb, u * cb.max_tick), offset=off_t, yaw_deg=yaw_b_deg)
                        frames_m.append(compute_pair_frame_metrics(pa, pb))
                    self._send_json({
                        "coupling": compute_puppet_opera_coupling(offset_b, yaw_b_deg),
                        "frames": frames_m,
                    })
                    return

                if p == "/api/draft/set":
                    res = drafts.set_draft(body.get("draft") or body, push_undo=bool(body.get("push_undo", True)))
                    self._send_json(res)
                    return

                if p == "/api/draft/preview":
                    if "draft" in body and isinstance(body["draft"], dict):
                        res = drafts.set_draft(body["draft"], push_undo=False)
                    else:
                        res = drafts.preview(sample_fps=float(body.get("sample_fps") or 24.0))
                    self._send_json(res)
                    return

                if p == "/api/draft/update_keyframe":
                    res = drafts.update_keyframe(
                        actor_key=str(body.get("actor") or "actor_a"),
                        kf_index=int(body.get("keyframe_index") or 0),
                        patch=body.get("patch") or {},
                        push_undo=bool(body.get("push_undo", True)),
                    )
                    self._send_json(res)
                    return

                if p == "/api/draft/solve_ik":
                    res = drafts.solve_ik(
                        actor_key=str(body.get("actor") or "actor_a"),
                        kf_index=int(body.get("keyframe_index") or 0),
                        limb=str(body["limb"]),
                        target_world=list(body["target"]),
                        pole=body.get("pole"),
                        weight=float(body.get("weight", 1.0)),
                        push_undo=bool(body.get("push_undo", False)),
                    )
                    self._send_json(res)
                    return

                if p == "/api/draft/undo":
                    self._send_json(drafts.undo())
                    return

                if p == "/api/draft/redo":
                    self._send_json(drafts.redo())
                    return

                if p == "/api/draft/save":
                    res = drafts.save_clips(
                        out_path_a=str(body["output_path_a"]),
                        out_path_b=body.get("output_path_b"),
                    )
                    self._send_json(res)
                    return

                if p == "/api/export/project_hoomans":
                    use_draft = bool(body.get("use_draft", False))
                    if use_draft:
                        clip_a_obj, clip_b_obj, st = drafts.compile_clips()
                        clip_a_arg: Any = clip_a_obj
                        clip_b_arg: Any = clip_b_obj
                        off_b = body.get("offset_b") or st.get("offset_b") or [0.0, 0.0, 0.45]
                        yaw_b = float(body.get("yaw_b_deg") if body.get("yaw_b_deg") is not None else st.get("yaw_b_deg", 180.0))
                    else:
                        clip_a_arg = body.get("clip_a")
                        clip_b_arg = body.get("clip_b")
                        off_b = body.get("offset_b") or [0.0, 0.0, 0.45]
                        yaw_b = float(body.get("yaw_b_deg") if body.get("yaw_b_deg") is not None else 180.0)

                    res = export_to_project_hoomans(
                        mod_root=str(body.get("mod_root") or "/home/psychopatz/Zomboid/Workshop/ProjectHoomans"),
                        mode=str(body.get("mode") or "puppet_opera"),
                        clip_a=clip_a_arg,
                        clip_a_name=str(body.get("clip_a_name") or "PNC_CustomA"),
                        clip_b=clip_b_arg,
                        clip_b_name=body.get("clip_b_name"),
                        subfolder=str(body.get("subfolder") or "PNC_Custom"),
                        style=str(body.get("style") or "custom_scene"),
                        role_a=str(body.get("role_a") or "Initiator"),
                        role_b=str(body.get("role_b") or "Partner"),
                        phase=str(body.get("phase") or "play"),
                        xml_prefix=body.get("xml_prefix"),
                        beat_mode=str(body.get("beat_mode") or "timed"),
                        looped=body.get("looped"),
                        priority=int(body.get("priority") or 110),
                        actor_sets=body.get("actor_sets"),
                        offset_b=off_b,
                        yaw_b_deg=yaw_b,
                        blueprint_id=body.get("blueprint_id"),
                        label=body.get("label"),
                        description=body.get("description"),
                        scene_type=body.get("scene_type"),
                        write_lua=bool(body.get("write_lua", True)),
                        lua_filename=body.get("lua_filename"),
                        bone_mask_preset=str(body.get("bone_mask_preset") or "upper_body"),
                        portrait_state=body.get("portrait_state"),
                        dry_run=bool(body.get("dry_run", True)),
                        cfg=cfg,
                    )
                    self._send_json(res)
                    return

                if p == "/api/import/inspect":
                    src_path = _resolve_import_source_path(body, cfg)
                    res = inspect_3d_animation(
                        path=src_path,
                        take_index=int(body.get("take_index") or 0),
                        rig_profile=str(body.get("rig_profile") or "auto"),
                        source_up=str(body.get("source_up") or "auto"),
                        source_forward=str(body.get("source_forward") or "auto"),
                        bone_map_overrides=body.get("bone_map_overrides"),
                        cfg=cfg,
                    )
                    self._send_json(res)
                    return

                if p == "/api/import/convert":
                    src_path = _resolve_import_source_path(body, cfg)
                    res = retarget_to_pz_clip(
                        source_path=src_path,
                        clip_name=body.get("clip_name"),
                        take_index=int(body.get("take_index") or 0),
                        rig_profile=str(body.get("rig_profile") or "auto"),
                        source_up=str(body.get("source_up") or "auto"),
                        source_forward=str(body.get("source_forward") or "auto"),
                        arm_rest_roll_deg=float(body.get("arm_rest_roll_deg") or 0.0),
                        root_scale=float(body["root_scale"]) if body.get("root_scale") not in (None, "", "auto") else None,
                        in_place=bool(body.get("in_place", True)),
                        ground_feet=bool(body.get("ground_feet", True)),
                        make_loop=bool(body.get("make_loop", False)),
                        loop_blend_fraction=float(body.get("loop_blend_fraction") or 0.12),
                        trim_start_sec=float(body.get("trim_start_sec") or 0.0),
                        trim_end_sec=float(body["trim_end_sec"]) if body.get("trim_end_sec") not in (None, "") else None,
                        speed_scale=float(body.get("speed_scale") or 1.0),
                        fps=float(body.get("fps") or 30.0),
                        mirror=bool(body.get("mirror", False)),
                        root_yaw_deg=float(body.get("root_yaw_deg") or 0.0),
                        bone_map_overrides=body.get("bone_map_overrides"),
                        output_path=body.get("output_path"),
                        validate_jassimp=bool(body.get("validate_jassimp", True)),
                        cfg=cfg,
                    )
                    out_p = res["output_path"]
                    record_active_clip(out_p, note=f"Imported 3D ({res['detected_rig']})", cfg=cfg)
                    res["clip_payload"] = _build_sampled_clip_payload(out_p, cfg)
                    self._send_json(res)
                    return

                if p == "/api/face_assets/regenerate":
                    res = generate_all_face_overlays(cfg=cfg)
                    self._send_json(res)
                    return

                if p == "/api/face_speech/cadence":
                    text = str(body.get("text") or "")
                    wps = float(body.get("words_per_sec") or 15.0)
                    feeling = str(body.get("feeling") or "calm")
                    intensity = str(body.get("intensity") or "moderate")
                    self._send_json(build_speech_cadence(text, words_per_sec=wps, feeling=feeling, intensity=intensity))
                    return

                if p == "/api/edit/compose":
                    out_path = Path(str(body["output_path"])).expanduser().resolve()
                    _backup_if_overwriting(out_path)
                    clip = compose_clip(
                        base_clip=str(body["base_clip"]),
                        clip_name=out_path.stem,
                        speed_scale=float(body.get("speed_scale") or 1.0),
                        root_yaw_deg=float(body.get("root_yaw_deg") or 0.0),
                        pelvis_offset=body.get("pelvis_offset"),
                        mirror=bool(body.get("mirror", False)),
                        make_loop=bool(body.get("make_loop", False)),
                        ground_feet=bool(body.get("ground_feet", False)),
                        zero_root_xy=bool(body.get("zero_root_xy", False)),
                        cfg=cfg,
                    )
                    saved = write_x_clip(clip, out_path)
                    record_active_clip(saved, note="Workbench transform", cfg=cfg)
                    self._send_json({"written_path": str(saved), "telemetry": inspect_clip(clip, sample_count=3)})
                    return

                if p == "/api/edit/pose":
                    out_path = Path(str(body["output_path"])).expanduser().resolve()
                    _backup_if_overwriting(out_path)
                    clip = apply_pose_edits(
                        clip_ref=str(body["clip"]),
                        clip_name=out_path.stem,
                        rotations=body.get("rotations"),
                        ik_targets=body.get("ik_targets"),
                        procedural=body.get("procedural"),
                        ground_feet=bool(body.get("ground_feet", False)),
                        make_loop=bool(body.get("make_loop", False)),
                        cfg=cfg,
                    )
                    saved = write_x_clip(clip, out_path)
                    record_active_clip(saved, note="Workbench pose/IK edit", cfg=cfg)
                    self._send_json({"written_path": str(saved), "telemetry": inspect_clip(clip, sample_count=3)})
                    return

                self._send_json({"error": "Unknown API endpoint"}, status=404)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=400)

    return ThreadingHTTPServer((host, port), Handler)


class WorkbenchManager:
    """Manages an optional background Workbench HTTP server inside the MCP server process."""

    def __init__(self, cfg: StudioConfig | None = None) -> None:
        self.cfg = cfg or discover_config()
        self._lock = threading.Lock()
        self._server: ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None
        self._url: str | None = None

    def start(self, host: str = "127.0.0.1", port: int = 8765) -> dict[str, Any]:
        with self._lock:
            if self._server is not None and self._thread is not None and self._thread.is_alive():
                return {"running": True, "url": self._url}
            srv = create_workbench_server(host=host, port=port, cfg=self.cfg)
            actual_port = srv.server_address[1]
            self._server = srv
            self._url = f"http://{host}:{actual_port}"
            self._thread = threading.Thread(target=srv.serve_forever, daemon=True)
            self._thread.start()
            return {"running": True, "url": self._url}

    def status(self) -> dict[str, Any]:
        with self._lock:
            running = self._server is not None and self._thread is not None and self._thread.is_alive()
            return {"running": running, "url": self._url if running else None}

    def stop(self) -> dict[str, Any]:
        with self._lock:
            if self._server is not None:
                self._server.shutdown()
                self._server.server_close()
                self._server = None
                self._thread = None
                self._url = None
            return {"running": False, "url": None}
