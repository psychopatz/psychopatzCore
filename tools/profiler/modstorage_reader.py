"""Read-only, token-bounded inspector for PsychopatzCore ModStorage (PZS1 v2) shards.

Parses `<Zomboid>/mod_storage/psychopatzcore/worlds/index.json` and binary `.a.bin`
/ `.b.bin` shards directly without executing Lua or mutating save files.
"""

from __future__ import annotations

import json
import struct
import zlib
from pathlib import Path
from typing import Any, Optional

PZS1_MAGIC = 0x505A5331
PZS1_FORMAT_VERSION = 2
HEADER_FMT = ">IHHHHqII"
HEADER_SIZE = struct.calcsize(HEADER_FMT)
SECTION_FMT = ">HHII"
SECTION_SIZE = struct.calcsize(SECTION_FMT)

VAL_NIL, VAL_FALSE, VAL_TRUE, VAL_INT = 0, 1, 2, 3
VAL_DOUBLE, VAL_STR, VAL_ARRAY, VAL_MAP, VAL_INTERNED_STR = 4, 5, 6, 7, 8


def default_modstorage_root(zomboid_dir: Optional[Path] = None) -> Path:
    base = Path(zomboid_dir).expanduser() if zomboid_dir else Path.home() / "Zomboid"
    return base / "mod_storage" / "psychopatzcore"


def _decode_modified_utf8_bytes(encoded: bytes) -> bytes:
    """Decode Java Modified UTF-8 stream bytes back into exact 0..255 payload bytes."""
    out = bytearray()
    i = 0
    n = len(encoded)
    while i < n:
        b1 = encoded[i]
        if 0x01 <= b1 <= 0x7F:
            out.append(b1)
            i += 1
        elif 0xC0 <= b1 <= 0xDF:
            if i + 1 >= n:
                raise ValueError("truncated_modified_utf8")
            b2 = encoded[i + 1]
            if (b2 & 0xC0) != 0x80:
                raise ValueError("invalid_modified_utf8_continuation")
            val = ((b1 & 0x1F) << 6) | (b2 & 0x3F)
            if val > 0xFF:
                raise ValueError(f"modified_utf8_out_of_byte_range:{val}")
            out.append(val)
            i += 2
        else:
            raise ValueError(f"invalid_modified_utf8_lead:0x{b1:02x}")
    return bytes(out)


def _decode_bulk_payload(raw: bytes, offset: int) -> bytes:
    """Decode v2 bulk chunk framing (U16 chunkCount + chunkCount x writeUTF frames)."""
    if offset + 2 > len(raw):
        raise ValueError("truncated_chunk_count")
    (chunk_count,) = struct.unpack_from(">H", raw, offset)
    pos = offset + 2
    chunks: list[bytes] = []
    for _ in range(chunk_count):
        if pos + 2 > len(raw):
            raise ValueError("truncated_chunk_length")
        (utf_len,) = struct.unpack_from(">H", raw, pos)
        pos += 2
        if pos + utf_len > len(raw):
            raise ValueError("truncated_chunk_body")
        chunks.append(_decode_modified_utf8_bytes(raw[pos : pos + utf_len]))
        pos += utf_len
    return b"".join(chunks)


class _Cursor:
    def __init__(self, data: bytes, offset: int = 0, strings: Optional[list[str]] = None) -> None:
        self.data = data
        self.pos = offset
        self.end = len(data)
        self.strings: list[str] = strings if strings is not None else []

    def _take(self, n: int) -> bytes:
        if self.pos + n > self.end:
            raise ValueError("unexpected EOF in PZS1 shard")
        chunk = self.data[self.pos : self.pos + n]
        self.pos += n
        return chunk

    def read_u8(self) -> int:
        return self._take(1)[0]

    def read_u16(self) -> int:
        return struct.unpack(">H", self._take(2))[0]

    def read_i32(self) -> int:
        return struct.unpack(">i", self._take(4))[0]

    def read_u32(self) -> int:
        return struct.unpack(">I", self._take(4))[0]

    def read_i64(self) -> int:
        return struct.unpack(">q", self._take(8))[0]

    def read_f64(self) -> float:
        return struct.unpack(">d", self._take(8))[0]

    def read_string(self) -> Optional[str]:
        tag = self.read_u8()
        if tag == 0:
            return None
        if tag == 1:
            return ""
        if tag <= 253:
            length = tag - 1
        elif tag == 254:
            length = self.read_u16()
        else:
            length = self.read_u32()
        return self._take(length).decode("utf-8", errors="replace")

    def read_interned(self) -> Optional[str]:
        idx = self.read_u16()
        if idx == 0:
            return None
        if 1 <= idx <= len(self.strings):
            return self.strings[idx - 1]
        raise ValueError(f"invalid interned string index: {idx}")

    def read_value(self, depth: int = 0, *, max_items: int = 64, max_string: int = 160) -> Any:
        if depth > 16:
            raise ValueError("value depth exceeded")
        tag = self.read_u8()
        if tag == VAL_NIL:
            return None
        if tag == VAL_FALSE:
            return False
        if tag == VAL_TRUE:
            return True
        if tag == VAL_INT:
            return self.read_i32()
        if tag == VAL_DOUBLE:
            return self.read_f64()
        if tag == VAL_STR:
            text = self.read_string() or ""
            return text if len(text) <= max_string else text[:max_string] + "..."
        if tag == VAL_INTERNED_STR:
            text = self.read_interned() or ""
            return text if len(text) <= max_string else text[:max_string] + "..."
        if tag == VAL_ARRAY:
            count = self.read_u16()
            items = [self.read_value(depth + 1, max_items=max_items, max_string=max_string)
                     for _ in range(count)]
            if len(items) > max_items:
                return items[:max_items] + [f"... ({len(items) - max_items} omitted)"]
            return items
        if tag == VAL_MAP:
            count = self.read_u16()
            out: dict[str, Any] = {}
            omitted = 0
            for idx in range(count):
                k = self.read_value(depth + 1, max_items=max_items, max_string=max_string)
                v = self.read_value(depth + 1, max_items=max_items, max_string=max_string)
                if idx < max_items:
                    out[str(k)] = v
                else:
                    omitted += 1
            if omitted:
                out["_omittedEntries"] = omitted
            return out
        raise ValueError(f"unknown PZS1 value tag: {tag}")


def inspect_shard_file(path: Path, *, decode_values: bool = False,
                       max_items: int = 32, max_string: int = 160) -> dict[str, Any]:
    raw = Path(path).read_bytes()
    if len(raw) < HEADER_SIZE:
        raise ValueError(f"truncated PZS1 header ({len(raw)} bytes)")
    magic, fmt, schema_ver, flags, sec_count, gen, payload_bytes, expected_crc = struct.unpack(
        HEADER_FMT, raw[:HEADER_SIZE]
    )
    if magic != PZS1_MAGIC:
        raise ValueError(f"bad PZS1 magic: 0x{magic:08x}")
    if fmt != PZS1_FORMAT_VERSION:
        raise ValueError(f"format_version_mismatch:{fmt}")
    payload = _decode_bulk_payload(raw, HEADER_SIZE)
    actual_crc = zlib.crc32(payload) & 0xFFFFFFFF
    length_ok = len(payload) == payload_bytes
    crc_ok = length_ok and (actual_crc == expected_crc)

    cur = _Cursor(payload, 0)
    sections = []
    for _ in range(sec_count):
        sid, sflags, soff, slen = struct.unpack(SECTION_FMT, cur._take(SECTION_SIZE))
        sections.append({"id": sid, "flags": sflags, "offset": soff, "length": slen})

    result: dict[str, Any] = {
        "file": str(path),
        "bytes": len(raw),
        "formatVersion": fmt,
        "schemaVersion": schema_ver,
        "flags": flags,
        "generation": gen,
        "payloadBytes": payload_bytes,
        "crcOk": crc_ok,
        "lengthOk": length_ok,
        "sections": sections,
    }
    if decode_values and crc_ok:
        strings: list[str] = []
        for sec in sections:
            if sec["id"] == 0:
                scur = _Cursor(payload, sec["offset"])
                scur.end = min(len(payload), sec["offset"] + sec["length"])
                count = scur.read_u16()
                strings = [scur.read_string() or "" for _ in range(count)]
                break

        decoded_sections = []
        for sec in sections:
            if sec["id"] == 0:
                decoded_sections.append({
                    "id": 0, "kind": "string_table",
                    "count": len(strings), "sample": strings[:16],
                })
            else:
                scur = _Cursor(payload, sec["offset"], strings=strings)
                scur.end = min(len(payload), sec["offset"] + sec["length"])
                try:
                    val = scur.read_value(0, max_items=max_items, max_string=max_string)
                    decoded_sections.append({"id": sec["id"], "value": val})
                except ValueError:
                    decoded_sections.append({"id": sec["id"], "rawBytes": sec["length"]})
        result["decodedSections"] = decoded_sections
    return result


def list_worlds(root: Optional[Path] = None) -> dict[str, Any]:
    storage_root = Path(root) if root else default_modstorage_root()
    index_path = storage_root / "worlds" / "index.json"
    if not index_path.is_file():
        return {"root": str(storage_root), "indexExists": False, "worlds": []}
    data = json.loads(index_path.read_text(encoding="utf-8"))
    rows = []
    for uuid, entry in sorted((data.get("worlds") or {}).items()):
        rows.append({
            "worldUuid": uuid,
            "saveName": entry.get("saveName"),
            "lastSavedMs": entry.get("lastSavedMs"),
            "shardCount": entry.get("shardCount"),
        })
    return {"root": str(storage_root), "indexExists": True, "worlds": rows}


def list_world_shards(world_uuid: str, root: Optional[Path] = None, *, limit: int = 64) -> dict[str, Any]:
    storage_root = Path(root) if root else default_modstorage_root()
    world_dir = storage_root / "worlds" / world_uuid
    if not world_dir.is_dir():
        raise ValueError(f"world directory not found: {world_dir}")
    grouped: dict[str, dict[str, Any]] = {}
    for path in sorted(world_dir.rglob("*.bin")):
        rel = str(path.relative_to(world_dir)).replace("\\", "/")
        if rel.endswith(".a.bin"):
            base, slot = rel[:-6], "a"
        elif rel.endswith(".b.bin"):
            base, slot = rel[:-6], "b"
        else:
            continue
        entry = grouped.setdefault(base, {"shard": base, "slots": {}})
        try:
            info = inspect_shard_file(path, decode_values=False)
            entry["slots"][slot] = {
                "generation": info["generation"],
                "schemaVersion": info["schemaVersion"],
                "bytes": info["bytes"],
                "crcOk": info["crcOk"],
            }
        except ValueError as err:
            entry["slots"][slot] = {"error": str(err), "bytes": path.stat().st_size, "crcOk": False}
    rows = list(grouped.values())[:limit]
    return {
        "worldUuid": world_uuid,
        "worldDir": str(world_dir),
        "totalShards": len(grouped),
        "shards": rows,
    }


def inspect_world_shard(world_uuid: str, shard: str, root: Optional[Path] = None,
                        *, max_items: int = 32, max_string: int = 160) -> dict[str, Any]:
    storage_root = Path(root) if root else default_modstorage_root()
    base = storage_root / "worlds" / world_uuid / shard
    candidates = []
    for suffix in (".a.bin", ".b.bin"):
        candidate = base.with_name(base.name + suffix)
        if candidate.is_file():
            try:
                info = inspect_shard_file(candidate, decode_values=True,
                                          max_items=max_items, max_string=max_string)
                candidates.append((1 if info["crcOk"] else 0, info["generation"], info))
            except ValueError as err:
                candidates.append((0, -1, {"file": str(candidate), "crcOk": False, "error": str(err)}))
    if not candidates:
        raise ValueError(f"no A/B shard files found for {base}")
    candidates.sort(key=lambda item: (item[0], item[1]), reverse=True)
    return {
        "worldUuid": world_uuid,
        "shard": shard,
        "activeSlot": candidates[0][2],
        "slotCount": len(candidates),
    }
