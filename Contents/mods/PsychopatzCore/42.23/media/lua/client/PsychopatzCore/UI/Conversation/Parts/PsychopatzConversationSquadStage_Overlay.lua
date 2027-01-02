-- Cinematic full-stage overlay for PsychopatzConversationSquadStage.
-- Zero per-frame allocations on settled frames, Kahlua2-safe Lua 5.1.

local CoreBannerRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Overlay = Conversation.SquadStageOverlay or {}
Conversation.SquadStageOverlay = Overlay

Overlay.MENU_OPEN_MS = 320
Overlay.MENU_CLOSE_MS = 160
Overlay.TAG_STAGGER_MS = 45
Overlay.TAG_ENTER_MS = 340
Overlay.HOVER_SWEEP_MS = 380
Overlay.TAG_H = 22
Overlay.TAG_H_STACKED = 36
Overlay.BTN_H = 24
Overlay.BTN_GAP = 5
Overlay.BANNER_DROP_MS = 380

local floor, max, min, sin = math.floor, math.max, math.min, math.sin

local function clamp01(t)
    if t <= 0 then return 0 end
    if t >= 1 then return 1 end
    return t
end

local function segProgress(t, t0, t1)
    if t1 <= t0 then return t >= t1 and 1 or 0 end
    return clamp01((t - t0) / (t1 - t0))
end

local function nowMillis()
    return (getTimeInMillis and tonumber(getTimeInMillis())) or 0
end

local function easeOutCubic(t)
    if t <= 0 then return 0 end
    if t >= 1 then return 1 end
    local inv = 1 - t
    return 1 - inv * inv * inv
end

local function measureTextW(text, font)
    local s = tostring(text or "")
    local tm = getTextManager and getTextManager() or nil
    if tm and type(tm.MeasureStringX) == "function" then
        local w = tonumber(tm:MeasureStringX(font, s))
        if w and w > 0 then return w end
    end
    return #s * 6.5
end

local function moodAccentRGB(mood, fallbackAccent)
    if mood == "friendly" then return 0.34, 0.86, 0.56 end
    if mood == "hostile" then return 0.94, 0.30, 0.28 end
    if mood == "cautious" then return 0.94, 0.72, 0.26 end
    if fallbackAccent then
        return fallbackAccent.r or 0.86, fallbackAccent.g or 0.56, fallbackAccent.b or 0.26
    end
    return 0.86, 0.56, 0.26
end

local function roleAccentRGB(roleText, mood, fallbackAccent)
    local lr = string.lower(tostring(roleText or ""))
    if lr:find("merchant", 1, true) or lr:find("trader", 1, true) or lr:find("shop", 1, true) or lr:find("broker", 1, true) then
        return 0.98, 0.78, 0.28
    elseif lr:find("guard", 1, true) or lr:find("sentry", 1, true) or lr:find("soldier", 1, true) or lr:find("security", 1, true) or lr:find("patrol", 1, true) then
        return 0.44, 0.78, 0.98
    elseif lr:find("medic", 1, true) or lr:find("doctor", 1, true) or lr:find("nurse", 1, true) or lr:find("doc", 1, true) then
        return 0.36, 0.92, 0.66
    elseif lr:find("mechanic", 1, true) or lr:find("engineer", 1, true) or lr:find("scav", 1, true) or lr:find("tech", 1, true) or lr:find("smith", 1, true) then
        return 0.98, 0.58, 0.28
    elseif lr:find("leader", 1, true) or lr:find("captain", 1, true) or lr:find("boss", 1, true) or lr:find("chief", 1, true) then
        return 0.96, 0.84, 0.44
    elseif lr:find("raider", 1, true) or lr:find("bandit", 1, true) or lr:find("hostile", 1, true) or lr:find("looter", 1, true) then
        return 0.96, 0.32, 0.30
    end
    return moodAccentRGB(mood, fallbackAccent)
end

local function pointInRect(r, mx, my)
    return r ~= nil and mx >= r.x and mx <= (r.x + r.w) and my >= r.y and my <= (r.y + r.h)
end

local function setRect(slot, field, x, y, w, h)
    local r = slot[field]
    if not r then
        r = { x = x, y = y, w = w, h = h }
        slot[field] = r
    else
        r.x, r.y, r.w, r.h = x, y, w, h
    end
    return r
end

local function clearSlotActionBounds(slot)
    slot.talkBounds = nil
    slot.viewCharBounds = nil
    slot.closeBounds = nil
    slot.menuBounds = nil
end

local function truncateText(text, maxW, font)
    local s = tostring(text or "")
    if maxW <= 8 or measureTextW(s, font) <= maxW then return s end
    local ellW = measureTextW("..", font)
    local targetW = max(0, maxW - ellW)
    while #s > 1 and measureTextW(s, font) > targetW do
        s = string.sub(s, 1, #s - 1)
    end
    return s .. ".."
end

local HIDDEN_ROLES = {
    [""] = true, member = true, npc = true, unknown = true, stranger = true, none = true,
}

local function cleanRoleLabel(value)
    local s = tostring(value or "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" or HIDDEN_ROLES[string.lower(s)] then return "" end
    return s
end

local function splitLabelAndRole(rawText)
    local text = tostring(rawText or "")
    local baseName, rolePart = string.match(text, "^(.-)%s*|%s*(.+)$")
    if not baseName or baseName == "" then
        baseName, rolePart = string.match(text, "^(.-)%s*\194\183%s*(.+)$")
    end
    if baseName and baseName ~= "" then
        return baseName, cleanRoleLabel(rolePart)
    end
    return text, ""
end

local function resolveKnowledgeDisplay(slot)
    local baseName, parsedRole = splitLabelAndRole(slot.displayName or "Stranger")
    if baseName == "" then baseName = "Stranger" end
    local rolePart = parsedRole
    if rolePart == "" then rolePart = cleanRoleLabel(slot.role) end
    local mem = slot.member
    if rolePart == "" and type(mem) == "table" then
        rolePart = cleanRoleLabel(mem.roleLabel or mem.knowledgeLabel or mem.occupationLabel)
    end
    local client = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    local snap = (client and type(client.Get) == "function" and slot.actorID and slot.actorID ~= "")
        and client.Get(slot.actorID) or nil
    if type(snap) == "table" then
        if snap.nameKnown == true and snap.knownName and tostring(snap.knownName) ~= "" then
            baseName = tostring(snap.knownName)
            if snap.surnameKnown == true and snap.knownSurname and tostring(snap.knownSurname) ~= ""
                and not string.find(string.lower(baseName), string.lower(tostring(snap.knownSurname)), 1, true)
            then
                baseName = baseName .. " " .. tostring(snap.knownSurname)
            end
        elseif snap.nicknameKnown == true and snap.knownNickname and tostring(snap.knownNickname) ~= "" then
            baseName = tostring(snap.knownNickname)
        end
        if snap.roleKnown == true then
            local kRole = cleanRoleLabel(snap.knownRoleLabel)
            if kRole ~= "" then rolePart = kRole end
        end
    end
    return baseName, rolePart
end

local function computeTagHeight(layer, hasStacked)
    if hasStacked then return (layer.height < 210) and 30 or Overlay.TAG_H_STACKED end
    return (layer.height < 210) and 19 or Overlay.TAG_H
end

Overlay.Internal = {
    clamp01 = clamp01,
    segProgress = segProgress,
    nowMillis = nowMillis,
    easeOutCubic = easeOutCubic,
    measureTextW = measureTextW,
    moodAccentRGB = moodAccentRGB,
    roleAccentRGB = roleAccentRGB,
    pointInRect = pointInRect,
    setRect = setRect,
    clearSlotActionBounds = clearSlotActionBounds,
    truncateText = truncateText,
    resolveKnowledgeDisplay = resolveKnowledgeDisplay,
    computeTagHeight = computeTagHeight,
}

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Overlay_Tags"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Overlay_Callout"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Overlay_Input"

local function resolveFactionBannerInfo(stageSelf, slots)
    local spec = stageSelf.owner and stageSelf.owner.spec or nil
    local ctx = spec and spec.context or nil
    local actorIDs = {}
    for i = 1, #slots do
        local s = slots[i]
        if s and s.actorID and s.actorID ~= "" then actorIDs[#actorIDs + 1] = s.actorID end
    end
    if type(CoreBannerRenderer.ResolveBannerCached) == "function" then
        return CoreBannerRenderer.ResolveBannerCached(stageSelf, spec, ctx, actorIDs)
    end
    return CoreBannerRenderer.ResolveBanner({
        factionKnown = (stageSelf.factionKnown == true) or (spec and spec.factionKnown == true) or (ctx and ctx.factionKnown == true),
        factionName = stageSelf.factionName or (spec and spec.factionName) or (ctx and ctx.factionName),
        factionPresentation = stageSelf.factionPresentation or (spec and spec.factionPresentation) or (ctx and ctx.factionPresentation),
        factionBanner = stageSelf.factionBanner or (spec and spec.factionBanner) or (ctx and ctx.factionBanner),
        factionColor = stageSelf.factionColor or (spec and spec.factionColor) or (ctx and ctx.factionColor),
        actorIDs = actorIDs,
    })
end

local function drawFactionBannerFlag(layer, stageSelf, slots, accent, alpha, now, enterElapsed)
    local info = resolveFactionBannerInfo(stageSelf, slots)
    if not info or layer.height < 140 then
        stageSelf._bannerBounds = nil
        stageSelf._bannerLabel = nil
        return
    end
    local dropP = (enterElapsed ~= nil) and easeOutCubic(clamp01(enterElapsed / Overlay.BANNER_DROP_MS)) or 1
    local compact = (layer.height < 230) or (layer.width < 480)
    local flagW, fullH = compact and 38 or 48, compact and 48 or 64
    local env = stageSelf.backdropState and stageSelf.backdropState.env or nil
    local wind = max(0.15, min(1.0, tonumber(env and env.windIntensity) or 0.22))
    local drawn, bounds = CoreBannerRenderer.DrawBanner(layer, info.banner, 14, 4, flagW, fullH, {
        alpha = alpha, dropProgress = dropP, wind = wind, nowMs = now,
        accentColor = info.accentColor, fallbackGlyph = info.glyph, useBannerBackground = true,
    })
    if drawn and bounds then
        stageSelf._bannerBounds = bounds
        stageSelf._bannerLabel = info.name
        if stageSelf._hoveredAction == "banner" and info.name ~= "" then
            local fontTiny = UIFont.Tiny or UIFont.Small
            local tipW = max(68, floor(measureTextW(info.name, fontTiny) + 16))
            local tipX, tipY = bounds.x + bounds.w + 8, bounds.y + 8
            local ac = info.accentColor or accent
            layer:drawRect(tipX, tipY, tipW, 18, alpha * 0.90, 0.014, 0.024, 0.028)
            layer:drawRectBorder(tipX, tipY, tipW, 18, alpha * 0.72, ac.r or 0.9, ac.g or 0.6, ac.b or 0.25)
            layer:drawText(info.name, tipX + 8, tipY + 2, 0.96, 0.98, 0.96, alpha, fontTiny)
        end
    else
        stageSelf._bannerBounds = nil
        stageSelf._bannerLabel = nil
    end
end

local function drawAlertBadge(layer, stageSelf, alpha)
    if stageSelf._alertActive ~= true then return end
    local pulse = 0.68 + 0.32 * sin(nowMillis() * 0.009)
    local label = "ALERT"
    local fontTiny = UIFont.Tiny or UIFont.Small
    local bw = max(48, floor(measureTextW(label, fontTiny) + 18))
    local bx, by = layer.width - bw - 10, 8
    layer:drawRect(bx, by, bw, 18, alpha * 0.84, 0.14, 0.02, 0.02)
    layer:drawRectBorder(bx, by, bw, 18, alpha * (0.65 + 0.35 * pulse), 0.96, 0.28, 0.24)
    layer:drawRect(bx + 6, by + 7, 4, 4, alpha * pulse, 0.98, 0.30, 0.24)
    layer:drawText(label, bx + 14, by + 2, 0.98, 0.86, 0.84, alpha, fontTiny)
end

local function drawPageEdgeTabs(layer, stageSelf, accent, alpha)
    if stageSelf:pageCount() <= 1 then return end
    local midY, tabW, tabH = floor(layer.height * 0.5) - 22, 22, 44
    local hovL, hovR = stageSelf._hoveredAction == "prev", stageSelf._hoveredAction == "next"
    layer:drawRect(4, midY, tabW, tabH, alpha * (hovL and 0.86 or 0.48), 0.015, 0.026, 0.030)
    layer:drawRectBorder(4, midY, tabW, tabH, alpha * (hovL and 0.92 or 0.42), accent.r, accent.g, accent.b)
    layer:drawTextCentre("<", 4 + floor(tabW * 0.5), midY + 13, accent.r, accent.g, accent.b, alpha, UIFont.Medium or UIFont.Small)
    layer:drawRect(layer.width - tabW - 4, midY, tabW, tabH, alpha * (hovR and 0.86 or 0.48), 0.015, 0.026, 0.030)
    layer:drawRectBorder(layer.width - tabW - 4, midY, tabW, tabH, alpha * (hovR and 0.92 or 0.42), accent.r, accent.g, accent.b)
    layer:drawTextCentre(">", layer.width - 4 - floor(tabW * 0.5), midY + 13, accent.r, accent.g, accent.b, alpha, UIFont.Medium or UIFont.Small)
end

function Overlay.Render(layer, stageSelf)
    local baseAlpha = stageSelf:getContentOpacity()
    if baseAlpha <= 0.001 then return end
    local now = nowMillis()
    local dt = clamp01((now - (tonumber(stageSelf._animLastAt) or now)) * 0.001)
    if dt > 0.05 then dt = 0.05 end
    stageSelf._animLastAt = now

    local alpha = baseAlpha * max(0, min(1, (stageSelf:entranceProgress() - 0.18) / 0.82))
    if alpha <= 0.001 then return end
    local accent = stageSelf:getAccentColor()
    local activeID = tostring(stageSelf.activeActorID or "")
    local slots = stageSelf.slots or {}
    local enterElapsed = stageSelf._entranceStartAt and (now - stageSelf._entranceStartAt) or nil

    local railW = max(1, layer.width - 6)
    layer:drawRect(3, layer.height - 2, railW, 1, alpha * 0.35, accent.r, accent.g, accent.b)
    local railPhase = (now % 6000) / 6000
    local sheenW = max(36, floor(railW * 0.16))
    layer:drawRect(3 + floor((railW - sheenW) * railPhase), layer.height - 2, sheenW, 1,
        alpha * 0.32 * sin(railPhase * 3.14159),
        min(1, accent.r + 0.25), min(1, accent.g + 0.25), min(1, accent.b + 0.25))

    local menuOpen = (stageSelf.actionMenuOpen == true and stageSelf.editMode ~= true)
    local menuProgress, isClosing, calloutSlot = 0, false, nil
    if menuOpen then
        for i = 1, #slots do
            local s = slots[i]
            if s and ((s.actorID == activeID) or (activeID == "" and i == 1)) then calloutSlot = s; break end
        end
        if calloutSlot then
            local elapsed = now - (tonumber(stageSelf._menuOpenAt) or 0)
            menuProgress = (stageSelf._menuOpenAt and elapsed < Overlay.MENU_OPEN_MS)
                and clamp01(elapsed / Overlay.MENU_OPEN_MS) or 1
        end
    elseif stageSelf._closingSlot and stageSelf._menuCloseAt and stageSelf.editMode ~= true then
        local elapsed = now - (tonumber(stageSelf._menuCloseAt) or 0)
        if elapsed < Overlay.MENU_CLOSE_MS then
            isClosing, calloutSlot = true, stageSelf._closingSlot
            menuProgress = 1 - easeOutCubic(clamp01(elapsed / Overlay.MENU_CLOSE_MS))
        else
            stageSelf._closingSlot, stageSelf._menuCloseAt = nil, nil
        end
    end

    if calloutSlot and menuProgress > 0.005 then
        layer:drawRect(3, 0, railW, layer.height - 2, alpha * 0.14 * easeOutCubic(menuProgress), 0.0, 0.01, 0.02)
    end
    for i = 1, #slots do
        local slot = slots[i]
        if slot and slot.bounds then
            clearSlotActionBounds(slot)
            Overlay.Internal.drawFloatingTag(layer, stageSelf, slot, i, #slots,
                (slot.actorID == activeID) or (activeID == "" and i == 1),
                stageSelf._hoveredSlot == i, accent, alpha, now, dt, enterElapsed)
        end
    end
    if calloutSlot and menuProgress > 0.005 then
        Overlay.Internal.drawShoulderCallout(layer, stageSelf, calloutSlot, accent, alpha, menuProgress, now, isClosing)
    end
    drawFactionBannerFlag(layer, stageSelf, slots, accent, alpha, now, enterElapsed)
    drawAlertBadge(layer, stageSelf, alpha)
    drawPageEdgeTabs(layer, stageSelf, accent, alpha)
end

return Overlay
