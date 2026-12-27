-- Shared opening greeting and resume dialogue pack for PsychopatzCore.
-- Reused across Player <-> NPC, NPC <-> NPC, ProjectHoomans, and DynamicTrading.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["actor.opening.lead"] = {
            -- ================================================================
            -- 1. EMERGENCY / PHYSICAL OVERRIDES (tier = "override")
            -- ================================================================
            {
                id = "core_open_injured_family",
                tier = "override",
                when = { injured = true, bondClass = "family", isEstranged = false, channel = "in_person" },
                lines = {
                    "Wait - I'm hurt, {listener.vocative}. Do you have a bandage?",
                    "I'm bleeding here, {listener.vocative}. Keep it quick or help me patch this.",
                    "Hold on, I took a bad hit. Stay close.",
                },
            },
            {
                id = "core_open_injured_lover",
                tier = "override",
                when = { injured = true, bondClass = "lover", channel = "in_person" },
                lines = {
                    "I'm bleeding, love - hold on a second and help me look at this.",
                    "Took a hit... glad it's you. What do you need?",
                },
            },
            {
                id = "core_open_injured_ip",
                tier = "override",
                when = { injured = true, channel = "in_person" },
                lines = {
                    "I'm hurt here - make it quick unless you've got bandages.",
                    "Bleeding out isn't great for small talk. What do you need?",
                },
            },
            {
                id = "core_open_injured_radio",
                tier = "override",
                when = { injured = true, channel = "radio" },
                lines = {
                    "Copy - took a bad hit over here. Keep it quick unless you've got bandages.",
                    "I'm bleeding out here - talk fast, over.",
                },
            },
            {
                id = "core_open_panicked_ip",
                tier = "override",
                when = { mood = "panicked", channel = "in_person" },
                lines = {
                    "Watch the corners - too much movement out here! What do you need?",
                    "Keep your weapon up - we shouldn't stand in the open! Talk fast!",
                },
            },
            {
                id = "core_open_combat_ip",
                tier = "override",
                when = { activity = "combat", channel = "in_person" },
                lines = {
                    "Not the time! Watch your back!",
                    "Keep your head down - we're not clear yet!",
                },
            },

            -- ================================================================
            -- 2. ESTRANGED FAMILY / EX-LOVER / NEMESIS (high emotional weight)
            -- ================================================================
            {
                id = "core_open_estranged_family",
                when = { bondClass = "family", isEstranged = true, channel = "in_person" },
                lines = {
                    "Save the family act. Just tell me what you want.",
                    "Blood doesn't fix what happened between us. Talk.",
                    "Yeah, I know who you are. Say what you came to say.",
                },
            },
            {
                id = "core_open_ex_lover",
                when = { bondKind = "ex_lover", channel = "in_person" },
                lines = {
                    "Didn't think we had much left to say. What is it?",
                    "Keep it simple. We're past the long talks.",
                    "Look, let's just keep this practical. What do you need?",
                },
            },
            {
                id = "core_open_nemesis_ip",
                when = { relBond = "nemesis", channel = "in_person" },
                lines = {
                    "You've got nerve walking up to me after what you did.",
                    "Say one wrong word and we finish this right here.",
                    "I haven't forgotten what you owe me. Talk fast.",
                },
            },
            {
                id = "core_open_rival_ip",
                when = { relBond = "rival", channel = "in_person" },
                lines = {
                    "What do you want? Still trying to prove a point?",
                    "Let's keep this short. You and I don't need to pretend we're pals.",
                    "Speak up. I've got better things to do than trade glares.",
                },
            },

            -- ================================================================
            -- 3. ACTIVE STATE + BOND (following / holding / working / resting)
            -- ================================================================
            {
                id = "core_open_follow_parent",
                when = { activity = "following", bondClass = "family", relBond = "parent", isEstranged = false, channel = "in_person" },
                lines = {
                    "Right behind you, {listener.vocative}. Where are we headed?",
                    "Still on your heels, {listener.vocative}. Need me to check ahead?",
                    "You stopped - everything alright, {listener.vocative}?",
                },
            },
            {
                id = "core_open_follow_child",
                when = { activity = "following", bondClass = "family", relBond = "child", isEstranged = false, channel = "in_person" },
                lines = {
                    "Right behind you, {listener.vocative}. Stay sharp, okay?",
                    "I've got your back. You need a breather or are we pushing on?",
                    "Still with you, kid. What's the plan?",
                },
            },
            {
                id = "core_open_follow_sibling",
                when = { activity = "following", bondClass = "family", relBond = "sibling", isEstranged = false, channel = "in_person" },
                lines = {
                    "Right on your six, {listener.vocative}. What's the call?",
                    "Still keeping up. You spot something up ahead?",
                    "I'm right here, {listener.vocative}. Need a hand?",
                },
            },
            {
                id = "core_open_follow_lover",
                when = { activity = "following", relBond = { "lover", "spouse" }, channel = "in_person" },
                lines = {
                    "Right beside you. Everything okay?",
                    "You stopped - see something, or just checking on me?",
                    "I've got your back, love. What's the move?",
                },
            },
            {
                id = "core_open_follow_member_admire",
                when = { activity = "following", isColonist = true, relationQuadrant = "admire", channel = "in_person" },
                lines = {
                    "Right behind you. What's the call?",
                    "On your heels. Need me to handle something?",
                    "With you all the way. What's next?",
                },
            },
            {
                id = "core_open_follow_member_fear",
                when = { activity = "following", isColonist = true, relationQuadrant = "fear", channel = "in_person" },
                lines = {
                    "I'm keeping up. What do you need me to do?",
                    "Right behind you - just say the word.",
                },
            },
            {
                id = "core_open_follow_member_despise",
                when = { activity = "following", isColonist = true, relationQuadrant = "despise", channel = "in_person" },
                lines = {
                    "Yeah, I'm still following. What now?",
                    "I'm here, aren't I? Make it quick.",
                },
            },
            {
                id = "core_open_follow_member_default",
                when = { activity = "following", isCompanion = true, channel = "in_person" },
                lines = {
                    "Right behind you. What do you need?",
                    "Still on your six. Need me to hold up or check something?",
                    "Stopped for a reason? I'm listening.",
                },
            },
            {
                id = "core_open_holding_member",
                when = { activity = "holding", isCompanion = true, channel = "in_person" },
                lines = {
                    "Still holding position right here. Ready to move?",
                    "Didn't budge an inch. What's the call?",
                },
            },
            {
                id = "core_open_working_member",
                when = { activity = "working", isColonist = true, channel = "in_person" },
                lines = {
                    "Hands are a bit full right now, but go ahead - what's up?",
                    "Mid-task here, give me a sec. What do you need?",
                    "Keeping busy around camp. Need me off this job?",
                },
            },
            {
                id = "core_open_guarding_member",
                when = { activity = "guarding", isColonist = true, channel = "in_person" },
                lines = {
                    "Perimeter's quiet on my side. Everything alright?",
                    "Eyes on the treeline. What do you need?",
                },
            },
            {
                id = "core_open_resting_member",
                when = { activity = "resting", isColonist = true, channel = "in_person" },
                lines = {
                    "Just catching my breath for a minute. What's up?",
                    "Taking five before the next push. Need something?",
                },
            },

            -- ================================================================
            -- 4. KINSHIP & ROMANTIC OPENINGS (day/night + radio)
            -- ================================================================
            {
                id = "core_open_parent_ip",
                when = { bondClass = "family", relBond = "parent", isEstranged = false, channel = "in_person" },
                lines = {
                    "Hey {listener.vocative}. You holding up alright?",
                    "Good to see you, {listener.vocative}. Everything steady?",
                    "Hey {listener.vocative}, glad you're safe. What's on your mind?",
                },
            },
            {
                id = "core_open_child_ip",
                when = { bondClass = "family", relBond = "child", isEstranged = false, channel = "in_person" },
                lines = {
                    "Hey, you eating enough out there? Good to see you.",
                    "Glad you're back in one piece. What do you need, kid?",
                    "There you are. Everything okay?",
                },
            },
            {
                id = "core_open_sibling_ip",
                when = { bondClass = "family", relBond = "sibling", isEstranged = false, channel = "in_person" },
                lines = {
                    "Hey {listener.vocative}. Still standing, huh?",
                    "Good timing, {listener.vocative}. What's the plan?",
                    "Look who finally checked in. What's up?",
                },
            },
            {
                id = "core_open_family_ip",
                when = { bondClass = "family", isEstranged = false, channel = "in_person" },
                lines = {
                    "Always a relief seeing family still breathing. What's up?",
                    "Hey - glad you're nearby. Need something?",
                },
            },
            {
                id = "core_open_family_radio",
                when = { bondClass = "family", isEstranged = false, channel = "radio" },
                lines = {
                    "God, I'm glad to hear your voice on the air. You safe?",
                    "Copy, loud and clear - don't scare me like that. What's going on?",
                },
            },
            {
                id = "core_open_lover_dawn",
                when = { relBond = { "lover", "spouse" }, timeOfDay = "dawn", channel = "in_person" },
                lines = { "You're awake already. First light looks better with you here.", "Morning - was hoping you'd sleep a little longer." },
            },
            {
                id = "core_open_lover_morning",
                when = { relBond = { "lover", "spouse" }, timeOfDay = "morning", channel = "in_person" },
                lines = { "Morning. Stay close today, okay?", "Seeing you first thing makes this place feel almost normal." },
            },
            {
                id = "core_open_lover_afternoon",
                when = { relBond = { "lover", "spouse" }, timeOfDay = "afternoon", channel = "in_person" },
                lines = { "Hey you. Glad I caught you for a minute.", "Missed having you nearby. Everything alright?" },
            },
            {
                id = "core_open_lover_dusk",
                when = { relBond = { "lover", "spouse" }, timeOfDay = { "dusk", "night" }, channel = "in_person" },
                lines = { "Stay with me a minute before night watch.", "You're safe - I can breathe again." },
            },
            {
                id = "core_open_lover_radio",
                when = { relBond = { "lover", "spouse" }, channel = "radio" },
                lines = {
                    "I read you, love. Hearing your voice makes the static worth it.",
                    "Copy - stay safe out there, okay? Tell me what you need.",
                },
            },
            {
                id = "core_open_lover_default",
                when = { relBond = { "lover", "spouse" }, channel = "in_person" },
                lines = { "Hey. Always better when you're close.", "Glad you're right here. What's on your mind?" },
            },

            -- ================================================================
            -- 5. COLONIST / MEMBER / FRIEND / ACQUAINTANCE / FIRST MEET
            -- ================================================================
            {
                id = "core_open_member_dawn",
                when = { relBond = "member", timeOfDay = "dawn", channel = "in_person" },
                lines = { "You're up. Good - already checked the perimeter.", "First light. What's the plan today?" },
            },
            {
                id = "core_open_member_morning",
                when = { relBond = "member", timeOfDay = "morning", channel = "in_person" },
                lines = { "Morning. Everything's holding steady so far - what's the call?", "Good morning. Need me on anything?" },
            },
            {
                id = "core_open_member_afternoon",
                when = { relBond = "member", timeOfDay = "afternoon", channel = "in_person" },
                lines = { "Hey. Things are holding together on my end - what's up?", "Good timing. Need a hand with something?" },
            },
            {
                id = "core_open_member_dusk",
                when = { relBond = "member", timeOfDay = "dusk", channel = "in_person" },
                lines = { "Evening. Perimeter looks clear.", "We're all still here. I'll call that a good day." },
            },
            {
                id = "core_open_member_night",
                when = { relBond = "member", timeOfDay = "night", channel = "in_person" },
                lines = { "Quiet night so far. Let's keep it that way.", "Good, it's you. Keep your voice low." },
            },
            {
                id = "core_open_member_default",
                when = { relBond = "member", channel = "in_person" },
                lines = { "Hey. What do you need from me?", "Good to catch you. What's the plan?" },
            },
            {
                id = "core_open_friend_ip",
                when = { relBond = "friend", channel = "in_person" },
                lines = {
                    "Hey, good to see you again. Holding up alright?",
                    "Always glad to run into a friendly face out here. What's new?",
                    "Look who made it back in one piece. Talk to me.",
                },
            },
            {
                id = "core_open_firstmeet_night",
                when = { isFirstMeet = true, timeOfDay = { "dusk", "night" }, channel = "in_person" },
                lines = { "Stop there. Dark makes strangers hard to read.", "A stranger walking up at night usually means trouble. Who are you?" },
            },
            {
                id = "core_open_firstmeet_dawn",
                when = { isFirstMeet = true, timeOfDay = "dawn", channel = "in_person" },
                lines = { "Hold there. Dawn's a strange time for introductions - who are you?", "First light and a new face. Tell me what you need." },
            },
            {
                id = "core_open_firstmeet_day",
                when = { isFirstMeet = true, channel = "in_person" },
                lines = { "New face. Passing through, or looking for something?", "That's close enough. Start with your name." },
            },
            {
                id = "core_open_acquaint_night",
                when = { relBond = "acquaintance", timeOfDay = "night", channel = "in_person" },
                lines = { "Late night. What has you awake?", "Keep it down - sound carries in the dark." },
            },
            {
                id = "core_open_acquaint_dawn",
                when = { relBond = "acquaintance", timeOfDay = "dawn", channel = "in_person" },
                lines = { "You're awake early too. Everything alright?", "Morning. Didn't expect company before sunrise." },
            },
            {
                id = "core_open_acquaint_dusk",
                when = { relBond = "acquaintance", timeOfDay = "dusk", channel = "in_person" },
                lines = { "Evening. Need something before we turn in?", "Not much daylight left. Talk to me." },
            },
            {
                id = "core_open_acquaint_day",
                when = { relBond = "acquaintance", channel = "in_person" },
                lines = { "Hey again. Everything quiet your way?", "Good seeing a face I recognize. What's going on?" },
            },

            -- ================================================================
            -- 6. TRAIT / STANCE / RADIO / FALLBACKS
            -- ================================================================
            {
                id = "core_open_forthcoming_ip",
                when = { traits = { "Forthcoming" }, channel = "in_person", stance = { "neutral", "positive" } },
                lines = {
                    "Hey there - always glad to meet someone decent out here.",
                    "Come on over. Nice to talk to a living person for a change.",
                    "Afternoon. Take a breather if you need one.",
                },
            },
            {
                id = "core_open_warm_ip",
                when = { channel = "in_person", stance = "positive" },
                lines = {
                    "Good to see you again. How's the road treating you?",
                    "Hey, glad you made it back in one piece.",
                    "Always good seeing a familiar face.",
                    "You alright out there? Good to catch you.",
                },
            },
            {
                id = "core_open_guarded_ip",
                when = { traits = { "Guarded" }, channel = "in_person" },
                lines = {
                    "Hold up right there. What's this about?",
                    "Keep your hands where I can see them. Talk.",
                    "Slow down. Don't get closer than you have to.",
                },
            },
            {
                id = "core_open_hostile_ip",
                when = { channel = "in_person", stance = "negative" },
                lines = {
                    "Make it quick. I'm not in the mood.",
                    "Say what you came to say and move on.",
                    "Don't linger. What do you want?",
                },
            },
            {
                id = "core_open_radio_nearby_live",
                when = { channel = "radio", nearbyLive = true },
                lines = {
                    "Save the battery - I can practically hear you without the handset. What's up?",
                    "You're right down the street from me - no need for the radio. Talk.",
                },
            },
            {
                id = "core_open_radio_warm",
                when = { channel = "radio", stance = "positive" },
                lines = {
                    "Reading you loud and clear. Good to hear your voice.",
                    "Copy that - glad you're still on the air.",
                    "Signal's solid. Go ahead, friend.",
                },
            },
            {
                id = "core_open_radio_hostile",
                when = { channel = "radio", stance = "negative" },
                lines = {
                    "Keep it short - air's busy.",
                    "State your business and clear the frequency.",
                    "You're on my channel. Make it quick.",
                },
            },
            {
                id = "core_open_radio_default",
                tier = "fallback",
                when = { channel = "radio" },
                lines = {
                    "Copy, you're coming through. Go ahead.",
                    "Signal's holding. What's on your mind?",
                    "I read you. Over.",
                },
            },
            {
                id = "core_open_vreg_rough",
                when = { voiceRegister = "rough", channel = "in_person" },
                lines = {
                    "State your business and keep your hands where I see them.",
                    "Yeah? Make it quick.",
                },
            },
            {
                id = "core_open_vreg_tactical",
                when = { voiceRegister = "tactical", channel = "in_person" },
                lines = {
                    "Perimeter's clear for now. What's the situation?",
                    "Talk quick - eyes stay on the street.",
                },
            },
            {
                id = "core_open_vreg_warm",
                when = { voiceRegister = "warm", channel = "in_person" },
                lines = {
                    "Hey there - good to see a living face. Everything alright?",
                    "Take a breather if you need one. What's on your mind?",
                },
            },
            {
                id = "core_open_feeling_grateful",
                when = { feeling = "grateful", channel = "in_person" },
                lines = {
                    "Hey - still haven't forgotten what you did for me. What do you need?",
                    "Always good seeing someone who actually has your back out here.",
                },
            },
            {
                id = "core_open_feeling_flirty",
                when = { feeling = "flirty", channel = "in_person" },
                lines = {
                    "Well hey there - always find a way to brighten a rough shift.",
                    "Look who decided to wander over and make my day better.",
                },
            },
            {
                id = "core_open_feeling_proud",
                when = { feeling = "proud", channel = "in_person" },
                lines = {
                    "Things are running tight on our end - holding the line just fine. What's up?",
                    "Can't complain lately, been handling everything the county throws at us.",
                },
            },
            {
                id = "core_open_feeling_sad",
                when = { feeling = "sad", channel = "in_person" },
                lines = {
                    "Rough stretch lately... sorry, I'm listening. What do you need?",
                    "Mind's a little heavy today, bear with me. Everything alright?",
                },
            },
            {
                id = "core_open_feeling_afraid",
                when = { feeling = "afraid", channel = "in_person" },
                lines = {
                    "Keep your voice down - something's got my nerves on edge. Talk fast.",
                    "Watch the treeline behind you - what do you need?",
                },
            },
            {
                id = "core_open_feeling_guilty",
                when = { feeling = "guilty", channel = "in_person" },
                lines = {
                    "Look, I know I slipped up earlier - hear me out for a second.",
                    "Owe you an apology before we even start. What's on your mind?",
                },
            },
            {
                id = "core_open_feeling_angry",
                when = { feeling = "angry", channel = "in_person" },
                lines = {
                    "Don't push your luck with me right now. Say what you want.",
                    "Short on patience today - spit it out and keep moving.",
                },
            },
            {
                id = "core_open_feeling_disgust",
                when = { feeling = "disgust", channel = "in_person" },
                lines = {
                    "Ugh - keep it brief and keep your distance.",
                    "Not thrilled to see you right now. What do you want?",
                },
            },
            {
                id = "core_open_feeling_suspicious",
                when = { feeling = "suspicious", channel = "in_person" },
                lines = {
                    "Hold up right there - hands visible while we talk.",
                    "Not sure I buy your story yet, stranger. Talk straight.",
                },
            },
            {
                id = "core_open_verb_terse",
                when = { verbosity = "terse", channel = "in_person" },
                lines = {
                    "Yeah?",
                    "Need something?",
                },
            },
            {
                id = "core_open_default",
                tier = "fallback",
                lines = {
                    "Hey. Everything quiet your way?",
                    "You passing through, or looking for something?",
                    "Hold up - need something?",
                    "Didn't expect company. Go ahead.",
                },
            },
        },

        ["actor.opening.resume"] = {
            {
                id = "core_resume_lover",
                when = { relBond = { "lover", "spouse" } },
                lines = {
                    "Back with me? Go ahead, love.",
                    "All sorted over there? I'm right here.",
                },
            },
            {
                id = "core_resume_family",
                when = { bondClass = "family", isEstranged = false },
                lines = {
                    "All set over there? What else did you need?",
                    "Done talking with them? I'm right here.",
                },
            },
            {
                id = "core_resume_feeling_flirty",
                when = { feeling = "flirty" },
                lines = {
                    "Missed me already? Go ahead.",
                },
            },
            {
                id = "core_resume_feeling_angry",
                when = { feeling = "angry" },
                lines = {
                    "Back to test my patience some more? Make it quick.",
                },
            },
            {
                id = "core_resume_feeling_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Alright, keep it quiet - what else did you need?",
                },
            },
            {
                id = "core_resume_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Back with me? Go ahead.",
                    "Good to have you back. What else?",
                    "Sorted over there?",
                },
            },
            {
                id = "core_resume_hostile",
                when = { feelingFamily = "aversive" },
                lines = {
                    "What now?",
                    "You done wasting my time?",
                    "Still here?",
                },
            },
            {
                id = "core_resume_default",
                tier = "fallback",
                lines = {
                    "Finished talking to them?",
                    "Back again. Anything else?",
                    "Done over there?",
                },
            },
        },
    },

    chains = {
        ["actor.opening"] = {
            maxClauses = 2,
            steps = {
                { id = "lead", pool = "actor.opening.lead" },
                {
                    id = "env",
                    pool = "actor.context.hook",
                    after = "lead",
                    when = { hasEnvHook = true, stance = { "neutral", "positive" } },
                    chance = 30,
                    marksEnvHook = true,
                },
            },
        },
        ["actor.resume"] = {
            maxClauses = 1,
            steps = {
                { id = "resume", pool = "actor.opening.resume" },
            },
        },
    },
})
