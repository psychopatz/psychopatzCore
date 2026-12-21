#!/usr/bin/env python3
"""Offline Tiles2x.pack taxonomy coverage & padded-sprite outlier auditor."""
import struct
from collections import Counter
from pathlib import Path

PZ_PACK_DIR = Path(
    "/home/psychopatz/.steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid/media/texturepacks"
)


def read_str(f):
    n = struct.unpack("<i", f.read(4))[0]
    return f.read(n).decode("utf-8", "replace")


def scan_pack(pack_path):
    counts = Counter()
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
                ln = nm.lower()
                pref = "_".join(ln.split("_")[:3])
                if ln.startswith(("fencing_", "fixtures_doors_fences", "fixtures_railings", "walls_decoration", "f_bushes_2", "vegetation_ornamental")):
                    counts[pref] += 1
                    bot_ratio = (oy + h) / oh if oh > 0 else 1.0
                    if ln.startswith("fencing_") and bot_ratio < 0.72 and h >= 64:
                        low_edges.append((nm, w, h, oy, oh, round(bot_ratio, 3)))
                    if ln.startswith("fencing_damaged_") and h >= 240:
                        padded_outliers.append((nm, w, h, oy, oh))
            png_len = struct.unpack("<i", f.read(4))[0]
            f.seek(png_len, 1)
    return counts, low_edges, padded_outliers


def main():
    counts, low_edges, padded = scan_pack(PZ_PACK_DIR / "Tiles2x.pack")
    print("Covered taxonomy sheets in Tiles2x.pack:")
    for k, v in sorted(counts.items()):
        print(f"  {k}: {v}")
    print(f"\nNorth/West-edge fences below bot/oh=0.72: {len(low_edges)}")
    for row in low_edges[:10]:
        print(" ", row)
    print(f"\nPadded damaged-fence outliers (h>=240): {len(padded)}")
    for row in padded[:10]:
        print(" ", row)


if __name__ == "__main__":
    main()
