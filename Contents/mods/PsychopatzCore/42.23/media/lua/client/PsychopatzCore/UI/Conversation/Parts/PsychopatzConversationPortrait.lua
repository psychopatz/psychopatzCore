require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"
require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop"

PsychopatzConversationPortrait = PsychopatzConversationPart:derive(
    "PsychopatzConversationPortrait"
)

local Conversation = PsychopatzCore.Conversation
PsychopatzConversationPortrait.Internal = {
    Conversation = Conversation,
}

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait_Input"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait_Setup"
-- Inlined from PsychopatzConversationPortrait_State.lua
do
local Portrait = PsychopatzConversationPortrait
local Conversation = PsychopatzCore.Conversation
local Input = require
    "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait_Input"

function Portrait:setScreenVariant(variant)
    self.screenVariant = Input.NormalizeScreenVariant(variant)
    if self.portrait and self.portrait.setScreenVariant then
        self.portrait:setScreenVariant(self:getScreenVariant())
    end
end

function Portrait:setTemporaryScreenVariant(variant)
    self.temporaryScreenVariant = Input.NormalizeScreenVariant(variant)
    self:syncScreenVariant()
end

function Portrait:getScreenVariant()
    local temporaryVariant = Input.NormalizeScreenVariant(
        self.temporaryScreenVariant
    )
    if temporaryVariant then return temporaryVariant end
    local variant = Input.NormalizeScreenVariant(self.screenVariant)
    if variant then return variant end
    return Input.IsCRTEnabled(self) and "crt" or "subtle"
end

function Portrait:syncScreenVariant()
    if self.portrait and self.portrait.setScreenVariant then
        self.portrait:setScreenVariant(self:getScreenVariant())
    end
end

function Portrait:setBackground(id)
    self.backgroundID = id or "auto"
    local resolvedID = self.backgroundID
    if resolvedID == "auto" and Conversation and Conversation.Backgrounds
        and type(Conversation.Backgrounds.ForWorldHour) == "function"
    then
        resolvedID = Conversation.Backgrounds.ForWorldHour()
    end
    if Conversation and Conversation.Backgrounds
        and type(Conversation.Backgrounds.Get) == "function"
    then
        self.backgroundDefinition = Conversation.Backgrounds.Get(resolvedID)
    else
        self.backgroundDefinition = nil
    end
    self.backgroundTexture = nil
    local bd = Conversation and Conversation.Backdrop or nil
    if bd and type(bd.Configure) == "function" then
        if not self.backdropState and type(bd.NewState) == "function" then
            self.backdropState = bd.NewState()
            self.atmosphereState = self.backdropState.atmosphereState
        end
        if self.backdropState then
            local spec = self.owner and self.owner.spec or nil
            local liveNpc = self.targetCharacter or (spec and spec.character) or nil
            local anchorObj = (spec and spec.sceneAnchor) or liveNpc or nil
            bd.Configure(self.backdropState, {
                backgroundID = self.backgroundID,
                anchor = anchorObj,
                lockAnchor = (liveNpc == nil) or (spec ~= nil and spec.sceneAnchor ~= nil),
                halfU = bd.PORTRAIT_HALF_U or 4,
                halfV = bd.PORTRAIT_HALF_V or 4,
                maxCommands = bd.PORTRAIT_MAX_COMMANDS or 180,
            })
            if type(bd.Refresh) == "function" then
                bd.Refresh(self.backdropState, spec, true)
                self.backgroundTexture = self.backdropState.staticTexture
            end
        end
    elseif getTexture and self.backgroundDefinition and self.backgroundDefinition.texture then
        self.backgroundTexture = getTexture(self.backgroundDefinition.texture)
    end
end

end
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait_View"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait_Renderer"

return PsychopatzConversationPortrait
