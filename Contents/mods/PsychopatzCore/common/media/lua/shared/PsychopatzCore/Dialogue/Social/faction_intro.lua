-- Unified Knox Country faction introduction, role, and companion dialogue pack.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    poolMeta = {
        ["faction.intro.role_clause"] = { feelingPolicy = "composed" },
        ["faction.intro.role_lead_solo"] = { feelingPolicy = "composed" },
    },
    pools = {
        ["faction.intro.settler"] = {
            {
                id = "fset_lead_pos",
                when = { feelingFamily = "positive", requiresTokens = { "spoken" } },
                lines = {
                    "We're {spoken} - trying to keep a roof standing together.",
                    "I run with {spoken}. Good folks, mostly.",
                    "Call ourselves {spoken}. We look out for our own.",
                },
            },
            {
                id = "fset_lead_neg",
                when = { feelingFamily = "aversive", requiresTokens = { "spoken" } },
                lines = {
                    "{spoken}. That's enough for you.",
                    "With {spoken}. Don't push your luck.",
                },
            },
            {
                id = "fset_lead_neu",
                tier = "fallback",
                when = { requiresTokens = { "spoken" } },
                lines = {
                    "I'm with {spoken}.",
                    "With {spoken}. Just trying to hold what we built.",
                    "Name's {spoken}, if you've heard of us.",
                },
            },
            {
                id = "fset_repeat",
                tier = "override",
                when = { alreadyDisclosed = true, requiresTokens = { "short" } },
                lines = {
                    "Still with {short}.",
                    "Same answer - {short}.",
                    "{short}, like I told you.",
                },
            },
            {
                id = "fset_evade",
                tier = "override",
                when = { refused = true },
                lines = {
                    "Don't know you well enough to name names.",
                    "Keep it to yourself until we're on better terms.",
                },
            },
        },

        ["faction.intro.looter"] = {
            {
                id = "floot_lead_pos",
                when = { feelingFamily = "positive", requiresTokens = { "spoken" } },
                lines = {
                    "I roll with {spoken}. We take care of ours.",
                    "{spoken}. Keep your nerve and we get along fine.",
                },
            },
            {
                id = "floot_lead_neg",
                when = { feelingFamily = "aversive", requiresTokens = { "spoken" } },
                lines = {
                    "{spoken}. Remember that.",
                    "You're looking at {spoken}. Watch yourself.",
                },
            },
            {
                id = "floot_lead_neu",
                tier = "fallback",
                when = { requiresTokens = { "spoken" } },
                lines = {
                    "With {spoken}. We survive how we have to.",
                    "Name's {spoken}.",
                },
            },
            {
                id = "floot_repeat",
                tier = "override",
                when = { alreadyDisclosed = true, requiresTokens = { "short" } },
                lines = {
                    "Still {short}. Don't ask again.",
                    "{short}. You deaf?",
                },
            },
        },

        ["faction.intro.refugee"] = {
            {
                id = "fref_lead_pos",
                when = { feelingFamily = "positive", requiresTokens = { "spoken" } },
                lines = {
                    "Traveling with {spoken} - we just stick together to keep moving.",
                    "We're {spoken}. Just regular people trying to find somewhere safe.",
                },
            },
            {
                id = "fref_lead_neg",
                when = { feelingFamily = "aversive", requiresTokens = { "spoken" } },
                lines = {
                    "{spoken}. We don't want trouble.",
                    "Just with {spoken}. Leave us be.",
                },
            },
            {
                id = "fref_lead_neu",
                tier = "fallback",
                when = { requiresTokens = { "spoken" } },
                lines = {
                    "I'm with {spoken}.",
                    "Moving with {spoken} for now.",
                },
            },
            {
                id = "fref_repeat",
                tier = "override",
                when = { alreadyDisclosed = true, requiresTokens = { "short" } },
                lines = {
                    "Still traveling with {short}.",
                    "Like I said, {short}.",
                },
            },
        },

        ["faction.intro.independent"] = {
            {
                id = "find_lead_pos",
                when = { feelingFamily = "positive" },
                lines = {
                    "Just me out here right now. Easier keeping track of myself.",
                    "No faction, no banner - just flying solo.",
                },
            },
            {
                id = "find_lead_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Nobody's business. I'm on my own.",
                    "Just me. Don't need a group.",
                },
            },
            {
                id = "find_lead_neu",
                tier = "fallback",
                lines = {
                    "I don't belong to any group I can name.",
                    "On my own for now.",
                },
            },
        },

        ["faction.intro.companion"] = {
            {
                id = "fcomp_named",
                when = { hasMate = true, stance = { "neutral", "positive" }, requiresTokens = { "teammate", "teammate_role" } },
                lines = {
                    "That's {teammate} - handles {teammate_role} duty with me.",
                    "{teammate}'s with me. Watches the {teammate_role} side of things.",
                    "I'm here with {teammate}. Good {teammate_role} to have around.",
                },
            },
            {
                id = "fcomp_unnamed",
                when = { hasMate = true, stance = { "neutral", "positive" }, requiresTokens = { "teammate_role" } },
                lines = {
                    "One of my crew handles {teammate_role} duty.",
                    "Got a {teammate_role} with me, keeping an eye out.",
                },
            },
            {
                id = "fcomp_hostile",
                when = { hasMate = true, feelingFamily = "aversive" },
                lines = {
                    "Whoever's watching my back doesn't need to know you.",
                    "None of your business who's with me.",
                },
            },
            {
                id = "fcomp_solo",
                tier = "fallback",
                when = { hasMate = false },
                lines = {
                    "It's just me out here.",
                    "Running solo right now.",
                },
            },
        },

        ["faction.intro.role_lead_solo"] = {
            {
                id = "frole_refuse",
                tier = "override",
                when = { refused = true },
                lines = {
                    "That's my business, not yours.",
                    "Don't worry about what I do.",
                },
            },
            {
                id = "frole_guard",
                when = { role = "guard" },
                lines = {
                    "I handle security and keep watch.",
                    "Guard duty mostly - keeping trouble off our backs.",
                    "I watch the perimeter so everyone else can focus.",
                },
            },
            {
                id = "frole_default",
                tier = "fallback",
                lines = {
                    "Just pulling my weight out here, same as everyone else.",
                    "Doing whatever keeps us alive another day.",
                },
            },
        },

        ["faction.intro.role_clause"] = {
            {
                id = "frcls_guard",
                when = { role = "guard" },
                lines = {
                    "I watch the perimeter and keep trouble back.",
                    "Mostly keep an eye out so folks stay safe.",
                },
            },
            {
                id = "frcls_medic",
                when = { role = "medic" },
                lines = {
                    "I patch folks up when things go sideways.",
                },
            },
            {
                id = "frcls_scavenger",
                when = { role = "scavenger" },
                lines = {
                    "I run supply trips and keep an eye out for useful salvage.",
                },
            },
        },
    },

    chains = {
        ["faction.intro.brief"] = {
            maxClauses = 1,
            steps = {
                {
                    id = "brief",
                    oneOf = {
                        { pool = "faction.intro.trader",      when = { bucket = "trader" },      facts = { "faction.identity" } },
                        { pool = "faction.intro.looter",      when = { bucket = "looter" },      facts = { "faction.identity" } },
                        { pool = "faction.intro.refugee",     when = { bucket = "refugee" },     facts = { "faction.identity" } },
                        { pool = "faction.intro.settler",     when = { bucket = "settler" },     facts = { "faction.identity" } },
                    },
                },
            },
        },
        ["faction.companion"] = {
            maxClauses = 1,
            steps = {
                { id = "comp", pool = "faction.intro.companion", marksTeammate = true },
            },
        },
    },
})
