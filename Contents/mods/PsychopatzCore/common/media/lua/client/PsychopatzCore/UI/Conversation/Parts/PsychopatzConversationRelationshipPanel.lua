-- Core-owned 2D Relationship Graph matching Project Hoomans' exact visual
-- design: PITY (amber) / ADMIRE (green) / DESPISE (blue) / FEAR (teal),
-- X = Respect (-100..+100), Y = Approval (+100..-100), white diamond marker.
-- Mounted below the portrait in single-NPC mode whenever no adopter supplies
-- its own `relationship` extension part (e.g. standalone DynamicTrading).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationRelationshipPanel = PsychopatzConversationPart:derive(
    "PsychopatzConversationRelationshipPanel"
)

local Panel = PsychopatzConversationRelationshipPanel

-- Exact Project Hoomans RelationshipGraphPanel palette.
local COLORS = {
    background = { 0.96, 0.055, 0.055, 0.055 },
    pity = { 0.90, 0.42, 0.22, 0.25 },
    admire = { 0.90, 0.16, 0.32, 0.20 },
    despise = { 0.90, 0.12, 0.31, 0.34 },
    fear = { 0.90, 0.16, 0.26, 0.32 },
    grid = { 0.72, 0.62, 0.68, 0.72 },
    border = { 0.95, 0.34, 0.76, 0.48 },
}

local function clamp(value, lo, hi)
    value = tonumber(value) or 0
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function attitudeLabel(approval, respect)
    if approval >= 0 and respect >= 0 then return "Admire" end
    if approval >= 0 and respect < 0 then return "Pity" end
    if approval < 0 and respect >= 0 then return "Fear" end
    if approval < 0 and respect < 0 then return "Despise" end
    return "Indifferent"
end

local function signed(value)
    return string.format("%+.1f", tonumber(value) or 0)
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
    local approval = tonumber(live and live.approval) or tonumber(base.approval) or 0
    local respect = tonumber(live and live.respect) or tonumber(base.respect) or 0
    local familiarity = tonumber(live and live.familiarity) or tonumber(base.familiarity) or 0
    return clamp(approval, -100, 100), clamp(respect, -100, 100), clamp(familiarity, 0, 100)
end

function Panel:setRelationship(rel)
    if type(rel) == "table" then
        self.relationship = rel
    end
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

function Panel:render()
    ISPanel.render(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 then return end
    local approval, respect, familiarity = self:resolveRelationship()
    local attitude = (approval == 0 and respect == 0) and "Indifferent" or attitudeLabel(approval, respect)

    local pad = 10
    local headerH = 22
    local footerH = 38
    local availW = math.max(60, self.width - pad * 2)
    local availH = math.max(60, self.height - headerH - footerH)
    local size = math.max(60, math.min(availW, availH))
    local half = size * 0.5
    local gx = math.floor((self.width - size) * 0.5)
    local gy = headerH + math.floor((availH - size) * 0.5)

    -- 4 exact PH quadrants
    self:drawRect(gx, gy, half, half, alpha * COLORS.pity[1], COLORS.pity[2], COLORS.pity[3], COLORS.pity[4])
    self:drawRect(gx + half, gy, half, half, alpha * COLORS.admire[1], COLORS.admire[2], COLORS.admire[3], COLORS.admire[4])
    self:drawRect(gx, gy + half, half, half, alpha * COLORS.despise[1], COLORS.despise[2], COLORS.despise[3], COLORS.despise[4])
    self:drawRect(gx + half, gy + half, half, half, alpha * COLORS.fear[1], COLORS.fear[2], COLORS.fear[3], COLORS.fear[4])

    -- Crosshairs & border
    self:drawRect(gx, gy + half, size, 1, alpha * COLORS.grid[1], COLORS.grid[2], COLORS.grid[3], COLORS.grid[4])
    self:drawRect(gx + half, gy, 1, size, alpha * COLORS.grid[1], COLORS.grid[2], COLORS.grid[3], COLORS.grid[4])
    self:drawRectBorder(gx, gy, size, size, alpha * COLORS.border[1], COLORS.border[2], COLORS.border[3], COLORS.border[4])

    -- Quadrant labels
    local labels = {
        { "PITY", gx + half * 0.5, gy + 6 },
        { "ADMIRE", gx + half * 1.5, gy + 6 },
        { "DESPISE", gx + half * 0.5, gy + size - 18 },
        { "FEAR", gx + half * 1.5, gy + size - 18 },
    }
    for i = 1, #labels do
        self:drawTextCentre(labels[i][1], labels[i][2], labels[i][3], 0.88, 0.91, 0.93, alpha * 0.92, UIFont.Small)
    end

    -- Exact PH axis mapping: X = Respect (-100..+100), Y = Approval (+100 top .. -100 bottom)
    local mx = math.floor(gx + ((respect + 100) / 200) * size)
    local my = math.floor(gy + ((100 - approval) / 200) * size)
    self:drawDiamond(mx, my, alpha)

    -- Clean footer summary
    local fy = gy + size + 5
    self:drawTextCentre(
        attitude .. "  (" .. signed(approval) .. " / " .. signed(respect) .. ")",
        math.floor(self.width * 0.5), fy, 0.90, 0.93, 0.95, alpha, UIFont.Small
    )
    self:drawTextCentre(
        "Familiarity " .. signed(familiarity),
        math.floor(self.width * 0.5), fy + 16, 0.62, 0.68, 0.73, alpha * 0.90, UIFont.Tiny or UIFont.Small
    )
end

function Panel:new(x, y, width, height, options)
    options = options or {}
    options.partID = "relationship"
    options.minimumWidth = options.minimumWidth or 160
    options.minimumHeight = options.minimumHeight or 200
    options.title = options.title or {
        key = "UI_PsychopatzConversation_Relationship",
        fallback = "RELATIONSHIP",
    }
    local o = PsychopatzConversationPart.new(self, x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    o.relationship = type(options.relationship) == "table" and options.relationship or nil
    return o
end

return Panel
