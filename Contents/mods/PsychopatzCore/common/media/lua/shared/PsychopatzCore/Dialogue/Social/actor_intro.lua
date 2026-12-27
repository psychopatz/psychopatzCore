-- Unified emergent actor self-introduction dialogue pack for PsychopatzCore.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    poolMeta = {
        ["actor.intro.volunteer.nickname"] = { feelingPolicy = "composed" },
        ["actor.intro.volunteer.role"] = { feelingPolicy = "composed" },
    },
    pools = {
        ["actor.intro.lead"] = {
            {
                id = "core_intro_verify_error",
                tier = "override",
                when = { kind = "verify_error" },
                lines = {
                    "I couldn't catch your name just now. Could you say it again?",
                    "Static or nerves - missed that name. Run it by me once more?",
                },
            },
            {
                id = "core_intro_evasion",
                tier = "override",
                when = { kind = "identity_evasion" },
                lines = {
                    "Fair enough. Then I'll keep mine to myself too.",
                    "Suit yourself. No name from you, none from me.",
                    "Play it close to the chest if you want. Same here.",
                },
            },
            {
                id = "core_intro_lie",
                tier = "override",
                when = { truthful = false },
                lines = {
                    "That isn't your name. Don't lie to me.",
                    "Cute story, stranger. Try again with something real.",
                },
            },
            {
                id = "core_intro_repeat_1",
                tier = "override",
                when = { alreadyDisclosed = true, askCount = { min = 1, max = 1 }, requiresTokens = { "npc" } },
                lines = {
                    "I already told you - it's {npc}. Everything alright?",
                    "Still {npc}, just like a minute ago.",
                },
            },
            {
                id = "core_intro_repeat_2",
                tier = "override",
                when = { alreadyDisclosed = true, askCount = { min = 2, max = 2 }, requiresTokens = { "npc" } },
                lines = {
                    "Seriously? It's {npc}. You already asked me that.",
                    "Twice now - {npc}. Are you even listening?",
                },
            },
            {
                id = "core_intro_repeat_3",
                tier = "override",
                when = { alreadyDisclosed = true, askCount = { min = 3 }, requiresTokens = { "npc" } },
                lines = {
                    "You don't even remember my name, do you? It's {npc}. Stop asking.",
                    "How many times? {npc}. Drop it already.",
                },
            },
            {
                id = "core_intro_forthcoming_named",
                when = { traits = { "Forthcoming" }, hasPlayerName = true, stance = { "neutral", "positive" }, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Good to meet you properly, {player}. I'm {npc} - nice dealing with someone who gives a straight name.",
                    "Hey {player}, I'm {npc}. Always easier when we know who we're talking to.",
                    "Appreciated, {player}. Name's {npc}.",
                },
            },
            {
                id = "core_intro_radio_warm",
                when = { channel = "radio", hasPlayerName = true, stance = "positive", requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Copy, {player}. {npc} here - glad to put a name to the voice.",
                    "Good to hear you clear, {player}. This is {npc}.",
                },
            },
            {
                id = "core_intro_radio_default",
                when = { channel = "radio", hasPlayerName = true, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Copy, {player}. This is {npc}.",
                    "Read you, {player}. Name's {npc}.",
                },
            },
            {
                id = "core_intro_grateful_named",
                when = { feeling = "grateful", hasPlayerName = true, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Glad to know who came through for me, {player}. I'm {npc}.",
                },
            },
            {
                id = "core_intro_suspicious_named",
                when = { feeling = "suspicious", hasPlayerName = true, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "{player}, huh? Call me {npc} - we'll see if we can trust each other.",
                },
            },
            {
                id = "core_intro_warm_named",
                when = { hasPlayerName = true, feelingFamily = "positive", requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Good to meet you, {player}. I'm {npc}.",
                    "Pleasure, {player}. Folks call me {npc}.",
                    "Nice putting a name to a face, {player}. I'm {npc}.",
                },
            },
            {
                id = "core_intro_hostile_named",
                when = { hasPlayerName = true, feelingFamily = "aversive", requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Alright, {player}. {npc}. Keep it short.",
                    "Noted, {player}. Name's {npc}.",
                    "{npc}. Stay out of my way and we're fine, {player}.",
                },
            },
            {
                id = "core_intro_hostile_anon",
                when = { hasPlayerName = false, stance = "negative", requiresTokens = { "npc" } },
                facts = { "identity.name" },
                lines = {
                    "{npc}. That's all you get.",
                    "Name's {npc}. Keep it moving.",
                },
            },
            {
                id = "core_intro_default_named",
                tier = "fallback",
                when = { hasPlayerName = true, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Okay {player}, nice to meet you. I'm {npc}.",
                    "Fair enough, {player}. Name's {npc}.",
                    "Alright {player}. You can call me {npc}.",
                },
            },
            {
                id = "core_intro_default_anon",
                tier = "fallback",
                when = { hasPlayerName = false, requiresTokens = { "npc" } },
                facts = { "identity.name" },
                lines = {
                    "I'm {npc}.",
                    "Name's {npc}.",
                },
            },
        },

        ["actor.intro.volunteer.nickname"] = {
            {
                id = "core_vol_nick",
                when = { requiresTokens = { "nickname" } },
                facts = { "identity.nickname" },
                lines = {
                    "Most folks just call me {nickname}.",
                    "Around here it's usually just {nickname}.",
                    "Easier to remember {nickname}, honestly.",
                },
            },
        },

        ["actor.intro.volunteer.role"] = {
            {
                id = "core_vol_role",
                when = { requiresTokens = { "role" } },
                facts = { "role.identity" },
                lines = {
                    "I mostly handle {role} work.",
                    "Been running {role} duty lately.",
                    "If you need a {role}, that's usually me.",
                },
            },
        },
    },

    chains = {
        ["actor.intro"] = {
            maxClauses = 3,
            steps = {
                { id = "lead", pool = "actor.intro.lead" },
                {
                    id = "env",
                    pool = "actor.context.hook",
                    after = "lead",
                    when = { hasEnvHook = true, stance = { "neutral", "positive" }, allowRepeat = false, kind = "identity_claim" },
                    chance = 28,
                    marksEnvHook = true,
                },
                {
                    id = "volunteer",
                    after = "lead",
                    when = { canVolunteer = true, kind = "identity_claim", allowRepeat = false },
                    chance = function(ctx)
                        if ctx.stance == "negative" then return 0 end
                        local base = (ctx.stance == "positive") and 40 or 26
                        if ctx.isForthcoming then base = base + 22 end
                        if ctx.isGuarded then base = base - 15 end
                        if ctx.personalitySociability == "high" then base = base + 10 end
                        return math.max(0, math.min(85, base))
                    end,
                    oneOf = {
                        { pool = "actor.intro.volunteer.nickname", requires = "hasNickname", missing = { "identity.nickname" } },
                        { pool = "actor.intro.volunteer.role",     requires = "hasRole",     missing = { "role.identity" } },
                        { ref  = "faction.intro.brief",            requires = "hasFaction",  missing = { "faction.identity" } },
                        { ref  = "faction.companion",              requires = "hasTeammate" },
                    },
                },
            },
        },
    },
})
