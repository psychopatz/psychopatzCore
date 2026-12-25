-- Self-registering Core NLU patterns: greetings and "what's up" social openers.
local Registry = require "PsychopatzCore/ConvoEngine/FoundationRegistry"

local WHATS_UP_META = {
    reviewed = true,
    sourceRefs = { "DailyDialog", "EmpatheticDialogues" },
    mapping = {
        canonicalConcept = "WHATS_UP",
        dialogueState = "WHATS_UP_HUB",
        sourceRefs = { "DailyDialog", "EmpatheticDialogues" },
    },
}

local out = {}
local function addAll(list)
    for i = 1, #list do out[#out + 1] = list[i] end
end

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "greeting",
    idPrefix = "pnc.dataset.greeting.",
    priority = 120,
    confidence = 0.98,
    emit = { intent = "GREET", speechAct = "GREET" },
    phrases = {
        { "glad_to_meet_you", "glad to meet you", confidence = 0.97 },
        { "glad_to_see_you", "glad to see you", confidence = 0.97 },
        { "glad_to_see_you_again", "glad to see you again", confidence = 0.97 },
        { "glad_to_see_you_too", "glad to see you too", confidence = 0.97 },
        { "good_to_meet_you", "good to meet you" },
        { "good_to_meet_you_too", "good to meet you too" },
        { "good_to_see_you", "good to see you" },
        { "good_to_see_you_again", "good to see you again" },
        { "good_to_see_you_too", "good to see you too" },
        { "great_to_meet_you", "great to meet you", confidence = 0.97 },
        { "great_to_see_you", "great to see you", confidence = 0.97 },
        { "happy_to_see_you", "happy to see you", confidence = 0.97 },
        { "long_time_no_see", "long time no see" },
        { "nice_meeting_you", "nice meeting you", confidence = 0.97 },
        { "nice_to_meet_you", "nice to meet you" },
        { "nice_to_meet_you_too", "nice to meet you too" },
        { "nice_to_see_you", "nice to see you" },
        { "nice_to_see_you_again", "nice to see you again" },
        { "nice_to_see_you_too", "nice to see you too" },
        { "pleased_to_meet_you", "pleased to meet you" },
        { "pleased_to_meet_you_too", "pleased to meet you too" },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "question",
    idPrefix = "pnc.dataset.question.whats_up.",
    priority = 155,
    confidence = 0.99,
    emit = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "CONVERSATION_TOPIC",
        extensions = { hubID = "whats_up", route = "semantic_hub", topic = "whats_up" },
    },
    metadata = WHATS_UP_META,
    phrases = {
        { "anything_going_on", "anything going on" },
        { "anything_new", "anything new" },
        { "what_is_up", "what is up" },
        { "what_up", "what up", confidence = 0.97 },
        { "whats_happening", "what's happening" },
        { "whats_happening_ascii", "whats happening" },
        { "whats_new", "what's new" },
        { "whats_new_ascii", "whats new" },
        { "whats_up", "what's up" },
        { "whats_up_ascii", "whats up" },
        { "whatsup_compact", "whatsup", confidence = 0.98 },
    },
}))

return out
