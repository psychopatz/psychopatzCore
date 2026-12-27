-- Unified client renderer for animated hanging swallowtail faction banners
-- (compositing persistent layered vanilla map-symbol banners directly onto the
-- cloth). Legacy square badge/banner Draw API is retired — DrawBanner is the
-- sole public rendering pipeline shared by PsychopatzCore, ProjectHoomans, and
-- DynamicTrading.
-- Kahlua2-safe Lua 5.1.

local Banners = require "PsychopatzCore/Actors/PsychopatzFactionBanners"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionBannerRenderer = PsychopatzCore.FactionBannerRenderer or {}

local Renderer = PsychopatzCore.FactionBannerRenderer
Renderer.TextureCache = Renderer.TextureCache or {}

local floor, max, min, sin = math.floor, math.max, math.min, math.sin

function Renderer.ResolveTexture(symbolID)
    local path = Banners.GetTexturePath(symbolID)
    if not path then return nil end
    if Renderer.TextureCache[symbolID] == nil then
        Renderer.TextureCache[symbolID] = (getTexture and getTexture(path)) or false
    end
    local texture = Renderer.TextureCache[symbolID]
    return texture ~= false and texture or nil
end

-- Draws a single symbol layer scaled inside (x, y, size, size).
function Renderer.DrawLayerSymbol(target, symbolID, colorID, x, y, size, alpha)
    if not target or not symbolID or not target.drawTextureScaledAspect then return false end
    local texture = Renderer.ResolveTexture(symbolID)
    if not texture then return false end
    local color = Banners.GetColor(colorID)
    target:drawTextureScaledAspect(
        texture, x, y, size, size, tonumber(alpha) or 0.96, color.r, color.g, color.b
    )
    return true
end

-- Resolves unified faction banner data from conversation spec/context/part fields
-- and optional actorIDs via the live ActorKnowledgeClient cache.
function Renderer.ResolveBanner(input)
    input = type(input) == "table" and input or {}
    local factionKnown = (input.factionKnown == true)
    local fName = input.factionName
    local fPres = input.factionPresentation
    local fBanner = input.factionBanner
    local fColor = input.factionColor

    local actorIDs = type(input.actorIDs) == "table" and input.actorIDs or nil
    local client = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if actorIDs and client and type(client.Get) == "function" then
        for i = 1, #actorIDs do
            local aid = actorIDs[i]
            if aid and aid ~= "" then
                local snap = client.Get(aid)
                if type(snap) == "table" and snap.factionKnown == true then
                    factionKnown = true
                    if (not fName or fName == "") and snap.factionName and tostring(snap.factionName) ~= "" then
                        fName = tostring(snap.factionName)
                    end
                    if not fPres and type(snap.factionPresentation) == "table" then
                        fPres = snap.factionPresentation
                    end
                    if not fBanner and type(snap.factionBanner) == "table" then
                        fBanner = snap.factionBanner
                    end
                end
            end
        end
    end

    if not factionKnown then return nil end
    local nameStr = tostring(fName or (type(fPres) == "table" and fPres.displayName) or "")
    if nameStr == "" and not fPres and not fBanner then return nil end

    local archetypeHint = (type(fPres) == "table" and (fPres.archetypeID or fPres.symbolID)) or nameStr
    local seedHint = (type(fPres) == "table" and fPres.factionID) or nameStr or "faction"
    local rawBanner = (type(fBanner) == "table" and fBanner)
        or (type(fPres) == "table" and type(fPres.banner) == "table" and fPres.banner)
        or nil
    local banner = Banners.Normalize(rawBanner, archetypeHint, seedHint)
    local primaryColor = (type(fPres) == "table" and type(fPres.color) == "table" and fPres.color)
        or (type(fColor) == "table" and fColor)
        or Banners.ResolvePrimaryColor(banner)
    local glyph = (type(fPres) == "table" and fPres.glyph and tostring(fPres.glyph) ~= "")
        and string.upper(string.sub(tostring(fPres.glyph), 1, 2))
        or string.upper(string.sub(nameStr ~= "" and nameStr or "F", 1, 1))
    return {
        name = nameStr,
        banner = banner,
        glyph = glyph,
        accentColor = primaryColor,
    }
end

-- Memoized wrapper around ResolveBanner shared by Portrait and SquadStage.
-- Recomputes only when actor IDs, ActorKnowledgeClient snapshot revisions, or
-- explicit faction fields change (zero per-frame normalization overhead).
function Renderer.ResolveBannerCached(holder, spec, context, actorIDs)
    holder = type(holder) == "table" and holder or nil
    local fKnown = (holder and holder.factionKnown == true)
        or (spec and spec.factionKnown == true)
        or (context and context.factionKnown == true)
    local fName = (holder and holder.factionName)
        or (spec and spec.factionName)
        or (context and context.factionName)
    local fPres = (holder and holder.factionPresentation)
        or (spec and spec.factionPresentation)
        or (context and context.factionPresentation)
    local fBanner = (holder and holder.factionBanner)
        or (spec and spec.factionBanner)
        or (context and context.factionBanner)
    local fColor = (holder and holder.factionColor)
        or (spec and spec.factionColor)
        or (context and context.factionColor)

    local idsKey = ""
    local revKey = ""
    local client = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    local canLookup = client and type(client.Get) == "function"
    if type(actorIDs) == "table" and #actorIDs > 0 then
        local idParts = {}
        local revParts = {}
        for i = 1, #actorIDs do
            local aid = actorIDs[i]
            if aid and tostring(aid) ~= "" then
                local s = tostring(aid)
                idParts[#idParts + 1] = s
                if canLookup then
                    local snap = client.Get(s)
                    if type(snap) == "table" then
                        revParts[#revParts + 1] = tostring(snap.revision or 0)
                    else
                        revParts[#revParts + 1] = "-"
                    end
                end
            end
        end
        idsKey = table.concat(idParts, "|")
        revKey = table.concat(revParts, "|")
    end

    local cache = holder and holder._bannerCache or nil
    if cache
        and cache.idsKey == idsKey
        and cache.revKey == revKey
        and cache.fKnown == fKnown
        and cache.fName == fName
        and cache.fPres == fPres
        and cache.fBanner == fBanner
        and cache.fColor == fColor
    then
        return cache.info
    end

    local info = Renderer.ResolveBanner({
        factionKnown = fKnown,
        factionName = fName,
        factionPresentation = fPres,
        factionBanner = fBanner,
        factionColor = fColor,
        actorIDs = actorIDs,
    })
    if holder then
        holder._bannerCache = {
            idsKey = idsKey,
            revKey = revKey,
            fKnown = fKnown,
            fName = fName,
            fPres = fPres,
            fBanner = fBanner,
            fColor = fColor,
            info = info,
        }
    end
    return info
end

-- Internal helper: composites persistent layered map symbols inside (x, y, size, size)
-- directly onto a banner cloth (no square box/border).
local function drawLayers(target, banner, x, y, size, options)
    if not target or type(banner) ~= "table" then return false, false end
    options = type(options) == "table" and options or {}
    size = max(8, tonumber(size) or 24)
    local alpha = tonumber(options.alpha) or 0.96

    local layers = banner.layers or {}
    local drawnAny = false
    for index = 1, min(#layers, Banners.MAX_LAYERS) do
        local layer = layers[index]
        local layerSize = size * max(0.2, min(1, tonumber(layer and layer.scale) or 0.75))
        local offsetX = size * max(-0.35, min(0.35, tonumber(layer and layer.offsetX) or 0))
        local offsetY = size * max(-0.35, min(0.35, tonumber(layer and layer.offsetY) or 0))
        if Renderer.DrawLayerSymbol(
            target,
            layer and layer.symbolID,
            layer and layer.colorID,
            x + (size - layerSize) / 2 + offsetX,
            y + (size - layerSize) / 2 + offsetY,
            layerSize,
            alpha
        ) then
            drawnAny = true
        end
    end
    return true, drawnAny
end

-- Renders a hanging animated swallowtail banner flag with brass crossbar rod,
-- woven fabric folds, wind-swayed pennant tails, and the unified layered banner
-- stitched transparently onto a contrast-guaranteed cloth field.
-- Returns drawn:boolean, bounds:{x, y, w, h}.
function Renderer.DrawBanner(target, banner, x, y, width, height, options)
    if not target or type(banner) ~= "table" then return false, nil end
    options = type(options) == "table" and options or {}
    local alpha = tonumber(options.alpha) or 1.0
    local dropP = max(0, min(1, tonumber(options.dropProgress) or 1.0))
    local a = alpha * min(1, dropP * 1.15)
    if a <= 0.01 then return false, nil end

    local flagW = max(16, floor(tonumber(width) or 48))
    local fullH = max(22, floor(tonumber(height) or 64))
    local flagH = max(10, floor(fullH * (0.25 + 0.75 * dropP)))
    local notchH = max(4, floor(flagH * 0.22))
    local bodyH = max(6, flagH - notchH)

    local wind = max(0.15, min(1.0, tonumber(options.wind) or 0.22))
    local nowMs = tonumber(options.nowMs) or ((getTimeInMillis and tonumber(getTimeInMillis())) or 0)
    local sway = sin(nowMs * (0.0022 + wind * 0.0018)) * (1.0 + wind * 1.6)

    -- Pick banner accent from banner's primary layer (or override) and derive a
    -- guaranteed-readable cloth color so the banner NEVER clashes with the banner.
    local primaryColor = (type(options.accentColor) == "table" and options.accentColor)
        or Banners.ResolvePrimaryColor(banner)
    local sr = max(0, min(1, tonumber(primaryColor.r) or 0.90))
    local sg = max(0, min(1, tonumber(primaryColor.g) or 0.76))
    local sb = max(0, min(1, tonumber(primaryColor.b) or 0.30))
    local bgColor = Banners.GetColor(banner.backgroundColorID)
    local fr, fg, fb, dr, dg, db
    if options.useBannerBackground == true
        and math.abs(Banners.Luminance(bgColor) - Banners.Luminance(primaryColor)) >= 0.32
    then
        fr, fg, fb = bgColor.r, bgColor.g, bgColor.b
        dr, dg, db = fr * 0.72, fg * 0.72, fb * 0.72
    else
        fr, fg, fb, dr, dg, db = Banners.PickContrastCloth(primaryColor)
    end

    -- Soft drop shadow beneath the hanging banner cloth.
    target:drawRect(x + 3, y + 3, flagW, max(8, bodyH), a * 0.36, 0.0, 0.0, 0.0)

    -- Metallic crossbar hanging rod with finial end-caps and mounting cords.
    target:drawRect(x - 5, y - 1, flagW + 10, 3, a * 0.96, 0.56, 0.52, 0.44)
    target:drawRect(x - 6, y - 2, 3, 5, a * 0.96, 0.76, 0.68, 0.48)
    target:drawRect(x + flagW + 3, y - 2, 3, 5, a * 0.96, 0.76, 0.68, 0.48)
    target:drawRect(x + 5, y + 1, 2, 3, a * 0.90, sr, sg, sb)
    target:drawRect(x + flagW - 7, y + 1, 2, 3, a * 0.90, sr, sg, sb)

    -- Main woven banner cloth + subtle vertical fold shading.
    target:drawRect(x, y + 2, flagW, bodyH, a * 0.94, fr, fg, fb)
    target:drawRect(x + floor(flagW * 0.22), y + 2, floor(flagW * 0.16), bodyH, a * 0.26, dr, dg, db)
    target:drawRect(x + floor(flagW * 0.66), y + 2, floor(flagW * 0.14), bodyH, a * 0.22, dr, dg, db)

    -- Wind-swayed swallowtail pennant tails.
    local mid = floor(flagW * 0.5)
    for r = 0, notchH - 1 do
        local frac = r / max(1, notchH - 1)
        local dx = floor(sway * frac)
        local tailW = max(1, floor(mid * (1 - frac * 0.92)))
        local ry = y + 2 + bodyH + r
        target:drawRect(x + dx, ry, tailW, 1, a * 0.94, fr, fg, fb)
        target:drawRect(x + flagW - tailW + dx, ry, tailW, 1, a * 0.94, fr, fg, fb)
        target:drawRect(x + dx, ry, 1, 1, a * 0.88, sr, sg, sb)
        target:drawRect(x + flagW - 1 + dx, ry, 1, 1, a * 0.88, sr, sg, sb)
    end

    -- Heraldic metallic trim border framing the main cloth.
    target:drawRect(x, y + 2, flagW, 2, a * 0.92, sr, sg, sb)
    target:drawRect(x, y + 2, 2, bodyH, a * 0.84, sr, sg, sb)
    target:drawRect(x + flagW - 2, y + 2, 2, bodyH, a * 0.84, sr, sg, sb)
    target:drawRect(x + 4, y + 6, max(2, flagW - 8), 1, a * 0.36, sr, sg, sb)

    -- Render unified layered map-symbol banner directly onto the cloth (no square box!).
    if dropP >= 0.45 then
        local pad = flagW >= 28 and 10 or 4
        local bannerSz = max(10, min(flagW - pad, bodyH - max(4, pad - 2)))
        local bannerX = x + floor((flagW - bannerSz) * 0.5)
        local bannerY = y + 2 + floor((bodyH - bannerSz) * 0.5) + (flagW >= 28 and 1 or 0)
        local bannerAlpha = a * min(1, (dropP - 0.35) / 0.65)
        local _, drawnTex = drawLayers(target, banner, bannerX, bannerY, bannerSz, {
            alpha = bannerAlpha,
        })
        -- Only fall back to ASCII monogram if no vanilla map-symbol texture loaded (e.g. headless tests).
        if not drawnTex and options.fallbackGlyph and target.drawTextCentre then
            local fontM = (UIFont and (UIFont.Medium or UIFont.Small)) or nil
            target:drawTextCentre(tostring(options.fallbackGlyph), x + floor(flagW * 0.5),
                y + 2 + floor(bodyH * 0.5) - 7, sr, sg, sb, bannerAlpha, fontM)
        end
    end

    return true, { x = x - 6, y = y - 2, w = flagW + 12, h = flagH + 6 }
end

local MYSTERY_BANNER = {
    schemaVersion = 1,
    backgroundColorID = "gray",
    layers = {
        { symbolID = "Question", colorID = "white", scale = 0.78, offsetX = 0, offsetY = 0 },
    },
}

local PLAYER_FALLBACK_BANNER = {
    schemaVersion = 1,
    backgroundColorID = "green",
    layers = {
        { symbolID = "House", colorID = "white", scale = 0.78, offsetX = 0, offsetY = 0 },
    },
}

local NEUTRAL_FALLBACK_BANNER = {
    schemaVersion = 1,
    backgroundColorID = "blue",
    layers = {
        { symbolID = "House", colorID = "white", scale = 0.78, offsetX = 0, offsetY = 0 },
    },
}

function Renderer.MysteryBanner()
    return MYSTERY_BANNER
end

function Renderer.SettlementFallbackBanner(isPlayer)
    return isPlayer == true and PLAYER_FALLBACK_BANNER or NEUTRAL_FALLBACK_BANNER
end

local function drawMapCircle(map, cx, cy, radius, thickness, r, g, b, a, segments)
    if not map or not map.javaObject or not map.javaObject.DrawLine then return false end
    local count = segments or 32
    local step = (math.pi * 2) / count
    local prevX = cx + radius
    local prevY = cy
    for i = 1, count do
        local ang = step * i
        local nx = cx + math.cos(ang) * radius
        local ny = cy + math.sin(ang) * radius
        map.javaObject:DrawLine(nil, prevX, prevY, nx, ny, thickness or 1, r, g, b, a)
        prevX, prevY = nx, ny
    end
    return true
end

local function measureSmallText(str)
    local mgr = type(getTextManager) == "function" and getTextManager() or nil
    if mgr and type(mgr.MeasureStringX) == "function" and UIFont and UIFont.Small then
        local ok, w = pcall(mgr.MeasureStringX, mgr, UIFont.Small, tostring(str or ""))
        if ok and tonumber(w) then return tonumber(w) end
    end
    return #(tostring(str or "")) * 6.5
end

-- Unified World Map settlement marker renderer shared across PsychopatzCore,
-- DynamicTrading, and ProjectHoomans (zero split settlement rendering).
-- Draws a subtle territory circle (if requested), dark circular anchor plate,
-- centered hanging swallowtail faction (or '?' mystery) banner, and crisp dark
-- pill nameplate below the banner tails.
function Renderer.DrawMapSettlementMarker(map, uiX, uiY, spec)
    if not map or tonumber(uiX) == nil or tonumber(uiY) == nil then return false end
    spec = type(spec) == "table" and spec or {}
    local cx, cy = tonumber(uiX), tonumber(uiY)
    local hovered = spec.hovered == true
    local alpha = tonumber(spec.alpha) or 1.0
    local col = type(spec.color) == "table" and spec.color or { r = 0.36, g = 0.80, b = 1.00 }
    local r = tonumber(col.r) or 0.36
    local g = tonumber(col.g) or 0.80
    local b = tonumber(col.b) or 1.00

    -- 1. Optional circular territory outline (when worldCoords + radiusTiles provided)
    local radiusTiles = tonumber(spec.territoryRadius)
    if radiusTiles and radiusTiles > 0 and map.mapAPI and tonumber(spec.worldX) and tonumber(spec.worldY) then
        local ex = map.mapAPI:worldToUIX(tonumber(spec.worldX) + radiusTiles, tonumber(spec.worldY))
        local ey = map.mapAPI:worldToUIY(tonumber(spec.worldX) + radiusTiles, tonumber(spec.worldY))
        local ringR = math.sqrt((ex - cx) * (ex - cx) + (ey - cy) * (ey - cy))
        ringR = max(14, min(260, ringR))
        drawMapCircle(map, cx, cy, ringR, hovered and 1.5 or 1, r, g, b, hovered and 0.72 or 0.48, 32)
    end

    -- 2. Subtle dark circular anchor medallion behind the banner center
    local dotTex = getTexture and getTexture("media/ui/circle.png") or nil
    local plateR = hovered and 18 or 15
    if dotTex and map.drawTextureScaledAspect then
        map:drawTextureScaledAspect(dotTex, cx - plateR, cy - plateR, plateR * 2, plateR * 2,
            alpha * 0.72, 0.04, 0.05, 0.07)
    end
    drawMapCircle(map, cx, cy, plateR, 1, r, g, b, alpha * (hovered and 0.90 or 0.55), 24)

    -- 3. Centered hanging swallowtail banner (real faction banner OR '?' mystery banner)
    local isUnknown = spec.unknown == true
    local banner = (type(spec.banner) == "table" and spec.banner)
        or (isUnknown and MYSTERY_BANNER or Renderer.SettlementFallbackBanner(spec.isPlayer == true))
    local bw = hovered and 24 or 20
    local bh = hovered and 32 or 26
    local bx = floor(cx - bw * 0.5)
    local by = floor(cy - bh * 0.5)
    Renderer.DrawBanner(map, banner, bx, by, bw, bh, {
        alpha = alpha,
        accentColor = isUnknown and { r = 0.62, g = 0.72, b = 0.86 } or { r = r, g = g, b = b },
        fallbackGlyph = spec.fallbackGlyph or (isUnknown and "?" or "H"),
        useBannerBackground = true,
        wind = hovered and 0.40 or 0.20,
    })

    -- 4. Crisp dark nameplate pill below the banner tails (zero text clashes!)
    local label = type(spec.label) == "string" and spec.label ~= "" and spec.label or nil
    local subtitle = type(spec.subtitle) == "string" and spec.subtitle ~= "" and spec.subtitle or nil
    if label then
        local textW = max(measureSmallText(label), subtitle and measureSmallText(subtitle) or 0)
        local pillW = max(56, floor(textW) + 14)
        local pillH = subtitle and 30 or 18
        local pillX = floor(cx - pillW * 0.5)
        local pillY = floor(cy + bh * 0.5 + 6)
        if map.drawRect then
            map:drawRect(pillX, pillY, pillW, pillH, alpha * 0.84, 0.04, 0.05, 0.07)
            map:drawRect(pillX, pillY, pillW, 2, alpha * 0.90, r, g, b)
        end
        if map.drawRectBorder then
            map:drawRectBorder(pillX, pillY, pillW, pillH, alpha * 0.65, r * 0.75, g * 0.75, b * 0.75)
        end
        if map.drawTextCentre then
            local font = UIFont and UIFont.Small or nil
            map:drawTextCentre(label, cx, pillY + 3, 0.96, 0.98, 1.0, alpha, font)
            if subtitle then
                map:drawTextCentre(subtitle, cx, pillY + 16, r, g, b, alpha * 0.92, font)
            end
        end
    end
    return true
end

return Renderer
