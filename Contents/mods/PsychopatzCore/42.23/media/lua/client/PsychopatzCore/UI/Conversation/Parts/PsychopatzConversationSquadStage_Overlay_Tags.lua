-- Floating mood/role-accented name tags with speaker glow for SquadStage overlay.
-- Split from SquadStage_Overlay_Callout.lua to stay <= 180 LOC. Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Overlay = PsychopatzCore.Conversation.SquadStageOverlay
local Internal = Overlay.Internal

local floor, max, min, sin = math.floor, math.max, math.min, math.sin
local clamp01 = Internal.clamp01
local easeOutCubic = Internal.easeOutCubic
local measureTextW = Internal.measureTextW
local moodAccentRGB = Internal.moodAccentRGB
local roleAccentRGB = Internal.roleAccentRGB
local setRect = Internal.setRect
local truncateText = Internal.truncateText
local resolveKnowledgeDisplay = Internal.resolveKnowledgeDisplay
local computeTagHeight = Internal.computeTagHeight

local SPEAKER_GLOW_MS = 2500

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

    -- Subtle speaker nameplate highlight (2.5s smooth decay) when a slot speaks.
    local spokenAt = tonumber(slot.lastSpokenAt) or 0
    local speakGlow = 0
    if spokenAt > 0 and now >= spokenAt and (now - spokenAt) < SPEAKER_GLOW_MS then
        speakGlow = 1.0 - ((now - spokenAt) / SPEAKER_GLOW_MS)
    end

    local px = max(sideMargin, min(layer.width - sideMargin - tagW, cx - floor(tagW * 0.5)))
    local py = layer.height - tagH - 6 - floor(lift * 3) + floor((1 - enterP) * 14)
    setRect(slot, "plateBounds", px, py, tagW, tagH)

    local padSide = (stageSelf._alertActive == true or speakGlow > 0.05) and 14 or 8
    local nameText = truncateText(rawName, tagW - padSide * 2, fontSmall)
    local roleText = hasRole and truncateText(roleUpper, tagW - 14, fontTiny) or ""
    local rr, rg, rb = moodAccentRGB(slot.mood, accent)
    if hasRole then rr, rg, rb = roleAccentRGB(knownRole, slot.mood, accent) end
    local lit = isActive or isHovered or (speakGlow > 0.15)
    layer:drawRect(px, py, tagW, tagH, tagAlpha * (0.48 + lift * 0.36 + speakGlow * 0.14), 0.012, 0.020, 0.024)
    if hasRole and isActive then
        layer:drawRect(px, py, tagW, 1, tagAlpha * 0.36, 0.96, 0.98, 0.96)
    end
    if stageSelf._alertActive == true then
        local ap = 0.60 + 0.40 * sin(now * 0.009)
        layer:drawRect(px + 6, py + floor(tagH * 0.5) - 2, 4, 4, tagAlpha * ap, 0.96, 0.24, 0.22)
    elseif speakGlow > 0.05 then
        local spPulse = 0.65 + 0.35 * sin(now * 0.012)
        layer:drawRect(px + 6, py + floor(tagH * 0.5) - 2, 4, 4, tagAlpha * speakGlow * spPulse, rr, rg, rb)
        layer:drawRectBorder(px, py, tagW, tagH, tagAlpha * speakGlow * 0.72, rr, rg, rb)
    end
    local railW = max(10, floor(tagW * (0.34 + lift * 0.66)))
    layer:drawRect(px + floor((tagW - railW) * 0.5), py + tagH - 2, railW, (isActive or speakGlow > 0.2) and 2 or 1,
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
