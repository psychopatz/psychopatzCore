-- Ambient NPC-to-NPC banter Dialogue pools (E7A): world-knowledge provenance
-- (witnessed / radio / rumor) + belief/skepticism appraisal replies.
-- Self-registering pure-data Lua Dialogue pack (EN-only, pure ASCII '-', 1993 Knox Country voice).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "provenance",
        "appraisal",
        "worldEra",
        "banterQuirk",
    })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["core.banter.world_lead"] = {
            {
                id = "banter_world_witnessed",
                when = { provenance = "witnessed", requiresTokens = { "slot.subject", "slot.location" } },
                lines = {
                    "Saw {slot.subject} with my own eyes over near {slot.location} {slot.time}.",
                    "No rumor - I watched {slot.subject} moving by {slot.location} {slot.time}.",
                },
            },
            {
                id = "banter_world_radio",
                when = { provenance = "radio", requiresTokens = { "slot.channel", "slot.claim" } },
                lines = {
                    "Caught {slot.channel} on the air - they were talking about {slot.claim}.",
                    "Just heard {slot.channel} say something about {slot.claim}.",
                },
            },
            {
                id = "banter_world_radio_short",
                when = { provenance = "radio", requiresTokens = { "slot.subject" } },
                lines = {
                    "Heard on the air about {slot.subject} near {slot.location} {slot.time}.",
                    "Radio chatter mentioned {slot.subject} over by {slot.location}.",
                },
            },
            {
                id = "banter_world_rumor",
                when = { provenance = "rumor", requiresTokens = { "slot.subject", "slot.location" } },
                lines = {
                    "Word going around is {slot.subject} turned up near {slot.location} {slot.time}.",
                    "Heard from folks on the road about {slot.subject} by {slot.location}.",
                },
            },
            {
                id = "banter_world_fallback",
                tier = "fallback",
                lines = {
                    "Heard word of trouble down the road earlier.",
                    "Folks are saying things are getting rougher out past the main strip.",
                },
            },
        },

        ["core.banter.world_reply"] = {
            {
                id = "banter_reply_believe_mercantile",
                when = { appraisal = "BELIEVE", voiceRegister = "mercantile" },
                lines = {
                    "Means ammo and med prices are going up before Friday.",
                    "If that's true, folks will be hoarding canned food by sundown.",
                },
            },
            {
                id = "banter_reply_believe_rough",
                when = { appraisal = "BELIEVE", voiceRegister = "rough" },
                lines = {
                    "Let 'em come. Keeps my trigger finger warm.",
                    "Then we load up heavy and shoot first.",
                },
            },
            {
                id = "banter_reply_believe_warm",
                when = { appraisal = "BELIEVE", voiceRegister = "warm" },
                lines = {
                    "Hope whoever was over there made it out alright.",
                    "God, I hope folks had time to get clear.",
                },
            },
            {
                id = "banter_reply_believe_default",
                when = { appraisal = "BELIEVE", requiresTokens = { "slot.location" } },
                lines = {
                    "Good to know. We'll stay clear of {slot.location} for now.",
                    "Appreciate the heads-up - keeping my distance from {slot.location}.",
                },
            },
            {
                id = "banter_reply_skeptical",
                when = { appraisal = "SKEPTICAL" },
                lines = {
                    "Half the stuff on the airwaves is panic and guesswork. I'll wait and see.",
                    "Could be true, could be somebody jumping at shadows. Stay sharp either way.",
                },
            },
            {
                id = "banter_reply_dismiss",
                when = { appraisal = "DISMISS" },
                lines = {
                    "Sounds like road gossip to me. Don't buy half of what folks claim anymore.",
                    "Yeah, I'll believe that when I see it with my own eyes.",
                },
            },
            {
                id = "banter_reply_fallback",
                tier = "fallback",
                lines = {
                    "Good to know. Keep your eyes open out there.",
                    "Copy that - let's not take chances.",
                },
            },
        },
    },
})

return true
