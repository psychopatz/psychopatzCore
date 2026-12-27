"""Pure-Python zero-dependency multi-view PNG contact-sheet renderer for PZ animations.

Renders crisp anti-aliased 3D skeletal contact sheets (PZ 45° Isometric, Front, Side)
across sampled frames with ground grid, shaded capsules, joint markers, forward arrow,
and optional 2nd actor overlay — zero Pillow/matplotlib/Blender dependencies.
"""

from __future__ import annotations

import math
from pathlib import Path
import struct
import zlib

from .math3d import Vec3, v_dot, v_norm, v_sub
from .skeleton import RENDER_SEGMENTS, WorldPose, compute_world_pose, transform_pose
from .xformat import XClip

RGB = tuple[int, int, int]

# Minimal 5x7 pixel font for crisp frame timestamps & view labels
_FONT_5X7: dict[str, tuple[str, ...]] = {
    "0": ("01110", "10001", "10011", "10101", "11001", "10001", "01110"),
    "1": ("00100", "01100", "00100", "00100", "00100", "00100", "01110"),
    "2": ("01110", "10001", "00001", "00110", "01000", "10000", "11111"),
    "3": ("11110", "00001", "00001", "01110", "00001", "00001", "11110"),
    "4": ("00010", "00110", "01010", "10010", "11111", "00010", "00010"),
    "5": ("11111", "10000", "11110", "00001", "00001", "10001", "01110"),
    "6": ("01110", "10000", "11110", "10001", "10001", "10001", "01110"),
    "7": ("11111", "00001", "00010", "00100", "01000", "01000", "01000"),
    "8": ("01110", "10001", "10001", "01110", "10001", "10001", "01110"),
    "9": ("01110", "10001", "10001", "01111", "00001", "00010", "01100"),
    "A": ("01110", "10001", "10001", "11111", "10001", "10001", "10001"),
    "B": ("11110", "10001", "10001", "11110", "10001", "10001", "11110"),
    "C": ("01111", "10000", "10000", "10000", "10000", "10000", "01111"),
    "D": ("11110", "10001", "10001", "10001", "10001", "10001", "11110"),
    "E": ("11111", "10000", "10000", "11110", "10000", "10000", "11111"),
    "F": ("11111", "10000", "10000", "11110", "10000", "10000", "10000"),
    "G": ("01111", "10000", "10000", "10011", "10001", "10001", "01110"),
    "H": ("10001", "10001", "10001", "11111", "10001", "10001", "10001"),
    "I": ("01110", "00100", "00100", "00100", "00100", "00100", "01110"),
    "J": ("00111", "00010", "00010", "00010", "10010", "10010", "01100"),
    "K": ("10001", "10010", "10100", "11000", "10100", "10010", "10001"),
    "L": ("10000", "10000", "10000", "10000", "10000", "10000", "11111"),
    "M": ("10001", "11011", "10101", "10101", "10001", "10001", "10001"),
    "N": ("10001", "11001", "10101", "10011", "10001", "10001", "10001"),
    "O": ("01110", "10001", "10001", "10001", "10001", "10001", "01110"),
    "P": ("11110", "10001", "10001", "11110", "10000", "10000", "10000"),
    "Q": ("01110", "10001", "10001", "10001", "10101", "10010", "01101"),
    "R": ("11110", "10001", "10001", "11110", "10100", "10010", "10001"),
    "S": ("01111", "10000", "10000", "01110", "00001", "00001", "11110"),
    "T": ("11111", "00100", "00100", "00100", "00100", "00100", "00100"),
    "U": ("10001", "10001", "10001", "10001", "10001", "10001", "01110"),
    "V": ("10001", "10001", "10001", "10001", "10001", "01010", "00100"),
    "W": ("10001", "10001", "10001", "10101", "10101", "11011", "10001"),
    "X": ("10001", "10001", "01010", "00100", "01010", "10001", "10001"),
    "Y": ("10001", "10001", "01010", "00100", "00100", "00100", "00100"),
    "Z": ("11111", "00001", "00010", "00100", "01000", "10000", "11111"),
    ".": ("00000", "00000", "00000", "00000", "00000", "01100", "01100"),
    ":": ("00000", "01100", "01100", "00000", "01100", "01100", "00000"),
    "-": ("00000", "00000", "00000", "11111", "00000", "00000", "00000"),
    "_": ("00000", "00000", "00000", "00000", "00000", "00000", "11111"),
    "=": ("00000", "00000", "11111", "00000", "11111", "00000", "00000"),
    "+": ("00000", "00100", "00100", "11111", "00100", "00100", "00000"),
    "/": ("00001", "00010", "00100", "00100", "01000", "10000", "00000"),
    " ": ("00000", "00000", "00000", "00000", "00000", "00000", "00000"),
}


class Canvas:
    def __init__(self, width: int, height: int, bg: RGB = (19, 23, 30)) -> None:
        self.w = width
        self.h = height
        row = bytes(bg) * width
        self.buf = bytearray(row * height)

    def blend_px(self, x: int, y: int, color: RGB, alpha: float = 1.0) -> None:
        if x < 0 or x >= self.w or y < 0 or y >= self.h or alpha <= 0.0:
            return
        idx = (y * self.w + x) * 3
        if alpha >= 0.999:
            self.buf[idx] = color[0]
            self.buf[idx + 1] = color[1]
            self.buf[idx + 2] = color[2]
        else:
            inv = 1.0 - alpha
            self.buf[idx] = int(self.buf[idx] * inv + color[0] * alpha)
            self.buf[idx + 1] = int(self.buf[idx + 1] * inv + color[1] * alpha)
            self.buf[idx + 2] = int(self.buf[idx + 2] * inv + color[2] * alpha)

    def fill_rect(self, x0: int, y0: int, x1: int, y1: int, color: RGB, alpha: float = 1.0) -> None:
        xa = max(0, min(self.w, x0))
        xb = max(0, min(self.w, x1))
        ya = max(0, min(self.h, y0))
        yb = max(0, min(self.h, y1))
        for y in range(ya, yb):
            for x in range(xa, xb):
                self.blend_px(x, y, color, alpha)

    def draw_line(self, x0: float, y0: float, x1: float, y1: float, color: RGB, width: float = 1.0, alpha: float = 1.0) -> None:
        dx = x1 - x0
        dy = y1 - y0
        seg_len2 = dx * dx + dy * dy
        if seg_len2 < 1e-6:
            self.draw_circle(x0, y0, max(0.6, width * 0.5), color, alpha)
            return
        r = max(0.6, width * 0.5)
        pad = int(math.ceil(r + 1.5))
        min_x = max(0, int(math.floor(min(x0, x1))) - pad)
        max_x = min(self.w - 1, int(math.ceil(max(x0, x1))) + pad)
        min_y = max(0, int(math.floor(min(y0, y1))) - pad)
        max_y = min(self.h - 1, int(math.ceil(max(y0, y1))) + pad)
        inv_len2 = 1.0 / seg_len2
        for py in range(min_y, max_y + 1):
            for px in range(min_x, max_x + 1):
                t = max(0.0, min(1.0, ((px - x0) * dx + (py - y0) * dy) * inv_len2))
                cx = x0 + dx * t
                cy = y0 + dy * t
                dist = math.hypot(px - cx, py - cy)
                if dist < r + 0.8:
                    cov = max(0.0, min(1.0, (r + 0.5 - dist)))
                    if cov > 0.0:
                        self.blend_px(px, py, color, cov * alpha)

    def draw_circle(self, cx: float, cy: float, r: float, color: RGB, alpha: float = 1.0) -> None:
        pad = int(math.ceil(r + 1.5))
        min_x = max(0, int(math.floor(cx)) - pad)
        max_x = min(self.w - 1, int(math.ceil(cx)) + pad)
        min_y = max(0, int(math.floor(cy)) - pad)
        max_y = min(self.h - 1, int(math.ceil(cy)) + pad)
        for py in range(min_y, max_y + 1):
            for px in range(min_x, max_x + 1):
                dist = math.hypot(px - cx, py - cy)
                if dist < r + 0.8:
                    cov = max(0.0, min(1.0, (r + 0.5 - dist)))
                    if cov > 0.0:
                        self.blend_px(px, py, color, cov * alpha)

    def draw_text(self, x: int, y: int, text: str, color: RGB = (230, 236, 245), scale: int = 1) -> None:
        cx = x
        for ch in text.upper():
            glyph = _FONT_5X7.get(ch, _FONT_5X7[" "])
            for gy, row in enumerate(glyph):
                for gx, bit in enumerate(row):
                    if bit == "1":
                        for sy in range(scale):
                            for sx in range(scale):
                                self.blend_px(cx + gx * scale + sx, y + gy * scale + sy, color, 1.0)
            cx += 6 * scale

    def save_png(self, path: Path) -> Path:
        path.parent.mkdir(parents=True, exist_ok=True)
        raw = bytearray()
        stride = self.w * 3
        for y in range(self.h):
            raw.append(0)  # filter type 0 (None)
            start = y * stride
            raw.extend(self.buf[start:start + stride])

        def chunk(tag: bytes, data: bytes) -> bytes:
            return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)

        ihdr = struct.pack("!IIBBBBB", self.w, self.h, 8, 2, 0, 0, 0)
        idat = zlib.compress(bytes(raw), level=6)
        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")
        path.write_bytes(png)
        return path


def _camera_basis(view: str) -> tuple[Vec3, Vec3, Vec3]:
    """Return (right, up, forward_to_cam) orthonormal basis for orthographic projection."""
    v = view.lower()
    if v == "portrait":
        # Looking from -Z (character's forward/face) toward origin: screen-right is +X (character's left)
        return ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0))
    if v == "front":
        # Looking from +Z toward origin: screen-right is -X (character's right)
        return ((-1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))
    if v == "side":
        # Looking from +X (character's left) toward origin: screen-right is +Z (forward)
        return ((0.0, 0.0, 1.0), (0.0, 1.0, 0.0), (1.0, 0.0, 0.0))
    # PZ Isometric 45° yaw, 30° elevation
    yaw = math.radians(45.0)
    pitch = math.radians(30.0)
    fwd = v_norm((math.sin(yaw) * math.cos(pitch), math.sin(pitch), math.cos(yaw) * math.cos(pitch)))
    right = v_norm((-math.cos(yaw), 0.0, math.sin(yaw)))
    # up = cross(right, fwd) so +Y points upward on screen (right-handed basis: right x up = fwd)
    up = (
        right[1] * fwd[2] - right[2] * fwd[1],
        right[2] * fwd[0] - right[0] * fwd[2],
        right[0] * fwd[1] - right[1] * fwd[0],
    )
    return (right, up, fwd)


def _palette(actor_idx: int, side: str) -> RGB:
    if actor_idx == 0:
        if side == "left":
            return (78, 198, 255)   # cyan-blue = Left
        if side == "right":
            return (255, 146, 76)   # warm orange = Right
        if side == "head":
            return (250, 224, 150)  # warm gold = Head
        return (220, 228, 240)      # silver-white = Torso
    # Actor 2 (Partner / Carried)
    if side == "left":
        return (120, 242, 162)      # mint green = Left
    if side == "right":
        return (245, 118, 210)      # magenta = Right
    if side == "head":
        return (195, 252, 190)
    return (190, 210, 235)


def _render_cell(
    canvas: Canvas,
    x0: int,
    y0: int,
    cw: int,
    ch: int,
    poses: list[WorldPose],
    view: str,
    label: str,
) -> None:
    # Cell background & border
    canvas.fill_rect(x0, y0, x0 + cw, y0 + ch, (24, 29, 38))
    canvas.draw_line(x0, y0, x0 + cw - 1, y0, (44, 52, 66), 1.0)
    canvas.draw_line(x0, y0, x0, y0 + ch - 1, (44, 52, 66), 1.0)

    right, up, fwd = _camera_basis(view)
    is_portrait = view.lower() == "portrait"
    # Center around Y=0.80 for tight chest-up portrait crop (Y in [0.60, 1.02]), else Y=0.50 mid-body
    center: Vec3 = (0.0, 0.80, 0.0) if is_portrait else (0.0, 0.50, 0.0)
    if len(poses) > 1 and not is_portrait:
        # Frame midpoint between both actors' pelvises
        p0 = poses[0].positions.get("Bip01_Pelvis", (0.0, 0.5, 0.0))
        p1 = poses[1].positions.get("Bip01_Pelvis", (0.0, 0.5, 0.0))
        center = ((p0[0] + p1[0]) * 0.5, max(0.45, (p0[1] + p1[1]) * 0.5), (p0[2] + p1[2]) * 0.5)

    if is_portrait:
        # Frame Y in [0.58, 1.02] (0.44m vertical span) with a subtle 1:1 crop guide around [0.62, 0.99]
        scale = min(cw, ch) / 0.44
        cx = x0 + cw * 0.5
        cy = y0 + ch * 0.50
    else:
        scale = min(cw, ch) * (0.64 if len(poses) == 1 else 0.50)
        cx = x0 + cw * 0.5
        cy = y0 + ch * 0.54

    def project(p: Vec3) -> tuple[float, float, float]:
        rel = v_sub(p, center)
        sx = cx + v_dot(rel, right) * scale
        sy = cy - v_dot(rel, up) * scale
        depth = v_dot(rel, fwd)
        return sx, sy, depth

    if not is_portrait:
        # Ground tile grid at Y = 0
        grid_col: RGB = (44, 54, 70)
        for g in (-0.6, -0.3, 0.0, 0.3, 0.6):
            ax, ay, _ = project((g, 0.0, -0.6))
            bx, by, _ = project((g, 0.0, 0.6))
            canvas.draw_line(ax, ay, bx, by, grid_col, 1.0, 0.65)
            ax, ay, _ = project((-0.6, 0.0, g))
            bx, by, _ = project((0.6, 0.0, g))
            canvas.draw_line(ax, ay, bx, by, grid_col, 1.0, 0.65)

        # Forward (+Z) arrow on ground
        o0x, o0y, _ = project((0.0, 0.002, 0.0))
        o1x, o1y, _ = project((0.0, 0.002, 0.42))
        canvas.draw_line(o0x, o0y, o1x, o1y, (95, 195, 130), 2.0, 0.85)

        # Ground drop shadows under pelvises
        for pose in poses:
            pel = pose.positions.get("Bip01_Pelvis", (0.0, 0.5, 0.0))
            shx, shy, _ = project((pel[0], 0.0, pel[2]))
            canvas.draw_circle(shx, shy, scale * 0.14, (10, 13, 18), 0.55)
    else:
        # Subtle chest/head reference lines (Y=0.62 bottom crop, Y=0.99 top crop) & 1:1 portrait border
        pad_px = max(6, int(min(cw, ch) * 0.045))
        bx0, by0 = x0 + pad_px, y0 + pad_px
        bx1, by1 = x0 + cw - pad_px, y0 + ch - pad_px
        frame_col: RGB = (68, 124, 148)
        canvas.draw_line(bx0, by0, bx1, by0, frame_col, 1.0, 0.55)
        canvas.draw_line(bx1, by0, bx1, by1, frame_col, 1.0, 0.55)
        canvas.draw_line(bx1, by1, bx0, by1, frame_col, 1.0, 0.55)
        canvas.draw_line(bx0, by1, bx0, by0, frame_col, 1.0, 0.55)

    # Collect depth-sorted draw primitives (limbs + joints)
    draw_list: list[tuple[float, str, tuple]] = []
    for a_idx, pose in enumerate(poses):
        for p_bone, c_bone, side, rad in RENDER_SEGMENTS:
            if p_bone not in pose.positions or c_bone not in pose.positions:
                continue
            p0 = pose.positions[p_bone]
            p1 = pose.positions[c_bone]
            x_a, y_a, d_a = project(p0)
            x_b, y_b, d_b = project(p1)
            mid_d = (d_a + d_b) * 0.5
            col = _palette(a_idx, side)
            if side == "head":
                hx = (x_a + x_b) * 0.5
                hy = (y_a + y_b) * 0.5
                draw_list.append((mid_d, "circle", (hx, hy, rad * scale * 1.05, col)))
            else:
                draw_list.append((mid_d, "seg", (x_a, y_a, x_b, y_b, max(2.2, rad * scale * 1.75), col)))
                draw_list.append((d_b + 0.002, "circle", (x_b, y_b, max(1.8, rad * scale * 0.68), (245, 248, 255))))

    # Painter's algorithm: back to front (ascending depth toward camera)
    draw_list.sort(key=lambda item: item[0])
    for _, kind, args in draw_list:
        if kind == "seg":
            xa, ya, xb, yb, lw, col = args
            # Subtle dark outline for readability
            canvas.draw_line(xa, ya, xb, yb, (14, 17, 24), lw + 2.0, 0.75)
            canvas.draw_line(xa, ya, xb, yb, col, lw, 0.98)
        elif kind == "circle":
            xc, yc, rr, col = args
            canvas.draw_circle(xc, yc, rr + 1.0, (14, 17, 24), 0.75)
            canvas.draw_circle(xc, yc, rr, col, 0.98)

    # Label badge
    canvas.draw_text(x0 + 6, y0 + 6, label, (218, 228, 244), scale=1)


def render_contact_sheet(
    clip: XClip,
    output_path: str | Path,
    frame_count: int = 6,
    views: list[str] | None = None,
    pair_clip: XClip | None = None,
    pair_offset: Vec3 = (0.0, 0.0, 0.0),
    pair_yaw_deg: float = 0.0,
    cell_size: int = 210,
) -> Path:
    """Render a multi-view, multi-frame PNG contact sheet for 1 or 2 PZ actors."""
    view_list = views or ["iso", "front", "side"]
    n_cols = max(1, min(frame_count, 10))
    n_rows = len(view_list)
    header_h = 30
    w = n_cols * cell_size
    h = header_h + n_rows * cell_size

    canvas = Canvas(w, h, bg=(17, 20, 27))
    title = f"{clip.name}" + (f" + {pair_clip.name}" if pair_clip else "") + f"  DUR={clip.duration_sec:.2f}S  L=CYAN R=ORANGE"
    canvas.draw_text(10, 10, title[: max(20, w // 7)], (236, 242, 250), scale=1)

    max_tk = clip.max_tick
    tps = clip.ticks_per_second or 4800

    for col_i in range(n_cols):
        u = (col_i / float(n_cols - 1)) if n_cols > 1 else 0.0
        tk = u * max_tk
        t_sec = tk / float(tps)
        poses = [compute_world_pose(clip, tk)]
        if pair_clip is not None:
            tk_b = u * pair_clip.max_tick
            poses.append(transform_pose(compute_world_pose(pair_clip, tk_b), offset=pair_offset, yaw_deg=pair_yaw_deg))

        for row_i, vw in enumerate(view_list):
            x0 = col_i * cell_size
            y0 = header_h + row_i * cell_size
            lbl = f"{vw.upper()} T={t_sec:.2f}S"
            _render_cell(canvas, x0, y0, cell_size, cell_size, poses, vw, lbl)

    return canvas.save_png(Path(output_path).expanduser().resolve())
