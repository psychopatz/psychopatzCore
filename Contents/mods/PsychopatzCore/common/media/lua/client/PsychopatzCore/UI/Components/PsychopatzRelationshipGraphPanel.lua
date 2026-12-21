-- Unified approval/respect relationship map widget shared by both conversation
-- overlays (graphOnly = true) and relationship inspectors (graphOnly = false).
-- Uses PsychopatzCore.RelationshipGraph as its single math/requirement source.
-- Kahlua2-safe Lua 5.1.

require "ISUI/ISPanel"
local Graph = require "PsychopatzCore/Actors/PsychopatzRelationshipGraph"

PsychopatzCore = PsychopatzCore or {}
PsychopatzRelationshipGraphPanel = ISPanel:derive("PsychopatzRelationshipGraphPanel")
PsychopatzCore.RelationshipGraphPanel = PsychopatzRelationshipGraphPanel

local Panel = PsychopatzRelationshipGraphPanel

local COLORS = {
    background = { 0.96, 0.055, 0.055, 0.055 },
    pity = { 0.90, 0.42, 0.22, 0.25 },
    admire = { 0.90, 0.16, 0.32, 0.20 },
    despise = { 0.90, 0.12, 0.31, 0.34 },
    fear = { 0.90, 0.16, 0.26, 0.32 },
    success = { 0.56, 0.05, 0.82, 0.20 },
    grid = { 0.72, 0.62, 0.68, 0.72 },
    text = { 1, 0.88, 0.91, 0.94 },
    muted = { 1, 0.62, 0.68, 0.73 },
    border = { 0.95, 0.34, 0.76, 0.48 },
    departure = { 0.98, 0.10, 0.10, 0.92 },
}

local function signed(value)
    return string.format("%+.1f", tonumber(value) or 0)
end

local function capitalize(value)
    value = tostring(value or "indifferent")
    return string.upper(string.sub(value, 1, 1)) .. string.sub(value, 2)
end

function Panel:setOpacity(value, contentValue)
    self.opacity = math.max(0, math.min(1, tonumber(value) or 1))
    self.contentOpacity = math.max(0, math.min(1, tonumber(contentValue) or self.opacity))
end

function Panel:getOpacity()
    return self.opacity == nil and 1 or self.opacity
end

function Panel:getContentOpacity()
    return self.contentOpacity == nil and self:getOpacity() or self.contentOpacity
end

function Panel:alpha(value)
    return (tonumber(value) or 1) * self:getOpacity()
end

function Panel:contentAlpha(value)
    return (tonumber(value) or 1) * self:getContentOpacity()
end

function Panel:initialise()
    ISPanel.initialise(self)
    self.background = false
end

function Panel:setView(approval, respect, requirement, context)
    self.evaluation = Graph.Evaluate(approval, respect, requirement, context)
end

function Panel:getEvaluation()
    return self.evaluation
end

function Panel:setEvaluation(evaluation)
    if type(evaluation) == "table" then
        self.evaluation = evaluation
    end
end

function Panel:setGraphOnly(enabled)
    self.graphOnly = enabled == true
end

function Panel:setDeparturePreview(preview)
    self.departurePreview = type(preview) == "table" and preview or nil
end

function Panel:drawColorRect(x, y, width, height, color, role)
    local alpha = role == "content"
        and self:contentAlpha(color[1]) or self:alpha(color[1])
    self:drawRect(
        x, y,
        math.max(0, width),
        math.max(0, height),
        alpha, color[2], color[3], color[4]
    )
end

function Panel:drawSuccessRegion(x, y, size, evaluation)
    local requirement = evaluation and evaluation.requirement or nil
    if not requirement or requirement.enabled == false then return end
    local strips = math.max(24, math.floor(size / 6))
    local stripWidth = size / strips
    local approvalWeight = requirement.approvalWeight
    for index = 0, strips - 1 do
        local normalizedX = (index + 0.5) / strips
        local respect = -100 + normalizedX * 200
        local boundary = Graph.BoundaryApprovalAtRespect(
            respect, requirement, evaluation.contextBonus
        )
        local drawY
        local drawHeight
        if boundary then
            boundary = math.max(-100, math.min(100, boundary))
            local boundaryY = y + ((100 - boundary) / 200) * size
            if approvalWeight > 0 then
                drawY = y
                drawHeight = boundaryY - y
            else
                drawY = boundaryY
                drawHeight = y + size - boundaryY
            end
        else
            local probe = Graph.Evaluate(
                0, respect, requirement, { bonus = evaluation.contextBonus }
            )
            if probe.insideSuccessRegion then
                drawY = y
                drawHeight = size
            end
        end
        if drawY and drawHeight and drawHeight > 0 then
            self:drawColorRect(
                x + index * stripWidth, drawY,
                stripWidth + 1, drawHeight,
                COLORS.success, "content"
            )
        end
    end
end

function Panel:drawDiamond(x, y)
    local rows = {
        { -1, 2 }, { -3, 6 }, { -5, 10 },
        { -3, 6 }, { -1, 2 },
    }
    for index = 1, #rows do
        local row = rows[index]
        self:drawRect(x + row[1], y - 3 + index, row[2], 1, self:contentAlpha(1), 1, 1, 1)
    end
end

function Panel:drawHover(graphX, graphY, graphSize, markerX, markerY, evaluation)
    if type(self.isMouseOver) ~= "function" or not self:isMouseOver() then return end
    if type(self.getMouseX) ~= "function" or type(self.getMouseY) ~= "function" then return end
    local mouseX = self:getMouseX()
    local mouseY = self:getMouseY()
    local lines
    if math.abs(mouseX - markerX) <= 10 and math.abs(mouseY - markerY) <= 10 then
        lines = {
            "Current relationship",
            "Approval: " .. signed(evaluation.approval),
            "Respect: " .. signed(evaluation.respect),
            "Attitude: " .. capitalize(evaluation.attitude),
        }
    elseif self.departurePreview
        and evaluation.requirement
        and (evaluation.requirement.id == "recruit"
            or evaluation.requirement.id == "departure")
        and mouseX >= graphX and mouseX <= graphX + graphSize
        and mouseY >= graphY and mouseY <= graphY + graphSize
    then
        local respect = -100 + ((mouseX - graphX) / graphSize) * 200
        local approval = 100 - ((mouseY - graphY) / graphSize) * 200
        if approval <= (tonumber(self.departurePreview.approvalThreshold) or -60)
            and respect <= (tonumber(self.departurePreview.respectThreshold) or -60)
        then
            lines = {
                "DISBAND THRESHOLD",
                "Approval: " .. signed(self.departurePreview.approvalThreshold) .. " or lower",
                "Respect: " .. signed(self.departurePreview.respectThreshold) .. " or lower",
                "Both lines must be crossed; personality modifies them.",
            }
        end
    elseif evaluation.requirement and evaluation.requirement.enabled
        and mouseX >= graphX and mouseX <= graphX + graphSize
        and mouseY >= graphY and mouseY <= graphY + graphSize
    then
        local respect = -100 + ((mouseX - graphX) / graphSize) * 200
        local approval = 100 - ((mouseY - graphY) / graphSize) * 200
        local hovered = Graph.Evaluate(
            approval, respect, evaluation.requirement, { bonus = evaluation.contextBonus }
        )
        if hovered.insideSuccessRegion then
            lines = {
                "Acceptance region",
                "This action meets its normal threshold here.",
                "Context may still affect authoritative resolution.",
            }
        end
    end
    if not lines then return end
    local width = 300
    local height = 12 + #lines * 18
    local x = math.min(self.width - width - 6, math.max(6, mouseX + 14))
    local y = math.min(self.height - height - 6, math.max(6, mouseY + 14))
    self:drawRect(x, y, width, height, self:contentAlpha(0.96), 0.03, 0.03, 0.03)
    self:drawRectBorder(x, y, width, height, self:contentAlpha(0.9), 0.4, 0.8, 0.55)
    for index = 1, #lines do
        self:drawText(
            lines[index], x + 8, y + 5 + (index - 1) * 18,
            0.94, 0.96, 0.97, self:contentAlpha(1), UIFont.Small
        )
    end
end

function Panel:drawDepartureThreshold(graphX, graphY, graphSize, evaluation)
    local preview = self.departurePreview
    if not preview or not evaluation or not evaluation.requirement
        or (evaluation.requirement.id ~= "recruit"
            and evaluation.requirement.id ~= "departure")
    then
        return
    end
    local approval = math.max(-100, math.min(100, tonumber(preview.approvalThreshold) or -60))
    local respect = math.max(-100, math.min(100, tonumber(preview.respectThreshold) or -60))
    local _, approvalY = Graph.RelationshipToScreen(
        approval, -100, graphX, graphY, graphSize, graphSize
    )
    local respectX = Graph.RelationshipToScreen(
        0, respect, graphX, graphY, graphSize, graphSize
    )
    self:drawRect(
        graphX, approvalY, graphSize, 2,
        self:contentAlpha(COLORS.departure[1]), COLORS.departure[2],
        COLORS.departure[3], COLORS.departure[4]
    )
    self:drawRect(
        respectX, graphY, 2, graphSize,
        self:contentAlpha(COLORS.departure[1]), COLORS.departure[2],
        COLORS.departure[3], COLORS.departure[4]
    )
end

local function drawGraphSurface(panel, graphX, graphY, graphSize, half, evaluation, contentOpacity)
    panel:drawColorRect(graphX, graphY, half, half, COLORS.pity, "content")
    panel:drawColorRect(graphX + half, graphY, half, half, COLORS.admire, "content")
    panel:drawColorRect(graphX, graphY + half, half, half, COLORS.despise, "content")
    panel:drawColorRect(graphX + half, graphY + half, half, half, COLORS.fear, "content")
    panel:drawSuccessRegion(graphX, graphY, graphSize, evaluation)
    panel:drawDepartureThreshold(graphX, graphY, graphSize, evaluation)
    panel:drawRect(
        graphX, graphY + half, graphSize, 1,
        panel:contentAlpha(COLORS.grid[1]), COLORS.grid[2], COLORS.grid[3], COLORS.grid[4]
    )
    panel:drawRect(
        graphX + half, graphY, 1, graphSize,
        panel:contentAlpha(COLORS.grid[1]), COLORS.grid[2], COLORS.grid[3], COLORS.grid[4]
    )
    panel:drawRectBorder(
        graphX, graphY, graphSize, graphSize,
        panel:contentAlpha(COLORS.border[1]), COLORS.border[2], COLORS.border[3], COLORS.border[4]
    )
    local labels = {
        { "PITY", graphX + half * 0.5, graphY + 9 },
        { "ADMIRE", graphX + half * 1.5, graphY + 9 },
        { "DESPISE", graphX + half * 0.5, graphY + graphSize - 22 },
        { "FEAR", graphX + half * 1.5, graphY + graphSize - 22 },
    }
    for i = 1, #labels do
        panel:drawTextCentre(
            labels[i][1], labels[i][2], labels[i][3],
            0.88, 0.91, 0.93, contentOpacity * 0.92, UIFont.Small
        )
    end
    local markerX, markerY = Graph.RelationshipToScreen(
        evaluation.approval, evaluation.respect, graphX, graphY, graphSize, graphSize
    )
    panel:drawDiamond(math.floor(markerX), math.floor(markerY))
    return markerX, markerY
end

local function drawGraphSummary(panel, graphY, graphSize, evaluation, contentOpacity, graphOnly)
    if graphOnly then return end
    panel:drawTextCentre(
        "RESPECT  -100                                      +100",
        panel.width / 2, graphY + graphSize + 7,
        0.62, 0.68, 0.73, contentOpacity, UIFont.Small
    )
    local summaryY = graphY + graphSize + 29
    panel:drawText(
        "Attitude: " .. capitalize(evaluation.attitude)
            .. "   Approval " .. signed(evaluation.approval)
            .. "   Respect " .. signed(evaluation.respect),
        10, summaryY, 0.90, 0.93, 0.95, contentOpacity, UIFont.Small
    )
    local resultText = evaluation.requirement.enabled
        and (
            "Score " .. signed(evaluation.finalScore)
            .. " / threshold " .. signed(evaluation.threshold)
            .. " / inside green: " .. tostring(evaluation.insideSuccessRegion)
        ) or "Green region disabled for relationship-only inspection"
    panel:drawText(
        resultText, 10, summaryY + 20,
        evaluation.insideSuccessRegion and 0.35 or 0.72,
        evaluation.insideSuccessRegion and 0.90 or 0.74,
        evaluation.insideSuccessRegion and 0.45 or 0.76,
        contentOpacity, UIFont.Small
    )
    panel:drawText(
        "Context " .. signed(evaluation.contextBonus)
            .. "   Base " .. signed(evaluation.baseScore),
        10, summaryY + 40, 0.62, 0.68, 0.73, contentOpacity, UIFont.Small
    )
    local modifierY = summaryY + 60
    local modifiers = evaluation.modifiers or {}
    for index = 1, math.min(2, #modifiers) do
        local modifier = modifiers[index]
        panel:drawText(
            signed(modifier.value) .. " " .. modifier.label,
            10, modifierY + (index - 1) * 18,
            modifier.value >= 0 and 0.42 or 0.93,
            modifier.value >= 0 and 0.82 or 0.52,
            modifier.value >= 0 and 0.48 or 0.45,
            contentOpacity, UIFont.Small
        )
    end
end

function Panel:render()
    ISPanel.render(self)
    local contentOpacity = self:getContentOpacity()
    local evaluation = self.evaluation or Graph.Evaluate(0, 0, "inspect")
    local graphOnly = self.graphOnly == true
    local top = graphOnly and 0 or 28
    local graphSize = graphOnly
        and math.max(2, math.min(self.width, self.height))
        or math.max(120, math.min(self.width - 24, self.height - 154))
    local graphX = math.floor((self.width - graphSize) / 2)
    local graphY = top
    local half = graphSize / 2
    self:drawColorRect(0, 0, self.width, self.height, COLORS.background, "content")
    if not graphOnly then
        self:drawTextCentre(
            tostring(evaluation.requirement.label),
            self.width / 2, 6, 0.90, 0.93, 0.95, contentOpacity, UIFont.Small
        )
    end
    local markerX, markerY = drawGraphSurface(
        self, graphX, graphY, graphSize, half, evaluation, contentOpacity
    )
    drawGraphSummary(self, graphY, graphSize, evaluation, contentOpacity, graphOnly)
    self:drawHover(graphX, graphY, graphSize, markerX, markerY, evaluation)
end

function Panel:new(x, y, width, height)
    local object = ISPanel:new(x, y, width, height)
    setmetatable(object, self)
    self.__index = self
    object.evaluation = Graph.Evaluate(0, 0, "inspect")
    object.graphOnly = false
    object.opacity = 1
    object.contentOpacity = 1
    return object
end

Panel.Internal = {
    Colors = COLORS,
    DrawGraphSurface = drawGraphSurface,
    DrawGraphSummary = drawGraphSummary,
}

return Panel
