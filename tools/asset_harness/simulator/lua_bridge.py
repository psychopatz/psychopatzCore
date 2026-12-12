"""Python client and Pillow draw-list replayer for the live Lua Radio OS bridge.

Instead of re-implementing Radio OS rendering and behavior in Python, this
module runs the ACTUAL PsychopatzCore Lua files (PsychopatzRadioOS*.lua +
DeviceManifest.json) inside a persistent lua5.1 worker and replays its exact
ISPanel draw calls (including animations, toasts, and stencil clipping) onto a
Pillow RGBA image.
"""

from __future__ import annotations

from functools import lru_cache
import json
from pathlib import Path
import shutil
import subprocess
from typing import Any, Mapping

from PIL import Image, ImageDraw, ImageFont


REPO_ROOT = Path(__file__).resolve().parents[3]
MOD_COMMON_ROOT = REPO_ROOT / "Contents" / "mods" / "PsychopatzCore" / "common"
BRIDGE_SCRIPT = Path(__file__).resolve().with_name("lua_runtime_bridge.lua")


def lua_executable() -> str | None:
    """Return the local Lua 5.1 interpreter path if installed."""

    return shutil.which("lua5.1") or shutil.which("lua")


@lru_cache(maxsize=64)
def _load_texture(rel_path: str) -> Image.Image | None:
    full = MOD_COMMON_ROOT / rel_path
    if not full.is_file():
        return None
    with Image.open(full) as opened:
        return opened.convert("RGBA")


@lru_cache(maxsize=128)
def _load_scaled_texture(rel_path: str, dw: int, dh: int) -> Image.Image | None:
    tex = _load_texture(rel_path)
    if tex is None:
        return None
    if tex.size == (dw, dh):
        return tex
    return tex.resize((dw, dh), Image.Resampling.BILINEAR)


@lru_cache(maxsize=128)
def _load_scaled_subtexture(rel_path: str, sx: int, sy: int, sw: int, sh: int, dw: int, dh: int) -> Image.Image | None:
    tex = _load_texture(rel_path)
    if tex is None:
        return None
    cropped = tex.crop((sx, sy, sx + sw, sy + sh))
    if cropped.size == (dw, dh):
        return cropped
    return cropped.resize((dw, dh), Image.Resampling.BILINEAR)


@lru_cache(maxsize=8)
def _font_for_name(name: str) -> ImageFont.ImageFont:
    sizes = {
        "Tiny": (11, False),
        "Small": (14, False),
        "Medium": (16, True),
        "Large": (20, True),
    }
    size, bold = sizes.get(str(name), (11, False))
    candidates = (
        ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
        if bold
        else ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf")
    )
    for candidate in candidates:
        path = Path(candidate)
        if path.is_file():
            return ImageFont.truetype(str(path), size=size)
    return ImageFont.load_default()


def _rgba(r: float, g: float, b: float, a: float) -> tuple[int, int, int, int]:
    return (
        max(0, min(255, int(round(float(r) * 255)))),
        max(0, min(255, int(round(float(g) * 255)))),
        max(0, min(255, int(round(float(b) * 255)))),
        max(0, min(255, int(round(float(a) * 255)))),
    )


def replay_draw_list(width: int, height: int, draws: list[Mapping[str, Any]]) -> Image.Image:
    """Replay recorded Lua ISPanel draw calls onto a Pillow RGBA canvas."""

    w = max(1, int(round(width)))
    h = max(1, int(round(height)))
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    stencil_stack: list[tuple[int, int, int, int, Image.Image]] = []

    def target_image() -> Image.Image:
        return stencil_stack[-1][4] if stencil_stack else canvas

    def target_offset() -> tuple[int, int]:
        if not stencil_stack:
            return 0, 0
        sx, sy, _, _, _ = stencil_stack[-1]
        return sx, sy

    for cmd in draws:
        op = cmd.get("op")
        if op == "stencil_push":
            sx = int(round(cmd.get("x", 0)))
            sy = int(round(cmd.get("y", 0)))
            sw = max(1, int(round(cmd.get("w", 1))))
            sh = max(1, int(round(cmd.get("h", 1))))
            stencil_stack.append((sx, sy, sw, sh, Image.new("RGBA", (sw, sh), (0, 0, 0, 0))))
            continue
        if op == "stencil_pop":
            if stencil_stack:
                sx, sy, _, _, layer = stencil_stack.pop()
                dest = target_image()
                ox, oy = target_offset()
                dest.alpha_composite(layer, (sx - ox, sy - oy))
            continue

        dest = target_image()
        ox, oy = target_offset()
        dx = int(round(cmd.get("x", 0))) - ox
        dy = int(round(cmd.get("y", 0))) - oy

        if op == "texture":
            dw = max(1, int(round(cmd.get("w", 1))))
            dh = max(1, int(round(cmd.get("h", 1))))
            resized = _load_scaled_texture(str(cmd.get("path", "")), dw, dh)
            if resized is None:
                continue
            alpha = float(cmd.get("a", 1.0))
            if alpha < 0.999:
                resized = resized.copy()
                resized.putalpha(resized.getchannel("A").point(lambda v: int(round(v * max(0.0, alpha)))))
            dest.alpha_composite(resized, (dx, dy))
        elif op == "subtexture":
            sx = int(round(cmd.get("sx", 0)))
            sy = int(round(cmd.get("sy", 0)))
            sw = max(1, int(round(cmd.get("sw", 1))))
            sh = max(1, int(round(cmd.get("sh", 1))))
            dw = max(1, int(round(cmd.get("w", sw))))
            dh = max(1, int(round(cmd.get("h", sh))))
            resized = _load_scaled_subtexture(str(cmd.get("path", "")), sx, sy, sw, sh, dw, dh)
            if resized is None:
                continue
            alpha = float(cmd.get("a", 1.0))
            if alpha < 0.999:
                resized = resized.copy()
                resized.putalpha(resized.getchannel("A").point(lambda v: int(round(v * max(0.0, alpha)))))
            dest.alpha_composite(resized, (dx, dy))
        elif op == "rect":
            dw = max(1, int(round(cmd.get("w", 1))))
            dh = max(1, int(round(cmd.get("h", 1))))
            color = _rgba(cmd.get("r", 1), cmd.get("g", 1), cmd.get("b", 1), cmd.get("a", 1))
            overlay = Image.new("RGBA", (dw, dh), color)
            dest.alpha_composite(overlay, (dx, dy))
        elif op == "rect_border":
            dw = max(1, int(round(cmd.get("w", 1))))
            dh = max(1, int(round(cmd.get("h", 1))))
            color = _rgba(cmd.get("r", 1), cmd.get("g", 1), cmd.get("b", 1), cmd.get("a", 1))
            overlay = Image.new("RGBA", (dw, dh), (0, 0, 0, 0))
            ImageDraw.Draw(overlay, "RGBA").rectangle((0, 0, dw - 1, dh - 1), outline=color, width=1)
            dest.alpha_composite(overlay, (dx, dy))
        elif op == "text":
            text = str(cmd.get("text", ""))
            if not text:
                continue
            color = _rgba(cmd.get("r", 1), cmd.get("g", 1), cmd.get("b", 1), cmd.get("a", 1))
            font = _font_for_name(str(cmd.get("font", "Tiny")))
            draw = ImageDraw.Draw(dest, "RGBA")
            draw.text((dx, dy), text, font=font, fill=color)

    while stencil_stack:
        sx, sy, _, _, layer = stencil_stack.pop()
        canvas.alpha_composite(layer, (sx, sy))
    return canvas


class LuaRadioBridge:
    """Persistent lua5.1 worker driving the actual Radio OS mod runtime."""

    def __init__(self, repo_root: Path = REPO_ROOT) -> None:
        self.repo_root = Path(repo_root)
        self._proc: subprocess.Popen[str] | None = None
        self.last_frame: dict[str, Any] = {}

    def start(self) -> None:
        if self._proc is not None and self._proc.poll() is None:
            return
        exe = lua_executable()
        if not exe:
            raise RuntimeError("lua5.1 executable not found on PATH")
        self._proc = subprocess.Popen(
            [exe, str(BRIDGE_SCRIPT), str(self.repo_root)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
        )

    def close(self) -> None:
        if self._proc is None:
            return
        try:
            if self._proc.poll() is None and self._proc.stdin is not None:
                self._proc.stdin.write(json.dumps({"op": "quit"}) + "\n")
                self._proc.stdin.flush()
                self._proc.wait(timeout=1.5)
        except Exception:
            self._proc.kill()
        finally:
            for stream in (self._proc.stdin, self._proc.stdout, self._proc.stderr):
                if stream is not None:
                    try:
                        stream.close()
                    except Exception:
                        pass
            self._proc = None

    def send(self, payload: Mapping[str, Any]) -> dict[str, Any]:
        self.start()
        assert self._proc is not None and self._proc.stdin is not None and self._proc.stdout is not None
        self._proc.stdin.write(json.dumps(payload, ensure_ascii=True) + "\n")
        self._proc.stdin.flush()
        line = self._proc.stdout.readline()
        if not line:
            stderr = self._proc.stderr.read() if self._proc.stderr else ""
            raise RuntimeError(f"lua bridge exited unexpectedly: {stderr.strip()}")
        response = json.loads(line)
        if not response.get("ok"):
            raise RuntimeError(f"lua bridge error: {response.get('error')}")
        self.last_frame = response
        return response

    def render_image(self, frame: Mapping[str, Any] | None = None) -> tuple[Image.Image, dict[str, Any]]:
        data = dict(frame if frame is not None else self.last_frame)
        image = replay_draw_list(
            int(data.get("width", 1)),
            int(data.get("height", 1)),
            list(data.get("draws") or []),
        )
        return image, data

    def open(self, device_id: str, *, scale: float = 0.55, variant: str | None = None, powered: bool = False, condition: int = 10, debug: bool = False) -> tuple[Image.Image, dict[str, Any]]:
        payload: dict[str, Any] = {
            "op": "open",
            "device_id": device_id,
            "scale": float(scale),
            "powered": bool(powered),
            "condition": int(condition),
            "debug": bool(debug),
        }
        if variant:
            payload["variant"] = variant
        return self.render_image(self.send(payload))

    def tick(self, ms: int = 20, *, scale: float | None = None, debug: bool = False) -> tuple[Image.Image, dict[str, Any]]:
        payload: dict[str, Any] = {"op": "tick", "ms": int(ms), "debug": bool(debug)}
        if scale is not None:
            payload["scale"] = float(scale)
        return self.render_image(self.send(payload))

    def press(self, control: str, *, scale: float | None = None, debug: bool = False) -> tuple[Image.Image, dict[str, Any]]:
        payload: dict[str, Any] = {"op": "press", "control": control, "debug": bool(debug)}
        if scale is not None:
            payload["scale"] = float(scale)
        return self.render_image(self.send(payload))

    def pointer_down(self, control: str, *, scale: float | None = None, debug: bool = False) -> tuple[Image.Image, dict[str, Any]]:
        payload: dict[str, Any] = {"op": "pointer_down", "control": control, "debug": bool(debug)}
        if scale is not None:
            payload["scale"] = float(scale)
        return self.render_image(self.send(payload))

    def pointer_up(self, control: str, *, scale: float | None = None, debug: bool = False) -> tuple[Image.Image, dict[str, Any]]:
        payload: dict[str, Any] = {"op": "pointer_up", "control": control, "debug": bool(debug)}
        if scale is not None:
            payload["scale"] = float(scale)
        return self.render_image(self.send(payload))

    def set_field(self, field: str, value: Any, *, scale: float | None = None, debug: bool = False) -> tuple[Image.Image, dict[str, Any]]:
        payload: dict[str, Any] = {"op": "set", "field": field, "value": value, "debug": bool(debug)}
        if scale is not None:
            payload["scale"] = float(scale)
        return self.render_image(self.send(payload))

    def __enter__(self) -> "LuaRadioBridge":
        self.start()
        return self

    def __exit__(self, *_args: Any) -> None:
        self.close()
