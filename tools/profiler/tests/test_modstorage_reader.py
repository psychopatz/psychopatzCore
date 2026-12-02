"""Tests for read-only PZS1 ModStorage inspector (including non-ASCII UTF-8 parity)."""

from __future__ import annotations

import subprocess
import tempfile
import unittest
from pathlib import Path

from tools.profiler.modstorage_reader import inspect_shard_file

CORE_ROOT = Path(__file__).resolve().parents[3]


class ModStorageReaderTests(unittest.TestCase):
    def test_lua_written_non_ascii_pzs1_shard_matches_python_crc_and_framing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_path = Path(tmp) / "utf8_parity.a.bin"
            lua_common = CORE_ROOT / "Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua"
            lua_script = f"""
package.path = "{lua_common};" .. package.path
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local Mem = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
local BinaryCodec = require "PsychopatzCore/Storage/PsychopatzBinaryCodec"
local mem = Mem.new()
Backend.setOverride(mem)
local w = BinaryCodec.newShardWriter({{ schemaVersion = 1, generation = 2 }})
local sec = w:beginSection(1, 0)
sec:writeValue({{ name = "José — 中 — Kumusta", count = 7 }})
local stream = Backend.openDataOutput("local/core/utf8_parity.a.bin")
w:writeToStream(stream)
stream:close()
local f = assert(io.open("{out_path}", "wb"))
f:write(mem.files["local/core/utf8_parity.a.bin"])
f:close()
"""
            proc = subprocess.run(["lua", "-e", lua_script], capture_output=True, text=True, check=False)
            self.assertEqual(proc.returncode, 0, msg=f"lua failed:\n{proc.stderr}\n{proc.stdout}")

            info = inspect_shard_file(out_path, decode_values=True)
            self.assertTrue(info["lengthOk"], info)
            self.assertTrue(info["crcOk"], info)
            self.assertEqual(info["generation"], 2)
            self.assertEqual(info["decodedSections"][0]["value"]["name"], "José — 中 — Kumusta")
            self.assertEqual(info["decodedSections"][0]["value"]["count"], 7)


if __name__ == "__main__":
    unittest.main()
