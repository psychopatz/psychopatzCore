-- Hover hit-testing and mouse click dispatch for PsychopatzConversationSquadStage_Overlay.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Overlay = PsychopatzCore.Conversation.SquadStageOverlay
local Internal = Overlay.Internal
local floor = math.floor
local nowMillis = Internal.nowMillis
local pointInRect = Internal.pointInRect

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
    for i = 1, #slots do
        local s = slots[i]
        if s and pointInRect(s.plateBounds, mx, my) then
            return stageSelf:onAvatarClicked(i)
        end
    end
    local layerTop = tonumber(layer.y) or 0
    local hitIdx = findBestSlotAt(slots, layerTop, mx, my)
    if hitIdx then
        return stageSelf:onAvatarClicked(hitIdx)
    end
    if stageSelf.actionMenuOpen == true then
        stageSelf:closeActionMenu()
        return true
    end
    return false
end
