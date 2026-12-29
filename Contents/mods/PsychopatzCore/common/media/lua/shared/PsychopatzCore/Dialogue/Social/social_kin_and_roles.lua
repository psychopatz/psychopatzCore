-- Organic kin, bond, and member-type social grievance, apology, and escalation pools (E6).
-- Self-registering pure-data Lua Dialogue pack (EN-only, pure ASCII '-', 1993 Knox Country voice).
-- Zero {slot.insult_term} tokens on vile_harassment/hate_speech; max 3 {lex.*} tokens/line.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "speakerKinRole",
        "bondProfile",
        "defenseKind",
        "disagreeDomain",
        "disagreeReason",
    })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.act.insult"] = {
            {
                id = "insult_parent_to_child_history",
                tier = "override",
                when = {
                    channel = "in_person",
                    speakerKinRole = { "mother", "father", "grandmother", "grandfather" },
                    isEstranged = false,
                    requiresTokens = { "speaker.kin_role", "listener.vocative", "bond.shared_history" },
                },
                lines = {
                    "Is that really how you talk to your own {speaker.kin_role}, {listener.vocative}? After {bond.shared_history}?",
                    "Watch your mouth, {listener.vocative}. I'm your {speaker.kin_role} - don't talk to me like dirt after {bond.shared_history}.",
                    "I didn't go through {bond.shared_history} just to have you speak to your own {speaker.kin_role} like that, {listener.vocative}.",
                },
            },
            {
                id = "insult_child_to_parent",
                tier = "override",
                when = {
                    channel = "in_person",
                    speakerKinRole = { "son", "daughter" },
                    isEstranged = false,
                    requiresTokens = { "speaker.kin_role", "listener.vocative", "bond.shared_history" },
                },
                lines = {
                    "Seriously? You'd talk to your own {speaker.kin_role} like that after {bond.shared_history}?",
                    "That's cold, even for you - I'm your {speaker.kin_role}, not some stranger off the highway.",
                },
            },
            {
                id = "insult_spouse_lover",
                tier = "override",
                when = {
                    channel = "in_person",
                    bondClass = "lover",
                    isEstranged = false,
                    requiresTokens = { "speaker.kin_role", "listener.vocative", "bond.shared_history" },
                },
                lines = {
                    "Seriously, {listener.vocative}? After {bond.shared_history}, that's how you talk to your own {speaker.kin_role}?",
                    "That cut deep, {listener.vocative}. I'm your {speaker.kin_role} - don't spit at me like some stranger.",
                },
            },
            {
                id = "insult_sibling_pushback",
                tier = "override",
                when = {
                    channel = "in_person",
                    speakerKinRole = { "sister", "brother" },
                    isEstranged = false,
                    requiresTokens = { "speaker.kin_role", "listener.vocative" },
                },
                lines = {
                    "Hey, knock it off, {listener.vocative}! You're talking to your {speaker.kin_role}, not some raider!",
                    "Watch your mouth, {listener.vocative} - I'm your {speaker.kin_role}, so save the attitude for the dead.",
                },
            },
            {
                id = "insult_estranged_confirm",
                tier = "override",
                when = {
                    channel = "in_person",
                    isEstranged = true,
                    requiresTokens = { "listener.vocative" },
                },
                lines = {
                    "Same old garbage, {listener.vocative}. Should've known better than to expect you'd changed.",
                    "There it is, {listener.vocative}. Always did know how to prove me right about walking away.",
                },
            },
            {
                id = "insult_trader_blacklist",
                tier = "override",
                when = {
                    channel = "in_person",
                    role = "trader",
                    requiresTokens = { "listener.vocative" },
                },
                lines = {
                    "Keep running your mouth like that, {listener.vocative}, and every caravan from Muldraugh to Louisville will blacklist you on sight.",
                    "Watch your tone, {listener.vocative} - I'm the one keeping your pack stocked, and word travels fast on the trader circuit.",
                },
            },
            {
                id = "insult_role_leverage_core",
                tier = "override",
                when = {
                    channel = "in_person",
                    role = { "medic", "leader", "farmer", "companion" },
                    requiresTokens = { "speaker.role_leverage", "listener.vocative" },
                },
                lines = {
                    "Think twice before spitting at {speaker.role_leverage}, {listener.vocative}.",
                    "Real smart picking a fight with {speaker.role_leverage}, {listener.vocative}. Cool off before you need me.",
                },
            },
            {
                id = "insult_role_leverage_guard",
                when = {
                    role = "guard",
                    requiresTokens = { "speaker.role_leverage", "listener.vocative" },
                },
                lines = {
                    "Easy, {listener.vocative} - remember I'm {speaker.role_leverage} before you run your mouth.",
                    "Watch how you talk to {speaker.role_leverage}, {listener.vocative}. Keep moving.",
                },
            },
        },

        ["social.act.vile_harassment"] = {
            {
                id = "vile_parent_to_child",
                tier = "override",
                when = {
                    channel = "in_person",
                    speakerKinRole = { "mother", "father", "grandmother", "grandfather" },
                    isEstranged = false,
                    requiresTokens = { "speaker.kin_role", "listener.vocative", "bond.shared_history" },
                },
                lines = {
                    "What on earth got into your head, {listener.vocative}? You don't say sick garbage like that to your own {speaker.kin_role} after {bond.shared_history}!",
                    "Stop right there, {listener.vocative}! I am your {speaker.kin_role} - don't you ever speak to me like that again!",
                },
            },
            {
                id = "vile_spouse_lover",
                tier = "override",
                when = {
                    channel = "in_person",
                    bondClass = "lover",
                    isEstranged = false,
                    requiresTokens = { "speaker.kin_role", "listener.vocative", "bond.shared_history" },
                },
                lines = {
                    "What the hell is wrong with you, {listener.vocative}? Talking to your own {speaker.kin_role} like that after {bond.shared_history}?",
                    "Get away from me, {listener.vocative} - I can't believe you'd throw sick filth like that at your own {speaker.kin_role}.",
                },
            },
            {
                id = "vile_trader_blacklist",
                tier = "override",
                when = {
                    channel = "in_person",
                    role = "trader",
                },
                lines = {
                    "Pack's closed, sicko. Every caravan on the Knox strip is hearing your name before sundown - you're blacklisted.",
                    "Get out of my sight with that filth. You're done dealing with me and every trader I run with.",
                },
            },
        },

        ["social.grievance.interrupt"] = {
            {
                id = "grievance_int_parent_kin",
                tier = "override",
                when = {
                    speakerKinRole = { "mother", "father", "grandmother", "grandfather" },
                    isEstranged = false,
                    requiresTokens = { "speaker.kin_role", "listener.vocative", "gist.offense_ref" },
                },
                lines = {
                    "Don't change the subject, {listener.vocative}. After {gist.offense_ref}, you don't just act like nothing happened to your own {speaker.kin_role}.",
                    "Look at me, {listener.vocative}. You owe your {speaker.kin_role} a real apology for {gist.offense_ref} before we talk about anything else.",
                },
            },
            {
                id = "grievance_int_spouse_kin",
                tier = "override",
                when = {
                    bondClass = "lover",
                    isEstranged = false,
                    requiresTokens = { "listener.vocative", "gist.offense_ref" },
                },
                lines = {
                    "Don't brush past it, {listener.vocative} - not after {gist.offense_ref}. Talk to me straight.",
                    "You really think we can just make small talk after {gist.offense_ref}, {listener.vocative}?",
                },
            },
            {
                id = "grievance_int_role_leverage",
                when = {
                    role = { "medic", "guard", "leader", "farmer" },
                    requiresTokens = { "speaker.role_leverage", "gist.offense_ref" },
                },
                lines = {
                    "Save the small talk - after {gist.offense_ref}, maybe remember I'm {speaker.role_leverage}.",
                },
            },
        },

        ["social.act.apologize"] = {
            {
                id = "apologize_parent_kin_warm",
                tier = "override",
                when = {
                    speakerKinRole = { "mother", "father", "grandmother", "grandfather" },
                    isEstranged = false,
                    topic = { "apology_profanity", "apology_vile_harassment", "apology_threat", "apology_general" },
                    requiresTokens = { "speaker.kin_role", "listener.vocative" },
                },
                lines = {
                    "Alright, {listener.vocative}... just don't talk to your {speaker.kin_role} like that again. We've got enough trying to kill us out here.",
                    "I hear you, {listener.vocative}. Take a breath - I'm still your {speaker.kin_role}, and I'm not turning my back on you.",
                },
            },
            {
                id = "apologize_spouse_lover_warm",
                tier = "override",
                when = {
                    bondClass = "lover",
                    isEstranged = false,
                    topic = { "apology_profanity", "apology_vile_harassment", "apology_threat", "apology_general" },
                    requiresTokens = { "listener.vocative" },
                },
                lines = {
                    "I hear you, {listener.vocative}... just don't talk to me like that again. We only have each other out here.",
                    "Okay, {listener.vocative}. That stung, so mean it when you say you're sorry.",
                },
            },
            {
                id = "apologize_sibling_friend_fast",
                tier = "override",
                when = {
                    bondProfile = "sibling_friend",
                    topic = { "apology_profanity", "apology_general", "apology_threat" },
                    requiresTokens = { "listener.vocative" },
                },
                lines = {
                    "Alright, {listener.vocative}, forget it - just don't swing your temper at me next time.",
                    "Fair enough, {listener.vocative}. Water under the bridge - let's keep moving.",
                },
            },
        },
    },
})

return true
