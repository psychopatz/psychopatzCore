-- Floating mood-accented name tags and shoulder-anchored callout for SquadStage overlay.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Overlay = PsychopatzCore.Conversation.SquadStageOverlay
local Internal = Overlay.Internal

local floor, max, min, sin = math.floor, math.max, math.min, math.sin
local clamp01 = Internal.clamp01
local segProgress = Internal.segProgress
local easeOutCubic = Internal.easeOutCubic
local measureTextW = Internal.measureTextW
local moodAccentRGB = Internal.moodAccentRGB
local roleAccentRGB = Internal.roleAccentRGB
local setRect = Internal.setRect
local clearSlotActionBounds = Internal.clearSlotActionBounds
local truncateText = Internal.truncateText
local resolveKnowledgeDisplay = Internal.resolveKnowledgeDisplay
local computeTagHeight = Internal.computeTagHeight

local function drawCornerBrackets(panel, x, y, w, h, len, spread, r, g, b, a)
    local bx0, by0 = x - spread, y - spread
    local bx1, by1 = x + w + spread, y + h + spread
    panel:drawRect(bx0, by0, len, 1, a, r, g, b)
    panel:drawRect(bx0, by0, 1, len, a, r, g, b)
    panel:drawRect(bx1 - len, by0, len, 1, a, r, g, b)
    panel:drawRect(bx1 - 1, by0, 1, len, a, r, g, b)
    panel:drawRect(bx0, by1 - 1, len, 1, a, r, g, b)
    panel:drawRect(bx0, by1 - len, 1, len, a, r, g, b)
    panel:drawRect(bx1 - len, by1 - 1, len, 1, a, r, g, b)
    panel:drawRect(bx1 - 1, by1 - len, 1, len, a, r, g, b)
end

local function drawCloseIcon(panel, cx, cy, r, g, b, a)
    for i = -3, 3 do
        panel:drawRect(cx + i, cy + i, 1, 1, a, r, g, b)
        panel:drawRect(cx + i, cy - i, 1, 1, a, r, g, b)
    end
end

local function drawTalkIcon(panel, x, cy, r, g, b, a)
    panel:drawRect(x, cy - 3, 1, 7, a, r, g, b)
    panel:drawRect(x + 1, cy - 2, 1, 5, a, r, g, b)
    panel:drawRect(x + 2, cy - 1, 1, 3, a, r, g, b)
    panel:drawRect(x + 3, cy, 1, 1, a, r, g, b)
end

local function drawInspectIcon(panel, cx, cy, r, g, b, a)
    panel:drawRect(cx, cy - 3, 1, 7, a, r, g, b)
    panel:drawRect(cx - 1, cy - 2, 3, 5, a, r, g, b)
    panel:drawRect(cx - 2, cy - 1, 5, 3, a, r, g, b)
    panel:drawRect(cx, cy - 1, 1, 3, a * 0.9, 0.02, 0.04, 0.05)
end

local function drawLeaderLine(panel, x1, y1, x2, y2, w, r, g, b, a)
    local steps = max(4, math.abs(x2 - x1))
    local dx = (x2 - x1) / steps
    local dy = (y2 - y1) / steps
    for s = 0, steps do
        panel:drawRect(floor(x1 + dx * s), floor(y1 + dy * s), w, 1, a, r, g, b)
    end
end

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

    local shoulderY = relY + floor(b.h * (isFront and 0.28 or 0.33))
    shoulderY = max(edgePad + 16, min(bottomLimit - 16, shoulderY))
    local bodyHalfW = max(18, min(64, floor(min(b.w * 0.22, b.h * 0.125))))

    local fontSmall = UIFont.Small
    local talkLabel = "Talk"
    local viewLabel = "View Character"
    local rawName, knownRole = resolveKnowledgeDisplay(slot)
    local roleText = string.upper(knownRole)

    local btnH = compact and max(20, min(22, floor(availH * 0.18))) or Overlay.BTN_H
    local btnGap = compact and 3 or Overlay.BTN_GAP
    local padX = compact and 6 or 8
    local padY = compact and 4 or 6
    local showRole = (roleText ~= "" and availH >= 112)
    local headerH = showRole and (compact and 30 or 34) or (compact and 21 or 24)
    local menuH = headerH + padY + btnH + btnGap + btnH + padY + 2
    if menuH > availH then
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
    local menuX = max(edgePad, min(layer.width - menuW - edgePad, openRight and menuEdgeX or (menuEdgeX - menuW)))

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

    local rawElbowY = (flipMode == "down") and (shoulderY + bendY) or (shoulderY - bendY)
    local elbowY = max(menuY + 6, min(menuY + menuH - 6, rawElbowY))

    local nameMaxW = menuW - (openRight and 34 or 32)
    return {
        reticleX = reticleX, reticleY = shoulderY,
        elbowX = elbowX, elbowY = elbowY,
        menuEdgeX = openRight and menuX or (menuX + menuW),
        menuX = menuX, menuY = menuY, menuW = menuW, menuH = menuH,
        headerH = headerH, btnH = btnH, btnGap = btnGap, padX = padX, padY = padY,
        openRight = openRight, flipMode = flipMode, showRole = showRole,
        nameText = truncateText(rawName, nameMaxW, fontSmall),
        roleText = showRole and truncateText(roleText, menuW - 22, UIFont.Tiny or fontSmall) or "",
        talkLabel = talkLabel,
        viewLabel = truncateText(viewLabel, menuW - padX * 2 - 24, fontSmall),
    }
end

function Internal.drawFloatingTag(layer, stageSelf, slot, idx, count, isActive, isHovered, accent, alpha, now, dt, enterElapsed)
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

    local enterP = (enterElapsed ~= nil)
        and easeOutCubic(clamp01((enterElapsed - (idx - 1) * Overlay.TAG_STAGGER_MS) / Overlay.TAG_ENTER_MS)) or 1
    local liftTarget = isActive and 1.0 or (isHovered and 0.65 or 0.0)
    local prevLift = tonumber(slot._tagLift) or liftTarget
    local lift = prevLift + (liftTarget - prevLift) * clamp01(dt * 14)
    slot._tagLift = lift
    local tagAlpha = alpha * enterP
    if tagAlpha <= 0.004 then return end

    local px = max(sideMargin, min(layer.width - sideMargin - tagW, cx - floor(tagW * 0.5)))
    local py = layer.height - tagH - 6 - floor(lift * 3) + floor((1 - enterP) * 14)
    setRect(slot, "plateBounds", px, py, tagW, tagH)

    local padSide = (stageSelf._alertActive == true) and 14 or 8
    local nameText = truncateText(rawName, tagW - padSide * 2, fontSmall)
    local roleText = hasRole and truncateText(roleUpper, tagW - 14, fontTiny) or ""
    local rr, rg, rb = moodAccentRGB(slot.mood, accent)
    if hasRole then rr, rg, rb = roleAccentRGB(knownRole, slot.mood, accent) end
    local lit = isActive or isHovered
    layer:drawRect(px, py, tagW, tagH, tagAlpha * (0.48 + lift * 0.36), 0.012, 0.020, 0.024)
    if hasRole and isActive then
        layer:drawRect(px, py, tagW, 1, tagAlpha * 0.36, 0.96, 0.98, 0.96)
    end
    if stageSelf._alertActive == true then
        local ap = 0.60 + 0.40 * sin(now * 0.009)
        layer:drawRect(px + 6, py + floor(tagH * 0.5) - 2, 4, 4, tagAlpha * ap, 0.96, 0.24, 0.22)
    end
    local railW = max(10, floor(tagW * (0.34 + lift * 0.66)))
    layer:drawRect(px + floor((tagW - railW) * 0.5), py + tagH - 2, railW, isActive and 2 or 1,
        tagAlpha * (0.46 + lift * 0.52), rr, rg, rb)
    if isActive then
        layer:drawRect(px, py, 2, tagH, tagAlpha * 0.95, rr, rg, rb)
        local phase = (now % 4200) / 4200
        if phase < 0.34 then
            local sp = phase / 0.34
            local glintW = max(14, floor(tagW * 0.22))
            layer:drawRect(px + floor((tagW - glintW) * sp), py + tagH - 2, glintW, 2,
                tagAlpha * 0.58 * sin(sp * 3.14159), 1.0, 0.98, 0.92)
        end
    elseif isHovered then
        layer:drawRectBorder(px, py, tagW, tagH, tagAlpha * 0.38, rr, rg, rb)
    end
    if hasRole then
        layer:drawTextCentre(nameText, px + floor(tagW * 0.5), py + 3,
            lit and 0.99 or 0.84, lit and 0.99 or 0.86, lit and 0.97 or 0.83,
            tagAlpha * (lit and 1.0 or 0.86), fontSmall)
        local sepW = min(tagW - 22, max(20, floor(roleW + 8)))
        layer:drawRect(px + floor((tagW - sepW) * 0.5), py + floor(tagH * 0.51), sepW, 1,
            tagAlpha * (isActive and 0.30 or 0.16), rr, rg, rb)
        layer:drawTextCentre(roleText, px + floor(tagW * 0.5), py + floor(tagH * 0.52) + 2,
            rr, rg, rb, tagAlpha * (lit and 0.98 or 0.78), fontTiny)
    else
        layer:drawTextCentre(nameText, px + floor(tagW * 0.5), py + max(1, floor((tagH - 14) * 0.5)),
            lit and 0.97 or 0.76, lit and 0.98 or 0.79, lit and 0.96 or 0.77,
            tagAlpha * (lit and 1.0 or 0.80), fontSmall)
    end
end

function Internal.drawShoulderCallout(layer, stageSelf, slot, accent, baseAlpha, progress, now, isClosing)
    local fontSmall = UIFont.Small
    local fontTiny = UIFont.Tiny or UIFont.Small
    if progress <= 0.005 then
        if not isClosing then clearSlotActionBounds(slot) end
        return
    end
    local _, calloutRole = resolveKnowledgeDisplay(slot)
    local ar, ag, ab
    if calloutRole ~= "" then ar, ag, ab = roleAccentRGB(calloutRole, slot.mood, accent)
    else ar, ag, ab = moodAccentRGB(slot.mood, accent) end
    local lockP = easeOutCubic(segProgress(progress, 0.0, 0.38))
    local lineP = easeOutCubic(segProgress(progress, 0.14, 0.62))
    local cardP = easeOutCubic(segProgress(progress, 0.36, 0.90))
    local btn1P = easeOutCubic(segProgress(progress, 0.50, 0.94))
    local btn2P = easeOutCubic(segProgress(progress, 0.62, 1.00))
    local a, cardA = baseAlpha * lockP, baseAlpha * cardP
    local g = computeCalloutGeometry(layer, slot, slot.isFront == true, cardP)
    local pulse = 0.72 + 0.28 * sin(now * 0.006)

    if not isClosing and progress < 0.92 then
        local rp = segProgress(progress, 0.0, 0.92)
        local rr = 5 + floor(easeOutCubic(rp) * 16)
        layer:drawRectBorder(g.reticleX - rr, g.reticleY - rr, rr * 2 + 1, rr * 2 + 1,
            baseAlpha * (1 - rp) * 0.58, ar, ag, ab)
    end
    layer:drawRect(g.reticleX - 4, g.reticleY - 4, 9, 9, a * 0.22 * pulse, ar, ag, ab)
    layer:drawRectBorder(g.reticleX - 4, g.reticleY - 4, 9, 9, a * 0.85 * pulse, ar, ag, ab)
    layer:drawRect(g.reticleX - 1, g.reticleY - 1, 3, 3, a * 0.98, 0.98, 0.99, 0.98)

    if lineP > 0.01 then
        local diagP = clamp01(lineP * 1.85)
        local ex = floor(g.reticleX + (g.elbowX - g.reticleX) * diagP)
        local ey = floor(g.reticleY + (g.elbowY - g.reticleY) * diagP)
        drawLeaderLine(layer, g.reticleX, g.reticleY, ex, ey, 1, ar, ag, ab, baseAlpha * lineP * 0.88)
        if diagP >= 0.99 then
            local stubP = clamp01((lineP - 0.52) / 0.48)
            local tx = floor(g.elbowX + (g.menuEdgeX - g.elbowX) * stubP)
            layer:drawRect(min(g.elbowX, tx), g.elbowY, max(1, math.abs(tx - g.elbowX)), 1, baseAlpha * lineP * 0.88, ar, ag, ab)
        end
    end

    if cardA <= 0.005 then
        if not isClosing then clearSlotActionBounds(slot) end
        return
    end

    local mx, my, mw, mh = g.menuX, g.menuY, g.menuW, g.menuH
    local drawH = max(8, floor(mh * (0.28 + 0.72 * cardP)))
    local drawY = max(my, min(my + mh - drawH, g.elbowY - floor((g.elbowY - my) * (drawH / max(1, mh)))))
    if not isClosing then setRect(slot, "menuBounds", mx, my, mw, mh) end
    layer:drawRect(mx + 3, drawY + 4, mw, drawH, cardA * 0.42, 0.0, 0.0, 0.0)
    layer:drawRect(mx, drawY, mw, drawH, cardA * 0.90, 0.014, 0.024, 0.028)
    layer:drawRectBorder(mx, drawY, mw, drawH, cardA * 0.72, ar, ag, ab)
    layer:drawRect(g.openRight and mx or (mx + mw - 3), drawY, 3, drawH, cardA * 0.96, ar, ag, ab)
    layer:drawRect(mx, drawY, mw, 1, cardA * 0.45, 0.92, 0.98, 0.96)
    drawCornerBrackets(layer, mx, drawY, mw, drawH, 7, floor((1 - cardP) * 5), ar, ag, ab, cardA * (0.58 + 0.28 * pulse))
    if cardP < 0.45 then return end

    local textX = mx + (g.openRight and 11 or 9)
    layer:drawText(g.nameText, textX, my + (g.showRole and 4 or 3), 0.97, 0.99, 0.96, cardA, fontSmall)
    if g.showRole then layer:drawText(g.roleText, textX, my + 17, ar, ag, ab, cardA * 0.90, fontTiny) end
    local closeSize = (g.headerH <= 21) and 14 or 16
    local closeX = mx + mw - closeSize - (g.openRight and 4 or 7)
    local closeY = max(my + 2, my + floor((g.headerH - closeSize) * 0.5) - (g.showRole and 4 or 0))
    if not isClosing then setRect(slot, "closeBounds", closeX, closeY, closeSize, closeSize) end
    local hovClose = (not isClosing) and (stageSelf._hoveredAction == "close")
    if hovClose then layer:drawRect(closeX, closeY, closeSize, closeSize, cardA * 0.32, ar, ag, ab) end
    drawCloseIcon(layer, closeX + floor(closeSize * 0.5), closeY + floor(closeSize * 0.5),
        hovClose and 1.0 or 0.76, hovClose and 1.0 or 0.80, hovClose and 1.0 or 0.80, cardA * (hovClose and 0.98 or 0.72))

    local divY = my + g.headerH
    layer:drawRect(mx + 8, divY, floor((mw - 16) * cardP), 1, cardA * 0.24, ar, ag, ab)

    local bx, bw, bh = mx + g.padX, mw - g.padX * 2, g.btnH
    local talkY, viewY = divY + g.padY, divY + g.padY + g.btnH + g.btnGap
    local btnTextOff, dir = max(1, floor((bh - 14) * 0.5)), g.openRight and 1 or -1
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
        layer:drawRectBorder(b2X, viewY, bw, bh, b2A * (hovView and 0.92 or 0.48), ar, ag, ab)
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
