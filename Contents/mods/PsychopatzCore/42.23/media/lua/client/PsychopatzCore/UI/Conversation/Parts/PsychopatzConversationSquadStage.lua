-- Reusable Diablo 2 campfire-style panoramic squad stage.

require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationAtmosphere"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Overlay"

PsychopatzConversationSquadStage = PsychopatzConversationPart:derive(
    "PsychopatzConversationSquadStage"
)

local Stage = PsychopatzConversationSquadStage
local Conversation = PsychopatzCore.Conversation
local Atmosphere = Conversation.Atmosphere
local Backdrop = Conversation.Backdrop

Stage.MAX_AVATARS = 6
Stage.THREAT_REFRESH_MS = 1500
Stage.THREAT_RADIUS = 14
Stage.MAX_ZOMBIE_SCAN = 32
Stage.GLIDE_MS = 480
Stage.ENTRANCE_MS = 520
Stage.PLATE_RESERVE = 0

local function nowMillis()
    return (getTimeInMillis and tonumber(getTimeInMillis())) or 0
end

local function cloneSpecAsFullBody(spec)
    local out = {}
    for k, v in pairs(type(spec) == "table" and spec or {}) do
        out[k] = v
    end
    out.faceOnly = false
    return out
end

local function easeOutCubic(t)
    t = math.max(0, math.min(1, t))
    local inv = 1 - t
    return 1 - inv * inv * inv
end

Stage.Internal = {
    nowMillis = nowMillis,
    cloneSpecAsFullBody = cloneSpecAsFullBody,
    easeOutCubic = easeOutCubic,
}

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Environment"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Lifecycle"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Banter"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Layout"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Interaction"

function Stage:createChildren()
    PsychopatzConversationPart.createChildren(self)
    self:resolveBackdrop()
    self:buildSlots()
end

function Stage:setTitle(title)
    if type(title) == "table" then
        self.title = title
    elseif title ~= nil then
        self.title = { fallback = tostring(title) }
    end
end

function Stage:getScreenVariant()
    if self.temporaryScreenVariant then return self.temporaryScreenVariant end
    if self.screenVariant then return self.screenVariant end
    local settings = PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Settings or nil
    if settings and type(settings.IsCRTEnabled) == "function" then
        return settings.IsCRTEnabled(true) and "crt" or "subtle"
    end
    return "crt"
end

function Stage:setScreenVariant(variant)
    self.screenVariant = variant
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot and slot.panel and slot.panel.setScreenVariant then
            slot.panel:setScreenVariant("none")
        end
    end
end

function Stage:setTemporaryScreenVariant(variant)
    self.temporaryScreenVariant = variant
    self:setScreenVariant(self.screenVariant)
end

function Stage:updateMemberDisplayName(actorID, displayName)
    local key = tostring(actorID or "")
    if key == "" or not displayName or tostring(displayName) == "" then return false end
    local text = tostring(displayName)
    local baseName, roleLabel = string.match(text, "^(.-)%s*|%s*(.+)$")
    if not baseName or baseName == "" then
        baseName, roleLabel = string.match(text, "^(.-)%s*·%s*(.+)$")
    end
    if not baseName or baseName == "" then
        baseName = text
        roleLabel = nil
    end
    local updated = false
    for i = 1, #(self.members or {}) do
        if tostring(self.members[i].actorID or "") == key then
            self.members[i].displayName = baseName
            if roleLabel ~= nil then self.members[i].role = roleLabel end
            updated = true
        end
    end
    for i = 1, #(self.slots or {}) do
        if self.slots[i].actorID == key then
            self.slots[i].displayName = baseName
            if roleLabel ~= nil then self.slots[i].role = roleLabel end
            updated = true
        end
    end
    return updated
end

function Stage:setAnimationsPaused(paused)
    paused = paused == true
    if self._animationsPaused == paused then return end
    self._animationsPaused = paused
    for i = 1, #(self.slots or {}) do
        local p = self.slots[i] and self.slots[i].panel or nil
        if p and p.modelView and p.modelView.javaObject
            and type(p.modelView.javaObject.setAnimate) == "function"
        then
            pcall(p.modelView.javaObject.setAnimate, p.modelView.javaObject, not paused)
        end
    end
end

function Stage:onPartResize()
    PsychopatzConversationPart.onPartResize(self)
    self:ensureCRTOverlayLayer()
    self:layoutSlots(false)
end

function Stage:setTarget(character, spec)
    local slot = self:getActiveSlot()
    if slot and slot.panel then
        slot.panel:setTarget(character, cloneSpecAsFullBody(spec), false)
        slot.panel:setViewRegion("torso", false, false)
    end
end

function Stage:onMouseDown(x, y)
    if self.editMode == true then
        return PsychopatzConversationPart.onMouseDown(self, x, y)
    end
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local b = slot and slot.bounds
        if b and x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then
            return self:onAvatarClicked(i)
        end
    end
    if self.actionMenuOpen == true then
        self:closeActionMenu()
        return true
    end
    return PsychopatzConversationPart.onMouseDown(self, x, y)
end

function Stage:new(x, y, width, height, options)
    options = options or {}
    options.partID = "portrait"
    options.minimumWidth = options.minimumWidth or 320
    options.minimumHeight = options.minimumHeight or 200
    options.title = options.title or { fallback = "ENCOUNTER" }
    local o = PsychopatzConversationPart.new(self, x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    o.members = type(options.members) == "table" and options.members or {}
    o.activeActorID = tostring(options.activeActorID
        or (o.members[1] and o.members[1].actorID) or "")
    o.pageIndex = 1
    o.backgroundID = options.backgroundID or "auto"
    o.factionKnown = options.factionKnown == true
    o.factionName = options.factionName
    o.factionPresentation = options.factionPresentation
    o.factionBanner = options.factionBanner
    o.factionColor = options.factionColor
    o.onSelectMember = options.onSelectMember
    o.onTalkMember = options.onTalkMember
    o.onViewCharacter = options.onViewCharacter
    o.travelState = options.travelState or "parked"
    o.departureStage = options.departureStage or "settled"
    o.returningFromMember = options.returningFromMember == true
    o.savedSlotPostures = type(options.savedSlotPostures) == "table" and options.savedSlotPostures or nil
    o.slots = {}
    o.actionMenuOpen = false
    o._menuOpenAt = 0
    o._menuCloseAt = nil
    o._closingSlot = nil
    o._hoveredSlot = nil
    o._hoveredAction = nil
    o._hoveredActionAt = 0
    o._animLastAt = 0
    o._bgPanCurrent = 0
    o._bgPanTarget = 0
    o._backdropDrawOpts = {
        paused = false,
        entranceProgress = 1,
        overscan = 0,
        panX = 0,
        bottomOffset = Stage.PLATE_RESERVE,
        staticAlphaScale = 0.94,
        spotlight = nil,
    }
    local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
    if bd and type(bd.NewState) == "function" then
        o.backdropState = bd.NewState()
        o.atmosphereState = o.backdropState.atmosphereState
    else
        local atm = Atmosphere or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Atmosphere)
        if atm and type(atm.NewState) == "function" then
            o.atmosphereState = atm.NewState()
        end
    end
    o.portrait = {
        pulseSpeech = function(_, text, explicitGesture, opts)
            local active = o:getActiveSlot()
            if active and active.panel and active.panel.pulseSpeech then
                active.panel:pulseSpeech(text, explicitGesture, opts)
            end
        end,
        playAnimation = function(_, animID, durationMs)
            local active = o:getActiveSlot()
            if active and active.panel and active.panel.playAnimation then
                return active.panel:playAnimation(animID, durationMs)
            end
            return false
        end,
        setRestingMood = function(_, family, feeling, intensity)
            local active = o:getActiveSlot()
            if active and active.panel and active.panel.setRestingMood then
                return active.panel:setRestingMood(family, feeling, intensity)
            end
            return nil
        end,
    }
    return o
end

return Stage
