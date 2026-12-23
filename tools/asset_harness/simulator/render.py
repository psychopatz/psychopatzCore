"""Pillow renderer for the device simulator."""

from __future__ import annotations

from collections import OrderedDict
from functools import lru_cache
from pathlib import Path
from typing import Any

from PIL import Image, ImageDraw, ImageFont

from ..core.modular import render_modular
from .catalog import DeviceSpec, Rect, normalize_variant
from .model import RadioSimulator
from .radio_ui import OS_ICONS_PATH, RADIO_UI_PATH, paste_cover, paste_os_icon, paste_scaled


_MODULAR_BASE_CACHE_LIMIT = 16
_MODULAR_BASE_CACHE: OrderedDict[
    tuple[str, int, str, tuple[tuple[str, str], ...], tuple[str, ...]],
    tuple[Image.Image, dict[str, Any]],
] = OrderedDict()


def _cached_modular_base(
    project_path: Path,
    project: dict[str, Any],
    *,
    variant: str,
    states: dict[str, str],
    hidden_components: frozenset[str],
) -> tuple[Image.Image, dict[str, Any]]:
    """Return a copy of a cached modular composite before dynamic LCD/debug art.

    Modular component images are native-resolution full-canvas PNGs.  Reading
    and alpha-compositing all of them for every pointer event made the GUI
    visibly stall.  The project is immutable while the simulator is open, so
    the selected component state tuple is a sufficient bounded cache key.
    """

    state_key = tuple(sorted((str(key), str(value)) for key, value in states.items()))
    hidden_key = tuple(sorted(hidden_components))
    key = (str(project_path), id(project), str(variant), state_key, hidden_key)
    cached = _MODULAR_BASE_CACHE.get(key)
    if cached is not None:
        _MODULAR_BASE_CACHE.move_to_end(key)
        return cached[0].copy(), cached[1]

    image, metadata = render_modular(
        project_path,
        project,
        variant=variant,
        states=states,
        hidden_components=hidden_key,
    )
    _MODULAR_BASE_CACHE[key] = (image.copy(), metadata)
    _MODULAR_BASE_CACHE.move_to_end(key)
    while len(_MODULAR_BASE_CACHE) > _MODULAR_BASE_CACHE_LIMIT:
        _MODULAR_BASE_CACHE.popitem(last=False)
    return image, metadata


def _font(size: int, *, bold: bool = False) -> ImageFont.ImageFont:
    candidates = (
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    )
    for candidate in candidates:
        path = Path(candidate)
        if path.is_file():
            return ImageFont.truetype(str(path), size=size)
    return ImageFont.load_default()


@lru_cache(maxsize=32)
def _source_image(path_string: str) -> Image.Image:
    with Image.open(path_string) as source:
        return source.convert("RGBA")


@lru_cache(maxsize=8)
def _checkerboard(size: tuple[int, int], square: int = 18) -> Image.Image:
    width, height = size
    image = Image.new("RGBA", size, (34, 40, 47, 255))
    draw = ImageDraw.Draw(image)
    for y in range(0, height, square):
        for x in range(0, width, square):
            if ((x // square) + (y // square)) % 2:
                draw.rectangle((x, y, x + square - 1, y + square - 1), fill=(46, 54, 63, 255))
    return image


def _rect_scale(rect: Rect, scale: float) -> tuple[int, int, int, int]:
    return tuple(int(round(value * scale)) for value in rect)  # type: ignore[return-value]


def _draw_screen(
    canvas: Image.Image,
    simulator: RadioSimulator,
    content_rect: Rect,
    screen_sprite: str,
) -> None:
    """Render dynamic LCD content inside the bezel already present in device art.

    The staged device PNGs already contain their physical LCD bezel.  The
    shared ``radioUI.png`` atlas therefore supplies only the screen-surface
    texture and the menu/icon sprites; pasting a second atlas bezel here makes
    worn variants look visibly doubled and offset.
    """

    draw = ImageDraw.Draw(canvas, "RGBA")
    cx, cy, cwidth, cheight = content_rect
    # Fill only the measured inner screen surface.  The source artwork keeps
    # ownership of its bezel, screws, bevels, and surrounding shell.
    draw.rectangle((cx, cy, cx + cwidth - 1, cy + cheight - 1), fill=(12, 29, 19, 255))
    used_atlas = paste_cover(canvas, screen_sprite, content_rect)
    if not used_atlas:
        draw.rounded_rectangle(
            (cx, cy, cx + cwidth, cy + cheight),
            radius=12,
            fill=(12, 29, 19, 255),
            outline=(49, 92, 59, 255),
            width=4,
        )
        draw.rectangle((cx + 14, cy + 12, cx + cwidth - 12, cy + cheight - 12), fill=(17, 42, 26, 255))

    if not simulator.state.powered:
        if used_atlas:
            shade = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
            shade_draw = ImageDraw.Draw(shade, "RGBA")
            shade_draw.rectangle((cx, cy, cx + cwidth - 1, cy + cheight - 1), fill=(0, 0, 0, 112))
            canvas.alpha_composite(shade)
        draw.text((cx + 5, cy + cheight // 2 - 16), "POWER OFF", font=_font(24, bold=True), fill=(121, 164, 123, 255))
        draw.text((cx + 5, cy + cheight // 2 + 18), "Press Power", font=_font(16), fill=(87, 121, 92, 255))
        return

    lines = simulator.screen_lines()
    line_height = max(18, min(30, int(cheight / max(4, len(lines) + 1))))
    text_font = _font(max(14, min(24, line_height - 4)), bold=False)
    bold_font = _font(max(14, min(24, line_height - 4)), bold=True)
    text_y = cy + 4
    for index, line in enumerate(lines):
        if index >= 2:
            row_rect = (cx + 2, text_y - 4, max(1, cwidth - 4), line_height + 5)
            paste_scaled(canvas, "row_selected" if index - 2 == simulator.state.menu_index else "row_idle", row_rect)
            icon_name = _menu_icon(simulator, index - 2)
            if icon_name:
                icon_size = max(12, line_height - 4)
                paste_scaled(canvas, icon_name, (cx + 8, text_y + 1, icon_size, icon_size))
        color = (166, 222, 159, 255) if index == 0 else (127, 185, 130, 255)
        text_x = cx + 5 if index < 2 else cx + 5 + line_height
        draw.text((text_x, text_y), line[:24], font=bold_font if index == 0 else text_font, fill=color)
        text_y += line_height
    signal_width = max(1, int(max(1, cwidth - 30) * (0.25 if simulator.state.signal == "none" else 0.6 if simulator.state.signal == "search" else 0.95)))
    draw.rectangle((cx + 5, cy + cheight - 12, cx + 5 + signal_width, cy + cheight - 6), fill=(106, 176, 112, 255))
    signal_icon = "signal_low" if simulator.state.signal == "none" else "signal_medium" if simulator.state.signal == "search" else "signal_full"
    paste_scaled(canvas, signal_icon, (cx + cwidth - 25, cy + 2, 20, 19))
    scanlines = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    scanline_draw = ImageDraw.Draw(scanlines, "RGBA")
    for scan_y in range(cy + 2, cy + cheight - 2, 12):
        scanline_draw.line((cx + 2, scan_y, cx + cwidth - 2, scan_y), fill=(75, 123, 82, 35), width=1)
    canvas.alpha_composite(scanlines)


def _ui_font(scale: float, *, size_override: int | None = None, bold: bool = False) -> ImageFont.ImageFont:
    """Approximate Project Zomboid UIFont.Tiny (<1.25 scale) vs UIFont.Small/Medium."""

    size = size_override if size_override is not None else (11 if scale < 1.25 else 14)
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


def _draw_screen_lua_parity(
    canvas: Image.Image,
    simulator: RadioSimulator,
    content_rect: Rect,
    scale: float,
) -> None:
    """Render dynamic LCD content in scaled pixel space matching Lua Radio OS 1-to-1.

    Mirrors PsychopatzRadioOSWindow_Renderer.lua, Layout.lua, Pages.lua, and
    Contacts.lua:
    - Safe-area inset clear of the baked inner LCD bezel shadow.
    - Top header bar with procedural signal strength bars and divider rule.
    - Crisp list rows with left accent bar, border, vertically centered OS icons,
      and selection chevron.
    - Bottom footer strip with status text and active link indicator.
    """

    sx, sy, sw, sh = content_rect
    if sw <= 0 or sh <= 0:
        return

    screen_layer = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    draw = ImageDraw.Draw(screen_layer, "RGBA")
    font = _ui_font(scale)
    font_height = 10 if scale < 1.25 else 14
    color = (166, 255, 166, 255)  # r=0.65, g=1.0, b=0.65
    muted = (int(166 * 0.72), int(255 * 0.72), int(166 * 0.72), 255)
    dim = (int(166 * 0.68), int(255 * 0.68), int(166 * 0.68), 255)

    pad_x = max(8, int(sw * 0.055))
    pad_y = max(6, int(sh * 0.065))
    inner_w = max(1, sw - pad_x * 2)
    inner_h = max(1, sh - pad_y * 2)
    footer_h = (font_height + 4) if inner_h >= font_height * 5 else 0

    def text_width(value: str) -> int:
        bbox = draw.textbbox((0, 0), value, font=font)
        return max(1, int(bbox[2] - bbox[0]))

    view = simulator.screen_view(scale=scale)
    if not view["powered"]:
        # Dead, unlit 1993 LCD: darkened glass with zero glowing text.
        draw.rectangle((0, 0, sw - 1, sh - 1), fill=(3, 8, 4, int(255 * 0.52)))
        canvas.alpha_composite(screen_layer, (sx, sy))
        return

    # Header bar + Battery meter + 4-bar Signal (mirrors Window:drawScreenHeader)
    header_h = font_height + 5
    icon_h = max(6, font_height - 1)
    right_edge = pad_x + inner_w

    # Battery meter
    bat_w = 14
    cap_w = 2
    bat_h = max(6, min(icon_h, 8))
    bat_x = right_edge - bat_w - cap_w
    bat_y = pad_y + 1 + max(0, (icon_h - bat_h) // 2)
    draw.rectangle((bat_x, bat_y, bat_x + bat_w - 1, bat_y + bat_h - 1), outline=(166, 255, 166, int(255 * 0.78)), width=1)
    draw.rectangle((bat_x + bat_w, bat_y + 2, bat_x + bat_w + cap_w - 1, bat_y + bat_h - 3), fill=(166, 255, 166, int(255 * 0.78)))
    bat_ratio = max(0.0, min(1.0, simulator.state.battery / 100.0))
    bat_fill = int(round((bat_w - 4) * bat_ratio))
    if bat_fill > 0:
        draw.rectangle((bat_x + 2, bat_y + 2, bat_x + 2 + bat_fill - 1, bat_y + bat_h - 3), fill=(166, 255, 166, int(255 * 0.92)))
    bat_total_w = bat_w + cap_w + 5

    # Signal bars
    bars = 4
    bar_w = 2
    bar_gap = 2
    total_bars_w = bars * bar_w + (bars - 1) * bar_gap
    bars_start_x = right_edge - bat_total_w - total_bars_w
    lit = 4 if simulator.state.signal == "found" else 3 if view.get("active") else 1
    for idx in range(1, bars + 1):
        bh = max(2, int(icon_h * (0.30 + 0.70 * (idx / bars))))
        bx = bars_start_x + (idx - 1) * (bar_w + bar_gap)
        by = pad_y + 1 + icon_h - bh
        alpha = int(255 * (0.92 if idx <= lit else 0.22))
        draw.rectangle((bx, by, bx + bar_w - 1, by + bh - 1), fill=(166, 255, 166, alpha))

    header_title = "RADIO" if view["page"] == "home" else str(view.get("title") or "RADIO").upper()
    draw.text((pad_x, pad_y), header_title, font=font, fill=color)
    header_bottom_y = pad_y + header_h - 2
    draw.rectangle((pad_x, header_bottom_y, pad_x + inner_w - 1, header_bottom_y), fill=(166, 255, 166, int(255 * 0.35)))

    # Home = 1993 Monochrome Dot-Matrix Radio Faceplate + Bottom Mode Strip
    if view["page"] == "home":
        tab_h = max(font_height + 5, 15)
        tab_y = sh - pad_y - tab_h
        body_top = pad_y + header_h + 2
        body_h = max(24, tab_y - body_top - 3)
        freq_y = body_top + max(1, int(body_h * 0.08))
        freq_h = max(16, int(body_h * 0.42))
        vol_y = body_top + max(freq_h + 10, int(body_h * 0.68))

        freq_font = _ui_font(scale, size_override=15 if inner_w >= 150 else 12, bold=True)
        freq_text = f"{simulator.state.frequency_khz / 1000.0:.1f} MHz"
        freq_bbox = draw.textbbox((0, 0), freq_text, font=freq_font)
        freq_w = max(1, int(freq_bbox[2] - freq_bbox[0]))
        freq_x = pad_x + max(4, (inner_w - freq_w) // 2)
        draw.text((freq_x, freq_y), freq_text, font=freq_font, fill=color)

        preset_label = "MANUAL CH"
        preset_w = min(inner_w, text_width(preset_label))
        preset_y = freq_y + max(font_height + 4, freq_h - font_height)
        draw.text((pad_x + (inner_w - preset_w) // 2, preset_y), preset_label, font=font, fill=muted)

        vol_w = int(inner_w * 0.66)
        draw.text((pad_x, vol_y), "VOL", font=font, fill=muted)
        bar_x = pad_x + 24
        bar_w = max(16, vol_w - 28)
        bar_h = 5
        bar_y = vol_y + max(1, (font_height - bar_h) // 2)
        draw.rectangle((bar_x, bar_y, bar_x + bar_w - 1, bar_y + bar_h - 1), outline=(166, 255, 166, int(255 * 0.45)), width=1)
        vol_fill = int(round((bar_w - 2) * (simulator.state.volume / 10.0)))
        if vol_fill > 0:
            draw.rectangle((bar_x + 1, bar_y + 1, bar_x + 1 + vol_fill - 1, bar_y + bar_h - 2), fill=(166, 255, 166, int(255 * 0.88)))
        mic_label = "MIC:OFF" if simulator.state.mic_muted else "MIC:ON"
        mic_w = text_width(mic_label)
        draw.text((pad_x + inner_w - mic_w, vol_y), mic_label, font=font, fill=muted if simulator.state.mic_muted else color)

        rows = view.get("rows") or []
        count = len(rows)
        if count > 0 and inner_w >= 4 and tab_h >= 1:
            gap = 3
            tab_w = max(1, (inner_w - gap * (count - 1)) // count)
            for idx, entry in enumerate(rows):
                tx = pad_x + idx * (tab_w + gap)
                tw = (pad_x + inner_w - tx) if idx == count - 1 else tab_w
                if tw < 1:
                    continue
                is_selected = bool(entry.get("selected"))
                if is_selected:
                    draw.rectangle(
                        (tx, tab_y, tx + tw - 1, tab_y + tab_h - 1),
                        fill=(int(166 * 0.5), int(255 * 0.6), int(166 * 0.5), int(255 * 0.28)),
                        outline=(166, 255, 166, int(255 * 0.80)),
                        width=1,
                    )
                else:
                    draw.rectangle((tx, tab_y, tx + tw - 1, tab_y + tab_h - 1), outline=(166, 255, 166, int(255 * 0.25)), width=1)
                raw_label = str(entry.get("label") or "").upper()
                tab_label = "OPT" if raw_label == "SETTINGS" else raw_label[:8]
                lw = min(max(0, tw - 4), text_width(tab_label))
                draw.text((tx + (tw - lw) // 2, tab_y + (tab_h - font_height) // 2), tab_label, font=font, fill=color if is_selected else muted)

        canvas.alpha_composite(screen_layer, (sx, sy))
        return

    # List layout (mirrors Window:screenListLayout + drawListRow)
    rows = view.get("rows") or []
    start_y = pad_y + header_h
    bottom_y = sh - pad_y - footer_h
    gap = max(2, int(3 * scale))
    available = max(1, bottom_y - start_y)
    min_row_h = font_height + 5
    desired_rows = max(1, int(view.get("preferred_rows") or 3))
    ideal_row_h = max(min_row_h, min(font_height + 11, int((available - gap * (desired_rows - 1)) / desired_rows)))
    row_stride = ideal_row_h + gap
    max_rows = max(1, int((available + gap) / max(1, row_stride)))
    target_rows = min(desired_rows, max_rows)
    visible = min(len(rows), target_rows)
    selected_idx = int(view.get("selected_index") or 0)
    first = (selected_idx // visible) * visible if visible > 0 else 0
    row_w = inner_w
    row_h = max(1, row_stride - gap)

    for offset in range(visible):
        entry = rows[first + offset]
        ry = start_y + offset * row_stride
        rx = pad_x
        is_selected = bool(entry.get("selected"))
        row_color = color if is_selected else dim
        if is_selected:
            draw.rectangle(
                (rx, ry, rx + row_w - 1, ry + row_h - 1),
                fill=(int(166 * 0.45), int(255 * 0.55), int(166 * 0.45), int(255 * 0.24)),
                outline=(166, 255, 166, int(255 * 0.55)),
                width=1,
            )
            draw.rectangle((rx, ry, rx + 2, ry + row_h - 1), fill=(166, 255, 166, int(255 * 0.95)))
        else:
            draw.rectangle((rx, ry, rx + row_w - 1, ry + row_h - 1), fill=(5, 15, 8, int(255 * 0.10)))

        content_x = rx + 6
        icon_name = entry.get("icon")
        if icon_name:
            icon_size = max(10, min(row_h - 4, 16))
            icon_y = ry + (row_h - icon_size) // 2
            paste_os_icon(
                screen_layer,
                str(icon_name),
                (content_x, icon_y, icon_size, icon_size),
                alpha=0.98 if is_selected else 0.72,
            )
            content_x += icon_size + 5
        text_y = ry + (row_h - font_height) // 2
        draw.text((content_x, text_y), str(entry.get("label") or ""), font=font, fill=row_color)
        if is_selected:
            draw.text((rx + row_w - 9, text_y), ">", font=font, fill=(166, 255, 166, int(255 * 0.90)))

    # Bottom footer strip (mirrors Window:drawStatusWidget)
    if footer_h > 0:
        footer_y = sh - pad_y - footer_h
        draw.rectangle((pad_x, footer_y, pad_x + inner_w - 1, footer_y), fill=(166, 255, 166, int(255 * 0.28)))
        footer_text = str(view.get("subtitle") or "RADIO READY").upper()
        text_y = footer_y + 3
        draw.text((pad_x, text_y), footer_text, font=font, fill=muted)
        dot_size = 5
        dot_color = (115, 255, 140, 235) if view.get("active") else (89, 115, 89, 235)
        dot_x = pad_x + inner_w - dot_size
        dot_y = text_y + max(0, (font_height - dot_size) // 2)
        draw.rectangle((dot_x, dot_y, dot_x + dot_size - 1, dot_y + dot_size - 1), fill=dot_color)

    canvas.alpha_composite(screen_layer, (sx, sy))


def render_device(simulator: RadioSimulator, *, zoom: float = 0.5, debug: bool = False) -> tuple[Image.Image, dict[str, Any]]:
    """Render one device and return image plus hit-test metadata."""

    if simulator.project is not None and simulator.project_path is not None:
        variant = "pristine" if normalize_variant(simulator.state.variant) == "clean" else "worn"
        image, modular_metadata = _cached_modular_base(
            simulator.project_path,
            simulator.project,
            variant=variant,
            states=simulator.modular_state_selection(),
            hidden_components=simulator.modular_hidden_components(),
        )
        geometry = simulator.geometry
        scale = max(0.2, min(2.0, float(zoom)))
        size = (max(1, int(round(image.width * scale))), max(1, int(round(image.height * scale))))
        image = image.resize(size, Image.Resampling.LANCZOS)
        scaled_lcd = _rect_scale(geometry.lcd_rect, scale)
        scaled_content = _rect_scale(geometry.screen_content_rect, scale)
        _draw_screen_lua_parity(image, simulator, scaled_content, scale)
        if debug:
            draw = ImageDraw.Draw(image, "RGBA")
            ax, ay, aw, ah = scaled_lcd
            cx, cy, cw, ch = scaled_content
            draw.rectangle((ax, ay, ax + aw - 1, ay + ah - 1), outline=(255, 176, 64, 225), width=2)
            draw.rectangle((cx, cy, cx + cw - 1, cy + ch - 1), outline=(88, 190, 255, 225), width=2)
            for control in geometry.controls:
                left, top, width, height = _rect_scale(control.rect, scale)
                color = (255, 176, 64, 235) if control.id in simulator.state.pressed_controls else (88, 220, 145, 220)
                draw.rounded_rectangle(
                    (left, top, left + width - 1, top + height - 1),
                    radius=max(3, int(round(8 * scale))),
                    outline=color,
                    width=2,
                )
                draw.text((left + 2, top + 2), control.id, font=_font(max(9, int(round(16 * scale))), bold=True), fill=color)
        controls = []
        for control in geometry.controls:
            left, top, width, height = _rect_scale(control.rect, scale)
            controls.append({"id": control.id, "label": control.label, "action": control.action, "rect": [left, top, width, height], "kind": control.kind, "detents": control.detents or None, "pressed": control.id in simulator.state.pressed_controls})
        metadata = {
            **modular_metadata,
            "device_id": simulator.device.id,
            "full_type": simulator.device.full_type,
            "family": simulator.device.family,
            "variant": normalize_variant(simulator.state.variant),
            "variant_art_status": "modular_project_preview",
            "variant_is_authored": True,
            "source": str(simulator.device.asset_path),
            "image_size": list(image.size),
            "source_size": [simulator.device.source_width, simulator.device.source_height],
            "source_offset": [0, 0],
            "source_seam_guard_left": 0,
            "ui_atlas": str(OS_ICONS_PATH if OS_ICONS_PATH.is_file() else RADIO_UI_PATH),
            "ui_atlas_exists": OS_ICONS_PATH.is_file() or RADIO_UI_PATH.is_file(),
            "screen_sprite": geometry.screen_sprite,
            "controls": controls,
            "lcd_rect": list(scaled_lcd),
            "screen_content_rect": list(scaled_content),
        }
        return image, metadata

    spec = simulator.device
    variant = normalize_variant(simulator.state.variant)
    geometry = spec.geometry_for(variant)
    if not spec.asset_exists:
        raise FileNotFoundError(f"device artwork is missing: {spec.asset_path}")
    source = _source_image(str(spec.asset_path))
    crop_left, crop_top, crop_width, crop_height = spec.variant_crop(variant)
    crop = source.crop((
        crop_left,
        crop_top,
        min(source.width, crop_left + crop_width),
        min(source.height, crop_top + crop_height),
    ))
    crop = crop.convert("RGBA")
    clip_left = spec.clip_left_for(variant)
    if clip_left:
        # A single staged sheet contains one known cross-half bleed on the
        # worn Ham makeshift radio.  Clear only that seam strip in the
        # simulator; the source PNG remains untouched and authoritative.
        alpha = crop.getchannel("A")
        alpha.paste(0, (0, 0, min(clip_left, crop.width), crop.height))
        crop.putalpha(alpha)
    alpha_bounds = crop.getchannel("A").getbbox()
    if alpha_bounds is None:
        raise ValueError(f"device artwork contains no visible pixels: {spec.asset_path}")
    margin = 8
    trim_left = max(0, alpha_bounds[0] - margin)
    trim_top = max(0, alpha_bounds[1] - margin)
    trim_right = min(crop.width, alpha_bounds[2] + margin)
    trim_bottom = min(crop.height, alpha_bounds[3] + margin)
    crop = crop.crop((trim_left, trim_top, trim_right, trim_bottom))
    lcd_rect = (
        geometry.lcd_rect[0] - trim_left,
        geometry.lcd_rect[1] - trim_top,
        geometry.lcd_rect[2],
        geometry.lcd_rect[3],
    )
    screen_content_rect = (
        geometry.screen_content_rect[0] - trim_left,
        geometry.screen_content_rect[1] - trim_top,
        geometry.screen_content_rect[2],
        geometry.screen_content_rect[3],
    )
    control_specs = tuple(
        (
            control.id,
            control.label,
            control.action,
            (control.rect[0] - trim_left, control.rect[1] - trim_top, control.rect[2], control.rect[3]),
            control.kind,
            control.detents,
        )
        for control in geometry.controls
    )
    _draw_screen(crop, simulator, screen_content_rect, geometry.screen_sprite)
    if debug:
        debug_draw = ImageDraw.Draw(crop, "RGBA")
        lx, ly, lw, lh = lcd_rect
        cx, cy, cw, ch = screen_content_rect
        debug_draw.rectangle((lx, ly, lx + lw, ly + lh), outline=(255, 176, 64, 225), width=3)
        debug_draw.rectangle((cx, cy, cx + cw, cy + ch), outline=(88, 190, 255, 225), width=3)
        debug_draw.text((lx + 4, ly + 4), "lcd", font=_font(14, bold=True), fill=(255, 220, 150, 235))
        debug_draw.text((cx + 4, cy + 4), "content", font=_font(14, bold=True), fill=(175, 230, 255, 235))
    scale = max(0.2, min(2.0, float(zoom)))
    size = (max(1, int(round(crop.width * scale))), max(1, int(round(crop.height * scale))))
    image = crop.resize(size, Image.Resampling.LANCZOS)
    control_metadata = []
    for control_id, control_label, control_action, control_rect, control_kind, control_detents in control_specs:
        left, top, width, height = _rect_scale(control_rect, scale)
        control_metadata.append({
            "id": control_id,
            "label": control_label,
            "action": control_action,
            "rect": [left, top, width, height],
            "kind": control_kind,
            "detents": control_detents or None,
            "pressed": control_id in simulator.state.pressed_controls,
        })
        if debug:
            draw = ImageDraw.Draw(image, "RGBA")
            draw.rounded_rectangle((left, top, left + width, top + height), radius=max(4, int(8 * scale)), outline=(88, 220, 145, 220), width=max(1, int(3 * scale)))
            draw.text((left + 4, top + 4), control_id, font=_font(max(10, int(16 * scale)), bold=True), fill=(190, 255, 210, 235))
    metadata = {
        "device_id": spec.id,
        "full_type": spec.full_type,
        "family": spec.family,
        "variant": variant,
        "variant_art_status": "blocked_source_alias" if spec.source_layout == "single_canvas" else "review_required_sheet_proposal",
        "variant_is_authored": False,
        "source": str(spec.asset_path),
        "image_size": list(image.size),
        "source_size": [crop.width, crop.height],
        "source_offset": [trim_left, trim_top],
        "source_seam_guard_left": clip_left,
        "ui_atlas": str(RADIO_UI_PATH),
        "ui_atlas_exists": RADIO_UI_PATH.is_file(),
        "screen_sprite": geometry.screen_sprite,
        "controls": control_metadata,
        "lcd_rect": list(_rect_scale(lcd_rect, scale)),
        "screen_content_rect": list(_rect_scale(screen_content_rect, scale)),
    }
    return image, metadata


def compose_canvas(image: Image.Image, size: tuple[int, int]) -> Image.Image:
    """Place the transparent device image on a readable checkerboard."""

    canvas = _checkerboard(size).copy()
    left = max(0, (size[0] - image.width) // 2)
    top = max(0, (size[1] - image.height) // 2)
    if image.width <= size[0] and image.height <= size[1]:
        canvas.alpha_composite(image, (left, top))
        return canvas
    origin_x = (size[0] - image.width) // 2
    origin_y = (size[1] - image.height) // 2
    source_left = max(0, -origin_x)
    source_top = max(0, -origin_y)
    source_right = min(image.width, size[0] - origin_x)
    source_bottom = min(image.height, size[1] - origin_y)
    if source_right > source_left and source_bottom > source_top:
        visible = image.crop((source_left, source_top, source_right, source_bottom))
        canvas.alpha_composite(visible, (max(0, origin_x), max(0, origin_y)))
    return canvas
