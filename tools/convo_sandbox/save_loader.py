"""Read-only PZ Build 42.23 save loader for convo_sandbox.

Reads ModStorage binary shards (via tools/profiler/modstorage_reader.py) and
optional legacy global_mod_data.bin (via tools/profiler/moddata_reader.py) plus
native player state from players.db (via player_engine_state.py). Never writes
to any save or ModStorage directory.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import sys
from typing import Any, Optional

TOOLS_DIR = Path(__file__).resolve().parent.parent
PROFILER_DIR = TOOLS_DIR / "profiler"
if str(PROFILER_DIR) not in sys.path:
    sys.path.insert(0, str(PROFILER_DIR))

import modstorage_reader as msr  # noqa: E402
from player_engine_state import OfflinePlayerEngineStateProvider  # noqa: E402


def default_saves_root() -> Path:
    return Path.home() / "Zomboid" / "Saves"


def _decode_string_table(payload: bytes, sections: list[dict[str, Any]]) -> list[str]:
    for sec in sections:
        if sec["id"] == 0:
            cur = msr._Cursor(payload, sec["offset"])
            cur.end = min(len(payload), sec["offset"] + sec["length"])
            count = cur.read_u16()
            return [cur.read_string() or "" for _ in range(count)]
    return []


def _read_active_shard(world_uuid: str, shard: str, root: Optional[Path] = None) -> tuple[Optional[bytes], list[dict[str, Any]], list[str]]:
    storage_root = Path(root) if root else msr.default_modstorage_root()
    base = storage_root / "worlds" / world_uuid / shard
    candidates = []
    for suffix in (".a.bin", ".b.bin"):
        candidate = base.with_name(base.name + suffix)
        if candidate.is_file():
            try:
                info = msr.inspect_shard_file(candidate, decode_values=False)
                if info.get("crcOk"):
                    candidates.append((info["generation"], candidate, info["sections"]))
            except ValueError:
                continue
    if not candidates:
        return None, [], []
    candidates.sort(key=lambda item: item[0], reverse=True)
    _, path, sections = candidates[0]
    raw = path.read_bytes()
    payload = msr._decode_bulk_payload(raw, msr.HEADER_SIZE)
    strings = _decode_string_table(payload, sections)
    return payload, sections, strings


def _decode_list_shard(world_uuid: str, shard: str, root: Optional[Path] = None) -> list[Any]:
    payload, sections, strings = _read_active_shard(world_uuid, shard, root)
    if payload is None:
        return []
    for sec in sections:
        if sec["id"] != 0:
            cur = msr._Cursor(payload, sec["offset"], strings=strings)
            cur.end = min(len(payload), sec["offset"] + sec["length"])
            try:
                count = cur.read_u16()
                return [cur.read_value(0, max_items=2000, max_string=4096) for _ in range(count)]
            except ValueError:
                return []
    return []


def _decode_kv_shard(world_uuid: str, shard: str, root: Optional[Path] = None) -> dict[str, Any]:
    payload, sections, strings = _read_active_shard(world_uuid, shard, root)
    if payload is None:
        return {}
    out: dict[str, Any] = {}
    for sec in sections:
        if sec["id"] != 0:
            cur = msr._Cursor(payload, sec["offset"], strings=strings)
            cur.end = min(len(payload), sec["offset"] + sec["length"])
            try:
                count = cur.read_u16()
                for _ in range(count):
                    key = cur.read_string() or ""
                    val = cur.read_value(0, max_items=2000, max_string=4096)
                    if key:
                        out[key] = val
            except ValueError:
                pass
    return out


def _decode_map_shard(world_uuid: str, shard: str, root: Optional[Path] = None) -> dict[str, Any]:
    payload, sections, strings = _read_active_shard(world_uuid, shard, root)
    if payload is None:
        return {}
    for sec in sections:
        if sec["id"] != 0:
            cur = msr._Cursor(payload, sec["offset"], strings=strings)
            cur.end = min(len(payload), sec["offset"] + sec["length"])
            # Try single map value first, then u16 count + string-keyed entries.
            saved_pos = cur.pos
            try:
                val = cur.read_value(0, max_items=2000, max_string=4096)
                if isinstance(val, dict) and cur.pos >= cur.end - 1:
                    return val
            except ValueError:
                pass
            cur.pos = saved_pos
            out: dict[str, Any] = {}
            try:
                count = cur.read_u16()
                for _ in range(count):
                    key = cur.read_string() or ""
                    val = cur.read_value(0, max_items=2000, max_string=4096)
                    if key:
                        out[key] = val
            except ValueError:
                pass
            return out
    return {}


@dataclass
class SaveInfo:
    world_uuid: str
    save_name: str
    last_saved_ms: int
    shard_count: int
    save_dir: Optional[str]
    npc_count: int = 0


def _quick_count_npcs(world_uuid: str, modstorage_root: Optional[Path] = None) -> int:
    try:
        shards_info = msr.list_world_shards(world_uuid, modstorage_root, limit=256)
    except Exception:
        return 0
    total = 0
    for s in shards_info.get("shards") or []:
        name = str(s.get("shard") or "")
        if not name.startswith("core/actors_cold_b"):
            continue
        payload, sections, _strings = _read_active_shard(world_uuid, name, modstorage_root)
        if payload is None:
            continue
        for sec in sections:
            if sec["id"] != 0:
                cur = msr._Cursor(payload, sec["offset"])
                cur.end = min(len(payload), sec["offset"] + sec["length"])
                try:
                    total += int(cur.read_u16())
                except ValueError:
                    pass
                break
    return total


def _find_save_dir(save_name: Optional[str], saves_root: Path) -> Optional[Path]:
    if not save_name or not saves_root.is_dir():
        return None
    for mode_dir in sorted(saves_root.iterdir()):
        if not mode_dir.is_dir():
            continue
        candidate = mode_dir / save_name
        if candidate.is_dir():
            return candidate
    return None


def list_saves(
    modstorage_root: Optional[Path] = None,
    saves_root: Optional[Path] = None,
) -> list[SaveInfo]:
    s_root = saves_root or default_saves_root()
    data = msr.list_worlds(modstorage_root)
    worlds = data.get("worlds") or []
    rows = []
    for entry in worlds:
        world_uuid = str(entry.get("worldUuid") or "")
        save_name = str(entry.get("saveName") or "")
        save_dir = _find_save_dir(save_name, s_root)
        rows.append(SaveInfo(
            world_uuid=world_uuid,
            save_name=save_name,
            last_saved_ms=int(entry.get("lastSavedMs") or 0),
            shard_count=int(entry.get("shardCount") or 0),
            save_dir=str(save_dir) if save_dir else None,
            npc_count=_quick_count_npcs(world_uuid, modstorage_root),
        ))
    rows.sort(key=lambda r: r.last_saved_ms, reverse=True)
    return rows


def resolve_save(
    selector: Optional[str] = None,
    modstorage_root: Optional[Path] = None,
    saves_root: Optional[Path] = None,
) -> SaveInfo:
    saves = list_saves(modstorage_root, saves_root)
    if not saves:
        raise FileNotFoundError("no ModStorage worlds found")
    if not selector:
        for row in saves:
            if row.npc_count > 0:
                return row
        return saves[0]
    needle = str(selector).strip()
    needle_name = Path(needle).name
    for row in saves:
        if row.world_uuid == needle or row.save_name == needle or row.save_name == needle_name:
            return row
        if row.save_dir and Path(row.save_dir).resolve() == Path(needle).resolve():
            return row
    for row in saves:
        if needle.lower() in row.save_name.lower() or needle.lower() in row.world_uuid.lower():
            return row
    raise FileNotFoundError(f"save not found: {selector}")


def _extract_npc_record(actor_id: str, cold: dict[str, Any], hot: dict[str, Any], needs: Any) -> dict[str, Any]:
    identity = cold.get("identity") if isinstance(cold.get("identity"), dict) else {}
    exts = hot.get("extensions") if isinstance(hot.get("extensions"), dict) else {}
    sw = exts.get("PsychopatzCore.SurvivorWorld") if isinstance(exts.get("PsychopatzCore.SurvivorWorld"), dict) else {}
    ph = exts.get("ProjectHoomans.ActorExtension") if isinstance(exts.get("ProjectHoomans.ActorExtension"), dict) else {}
    social = hot.get("social") if isinstance(hot.get("social"), dict) else {}
    rels = social.get("relationships") if isinstance(social.get("relationships"), dict) else {}
    survivor = identity.get("survivor") if isinstance(identity.get("survivor"), dict) else {}
    pos = hot.get("position") if isinstance(hot.get("position"), dict) else {}
    display_name = str(identity.get("displayName") or survivor.get("forename") or actor_id)
    traits_raw = identity.get("traits") or ph.get("traits") or []
    traits = [str(t) for t in traits_raw] if isinstance(traits_raw, list) else [
        str(k) for k, v in traits_raw.items() if v
    ] if isinstance(traits_raw, dict) else []
    gender = str(
        identity.get("gender")
        or survivor.get("gender")
        or ("female" if (identity.get("isFemale") or survivor.get("female") or survivor.get("isFemale")) else "male")
    )
    persona = cold.get("persona") if isinstance(cold.get("persona"), dict) else {}
    personality = (
        persona.get("personality") if isinstance(persona.get("personality"), dict)
        else (cold.get("personality") if isinstance(cold.get("personality"), dict)
              else (hot.get("personality") if isinstance(hot.get("personality"), dict) else {}))
    )
    return {
        "id": actor_id,
        "name": display_name,
        "gender": gender,
        "isFemale": gender.lower() == "female",
        "age": identity.get("age"),
        "archetypeID": str(identity.get("archetypeID") or ph.get("archetypeID") or "general"),
        "role": str(sw.get("role") or ph.get("role") or "survivor"),
        "factionID": sw.get("factionID") or ph.get("factionID"),
        "communityID": sw.get("communityID") or ph.get("communityID"),
        "identitySeed": identity.get("identitySeed") or actor_id,
        "socialStyle": str(identity.get("socialStyle") or ph.get("socialStyle") or "neutral"),
        "traits": traits,
        "personality": personality,
        "mood": "calm",
        "injured": False,
        "stance": "neutral",
        "x": pos.get("x") or 0,
        "y": pos.get("y") or 0,
        "z": pos.get("z") or 0,
        "recruited": bool(ph.get("recruited")),
        "relationships": rels,
        "needs": needs if isinstance(needs, dict) else {},
        "health": ph.get("health") if isinstance(ph.get("health"), dict) else {"state": "healthy"},
        "appearance": cold.get("appearance") if isinstance(cold.get("appearance"), dict) else {},
    }


def _load_player(save_dir: Optional[str], world_uuid: str, modstorage_root: Optional[Path]) -> dict[str, Any]:
    player: dict[str, Any] = {
        "username": "player",
        "displayName": "Survivor",
        "uuid": None,
        "needs": {},
        "stats": {},
        "inventoryCount": 0,
        "source": "default",
    }
    pid = _decode_map_shard(world_uuid, "core/player_identity", modstorage_root)
    if pid:
        player["uuid"] = pid.get("uuid")
        player["accountKey"] = pid.get("accountKey")
    if save_dir:
        players_db = Path(save_dir) / "players.db"
        if players_db.is_file():
            try:
                import sqlite3
                conn = sqlite3.connect(f"file:{players_db}?mode=ro&immutable=1", uri=True)
                try:
                    row = conn.execute("SELECT id, name FROM localPlayers LIMIT 1").fetchone()
                    if row:
                        if row[1]:
                            player["displayName"] = str(row[1])
                            player["username"] = str(row[1])
                        player["source"] = "players.db"
                finally:
                    conn.close()
                provider = OfflinePlayerEngineStateProvider()
                state = provider.project(Path(save_dir))
                if isinstance(state, dict) and state.get("available") is not False:
                    player["source"] = "players.db"
                    if isinstance(state.get("inventory"), dict):
                        items = state["inventory"].get("items")
                        if isinstance(items, list):
                            player["inventoryCount"] = len(items)
                            player["inventorySample"] = [
                                str(it.get("fullType") or it.get("type") or "")
                                for it in items[:12] if isinstance(it, dict)
                            ]
                            inv_names: list[str] = []
                            seen_names: set[str] = set()
                            for it in items:
                                if not isinstance(it, dict):
                                    continue
                                label = str(
                                    it.get("displayName")
                                    or it.get("name")
                                    or str(it.get("fullType") or it.get("type") or "").rsplit(".", 1)[-1]
                                ).strip()
                                key = label.lower()
                                if label and key not in seen_names:
                                    seen_names.add(key)
                                    inv_names.append(label)
                                    if len(inv_names) >= 32:
                                        break
                            player["inventoryItems"] = inv_names
                    elif isinstance(state.get("items"), list):
                        player["inventoryCount"] = len(state["items"])
                    if isinstance(state.get("needs"), dict):
                        player["needs"] = state["needs"]
                    if isinstance(state.get("stats"), dict):
                        player["stats"] = state["stats"]
            except Exception as exc:
                player["playersDbWarning"] = str(exc)[:200]
    return player


def load_save_snapshot(
    selector: Optional[str] = None,
    modstorage_root: Optional[Path] = None,
    saves_root: Optional[Path] = None,
) -> dict[str, Any]:
    """Load a complete read-only in-memory snapshot for convo_sandbox."""
    save = resolve_save(selector, modstorage_root, saves_root)
    shards_info = msr.list_world_shards(save.world_uuid, modstorage_root, limit=256)
    shard_names = [str(s.get("shard") or "") for s in shards_info.get("shards") or []]

    cold_by_id: dict[str, dict[str, Any]] = {}
    hot_by_id: dict[str, dict[str, Any]] = {}
    for name in shard_names:
        if name.startswith("core/actors_cold_b"):
            for item in _decode_list_shard(save.world_uuid, name, modstorage_root):
                if isinstance(item, dict) and item.get("actorId"):
                    cold_by_id[str(item["actorId"])] = item
        elif name.startswith("core/actors_hot_b"):
            for actor_id, item in _decode_kv_shard(save.world_uuid, name, modstorage_root).items():
                if isinstance(item, dict):
                    hot_by_id[str(actor_id)] = item

    needs_map = _decode_map_shard(save.world_uuid, "hoomans/needs", modstorage_root)
    all_ids = sorted(set(cold_by_id.keys()) | set(hot_by_id.keys()))
    npcs: dict[str, dict[str, Any]] = {}
    for actor_id in all_ids:
        npcs[actor_id] = _extract_npc_record(
            actor_id,
            cold_by_id.get(actor_id) or {},
            hot_by_id.get(actor_id) or {},
            needs_map.get(actor_id) if isinstance(needs_map, dict) else None,
        )

    player = _load_player(save.save_dir, save.world_uuid, modstorage_root)
    return {
        "meta": {
            "worldUuid": save.world_uuid,
            "saveName": save.save_name,
            "saveDir": save.save_dir,
            "lastSavedMs": save.last_saved_ms,
            "npcCount": len(npcs),
            "readOnly": True,
        },
        "world": {
            "power": True,
            "water": True,
            "weather": "clear",
            "isNight": False,
            "worldAgeHours": 48,
        },
        "player": player,
        "npcs": npcs,
    }
