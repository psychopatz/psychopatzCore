-- Unified draggable conversation framing around PsychopatzRelationshipGraphPanel.
-- Used directly by ProjectHoomans (with domain requirements) and standalone
-- DynamicTrading (with live Core social state and optional requirements).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"
local Graph = require "PsychopatzCore/Actors/PsychopatzRelationshipGraph"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
require "PsychopatzCore/UI/Components/PsychopatzRelationshipGraphPanel"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

PsychopatzConversationRelationshipPanel = PsychopatzConversationPart:derive(
    "PsychopatzConversationRelationshipPanel"
)

local Panel = PsychopatzConversationRelationshipPanel

local function signed(value)
    return string.format("%+.1f", tonumber(value) or 0)
end

local function previewText(evaluation)
    local requirement = evaluation and evaluation.requirement or nil
    if not requirement then return nil end
    local id = string.upper(tostring(requirement.id or ""))
    if id == "" then return nil end
    if requirement.enabled ~= true then
        return id
    end
    return "REQ " .. id .. " >= " .. signed(evaluation.threshold)
end

local function partCoordinate(part, panel, value, axis)
    local coordinate = tonumber(value) or 0
    local current = panel
    while current and current ~= part do
        local getter = axis == "x" and current.getX or current.getY
        local offset = getter and getter(current) or current[axis]
        coordinate = coordinate + (tonumber(offset) or 0)
        current = current.getParent and current:getParent() or current.parent
    end
    return coordinate
end

local function routeLayoutPointer(part, original, method, panel, x, y)
    if part and part.editMode then
        if method == "onMouseDown" then
            local result = part[method](
                part,
                partCoordinate(part, panel, x, "x"),
                partCoordinate(part, panel, y, "y")
            )
            if result and panel.setCapture then panel:setCapture(true) end
            part.layoutPointerPanel = panel
            return result
        end
        local result = part[method](part, x, y)
        if method == "onMouseUp" or method == "onMouseUpOutside" then
            if panel.setCapture then panel:setCapture(false) end
            if part.layoutPointerPanel == panel then part.layoutPointerPanel = nil end
        end
        return result
    end
    return original and original(panel, x, y) or false
end

local function installLayoutPointerBridge(part, panel)
    if not panel or panel.layoutPointerBridgeInstalled then return end
    panel.layoutPointerBridgeInstalled = true
    local originalMouseDown = panel.onMouseDown
    local originalMouseMove = panel.onMouseMove
    local originalMouseMoveOutside = panel.onMouseMoveOutside
    local originalMouseUp = panel.onMouseUp
    local originalMouseUpOutside = panel.onMouseUpOutside
    panel.onMouseDown = function(element, x, y)
        return routeLayoutPointer(part, originalMouseDown, "onMouseDown", element, x, y)
    end
    panel.onMouseMove = function(element, x, y)
        return routeLayoutPointer(part, originalMouseMove, "onMouseMove", element, x, y)
    end
    panel.onMouseMoveOutside = function(element, x, y)
        return routeLayoutPointer(part, originalMouseMoveOutside, "onMouseMoveOutside", element, x, y)
    end
    panel.onMouseUp = function(element, x, y)
        return routeLayoutPointer(part, originalMouseUp, "onMouseUp", element, x, y)
    end
    panel.onMouseUpOutside = function(element, x, y)
        return routeLayoutPointer(part, originalMouseUpOutside, "onMouseUpOutside", element, x, y)
    end
end

local ResizeGrip = ISPanel:derive("PsychopatzConversationRelationshipResizeGrip")

function ResizeGrip:initialise()
    ISPanel.initialise(self)
    self.background = false
    self.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self.borderColor = { r = 0, g = 0, b = 0, a = 0 }
end

function ResizeGrip:prerender()
    if not self.owner or not self.owner.editMode then return end
    self:drawRect(0, 0, self.width, self.height, 0.85, 0.30, 0.82, 1.0)
end

function ResizeGrip:onMouseDown(x, y)
    if not self.owner or not self.owner.editMode then return false end
    local accepted = self.owner:onMouseDown(self.x + x, self.y + y)
    if accepted and self.setCapture then self:setCapture(true) end
    if accepted then self.owner.layoutPointerPanel = self end
    return accepted
end

function ResizeGrip:onMouseMove(dx, dy)
    if not self.owner or not self.owner.editMode then return false end
    return self.owner:onMouseMove(dx, dy)
end

function ResizeGrip:onMouseMoveOutside(dx, dy)
    if not self.owner or not self.owner.editMode then return false end
    return self.owner:onMouseMoveOutside(dx, dy)
end

function ResizeGrip:onMouseUp(x, y)
    if not self.owner then return false end
    local accepted = self.owner:onMouseUp(self.x + x, self.y + y)
    if self.setCapture then self:setCapture(false) end
    if self.owner.layoutPointerPanel == self then self.owner.layoutPointerPanel = nil end
    return accepted
end

function ResizeGrip:onMouseUpOutside(x, y)
    if not self.owner then return false end
    local accepted = self.owner:onMouseUpOutside(self.x + x, self.y + y)
    if self.setCapture then self:setCapture(false) end
    if self.owner.layoutPointerPanel == self then self.owner.layoutPointerPanel = nil end
    return accepted
end

function ResizeGrip:new(x, y, width, height, owner)
    local o = ISPanel.new(self, x, y, width, height)
    o.owner = owner
    return o
end

function Panel:resolveLiveRelationship()
    local owner = self.owner
    local spec = owner and owner.spec or nil
    local actorID = tostring((spec and spec.npcID) or "")
    local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
    local live = (actorID ~= "" and socialClient and type(socialClient.GetState) == "function")
        and socialClient.GetState(actorID) or nil
    local ctx = spec and type(spec.context) == "table" and spec.context or nil
    local base = (type(self.relationship) == "table" and self.relationship)
        or (ctx and type(ctx.relationship) == "table" and ctx.relationship)
        or {}
    return SocialBonds.NormalizeClientSummary(base, live)
end

function Panel:evaluateCurrent(summary, requirement, context)
    if type(self.evaluationBuilder) == "function" then
        return self.evaluationBuilder(summary, requirement, context)
    end
    summary = type(summary) == "table" and summary or self:resolveLiveRelationship()
    return Graph.Evaluate(
        summary.approval,
        summary.respect,
        requirement or self.requirement or "inspect",
        context or self.requirementContext
    )
end

function Panel:createChildren()
    PsychopatzConversationPart.createChildren(self)
    local headerH = tonumber(self.headerHeight) or 24
    local graphClass = self.graphClass or PsychopatzRelationshipGraphPanel
    self.graph = graphClass:new(
        5, headerH + 4,
        self.width - 10, self.height - headerH - 9
    )
    self.graph:initialise()
    self.graph:instantiate()
    self.graph:setGraphOnly(true)
    installLayoutPointerBridge(self, self.graph)
    self:addChild(self.graph)
    self.resizeGrip = ResizeGrip:new(self.width - 14, self.height - 14, 14, 14, self)
    self.resizeGrip:initialise()
    self.resizeGrip:instantiate()
    self.resizeGrip:setVisible(self.editMode == true)
    self:addChild(self.resizeGrip)
    self:setRelationship(self.relationship)
end

function Panel:prerender()
    PsychopatzConversationPart.prerender(self)
    if self.graph then
        if self.graph.setOpacity then
            self.graph:setOpacity(self:getBackgroundOpacity(), self:getContentOpacity())
        end
        -- Keep Core standalone panels synced with live ActorSocialClient updates.
        if not self.evaluationBuilder and self.graph.setEvaluation then
            self.graph:setEvaluation(self:evaluateCurrent())
        end
    end
    local evaluation = self.graph and self.graph.getEvaluation
        and self.graph:getEvaluation() or nil
    local liveRel = self:resolveLiveRelationship()
    local bondBadge, bondDesc = SocialBonds.FormatBadge(liveRel.bond, liveRel)
    local text = previewText(evaluation)
    local accent = self:getAccentColor()
    local color = accent
    local showReq = evaluation and evaluation.requirement
        and (evaluation.requirement.id == "departure" or evaluation.requirement.enabled == true)
    if showReq and text then
        if evaluation.requirement.id == "departure" then
            color = { r = 0.98, g = 0.10, b = 0.10 }
        else
            color = evaluation.insideSuccessRegion
                and { r = 0.35, g = 0.92, b = 0.48 }
                or { r = 0.96, g = 0.58, b = 0.35 }
        end
    elseif bondBadge and bondBadge ~= "" then
        text = bondBadge
        if bondDesc.isEstranged or bondDesc.bondClass == "enmity" then
            color = { r = 0.96, g = 0.36, b = 0.36 }
        elseif bondDesc.bondClass == "lover" then
            color = { r = 0.98, g = 0.56, b = 0.78 }
        elseif bondDesc.bondClass == "family" then
            color = { r = 0.42, g = 0.88, b = 0.96 }
        elseif bondDesc.bondClass == "friend" then
            color = { r = 0.40, g = 0.92, b = 0.54 }
        end
    end
    if text then
        local x = math.max(112, self.width - 18 - #text * 7)
        self:drawText(text, x, 5, color.r, color.g, color.b, self:getContentOpacity(), UIFont.Small)
    end

    -- Word-of-mouth hearsay intel line (zero extra network traffic; reads cached ActorKnowledgeClient).
    local owner = self.owner
    local spec = owner and owner.spec or nil
    local actorID = tostring((spec and spec.npcID) or "")
    if actorID ~= "" and self.height >= 120 then
        local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        local inq = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
        local snap = (akClient and type(akClient.Get) == "function") and akClient.Get(actorID) or nil
        local intel = (snap and inq and type(inq.FormatKnowledgeSummary) == "function")
            and inq.FormatKnowledgeSummary(snap) or nil
        if type(intel) == "string" and intel ~= "" then
            self:drawText(intel, 8, self.height - 16, 0.72, 0.86, 0.94, self:getContentOpacity(), UIFont.Small)
        end
    end
end

function Panel:setRelationship(summary)
    if type(self.summaryNormalizer) == "function" then
        self.relationship = self.summaryNormalizer(summary)
    else
        self.relationship = type(summary) == "table" and summary or self.relationship
    end
    self.departurePreview = type(summary) == "table" and summary.departurePreview or nil
    if self.graph then
        if self.graph.setDeparturePreview then
            self.graph:setDeparturePreview(self.departurePreview)
        end
        self.graph:setEvaluation(
            self:evaluateCurrent(self.relationship, self.requirement or "inspect", self.requirementContext)
        )
    end
end

function Panel:setDeparturePreview(preview)
    self.departurePreview = type(preview) == "table" and preview or nil
    if self.graph and self.graph.setDeparturePreview then
        self.graph:setDeparturePreview(self.departurePreview)
    end
end

function Panel:syncResizeGrip()
    if not self.resizeGrip then return end
    self.resizeGrip:setX(math.max(0, self.width - 14))
    self.resizeGrip:setY(math.max(0, self.height - 14))
end

function Panel:setEditMode(enabled)
    if not enabled and self.layoutPointerPanel and self.layoutPointerPanel.setCapture then
        self.layoutPointerPanel:setCapture(false)
        self.layoutPointerPanel = nil
    end
    PsychopatzConversationPart.setEditMode(self, enabled)
    if self.resizeGrip then
        self.resizeGrip:setVisible(enabled == true)
    end
end

function Panel:setRequirement(requirement, context)
    self.requirement = requirement or "inspect"
    self.requirementContext = type(context) == "table" and context or {}
    if not self.graph or not self.graph.setEvaluation then
        return false, "relationship_graph_unavailable"
    end
    self.graph:setEvaluation(
        self:evaluateCurrent(self.relationship, self.requirement, self.requirementContext)
    )
    return true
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
    if self.graph then
        self.graph:setX(5)
        self.graph:setY(headerH + 4)
        self.graph:setWidth(math.max(120, self.width - 10))
        self.graph:setHeight(math.max(150, self.height - headerH - 9))
    end
    self:syncResizeGrip()
    PsychopatzConversationPart.onPartResize(self)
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
    local o = PsychopatzConversationPart.new(self, x, y, width, width + 23, options)
    o.relationship = options.relationship
    o.departurePreview = options.departurePreview
    o.requirement = options.requirement or "inspect"
    o.requirementContext = options.requirementContext or {}
    o.summaryNormalizer = options.summaryNormalizer
    o.evaluationBuilder = options.evaluationBuilder
    o.graphClass = options.graphClass
    return o
end

function PsychopatzCore.Conversation.CreateRelationshipPanel(bounds, options)
    options = options or {}
    local definition = options.definition or {}
    return Panel:new(bounds.x, bounds.y, bounds.width, bounds.height, {
        owner = options.owner,
        relationship = definition.relationship,
        title = definition.title,
        editLabel = definition.editLabel,
        summaryNormalizer = definition.summaryNormalizer or options.summaryNormalizer,
        evaluationBuilder = definition.evaluationBuilder or options.evaluationBuilder,
        graphClass = definition.graphClass or options.graphClass,
    })
end

return Panel
