-- Cinematic full-stage overlay for PsychopatzConversationSquadStage.
-- Features:
--   * Zero wasted bottom bar: compact floating mood-accented name tags sit lightly
--     over the stage edge so the full panoramic scene breathes edge-to-edge.
--   * Pure cinematic default: action buttons stay hidden until you click an NPC.
--   * Shoulder-anchored Tactical Callout: clicking an NPC animates a sleek glass
--     callout beside their shoulder with an angled leader line, pulsing reticle,
--     smart left/right screen-edge flipping, vector icons, and hover highlights.
-- Zero per-frame allocations on settled frames, Kahlua2-safe Lua 5.1.

local CoreBanners = require "PsychopatzCore/Actors/PsychopatzFactionBanners"
local CoreBannerRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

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

local function drawCornerBrackets(panel, x, y, w, h, len, spread, r, g, b, a)
    local bx0, by0 = x - spread, y - spread
    local bx1, by1 = x + w + spread, y + h + spread
    -- Top-left
    panel:drawRect(bx0, by0, len, 1, a, r, g, b)
    panel:drawRect(bx0, by0, 1, len, a, r, g, b)
    -- Top-right
    panel:drawRect(bx1 - len, by0, len, 1, a, r, g, b)
    panel:drawRect(bx1 - 1, by0, 1, len, a, r, g, b)
    -- Bottom-left
    panel:drawRect(bx0, by1 - 1, len, 1, a, r, g, b)
    panel:drawRect(bx0, by1 - len, 1, len, a, r, g, b)
    -- Bottom-right
    panel:drawRect(bx1 - len, by1 - 1, len, 1, a, r, g, b)
    panel:drawRect(bx1 - 1, by1 - len, 1, len, a, r, g, b)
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

-- Distinct high-contrast color coding per NPC role type (independent from character name ivory).
local function roleAccentRGB(roleText, mood, fallbackAccent)
    local lr = string.lower(tostring(roleText or ""))
    if lr:find("merchant", 1, true) or lr:find("trader", 1, true) or lr:find("shop", 1, true) or lr:find("broker", 1, true) then
        return 0.98, 0.78, 0.28 -- Warm gold
    elseif lr:find("guard", 1, true) or lr:find("sentry", 1, true) or lr:find("soldier", 1, true) or lr:find("security", 1, true) or lr:find("patrol", 1, true) then
        return 0.44, 0.78, 0.98 -- Steel sky blue
    elseif lr:find("medic", 1, true) or lr:find("doctor", 1, true) or lr:find("nurse", 1, true) or lr:find("doc", 1, true) then
        return 0.36, 0.92, 0.66 -- Crisp mint
    elseif lr:find("mechanic", 1, true) or lr:find("engineer", 1, true) or lr:find("scav", 1, true) or lr:find("tech", 1, true) or lr:find("smith", 1, true) then
        return 0.98, 0.58, 0.28 -- Copper tangerine
    elseif lr:find("leader", 1, true) or lr:find("captain", 1, true) or lr:find("boss", 1, true) or lr:find("chief", 1, true) then
        return 0.96, 0.84, 0.44 -- Royal pale gold
    elseif lr:find("raider", 1, true) or lr:find("bandit", 1, true) or lr:find("hostile", 1, true) or lr:find("looter", 1, true) then
        return 0.96, 0.32, 0.30 -- Crimson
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

-- Crisp vector X icon (zero font-glyph risk).
local function drawCloseIcon(panel, cx, cy, r, g, b, a)
    for i = -3, 3 do
        panel:drawRect(cx + i, cy + i, 1, 1, a, r, g, b)
        panel:drawRect(cx + i, cy - i, 1, 1, a, r, g, b)
    end
end

-- Crisp vector speech/play chevron for Talk pill.
local function drawTalkIcon(panel, x, cy, r, g, b, a)
    panel:drawRect(x, cy - 3, 1, 7, a, r, g, b)
    panel:drawRect(x + 1, cy - 2, 1, 5, a, r, g, b)
    panel:drawRect(x + 2, cy - 1, 1, 3, a, r, g, b)
    panel:drawRect(x + 3, cy, 1, 1, a, r, g, b)
end

-- Crisp vector diamond badge for View Character pill.
local function drawInspectIcon(panel, cx, cy, r, g, b, a)
    panel:drawRect(cx, cy - 3, 1, 7, a, r, g, b)
    panel:drawRect(cx - 1, cy - 2, 3, 5, a, r, g, b)
    panel:drawRect(cx - 2, cy - 1, 5, 3, a, r, g, b)
    panel:drawRect(cx, cy - 1, 1, 3, a * 0.9, 0.02, 0.04, 0.05)
end

-- Draws a horizontal/angled 1px leader connector using pure drawRect segments.
local function drawLeaderLine(panel, x1, y1, x2, y2, w, r, g, b, a)
    local steps = max(4, math.abs(x2 - x1))
    local dx = (x2 - x1) / steps
    local dy = (y2 - y1) / steps
    for s = 0, steps do
        panel:drawRect(floor(x1 + dx * s), floor(y1 + dy * s), w, 1, a, r, g, b)
    end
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

-- Generic non-informative role placeholders hidden so only real knowledge labels appear.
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

-- Resolves ONLY NPC display name (with surname/nickname if known) + role subtitle.
-- Faction name lives in the top header & hanging banner (NOT crammed into every NPC tag).
local function resolveKnowledgeDisplay(slot)
    local baseName, parsedRole = splitLabelAndRole(slot.displayName or "Stranger")
    if baseName == "" then baseName = "Stranger" end
    local rolePart = parsedRole
    if rolePart == "" then
        rolePart = cleanRoleLabel(slot.role)
    end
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

-- Delegates faction banner resolution to the single canonical Core renderer helper.
local function resolveFactionBannerInfo(stageSelf, slots)
    local spec = stageSelf.owner and stageSelf.owner.spec or nil
    local ctx = spec and spec.context or nil
    local actorIDs = {}
    for i = 1, #slots do
        local s = slots[i]
        if s and s.actorID and s.actorID ~= "" then
            actorIDs[#actorIDs + 1] = s.actorID
        end
    end
    if type(CoreBannerRenderer.ResolveBannerCached) == "function" then
        return CoreBannerRenderer.ResolveBannerCached(stageSelf, spec, ctx, actorIDs)
    end
    return CoreBannerRenderer.ResolveBanner({
        factionKnown = (stageSelf.factionKnown == true)
            or (spec and spec.factionKnown == true)
            or (ctx and ctx.factionKnown == true),
        factionName = stageSelf.factionName
            or (spec and spec.factionName)
            or (ctx and ctx.factionName),
        factionPresentation = stageSelf.factionPresentation
            or (spec and spec.factionPresentation)
            or (ctx and ctx.factionPresentation),
        factionBanner = stageSelf.factionBanner
            or (spec and spec.factionBanner)
            or (ctx and ctx.factionBanner),
        factionColor = stageSelf.factionColor
            or (spec and spec.factionColor)
            or (ctx and ctx.factionColor),
        actorIDs = actorIDs,
    })
end

-- Responsive tag height so callout safe zone & tags stay synchronized across resize.
local function computeTagHeight(layer, hasStacked)
    if hasStacked then
        return (layer.height < 210) and 30 or Overlay.TAG_H_STACKED
    end
    return (layer.height < 210) and 19 or Overlay.TAG_H
end

-- Compute the shoulder anchor & 4-quadrant auto-flipping callout rect in
-- overlayLayer-local coordinates. Guarantees:
--   * Never clips outside [edgePad..layer.width-edgePad] or above floating tags.
--   * Automatically flips left/right AND up/down away from screen edges.
--   * Scales padding, button height, and width cleanly down to 320x174 compact panels.
--   * Leader stub always meets the card's vertical edge cleanly.
local function computeCalloutGeometry(layer, slot, isFront, progress)
    local b = slot.bounds
    local layerTop = tonumber(layer.y) or 0
    local relY = b.y - layerTop
    local cx = slot.cx or (b.x + floor(b.w * 0.5))
    local edgePad = 8
    local tagH = computeTagHeight(layer, true)
    local bottomLimit = max(edgePad + 64, layer.height - tagH - 10)
    local availH = max(64, bottomLimit - edgePad)
    local compact = (layer.height < 240) or (layer.width < 460)

    -- Shoulder height matches SquadStage camera framing (active hero closer/larger).
    local shoulderY = relY + floor(b.h * (isFront and 0.28 or 0.33))
    shoulderY = max(edgePad + 16, min(bottomLimit - 16, shoulderY))
    local bodyHalfW = floor(min(b.w * 0.22, b.h * 0.125))
    bodyHalfW = max(18, min(64, bodyHalfW))

    local fontSmall = UIFont.Small
    local talkLabel = "Talk"
    local viewLabel = "View Character"
    local rawName, knownRole = resolveKnowledgeDisplay(slot)
    local roleText = string.upper(knownRole)

    local btnH = compact and max(20, min(22, floor(availH * 0.18))) or Overlay.BTN_H
    local btnGap = compact and 3 or Overlay.BTN_GAP
    local padX = compact and 6 or 8
    local padY = compact and 4 or 6
    local headerH = (roleText ~= "" and availH >= 112) and (compact and 30 or 34) or (compact and 21 or 24)
    local showRole = (roleText ~= "" and availH >= 112)
    local menuH = headerH + padY + btnH + btnGap + btnH + padY + 2
    if menuH > availH then
        -- Last-resort safety clamp on extremely short panes while keeping buttons clickable.
        showRole = false
        headerH = 20
        padY = 3
        btnGap = 2
        btnH = max(18, floor((availH - headerH - padY * 2 - btnGap - 2) * 0.5))
        menuH = headerH + padY + btnH + btnGap + btnH + padY + 2
    end

    local desiredW = max(
        measureTextW(talkLabel, fontSmall) + 34,
        measureTextW(viewLabel, fontSmall) + 34,
        measureTextW(rawName, fontSmall) + 34,
        showRole and (measureTextW(roleText, UIFont.Tiny or fontSmall) + 26) or 0,
        compact and 136 or 148
    )
    local maxW = max(122, layer.width - edgePad * 2)
    local menuW = min(210, min(maxW, max(122, floor(desiredW))))
    local bendX = compact and 10 or 14
    local bendY = compact and 8 or 12
    local stubX = compact and 10 or 16

    -- Horizontal auto-flip: pick the side that fits cleanly, or whichever side has more room.
    local spaceRight = (layer.width - edgePad) - (cx + bodyHalfW)
    local spaceLeft = (cx - bodyHalfW) - edgePad
    local neededW = menuW + bendX + stubX
    local openRight
    if spaceRight >= neededW then
        openRight = true
    elseif spaceLeft >= neededW then
        openRight = false
    else
        openRight = (spaceRight >= spaceLeft)
        local bestSpace = max(spaceRight, spaceLeft)
        if bestSpace - bendX - stubX >= 122 then
            menuW = min(menuW, floor(bestSpace - bendX - stubX))
        end
    end

    local slidePx = floor((1 - progress) * (compact and 6 or 10))
    local dir = openRight and 1 or -1
    local reticleX = max(edgePad + 4, min(layer.width - edgePad - 4, cx + dir * bodyHalfW))
    local elbowX = max(edgePad, min(layer.width - edgePad, reticleX + dir * bendX))
    local menuEdgeX = elbowX + dir * (stubX - slidePx)
    local menuX = openRight and menuEdgeX or (menuEdgeX - menuW)
    menuX = max(edgePad, min(layer.width - menuW - edgePad, menuX))

    -- Vertical auto-flip: flip UP away from bottom edge, flip DOWN away from top edge.
    local preferY = shoulderY - floor(menuH * 0.35)
    local flipMode = "mid"
    local menuY
    if preferY < edgePad then
        flipMode = "down"
        menuY = min(bottomLimit - menuH, shoulderY + bendY)
    elseif preferY + menuH > bottomLimit then
        flipMode = "up"
        menuY = max(edgePad, shoulderY - menuH + 10)
    else
        menuY = preferY
    end
    menuY = max(edgePad, min(bottomLimit - menuH, menuY))

    -- Anchor the elbow Y to match the flip direction and clamp so it always hits the card border.
    local rawElbowY = (flipMode == "down") and (shoulderY + bendY) or (shoulderY - bendY)
    local elbowY = max(menuY + 6, min(menuY + menuH - 6, rawElbowY))

    local nameMaxW = menuW - (openRight and 34 or 32)
    local nameText = truncateText(rawName, nameMaxW, fontSmall)
    local roleDisplay = showRole and truncateText(roleText, menuW - 22, UIFont.Tiny or fontSmall) or ""
    local viewText = truncateText(viewLabel, menuW - padX * 2 - 24, fontSmall)

    return {
        reticleX = reticleX,
        reticleY = shoulderY,
        elbowX = elbowX,
        elbowY = elbowY,
        menuEdgeX = openRight and menuX or (menuX + menuW),
        menuX = menuX,
        menuY = menuY,
        menuW = menuW,
        menuH = menuH,
        headerH = headerH,
        btnH = btnH,
        btnGap = btnGap,
        padX = padX,
        padY = padY,
        openRight = openRight,
        flipMode = flipMode,
        showRole = showRole,
        nameText = nameText,
        roleText = roleDisplay,
        talkLabel = talkLabel,
        viewLabel = viewText,
    }
end

local function drawFloatingTag(layer, stageSelf, slot, idx, count, isActive, isHovered, accent, alpha, now, dt, enterElapsed)
    local b = slot.bounds
    local cx = slot.cx or (b.x + floor(b.w * 0.5))
    local rawName, knownRole = resolveKnowledgeDisplay(slot)
    local hasRole = knownRole ~= ""
    local fontSmall = UIFont.Small
    local fontTiny = UIFont.Tiny or UIFont.Small
    local roleUpper = hasRole and string.upper(knownRole) or ""
    local nameW = measureTextW(rawName, fontSmall)
    local roleW = hasRole and measureTextW(roleUpper, fontTiny) or 0
    local sideMargin = (stageSelf:pageCount() > 1) and 30 or 10
    local tagGap = (count >= 5) and 4 or 6
    local maxPerSlot = max(56, floor((layer.width - sideMargin * 2 - tagGap * max(0, count - 1)) / max(1, count)))
    local contentW = max(nameW, roleW) + (stageSelf._alertActive == true and 28 or 24)
    local desiredW = max(floor(contentW), floor(b.w * 0.44))
    local tagW = max(56, min(220, min(maxPerSlot, desiredW)))
    local tagH = computeTagHeight(layer, hasRole)

    -- Smooth staggered entrance glide + continuous hover/active elevation lerp.
    local enterP = (enterElapsed ~= nil)
        and easeOutCubic(clamp01((enterElapsed - (idx - 1) * Overlay.TAG_STAGGER_MS) / Overlay.TAG_ENTER_MS)) or 1
    local liftTarget = isActive and 1.0 or (isHovered and 0.65 or 0.0)
    local prevLift = tonumber(slot._tagLift) or liftTarget
    local k = clamp01(dt * 14)
    local lift = prevLift + (liftTarget - prevLift) * k
    slot._tagLift = lift
    local tagAlpha = alpha * enterP
    if tagAlpha <= 0.004 then return end

    local px = max(sideMargin, min(layer.width - sideMargin - tagW, cx - floor(tagW * 0.5)))
    local py = layer.height - tagH - 6 - floor(lift * 3) + floor((1 - enterP) * 14)
    setRect(slot, "plateBounds", px, py, tagW, tagH)

    local padSide = (stageSelf._alertActive == true) and 14 or 8
    local nameText = truncateText(rawName, tagW - padSide * 2, fontSmall)
    local roleText = hasRole and truncateText(roleUpper, tagW - 14, fontTiny) or ""
    local ar, ag, ab = moodAccentRGB(slot.mood, accent)
    local rr, rg, rb = ar, ag, ab
    if hasRole then
        rr, rg, rb = roleAccentRGB(knownRole, slot.mood, accent)
    end
    local lit = isActive or isHovered
    local bgA = tagAlpha * (0.48 + lift * 0.36)
    -- Sleek smoked-glass stacked plate (zero clutter, zero duplicate faction name).
    layer:drawRect(px, py, tagW, tagH, bgA, 0.012, 0.020, 0.024)
    if hasRole and isActive then
        layer:drawRect(px, py, tagW, 1, tagAlpha * 0.36, 0.96, 0.98, 0.96)
    end
    if stageSelf._alertActive == true then
        local ap = 0.60 + 0.40 * sin(now * 0.009)
        layer:drawRect(px + 6, py + floor(tagH * 0.5) - 2, 4, 4, tagAlpha * ap, 0.96, 0.24, 0.22)
    end
    -- Smoothly morphing bottom accent rail tinted to role/mood color.
    local railFrac = 0.34 + lift * 0.66
    local railW = max(10, floor(tagW * railFrac))
    local railX = px + floor((tagW - railW) * 0.5)
    layer:drawRect(railX, py + tagH - 2, railW, isActive and 2 or 1,
        tagAlpha * (0.46 + lift * 0.52), rr, rg, rb)
    if isActive then
        layer:drawRect(px, py, 2, tagH, tagAlpha * 0.95, rr, rg, rb)
        local phase = (now % 4200) / 4200
        if phase < 0.34 then
            local sp = phase / 0.34
            local glintW = max(14, floor(tagW * 0.22))
            local gx = px + floor((tagW - glintW) * sp)
            layer:drawRect(gx, py + tagH - 2, glintW, 2, tagAlpha * 0.58 * sin(sp * 3.14159), 1.0, 0.98, 0.92)
        end
    elseif isHovered then
        layer:drawRectBorder(px, py, tagW, tagH, tagAlpha * 0.38, rr, rg, rb)
    end
    if hasRole then
        -- Row 1: Crisp bright ivory Name (clear contrast vs color-coded role below!)
        layer:drawTextCentre(nameText, px + floor(tagW * 0.5), py + 3,
            lit and 0.99 or 0.84, lit and 0.99 or 0.86, lit and 0.97 or 0.83,
            tagAlpha * (lit and 1.0 or 0.86), fontSmall)
        local sepW = min(tagW - 22, max(20, floor(roleW + 8)))
        layer:drawRect(px + floor((tagW - sepW) * 0.5), py + floor(tagH * 0.51), sepW, 1,
            tagAlpha * (isActive and 0.30 or 0.16), rr, rg, rb)
        -- Row 2: Color-coded NPC role label (Gold=Merchant, Sky=Guard, Mint=Medic, etc.)
        layer:drawTextCentre(roleText, px + floor(tagW * 0.5), py + floor(tagH * 0.52) + 2,
            rr, rg, rb, tagAlpha * (lit and 0.98 or 0.78), fontTiny)
    else
        local textY = py + max(1, floor((tagH - 14) * 0.5))
        layer:drawTextCentre(nameText, px + floor(tagW * 0.5), textY,
            lit and 0.97 or 0.76, lit and 0.98 or 0.79, lit and 0.96 or 0.77,
            tagAlpha * (lit and 1.0 or 0.80), fontSmall)
    end
end

local function drawShoulderCallout(layer, stageSelf, slot, accent, baseAlpha, progress, now, isClosing)
    local fontSmall = UIFont.Small
    local fontTiny = UIFont.Tiny or UIFont.Small
    if progress <= 0.005 then
        if not isClosing then clearSlotActionBounds(slot) end
        return
    end
    local _, calloutRole = resolveKnowledgeDisplay(slot)
    local ar, ag, ab
    if calloutRole ~= "" then
        ar, ag, ab = roleAccentRGB(calloutRole, slot.mood, accent)
    else
        ar, ag, ab = moodAccentRGB(slot.mood, accent)
    end
    local lockP = easeOutCubic(segProgress(progress, 0.0, 0.38))
    local lineP = easeOutCubic(segProgress(progress, 0.14, 0.62))
    local cardP = easeOutCubic(segProgress(progress, 0.36, 0.90))
    local btn1P = easeOutCubic(segProgress(progress, 0.50, 0.94))
    local btn2P = easeOutCubic(segProgress(progress, 0.62, 1.00))
    local a = baseAlpha * lockP
    local cardA = baseAlpha * cardP
    local g = computeCalloutGeometry(layer, slot, slot.isFront == true, cardP)
    local pulse = 0.72 + 0.28 * sin(now * 0.006)

    -- 1. Expanding click-ripple lock ring + pulsing tactical shoulder reticle.
    if not isClosing and progress < 0.92 then
        local rp = segProgress(progress, 0.0, 0.92)
        local rr = 5 + floor(easeOutCubic(rp) * 16)
        layer:drawRectBorder(g.reticleX - rr, g.reticleY - rr, rr * 2 + 1, rr * 2 + 1,
            baseAlpha * (1 - rp) * 0.58, ar, ag, ab)
    end
    layer:drawRect(g.reticleX - 4, g.reticleY - 4, 9, 9, a * 0.22 * pulse, ar, ag, ab)
    layer:drawRectBorder(g.reticleX - 4, g.reticleY - 4, 9, 9, a * 0.85 * pulse, ar, ag, ab)
    layer:drawRect(g.reticleX - 1, g.reticleY - 1, 3, 3, a * 0.98, 0.98, 0.99, 0.98)

    -- 2. Animated 2-segment angled leader line tracing outward from the reticle.
    if lineP > 0.01 then
        local diagP = clamp01(lineP * 1.85)
        local ex = floor(g.reticleX + (g.elbowX - g.reticleX) * diagP)
        local ey = floor(g.reticleY + (g.elbowY - g.reticleY) * diagP)
        drawLeaderLine(layer, g.reticleX, g.reticleY, ex, ey, 1, ar, ag, ab, baseAlpha * lineP * 0.88)
        if diagP >= 0.99 then
            local stubP = clamp01((lineP - 0.52) / 0.48)
            local tx = floor(g.elbowX + (g.menuEdgeX - g.elbowX) * stubP)
            local stubLeft = min(g.elbowX, tx)
            local stubW = max(1, math.abs(tx - g.elbowX))
            layer:drawRect(stubLeft, g.elbowY, stubW, 1, baseAlpha * lineP * 0.88, ar, ag, ab)
        end
    end

    if cardA <= 0.005 then
        if not isClosing then clearSlotActionBounds(slot) end
        return
    end

    -- 3. Unfolding smoked-glass tactical callout card with snapping corner brackets.
    local mx, my, mw, mh = g.menuX, g.menuY, g.menuW, g.menuH
    local drawH = max(8, floor(mh * (0.28 + 0.72 * cardP)))
    local drawY = g.elbowY - floor((g.elbowY - my) * (drawH / max(1, mh)))
    drawY = max(my, min(my + mh - drawH, drawY))
    if not isClosing then
        setRect(slot, "menuBounds", mx, my, mw, mh)
    end
    layer:drawRect(mx + 3, drawY + 4, mw, drawH, cardA * 0.42, 0.0, 0.0, 0.0)
    layer:drawRect(mx, drawY, mw, drawH, cardA * 0.90, 0.014, 0.024, 0.028)
    layer:drawRectBorder(mx, drawY, mw, drawH, cardA * 0.72, ar, ag, ab)
    -- Bright anchor-side vertical edge bar + crisp top highlight.
    local edgeX = g.openRight and mx or (mx + mw - 3)
    layer:drawRect(edgeX, drawY, 3, drawH, cardA * 0.96, ar, ag, ab)
    layer:drawRect(mx, drawY, mw, 1, cardA * 0.45, 0.92, 0.98, 0.96)
    -- Snap-in tactical corner brackets around the card.
    local spread = floor((1 - cardP) * 5)
    drawCornerBrackets(layer, mx, drawY, mw, drawH, 7, spread, ar, ag, ab, cardA * (0.58 + 0.28 * pulse))

    if cardP < 0.45 then return end

    -- 4. Callout header (Name + Role + close X button).
    local textX = mx + (g.openRight and 11 or 9)
    layer:drawText(g.nameText, textX, my + (g.showRole and 4 or 3), 0.97, 0.99, 0.96, cardA, fontSmall)
    if g.showRole then
        layer:drawText(g.roleText, textX, my + 17, ar, ag, ab, cardA * 0.90, fontTiny)
    end
    local closeSize = (g.headerH <= 21) and 14 or 16
    local closeX = mx + mw - closeSize - (g.openRight and 4 or 7)
    local closeY = my + floor((g.headerH - closeSize) * 0.5) - (g.showRole and 4 or 0)
    closeY = max(my + 2, closeY)
    if not isClosing then
        setRect(slot, "closeBounds", closeX, closeY, closeSize, closeSize)
    end
    local hovClose = (not isClosing) and (stageSelf._hoveredAction == "close")
    if hovClose then
        layer:drawRect(closeX, closeY, closeSize, closeSize, cardA * 0.32, ar, ag, ab)
    end
    drawCloseIcon(layer, closeX + floor(closeSize * 0.5), closeY + floor(closeSize * 0.5),
        hovClose and 1.0 or 0.76, hovClose and 1.0 or 0.80, hovClose and 1.0 or 0.80, cardA * (hovClose and 0.98 or 0.72))

    -- Subtle divider under header.
    local divY = my + g.headerH
    layer:drawRect(mx + 8, divY, floor((mw - 16) * cardP), 1, cardA * 0.24, ar, ag, ab)

    -- 5. Stacked sleek action pills with staggered slide-in & hover shimmer sweep.
    local bx = mx + g.padX
    local bw = mw - g.padX * 2
    local bh = g.btnH
    local talkY = divY + g.padY
    local viewY = talkY + bh + g.btnGap
    local btnTextOff = max(1, floor((bh - 14) * 0.5))
    local dir = g.openRight and 1 or -1
    if not isClosing then
        setRect(slot, "talkBounds", bx, talkY, bw, bh)
        setRect(slot, "viewCharBounds", bx, viewY, bw, bh)
    end

    local b1A = baseAlpha * btn1P
    if b1A > 0.01 and (drawY + drawH) >= (talkY + bh) then
        local b1X = bx - floor((1 - btn1P) * 8 * dir)
        local hovTalk = (not isClosing) and (stageSelf._hoveredAction == "talk")
        layer:drawRect(b1X, talkY, bw, bh, b1A * (hovTalk and 0.98 or 0.88),
            hovTalk and 0.08 or 0.04, hovTalk and 0.32 or 0.21, hovTalk and 0.29 or 0.20)
        layer:drawRectBorder(b1X, talkY, bw, bh, b1A * (hovTalk and 0.98 or 0.72),
            hovTalk and 0.50 or ar, hovTalk and 0.96 or ag, hovTalk and 0.86 or ab)
        if hovTalk then
            layer:drawRect(b1X, talkY, 3, bh, b1A, 0.58, 1.0, 0.90)
            local sw = clamp01((now - (tonumber(stageSelf._hoveredActionAt) or 0)) / Overlay.HOVER_SWEEP_MS)
            if sw < 1 then
                local glintW = max(14, floor(bw * 0.24))
                layer:drawRect(b1X + floor((bw - glintW) * sw), talkY + 1, glintW, bh - 2,
                    b1A * 0.22 * sin(sw * 3.14159), 0.72, 1.0, 0.94)
            end
        end
        drawTalkIcon(layer, b1X + 9, talkY + floor(bh * 0.5),
            hovTalk and 0.65 or ar, hovTalk and 1.0 or ag, hovTalk and 0.92 or ab, b1A)
        layer:drawText(g.talkLabel, b1X + 21, talkY + btnTextOff, 0.98, 1.0, 0.98, b1A, fontSmall)
    end

    local b2A = baseAlpha * btn2P
    if b2A > 0.01 and (drawY + drawH) >= (viewY + bh) then
        local b2X = bx - floor((1 - btn2P) * 8 * dir)
        local hovView = (not isClosing) and (stageSelf._hoveredAction == "view")
        layer:drawRect(b2X, viewY, bw, bh, b2A * (hovView and 0.96 or 0.82),
            hovView and 0.06 or 0.025, hovView and 0.14 or 0.065, hovView and 0.17 or 0.082)
        layer:drawRectBorder(b2X, viewY, bw, bh, b2A * (hovView and 0.92 or 0.48),
            ar, ag, ab)
        if hovView then
            layer:drawRect(b2X, viewY, 3, bh, b2A, ar, ag, ab)
            local sw = clamp01((now - (tonumber(stageSelf._hoveredActionAt) or 0)) / Overlay.HOVER_SWEEP_MS)
            if sw < 1 then
                local glintW = max(14, floor(bw * 0.24))
                layer:drawRect(b2X + floor((bw - glintW) * sw), viewY + 1, glintW, bh - 2,
                    b2A * 0.18 * sin(sw * 3.14159), ar, ag, ab)
            end
        end
        drawInspectIcon(layer, b2X + 11, viewY + floor(bh * 0.5),
            hovView and 1.0 or ar, hovView and 1.0 or ag, hovView and 1.0 or ab, b2A * 0.95)
        layer:drawText(g.viewLabel, b2X + 21, viewY + btnTextOff,
            hovView and 0.98 or 0.88, hovView and 1.0 or 0.93, hovView and 0.98 or 0.93, b2A, fontSmall)
    end
end

-- Delegates hanging animated faction banner rendering to the single
-- canonical PsychopatzFactionBannerRenderer pipeline (zero duplicate renderer).
local function drawFactionBannerFlag(layer, stageSelf, slots, accent, alpha, now, enterElapsed)
    local info = resolveFactionBannerInfo(stageSelf, slots)
    if not info or layer.height < 140 then
        stageSelf._bannerBounds = nil
        stageSelf._bannerLabel = nil
        return
    end
    local dropP = (enterElapsed ~= nil)
        and easeOutCubic(clamp01(enterElapsed / Overlay.BANNER_DROP_MS)) or 1
    local compact = (layer.height < 230) or (layer.width < 480)
    local flagW = compact and 38 or 48
    local fullH = compact and 48 or 64
    local env = stageSelf.backdropState and stageSelf.backdropState.env or nil
    local wind = max(0.15, min(1.0, tonumber(env and env.windIntensity) or 0.22))

    local drawn, bounds = CoreBannerRenderer.DrawBanner(layer, info.banner, 14, 4, flagW, fullH, {
        alpha = alpha,
        dropProgress = dropP,
        wind = wind,
        nowMs = now,
        accentColor = info.accentColor,
        fallbackGlyph = info.glyph,
        useBannerBackground = true,
    })
    if drawn and bounds then
        stageSelf._bannerBounds = bounds
        stageSelf._bannerLabel = info.name
        if stageSelf._hoveredAction == "banner" and info.name ~= "" then
            local fontTiny = UIFont.Tiny or UIFont.Small
            local tipW = max(68, floor(measureTextW(info.name, fontTiny) + 16))
            local tipH = 18
            local tipX = bounds.x + bounds.w + 8
            local tipY = bounds.y + 8
            local ac = info.accentColor or accent
            layer:drawRect(tipX, tipY, tipW, tipH, alpha * 0.90, 0.014, 0.024, 0.028)
            layer:drawRectBorder(tipX, tipY, tipW, tipH, alpha * 0.72, ac.r or 0.9, ac.g or 0.6, ac.b or 0.25)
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
    local bh = 18
    local bx = layer.width - bw - 10
    local by = 8
    layer:drawRect(bx, by, bw, bh, alpha * 0.84, 0.14, 0.02, 0.02)
    layer:drawRectBorder(bx, by, bw, bh, alpha * (0.65 + 0.35 * pulse), 0.96, 0.28, 0.24)
    layer:drawRect(bx + 6, by + 7, 4, 4, alpha * pulse, 0.98, 0.30, 0.24)
    layer:drawText(label, bx + 14, by + 2, 0.98, 0.86, 0.84, alpha, fontTiny)
end

local function drawPageEdgeTabs(layer, stageSelf, accent, alpha)
    if stageSelf:pageCount() <= 1 then return end
    local midY = floor(layer.height * 0.5) - 22
    local tabW, tabH = 22, 44
    local hovL = stageSelf._hoveredAction == "prev"
    local hovR = stageSelf._hoveredAction == "next"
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
    local lastAt = tonumber(stageSelf._animLastAt) or now
    local dt = clamp01((now - lastAt) * 0.001)
    if dt > 0.05 then dt = 0.05 end
    stageSelf._animLastAt = now

    local ep = stageSelf:entranceProgress()
    local alpha = baseAlpha * max(0, min(1, (ep - 0.18) / 0.82))
    if alpha <= 0.001 then return end
    local accent = stageSelf:getAccentColor()
    local activeID = tostring(stageSelf.activeActorID or "")
    local slots = stageSelf.slots or {}
    local activeSlot = nil
    local enterElapsed = stageSelf._entranceStartAt and (now - stageSelf._entranceStartAt) or nil

    -- Subtle cinematic bottom rail line with slow ambient pulse glint.
    local railW = max(1, layer.width - 6)
    layer:drawRect(3, layer.height - 2, railW, 1, alpha * 0.35, accent.r, accent.g, accent.b)
    local railPhase = (now % 6000) / 6000
    local sheenW = max(36, floor(railW * 0.16))
    local sheenX = 3 + floor((railW - sheenW) * railPhase)
    layer:drawRect(sheenX, layer.height - 2, sheenW, 1, alpha * 0.32 * sin(railPhase * 3.14159),
        min(1, accent.r + 0.25), min(1, accent.g + 0.25), min(1, accent.b + 0.25))

    local menuOpen = (stageSelf.actionMenuOpen == true and stageSelf.editMode ~= true)
    local menuProgress = 0
    local isClosing = false
    local calloutSlot = nil

    if menuOpen then
        for i = 1, #slots do
            local s = slots[i]
            if s and ((s.actorID == activeID) or (activeID == "" and i == 1)) then
                calloutSlot = s
                break
            end
        end
        if calloutSlot then
            local elapsed = now - (tonumber(stageSelf._menuOpenAt) or 0)
            menuProgress = (stageSelf._menuOpenAt and elapsed < Overlay.MENU_OPEN_MS)
                and clamp01(elapsed / Overlay.MENU_OPEN_MS) or 1
        end
    elseif stageSelf._closingSlot and stageSelf._menuCloseAt and stageSelf.editMode ~= true then
        local elapsed = now - (tonumber(stageSelf._menuCloseAt) or 0)
        if elapsed < Overlay.MENU_CLOSE_MS then
            isClosing = true
            calloutSlot = stageSelf._closingSlot
            menuProgress = 1 - easeOutCubic(clamp01(elapsed / Overlay.MENU_CLOSE_MS))
        else
            stageSelf._closingSlot = nil
            stageSelf._menuCloseAt = nil
        end
    end

    -- Soft seamless focus scrim (zero hard edges!) fading smoothly open/closed.
    if calloutSlot and menuProgress > 0.005 then
        layer:drawRect(3, 0, railW, layer.height - 2, alpha * 0.14 * easeOutCubic(menuProgress), 0.0, 0.01, 0.02)
    end

    for i = 1, #slots do
        local slot = slots[i]
        if slot and slot.bounds then
            local isActive = (slot.actorID == activeID) or (activeID == "" and i == 1)
            local isHovered = (stageSelf._hoveredSlot == i)
            if isActive then activeSlot = slot end
            clearSlotActionBounds(slot)
            drawFloatingTag(layer, stageSelf, slot, i, #slots, isActive, isHovered, accent, alpha, now, dt, enterElapsed)
        end
    end

    if calloutSlot and menuProgress > 0.005 then
        drawShoulderCallout(layer, stageSelf, calloutSlot, accent, alpha, menuProgress, now, isClosing)
    end

    drawFactionBannerFlag(layer, stageSelf, slots, accent, alpha, now, enterElapsed)
    drawAlertBadge(layer, stageSelf, alpha)
    drawPageEdgeTabs(layer, stageSelf, accent, alpha)
end

local function findBestSlotAt(slots, layerTop, mx, my)
    local bestIdx, bestDist = nil, 1e9
    for i = 1, #slots do
        local s = slots[i]
        local b = s and s.bounds
        if b then
            local ry = b.y - layerTop
            if mx >= b.x and mx <= (b.x + b.w) and my >= ry and my <= (ry + b.h) then
                local cx = s.cx or (b.x + floor(b.w * 0.5))
                local dist = math.abs(mx - cx)
                if dist < bestDist then
                    bestIdx, bestDist = i, dist
                end
            end
        end
    end
    return bestIdx
end

local function setHoveredAction(stageSelf, action)
    if stageSelf._hoveredAction ~= action then
        stageSelf._hoveredAction = action
        stageSelf._hoveredActionAt = nowMillis()
    end
end

local function updateHoverState(layer, stageSelf, mx, my)
    stageSelf._hoveredSlot = nil
    if stageSelf.editMode == true then
        if pointInRect(stageSelf._bannerBounds, mx, my) then
        setHoveredAction(stageSelf, "banner")
        return
    end
    setHoveredAction(stageSelf, nil)
        return
    end
    if stageSelf:pageCount() > 1 then
        local midY = floor(layer.height * 0.5) - 22
        if my >= midY and my <= midY + 44 then
            if mx <= 28 then setHoveredAction(stageSelf, "prev"); return end
            if mx >= layer.width - 28 then setHoveredAction(stageSelf, "next"); return end
        end
    end
    local slots = stageSelf.slots or {}
    if stageSelf.actionMenuOpen == true then
        for i = 1, #slots do
            local s = slots[i]
            if s then
                if pointInRect(s.closeBounds, mx, my) then setHoveredAction(stageSelf, "close"); stageSelf._hoveredSlot = i; return end
                if pointInRect(s.talkBounds, mx, my) then setHoveredAction(stageSelf, "talk"); stageSelf._hoveredSlot = i; return end
                if pointInRect(s.viewCharBounds, mx, my) then setHoveredAction(stageSelf, "view"); stageSelf._hoveredSlot = i; return end
            end
        end
    end
    if pointInRect(stageSelf._bannerBounds, mx, my) then
        setHoveredAction(stageSelf, "banner")
        return
    end
    setHoveredAction(stageSelf, nil)
    local layerTop = tonumber(layer.y) or 0
    for i = 1, #slots do
        local s = slots[i]
        if s and pointInRect(s.plateBounds, mx, my) then
            stageSelf._hoveredSlot = i
            return
        end
    end
    stageSelf._hoveredSlot = findBestSlotAt(slots, layerTop, mx, my)
end

function Overlay.OnMouseMove(layer, stageSelf, _, _)
    local mx = (type(layer.getMouseX) == "function") and layer:getMouseX() or nil
    local my = (type(layer.getMouseY) == "function") and layer:getMouseY() or nil
    if mx and my then updateHoverState(layer, stageSelf, mx, my) end
end

function Overlay.OnMouseMoveOutside(stageSelf)
    stageSelf._hoveredSlot = nil
    stageSelf._hoveredAction = nil
end

function Overlay.OnMouseDown(layer, stageSelf, mx, my)
    if stageSelf.editMode == true then return false end
    if stageSelf:pageCount() > 1 then
        local midY = floor(layer.height * 0.5) - 22
        if my >= midY and my <= midY + 44 then
            if mx <= 28 then return stageSelf:shiftPage(-1) end
            if mx >= layer.width - 28 then return stageSelf:shiftPage(1) end
        end
    end
    local slots = stageSelf.slots or {}
    -- 1. Handle clicks on the open shoulder callout first (highest priority).
    if stageSelf.actionMenuOpen == true then
        for i = 1, #slots do
            local s = slots[i]
            if s then
                if pointInRect(s.closeBounds, mx, my) then
                    stageSelf:closeActionMenu()
                    return true
                end
                if pointInRect(s.talkBounds, mx, my) then
                    stageSelf:closeActionMenu()
                    return stageSelf:triggerTalkMember(i)
                end
                if pointInRect(s.viewCharBounds, mx, my) then
                    stageSelf:closeActionMenu()
                    return stageSelf:triggerViewCharacter(i)
                end
                if pointInRect(s.menuBounds, mx, my) then
                    return true
                end
            end
        end
    end
    -- 2. Floating nameplate tags toggle/open the clicked NPC's shoulder callout.
    for i = 1, #slots do
        local s = slots[i]
        if s and pointInRect(s.plateBounds, mx, my) then
            return stageSelf:onAvatarClicked(i)
        end
    end
    -- 3. Clicking directly on an NPC's body opens/toggles their shoulder callout.
    local layerTop = tonumber(layer.y) or 0
    local hitIdx = findBestSlotAt(slots, layerTop, mx, my)
    if hitIdx then
        return stageSelf:onAvatarClicked(hitIdx)
    end
    -- 4. Clicking empty sky/ground dismisses any open callout for pure cinema mode.
    if stageSelf.actionMenuOpen == true then
        stageSelf:closeActionMenu()
        return true
    end
    return false
end

return Overlay
