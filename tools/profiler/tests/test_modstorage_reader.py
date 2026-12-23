"""Tests for read-only PZS1 v2 ModStorage inspector (UTF-8, interning, multi-chunk, v1 rejection)."""

from __future__ import annotations

import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

from tools.profiler.modstorage_reader import HEADER_FMT, PZS1_MAGIC, inspect_shard_file

CORE_ROOT = Path(__file__).resolve().parents[3]


def _run_lua_shard_writer(body: str, out_path: Path) -> None:
    from tools.test_kernel.py.manifest_builder import discover_newest_runtime
    rt = discover_newest_runtime(CORE_ROOT)
    lua_rt = CORE_ROOT / f"Contents/mods/PsychopatzCore/{rt}/media/lua/shared/?.lua"
    lua_common = CORE_ROOT / "Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua"
    lua_script = f"""
package.path = "{lua_rt};{lua_common};" .. package.path
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local Mem = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
local BinaryCodec = require "PsychopatzCore/Storage/PsychopatzBinaryCodec"
local mem = Mem.new()
Backend.setOverride(mem)
{body}
local stream = Backend.openDataOutput("local/core/out.a.bin")
w:writeToStream(stream)
stream:close()
local f = assert(io.open("{out_path}", "wb"))
f:write(mem.files["local/core/out.a.bin"])
f:close()
"""
    proc = subprocess.run(["lua", "-e", lua_script], capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        raise AssertionError(f"lua failed:\n{proc.stderr}\n{proc.stdout}")


class ModStorageReaderTests(unittest.TestCase):
    def test_lua_written_v2_non_ascii_and_interned_keys_match_python(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_path = Path(tmp) / "utf8_parity.a.bin"
            _run_lua_shard_writer(
                """
w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 2 })
local sec = w:beginSection(1, 0)
sec:writeValue({
    name = "José — 中 — Kumusta",
    count = 7,
    entries = {
        { status = "ready", role = "farmer", note = "José — 中 — Kumusta" },
        { status = "ready", role = "doctor", note = "short_tag" },
    },
})
""",
                out_path,
            )
            info = inspect_shard_file(out_path, decode_values=True)
            self.assertEqual(info["formatVersion"], 2)
            self.assertTrue(info["lengthOk"], info)
            self.assertTrue(info["crcOk"], info)
            self.assertEqual(info["generation"], 2)
            by_id = {sec["id"]: sec for sec in info["decodedSections"]}
            self.assertIn(0, by_id, "auto-interned string table section emitted")
            self.assertGreaterEqual(by_id[0]["count"], 5)
            val = by_id[1]["value"]
            self.assertEqual(val["name"], "José — 中 — Kumusta")
            self.assertEqual(val["count"], 7)
            self.assertEqual(val["entries"][0]["status"], "ready")
            self.assertEqual(val["entries"][0]["note"], "José — 中 — Kumusta")
            self.assertEqual(val["entries"][1]["role"], "doctor")

    def test_lua_written_v2_multichunk_payload_over_48kb(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_path = Path(tmp) / "multichunk.a.bin"
            _run_lua_shard_writer(
                """
w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 3 })
local sec = w:beginSection(1, 0)
local big = string.rep("A\\0José—中\\255", 5000)
sec:writeValue({ label = "huge", blob = big, tail = 42 })
""",
                out_path,
            )
            info = inspect_shard_file(out_path, decode_values=True, max_string=100000)
            self.assertTrue(info["lengthOk"], info)
            self.assertTrue(info["crcOk"], info)
            self.assertGreater(info["payloadBytes"], 50000)
            by_id = {sec["id"]: sec for sec in info["decodedSections"]}
            self.assertEqual(by_id[1]["value"]["label"], "huge")
            self.assertEqual(by_id[1]["value"]["tail"], 42)
            self.assertTrue(by_id[1]["value"]["blob"].startswith("A\x00José—中"))

    def test_rejects_v1_shard_with_format_version_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            v1_path = Path(tmp) / "legacy_v1.a.bin"
            v1_header = struct.pack(HEADER_FMT, PZS1_MAGIC, 1, 1, 0, 0, 1, 0, 0)
            v1_path.write_bytes(v1_header)
            with self.assertRaises(ValueError) as ctx:
                inspect_shard_file(v1_path)
            self.assertIn("format_version_mismatch:1", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
