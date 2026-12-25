-- Self-registering Core NLU patterns: identity questions, facets, and grounded backstory.
local Registry = require "PsychopatzCore/ConvoEngine/FoundationRegistry"

local BACKSTORY_REF = { "Project Hoomans Authoring Review" }
local function reviewMeta(concept, state)
    return {
        reviewed = true,
        sourceRefs = BACKSTORY_REF,
        mapping = { canonicalConcept = concept, dialogueState = state, sourceRefs = BACKSTORY_REF },
    }
end

local out = {}
local function addAll(list)
    for i = 1, #list do out[#out + 1] = list[i] end
end

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "question",
    idPrefix = "pnc.dataset.question.identity.",
    priority = 120,
    confidence = 0.99,
    emit = { intent = "QUESTION", speechAct = "QUESTION", subject = "IDENTITY" },
    phrases = {
        { "can_i_ask_your_name", "can i ask your name" },
        { "can_you_tell_me_your_name", "can you tell me your name" },
        { "may_i_ask_your_name", "may i ask your name" },
        { "may_i_know_your_name", "may i know your name" },
        { "mind_telling_me_your_name", "mind telling me your name", confidence = 0.98 },
        { "what_do_you_go_by", "what do you go by", confidence = 0.98 },
        { "what_should_i_call_you", "what should i call you", confidence = 0.98 },
        { "who_am_i_speaking_with", "who am i speaking with" },
        { "who_am_i_talking_to", "who am i talking to" },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "identity",
    idPrefix = "pnc.question.identity.faction.",
    priority = 122,
    confidence = 0.98,
    emit = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "IDENTITY_FACTION",
        socialContext = { directed = true, identityFacet = "faction" },
    },
    phrases = {
        { id = "pnc.question.identity.faction", "who are you with" },
        { "what_faction_are_you_on", "what faction are you on" },
        { "what_faction_are_you_in", "what faction are you in" },
        { "what_faction_are_you_with", "what faction are you with" },
        { "which_faction_are_you_on", "which faction are you on" },
        { "which_faction_are_you_in", "which faction are you in" },
        { "which_faction_are_you_with", "which faction are you with" },
        { "what_is_your_faction", "what is your faction" },
        { "what_group_are_you_with", "what group are you with" },
        { "what_group_are_you_in", "what group are you in" },
        { "who_do_you_work_for", "who do you work for" },
        { "are_you_in_a_faction", "are you in a faction" },
        { "are_you_with_a_faction", "are you with a faction" },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "identity",
    priority = 122,
    confidence = 0.98,
    phrases = {
        {
            id = "pnc.question.identity.nickname",
            "what do people call you",
            emit = {
                intent = "QUESTION", speechAct = "QUESTION", subject = "IDENTITY_NICKNAME",
                socialContext = { directed = true, identityFacet = "nickname" },
            },
        },
        {
            id = "pnc.question.identity.surname",
            "what is your surname",
            emit = {
                intent = "QUESTION", speechAct = "QUESTION", subject = "IDENTITY_SURNAME",
                socialContext = { directed = true, identityFacet = "surname" },
            },
        },
    },
}))

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "follow_up",
    priority = 129,
    confidence = 0.99,
    metadata = reviewMeta("CONTEXT_REFERENCE", "BACKSTORY_FOLLOW_UP"),
    phrases = {
        {
            id = "pnc.backstory.follow_up.do_you_miss_it",
            match = {
                { kind = "literal", value = "do" },
                { kind = "literal", value = "you" },
                { kind = "literal", value = "miss" },
                { kind = "literal", value = "it", capture = "reference" },
            },
            emit = {
                intent = "QUESTION", speechAct = "QUESTION", subject = "CONTEXT_REFERENCE",
                target = "$capture.reference",
                extensions = { contextQuestion = "BACKSTORY_MISS", dialogueFollowUp = "CONTEXT_REFERENCE", topic = "conversation" },
            },
        },
        {
            id = "pnc.backstory.follow_up.where",
            match = { { kind = "literal", value = "where", capture = "reference" } },
            emit = {
                intent = "QUESTION", speechAct = "QUESTION", subject = "CONTEXT_REFERENCE",
                target = "$capture.reference",
                extensions = { contextQuestion = "BACKSTORY_LOCATION", dialogueFollowUp = "CONTEXT_REFERENCE", topic = "conversation" },
            },
        },
    },
}))

local function backstoryEmit(kind)
    return {
        intent = "QUESTION", speechAct = "QUESTION", subject = "NPC_BACKSTORY",
        slots = { backstoryKind = kind },
        extensions = { disclosure = "server_authorized", factProvider = "npc_backstory", topicID = "backstory." .. kind },
    }
end

addAll(Registry.DefinePatterns({
    owner = "PsychopatzCore",
    domain = "question",
    priority = 150,
    confidence = 0.99,
    metadata = reviewMeta("NPC_BACKSTORY", "BACKSTORY_QUESTION"),
    phrases = {
        { id = "pnc.backstory.question.fear.private", "what are you afraid of", emit = backstoryEmit("fear") },
        { id = "pnc.backstory.question.former_job.before_all_this", "what did you do before", emit = backstoryEmit("former_job") },
        { id = "pnc.backstory.question.former_job.old_job", "what was your old job", priority = 151, emit = backstoryEmit("former_job") },
        { id = "pnc.backstory.question.hobby.interest", "what is your hobby", emit = backstoryEmit("hobby") },
        { id = "pnc.backstory.question.hometown.grew_up", "where did you grow up", emit = backstoryEmit("hometown") },
    },
}))

return out
