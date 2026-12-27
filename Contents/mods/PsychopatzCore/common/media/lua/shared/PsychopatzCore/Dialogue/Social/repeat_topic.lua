-- Shared Core repeat-topic, occupation repeat-ask, and time-gap greeting dialogue pack.
-- Used across ProjectHoomans, DynamicTrading, and future mods whenever a player
-- manually re-asks a cooldown-active topic or returns shortly after / days after
-- their last conversation. Pure ASCII, 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["core.social.repeat_topic"] = {
            {
                id = "core_rep_weather_warm",
                when = { topic = "weather", feelingFamily = "positive" },
                lines = {
                    "Sky hasn't changed much since we talked earlier, friend.",
                    "Still the same Kentucky weather we were just eyeing.",
                },
            },
            {
                id = "core_rep_weather_aversive",
                when = { topic = "weather", feelingFamily = "aversive" },
                lines = {
                    "We just talked about the weather. Look up if you forgot.",
                    "Still the same sky. Got anything real to say?",
                },
            },
            {
                id = "core_rep_weather",
                when = { topic = "weather" },
                lines = {
                    "Same sky as when you asked earlier today.",
                    "Weather hasn't turned since we talked - check back tomorrow.",
                },
            },
            {
                id = "core_rep_news_warm",
                when = { topic = { "road_news", "rumors" }, feelingFamily = "positive" },
                lines = {
                    "Nothing fresh has come down the road since I told you earlier, friend.",
                    "Still the same word as earlier - I'll holler if anything new breaks.",
                },
            },
            {
                id = "core_rep_news_aversive",
                when = { topic = { "road_news", "rumors" }, feelingFamily = "aversive" },
                lines = {
                    "Already told you everything I heard today. Stop fishing.",
                    "No new rumors since five minutes ago. Move along.",
                },
            },
            {
                id = "core_rep_news",
                when = { topic = { "road_news", "rumors" } },
                lines = {
                    "Nothing new on the roads since you asked earlier today.",
                    "Haven't heard a fresh word since we talked - check back tomorrow.",
                },
            },
            {
                id = "core_rep_market_warm",
                when = { topic = "market_rumors", feelingFamily = "positive" },
                lines = {
                    "Prices haven't shifted since we went over them earlier, friend.",
                    "Same market picture as earlier - I'll let you know if a shortage hits.",
                },
            },
            {
                id = "core_rep_market_aversive",
                when = { topic = "market_rumors", feelingFamily = "aversive" },
                lines = {
                    "Numbers didn't magically change since you asked. Pay attention.",
                    "Already gave you the market rundown today.",
                },
            },
            {
                id = "core_rep_market",
                when = { topic = "market_rumors" },
                lines = {
                    "Market hasn't moved since we talked - check back tomorrow or after a big shift.",
                    "Still the same supply and demand as earlier today.",
                },
            },
            {
                id = "core_rep_guard_watch",
                when = { topic = "guard_watch" },
                lines = {
                    "Perimeter looks the same as when you asked earlier - still keeping eyes up.",
                    "Nothing new crossing the road since I checked in.",
                },
            },
            {
                id = "core_rep_whats_up",
                when = { topic = { "whats_up", "recent_activity", "bond_checkin" } },
                lines = {
                    "Not much has changed since we caught up earlier.",
                    "Still holding steady since we last talked - check back later.",
                },
            },
            {
                id = "core_rep_story",
                when = { topic = "story" },
                lines = {
                    "Already told you my best road yarn recently - give me a couple days to make a new one.",
                    "Fresh out of stories for now. Catch me again down the road.",
                },
            },
            {
                id = "core_rep_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "We just went over that, {listener.vocative} - nothing new to report yet.",
                    "Still the same story since we talked earlier, {listener.vocative}.",
                },
            },
            {
                id = "core_rep_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Nothing's changed on that since we talked earlier, friend.",
                    "Still the same answer as earlier - I'll let you know if anything turns.",
                },
            },
            {
                id = "core_rep_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Already answered that. Don't make me repeat myself.",
                    "We already went through this today. Got something else?",
                },
            },
            {
                id = "core_rep_default",
                tier = "fallback",
                lines = {
                    "Nothing new on that since you asked earlier.",
                    "Already covered that today - check back once things shift.",
                },
            },
        },

        ["core.social.occupation_repeat"] = {
            {
                id = "core_occ_rep_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "role_label" } },
                lines = {
                    "Still working as a {role_label}, {listener.vocative} - didn't switch jobs on you.",
                    "You know what I do, {listener.vocative} - still the {role_label} around here.",
                },
            },
            {
                id = "core_occ_rep_warm",
                when = { feelingFamily = "positive", requiresTokens = { "role_label" } },
                lines = {
                    "Like I said earlier, I'm the {role_label} - still keeping at it.",
                    "Still doing my job as {role_label}, same as before.",
                },
            },
            {
                id = "core_occ_rep_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "role_label" } },
                lines = {
                    "I already told you I'm a {role_label}. Were you even listening?",
                    "Still a {role_label}. Stop asking what you already know.",
                },
            },
            {
                id = "core_occ_rep_default",
                tier = "fallback",
                when = { requiresTokens = { "role_label" } },
                lines = {
                    "Already told you - I'm a {role_label}.",
                    "Same work as before: {role_label}.",
                },
            },
        },

        ["core.social.time_gap_opening"] = {
            {
                id = "core_gap_just_kin",
                when = { topic = "just_talked", bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Back already, {listener.vocative}? Forget something?",
                    "Still right here, {listener.vocative} - what else did you need?",
                },
            },
            {
                id = "core_gap_just_warm",
                when = { topic = "just_talked", feelingFamily = "positive" },
                lines = {
                    "Back so soon? Forget to grab something?",
                    "Still here, friend - what else is on your mind?",
                },
            },
            {
                id = "core_gap_just_aversive",
                when = { topic = "just_talked", feelingFamily = "aversive" },
                lines = {
                    "You again already? Make it quick.",
                    "We just finished talking. What now?",
                },
            },
            {
                id = "core_gap_just_default",
                when = { topic = "just_talked" },
                lines = {
                    "Back already? Forget something?",
                    "Still here - what else do you need?",
                },
            },
            {
                id = "core_gap_days_kin",
                when = { topic = "days_later", bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Been a few days, {listener.vocative} - glad to see you're still in one piece.",
                    "Good seeing your face again after a few days out there, {listener.vocative}.",
                },
            },
            {
                id = "core_gap_days_warm",
                when = { topic = "days_later", feelingFamily = "positive" },
                lines = {
                    "Been a few days - glad you're still breathing out here.",
                    "Good to run into you again after a few days on the road. What's new?",
                },
            },
            {
                id = "core_gap_days_aversive",
                when = { topic = "days_later", feelingFamily = "aversive" },
                lines = {
                    "Been a few days. Let's keep this civil and quick.",
                    "Haven't seen you in days. What do you want?",
                },
            },
            {
                id = "core_gap_days_default",
                tier = "fallback",
                lines = {
                    "Been a few days since we last crossed paths. Still holding up alright?",
                    "Good seeing you again after a few days out there. What do you need?",
                },
            },
        },
    },
})
