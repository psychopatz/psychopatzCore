-- Reusable headless/compact conversation input widget. The owner supplies
-- submission, state, transcript, and quick-reply callbacks so the component
-- works in both a full conversation view and any compact/radio inline host.
require "ISUI/ISButton"
require "PsychopatzCore/UI/Core/PsychopatzUITheme"
require "PsychopatzCore/UI/Components/PsychopatzImageResolver"
require "PsychopatzCore/UI/Components/PsychopatzUIControls"
require "PsychopatzCore/UI/Components/PsychopatzTextEntry"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationMsgInput = PsychopatzConversationPart:derive(
    "PsychopatzConversationMsgInput"
)

local Internal = require
    "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Foundation"
PsychopatzConversationMsgInput.Internal = Internal

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Setup"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Controls"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Layout"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Interaction"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Visuals"

return PsychopatzConversationMsgInput
