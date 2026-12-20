#!/usr/bin/env python3
"""Slice all 9 remaining PZ-style radio concepts into full modular animated runtime packs."""

from __future__ import annotations

from collections import deque
import json
import random
from pathlib import Path
import sys
from typing import Any
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
from hardware_kit import (
    defringe_rgba,
    draw_clean_ham_makeshift_cord,
    erase_knob_from_chassis,
    erase_toggle_lever_from_chassis,
    make_recessed_button_state,
    render_metal_toggle,
    render_rotary_knob,
)

REPO = Path("/home/psychopatz/Zomboid/Workshop/psychopatzCore")
BRAIN = Path("/home/psychopatz/.gemini/antigravity/brain/3911ecec-af31-45bd-b77b-73f7aef8f976")
RADIO_MEDIA = REPO / "Contents/mods/PsychopatzCore/common/media/ui/Radio"
PILOTS_DIR = REPO / "tools/asset_harness/projects/radio"


def remove_white_bg(
    im: Image.Image,
    threshold: int = 236,
    extra_seeds: list[tuple[int, int]] | None = None,
) -> Image.Image:
    rgba = im.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    visited = bytearray(w * h)
    q: deque[tuple[int, int]] = deque()

    def is_bg(r: int, g: int, b: int, thresh: int = threshold) -> bool:
        return r >= thresh and g >= thresh and b >= thresh and max(r, g, b) - min(r, g, b) <= 22

    for x in range(w):
        for y in (0, h - 1):
            r, g, b, _ = px[x, y]
            if is_bg(r, g, b):
                idx = y * w + x
                if not visited[idx]:
                    visited[idx] = 1
                    q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            r, g, b, _ = px[x, y]
            if is_bg(r, g, b):
                idx = y * w + x
                if not visited[idx]:
                    visited[idx] = 1
                    q.append((x, y))

    while q:
        x, y = q.popleft()
        px[x, y] = (0, 0, 0, 0)
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h:
                idx = ny * w + nx
                if not visited[idx]:
                    r, g, b, _ = px[nx, ny]
                    if is_bg(r, g, b):
                        visited[idx] = 1
                        q.append((nx, ny))

    # Flood-fill enclosed interior background pockets (D-rings, handles, wrist straps) with slightly wider threshold
    iq: deque[tuple[int, int]] = deque()
    for sx, sy in (extra_seeds or []):
        if 0 <= sx < w and 0 <= sy < h:
            idx = sy * w + sx
            r, g, b, a = px[sx, sy]
            if a > 0 and not visited[idx] and is_bg(r, g, b, thresh=206):
                visited[idx] = 1
                iq.append((sx, sy))
    while iq:
        x, y = iq.popleft()
        px[x, y] = (0, 0, 0, 0)
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h:
                idx = ny * w + nx
                if not visited[idx]:
                    r, g, b, a = px[nx, ny]
                    if a > 0 and is_bg(r, g, b, thresh=206):
                        visited[idx] = 1
                        iq.append((nx, ny))

    return defringe_rgba(rgba)


def fix_ham_makeshift_cord(im: Image.Image) -> Image.Image:
    """Cleanly remove the coiled under-chassis cord + white pocket and draw a clean PZ rubber cable."""
    return draw_clean_ham_makeshift_cord(im)


def synthesize_worn_chassis(pristine: Image.Image, aperture: tuple[int, int, int, int], seed: int) -> Image.Image:
    """Create a gritty field-weathered worn chassis preserving exact silhouette and clean LCD."""
    w, h = pristine.size
    rng = random.Random(seed)
    worn = ImageEnhance.Color(pristine).enhance(0.78)
    worn = ImageEnhance.Brightness(worn).enhance(0.92)
    worn = ImageEnhance.Contrast(worn).enhance(1.10)

    # Layer subtle mud/grime mottling + bare-metal edge scuffs & scratches
    grime = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(grime)
    bbox = pristine.getchannel("A").getbbox() or (0, 0, w, h)
    bx0, by0, bx1, by1 = bbox
    ax, ay, aw, ah = aperture

    def in_lcd(x: int, y: int) -> bool:
        return ax <= x <= ax + aw and ay <= y <= ay + ah

    # Grime patches
    for _ in range(95):
        cx = rng.randint(bx0, bx1)
        cy = rng.randint(by0, by1)
        if in_lcd(cx, cy):
            continue
        rx = rng.randint(14, 55)
        ry = rng.randint(10, 42)
        gdraw.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=(58, 44, 28, rng.randint(18, 44)))
    grime = grime.filter(ImageFilter.GaussianBlur(radius=10))

    # Scratches & chipped metal flecks
    scratches = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(scratches)
    for _ in range(65):
        x0 = rng.randint(bx0 + 10, bx1 - 10)
        y0 = rng.randint(by0 + 10, by1 - 10)
        if in_lcd(x0, y0):
            continue
        dx = rng.randint(-42, 42)
        dy = rng.randint(-28, 28)
        sdraw.line((x0 + 1, y0 + 1, x0 + dx + 1, y0 + dy + 1), fill=(18, 16, 14, 115), width=2)
        sdraw.line((x0, y0, x0 + dx, y0 + dy), fill=(165, 168, 160, rng.randint(75, 135)), width=1)
    for _ in range(45):
        x0 = rng.randint(bx0 + 6, bx1 - 6)
        y0 = rng.randint(by0 + 6, by1 - 6)
        if in_lcd(x0, y0):
            continue
        r = rng.randint(2, 6)
        sdraw.ellipse((x0 - r, y0 - r, x0 + r, y0 + r), fill=(135, 138, 132, rng.randint(65, 120)))

    # Mask grime & scratches strictly to chassis alpha and outside LCD inner glass
    alpha = pristine.getchannel("A")
    mask = alpha.copy()
    ImageDraw.Draw(mask).rectangle((ax + 6, ay + 6, ax + aw - 6, ay + ah - 6), fill=0)
    grime.putalpha(ImageChops.multiply(grime.getchannel("A"), mask))
    scratches.putalpha(ImageChops.multiply(scratches.getchannel("A"), mask))

    worn.alpha_composite(grime)
    worn.alpha_composite(scratches)
    # Keep exact pristine silhouette alpha
    worn.putalpha(alpha)
    return worn


def make_knob_state(
    _src: Image.Image,
    W: int,
    H: int,
    cx: int,
    cy: int,
    radius: int,
    angle_deg: float,
    *,
    worn: bool = False,
    style: str = "knurled",
    seed: int = 1,
) -> Image.Image:
    return render_rotary_knob(W, H, cx, cy, radius, angle_deg, style=style, worn=worn, seed=seed)


def make_toggle_state(
    _src: Image.Image,
    W: int,
    H: int,
    rect: tuple[int, int, int, int],
    *,
    on: bool = False,
    mid: bool = False,
    worn: bool = False,
) -> Image.Image:
    return render_metal_toggle(W, H, rect, on=on, mid=mid, worn=worn)


def make_button_state(
    src: Image.Image,
    W: int,
    H: int,
    rect: tuple[int, int, int, int],
    *,
    pressed: bool = False,
    worn: bool = False,
) -> Image.Image:
    return make_recessed_button_state(src, rect, pressed=pressed, worn=worn)


def make_ptt_state(src: Image.Image, W: int, H: int, rect: tuple[int, int, int, int], *, held: bool = False) -> Image.Image:
    x, y, bw, bh = rect
    crop = src.crop((x, y, x + bw, y + bh)).convert("RGBA")
    if held:
        crop = ImageEnhance.Brightness(crop).enhance(0.80)
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    layer.alpha_composite(crop, (x + (4 if held else 0), y))
    return layer


def make_led_state(src: Image.Image, W: int, H: int, cx: int, cy: int, color: tuple[int, int, int], *, lit: bool) -> Image.Image:
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    if not lit:
        # Transparent when unlit so the original recessed socket on the chassis shows cleanly with zero seam
        return layer
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    r, g, b = color
    ImageDraw.Draw(glow).ellipse((cx - 15, cy - 15, cx + 15, cy + 15), fill=(r, g, b, 110))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=5.0))
    layer.alpha_composite(glow)
    ldraw = ImageDraw.Draw(layer)
    ldraw.ellipse((cx - 8, cy - 8, cx + 8, cy + 8), fill=(r, g, b, 245))
    ldraw.ellipse((cx - 4, cy - 5, cx + 2, cy + 1), fill=(255, 255, 240, 215))
    return layer


def make_crack_overlay(W: int, H: int, content: tuple[int, int, int, int], variant: str) -> Image.Image:
    x, y, cw, ch = content
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    if variant == "A":
        ox, oy = x + int(cw * 0.78), y + int(ch * 0.22)
        branches = [
            [(ox, oy), (ox - int(cw * 0.14), oy + int(ch * 0.16)), (ox - int(cw * 0.30), oy + int(ch * 0.42)), (ox - int(cw * 0.42), oy + int(ch * 0.70))],
            [(ox, oy), (ox + int(cw * 0.10), oy - int(ch * 0.12)), (ox + int(cw * 0.18), oy - int(ch * 0.18))],
            [(ox, oy), (ox + int(cw * 0.11), oy + int(ch * 0.18)), (ox + int(cw * 0.20), oy + int(ch * 0.38))],
            [(ox - int(cw * 0.14), oy + int(ch * 0.16)), (ox - int(cw * 0.35), oy + int(ch * 0.12))],
        ]
    else:
        ox, oy = x + int(cw * 0.16), y + int(ch * 0.80)
        branches = [
            [(ox, oy), (ox + int(cw * 0.16), oy - int(ch * 0.22)), (ox + int(cw * 0.36), oy - int(ch * 0.40)), (ox + int(cw * 0.56), oy - int(ch * 0.66))],
            [(ox + int(cw * 0.16), oy - int(ch * 0.22)), (ox + int(cw * 0.32), oy + int(ch * 0.08))],
            [(ox + int(cw * 0.36), oy - int(ch * 0.40)), (ox + int(cw * 0.34), oy - int(ch * 0.65))],
        ]
    for pts in branches:
        draw.line([(px + 1, py + 1) for px, py in pts], fill=(12, 16, 10, 145), width=2)
        draw.line(pts, fill=(225, 232, 200, 155), width=1)
    return layer


SPECS: dict[str, dict[str, Any]] = {
    "walkie_1": {
        "src": BRAIN / "walkie_talkie_budget_b42_1797102302992.jpg",
        "dir": "WalkieTalkie/Base.WalkieTalkie1",
        "size": (1024, 1535),
        "theme": "green",
        "aperture": (339, 582, 349, 160),
        "content": (351, 592, 325, 140),
        "leds": {"pwr_led": (422, 432), "rx_led": (510, 432), "tx_led": (598, 433)},
        "vol": (360, 924, 46),
        "tune": (515, 922, 46),
        "pwr": ("rotary", (669, 920, 46), (-45.0, -135.0)),
        "buttons": {"back": (294, 1002, 92, 54), "left": (404, 1002, 92, 54), "ok": (514, 1002, 92, 54), "right": (624, 1002, 92, 54)},
        "ptt": (184, 520, 48, 224),
    },
    "walkie_2": {
        "src": BRAIN / "valutech_walkietalkie2_1797102304399.jpg",
        "dir": "WalkieTalkie/Base.WalkieTalkie2",
        "size": (1024, 1535),
        "theme": "green",
        "aperture": (385, 781, 258, 119),
        "content": (395, 791, 238, 99),
        "leds": {"pwr_led": (390, 694), "rx_led": (506, 694), "tx_led": (592, 693)},
        "vol": (399, 1028, 39),
        "tune": (513, 1028, 39),
        "pwr": ("rotary", (628, 1028, 39), (-135.0, 135.0)),
        "buttons": {"back": (352, 1094, 72, 46), "left": (434, 1094, 72, 46), "ok": (515, 1094, 72, 46), "right": (596, 1094, 72, 46)},
        "ptt": (256, 678, 34, 184),
    },
    "walkie_3": {
        "src": BRAIN / "walkietalkie3_premiumtech_1797102300189.jpg",
        "dir": "WalkieTalkie/Base.WalkieTalkie3",
        "size": (1024, 1535),
        "theme": "green",
        "aperture": (378, 760, 269, 127),
        "content": (388, 770, 249, 107),
        "leds": {"pwr_led": (448, 665), "rx_led": (512, 665), "tx_led": (576, 665)},
        "vol": (396, 1036, 40),
        "tune": (514, 1036, 40),
        "pwr": ("rotary", (634, 1036, 40), (-135.0, 135.0)),
        "buttons": {"back": (355, 1108, 72, 46), "left": (436, 1108, 72, 46), "ok": (516, 1108, 72, 46), "right": (596, 1108, 72, 46)},
        "ptt": (244, 674, 38, 178),
    },
    "walkie_4": {
        "src": BRAIN / "tactical_walkie_talkie_b42_v2_1797102320209.jpg",
        "dir": "WalkieTalkie/Base.WalkieTalkie4",
        "size": (1024, 1535),
        "theme": "amber",
        "aperture": (377, 919, 270, 108),
        "content": (387, 927, 250, 92),
        "leds": {"pwr_led": (420, 807), "rx_led": (510, 808), "tx_led": (599, 809)},
        "vol": (394, 1158, 39),
        "tune": (513, 1158, 39),
        "pwr": ("rotary", (633, 1158, 39), (-135.0, 135.0)),
        "buttons": {"back": (355, 1234, 72, 46), "left": (436, 1234, 72, 46), "ok": (516, 1234, 72, 46), "right": (596, 1234, 72, 46)},
        "ptt": (256, 706, 34, 150),
        "extra_bg_seeds": [(364, 552)],
    },
    "walkie_makeshift": {
        "src": BRAIN / "makeshift_walkie_talkie_b42_1797102368082.jpg",
        "dir": "WalkieTalkie/Base.WalkieTalkieMakeShift",
        "size": (1024, 1535),
        "theme": "green",
        "aperture": (352, 654, 320, 161),
        "content": (362, 664, 300, 141),
        "leds": {"pwr_led": (585, 545), "rx_led": (634, 545), "tx_led": (682, 545)},
        "vol": (377, 964, 42),
        "tune": (513, 960, 42),
        "pwr": ("rotary", (653, 962, 42), (-135.0, 135.0)),
        "buttons": {"back": (336, 1056, 70, 46), "left": (427, 1056, 70, 46), "ok": (518, 1056, 70, 46), "right": (608, 1056, 70, 46)},
        "ptt": (205, 594, 34, 78),
        "donor_box": (440, 880, 480, 915),
        "extra_bg_seeds": [(650, 1431), (616, 1403), (261, 882), (756, 883), (272, 1124), (750, 1091), (768, 595)],
    },
    "manpack": {
        "src": BRAIN / "manpackradio_pz_ui_1797102368478.jpg",
        "dir": "ManPack/Base.ManPackRadio",
        "size": (1024, 1535),
        "theme": "green",
        "aperture": (307, 867, 412, 134),
        "content": (319, 877, 388, 114),
        "leds": {"pwr_led": (436, 757), "rx_led": (510, 757), "tx_led": (586, 757)},
        "vol": (346, 1134, 42),
        "tune": (519, 1136, 43),
        "pwr": ("rotary", (674, 1140, 42), (-135.0, 135.0)),
        "buttons": {"back": (294, 1246, 84, 52), "left": (402, 1246, 84, 52), "ok": (510, 1246, 84, 52), "right": (618, 1246, 84, 52)},
        "ptt": (96, 860, 100, 114),
        "extra_bg_seeds": [(511, 449), (484, 416)],
    },
    "ham_1": {
        "src": BRAIN / "ham_radio_civilian_1993_v4_final_1797101135686.jpg",
        "dir": "Ham/Base.HamRadio1",
        "size": (1536, 1024),
        "theme": "green",
        "aperture": (599, 333, 579, 184),
        "content": (613, 345, 551, 160),
        "leds": {"pwr_led": (1088, 703), "rx_led": (1143, 702), "tx_led": (1198, 703)},
        "vol": (846, 702, 42),
        "tune": (652, 682, 82),
        "pwr": ("toggle", (944, 650, 74, 104), 0.0),
        "pwr_clamps": (652, 764),
        "donor_box": (756, 660, 792, 720),
        "buttons": {"back": (802, 556, 82, 42), "left": (909, 556, 79, 42), "ok": (1017, 556, 79, 42), "right": (1124, 556, 81, 42)},
        "ptt": None,
    },
    "ham_2": {
        "src": BRAIN / "ham_radio_military_base_hamradio2_v2_1797102393893.jpg",
        "dir": "Ham/Base.HamRadio2",
        "size": (1536, 1024),
        "theme": "amber",
        "aperture": (706, 329, 475, 142),
        "content": (718, 341, 451, 118),
        "leds": {"pwr_led": (1103, 625), "rx_led": (1152, 625), "tx_led": (1198, 625)},
        "vol": (1015, 719, 48),
        "tune": (764, 710, 90),
        "pwr": ("toggle", (1146, 666, 76, 94), 0.0),
        "pwr_clamps": (658, 774),
        "donor_box": (895, 650, 945, 720),
        "buttons": {"back": (720, 502, 88, 48), "left": (838, 502, 88, 48), "ok": (956, 502, 88, 48), "right": (1074, 502, 88, 48)},
        "ptt": None,
    },
    "ham_makeshift": {
        "src": BRAIN / "ham_radio_makeshift_1797102370281.jpg",
        "dir": "Ham/Base.HamRadioMakeShift",
        "size": (1536, 1024),
        "theme": "green",
        "aperture": (713, 378, 409, 128),
        "content": (726, 388, 383, 108),
        "leds": {"pwr_led": (692, 731), "rx_led": (753, 730), "tx_led": (818, 729)},
        "vol": (942, 738, 43),
        "tune": (1106, 688, 72),
        "pwr": ("toggle", (556, 688, 76, 100), 0.0),
        "pwr_clamps": (676, 804),
        "donor_box": (476, 678, 520, 745),
        "buttons": {"back": (693, 582, 60, 42), "left": (774, 582, 60, 42), "ok": (855, 582, 60, 42), "right": (936, 582, 61, 42)},
        "ptt": None,
        "fix_cord": True,
        "extra_bg_seeds": [(465, 890), (402, 946)],
    },
}


def build_device(dev_id: str, spec: dict[str, Any], seed: int) -> None:
    W, H = spec["size"]
    dev_root = RADIO_MEDIA / spec["dir"]
    rel_prefix = f"Contents/mods/PsychopatzCore/common/media/ui/Radio/{spec['dir']}"

    def save_canvas(im: Image.Image, rel_path: str) -> str:
        target = dev_root / rel_path
        target.parent.mkdir(parents=True, exist_ok=True)
        im.save(target, format="PNG")
        return f"{rel_prefix}/{rel_path}"

    pristine = remove_white_bg(
        Image.open(spec["src"]).resize((W, H), Image.Resampling.LANCZOS),
        extra_seeds=spec.get("extra_bg_seeds"),
    )
    if spec.get("fix_cord"):
        pristine = fix_ham_makeshift_cord(pristine)
    pwr_kind, pwr_geom, pwr_rot = spec["pwr"]
    vx, vy, vr = spec["vol"]
    tx, ty, tr = spec["tune"]
    # Cleanly erase old baked knobs/toggle levers on the chassis so no double-rim peeks out
    dbox = spec.get("donor_box")
    pristine = erase_knob_from_chassis(pristine, vx, vy, vr, donor_box=dbox)
    pristine = erase_knob_from_chassis(pristine, tx, ty, tr, donor_box=dbox)
    if pwr_kind == "toggle":
        tc, bc = spec.get("pwr_clamps", (None, None))
        pristine = erase_toggle_lever_from_chassis(pristine, pwr_geom, donor_box=dbox, top_clamp=tc, bot_clamp=bc)
    else:
        pristine = erase_knob_from_chassis(pristine, pwr_geom[0], pwr_geom[1], pwr_geom[2], donor_box=dbox)
    worn = synthesize_worn_chassis(pristine, spec["aperture"], seed=seed)

    p_chassis = save_canvas(pristine, "Chassis/Pristine.png")
    w_chassis = save_canvas(worn, "Chassis/Worn.png")

    ax, ay, aw, ah = spec["aperture"]
    content = spec["content"]
    matte = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    matte_rgb = (48, 52, 32, 255) if spec["theme"] == "amber" else (34, 48, 36, 255)
    ImageDraw.Draw(matte).rectangle((ax, ay, ax + aw - 1, ay + ah - 1), fill=matte_rgb)
    glass = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    glass.alpha_composite(pristine.crop((ax, ay, ax + aw, ay + ah)), (ax, ay))
    bezel = Image.new("RGBA", (W, H), (0, 0, 0, 0))

    p_matte = save_canvas(matte, "LCD/Matte.png")
    p_glass = save_canvas(glass, "LCD/Glass.png")
    p_bezel = save_canvas(bezel, "LCD/BezelOverlay.png")
    p_crack_a = save_canvas(make_crack_overlay(W, H, content, "A"), "LCD/Crack_A.png")
    p_crack_b = save_canvas(make_crack_overlay(W, H, content, "B"), "LCD/Crack_B.png")

    vx, vy, vr = spec["vol"]
    tx, ty, tr = spec["tune"]
    tune_style = "large_dial" if tr >= 64 else "knurled"
    vol_states: dict[str, Any] = {}
    tune_states: dict[str, Any] = {}
    for idx in range(8):
        vol_angle = -135 + idx * (270 / 7.0)
        tune_angle = idx * 45.0
        vol_states[f"detent_{idx}"] = {"image": save_canvas(make_knob_state(pristine, W, H, vx, vy, vr, vol_angle, worn=False, style="knurled", seed=seed + 1), f"Knobs/Volume/Detent_{idx}.png"), "x": 0, "y": 0}
        vol_states[f"worn_detent_{idx}"] = {"image": save_canvas(make_knob_state(worn, W, H, vx, vy, vr, vol_angle, worn=True, style="knurled", seed=seed + 1), f"Knobs/Volume/Worn_Detent_{idx}.png"), "x": 0, "y": 0}
        tune_states[f"detent_{idx}"] = {"image": save_canvas(make_knob_state(pristine, W, H, tx, ty, tr, tune_angle, worn=False, style=tune_style, seed=seed + 2), f"Knobs/Tune/Detent_{idx}.png"), "x": 0, "y": 0}
        tune_states[f"worn_detent_{idx}"] = {"image": save_canvas(make_knob_state(worn, W, H, tx, ty, tr, tune_angle, worn=True, style=tune_style, seed=seed + 2), f"Knobs/Tune/Worn_Detent_{idx}.png"), "x": 0, "y": 0}
    vol_states["idle"] = dict(vol_states["detent_3"])
    tune_states["idle"] = dict(tune_states["detent_0"])

    if pwr_kind == "rotary":
        px, py, pr = pwr_geom
        pwr_off_deg, pwr_on_deg = pwr_rot if isinstance(pwr_rot, tuple) else (-45.0, 45.0)
        # Sweep smoothly across the midpoint between OFF and ON
        pwr_mid_deg = (pwr_off_deg + pwr_on_deg) / 2.0
        pwr_hb = [px - pr - 4, py - pr - 4, pr * 2 + 8, pr * 2 + 8]
        pwr_states = {
            "off": {"image": save_canvas(make_knob_state(pristine, W, H, px, py, pr, pwr_off_deg, worn=False, style="fluted", seed=seed + 3), "Switches/Power/Off.png"), "x": 0, "y": 0},
            "mid": {"image": save_canvas(make_knob_state(pristine, W, H, px, py, pr, pwr_mid_deg, worn=False, style="fluted", seed=seed + 3), "Switches/Power/Mid.png"), "x": 0, "y": 0},
            "on": {"image": save_canvas(make_knob_state(pristine, W, H, px, py, pr, pwr_on_deg, worn=False, style="fluted", seed=seed + 3), "Switches/Power/On.png"), "x": 0, "y": 0},
            "worn_off": {"image": save_canvas(make_knob_state(worn, W, H, px, py, pr, pwr_off_deg, worn=True, style="fluted", seed=seed + 3), "Switches/Power/Worn_Off.png"), "x": 0, "y": 0},
            "worn_mid": {"image": save_canvas(make_knob_state(worn, W, H, px, py, pr, pwr_mid_deg, worn=True, style="fluted", seed=seed + 3), "Switches/Power/Worn_Mid.png"), "x": 0, "y": 0},
            "worn_on": {"image": save_canvas(make_knob_state(worn, W, H, px, py, pr, pwr_on_deg, worn=True, style="fluted", seed=seed + 3), "Switches/Power/Worn_On.png"), "x": 0, "y": 0},
        }
        pwr_pivot = [px, py]
    else:
        pwr_hb = list(pwr_geom)
        pwr_states = {
            "off": {"image": save_canvas(make_toggle_state(pristine, W, H, pwr_geom, on=False, worn=False), "Switches/Power/Off.png"), "x": 0, "y": 0},
            "mid": {"image": save_canvas(make_toggle_state(pristine, W, H, pwr_geom, mid=True, worn=False), "Switches/Power/Mid.png"), "x": 0, "y": 0},
            "on": {"image": save_canvas(make_toggle_state(pristine, W, H, pwr_geom, on=True, worn=False), "Switches/Power/On.png"), "x": 0, "y": 0},
            "worn_off": {"image": save_canvas(make_toggle_state(worn, W, H, pwr_geom, on=False, worn=True), "Switches/Power/Worn_Off.png"), "x": 0, "y": 0},
            "worn_mid": {"image": save_canvas(make_toggle_state(worn, W, H, pwr_geom, mid=True, worn=True), "Switches/Power/Worn_Mid.png"), "x": 0, "y": 0},
            "worn_on": {"image": save_canvas(make_toggle_state(worn, W, H, pwr_geom, on=True, worn=True), "Switches/Power/Worn_On.png"), "x": 0, "y": 0},
        }
        pwr_pivot = [pwr_geom[0] + pwr_geom[2] // 2, pwr_geom[1] + pwr_geom[3] // 2]
    pwr_states["idle"] = dict(pwr_states["off"])
    pwr_states["pressed"] = dict(pwr_states["on"])

    components: dict[str, Any] = {
        "volume": {
            "kind": "rotary",
            "action": "volume",
            "hitbox": [vx - vr - 4, vy - vr - 4, vr * 2 + 8, vr * 2 + 8],
            "pivot": [vx, vy],
            "detents": 8,
            "states": vol_states,
        },
        "tune": {
            "kind": "rotary",
            "action": "tune",
            "hitbox": [tx - tr - 4, ty - tr - 4, tr * 2 + 8, tr * 2 + 8],
            "pivot": [tx, ty],
            "detents": 8,
            "states": tune_states,
        },
        "power": {
            "kind": "switch",
            "action": "power",
            "hitbox": pwr_hb,
            "pivot": pwr_pivot,
            "detents": 2,
            "states": pwr_states,
        },
    }

    interactive = ["back", "left", "ok", "power", "right", "tune", "volume"]
    if spec["ptt"] is not None:
        ptt_rect = spec["ptt"]
        components["ptt"] = {
            "kind": "ptt",
            "action": "ptt",
            "hitbox": list(ptt_rect),
            "states": {
                "idle": {"image": save_canvas(make_ptt_state(pristine, W, H, ptt_rect, held=False), "PTT/Idle.png"), "x": 0, "y": 0},
                "held": {"image": save_canvas(make_ptt_state(pristine, W, H, ptt_rect, held=True), "PTT/Held.png"), "x": 0, "y": 0},
                "worn_idle": {"image": save_canvas(make_ptt_state(worn, W, H, ptt_rect, held=False), "PTT/Worn_Idle.png"), "x": 0, "y": 0},
                "worn_held": {"image": save_canvas(make_ptt_state(worn, W, H, ptt_rect, held=True), "PTT/Worn_Held.png"), "x": 0, "y": 0},
            },
        }
        interactive.append("ptt")

    led_colors = {"pwr_led": ("PWR", (70, 235, 95)), "rx_led": ("RX", (245, 185, 45)), "tx_led": ("TX", (245, 65, 55))}
    for led_id, (lx, ly) in spec["leds"].items():
        folder, rgb = led_colors[led_id]
        components[led_id] = {
            "kind": "led",
            "action": led_id,
            "hitbox": [lx - 16, ly - 16, 32, 32],
            "states": {
                "off": {"image": save_canvas(make_led_state(pristine, W, H, lx, ly, rgb, lit=False), f"LEDs/{folder}/Off.png"), "x": 0, "y": 0},
                "on": {"image": save_canvas(make_led_state(pristine, W, H, lx, ly, rgb, lit=True), f"LEDs/{folder}/On.png"), "x": 0, "y": 0},
            },
        }

    btn_meta = {"back": ("Back", "back"), "left": ("Left", "left"), "ok": ("OK", "select"), "right": ("Right", "right")}
    for bid, rect in spec["buttons"].items():
        folder, action = btn_meta[bid]
        components[bid] = {
            "kind": "momentary",
            "action": action,
            "hitbox": list(rect),
            "states": {
                "idle": {"image": save_canvas(make_button_state(pristine, W, H, rect, pressed=False), f"Buttons/{folder}/Idle.png"), "x": 0, "y": 0},
                "pressed": {"image": save_canvas(make_button_state(pristine, W, H, rect, pressed=True), f"Buttons/{folder}/Pressed.png"), "x": 0, "y": 0},
                "worn_idle": {"image": save_canvas(make_button_state(worn, W, H, rect, pressed=False), f"Buttons/{folder}/Worn_Idle.png"), "x": 0, "y": 0},
                "worn_pressed": {"image": save_canvas(make_button_state(worn, W, H, rect, pressed=True), f"Buttons/{folder}/Worn_Pressed.png"), "x": 0, "y": 0},
            },
        }

    pilot_path = PILOTS_DIR / f"{dev_id}_pilot.json"
    pilot = json.loads(pilot_path.read_text(encoding="utf-8"))
    pilot["canvas"] = {"width": W, "height": H, "origin": "top_left"}
    pilot["device"]["theme"] = spec["theme"]
    pilot["lcd"] = {"aperture": list(spec["aperture"]), "backing": list(content), "content": list(content)}
    pilot["interaction"] = {"hidden_components": [], "interactive_controls": sorted(interactive)}
    pilot["simulator"] = dict(pilot["interaction"])
    pilot["modular"]["chassis"] = {
        "pristine": {"image": p_chassis, "x": 0, "y": 0},
        "worn": {"image": w_chassis, "x": 0, "y": 0},
    }
    pilot["modular"]["lcd_layers"] = {
        "matte": {"image": p_matte, "x": 0, "y": 0},
        "glass": {"image": p_glass, "x": 0, "y": 0},
        "bezel_overlay": {"image": p_bezel, "x": 0, "y": 0},
    }
    pilot["modular"]["condition_overlays"] = {
        "lcd_crack_a": {"image": p_crack_a, "x": 0, "y": 0, "layer": "lcd", "slot": "glass"},
        "lcd_crack_b": {"image": p_crack_b, "x": 0, "y": 0, "layer": "lcd", "slot": "glass"},
    }
    pilot["modular"]["components"] = components
    pilot_path.write_text(json.dumps(pilot, indent=2) + "\n", encoding="utf-8")
    print(f"Built {dev_id} ({W}x{H}, theme={spec['theme']})")


def main() -> None:
    for idx, (dev_id, spec) in enumerate(SPECS.items(), start=101):
        build_device(dev_id, spec, seed=idx * 7919)
    print("All 9 remaining devices built successfully!")


if __name__ == "__main__":
    main()
