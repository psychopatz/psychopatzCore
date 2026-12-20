#!/usr/bin/env python3
"""Reusable lighting-locked Project Zomboid hardware component renderer.

Generates modular rotary knobs, metal bat-handle toggle switches, recessed push
buttons, and clean rubber mic cables with FIXED top-left PZ lighting and fixed
bottom-right contact shadows so rotating a knob or flipping a toggle NEVER
rotates shadows upside-down or flips painted chassis text.
"""

from __future__ import annotations

import math
import random
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter


def render_rotary_knob(
    w: int,
    h: int,
    cx: int,
    cy: int,
    r: int,
    angle_deg: float,
    *,
    style: str = "knurled",
    worn: bool = False,
    seed: int = 1,
) -> Image.Image:
    """Render a lighting-locked PZ rotary knob on a full-size transparent canvas.

    angle_deg: 0 = pointing straight UP (12 o'clock), positive = clockwise.
    The top-left specular highlight and bottom-right drop shadow stay FIXED
    while only the knurl grooves and white/silver indicator notch rotate.
    """
    # Draw at 2x supersampling for crisp anti-aliased PZ ink outlines & notches
    pad = max(12, int(r * 0.45))
    box_r = r + pad
    S = 2
    size = (box_r * 2 + 1) * S
    c = box_r * S
    R = r * S

    local = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    rng = random.Random(seed)

    # 1. Fixed bottom-right contact shadow on chassis (never rotates!)
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(shadow)
    sox, soy = int(R * 0.14), int(R * 0.18)
    sdraw.ellipse(
        (c - R + sox, c - R + soy, c + R + sox, c + R + soy),
        fill=(8, 10, 8, 155),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=int(R * 0.14)))
    local.alpha_composite(shadow)

    # 2. Rotating outer knurl / fluted skirt silhouette
    skirt = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    kdraw = ImageDraw.Draw(skirt)
    base_col = (44, 46, 44, 255) if not worn else (56, 52, 46, 255)
    rim_dark = (18, 20, 18, 255)
    kdraw.ellipse((c - R, c - R, c + R, c + R), fill=base_col, outline=rim_dark, width=max(2, S * 2))

    # Draw rotating knurl ridges around the perimeter
    num_flutes = 18 if style == "large_dial" else (12 if style == "fluted" else 16)
    rad_offset = math.radians(angle_deg)
    inner_r = int(R * (0.76 if style == "large_dial" else 0.72))
    for i in range(num_flutes):
        a = rad_offset + (2.0 * math.pi * i) / num_flutes
        # Subtle lighting modulation based on FIXED world-space angle (top-left light at -135 deg)
        light_dot = math.cos(a - math.radians(-135))
        groove_val = int(26 + 22 * (light_dot * 0.5 + 0.5))
        x0 = c + math.cos(a) * (inner_r + 1)
        y0 = c + math.sin(a) * (inner_r + 1)
        x1 = c + math.cos(a) * (R - S * 2)
        y1 = c + math.sin(a) * (R - S * 2)
        kdraw.line((x0, y0, x1, y1), fill=(groove_val, groove_val + 1, groove_val, 220), width=max(2, int(R * 0.07)))

    # 3. Top cap face (concentric dark metallic/bakelite disc)
    cap_col = (54, 57, 54, 255) if not worn else (66, 61, 54, 255)
    kdraw.ellipse(
        (c - inner_r, c - inner_r, c + inner_r, c + inner_r),
        fill=cap_col,
        outline=(24, 26, 24, 255),
        width=max(2, S),
    )

    # 4. FIXED top-left directional specular crescent + bottom-right rim shadow (NEVER rotates!)
    light_layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ldraw = ImageDraw.Draw(light_layer)
    # Soft top-left highlight arc on cap
    hl_r = int(inner_r * 0.86)
    ldraw.arc(
        (c - hl_r, c - hl_r, c + hl_r, c + hl_r),
        start=190,
        end=295,
        fill=(185, 192, 182, 130 if not worn else 95),
        width=max(2, int(R * 0.09)),
    )
    # Soft bottom-right inner shade on cap
    ldraw.arc(
        (c - hl_r, c - hl_r, c + hl_r, c + hl_r),
        start=15,
        end=115,
        fill=(14, 16, 14, 145),
        width=max(2, int(R * 0.11)),
    )
    # Subtle off-center top-left sheen
    sheen_x = c - int(inner_r * 0.28)
    sheen_y = c - int(inner_r * 0.28)
    sr = int(inner_r * 0.42)
    ldraw.ellipse((sheen_x - sr, sheen_y - sr, sheen_x + sr, sheen_y + sr), fill=(165, 172, 162, 34))
    light_layer = light_layer.filter(ImageFilter.GaussianBlur(radius=max(1, int(R * 0.05))))
    skirt.alpha_composite(light_layer)

    # 5. Rotating white/ivory pointer line (the primary mechanical rotation cue!)
    # Convert angle_deg where 0 = UP (-90 deg in standard math coords)
    ptr_rad = math.radians(angle_deg - 90.0)
    p_start = int(inner_r * 0.18)
    p_end = int(inner_r * 0.90)
    px0 = c + math.cos(ptr_rad) * p_start
    py0 = c + math.sin(ptr_rad) * p_start
    px1 = c + math.cos(ptr_rad) * p_end
    py1 = c + math.sin(ptr_rad) * p_end
    pdraw = ImageDraw.Draw(skirt)
    # Dark recessed groove behind pointer
    pdraw.line((px0, py0, px1, py1), fill=(16, 18, 16, 235), width=max(4, int(R * 0.15)))
    ptr_col = (224, 224, 212, 255) if not worn else (178, 170, 152, 235)
    pdraw.line((px0, py0, px1, py1), fill=ptr_col, width=max(2, int(R * 0.08)))

    # 6. Worn scuffs & grime strictly on the knob cap (rotates with physical knob!)
    if worn:
        scuff = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        wdraw = ImageDraw.Draw(scuff)
        for _ in range(14):
            a = rad_offset + rng.uniform(0, 2 * math.pi)
            d = rng.uniform(0.15, 0.88) * R
            sx = c + math.cos(a) * d
            sy = c + math.sin(a) * d
            wdraw.ellipse((sx - 3, sy - 3, sx + 3, sy + 3), fill=(142, 134, 118, rng.randint(60, 125)))
        for _ in range(8):
            a = rad_offset + rng.uniform(0, 2 * math.pi)
            d = rng.uniform(0.2, 0.78) * inner_r
            sx = c + math.cos(a) * d
            sy = c + math.sin(a) * d
            wdraw.line((sx, sy, sx + rng.randint(-12, 12), sy + rng.randint(-12, 12)), fill=(162, 156, 144, 95), width=2)
        # Mask scuffs to knob circle
        mask = Image.new("L", (size, size), 0)
        ImageDraw.Draw(mask).ellipse((c - R + 2, c - R + 2, c + R - 2, c + R - 2), fill=255)
        scuff.putalpha(ImageChops.multiply(scuff.getchannel("A"), mask))
        skirt.alpha_composite(scuff)

    local.alpha_composite(skirt)
    down = local.resize((box_r * 2 + 1, box_r * 2 + 1), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canvas.alpha_composite(down, (cx - box_r, cy - box_r))
    return canvas


def render_metal_toggle(
    w: int,
    h: int,
    rect: tuple[int, int, int, int],
    *,
    on: bool = False,
    mid: bool = False,
    worn: bool = False,
) -> Image.Image:
    """Render a lighting-locked PZ chrome bat-handle toggle switch (UP=ON, MID=center, DOWN=OFF).

    Draws ONLY the hex bushing + chrome bat-handle lever + cast shadow on a
    transparent canvas, leaving chassis labels ('PWR') untouched!
    """
    rx, ry, rw, rh = rect
    cx = rx + rw // 2
    cy = ry + rh // 2
    S = 2
    lw = max(64, rw)
    lh = max(84, rh)
    size_w, size_h = lw * S, lh * S
    lcx, lcy = size_w // 2, size_h // 2

    local = Image.new("RGBA", (size_w, size_h), (0, 0, 0, 0))

    # 1. Fixed chassis contact shadow under the hex nut
    nut_r = int(min(rw, rh) * 0.36) * S
    sh = Image.new("RGBA", (size_w, size_h), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(sh)
    sdraw.ellipse(
        (lcx - nut_r + 6, lcy - nut_r + 8, lcx + nut_r + 6, lcy + nut_r + 8),
        fill=(10, 12, 10, 145),
    )
    # Cast shadow of the lever itself
    if mid:
        tip_y = lcy
        sdraw.ellipse((lcx - int(nut_r * 0.40) + 8, lcy - int(nut_r * 0.40) + 10,
                       lcx + int(nut_r * 0.40) + 8, lcy + int(nut_r * 0.40) + 10), fill=(10, 12, 10, 150))
    else:
        tip_y = lcy - int(lh * 0.34 * S) if on else lcy + int(lh * 0.34 * S)
        sdraw.line((lcx + 6, lcy + 4, lcx + 14, tip_y + 10), fill=(10, 12, 10, 145), width=max(8, int(nut_r * 0.58)))
    sh = sh.filter(ImageFilter.GaussianBlur(radius=5))
    local.alpha_composite(sh)

    draw = ImageDraw.Draw(local)

    # 2. Hex mounting nut + threaded collar (fixed PZ top-left lighting)
    hex_pts = []
    for i in range(6):
        ang = math.radians(i * 60 + 30)
        hex_pts.append((lcx + math.cos(ang) * nut_r, lcy + math.sin(ang) * nut_r))
    nut_fill = (128, 130, 122, 255) if not worn else (106, 98, 86, 255)
    draw.polygon(hex_pts, fill=nut_fill, outline=(24, 26, 22, 255))
    # Top-left bright bevel on hex nut
    draw.line([hex_pts[2], hex_pts[3], hex_pts[4]], fill=(192, 195, 186, 200 if not worn else 130), width=3)
    # Inner recessed dark socket where the toggle bat pivots
    sock_r = int(nut_r * 0.52)
    draw.ellipse((lcx - sock_r, lcy - sock_r, lcx + sock_r, lcy + sock_r), fill=(30, 32, 30, 255), outline=(14, 16, 14, 255), width=3)

    # 3. Chrome bat-handle lever (narrow at pivot, bulbous rounded tip at UP/DOWN, or foreshortened circle at MID)
    base_hw = max(5, int(nut_r * 0.24))
    tip_hw = max(9, int(nut_r * 0.42))
    metal_mid = (158, 162, 154, 255) if not worn else (126, 118, 104, 255)
    metal_hi = (224, 228, 220, 255) if not worn else (178, 170, 156, 240)
    metal_lo = (72, 76, 70, 255) if not worn else (58, 52, 46, 255)
    outline = (20, 22, 20, 255)

    if mid:
        mr = int(tip_hw * 1.08)
        draw.ellipse((lcx - mr, lcy - mr, lcx + mr, lcy + mr), fill=metal_mid, outline=outline, width=3)
        draw.ellipse((lcx - int(mr * 0.45), lcy - int(mr * 0.45), lcx + int(mr * 0.15), lcy + int(mr * 0.15)), fill=metal_hi)
    else:
        lever_pts = [
            (lcx - base_hw, lcy),
            (lcx + base_hw, lcy),
            (lcx + tip_hw, tip_y),
            (lcx - tip_hw, tip_y),
        ]
        draw.polygon(lever_pts, fill=metal_mid, outline=outline)
        draw.ellipse((lcx - tip_hw, tip_y - tip_hw, lcx + tip_hw, tip_y + tip_hw), fill=metal_mid, outline=outline, width=3)
        # Fixed left-side specular highlight strip along the chrome bat
        draw.line(
            (lcx - int(base_hw * 0.45), lcy, lcx - int(tip_hw * 0.42), tip_y),
            fill=metal_hi,
            width=max(3, int(tip_hw * 0.36)),
        )
        # Right-side dark shade strip
        draw.line(
            (lcx + int(base_hw * 0.55), lcy, lcx + int(tip_hw * 0.52), tip_y),
            fill=metal_lo,
            width=max(3, int(tip_hw * 0.30)),
        )
        # Specular glint on the rounded tip (fixed top-left)
        gx = lcx - int(tip_hw * 0.32)
        gy = tip_y - int(tip_hw * 0.30)
        gr = max(3, int(tip_hw * 0.32))
        draw.ellipse((gx - gr, gy - gr, gx + gr, gy + gr), fill=metal_hi)

    down = local.resize((lw, lh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canvas.alpha_composite(down, (cx - lw // 2, cy - lh // 2))
    return canvas


def _clone_panel_texture(
    chassis: Image.Image,
    cx: int,
    cy: int,
    ew: int,
    eh: int,
    *,
    donor_box: tuple[int, int, int, int] | None = None,
    top_clamp: int | None = None,
    bot_clamp: int | None = None,
    add_socket_hole: bool = True,
) -> Image.Image:
    """Inpaint a baked hardware footprint using REAL cloned metal/paint texture from the same chassis.

    Avoids blurry flat-color smudges by sampling an untouched panel region,
    matching local perimeter brightness, feathering the outer 5px seam, and
    optionally adding a recessed dark mounting socket hole at (cx, cy).
    """
    out = chassis.copy()
    w, h = out.size
    px = out.load()

    x0 = max(0, cx - ew)
    x1 = min(w, cx + ew)
    y0 = max(0 if top_clamp is None else top_clamp, cy - eh)
    y1 = min(h if bot_clamp is None else bot_clamp, cy + eh)
    pw, ph = max(8, x1 - x0), max(8, y1 - y0)

    # Pick a clean donor texture patch from the same faceplate
    if donor_box is not None:
        dx0, dy0, dx1, dy1 = donor_box
        donor = out.crop((dx0, dy0, dx1, dy1)).convert("RGBA")
    else:
        # Auto-pick cleanest nearby 48x48 patch (left or right of the footprint, avoiding dark edges)
        candidates = [
            (max(0, x0 - 54), max(0, cy - 24), max(8, x0 - 6), min(h, cy + 24)),
            (min(w - 48, x1 + 6), max(0, cy - 24), min(w, x1 + 54), min(h, cy + 24)),
            (max(0, cx - 24), max(0, y0 - 54), min(w, cx + 24), max(8, y0 - 6)),
        ]
        best_crop = None
        best_score = 1e9
        for bx0, by0, bx1, by1 in candidates:
            if bx1 - bx0 < 16 or by1 - by0 < 16:
                continue
            c = out.crop((bx0, by0, bx1, by1)).convert("RGBA")
            cpx = c.load()
            cw_, ch_ = c.size
            lums = []
            valid = True
            for yy in range(0, ch_, 3):
                for xx in range(0, cw_, 3):
                    r_, g_, b_, a_ = cpx[xx, yy]
                    if a_ < 220:
                        valid = False
                        break
                    lums.append((r_ + g_ + b_) / 3.0)
                if not valid:
                    break
            if not valid or not lums:
                continue
            mean_l = sum(lums) / len(lums)
            var_l = sum((v - mean_l) ** 2 for v in lums) / len(lums)
            # Prefer smooth, mid-tone panel metal (low variance, not white text or black shadows)
            if 35 < mean_l < 155 and var_l < best_score:
                best_score = var_l
                best_crop = c
        donor = best_crop if best_crop is not None else out.crop((max(0, x0 - 24), max(0, y0), max(8, x0), min(h, y0 + 24))).convert("RGBA")

    # Tile/mirror the real grain cleanly to fill (pw, ph)
    tiled = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    dw, dh = max(1, donor.width), max(1, donor.height)
    for ty in range(0, ph, dh):
        for tx in range(0, pw, dw):
            tile = donor
            if ((tx // dw) % 2) == 1:
                tile = tile.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            if ((ty // dh) % 2) == 1:
                tile = tile.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
            tiled.paste(tile, (tx, ty))

    # Match donor average brightness to the surrounding perimeter of the target patch
    ring_lums = []
    for deg in range(0, 360, 15):
        ang = math.radians(deg)
        sx = int(round(cx + math.cos(ang) * (ew + 4)))
        sy = int(round(cy + math.sin(ang) * (eh + 4)))
        if 0 <= sx < w and 0 <= sy < h:
            r_, g_, b_, a_ = px[sx, sy]
            lum = (r_ + g_ + b_) / 3.0
            if a_ > 220 and 30 < lum < 170:
                ring_lums.append(lum)
    if ring_lums:
        target_lum = sum(ring_lums) / len(ring_lums)
        tpx = tiled.load()
        dlums = [(tpx[xx, yy][0] + tpx[xx, yy][1] + tpx[xx, yy][2]) / 3.0
                 for yy in range(0, ph, 4) for xx in range(0, pw, 4)]
        donor_lum = (sum(dlums) / len(dlums)) if dlums else target_lum
        if donor_lum > 10:
            gain = max(0.75, min(1.30, target_lum / donor_lum))
            tiled = ImageEnhance.Brightness(tiled).enhance(gain)

    # Feathered elliptical mask so the cloned grain blends seamlessly into the chassis
    mask = Image.new("L", (pw, ph), 0)
    ImageDraw.Draw(mask).ellipse((4, 4, pw - 5, ph - 5), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(radius=3.5))
    tiled.putalpha(mask)

    out.alpha_composite(tiled, (x0, y0))

    # Optional clean bare mounting socket hole at center
    if add_socket_hole:
        hole = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        hdraw = ImageDraw.Draw(hole)
        hr = max(8, min(14, min(ew, eh) // 3))
        hdraw.ellipse((cx - hr - 2, cy - hr - 2, cx + hr + 2, cy + hr + 2), fill=(24, 26, 22, 210))
        hdraw.ellipse((cx - hr, cy - hr, cx + hr, cy + hr), fill=(12, 14, 12, 240))
        out.alpha_composite(hole)
    return out


def erase_toggle_lever_from_chassis(
    chassis: Image.Image,
    rect: tuple[int, int, int, int],
    *,
    donor_box: tuple[int, int, int, int] | None = None,
    top_clamp: int | None = None,
    bot_clamp: int | None = None,
) -> Image.Image:
    """Cleanly inpaint the baked toggle switch (hex nut + lever + cast shadow) using cloned chassis texture."""
    rx, ry, rw, rh = rect
    cx = rx + rw // 2
    cy = ry + rh // 2
    return _clone_panel_texture(
        chassis,
        cx,
        cy,
        ew=int(rw * 0.72),
        eh=int(rh * 0.68),
        donor_box=donor_box,
        top_clamp=top_clamp,
        bot_clamp=bot_clamp,
        add_socket_hole=True,
    )


def erase_knob_from_chassis(
    chassis: Image.Image,
    cx: int,
    cy: int,
    r: int,
    *,
    donor_box: tuple[int, int, int, int] | None = None,
) -> Image.Image:
    """Cleanly inpaint a baked circular knob on the chassis using cloned chassis texture."""
    return _clone_panel_texture(
        chassis,
        cx,
        cy,
        ew=r + 12,
        eh=r + 12,
        donor_box=donor_box,
        add_socket_hole=True,
    )


def clear_perimeter_white_pockets(
    im: Image.Image,
    *,
    threshold: int = 214,
    max_sat: int = 24,
    min_area: int = 12,
    perimeter_dist: int = 64,
) -> Image.Image:
    """Automatically remove small enclosed white background pockets (strap loops, D-rings, wire gaps)
    located near the outer silhouette while preserving interior printed white text."""
    from collections import deque

    out = im.convert("RGBA")
    w, h = out.size
    px = out.load()

    # Fast check: is pixel (x, y) within perimeter_dist of any alpha==0 pixel (4 cardinal rays)?
    def near_transparent(cx: int, cy: int) -> bool:
        for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            for step in range(4, perimeter_dist + 1, 4):
                nx, ny = cx + dx * step, cy + dy * step
                if nx < 0 or ny < 0 or nx >= w or ny >= h or px[nx, ny][3] == 0:
                    return True
        return False

    visited = bytearray(w * h)
    for y in range(2, h - 2):
        for x in range(2, w - 2):
            idx = y * w + x
            if visited[idx]:
                continue
            r, g, b, a = px[x, y]
            if a > 0 and r >= threshold and g >= threshold and b >= threshold and (max(r, g, b) - min(r, g, b)) <= max_sat:
                q = deque([(x, y)])
                visited[idx] = 1
                pts = []
                while q:
                    qx, qy = q.popleft()
                    pts.append((qx, qy))
                    for nx, ny in ((qx - 1, qy), (qx + 1, qy), (qx, qy - 1), (qx, qy + 1)):
                        if 0 <= nx < w and 0 <= ny < h:
                            nidx = ny * w + nx
                            if not visited[nidx]:
                                nr, ng, nb, na = px[nx, ny]
                                if na > 0 and nr >= threshold and ng >= threshold and nb >= threshold and (max(nr, ng, nb) - min(nr, ng, nb)) <= max_sat:
                                    visited[nidx] = 1
                                    q.append((nx, ny))
                if len(pts) >= min_area:
                    # Only clear if this white pocket is near the outer silhouette (e.g. strap loops / D-rings)
                    cx = sum(p[0] for p in pts) // len(pts)
                    cy = sum(p[1] for p in pts) // len(pts)
                    if near_transparent(cx, cy):
                        for px_, py_ in pts:
                            px[px_, py_] = (0, 0, 0, 0)
    return out


def defringe_rgba(im: Image.Image) -> Image.Image:
    """Eliminate white/grey OpenGL bilinear-filtering edge halos on sprites cut from white BGs.

    0. Clears any remaining enclosed perimeter white pockets (strap loops, D-rings, wire gaps).
    1. Erodes 1px of bright/desaturated fringe touching alpha==0.
    2. Decontaminates remaining edge pixels by clamping bright outer-edge halo
       luminance and bleeding interior dark/opaque RGB onto semi-transparent edges.
    """
    out = clear_perimeter_white_pockets(im)
    w, h = out.size
    px = out.load()

    # Pass 1: Erode 1px outer ring of light-grey/white fringe pixels touching transparent bg
    to_clear: list[tuple[int, int]] = []
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if px[x - 1, y][3] == 0 or px[x + 1, y][3] == 0 or px[x, y - 1][3] == 0 or px[x, y + 1][3] == 0:
                lum = (r + g + b) // 3
                sat = max(r, g, b) - min(r, g, b)
                if a < 210 or (lum > 145 and sat < 32):
                    to_clear.append((x, y))
    for x, y in to_clear:
        px[x, y] = (0, 0, 0, 0)

    # Pass 2: Replace RGB on remaining outer edge pixels that are still bright/washed out
    # with the average RGB of their opaque interior neighbors (eliminates OpenGL white halo!)
    updates: list[tuple[int, int, tuple[int, int, int, int]]] = []
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if px[x - 1, y][3] == 0 or px[x + 1, y][3] == 0 or px[x, y - 1][3] == 0 or px[x, y + 1][3] == 0:
                lum = (r + g + b) // 3
                if lum > 115 or a < 255:
                    # Gather deeper opaque interior neighbors
                    nr, ng, nb, cnt = 0, 0, 0, 0
                    for dy in (-2, -1, 0, 1, 2):
                        for dx in (-2, -1, 0, 1, 2):
                            nx, ny = x + dx, y + dy
                            if 0 <= nx < w and 0 <= ny < h:
                                cr, cg, cb, ca = px[nx, ny]
                                if ca == 255 and (cr + cg + cb) // 3 < 110:
                                    nr += cr; ng += cg; nb += cb; cnt += 1
                    if cnt > 0:
                        updates.append((x, y, (nr // cnt, ng // cnt, nb // cnt, min(a, 225))))
                    else:
                        updates.append((x, y, (int(r * 0.55), int(g * 0.55), int(b * 0.55), min(a, 210))))
    for x, y, val in updates:
        px[x, y] = val
    return out


def make_recessed_button_state(
    chassis: Image.Image,
    rect: tuple[int, int, int, int],
    *,
    pressed: bool,
    worn: bool = False,
) -> Image.Image:
    """Render a tactile button state strictly masked to the inner button cap (no bezel seam)."""
    w, h = chassis.size
    x, y, bw, bh = rect
    # Inset 3px so we ONLY affect the moving button cap, never the surrounding chassis
    ix, iy = x + 3, y + 3
    iw, ih = max(8, bw - 6), max(8, bh - 6)
    crop = chassis.crop((ix, iy, ix + iw, iy + ih)).copy()

    if worn:
        crop = ImageEnhance.Color(crop).enhance(0.75)
        crop = ImageEnhance.Brightness(crop).enhance(0.90)
        wdraw = ImageDraw.Draw(crop)
        wdraw.line((4, 3, iw - 6, 5), fill=(155, 148, 132, 65), width=1)
        wdraw.line((5, ih - 5, iw - 8, ih - 4), fill=(35, 32, 28, 85), width=1)

    if pressed:
        # Darken slightly + add recessed top/left inner shadow (simulates physical depression)
        crop = ImageEnhance.Brightness(crop).enhance(0.80)
        pdraw = ImageDraw.Draw(crop)
        pdraw.rectangle((0, 0, iw - 1, 3), fill=(6, 8, 6, 175))
        pdraw.rectangle((0, 0, 3, ih - 1), fill=(6, 8, 6, 140))
        pdraw.rectangle((1, ih - 2, iw - 1, ih - 1), fill=(140, 148, 136, 55))

    # Rounded alpha mask so edges blend seamlessly into the chassis bezel
    mask = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, iw - 1, ih - 1), radius=5, fill=255)
    crop.putalpha(ImageChops.multiply(crop.getchannel("A"), mask))

    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canvas.alpha_composite(crop, (ix, iy + (1 if pressed else 0)))
    return canvas


def draw_clean_ham_makeshift_cord(im: Image.Image) -> Image.Image:
    """Erase the broken coiled cord + white pocket below y=858 and draw a clean PZ black rubber cable."""
    out = im.copy()
    w, h = out.size
    px = out.load()

    # 1. Completely clear ALL pixels strictly below the wooden base (y >= 858) around the cord zone
    for y in range(858, h):
        for x in range(320, 760):
            px[x, y] = (0, 0, 0, 0)

    # 2. Draw a clean, anti-aliased PZ-style black rubber mic cable emerging smoothly from the jack (x=366, y=852..h)
    S = 2
    cw = 56
    ch = h - 848
    cable = Image.new("RGBA", (cw * S, ch * S), (0, 0, 0, 0))
    cdraw = ImageDraw.Draw(cable)
    cx = (cw // 2) * S
    # Slight natural downward curve from x=0 at top to x=+4 at bottom
    pts = []
    for y_step in range(0, ch * S + 1, 8):
        t = y_step / max(1, ch * S)
        ox = int(math.sin(t * 1.4) * 5 * S)
        pts.append((cx + ox, y_step))

    # Dark PZ ink outline
    cdraw.line(pts, fill=(14, 16, 14, 255), width=22 * S, joint="curve")
    # Dark rubber body
    cdraw.line(pts, fill=(38, 40, 38, 255), width=17 * S, joint="curve")
    # Left-side specular highlight ridge (fixed top-left PZ lighting)
    hi_pts = [(x - 3 * S, y) for (x, y) in pts]
    cdraw.line(hi_pts, fill=(96, 100, 94, 200), width=5 * S, joint="curve")
    # Right-side deep shadow edge
    sh_pts = [(x + 4 * S, y) for (x, y) in pts]
    cdraw.line(sh_pts, fill=(20, 22, 20, 220), width=4 * S, joint="curve")

    cable_down = cable.resize((cw, ch), Image.Resampling.LANCZOS)
    # Feather top 6px so it blends smoothly right under the wooden frame edge
    cpx = cable_down.load()
    for y in range(6):
        factor = y / 6.0
        for x in range(cw):
            r, g, b, a = cpx[x, y]
            cpx[x, y] = (r, g, b, int(a * factor))

    out.alpha_composite(cable_down, (366 - cw // 2, 850))
    return out
