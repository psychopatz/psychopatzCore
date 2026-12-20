-- Reusable headless/compact conversation input widget. The owner supplies
-- submission, state, transcript, and quick-reply callbacks so the component
-- works in both a full conversation view and any compact/radio inline host.
require "ISUI/ISButton"
require "PsychopatzCore/UI/Core/PsychopatzUITheme"
require "PsychopatzCore/UI/Components/PsychopatzImageResolver"
require "PsychopatzCore/UI/Components/PsychopatzUIControls"
require "PsychopatzCore/UI/Components/PsychopatzTextEntry"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationHeadlessInput = PsychopatzConversationPart:derive(
    "PsychopatzConversationHeadlessInput"
)

local Internal = require
    "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput_Foundation"
PsychopatzConversationHeadlessInput.Internal = Internal

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput_Setup"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput_Controls"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput_Layout"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput_Interaction"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationHeadlessInput_Visuals"

return PsychopatzConversationHeadlessInput
