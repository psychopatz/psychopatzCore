-- ConvoEngine: hand-written
-- Validated, data-only dialogue-flow registry owned by PsychopatzCore.
-- Shared across ProjectHoomans, DynamicTrading, and any ConvoEngine adopter.
-- Kahlua2 / Lua 5.1 safe.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Registry = PsychopatzCore.ConvoEngine.FlowRegistry or {}
PsychopatzCore.ConvoEngine.FlowRegistry = Registry
local Offers = PsychopatzCore.ConvoEngine.Offer
    or require "PsychopatzCore/ConvoEngine/Offer"

Registry.VERSION = 1
Registry.DEFAULT_MAX_FLOWS = 64
Registry.MAX_NODES = 32
Registry.MAX_TRIGGERS = 8
Registry.MAX_ACCEPTS = 16
Registry.MAX_OFFERS = Offers.MAX_OFFERS
Registry.MAX_TRANSITIONS = 64
Registry.Flows = Registry.Flows or {}
Registry.FlowOrder = Registry.FlowOrder or {}
Registry.Revision = tonumber(Registry.Revision) or 0

require "PsychopatzCore/ConvoEngine/FlowRegistry_Validation"
require "PsychopatzCore/ConvoEngine/FlowRegistry_Runtime"

return Registry
