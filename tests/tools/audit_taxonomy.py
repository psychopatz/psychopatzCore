#!/usr/bin/env python3
"""Offline Tiles2x.pack FULL taxonomy coverage auditor (282/282 families)."""
import os
import re
import struct
import subprocess
import tempfile
from collections import Counter
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PZ_PACK_DIR = Path(
    "/home/psychopatz/.steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid/media/texturepacks"
)


def read_str(f):
    n = struct.unpack("<i", f.read(4))[0]
    return f.read(n).decode("utf-8", "replace")


def scan_pack(pack_path):
    counts = Counter()
    fam_sample = {}
    low_edges = []
    padded_outliers = []
    with open(pack_path, "rb") as f:
        if f.read(4) != b"PZPK":
            raise RuntimeError(f"Unexpected header in {pack_path}")
        _, num_pages = struct.unpack("<ii", f.read(8))
        for _ in range(num_pages):
            read_str(f)
            num_entries, _ = struct.unpack("<ii", f.read(8))
            for _ in range(num_entries):
                nm = read_str(f)
                _x, _y, w, h, ox, oy, ow, oh = struct.unpack("<8i", f.read(32))
                m = re.match(r"^(.*?)_\d+$", nm)
                pref = m.group(1) if m else nm
                fam = re.sub(r"_\d+[a-z]?$", "", pref)
                counts[fam] += 1
                if fam not in fam_sample:
                    fam_sample[fam] = nm
                ln = nm.lower()
                if ln.startswith("fencing_") and oh > 0 and ((oy + h) / oh) < 0.72 and h >= 64:
                    low_edges.append((nm, w, h, oy, oh, round((oy + h) / oh, 3)))
                if ln.startswith("fencing_damaged_") and h >= 240:
                    padded_outliers.append((nm, w, h, oy, oh))
            png_len = struct.unpack("<i", f.read(4))[0]
            f.seek(png_len, 1)
    return counts, fam_sample, low_edges, padded_outliers


def check_catalog_coverage(fam_sample):
    lines = [
        'package.path = "Contents/mods/PsychopatzCore/common/media/lua/client/?.lua;" .. package.path',
        'local Catalog = require("PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Catalog")',
        'local tests = {',
    ]
    for fam, sample in sorted(fam_sample.items()):
        esc_s = sample.replace("\\", "\\\\").replace('"', '\\"')
        esc_f = fam.replace("\\", "\\\\").replace('"', '\\"')
        lines.append(f'  {{"{esc_f}","{esc_s}"}},')
    lines.append("}")
    lines.append("""
for i=1,#tests do
  local fam, sm = tests[i][1], tests[i][2]
  local tier = Catalog.Lookup(sm)
  print(fam .. "\\t" .. tostring(tier))
end
""")
    with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as tf:
        tf.write("\n".join(lines))
        tmp = tf.name
    try:
        res = subprocess.run(["lua5.1", tmp], cwd=str(REPO_ROOT), capture_output=True, text=True, check=True)
    finally:
        os.unlink(tmp)
    tier_counts = Counter()
    unmapped = []
    for row in res.stdout.strip().splitlines():
        fam, tier = row.split("\t", 1)
        if tier == "nil":
            unmapped.append(fam)
        else:
            bucket = tier.split(":", 1)[0]
            tier_counts[bucket] += 1
    return tier_counts, unmapped


def main():
    counts, fam_sample, low_edges, padded = scan_pack(PZ_PACK_DIR / "Tiles2x.pack")
    tier_counts, unmapped = check_catalog_coverage(fam_sample)
    total_fams = len(counts)
    print(f"Tiles2x.pack: {sum(counts.values())} sprites across {total_fams} families")
    for bucket, n in sorted(tier_counts.items()):
        print(f"  tier={bucket:10s}: {n:3d} families")
    print(f"Unmapped families: {len(unmapped)} / {total_fams}")
    for u in unmapped:
        print(f"  UNMAPPED: {u} ({counts[u]} sprites, ex={fam_sample[u]})")
    print(f"North/West-edge fences below bot/oh=0.72: {len(low_edges)}")
    print(f"Padded damaged-fence outliers (h>=240): {len(padded)}")
    if unmapped:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
