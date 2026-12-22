-- Unified client renderer for persistent layered faction emblems and animated
-- hanging swallowtail banners. Single pipeline shared by ProjectHoomans (Emblem
-- Editor, Map Layers, Portrait Plate, Member Window), PsychopatzCore SquadStage,
-- and DynamicTrading caravans.
-- Kahlua2-safe Lua 5.1.

local Emblems = require "PsychopatzCore/Actors/PsychopatzFactionEmblems"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionEmblemRenderer = PsychopatzCore.FactionEmblemRenderer or {}

local Renderer = PsychopatzCore.FactionEmblemRenderer
Renderer.TextureCache = Renderer.TextureCache or {}

local floor, max, min, sin = math.floor, math.max, math.min, math.sin

function Renderer.ResolveTexture(symbolID)
    local path = Emblems.GetTexturePath(symbolID)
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
    local color = Emblems.GetColor(colorID)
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
    local fEmblem = input.factionEmblem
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
                    if not fEmblem and type(snap.factionEmblem) == "table" then
                        fEmblem = snap.factionEmblem
                    end
                end
            end
        end
    end

    if not factionKnown then return nil end
    local nameStr = tostring(fName or (type(fPres) == "table" and fPres.displayName) or "")
    if nameStr == "" and not fPres and not fEmblem then return nil end

    local archetypeHint = (type(fPres) == "table" and (fPres.archetypeID or fPres.symbolID)) or nameStr
    local seedHint = (type(fPres) == "table" and fPres.factionID) or nameStr or "faction"
    local rawEmblem = (type(fEmblem) == "table" and fEmblem)
        or (type(fPres) == "table" and type(fPres.emblem) == "table" and fPres.emblem)
        or nil
    local emblem = Emblems.Normalize(rawEmblem, archetypeHint, seedHint)
    local primaryColor = (type(fPres) == "table" and type(fPres.color) == "table" and fPres.color)
        or (type(fColor) == "table" and fColor)
        or Emblems.ResolvePrimaryColor(emblem)
    local glyph = (type(fPres) == "table" and fPres.glyph and tostring(fPres.glyph) ~= "")
        and string.upper(string.sub(tostring(fPres.glyph), 1, 2))
        or string.upper(string.sub(nameStr ~= "" and nameStr or "F", 1, 1))
    return {
        name = nameStr,
        emblem = emblem,
        glyph = glyph,
        accentColor = primaryColor,
    }
end

-- Renders a persistent faction emblem inside (x, y, size, size).
-- Options:
--   alpha      number  (default 0.96)
--   background boolean (default true; set false when compositing onto a banner cloth)
--   border     boolean (default true; set false when compositing onto a banner cloth)
function Renderer.Draw(target, emblem, x, y, size, options)
    if not target or type(emblem) ~= "table" then return false end
    options = type(options) == "table" and options or {}
    size = max(8, tonumber(size) or 24)
    local alpha = tonumber(options.alpha) or 0.96
    local drawBg = (options.background ~= false)
    local drawBorder = (options.border ~= false)

    if drawBg and target.drawRect then
        local background = Emblems.GetColor(emblem.backgroundColorID)
        target:drawRect(x, y, size, size, alpha, background.r, background.g, background.b)
    end
    if drawBorder and target.drawRectBorder then
        target:drawRectBorder(x, y, size, size, min(1, alpha + 0.04), 0.05, 0.05, 0.05)
    end

    local layers = emblem.layers or {}
    local drawnAny = false
    for index = 1, min(#layers, Emblems.MAX_LAYERS) do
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
-- woven fabric folds, wind-swayed pennant tails, and the unified layered emblem
-- stitched transparently onto a contrast-guaranteed cloth field.
-- Returns drawn:boolean, bounds:{x, y, w, h}.
function Renderer.DrawBanner(target, emblem, x, y, width, height, options)
    if not target or type(emblem) ~= "table" then return false, nil end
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

    -- Pick banner accent from emblem's primary layer (or override) and derive a
    -- guaranteed-readable cloth color so the banner NEVER clashes with the emblem.
    local primaryColor = (type(options.accentColor) == "table" and options.accentColor)
        or Emblems.ResolvePrimaryColor(emblem)
    local sr = max(0, min(1, tonumber(primaryColor.r) or 0.90))
    local sg = max(0, min(1, tonumber(primaryColor.g) or 0.76))
    local sb = max(0, min(1, tonumber(primaryColor.b) or 0.30))
    local bgColor = Emblems.GetColor(emblem.backgroundColorID)
    local fr, fg, fb, dr, dg, db
    if options.useEmblemBackground == true
        and math.abs(Emblems.Luminance(bgColor) - Emblems.Luminance(primaryColor)) >= 0.32
    then
        fr, fg, fb = bgColor.r, bgColor.g, bgColor.b
        dr, dg, db = fr * 0.72, fg * 0.72, fb * 0.72
    else
        fr, fg, fb, dr, dg, db = Emblems.PickContrastCloth(primaryColor)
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

    -- Render unified layered map-symbol emblem directly onto the cloth (no square box!).
    if dropP >= 0.45 then
        local pad = flagW >= 28 and 10 or 4
        local emblemSz = max(10, min(flagW - pad, bodyH - max(4, pad - 2)))
        local emblemX = x + floor((flagW - emblemSz) * 0.5)
        local emblemY = y + 2 + floor((bodyH - emblemSz) * 0.5) + (flagW >= 28 and 1 or 0)
        local emblemAlpha = a * min(1, (dropP - 0.35) / 0.65)
        local _, drawnTex = Renderer.Draw(target, emblem, emblemX, emblemY, emblemSz, {
            alpha = emblemAlpha,
            background = false,
            border = false,
        })
        -- Only fall back to ASCII monogram if no vanilla map-symbol texture loaded (e.g. headless tests).
        if not drawnTex and options.fallbackGlyph and target.drawTextCentre then
            local fontM = (UIFont and (UIFont.Medium or UIFont.Small)) or nil
            target:drawTextCentre(tostring(options.fallbackGlyph), x + floor(flagW * 0.5),
                y + 2 + floor(bodyH * 0.5) - 7, sr, sg, sb, emblemAlpha, fontM)
        end
    end

    return true, { x = x - 6, y = y - 2, w = flagW + 12, h = flagH + 6 }
end

return Renderer
