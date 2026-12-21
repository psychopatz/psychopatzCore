-- Core-owned 2D Relationship Grid panel (Approval x Respect) mounted in
-- PsychopatzConversationView below the portrait whenever no adopter supplies
-- its own `relationship` extension part (e.g. standalone DynamicTrading).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationRelationshipPanel = PsychopatzConversationPart:derive(
    "PsychopatzConversationRelationshipPanel"
)

local Panel = PsychopatzConversationRelationshipPanel

local function clamp(value, lo, hi)
    value = tonumber(value) or 0
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function attitudeLabel(approval, respect)
    if approval <= -25 then return "Hostile" end
    if approval <= -10 then return "Wary" end
    if approval >= 40 and respect >= 20 then return "Trusted" end
    if approval >= 25 then return "Friendly" end
    if approval >= 10 then return "Warm" end
    if respect >= 30 then return "Admired" end
    if respect <= -30 then return "Feared" end
    return "Neutral"
end

local function signed(value)
    return string.format("%+.0f", tonumber(value) or 0)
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

function Panel:render()
    ISPanel.render(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 then return end
    local accent = self:getAccentColor()
    local approval, respect, familiarity = self:resolveRelationship()
    local attitude = attitudeLabel(approval, respect)

    local pad = 10
    local headerH = 24
    local footerH = 44
    local availW = math.max(40, self.width - pad * 2)
    local availH = math.max(40, self.height - headerH - footerH - pad)
    local size = math.max(40, math.min(availW, availH))
    local gx = math.floor((self.width - size) * 0.5)
    local gy = headerH + math.floor((availH - size) * 0.5)
    local cx = gx + math.floor(size * 0.5)
    local cy = gy + math.floor(size * 0.5)

    -- Grid background & subtle quadrant shading
    self:drawRect(gx, gy, size, size, alpha * 0.72, 0.015, 0.025, 0.028)
    -- Top-right friendly quadrant tint
    self:drawRect(cx, gy, gx + size - cx, cy - gy, alpha * 0.14, 0.22, 0.72, 0.44)
    -- Bottom-left hostile quadrant tint
    self:drawRect(gx, cy, cx - gx, gy + size - cy, alpha * 0.14, 0.78, 0.24, 0.22)
    -- Minor gridlines (50% steps)
    local q = math.floor(size * 0.25)
    self:drawRect(gx + q, gy, 1, size, alpha * 0.16, accent.r, accent.g, accent.b)
    self:drawRect(gx + size - q, gy, 1, size, alpha * 0.16, accent.r, accent.g, accent.b)
    self:drawRect(gx, gy + q, size, 1, alpha * 0.16, accent.r, accent.g, accent.b)
    self:drawRect(gx, gy + size - q, size, 1, alpha * 0.16, accent.r, accent.g, accent.b)
    -- Primary axes (0,0)
    self:drawRect(cx, gy, 1, size, alpha * 0.45, accent.r, accent.g, accent.b)
    self:drawRect(gx, cy, size, 1, alpha * 0.45, accent.r, accent.g, accent.b)
    -- Border
    self:drawRectBorder(gx, gy, size, size, alpha * 0.75, accent.r, accent.g, accent.b)

    -- Tiny quadrant labels
    local tiny = UIFont.Tiny or UIFont.Small
    self:drawText("RESP+", cx + 4, gy + 2, 0.58, 0.76, 0.66, alpha * 0.75, tiny)
    self:drawText("APPR+", gx + size - 36, cy + 3, 0.58, 0.76, 0.66, alpha * 0.75, tiny)
    self:drawText("APPR-", gx + 3, cy + 3, 0.78, 0.54, 0.52, alpha * 0.70, tiny)

    -- Marker dot/diamond mapped from Approval (X: -100..+100), Respect (Y: +100 top .. -100 bottom)
    local mx = math.floor(cx + (approval / 100) * (size * 0.46))
    local my = math.floor(cy - (respect / 100) * (size * 0.46))
    local mr = (approval <= -15) and 0.96 or ((approval >= 25) and 0.34 or accent.r)
    local mg = (approval <= -15) and 0.30 or ((approval >= 25) and 0.88 or accent.g)
    local mb = (approval <= -15) and 0.28 or ((approval >= 25) and 0.56 or accent.b)
    self:drawRect(mx - 5, my - 5, 10, 10, alpha * 0.30, mr, mg, mb)
    self:drawRect(mx - 3, my - 3, 6, 6, alpha, mr, mg, mb)
    self:drawRectBorder(mx - 4, my - 4, 8, 8, alpha, 0.96, 0.98, 0.96)

    -- Footer attitude + numeric summary
    local fy = self.height - footerH + 4
    self:drawTextCentre(string.upper(attitude), math.floor(self.width * 0.5), fy,
        mr, mg, mb, alpha, UIFont.Small)
    self:drawTextCentre(
        "APP " .. signed(approval) .. "  RES " .. signed(respect),
        math.floor(self.width * 0.5), fy + 16,
        0.82, 0.88, 0.90, alpha * 0.92, tiny
    )
    self:drawTextCentre(
        "FAM " .. signed(familiarity),
        math.floor(self.width * 0.5), fy + 28,
        0.65, 0.72, 0.78, alpha * 0.80, tiny
    )
end

function Panel:new(x, y, width, height, options)
    options = options or {}
    options.partID = "relationship"
    options.minimumWidth = options.minimumWidth or 140
    options.minimumHeight = options.minimumHeight or 180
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
