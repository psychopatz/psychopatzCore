-- Self-registering Core NLU patterns: wellbeing, activity, weather, and needs follow-ups.
local Registry = require "PsychopatzCore/ConvoEngine/FoundationRegistry"

local function meta(concept, state, refs)
    return {
        reviewed = true,
        sourceRefs = refs,
        mapping = { canonicalConcept = concept, dialogueState = state, sourceRefs = refs },
    }
end

local out = {}
local function addAll(list)
    for i = 1, #list do out[#out + 1] = list[i] end
end

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "question",
    idPrefix = "pnc.dataset.question.activity.",
    priority = 120,
    confidence = 0.98,
    emit = { intent = "QUESTION", speechAct = "QUESTION", subject = "ACTIVITY" },
    phrases = {
        { "what_are_you_focused_on", "what are you focused on", confidence = 0.97 },
        { "what_are_you_working_on", "what are you working on" },
        { "what_have_you_been_doing_today", "what have you been doing today" },
        { "what_have_you_been_up_to_lately", "what have you been up to lately" },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "question",
    idPrefix = "pnc.dataset.question.wellbeing.",
    priority = 120,
    confidence = 0.98,
    emit = { intent = "QUESTION", speechAct = "QUESTION", subject = "WELLBEING" },
    phrases = {
        { "are_you_holding_up_okay", "are you holding up okay", confidence = 0.99 },
        { "how_are_things_going", "how are things going" },
        { "how_are_you_doing", "how are you doing", confidence = 0.99 },
        { "how_are_you_holding_up", "how are you holding up", confidence = 0.99 },
        { "how_are_you_managing", "how are you managing", confidence = 0.97 },
        { "how_has_your_day_been", "how has your day been", confidence = 0.97 },
        { "how_is_everything_going", "how is everything going" },
        { "hows_everything_going", "how's everything going" },
        {
            "what_is_going_on_with_you", "what is going on with you",
            priority = 164, confidence = 0.99,
            metadata = meta("WELLBEING", "WELLBEING_FOLLOW_UP", { "MASSIVE", "SGD" }),
        },
        { "you_doing_all_right", "you doing all right", confidence = 0.97 },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "clarify",
    idPrefix = "pnc.dataset.clarify.needs.",
    priority = 167,
    confidence = 0.99,
    emit = {
        intent = "CLARIFY", speechAct = "CLARIFY", subject = "NEEDS",
        extensions = { dialogueFollowUp = "NEEDS_QUANTITY", topic = "NEEDS" },
    },
    metadata = meta("ANY_ITEM", "NEEDS_QUANTITY", { "MASSIVE", "SGD" }),
    phrases = {
        { "what_item_do_you_mean", "what item do you mean" },
        { "which_item_do_you_mean", "which item do you mean" },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "promise",
    priority = 166,
    confidence = 0.99,
    emit = {
        intent = "PROMISE", speechAct = "PROMISE", subject = "NEEDS",
        extensions = { dialogueFollowUp = "NEEDS_PROPOSAL", topic = "NEEDS" },
    },
    metadata = meta("FETCH", "NEEDS_PROPOSAL", { "WordNet 3.0", "MASSIVE", "SGD" }),
    phrases = {
        { id = "pnc.dataset.promise.needs.i_ll_pick_some_up", "i'll pick some up" },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "massive",
    priority = 166,
    confidence = 0.99,
    emit = { intent = "QUESTION", speechAct = "QUESTION", subject = "WEATHER" },
    metadata = meta("WEATHER", "WEATHER_TOPIC", { "MASSIVE" }),
    phrases = {
        { id = "pnc.dataset.massive.weather.is_it_currently_snowing", "is it currently snowing" },
        { id = "pnc.dataset.massive.weather.is_it_still_snowing", "is it still snowing" },
        {
            id = "pnc.dataset.massive.weather.what_is_the_weather_like",
            match = { { kind = "concept", id = "WEATHER" }, { kind = "literal", value = "like" } },
        },
        {
            id = "pnc.dataset.question.weather.can_we_talk_about_the_weather",
            "can we talk about the weather",
            domain = "question", priority = 165,
            metadata = meta("WEATHER", "WEATHER_TOPIC", { "MASSIVE", "SGD" }),
        },
        {
            id = "pnc.dataset.sgd.weather.how_is_the_weather_on_9th_of_march",
            "how is the weather on 9th of march",
            domain = "sgd",
            metadata = meta("WEATHER", "WEATHER_TOPIC", { "SGD" }),
        },
    },
}))

return out
