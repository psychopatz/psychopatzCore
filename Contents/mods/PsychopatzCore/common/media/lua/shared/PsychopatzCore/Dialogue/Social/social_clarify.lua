-- Pure-data Dialogue pools for slot-aware disambiguation and in-character OOD deflection.
-- 1993 Knox Country voice, pure ASCII.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({ "clarifyStreak" })
end

Dialogue.RegisterPool("social.clarify.disambiguate", {
    {
        id = "clarify_disambig_entity_normal",
        tier = "normal",
        when = { feelingFamily = "baseline" },
        lines = {
            "You asking where {slot.entity_name} is, or how {target.he_she}'s holding up?",
            "About {slot.entity_name} - looking for {target.him_her}, or checking in?",
        },
    },
    {
        id = "clarify_disambig_fallback",
        tier = "fallback",
        lines = {
            "Run that by me one more time - what do you need?",
            "Not quite following. Say that another way?",
            "Slow down a second - what are you asking?",
        },
    },
})

Dialogue.RegisterPool("social.clarify.ood", {
    {
        id = "clarify_ood_streak_3",
        tier = "override",
        when = { clarifyStreak = 3 },
        lines = {
            "Look, we're talking past each other. Let's keep moving and sort it out later.",
            "Still not catching you. Tell me plain when you're ready.",
            "We're going in circles - give me a clear order or let's roll.",
        },
    },
    {
        id = "clarify_ood_streak_2",
        tier = "override",
        when = { clarifyStreak = 2 },
        lines = {
            "Still lost me. Try asking for orders, checking supplies, or talking about what's ahead.",
            "Say it simple - need me to follow, check gear, or watch the road?",
            "Not clicking yet. Ask me about supplies, threats nearby, or where we're headed.",
        },
    },
    {
        id = "clarify_ood_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "Speak plain or save my breath.",
            "Don't have time for riddles.",
            "What are you even on about?",
        },
    },
    {
        id = "clarify_ood_vulnerable",
        tier = "normal",
        when = { feelingFamily = "vulnerable" },
        lines = {
            "Sorry... my head's fried. Say that again?",
            "Long day. Mind saying that plain?",
        },
    },
    {
        id = "clarify_ood_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "Haha, lost me there. What'd you mean?",
            "You're speaking another language today - try again?",
        },
    },
    {
        id = "clarify_ood_fallback",
        tier = "fallback",
        lines = {
            "{lex.clarify.prompt} - {lex.clarify.tail}",
            "Not sure what to make of that.",
            "Say that plain - noise is messing with my ears.",
        },
    },
})

return true
