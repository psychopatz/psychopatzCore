#!/usr/bin/env python3
"""Slice the approved PZ-style Base.WalkieTalkie5 Pristine & Worn masters into modular runtime layers."""

from __future__ import annotations

from collections import deque
import json
from pathlib import Path
import sys
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
from hardware_kit import defringe_rgba, erase_knob_from_chassis, make_recessed_button_state, render_rotary_knob

REPO = Path("/home/psychopatz/Zomboid/Workshop/psychopatzCore")
PRISTINE_SRC = Path("/home/psychopatz/.gemini/antigravity/brain/3911ecec-af31-45bd-b77b-73f7aef8f976/pz_usarmy_walkietalkie_biglcd_v3_1797101734428.jpg")
WORN_SRC = Path("/home/psychopatz/.gemini/antigravity/brain/3911ecec-af31-45bd-b77b-73f7aef8f976/pz_usarmy_walkietalkie_biglcd_worn_v2_1797101835902.jpg")
DEV_ROOT = REPO / "Contents/mods/PsychopatzCore/common/media/ui/Radio/WalkieTalkie/Base.WalkieTalkie5"
PILOT_PATH = REPO / "tools/asset_harness/projects/radio/walkie_5_pilot.json"

W, H = 1024, 1535


def remove_white_bg(im: Image.Image, threshold: int = 242) -> Image.Image:
    """Flood-fill exterior white pixels to alpha=0 with clean anti-aliased edge."""
    rgba = im.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    visited = bytearray(w * h)
    q: deque[tuple[int, int]] = deque()

    def is_bg(r: int, g: int, b: int) -> bool:
        return r >= threshold and g >= threshold and b >= threshold and max(r, g, b) - min(r, g, b) <= 14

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

    # Also flood-fill enclosed top-left lanyard D-ring white pocket
    iq: deque[tuple[int, int]] = deque()
    for sx, sy in ((377, 655), (365, 650)):
        idx = sy * w + sx
        r, g, b, a = px[sx, sy]
        if a > 0 and not visited[idx] and r >= 205 and g >= 205 and b >= 205 and max(r, g, b) - min(r, g, b) <= 22:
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
                    if a > 0 and r >= 205 and g >= 205 and b >= 205 and max(r, g, b) - min(r, g, b) <= 22:
                        visited[idx] = 1
                        iq.append((nx, ny))

    return defringe_rgba(rgba)


def save_canvas(im: Image.Image, rel_path: str) -> str:
    target = DEV_ROOT / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    im.save(target, format="PNG")
    return f"Contents/mods/PsychopatzCore/common/media/ui/Radio/WalkieTalkie/Base.WalkieTalkie5/{rel_path}"


def make_knob_state(_src: Image.Image, cx: int, cy: int, radius: int, angle_deg: float, *, worn: bool = False, style: str = "knurled", seed: int = 500) -> Image.Image:
    """Render a lighting-locked PZ rotary knob around (cx, cy) onto a full-canvas transparent layer."""
    return render_rotary_knob(W, H, cx, cy, radius, angle_deg, style=style, worn=worn, seed=seed)


def make_button_state(src: Image.Image, rect: tuple[int, int, int, int], *, pressed: bool = False, worn: bool = False) -> Image.Image:
    return make_recessed_button_state(src, rect, pressed=pressed, worn=worn)


def make_ptt_state(src: Image.Image, rect: tuple[int, int, int, int], *, held: bool = False) -> Image.Image:
    x, y, bw, bh = rect
    crop = src.crop((x, y, x + bw, y + bh)).convert("RGBA")
    if held:
        crop = ImageEnhance.Brightness(crop).enhance(0.80)
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    layer.alpha_composite(crop, (x + (4 if held else 0), y))
    return layer


def make_led_state(src: Image.Image, cx: int, cy: int, color: tuple[int, int, int], *, lit: bool) -> Image.Image:
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    if not lit:
        return layer
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(glow)
    r, g, b = color
    gdraw.ellipse((cx - 15, cy - 15, cx + 15, cy + 15), fill=(r, g, b, 110))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=5.0))
    layer.alpha_composite(glow)
    ldraw = ImageDraw.Draw(layer)
    ldraw.ellipse((cx - 8, cy - 8, cx + 8, cy + 8), fill=(r, g, b, 245))
    ldraw.ellipse((cx - 4, cy - 5, cx + 2, cy + 1), fill=(255, 255, 240, 215))
    return layer


def make_crack_overlay(content: tuple[int, int, int, int], variant: str) -> Image.Image:
    x, y, cw, ch = content
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    if variant == "A":
        # Corner spiderweb impact crack (upper-right)
        ox, oy = x + int(cw * 0.78), y + int(ch * 0.22)
        branches = [
            [(ox, oy), (ox - 34, oy + 22), (ox - 78, oy + 64), (ox - 110, oy + 112)],
            [(ox, oy), (ox + 26, oy - 18), (ox + 52, oy - 26)],
            [(ox, oy), (ox + 28, oy + 26), (ox + 54, oy + 58)],
            [(ox - 34, oy + 22), (ox - 58, oy + 14), (ox - 92, oy + 20)],
            [(ox - 78, oy + 64), (ox - 62, oy + 96)],
        ]
    else:
        # Diagonal stress fracture across lower-left glass
        ox, oy = x + int(cw * 0.16), y + int(ch * 0.82)
        branches = [
            [(ox, oy), (ox + 42, oy - 36), (ox + 95, oy - 62), (ox + 148, oy - 104)],
            [(ox + 42, oy - 36), (ox + 64, oy - 12), (ox + 92, oy + 12)],
            [(ox + 95, oy - 62), (ox + 88, oy - 98)],
        ]
    for pts in branches:
        draw.line([(px + 1, py + 1) for px, py in pts], fill=(12, 16, 10, 145), width=2)
        draw.line(pts, fill=(225, 232, 200, 155), width=1)
    return layer


def main() -> None:
    pristine = remove_white_bg(Image.open(PRISTINE_SRC).resize((W, H), Image.Resampling.LANCZOS))
    worn = remove_white_bg(Image.open(WORN_SRC).resize((W, H), Image.Resampling.LANCZOS))

    p_chassis = save_canvas(pristine, "Chassis/Pristine.png")
    w_chassis = save_canvas(worn, "Chassis/Worn.png")

    aperture = (366, 954, 290, 178)
    content = (376, 964, 270, 158)

    # LCD layers
    ax, ay, aw, ah = aperture
    matte = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(matte).rectangle((ax, ay, ax + aw - 1, ay + ah - 1), fill=(48, 52, 32, 255))
    glass = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    glass.alpha_composite(pristine.crop((ax, ay, ax + aw, ay + ah)), (ax, ay))
    bezel = Image.new("RGBA", (W, H), (0, 0, 0, 0))

    p_matte = save_canvas(matte, "LCD/Matte.png")
    p_glass = save_canvas(glass, "LCD/Glass.png")
    p_bezel = save_canvas(bezel, "LCD/BezelOverlay.png")
    p_crack_a = save_canvas(make_crack_overlay(content, "A"), "LCD/Crack_A.png")
    p_crack_b = save_canvas(make_crack_overlay(content, "B"), "LCD/Crack_B.png")

    # 8-detent VOL & TUNE rotary knobs (Pristine + Worn)
    vol_states: dict[str, dict[str, object]] = {}
    tune_states: dict[str, dict[str, object]] = {}
    for idx in range(8):
        vol_angle = -135 + idx * (270 / 7.0)
        tune_angle = idx * 45.0
        vol_states[f"detent_{idx}"] = {"image": save_canvas(make_knob_state(pristine, 392, 1221, 36, vol_angle, worn=False, style="knurled", seed=501), f"Knobs/Volume/Detent_{idx}.png"), "x": 0, "y": 0}
        vol_states[f"worn_detent_{idx}"] = {"image": save_canvas(make_knob_state(worn, 392, 1221, 36, vol_angle, worn=True, style="knurled", seed=501), f"Knobs/Volume/Worn_Detent_{idx}.png"), "x": 0, "y": 0}
        tune_states[f"detent_{idx}"] = {"image": save_canvas(make_knob_state(pristine, 512, 1221, 36, tune_angle, worn=False, style="knurled", seed=502), f"Knobs/Tune/Detent_{idx}.png"), "x": 0, "y": 0}
        tune_states[f"worn_detent_{idx}"] = {"image": save_canvas(make_knob_state(worn, 512, 1221, 36, tune_angle, worn=True, style="knurled", seed=502), f"Knobs/Tune/Worn_Detent_{idx}.png"), "x": 0, "y": 0}
    vol_states["idle"] = dict(vol_states["detent_3"])
    tune_states["idle"] = dict(tune_states["detent_0"])

    # PWR rotary selector (OFF = -45 deg upper-left, MID = 0 deg, ON = +45 deg upper-right)
    pwr_states = {
        "off": {"image": save_canvas(make_knob_state(pristine, 631, 1221, 36, -45.0, worn=False, style="fluted", seed=503), "Switches/Power/Off.png"), "x": 0, "y": 0},
        "mid": {"image": save_canvas(make_knob_state(pristine, 631, 1221, 36, 0.0, worn=False, style="fluted", seed=503), "Switches/Power/Mid.png"), "x": 0, "y": 0},
        "on": {"image": save_canvas(make_knob_state(pristine, 631, 1221, 36, 45.0, worn=False, style="fluted", seed=503), "Switches/Power/On.png"), "x": 0, "y": 0},
        "worn_off": {"image": save_canvas(make_knob_state(worn, 631, 1221, 36, -45.0, worn=True, style="fluted", seed=503), "Switches/Power/Worn_Off.png"), "x": 0, "y": 0},
        "worn_mid": {"image": save_canvas(make_knob_state(worn, 631, 1221, 36, 0.0, worn=True, style="fluted", seed=503), "Switches/Power/Worn_Mid.png"), "x": 0, "y": 0},
        "worn_on": {"image": save_canvas(make_knob_state(worn, 631, 1221, 36, 45.0, worn=True, style="fluted", seed=503), "Switches/Power/Worn_On.png"), "x": 0, "y": 0},
    }
    pwr_states["idle"] = dict(pwr_states["off"])
    pwr_states["pressed"] = dict(pwr_states["on"])

    # Pushbuttons (CLR/back, left, ok, right)
    buttons_spec = {
        "back": ("Back", "back", (356, 1304, 72, 48)),
        "left": ("Left", "left", (436, 1304, 72, 48)),
        "ok": ("OK", "select", (516, 1304, 72, 48)),
        "right": ("Right", "right", (596, 1304, 72, 48)),
    }
    components: dict[str, dict[str, object]] = {
        "volume": {
            "kind": "rotary",
            "action": "volume",
            "hitbox": [351, 1180, 82, 82],
            "pivot": [392, 1221],
            "detents": 8,
            "states": vol_states,
        },
        "tune": {
            "kind": "rotary",
            "action": "tune",
            "hitbox": [471, 1180, 82, 82],
            "pivot": [512, 1221],
            "detents": 8,
            "states": tune_states,
        },
        "power": {
            "kind": "switch",
            "action": "power",
            "hitbox": [590, 1180, 82, 82],
            "pivot": [631, 1221],
            "detents": 2,
            "states": pwr_states,
        },
        "ptt": {
            "kind": "ptt",
            "action": "ptt",
            "hitbox": [264, 822, 42, 162],
            "states": {
                "idle": {"image": save_canvas(make_ptt_state(pristine, (264, 822, 42, 162), held=False), "PTT/Idle.png"), "x": 0, "y": 0},
                "held": {"image": save_canvas(make_ptt_state(pristine, (264, 822, 42, 162), held=True), "PTT/Held.png"), "x": 0, "y": 0},
                "worn_idle": {"image": save_canvas(make_ptt_state(worn, (264, 822, 42, 162), held=False), "PTT/Worn_Idle.png"), "x": 0, "y": 0},
                "worn_held": {"image": save_canvas(make_ptt_state(worn, (264, 822, 42, 162), held=True), "PTT/Worn_Held.png"), "x": 0, "y": 0},
            },
        },
        "pwr_led": {
            "kind": "led",
            "action": "pwr_led",
            "hitbox": [388, 882, 32, 32],
            "states": {
                "off": {"image": save_canvas(make_led_state(pristine, 404, 898, (70, 235, 95), lit=False), "LEDs/PWR/Off.png"), "x": 0, "y": 0},
                "on": {"image": save_canvas(make_led_state(pristine, 404, 898, (70, 235, 95), lit=True), "LEDs/PWR/On.png"), "x": 0, "y": 0},
            },
        },
        "rx_led": {
            "kind": "led",
            "action": "rx_led",
            "hitbox": [495, 882, 32, 32],
            "states": {
                "off": {"image": save_canvas(make_led_state(pristine, 511, 898, (245, 185, 45), lit=False), "LEDs/RX/Off.png"), "x": 0, "y": 0},
                "on": {"image": save_canvas(make_led_state(pristine, 511, 898, (245, 185, 45), lit=True), "LEDs/RX/On.png"), "x": 0, "y": 0},
            },
        },
        "tx_led": {
            "kind": "led",
            "action": "tx_led",
            "hitbox": [576, 882, 32, 32],
            "states": {
                "off": {"image": save_canvas(make_led_state(pristine, 592, 898, (245, 65, 55), lit=False), "LEDs/TX/Off.png"), "x": 0, "y": 0},
                "on": {"image": save_canvas(make_led_state(pristine, 592, 898, (245, 65, 55), lit=True), "LEDs/TX/On.png"), "x": 0, "y": 0},
            },
        },
    }

    for cid, (folder, action, rect) in buttons_spec.items():
        components[cid] = {
            "kind": "momentary",
            "action": action,
            "hitbox": list(rect),
            "states": {
                "idle": {"image": save_canvas(make_button_state(pristine, rect, pressed=False), f"Buttons/{folder}/Idle.png"), "x": 0, "y": 0},
                "pressed": {"image": save_canvas(make_button_state(pristine, rect, pressed=True), f"Buttons/{folder}/Pressed.png"), "x": 0, "y": 0},
                "worn_idle": {"image": save_canvas(make_button_state(worn, rect, pressed=False), f"Buttons/{folder}/Worn_Idle.png"), "x": 0, "y": 0},
                "worn_pressed": {"image": save_canvas(make_button_state(worn, rect, pressed=True), f"Buttons/{folder}/Worn_Pressed.png"), "x": 0, "y": 0},
            },
        }

    # Update walkie_5_pilot.json cleanly while preserving top-level metadata
    pilot = json.loads(PILOT_PATH.read_text(encoding="utf-8"))
    pilot["device"]["theme"] = "amber"
    pilot["lcd"] = {
        "aperture": list(aperture),
        "backing": list(content),
        "content": list(content),
    }
    pilot["interaction"] = {
        "hidden_components": [],
        "interactive_controls": ["back", "left", "ok", "power", "ptt", "right", "tune", "volume"],
    }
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
    PILOT_PATH.write_text(json.dumps(pilot, indent=2) + "\n", encoding="utf-8")
    print("Sliced all Base.WalkieTalkie5 v2 modular layers and updated walkie_5_pilot.json!")


if __name__ == "__main__":
    main()
