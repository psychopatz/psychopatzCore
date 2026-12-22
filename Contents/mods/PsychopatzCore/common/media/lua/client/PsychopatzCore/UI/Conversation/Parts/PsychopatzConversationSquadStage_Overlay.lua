-- Cinematic full-stage overlay for PsychopatzConversationSquadStage.
-- Features:
--   * Zero wasted bottom bar: compact floating mood-accented name tags sit lightly
--     over the stage edge so the full panoramic scene breathes edge-to-edge.
--   * Pure cinematic default: action buttons stay hidden until you click an NPC.
--   * Shoulder-anchored Tactical Callout: clicking an NPC animates a sleek glass
--     callout beside their shoulder with an angled leader line, pulsing reticle,
--     smart left/right screen-edge flipping, vector icons, and hover highlights.
-- Zero per-frame allocations on settled frames, Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Overlay = Conversation.SquadStageOverlay or {}
Conversation.SquadStageOverlay = Overlay

Overlay.MENU_OPEN_MS = 220
Overlay.TAG_H = 22
Overlay.BTN_H = 24
Overlay.BTN_GAP = 5

local floor, max, min, sin = math.floor, math.max, math.min, math.sin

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

-- Resolves display name + optional knowledge-system subtitle (role and/or faction)
-- strictly from what the player actually knows (zero hidden-info spoilers).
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
        local kRole = (snap.roleKnown == true) and cleanRoleLabel(snap.knownRoleLabel) or ""
        local kFaction = (snap.factionKnown == true) and cleanRoleLabel(snap.factionName) or ""
        if kRole ~= "" and kFaction ~= "" then
            rolePart = kRole .. " | " .. kFaction
        elseif kRole ~= "" then
            rolePart = kRole
        elseif kFaction ~= "" then
            rolePart = kFaction
        end
    end
    return baseName, rolePart
end

-- Responsive tag height so callout safe zone & tags stay synchronized across resize.
local function computeTagHeight(layer)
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
    local tagH = computeTagHeight(layer)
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

local function drawFloatingTag(layer, stageSelf, slot, idx, count, isActive, isHovered, accent, alpha)
    local b = slot.bounds
    local cx = slot.cx or (b.x + floor(b.w * 0.5))
    local rawName, knownRole = resolveKnowledgeDisplay(slot)
    local tagLabel = rawName
    if knownRole ~= "" and (rawName == "Stranger" or isActive) then
        local combined = rawName .. " | " .. knownRole
        local maxCheck = max(120, floor(b.w * 0.72))
        if measureTextW(combined, UIFont.Small) <= maxCheck then
            tagLabel = combined
        end
    end
    local fontSmall = UIFont.Small
    local textW = measureTextW(tagLabel, fontSmall)
    local sideMargin = (stageSelf:pageCount() > 1) and 30 or 10
    local tagGap = (count >= 5) and 4 or 6
    local maxPerSlot = max(44, floor((layer.width - sideMargin * 2 - tagGap * max(0, count - 1)) / max(1, count)))
    local desiredW = max(floor(textW + 22), floor(b.w * 0.54))
    local tagW = max(44, min(204, min(maxPerSlot, desiredW)))
    local tagH = computeTagHeight(layer)
    local px = max(sideMargin, min(layer.width - sideMargin - tagW, cx - floor(tagW * 0.5)))
    local py = layer.height - tagH - 6
    setRect(slot, "plateBounds", px, py, tagW, tagH)

    local nameText = truncateText(tagLabel, tagW - 10, fontSmall)
    local ar, ag, ab = moodAccentRGB(slot.mood, accent)
    -- Draw pulsing alert dot BEFORE the text so it stays cleanly tucked on the left edge.
    if stageSelf._alertActive == true then
        local ap = 0.60 + 0.40 * sin(nowMillis() * 0.009)
        local dotX, dotY = px + 6, py + floor(tagH * 0.5) - 2
        layer:drawRect(dotX, dotY, 4, 4, alpha * ap, 0.96, 0.24, 0.22)
    end
    local lit = isActive or isHovered
    local bgA = alpha * (isActive and 0.76 or (isHovered and 0.58 or 0.36))
    -- Sleek smoked-glass floating tag (NO heavy bottom bar!).
    layer:drawRect(px, py, tagW, tagH, bgA, 0.014, 0.022, 0.026)
    -- Delicate bottom accent rail (brighter when active/hovered).
    local railW = isActive and tagW or (isHovered and floor(tagW * 0.72) or floor(tagW * 0.36))
    local railX = px + floor((tagW - railW) * 0.5)
    layer:drawRect(railX, py + tagH - 2, railW, isActive and 2 or 1,
        alpha * (isActive and 0.96 or (isHovered and 0.78 or 0.44)), ar, ag, ab)
    if isActive then
        layer:drawRect(px, py, 2, tagH, alpha * 0.92, ar, ag, ab)
    elseif isHovered then
        layer:drawRectBorder(px, py, tagW, tagH, alpha * 0.32, ar, ag, ab)
    end
    local tr = lit and 0.97 or 0.76
    local tg = lit and 0.98 or 0.79
    local tb = lit and 0.96 or 0.77
    local textY = py + max(1, floor((tagH - 14) * 0.5))
    layer:drawTextCentre(nameText, px + floor(tagW * 0.5), textY, tr, tg, tb,
        alpha * (lit and 1.0 or 0.80), fontSmall)
end

local function drawShoulderCallout(layer, stageSelf, slot, accent, baseAlpha, progress)
    local fontSmall = UIFont.Small
    local fontTiny = UIFont.Tiny or UIFont.Small
    local a = baseAlpha * progress
    if a <= 0.005 then
        clearSlotActionBounds(slot)
        return
    end
    local ar, ag, ab = moodAccentRGB(slot.mood, accent)
    local g = computeCalloutGeometry(layer, slot, slot.isFront == true, progress)
    local pulse = 0.72 + 0.28 * sin(nowMillis() * 0.006)

    -- 1. Expanding click-ripple ring + pulsing tactical shoulder reticle anchored beside the NPC.
    if progress < 0.99 then
        local rr = 5 + floor(progress * 12)
        layer:drawRectBorder(g.reticleX - rr, g.reticleY - rr, rr * 2 + 1, rr * 2 + 1,
            baseAlpha * (1 - progress) * 0.55, ar, ag, ab)
    end
    layer:drawRect(g.reticleX - 4, g.reticleY - 4, 9, 9, a * 0.22 * pulse, ar, ag, ab)
    layer:drawRectBorder(g.reticleX - 4, g.reticleY - 4, 9, 9, a * 0.85 * pulse, ar, ag, ab)
    layer:drawRect(g.reticleX - 1, g.reticleY - 1, 3, 3, a * 0.98, 0.98, 0.99, 0.98)

    -- 2. Crisp 2-segment angled leader line connecting shoulder to floating callout.
    drawLeaderLine(layer, g.reticleX, g.reticleY, g.elbowX, g.elbowY, 1, ar, ag, ab, a * 0.85)
    local stubLeft = min(g.elbowX, g.menuEdgeX)
    local stubW = max(1, math.abs(g.menuEdgeX - g.elbowX))
    layer:drawRect(stubLeft, g.elbowY, stubW, 1, a * 0.85, ar, ag, ab)

    -- 3. Floating smoked-glass tactical callout card with soft shadow.
    local mx, my, mw, mh = g.menuX, g.menuY, g.menuW, g.menuH
    setRect(slot, "menuBounds", mx, my, mw, mh)
    layer:drawRect(mx + 3, my + 4, mw, mh, a * 0.42, 0.0, 0.0, 0.0)
    layer:drawRect(mx, my, mw, mh, a * 0.90, 0.014, 0.024, 0.028)
    layer:drawRectBorder(mx, my, mw, mh, a * 0.72, ar, ag, ab)
    -- Bright anchor-side vertical edge bar + crisp top highlight.
    local edgeX = g.openRight and mx or (mx + mw - 3)
    layer:drawRect(edgeX, my, 3, mh, a * 0.96, ar, ag, ab)
    layer:drawRect(mx, my, mw, 1, a * 0.45, 0.92, 0.98, 0.96)

    -- 4. Callout header (Name + Role + close X button).
    local textX = mx + (g.openRight and 11 or 9)
    layer:drawText(g.nameText, textX, my + (g.showRole and 4 or 3), 0.97, 0.99, 0.96, a, fontSmall)
    if g.showRole then
        layer:drawText(g.roleText, textX, my + 17, ar, ag, ab, a * 0.90, fontTiny)
    end
    local closeSize = (g.headerH <= 21) and 14 or 16
    local closeX = mx + mw - closeSize - (g.openRight and 4 or 7)
    local closeY = my + floor((g.headerH - closeSize) * 0.5) - (g.showRole and 4 or 0)
    closeY = max(my + 2, closeY)
    setRect(slot, "closeBounds", closeX, closeY, closeSize, closeSize)
    local hovClose = stageSelf._hoveredAction == "close"
    if hovClose then
        layer:drawRect(closeX, closeY, closeSize, closeSize, a * 0.32, ar, ag, ab)
    end
    drawCloseIcon(layer, closeX + floor(closeSize * 0.5), closeY + floor(closeSize * 0.5),
        hovClose and 1.0 or 0.76, hovClose and 1.0 or 0.80, hovClose and 1.0 or 0.80, a * (hovClose and 0.98 or 0.72))

    -- Subtle divider under header.
    local divY = my + g.headerH
    layer:drawRect(mx + 8, divY, mw - 16, 1, a * 0.24, ar, ag, ab)

    -- 5. Stacked sleek action pills (Talk + View Character) using dynamic scaled heights.
    local bx = mx + g.padX
    local bw = mw - g.padX * 2
    local bh = g.btnH
    local talkY = divY + g.padY
    local viewY = talkY + bh + g.btnGap
    local btnTextOff = max(1, floor((bh - 14) * 0.5))
    setRect(slot, "talkBounds", bx, talkY, bw, bh)
    setRect(slot, "viewCharBounds", bx, viewY, bw, bh)

    local hovTalk = stageSelf._hoveredAction == "talk"
    layer:drawRect(bx, talkY, bw, bh, a * (hovTalk and 0.98 or 0.88),
        hovTalk and 0.08 or 0.04, hovTalk and 0.32 or 0.21, hovTalk and 0.29 or 0.20)
    layer:drawRectBorder(bx, talkY, bw, bh, a * (hovTalk and 0.98 or 0.72),
        hovTalk and 0.50 or ar, hovTalk and 0.96 or ag, hovTalk and 0.86 or ab)
    if hovTalk then
        layer:drawRect(bx, talkY, 3, bh, a, 0.58, 1.0, 0.90)
    end
    drawTalkIcon(layer, bx + 9, talkY + floor(bh * 0.5),
        hovTalk and 0.65 or ar, hovTalk and 1.0 or ag, hovTalk and 0.92 or ab, a)
    layer:drawText(g.talkLabel, bx + 21, talkY + btnTextOff, 0.98, 1.0, 0.98, a, fontSmall)

    local hovView = stageSelf._hoveredAction == "view"
    layer:drawRect(bx, viewY, bw, bh, a * (hovView and 0.96 or 0.82),
        hovView and 0.06 or 0.025, hovView and 0.14 or 0.065, hovView and 0.17 or 0.082)
    layer:drawRectBorder(bx, viewY, bw, bh, a * (hovView and 0.92 or 0.48),
        ar, ag, ab)
    if hovView then
        layer:drawRect(bx, viewY, 3, bh, a, ar, ag, ab)
    end
    drawInspectIcon(layer, bx + 11, viewY + floor(bh * 0.5),
        hovView and 1.0 or ar, hovView and 1.0 or ag, hovView and 1.0 or ab, a * 0.95)
    layer:drawText(g.viewLabel, bx + 21, viewY + btnTextOff,
        hovView and 0.98 or 0.88, hovView and 1.0 or 0.93, hovView and 0.98 or 0.93, a, fontSmall)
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
    local ep = stageSelf:entranceProgress()
    local alpha = baseAlpha * max(0, min(1, (ep - 0.18) / 0.82))
    if alpha <= 0.001 then return end
    local accent = stageSelf:getAccentColor()
    local activeID = tostring(stageSelf.activeActorID or "")
    local slots = stageSelf.slots or {}
    local activeSlot = nil

    -- Subtle cinematic bottom rail line framing the full-bleed stage.
    layer:drawRect(3, layer.height - 2, max(1, layer.width - 6), 1, alpha * 0.35, accent.r, accent.g, accent.b)

    -- Soft seamless focus scrim (zero hard edges!) when a shoulder callout is open.
    if stageSelf.actionMenuOpen == true and stageSelf.editMode ~= true then
        for i = 1, #slots do
            local s = slots[i]
            if s and ((s.actorID == activeID) or (activeID == "" and i == 1)) then
                activeSlot = s
                break
            end
        end
    end
    local menuProgress = 0
    if activeSlot and stageSelf.actionMenuOpen == true and stageSelf.editMode ~= true then
        local elapsed = nowMillis() - (tonumber(stageSelf._menuOpenAt) or 0)
        menuProgress = (stageSelf._menuOpenAt and elapsed < Overlay.MENU_OPEN_MS)
            and easeOutCubic(elapsed / Overlay.MENU_OPEN_MS) or 1
        layer:drawRect(3, 0, max(1, layer.width - 6), layer.height - 2, alpha * 0.14 * menuProgress, 0.0, 0.01, 0.02)
    end

    for i = 1, #slots do
        local slot = slots[i]
        if slot and slot.bounds then
            local isActive = (slot.actorID == activeID) or (activeID == "" and i == 1)
            local isHovered = (stageSelf._hoveredSlot == i)
            if isActive then activeSlot = slot end
            clearSlotActionBounds(slot)
            drawFloatingTag(layer, stageSelf, slot, i, #slots, isActive, isHovered, accent, alpha)
        end
    end

    if activeSlot and stageSelf.actionMenuOpen == true and stageSelf.editMode ~= true then
        drawShoulderCallout(layer, stageSelf, activeSlot, accent, alpha, menuProgress)
    end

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

local function updateHoverState(layer, stageSelf, mx, my)
    stageSelf._hoveredSlot = nil
    stageSelf._hoveredAction = nil
    if stageSelf.editMode == true then return end
    if stageSelf:pageCount() > 1 then
        local midY = floor(layer.height * 0.5) - 22
        if my >= midY and my <= midY + 44 then
            if mx <= 28 then stageSelf._hoveredAction = "prev"; return end
            if mx >= layer.width - 28 then stageSelf._hoveredAction = "next"; return end
        end
    end
    local slots = stageSelf.slots or {}
    if stageSelf.actionMenuOpen == true then
        for i = 1, #slots do
            local s = slots[i]
            if s then
                if pointInRect(s.closeBounds, mx, my) then stageSelf._hoveredAction = "close"; stageSelf._hoveredSlot = i; return end
                if pointInRect(s.talkBounds, mx, my) then stageSelf._hoveredAction = "talk"; stageSelf._hoveredSlot = i; return end
                if pointInRect(s.viewCharBounds, mx, my) then stageSelf._hoveredAction = "view"; stageSelf._hoveredSlot = i; return end
            end
        end
    end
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
