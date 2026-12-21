-- Core-owned 2D Relationship Graph matching Project Hoomans' exact
-- ISPNCConversationRelationshipPanel + ISPNCRelationshipGraphPanel (graphOnly)
-- visual design: edge-to-edge square map, zero footer labels, PITY/ADMIRE/
-- DESPISE/FEAR quadrants, X = Respect (-100..+100), Y = Approval (+100..-100),
-- white diamond marker, hover tooltip, and optional requirement/departure
-- threshold overlays.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationRelationshipPanel = PsychopatzConversationPart:derive(
    "PsychopatzConversationRelationshipPanel"
)

local Panel = PsychopatzConversationRelationshipPanel

local NEUTRAL_BAND = 10

local COLORS = {
    background = { 0.96, 0.055, 0.055, 0.055 },
    pity = { 0.90, 0.42, 0.22, 0.25 },
    admire = { 0.90, 0.16, 0.32, 0.20 },
    despise = { 0.90, 0.12, 0.31, 0.34 },
    fear = { 0.90, 0.16, 0.26, 0.32 },
    success = { 0.56, 0.05, 0.82, 0.20 },
    grid = { 0.72, 0.62, 0.68, 0.72 },
    border = { 0.95, 0.34, 0.76, 0.48 },
    departure = { 0.98, 0.10, 0.10, 0.92 },
}

local function clamp(value, lo, hi)
    value = tonumber(value) or 0
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function signed(value)
    return string.format("%+.1f", tonumber(value) or 0)
end

local function capitalize(value)
    value = tostring(value or "indifferent")
    return string.upper(string.sub(value, 1, 1)) .. string.sub(value, 2)
end

local function classifyAxis(value)
    value = clamp(value, -100, 100)
    if value >= NEUTRAL_BAND then return 1 end
    if value <= -NEUTRAL_BAND then return -1 end
    return 0
end

local function resolveAttitude(approval, respect)
    local approvalAxis = classifyAxis(approval)
    local respectAxis = classifyAxis(respect)
    if approvalAxis > 0 and respectAxis > 0 then return "admire" end
    if approvalAxis > 0 and respectAxis < 0 then return "pity" end
    if approvalAxis < 0 and respectAxis > 0 then return "fear" end
    if approvalAxis < 0 and respectAxis < 0 then return "despise" end
    if approvalAxis > 0 then return "sympathetic" end
    if approvalAxis < 0 then return "dislikes" end
    if respectAxis > 0 then return "impressed" end
    if respectAxis < 0 then return "dismissive" end
    return "indifferent"
end

local function previewText(evaluation)
    local requirement = evaluation and evaluation.requirement or nil
    if type(requirement) ~= "table" then return nil end
    local id = string.upper(tostring(requirement.id or ""))
    if id == "" then return nil end
    if requirement.enabled ~= true then
        return id
    end
    return "REQ " .. id .. " >= " .. signed(evaluation.threshold)
end

local function relationshipToScreen(approval, respect, gx, gy, size)
    local nx = (clamp(respect, -100, 100) + 100) / 200
    local ny = (100 - clamp(approval, -100, 100)) / 200
    return gx + nx * size, gy + ny * size
end

function Panel:resolveRelationship()
    local owner = self.owner
    local spec = owner and owner.spec or nil
    local actorID = tostring((spec and spec.npcID) or "")
    local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
    local live = (actorID ~= "" and socialClient and type(socialClient.GetState) == "function")
        and socialClient.GetState(actorID) or nil
    local ctx = spec and type(spec.context) == "table" and spec.context or nil
    local base = (ctx and type(ctx.relationship) == "table" and ctx.relationship)
        or (self.relationship) or {}
    local approval = clamp(tonumber(live and live.approval) or tonumber(base.approval) or 0, -100, 100)
    local respect = clamp(tonumber(live and live.respect) or tonumber(base.respect) or 0, -100, 100)
    return approval, respect
end

function Panel:setRelationship(rel)
    if type(rel) == "table" then
        self.relationship = rel
    end
end

function Panel:setEvaluation(evaluation)
    if type(evaluation) == "table" then
        self.evaluation = evaluation
    end
end

function Panel:setRequirement(requirement, context)
    self.requirement = requirement
    self.requirementContext = type(context) == "table" and context or {}
    return true
end

function Panel:setDeparturePreview(preview)
    self.departurePreview = type(preview) == "table" and preview or nil
end

function Panel:drawColorRect(x, y, width, height, color, contentOpacity)
    self:drawRect(
        x, y,
        math.max(0, width),
        math.max(0, height),
        contentOpacity * color[1],
        color[2], color[3], color[4]
    )
end

function Panel:drawDiamond(x, y, alpha)
    local rows = {
        { -1, 2 }, { -3, 6 }, { -5, 10 },
        { -3, 6 }, { -1, 2 },
    }
    for i = 1, #rows do
        self:drawRect(x + rows[i][1], y - 3 + i, rows[i][2], 1, alpha, 1, 1, 1)
    end
end

function Panel:drawSuccessRegion(gx, gy, size, evaluation, contentOpacity)
    local requirement = evaluation and evaluation.requirement or nil
    if type(requirement) ~= "table" or requirement.enabled ~= true then return end
    local approvalWeight = tonumber(requirement.approvalWeight) or 0
    local respectWeight = tonumber(requirement.respectWeight) or 0
    local threshold = tonumber(evaluation.threshold) or tonumber(requirement.threshold) or 0
    local bonus = tonumber(evaluation.contextBonus) or 0
    local minApproval = requirement.minimumApproval
    local minRespect = requirement.minimumRespect
    local strips = math.max(24, math.floor(size / 6))
    local stripWidth = size / strips
    for index = 0, strips - 1 do
        local respect = -100 + ((index + 0.5) / strips) * 200
        if minRespect == nil or respect >= minRespect then
            local drawY
            local drawHeight
            if math.abs(approvalWeight) >= 0.0001 then
                local boundary = (threshold - bonus - respectWeight * respect) / approvalWeight
                if minApproval ~= nil then
                    boundary = math.max(boundary, minApproval)
                end
                boundary = clamp(boundary, -100, 100)
                local boundaryY = gy + ((100 - boundary) / 200) * size
                if approvalWeight > 0 then
                    drawY = gy
                    drawHeight = boundaryY - gy
                else
                    drawY = boundaryY
                    drawHeight = gy + size - boundaryY
                end
            elseif (respectWeight * respect + bonus) >= threshold then
                drawY = gy
                drawHeight = size
            end
            if drawY and drawHeight and drawHeight > 0 then
                self:drawColorRect(
                    gx + index * stripWidth, drawY,
                    stripWidth + 1, drawHeight,
                    COLORS.success, contentOpacity
                )
            end
        end
    end
end

function Panel:drawDepartureThreshold(gx, gy, size, evaluation, contentOpacity)
    local preview = self.departurePreview
    local req = evaluation and evaluation.requirement or nil
    if type(preview) ~= "table" or type(req) ~= "table" then return end
    if req.id ~= "recruit" and req.id ~= "departure" then return end
    local approval = clamp(preview.approvalThreshold ~= nil and preview.approvalThreshold or -60, -100, 100)
    local respect = clamp(preview.respectThreshold ~= nil and preview.respectThreshold or -60, -100, 100)
    local _, approvalY = relationshipToScreen(approval, -100, gx, gy, size)
    local respectX = relationshipToScreen(0, respect, gx, gy, size)
    self:drawRect(gx, approvalY, size, 2, contentOpacity * COLORS.departure[1],
        COLORS.departure[2], COLORS.departure[3], COLORS.departure[4])
    self:drawRect(respectX, gy, 2, size, contentOpacity * COLORS.departure[1],
        COLORS.departure[2], COLORS.departure[3], COLORS.departure[4])
end

function Panel:drawHover(gx, gy, size, markerX, markerY, approval, respect, attitude, evaluation, contentOpacity)
    if type(self.isMouseOver) ~= "function" or not self:isMouseOver() then return end
    if type(self.getMouseX) ~= "function" or type(self.getMouseY) ~= "function" then return end
    local mouseX = self:getMouseX()
    local mouseY = self:getMouseY()
    local lines
    if math.abs(mouseX - markerX) <= 10 and math.abs(mouseY - markerY) <= 10 then
        lines = {
            "Current relationship",
            "Approval: " .. signed(approval),
            "Respect: " .. signed(respect),
            "Attitude: " .. capitalize(attitude),
        }
    elseif self.departurePreview and evaluation and evaluation.requirement
        and (evaluation.requirement.id == "recruit" or evaluation.requirement.id == "departure")
        and mouseX >= gx and mouseX <= gx + size
        and mouseY >= gy and mouseY <= gy + size
    then
        local hRespect = -100 + ((mouseX - gx) / size) * 200
        local hApproval = 100 - ((mouseY - gy) / size) * 200
        local aThr = tonumber(self.departurePreview.approvalThreshold) or -60
        local rThr = tonumber(self.departurePreview.respectThreshold) or -60
        if hApproval <= aThr and hRespect <= rThr then
            lines = {
                "DISBAND THRESHOLD",
                "Approval: " .. signed(aThr) .. " or lower",
                "Respect: " .. signed(rThr) .. " or lower",
                "Both lines must be crossed; personality modifies them.",
            }
        end
    end
    if not lines then return end
    local w = 260
    local h = 12 + #lines * 18
    local tx = math.min(self.width - w - 6, math.max(6, mouseX + 14))
    local ty = math.min(self.height - h - 6, math.max(6, mouseY + 14))
    self:drawRect(tx, ty, w, h, contentOpacity * 0.96, 0.03, 0.03, 0.03)
    self:drawRectBorder(tx, ty, w, h, contentOpacity * 0.90, 0.4, 0.8, 0.55)
    for i = 1, #lines do
        self:drawText(lines[i], tx + 8, ty + 5 + (i - 1) * 18,
            0.94, 0.96, 0.97, contentOpacity, UIFont.Small)
    end
end

function Panel:onPartResize()
    local headerH = tonumber(self.headerHeight) or 24
    local desiredHeight = self.width + headerH - 1
    local rootHeight = self.parent and self.parent.getHeight and self.parent:getHeight() or nil
    if rootHeight then
        desiredHeight = math.min(desiredHeight, rootHeight - self:getY())
    end
    if desiredHeight > 0 and self.height ~= desiredHeight then
        self:setHeight(desiredHeight)
    end
    PsychopatzConversationPart.onPartResize(self)
end

function Panel:prerender()
    PsychopatzConversationPart.prerender(self)
    local text = previewText(self.evaluation)
    if not text then return end
    local contentOpacity = self:getContentOpacity()
    local accent = self:getAccentColor()
    local color = accent
    local req = self.evaluation and self.evaluation.requirement or nil
    if req and req.id == "departure" then
        color = { r = 0.98, g = 0.10, b = 0.10 }
    elseif req and req.enabled == true then
        color = self.evaluation.insideSuccessRegion
            and { r = 0.35, g = 0.92, b = 0.48 }
            or { r = 0.96, g = 0.58, b = 0.35 }
    end
    local x = math.max(112, self.width - 18 - #text * 7)
    self:drawText(text, x, 5, color.r, color.g, color.b, contentOpacity, UIFont.Small)
end

function Panel:render()
    ISPanel.render(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 then return end

    local approval, respect = self:resolveRelationship()
    local attitude = resolveAttitude(approval, respect)
    local headerH = tonumber(self.headerHeight) or 24
    local padX = 5
    local top = headerH + 4
    local availW = math.max(2, self.width - padX * 2)
    local availH = math.max(2, self.height - top - 5)
    local size = math.max(2, math.min(availW, availH))
    local half = size * 0.5
    local gx = padX + math.floor((availW - size) * 0.5)
    local gy = top

    -- Graph background surface (matches ISPNCRelationshipGraphPanel)
    self:drawColorRect(padX, top, availW, availH, COLORS.background, alpha)

    -- 4 exact PH quadrants
    self:drawColorRect(gx, gy, half, half, COLORS.pity, alpha)
    self:drawColorRect(gx + half, gy, half, half, COLORS.admire, alpha)
    self:drawColorRect(gx, gy + half, half, half, COLORS.despise, alpha)
    self:drawColorRect(gx + half, gy + half, half, half, COLORS.fear, alpha)

    -- Optional threshold / departure overlays (shown when adopter supplies evaluation)
    self:drawSuccessRegion(gx, gy, size, self.evaluation, alpha)
    self:drawDepartureThreshold(gx, gy, size, self.evaluation, alpha)

    -- Crosshairs & border
    self:drawRect(gx, gy + half, size, 1, alpha * COLORS.grid[1], COLORS.grid[2], COLORS.grid[3], COLORS.grid[4])
    self:drawRect(gx + half, gy, 1, size, alpha * COLORS.grid[1], COLORS.grid[2], COLORS.grid[3], COLORS.grid[4])
    self:drawRectBorder(gx, gy, size, size, alpha * COLORS.border[1], COLORS.border[2], COLORS.border[3], COLORS.border[4])

    -- Quadrant labels only — zero footer labels (exact graphOnly parity)
    local labels = {
        { "PITY", gx + half * 0.5, gy + 9 },
        { "ADMIRE", gx + half * 1.5, gy + 9 },
        { "DESPISE", gx + half * 0.5, gy + size - 22 },
        { "FEAR", gx + half * 1.5, gy + size - 22 },
    }
    for i = 1, #labels do
        self:drawTextCentre(labels[i][1], labels[i][2], labels[i][3],
            0.88, 0.91, 0.93, alpha * 0.92, UIFont.Small)
    end

    -- Exact PH axis mapping: X = Respect (-100..+100), Y = Approval (+100 top .. -100 bottom)
    local markerX, markerY = relationshipToScreen(approval, respect, gx, gy, size)
    self:drawDiamond(math.floor(markerX), math.floor(markerY), alpha)

    -- Hover tooltip for current relationship & disband threshold
    self:drawHover(gx, gy, size, markerX, markerY, approval, respect, attitude, self.evaluation, alpha)
end

function Panel:new(x, y, width, height, options)
    options = options or {}
    options.partID = "relationship"
    options.minimumWidth = options.minimumWidth or 200
    options.minimumHeight = options.minimumHeight or 200
    options.title = options.title or {
        key = "UI_PsychopatzConversation_Panel_CurrentRelation",
        fallback = "CURRENT RELATION",
    }
    options.editLabel = options.editLabel or {
        key = "UI_PsychopatzConversation_Panel_CurrentRelationEdit",
        fallback = "Current relation",
    }
    local initialHeight = width and (width + 23) or height
    local o = PsychopatzConversationPart.new(self, x, y, width, initialHeight, options)
    setmetatable(o, self)
    self.__index = self
    o.relationship = type(options.relationship) == "table" and options.relationship or nil
    o.evaluation = type(options.evaluation) == "table" and options.evaluation or nil
    o.departurePreview = type(options.departurePreview) == "table" and options.departurePreview or nil
    return o
end

return Panel
