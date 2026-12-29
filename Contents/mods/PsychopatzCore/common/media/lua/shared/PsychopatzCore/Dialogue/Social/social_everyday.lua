-- Pure-data Dialogue pools for everyday human social intents (empathy, humor,
-- planning, Knox world events, backstory, discourse repair).
-- 1993 Knox Country voice, pure ASCII.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterPool("core.social.empathy", {
    {
        id = "empathy_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "Means a lot hearing that. Glad we're still standing.",
            "Appreciate you saying so. One day at a time.",
        },
    },
    {
        id = "empathy_vulnerable",
        tier = "normal",
        when = { feelingFamily = "vulnerable" },
        lines = {
            "Thanks... needed to hear a steady voice today.",
            "Doing my best to keep my head above water.",
        },
    },
    {
        id = "empathy_fallback",
        tier = "fallback",
        lines = {
            "We'll get through it. Just keep watching your corners.",
            "Yeah. Hanging in there same as everyone else.",
        },
    },
})

Dialogue.RegisterPool("core.social.humor", {
    {
        id = "humor_fallback",
        tier = "fallback",
        lines = {
            "Look on the bright side - nobody's collecting taxes anymore.",
            "At least the DMV line cleared out overnight.",
            "Always wanted to live off-grid. Just didn't picture the neighbors biting.",
        },
    },
})

Dialogue.RegisterPool("core.social.planning", {
    {
        id = "planning_fallback",
        tier = "fallback",
        lines = {
            "Keep quiet, travel light, and don't get boxed in after dark.",
            "First priority is clean water and a door that actually locks.",
            "Play it smart - loot before noon, stay off the main highways.",
        },
    },
})

Dialogue.RegisterPool("core.social.world_event", {
    {
        id = "world_event_fallback",
        tier = "fallback",
        lines = {
            "Whole county's been sideways since the phones went dead.",
            "Heard rumors from Muldraugh to Riverside, none of it reassuring.",
            "Keep your ears open - that chopper never brings good news.",
        },
    },
})

Dialogue.RegisterPool("core.social.backstory", {
    {
        id = "backstory_fallback",
        tier = "fallback",
        lines = {
            "Feels like another lifetime. Just miss cold milk and a quiet porch.",
            "Before all this? Ordinary work, ordinary bills. Funny what you end up missing.",
        },
    },
})

Dialogue.RegisterPool("core.social.repair", {
    {
        id = "repair_fallback",
        tier = "fallback",
        lines = {
            "Fair enough. Moving on.",
            "Alright, we'll leave it there.",
            "No worries - what else is on your mind?",
        },
    },
})

Dialogue.RegisterPool("core.social.role_inquiry", {
    {
        id = "role_inquiry_fallback",
        tier = "fallback",
        lines = {
            "Folks pull their weight where they can around here - ask around the camp.",
            "Depends who's still standing and on shift. Check near the main gate or shelter.",
            "Everyone wears two hats since July. Keep your eyes open and you'll spot who runs what.",
        },
    },
})

Dialogue.RegisterPool("core.social.emotion_state", {
    {
        id = "emotion_state_vulnerable",
        tier = "normal",
        when = { feelingFamily = "vulnerable" },
        lines = {
            "I hear you. Takes a lot just keeping your head straight out here.",
            "You're not the only one carrying that weight. Breathe a second.",
        },
    },
    {
        id = "emotion_state_fallback",
        tier = "fallback",
        lines = {
            "Yeah, I feel that. Days like this grind everybody down.",
            "Stay steady and take it an hour at a time.",
            "Fair enough - we're all trying to hold it together out here.",
        },
    },
})

Dialogue.RegisterPool("core.social.wellbeing", {
    {
        id = "wellbeing_fallback",
        tier = "fallback",
        lines = {
            "Still breathing, still kicking. That counts for a win nowadays.",
            "Could use real coffee and a full night's sleep, otherwise hanging in.",
        },
    },
})

return true
