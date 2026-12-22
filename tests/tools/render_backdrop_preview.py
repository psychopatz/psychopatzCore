#!/usr/bin/env python3
"""Offline visual preview harness for PsychopatzConversationBackdrop.

Extracts REAL Project Zomboid Build 42 sprites (with exact ox/oy/w/h/ow/oh)
from Tiles2x.pack & Tiles2x.floor.pack, executes the REAL Lua modules
(PsychopatzConversationBackdrop_Sampler.lua + PsychopatzConversationBackdrop.lua)
under lua5.1, renders every drawRect / drawTextureScaled / drawTextureAllPoint
call with Pillow onto a 2x2 contact sheet PNG, and prints per-scenario stats.
"""
import json
import os
import struct
import subprocess
import sys
import tempfile
from io import BytesIO
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = Path(__file__).resolve().parents[2]
PZ_PACK_DIR = Path("/home/psychopatz/.steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid/media/texturepacks")
OUT_PNG = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/tmp/backdrop_preview.png")


def read_str(f):
    n = struct.unpack("<i", f.read(4))[0]
    return f.read(n).decode("utf-8", "replace")


def extract_pz_sprites(pack_path, wanted_prefixes_or_names):
    """Extract matching sprites (image + metadata) from a PZPK v1 .pack file."""
    found = {}
    want_set = set(wanted_prefixes_or_names)
    with open(pack_path, "rb") as f:
        if f.read(4) != b"PZPK":
            raise RuntimeError(f"Unexpected header in {pack_path}")
        _ver, num_pages = struct.unpack("<ii", f.read(8))
        for _ in range(num_pages):
            _pname = read_str(f)
            num_entries, _mask = struct.unpack("<ii", f.read(8))
            page_hits = []
            for _ in range(num_entries):
                name = read_str(f)
                x, y, w, h, ox, oy, ow, oh = struct.unpack("<8i", f.read(32))
                if name in want_set or any(name.startswith(p) for p in want_set if p.endswith("*")):
                    page_hits.append((name, x, y, w, h, ox, oy, ow, oh))
            # Check exact or wildcard matches
            exact_hits = [e for e in page_hits if e[0] in want_set]
            # Wait: handle exact dict of prefix -> limit
            png_len = struct.unpack("<i", f.read(4))[0]
            if exact_hits:
                png_bytes = f.read(png_len)
                page_img = Image.open(BytesIO(png_bytes)).convert("RGBA")
                for name, x, y, w, h, ox, oy, ow, oh in exact_hits:
                    crop = page_img.crop((x, y, x + w, y + h))
                    found[name] = {"img": crop, "w": w, "h": h, "ox": ox, "oy": oy, "ow": ow, "oh": oh}
            else:
                f.seek(png_len, 1)
            if len(found) >= len(want_set):
                break
    return found


def find_first_matching(pack_path, prefixes):
    """Find the first real sprite name matching each prefix."""
    matches = {p: None for p in prefixes}
    with open(pack_path, "rb") as f:
        assert f.read(4) == b"PZPK"
        _ver, num_pages = struct.unpack("<ii", f.read(8))
        for _ in range(num_pages):
            _pname = read_str(f)
            num_entries, _mask = struct.unpack("<ii", f.read(8))
            hits = []
            for _ in range(num_entries):
                name = read_str(f)
                x, y, w, h, ox, oy, ow, oh = struct.unpack("<8i", f.read(32))
                for p in prefixes:
                    if matches[p] is None and name.startswith(p) and w >= 16 and h >= 24:
                        hits.append((p, name, x, y, w, h, ox, oy, ow, oh))
            png_len = struct.unpack("<i", f.read(4))[0]
            if hits:
                page_img = Image.open(BytesIO(f.read(png_len))).convert("RGBA")
                for p, name, x, y, w, h, ox, oy, ow, oh in hits:
                    if matches[p] is None:
                        matches[p] = {
                            "name": name,
                            "img": page_img.crop((x, y, x + w, y + h)),
                            "w": w, "h": h, "ox": ox, "oy": oy, "ow": ow, "oh": oh,
                        }
            else:
                f.seek(png_len, 1)
            if all(v is not None for v in matches.values()):
                break
    return matches


def tint_image(img, r, g, b, a):
    if r >= 0.999 and g >= 0.999 and b >= 0.999 and a >= 0.999:
        return img
    rgba = img.split()
    cr = rgba[0].point(lambda p: int(p * max(0.0, min(1.0, r))))
    cg = rgba[1].point(lambda p: int(p * max(0.0, min(1.0, g))))
    cb = rgba[2].point(lambda p: int(p * max(0.0, min(1.0, b))))
    ca = rgba[3].point(lambda p: int(p * max(0.0, min(1.0, a))))
    return Image.merge("RGBA", (cr, cg, cb, ca))


def find_persp_coeffs(dst_pts, src_pts):
    """Solve 8-coefficient perspective transform mapping dst -> src for Pillow."""
    # Solve linear system via Gaussian elimination (no numpy needed).
    matrix = []
    rhs = []
    for (xd, yd), (xs, ys) in zip(dst_pts, src_pts):
        matrix.append([xd, yd, 1, 0, 0, 0, -xs * xd, -xs * yd])
        rhs.append(xs)
        matrix.append([0, 0, 0, xd, yd, 1, -ys * xd, -ys * yd])
        rhs.append(ys)
    n = 8
    aug = [matrix[i] + [rhs[i]] for i in range(n)]
    for col in range(n):
        piv = max(range(col, n), key=lambda r: abs(aug[r][col]))
        aug[col], aug[piv] = aug[piv], aug[col]
        if abs(aug[col][col]) < 1e-12:
            return None
        div = aug[col][col]
        for j in range(col, n + 1):
            aug[col][j] /= div
        for r in range(n):
            if r != col:
                fac = aug[r][col]
                for j in range(col, n + 1):
                    aug[r][j] -= fac * aug[col][j]
    return [aug[i][n] for i in range(n)]


def affine_tri(canvas, tinted, s_pts, d_pts):
    """Exact 2-triangle affine warp matching Project Zomboid OpenGL SpriteRenderer.render."""
    (x0, y0), (x1, y1), (x2, y2) = d_pts
    (u0, v0), (u1, v1), (u2, v2) = s_pts
    det = (x0 - x2) * (y1 - y2) - (x1 - x2) * (y0 - y2)
    if abs(det) < 1e-6:
        return
    a = ((u0 - u2) * (y1 - y2) - (u1 - u2) * (y0 - y2)) / det
    b = ((x0 - x2) * (u1 - u2) - (x1 - x2) * (u0 - u2)) / det
    c = u2 - a * x2 - b * y2
    d = ((v0 - v2) * (y1 - y2) - (v1 - v2) * (y0 - y2)) / det
    e = ((x0 - x2) * (v1 - v2) - (x1 - x2) * (v0 - v2)) / det
    f_ = v2 - d * x2 - e * y2
    cw, ch = canvas.size
    mnx, mny = max(0, int(min(x0, x1, x2))), max(0, int(min(y0, y1, y2)))
    mxx, mxy = min(cw, int(max(x0, x1, x2)) + 2), min(ch, int(max(y0, y1, y2)) + 2)
    bw, bh = mxx - mnx, mxy - mny
    if bw <= 0 or bh <= 0:
        return
    warped = tinted.transform(
        (bw, bh), Image.AFFINE,
        (a, b, c + a * mnx + b * mny, d, e, f_ + d * mnx + e * mny),
        resample=Image.BILINEAR,
    )
    mask = Image.new("L", (bw, bh), 0)
    ImageDraw.Draw(mask).polygon([(x0 - mnx, y0 - mny), (x1 - mnx, y1 - mny), (x2 - mnx, y2 - mny)], fill=255)
    layer = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    layer.paste(warped, (0, 0), mask)
    canvas.alpha_composite(layer, (mnx, mny))


def draw_quad(canvas, tex_img, x1, y1, x2, y2, x3, y3, x4, y4, r, g, b, a):
    if a <= 0.004:
        return
    tw, th = tex_img.size
    tinted = tint_image(tex_img, r, g, b, a)
    affine_tri(canvas, tinted, [(0, 0), (tw, 0), (tw, th)], [(x1, y1), (x2, y2), (x3, y3)])
    affine_tri(canvas, tinted, [(0, 0), (tw, th), (0, th)], [(x1, y1), (x3, y3), (x4, y4)])


def render_calls_to_image(w, h, calls, sprite_map, draw_actors=True, fg_calls=None):
    canvas = Image.new("RGBA", (w, h), (10, 12, 16, 255))
    clip_rect = None

    def apply_layer(layer):
        nonlocal canvas
        if clip_rect is None:
            canvas = Image.alpha_composite(canvas, layer)
            return
        cx, cy, cw, ch = clip_rect
        x0, y0 = max(0, cx), max(0, cy)
        x1, y1 = min(w, cx + max(0, cw)), min(h, cy + max(0, ch))
        if x1 <= x0 or y1 <= y0:
            return
        cropped = layer.crop((x0, y0, x1, y1))
        region = canvas.crop((x0, y0, x1, y1))
        canvas.paste(Image.alpha_composite(region, cropped), (x0, y0))

    def draw_call_list(call_list):
        nonlocal clip_rect
        for c in call_list:
            kind = c["k"]
            if kind == "stencil":
                clip_rect = (int(c["x"]), int(c["y"]), max(0, int(c["w"])), max(0, int(c["h"])))
            elif kind == "clear":
                clip_rect = None
            elif kind == "rect":
                rx, ry, rw, rh = int(c["x"]), int(c["y"]), max(1, int(c["w"])), max(1, int(c["h"]))
                col = (int(max(0, min(1, c["r"])) * 255), int(max(0, min(1, c["g"])) * 255),
                       int(max(0, min(1, c["b"])) * 255), int(max(0, min(1, c["a"])) * 255))
                if col[3] > 0:
                    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
                    ImageDraw.Draw(overlay).rectangle([rx, ry, rx + rw, ry + rh], fill=col)
                    apply_layer(overlay)
            elif kind == "border":
                rx, ry, rw, rh = int(c["x"]), int(c["y"]), max(1, int(c["w"])), max(1, int(c["h"]))
                col = (int(max(0, min(1, c["r"])) * 255), int(max(0, min(1, c["g"])) * 255),
                       int(max(0, min(1, c["b"])) * 255), int(max(0, min(1, c["a"])) * 255))
                if col[3] > 0:
                    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
                    ImageDraw.Draw(overlay).rectangle([rx, ry, rx + rw, ry + rh], outline=col, width=1)
                    apply_layer(overlay)
            elif kind == "tex":
                info = sprite_map.get(c["tex"])
                if not info:
                    continue
                dw, dh = max(1, int(c["w"])), max(1, int(c["h"]))
                resized = info["img"].resize((dw, dh), Image.BILINEAR)
                tinted = tint_image(resized, c["r"], c["g"], c["b"], c["a"])
                layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
                layer.alpha_composite(tinted, (int(c["x"]), int(c["y"])))
                apply_layer(layer)
            elif kind == "quad":
                info = sprite_map.get(c["tex"])
                if not info:
                    continue
                # Simulate live UIElement.DrawTexture taking raw screen coords (subtracting absX/absY to composite into panel view).
                layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
                draw_quad(layer, info["img"],
                          c["x1"] - c.get("ax", 0), c["y1"] - c.get("ay", 0),
                          c["x2"] - c.get("ax", 0), c["y2"] - c.get("ay", 0),
                          c["x3"] - c.get("ax", 0), c["y3"] - c.get("ay", 0),
                          c["x4"] - c.get("ax", 0), c["y4"] - c.get("ay", 0),
                          c["r"], c["g"], c["b"], c["a"])
                apply_layer(layer)

    draw_call_list(calls)
    if draw_actors:
        # Stand-in silhouettes matching SquadStage positions (Hattie, Leonora, Angelique)
        d = ImageDraw.Draw(canvas)
        for cx_frac, is_front, col in [(0.28, True, (110, 125, 95, 220)), (0.50, False, (95, 65, 115, 220)), (0.72, False, (205, 190, 60, 220))]:
            cx = int(w * cx_frac)
            foot_y = int((h - 74) * (0.94 if is_front else 0.82))
            bh = int((h - 74) * (0.78 if is_front else 0.62))
            bw = int(bh * 0.22)
            # Shadow
            d.ellipse([cx - bw, foot_y - 4, cx + bw, foot_y + 4], fill=(0, 0, 0, 110))
            # Body + head stand-in
            d.rectangle([cx - bw // 2, foot_y - bh + bw, cx + bw // 2, foot_y], fill=col)
            d.ellipse([cx - bw // 3, foot_y - bh, cx + bw // 3, foot_y - bh + bw], fill=(215, 190, 165, 225))
    if fg_calls:
        draw_call_list(fg_calls)
    if draw_actors:
        # Nameplate reserve bar drawn above backdrop & foreground props (matches Stage.nameplateLayer)
        d = ImageDraw.Draw(canvas)
        d.rectangle([0, h - 74, w, h], fill=(12, 16, 18, 255))
        d.line([0, h - 74, w, h - 74], fill=(210, 130, 70, 255), width=2)
    return canvas


def main():
    print("Extracting real PZ Build 42 sprites from Tiles2x packs...")
    floor_hits = find_first_matching(PZ_PACK_DIR / "Tiles2x.floor.pack", [
        "floors_exterior_street_01_16",
        "blends_natural_01_0",
        "blends_natural_02_0",
        "blends_street_01_96",
        "blends_street_01_97",
        "floors_exterior_tilesandstone_01_0",
        "floors_interior_tilesandwood_01_0",
    ])
    tile_hits = find_first_matching(PZ_PACK_DIR / "Tiles2x.pack", [
        "walls_commercial_01_1",
        "walls_exterior_house_01_1",
        "walls_interior_house_01_1",
        "fixtures_windows_01_1",
        "fixtures_doors_01_1",
        "fencing_01_8",
        "fencing_01_24",
        "fencing_01_56",
        "lighting_outdoor_01_8",
        "street_decoration_01_0",
        "street_decoration_01_26",
        "street_decoration_01_32",
        "boulders_0",
        "e_americanholly_1_0",
        "e_newgrass_1_0",
        "f_bushes_1_0",
        "f_bushes_2_4",
        "d_plants_1_0",
        "carpentry_01_16",
        "fixtures_counters_01_0",
        "fixtures_stairs_01_0",
        "walls_decoration_01_0",
        "walls_decoration_02_0",
        "walls_decoration_02_1",
        "walls_decoration_02_8",
        "appliances_misc_01_0",
        "industry_01_14",
        "location_restaurant_diner_01_",
        "furniture_seating_outdoor_01_20",
        "trashcontainers_01_16",
        "appliances_cooking_01_0",
        "appliances_cooking_01_24",
        "appliances_cooking_01_69",
        "appliances_refrigeration_01_0",
        "fixtures_counters_01_18",
        "fixtures_doors_fences_01_16",
        "d_trash_1_0",
        "d_trash_1_3",
        "f_flowerbed_1_0",
        "vegetation_ornamental_01_16",
    ])

    sprites = {}
    for k, v in {**floor_hits, **tile_hits}.items():
        if v:
            sprites[v["name"]] = v
            print(f"  {k} -> {v['name']} ({v['w']}x{v['h']} off={v['ox']},{v['oy']} orig={v['ow']}x{v['oh']})")

    meta_json = json.dumps({
        name: {"w": s["w"], "h": s["h"], "ox": s["ox"], "oy": s["oy"], "ow": s["ow"], "oh": s["oh"]}
        for name, s in sprites.items()
    })
    names_json = {k: v["name"] for k, v in {**floor_hits, **tile_hits}.items() if v}

    lua_script = r'''
package.path = "Contents/mods/PsychopatzCore/common/media/lua/client/?.lua;Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path
local meta = META_TABLE
local N = NAME_TABLE

local function makeTex(name)
    local m = meta[name] or { w = 128, h = 256, ox = 0, oy = 0, ow = 128, oh = 256 }
    return {
        _n = name,
        getName = function(s) return s._n end,
        getWidth = function() return m.w end,
        getHeight = function() return m.h end,
        getOffsetX = function() return m.ox end,
        getOffsetY = function() return m.oy end,
        getWidthOrig = function() return m.ow end,
        getHeightOrig = function() return m.oh end,
    }
end

local function makeObj(name, flags, objName)
    local tex = makeTex(name)
    local fs = {}; for _, f in ipairs(flags or {}) do fs[f] = true end
    local props = { has = function(_, f) return fs[f] == true end }
    local sp = {
        getName = function() return name end,
        getProperties = function() return props end,
        getTextureForCurrentFrame = function() return tex end,
    }
    return { getObjectName = function() return objName or "IsoObject" end, getSprite = function() return sp end, getTextureName = function() return name end }
end

local function arr(t) return { size = function() return #t end, get = function(_, i) return t[i+1] end } end
local function makeSq(opts)
    local l = opts.light or { r = 0.85, g = 0.80, b = 0.72 }
    local lo = { getR = function() return l.r end, getG = function() return l.g end, getB = function() return l.b end }
    return {
        getX = function() return opts.x end, getY = function() return opts.y end, getZ = function() return opts.z or 0 end,
        isOutside = function() return opts.outside ~= false end,
        getRoom = function() return opts.room end,
        getLightInfo = function() return lo end,
        getFloor = function() return opts.floor end,
        getWall = function(_, isN) if isN then return opts.wallN end return opts.wallW end,
        getTree = function() return opts.tree end,
        haveElectricity = function() if opts.power ~= nil then return opts.power end return true end,
        getVehicleContainer = function() return opts.vehicle end,
        getObjects = function() return arr(opts.objects or {}) end,
    }
end

_G.Core = { getTileScale = function() return 2 end }
_G.IsoDirections = { N = "N", S = "S", E = "E", W = "W" }
_G.IsoFlagType = {
    solidfloor="solidfloor", water="water", WallN="WallN", WallW="WallW", WallNW="WallNW", WallSE="WallSE",
    WallOverlay="WallOverlay", FloorOverlay="FloorOverlay", attachedFloor="attachedFloor",
    attachedCeiling="attachedCeiling", attachedSurface="attachedSurface", invisible="invisible",
    attachedN="attachedN", attachedS="attachedS", attachedE="attachedE", attachedW="attachedW",
    attachedNW="attachedNW", attachedSE="attachedSE", cutN="cutN", cutW="cutW",
    windowN="windowN", windowW="windowW", WindowN="WindowN", WindowW="WindowW",
    doorN="doorN", doorW="doorW", DoorWallN="DoorWallN", DoorWallW="DoorWallW", vegitation="vegitation",
}
_G.getTimeInMillis = function() return 10000 end
_G.getTexture = function(p) return makeTex(tostring(p)) end
local currentHour = 17.5
local currentRain, currentSnow, currentFog = 0, 0, 0
_G.getGameTime = function() return { getTimeOfDay = function() return currentHour end, getHour = function() return math.floor(currentHour) end, getMinutes = function() return 30 end, getWorldAgeHours = function() return 48 end } end
_G.getClimateManager = function() return { getRainIntensity=function() return currentRain end, getSnowIntensity=function() return currentSnow end, getFogIntensity=function() return currentFog end, getWindIntensity=function() return currentRain > 0.5 and 0.8 or 0.15 end, getTemperature=function() return currentSnow > 0 and -2 or 18 end, getPrecipitationIntensity=function() return math.max(currentRain, currentSnow) end, isRaining=function() return currentRain > 0.05 end, isSnowing=function() return currentSnow > 0.05 end, getSeasonName=function() return currentSnow > 0 and "Winter" or "Summer" end } end

local function runScenario(label, squares, ax, ay, hour, vw, vh, wx, az, absX, absY)
    az = az or 0
    absX = absX or 115
    absY = absY or 89
    currentHour = hour or 17.5
    currentRain = wx and wx.rain or 0
    currentSnow = wx and wx.snow or 0
    currentFog = wx and wx.fog or 0
    vw, vh = vw or 1050, vh or 280
    local map = {}
    for _, s in ipairs(squares) do map[s:getX()..":"..s:getY()..":"..s:getZ()] = s end
    local cell = { getGridSquare = function(_, x, y, z) return map[x..":"..y..":"..(z or 0)] end, getMaxFloors = function() return 32 end, getMinZ = function() return -4 end }
    local pl = { getCurrentSquare = function() return map[ax..":"..ay..":"..az] end, getCell = function() return cell end }
    _G.getCell = function() return cell end
    _G.getSpecificPlayer = function() return pl end
    _G.getPlayer = function() return pl end
    local Env = require("PsychopatzCore/World/PsychopatzEnvironment"); Env.Invalidate()
    local Backdrop = require("PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop")
    local st = Backdrop.NewState()
    Backdrop.Configure(st, { backgroundID = "auto", lockAnchor = true, halfU = 5, halfV = 5 })
    Backdrop.Refresh(st, { mode = "nearby", sceneMode = "squad" }, true)
    local calls, fgCalls = {}, {}
    local activeList = calls
    local panel = {
        getAbsoluteX = function() return absX end,
        getAbsoluteY = function() return absY end,
        drawRect = function(_, x,y,w,h,a,r,g,b) activeList[#activeList+1] = string.format('{"k":"rect","x":%.1f,"y":%.1f,"w":%.1f,"h":%.1f,"a":%.3f,"r":%.3f,"g":%.3f,"b":%.3f}', x,y,w,h,a,r,g,b) end,
        drawRectBorder = function(_, x,y,w,h,a,r,g,b) activeList[#activeList+1] = string.format('{"k":"border","x":%.1f,"y":%.1f,"w":%.1f,"h":%.1f,"a":%.3f,"r":%.3f,"g":%.3f,"b":%.3f}', x,y,w,h,a,r,g,b) end,
        drawTextureScaled = function(_, tex, x,y,w,h,a,r,g,b) activeList[#activeList+1] = string.format('{"k":"tex","tex":"%s","x":%.1f,"y":%.1f,"w":%.1f,"h":%.1f,"a":%.3f,"r":%.3f,"g":%.3f,"b":%.3f}', tex:getName(), x,y,w,h,a,r,g,b) end,
        drawTextureAllPoint = function(_, tex, x1,y1,x2,y2,x3,y3,x4,y4,r,g,b,a) activeList[#activeList+1] = string.format('{"k":"quad","tex":"%s","ax":%.1f,"ay":%.1f,"x1":%.1f,"y1":%.1f,"x2":%.1f,"y2":%.1f,"x3":%.1f,"y3":%.1f,"x4":%.1f,"y4":%.1f,"r":%.3f,"g":%.3f,"b":%.3f,"a":%.3f}', tex:getName(), absX, absY, x1,y1,x2,y2,x3,y3,x4,y4,r,g,b,a) end,
        setStencilRect = function(_, x,y,w,h) activeList[#activeList+1] = string.format('{"k":"stencil","x":%.1f,"y":%.1f,"w":%.1f,"h":%.1f}', x,y,w,h) end,
        clearStencilRect = function() activeList[#activeList+1] = '{"k":"clear"}' end,
    }
    local drawOpts = { bottomOffset = 74, panX = 0, paused = (wx == nil), useForeground = true }
    Backdrop.Draw(panel, st, 0, 0, vw, vh, 1.0, drawOpts)
    activeList = fgCalls
    Backdrop.DrawForeground(panel, st, 0, 0, vw, vh, 1.0, drawOpts)
    local sn = st.snapshot
    local seamY = Backdrop.GetFloorSeamY(st, 0, vw, vh, 74)
    return string.format('{"label":"%s","vw":%d,"vh":%d,"seamY":%d,"playH":%d,"absX":%d,"absY":%d,"role":"%s","indoors":%s,"walls":%d,"extWalls":%d,"win":%d,"doors":%d,"fences":%d,"poles":%d,"decor":%d,"art":%d,"stairs":%s,"props":%d,"trees":%d,"foliage":%d,"water":%s,"calls":[%s],"fgCalls":[%s]}',
        label, vw, vh, seamY, math.max(48, vh - 74), absX, absY, tostring(sn and sn.role or "none"), tostring(sn and sn.indoors or false),
        sn and #sn.walls or 0, sn and #sn.exteriorWalls or 0,
        sn and (#sn.windows + #sn.exteriorWindows) or 0, sn and (#sn.doors + #sn.exteriorDoors) or 0,
        sn and #sn.fences or 0, sn and #sn.poles or 0, sn and #sn.groundDecor or 0,
        sn and #sn.wallArt or 0, tostring(sn and sn.hasStairs or false),
        sn and #sn.props or 0, sn and #sn.trees or 0, sn and #sn.foliage or 0,
        tostring(sn and sn.hasWater or false),
        table.concat(calls, ","), table.concat(fgCalls, ","))
end

local road = makeObj(N["floors_exterior_street_01_16"], {"solidfloor"})
local concretePath = makeObj(N["blends_street_01_96"], {"solidfloor"})
local cornerBlend = makeObj(N["blends_street_01_97"], {"solidfloor"})
local grass = makeObj(N["blends_natural_01_0"], {"solidfloor"})
local waterTile = makeObj(N["blends_natural_02_0"], {"solidfloor", "water"})
local conc = makeObj(N["floors_exterior_tilesandstone_01_0"], {"solidfloor"})
local woodFloor = makeObj(N["floors_interior_tilesandwood_01_0"], {"solidfloor"})
local commWall = makeObj(N["walls_commercial_01_1"], {"WallN"})
local extHouseWall = makeObj(N["walls_exterior_house_01_1"], {"WallN"})
local houseWall = makeObj(N["walls_interior_house_01_1"], {"WallN"})
local win = makeObj(N["fixtures_windows_01_1"], {"windowN"})
local door = makeObj(N["fixtures_doors_01_1"], {"doorN"})
local woodFence = makeObj(N["fencing_01_8"], {})
local chainFence = makeObj(N["fencing_01_24"], {})
local streetLamp = makeObj(N["lighting_outdoor_01_8"], {})
local stopSign = makeObj(N["street_decoration_01_0"], {})
local curbTube = makeObj(N["street_decoration_01_32"], {})
local stoneObj = makeObj(N["boulders_0"], {})
local tree = makeObj(N["e_americanholly_1_0"], {"vegitation"}, "Tree")
local grassTuft = makeObj(N["e_newgrass_1_0"], {"vegitation"})
local bush = makeObj(N["f_bushes_1_0"], {"vegitation"})
local hedgeTile = makeObj(N["f_bushes_2_4"], {"vegitation"})
local plant = makeObj(N["d_plants_1_0"], {"vegitation"})
local crate = makeObj(N["carpentry_01_16"], {})
local counterObj = makeObj(N["fixtures_counters_01_0"], {})
local stairsObj = makeObj(N["fixtures_stairs_01_0"], {}, "Stairs")
local wallMirror = makeObj(N["walls_decoration_01_0"], {"attachedN", "WallOverlay"})
local wallArtA = makeObj(N["walls_decoration_02_0"], {"attachedN", "WallOverlay"})
local wallArtB = makeObj(N["walls_decoration_02_1"], {"attachedN", "WallOverlay"})
local wallArtC = makeObj(N["walls_decoration_02_8"], {"attachedW", "WallOverlay"})
local cab = makeObj(N["appliances_misc_01_0"], {})
local wallSign = makeObj(N["industry_01_14"], {})
local parkBench = makeObj(N["furniture_seating_outdoor_01_20"], {})
local parkBin = makeObj(N["trashcontainers_01_16"], {})
parkBench:getSprite().getSpriteGrid = function() return { getWidth = function() return 2 end, getHeight = function() return 1 end } end
local stoveObj = makeObj(N["appliances_cooking_01_0"], {})
local microObj = makeObj(N["appliances_cooking_01_24"], {})
local hoodObj = makeObj(N["appliances_cooking_01_69"], {})
local fridgeObj = makeObj(N["appliances_refrigeration_01_0"], {})
local upperCabObj = makeObj(N["fixtures_counters_01_18"], {})
local chainGateObj = makeObj(N["fixtures_doors_fences_01_16"], {"doorN"})
local kitchenRoom = { getName = function() return "kitchen" end }
local commRoom = { getName = function() return "store" end }
local trashPileA = makeObj(N["d_trash_1_0"], {"FloorOverlay"})
local trashPileB = makeObj(N["d_trash_1_3"], {"FloorOverlay"})
local flowerBed = makeObj(N["f_flowerbed_1_0"], {"FloorOverlay"})
local ornPlant = makeObj(N["vegetation_ornamental_01_16"], {"FloorOverlay"})
local subRoom = { getName = function() return "substation_main" end }
local dinerRoom = { getName = function() return "diner_main" end }
local houseRoom = { getName = function() return "livingroom" end }

local out = {}
-- 1. Night storm street w/ F_24 chainlink + streetlamp glow + curb tube + stop sign + slanted rain!
out[#out+1] = runScenario("1_night_storm_lamp_chainlink", {
    makeSq({ x=100, y=200, outside=true, light={r=0.32,g=0.34,b=0.44}, floor=cornerBlend, objects={ wallSign, chainFence, curbTube } }),
    makeSq({ x=101, y=200, outside=true, floor=concretePath, objects={ streetLamp } }),
    makeSq({ x=99, y=200, outside=true, floor=grass, objects={ bush, stopSign, stoneObj } }),
    makeSq({ x=98, y=198, outside=true, floor=grass, tree=tree, objects={ grassTuft } }),
    makeSq({ x=102, y=198, outside=false, room=subRoom, floor=conc, wallN=commWall, objects={ commWall, win, door, cab } }),
}, 100, 200, 22.5, 1050, 280, { rain = 0.9, fog = 0.45 })
-- 2. Residential house w/ gable roof, centered wood door w/ stoop, shutters, wood fence + trimmed HEDGE row!
out[#out+1] = runScenario("2_house_wood_fence", {
    makeSq({ x=100, y=200, outside=true, light={r=0.88,g=0.84,b=0.76}, floor=concretePath, objects={ woodFence, hedgeTile, crate } }),
    makeSq({ x=99, y=200, outside=true, floor=grass, objects={ bush } }),
    makeSq({ x=98, y=198, outside=true, floor=grass, tree=tree, objects={ grassTuft } }),
    makeSq({ x=102, y=198, outside=false, room=houseRoom, floor=woodFloor, wallN=extHouseWall, objects={ extHouseWall, win, door, cab } }),
}, 100, 200, 13.5)
-- 3. Outdoor forest SNOW with low grass & bushes
out[#out+1] = runScenario("3_outdoor_forest_snow", {
    makeSq({ x=100, y=200, outside=true, light={r=0.78,g=0.82,b=0.90}, floor=grass, tree=tree, objects={ grassTuft, stoneObj } }),
    makeSq({ x=101, y=199, outside=true, floor=grass, tree=tree, objects={ bush } }),
    makeSq({ x=98, y=199, outside=true, floor=grass, tree=tree, objects={ plant } }),
}, 100, 200, 14.0, 1050, 280, { snow = 0.85, fog = 0.35 })
-- 4. Outdoor shoreline / near body of water at sunset
out[#out+1] = runScenario("4_outdoor_water_sunset", {
    makeSq({ x=100, y=200, outside=true, light={r=0.82,g=0.74,b=0.66}, floor=grass, objects={ grassTuft } }),
    makeSq({ x=101, y=199, outside=true, floor=grass, objects={ bush } }),
    makeSq({ x=99, y=198, outside=true, floor=grass, tree=tree }),
    makeSq({ x=100, y=197, outside=true, floor=waterTile }),
    makeSq({ x=101, y=197, outside=true, floor=waterTile }),
    makeSq({ x=99, y=197, outside=true, floor=waterTile }),
}, 100, 200, 17.8)
-- 5. Indoor substation w/ continuous counter run (stops at doorway!) + grounded generator + crate
out[#out+1] = runScenario("5_indoor_substation_props", {
    makeSq({ x=120, y=200, outside=false, room=subRoom, light={r=0.72,g=0.72,b=0.76}, floor=conc, wallN=commWall, objects={ commWall, cab, counterObj } }),
    makeSq({ x=121, y=200, outside=false, room=subRoom, floor=conc, wallN=commWall, objects={ win, door } }),
    makeSq({ x=119, y=200, outside=false, room=subRoom, floor=conc, wallN=commWall, objects={ crate } }),
}, 120, 200, 17.5)
-- 6. Resized WIDE (1280x360) house check
out[#out+1] = runScenario("6_resized_wide_house", {
    makeSq({ x=100, y=200, outside=true, light={r=0.88,g=0.84,b=0.76}, floor=concretePath, objects={ woodFence } }),
    makeSq({ x=99, y=200, outside=true, floor=grass, objects={ bush } }),
    makeSq({ x=102, y=198, outside=false, room=houseRoom, floor=woodFloor, wallN=extHouseWall, objects={ extHouseWall, win, door } }),
}, 100, 200, 13.5, 1050, 340)
-- 7. Resized COMPACT (640x200) check
out[#out+1] = runScenario("7_resized_compact_substation", {
    makeSq({ x=100, y=200, outside=true, light={r=0.82,g=0.80,b=0.76}, floor=concretePath, objects={ chainFence } }),
    makeSq({ x=99, y=200, outside=true, floor=grass, objects={ bush } }),
    makeSq({ x=102, y=198, outside=false, room=subRoom, floor=conc, wallN=commWall, objects={ commWall, win, door } }),
}, 100, 200, 14.0, 640, 220)
-- 8. Narrow portrait indoor check
out[#out+1] = runScenario("8_portrait_indoor", {
    makeSq({ x=140, y=200, outside=false, room=dinerRoom, light={r=0.90,g=0.82,b=0.72}, floor=woodFloor, wallN=houseWall, objects={ houseWall, cab, wallArtA } }),
    makeSq({ x=141, y=200, outside=false, room=dinerRoom, floor=woodFloor, wallN=houseWall, objects={ win } }),
}, 140, 200, 17.0, 340, 320)
-- 9. Indoor living room w/ grounded 6-step staircase, wainscoting & un-sheared wall paintings/mirror!
out[#out+1] = runScenario("9_livingroom_stairs_paintings", {
    makeSq({ x=160, y=200, outside=false, room=houseRoom, light={r=0.86,g=0.82,b=0.76}, floor=woodFloor, wallN=houseWall, objects={ houseWall, stairsObj, wallArtA, wallArtB, plant } }),
    makeSq({ x=161, y=200, outside=false, room=houseRoom, floor=woodFloor, wallN=houseWall, objects={ win, wallMirror } }),
    makeSq({ x=162, y=200, outside=false, room=houseRoom, floor=woodFloor, wallN=houseWall, objects={ door, wallArtC, cab } }),
}, 161, 200, 15.0)
-- 10. Park bench (multi-tile SpriteGrid!) + concrete trash bin + lamppost + sunset (exact user screenshot repro!)
out[#out+1] = runScenario("10_park_bench_bin_lamp", {
    makeSq({ x=180, y=200, outside=true, light={r=0.82,g=0.72,b=0.64}, floor=conc, objects={ parkBin } }),
    makeSq({ x=179, y=200, outside=true, floor=grass, objects={ parkBench, bush } }),
    makeSq({ x=181, y=200, outside=true, floor=conc, objects={ streetLamp, grassTuft } }),
}, 180, 200, 18.2, 1050, 280, { rain = 0.25 })
-- 11. Kitchen full vertical tiers (counter + upper cabs + range hood + microwave + fridge + stove + curtains!)
out[#out+1] = runScenario("11_kitchen_full_tiers", {
    makeSq({ x=200, y=200, outside=false, room=kitchenRoom, light={r=0.88,g=0.84,b=0.78}, floor=woodFloor, wallN=houseWall, objects={ houseWall, counterObj, upperCabObj, microObj, stoveObj } }),
    makeSq({ x=201, y=200, outside=false, room=kitchenRoom, floor=woodFloor, wallN=houseWall, objects={ fridgeObj, hoodObj, win } }),
    makeSq({ x=199, y=200, outside=false, room=kitchenRoom, floor=woodFloor, wallN=houseWall, objects={ door, wallArtA } }),
}, 200, 200, 14.5)
-- 12. 2-story house w/ procedural gable roof + upper windows + chimney + matching chainlink GATE leaf!
out[#out+1] = runScenario("12_two_story_house_gate", {
    makeSq({ x=220, y=200, outside=true, light={r=0.86,g=0.82,b=0.76}, floor=concretePath, objects={ chainFence, chainGateObj } }),
    makeSq({ x=219, y=200, outside=true, floor=grass, objects={ bush, hedgeTile } }),
    makeSq({ x=222, y=198, outside=false, room=houseRoom, floor=woodFloor, wallN=extHouseWall, objects={ extHouseWall, win, door } }),
    makeSq({ x=222, y=198, z=1, outside=false, room=houseRoom, floor=woodFloor, wallN=extHouseWall, objects={ extHouseWall, win } }),
}, 220, 200, 15.0)
-- 13. Commercial flat parapet roof w/ HVAC units + rooftop vents + storefront glass/metal!
out[#out+1] = runScenario("13_commercial_flat_roof", {
    makeSq({ x=240, y=200, outside=true, light={r=0.80,g=0.82,b=0.84}, floor=road, objects={ streetLamp } }),
    makeSq({ x=242, y=198, outside=false, room=commRoom, floor=conc, wallN=commWall, objects={ commWall } }),
    makeSq({ x=241, y=200, outside=true, floor=road, objects={ streetLamp } }),
}, 240, 200, 16.5)
-- 14. Far-ring layered misty trees & lush open field (NO barren horizon!).
out[#out+1] = runScenario("14_far_trees_field", {
    makeSq({ x=260, y=200, outside=true, light={r=0.88,g=0.84,b=0.76}, floor=grass, objects={ grassTuft } }),
    makeSq({ x=267, y=200, outside=true, floor=grass, tree=tree }),
    makeSq({ x=253, y=200, outside=true, floor=grass, tree=tree }),
    makeSq({ x=260, y=193, outside=true, floor=grass, tree=tree }),
}, 260, 200, 13.0)
-- 15. Night skyscraper (8 stories, glowing office grid, lobby awning, parked car!).
local parkedCar = { getScript = function() return { getName = function() return "CarNormal" end } end }
local towerSqs = {
    makeSq({ x=280, y=200, outside=true, power=true, light={r=0.34,g=0.36,b=0.46}, floor=road, objects={ streetLamp }, vehicle=parkedCar }),
    makeSq({ x=281, y=200, outside=true, power=true, floor=road, objects={ streetLamp } }),
}
for tz = 0, 7 do
    towerSqs[#towerSqs+1] = makeSq({ x=282, y=198, z=tz, outside=false, power=true, room=commRoom, floor=conc, wallN=commWall, objects={ commWall } })
end
out[#out+1] = runScenario("15_skyscraper_night_power", towerSqs, 280, 200, 23.0, 1050, 280, { rain = 0.30 })
-- 16. Elevated rooftop/balcony outdoors at z=3 (railing parapet + rooftops peeking below!).
out[#out+1] = runScenario("16_rooftop_balcony_z3", {
    makeSq({ x=300, y=200, z=3, outside=true, light={r=0.88,g=0.84,b=0.76}, floor=conc, objects={ crate } }),
}, 300, 200, 17.5, 1050, 280, nil, 3)
-- 17. Underground basement at z=-1 (ceiling joists, pipes, dim concrete, NO sky/windows!).
out[#out+1] = runScenario("17_basement_z_neg1", {
    makeSq({ x=320, y=200, z=-1, outside=false, power=true, room=subRoom, light={r=0.58,g=0.58,b=0.62}, floor=conc, wallN=commWall, objects={ commWall, win, crate } }),
}, 320, 200, 14.0, 1050, 280, nil, -1)
-- 18. Rainy indoor kitchen (rain streaks inside window glass + upper cabs + fridge + stove + art!).
out[#out+1] = runScenario("18_rainy_kitchen_window", {
    makeSq({ x=340, y=200, outside=false, power=true, room=kitchenRoom, light={r=0.74,g=0.76,b=0.82}, floor=woodFloor, wallN=houseWall, objects={ houseWall, counterObj, upperCabObj, microObj, stoveObj } }),
    makeSq({ x=341, y=200, outside=false, power=true, room=kitchenRoom, floor=woodFloor, wallN=houseWall, objects={ fridgeObj, hoodObj, win } }),
    makeSq({ x=339, y=200, outside=false, power=true, room=kitchenRoom, floor=woodFloor, wallN=houseWall, objects={ door, wallArtA } }),
}, 340, 200, 16.0, 1050, 280, { rain = 0.85, fog = 0.35 })
-- 19. Curbside garbage piles + litter + utility pole + hedge + wood fence (user screenshot repro!).
out[#out+1] = runScenario("19_street_garbage_piles", {
    makeSq({ x=360, y=200, outside=true, light={r=0.84,g=0.82,b=0.78}, floor=road, objects={ trashPileA, trashPileB, streetLamp } }),
    makeSq({ x=359, y=200, outside=true, floor=grass, objects={ woodFence, hedgeTile, bush } }),
    makeSq({ x=361, y=200, outside=true, floor=grass, objects={ plant, grassTuft } }),
}, 360, 200, 14.0)
-- 20. Lush garden with flowerbeds, shrubs, ornamental plants, bushes & boulders (user screenshot repro!).
out[#out+1] = runScenario("20_lush_garden_foliage", {
    makeSq({ x=380, y=200, outside=true, light={r=0.86,g=0.84,b=0.78}, floor=grass, objects={ flowerBed, ornPlant, bush, stoneObj } }),
    makeSq({ x=379, y=200, outside=true, floor=grass, objects={ plant, grassTuft, hedgeTile } }),
    makeSq({ x=381, y=200, outside=true, floor=grass, objects={ bush, plant, woodFence } }),
}, 380, 200, 15.0)
-- 21. Live-parity screen-offset SquadStage with concrete path + grass + foreground fire hydrant (exact void-strip repro!).
local hydrantObj = makeObj(N["street_decoration_01_26"] or "street_decoration_01_26", {})
hydrantObj:getSprite().getProperties = function() return { has = function() return false end, get = function(_, k) if k == "CustomName" then return "Hydrant" end return nil end } end
out[#out+1] = runScenario("21_hydrant_offset_stage", {
    makeSq({ x=400, y=200, outside=true, light={r=0.92,g=0.92,b=0.94}, floor=concretePath, objects={ crate } }),
    makeSq({ x=401, y=200, outside=true, floor=grass, objects={ hydrantObj } }),
    makeSq({ x=399, y=200, outside=true, floor=grass, objects={ bush } }),
}, 400, 200, 14.0, 1020, 360, nil, 0, 115, 89)

print("[" .. table.concat(out, ",") .. "]")
'''
    lua_meta = "{" + ",".join(f'["{k}"]={{w={v["w"]},h={v["h"]},ox={v["ox"]},oy={v["oy"]},ow={v["ow"]},oh={v["oh"]}}}' for k, v in json.loads(meta_json).items()) + "}"
    lua_names = "{" + ",".join(f'["{k}"]="{v}"' for k, v in names_json.items()) + "}"
    lua_code = lua_script.replace("META_TABLE", lua_meta).replace("NAME_TABLE", lua_names)
    with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as tf:
        tf.write(lua_code)
        tmp_path = tf.name
    try:
        res = subprocess.run(["lua5.1", tmp_path], cwd=str(REPO_ROOT), capture_output=True, text=True, check=True)
    finally:
        os.unlink(tmp_path)

    scenarios = json.loads(res.stdout)
    imgs = []
    for sc in scenarios:
        vw, vh = sc.get("vw", 1050), sc.get("vh", 280)
        summary = f"role={sc['role']} w={sc['walls']}/{sc['extWalls']} f={sc['fences']} p={sc['poles']} d={sc['decor']} art={sc.get('art',0)} st={sc.get('stairs',False)} prop={sc['props']} fol={sc['foliage']} water={sc['water']}"
        # Audit raw-screen-space floor quad coverage against [seamY, playH)
        ax, ay = sc.get("absX", 0), sc.get("absY", 0)
        seam_y, play_h = sc.get("seamY", 0), sc.get("playH", vh - 74)
        floor_mask = Image.new("L", (vw, vh), 0)
        fdraw = ImageDraw.Draw(floor_mask)
        for c in sc["calls"]:
            if c["k"] == "quad" and ("floor" in c["tex"] or "blends_" in c["tex"]):
                fdraw.polygon([
                    (c["x1"] - ax, c["y1"] - ay), (c["x2"] - ax, c["y2"] - ay),
                    (c["x3"] - ax, c["y3"] - ay), (c["x4"] - ax, c["y4"] - ay),
                ], fill=255)
        uncovered = sum(1 for yy in range(max(0, seam_y), min(vh, play_h)) if any(floor_mask.getpixel((xx, yy)) == 0 for xx in range(0, vw, 8)))
        cov_tag = "floor=OK" if uncovered == 0 else f"floor=GAP({uncovered}rows)"
        print(f"  [{sc['label']}] {summary} calls={len(sc['calls'])} {cov_tag} offset=({ax},{ay})")
        if uncovered > 0:
            raise AssertionError(f"Scenario {sc['label']} has {uncovered} uncovered floor rows between seamY={seam_y} and playH={play_h}")
        img = render_calls_to_image(vw, vh, sc["calls"], sprites, draw_actors=(vw >= 600), fg_calls=sc.get("fgCalls"))
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, vw, 22], fill=(0, 0, 0, 185))
        d.text((8, 4), f"{sc['label']}  |  {summary}", fill=(240, 220, 160, 255))
        if vw < 1050:
            padded = Image.new("RGBA", (1050, vh), (18, 18, 22, 255))
            padded.alpha_composite(img, ((1050 - vw) // 2, 0))
            img = padded
        imgs.append(img)

    total_h = sum(im.size[1] for im in imgs) + 8 * (len(imgs) - 1)
    sheet = Image.new("RGBA", (1050, total_h), (20, 20, 24, 255))
    cy = 0
    for im in imgs:
        sheet.alpha_composite(im, (0, cy))
        cy += im.size[1] + 8
    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    sheet.convert("RGB").save(OUT_PNG)
    print(f"Saved preview sheet: {OUT_PNG}")


if __name__ == "__main__":
    main()
