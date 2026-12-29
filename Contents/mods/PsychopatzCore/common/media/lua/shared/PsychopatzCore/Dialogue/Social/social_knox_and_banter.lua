-- Pure-data Dialogue pools for E7B EN knowledge packs:
-- context-aware DISCOURSE_BACKCHANNEL (tense/aversive vs calm/warm),
-- 1993 Knox Country lore, campfire/night-watch banter, and base chores.
-- Pure ASCII ('-'), 1993 Knox Country voice, <= 185 LOC.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterPool("core.social.backchannel", {
    {
        id = "backchannel_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "Yeah, well - keep your distance and we won't have another problem.",
            "Save the nodding along. Just keep moving.",
            "Spare me the casual small talk. We're not square.",
        },
    },
    {
        id = "backchannel_vulnerable",
        tier = "normal",
        when = { feelingFamily = "vulnerable" },
        lines = {
            "Yeah... just trying to keep my head straight out here.",
            "Wish it wasn't like this, though.",
            "Still feels unreal most days, doesn't it.",
        },
    },
    {
        id = "backchannel_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "Glad we're on the same page. Makes the road a little easier.",
            "Right? Gotta hold onto the small wins while we can.",
            "Good having someone nearby who actually listens.",
        },
    },
    {
        id = "backchannel_fallback",
        tier = "fallback",
        lines = {
            "Yeah, that's about the size of it.",
            "Way things are out here, best not to overthink it.",
            "Funny how fast the new normal sets in.",
        },
    },
})

Dialogue.RegisterPool("core.social.knox_lore", {
    {
        id = "knox_lore_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "All of Knox Country went to hell in a week. No point reminiscing now.",
            "Spiffo's, GigaMart, the cordon - none of it's coming back. Stay sharp.",
        },
    },
    {
        id = "knox_lore_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "Man, I'd trade a box of shells for a hot Spiffo's burger and a cold soda.",
            "Half of what I know about boarding windows came straight from Woodcraft on Life and Living.",
            "Wild to think GigaMart used to be packed every Friday - now it's just empty shelves and dead air.",
        },
    },
    {
        id = "knox_lore_fallback",
        tier = "fallback",
        lines = {
            "Hard to tell what's truth and what's rumor since the phones died - airborne, bites, military cordons.",
            "Picked up a few tricks from Life and Living before the stations went dark. Rest is just luck.",
            "Spiffo's signs are still standing, GigaMart's half-picked over - whole county's a ghost town now.",
        },
    },
})

Dialogue.RegisterPool("core.social.campfire", {
    {
        id = "campfire_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "Keep your voice down and watch your sector. I'm not here for campfire chatter.",
            "Quiet nights are when folks get sloppy. Stay on your toes.",
        },
    },
    {
        id = "campfire_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "Nice having a steady pair of eyes on watch with me. Makes the dark stretch faster.",
            "You're right about the sky without city lights - almost peaceful if you ignore the groaning down the road.",
            "I'd kill for a real pot of percolated coffee right about now. Glad you're here.",
        },
    },
    {
        id = "campfire_fallback",
        tier = "fallback",
        lines = {
            "Quiet stretch is always welcome, long as we keep one ear on the perimeter.",
            "Night watch drags on forever without a radio, but at least it's calm for once.",
            "Warm fire and dry boots - about all a person can ask for anymore.",
        },
    },
})

Dialogue.RegisterPool("core.social.base_chores", {
    {
        id = "base_chores_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "I know what needs doing around camp. Don't bark orders at me.",
            "Do it yourself if you're in such a hurry.",
        },
    },
    {
        id = "base_chores_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "On it - keeping the boards tight, generator topped off, and water clean keeps us alive.",
            "Good call. Let's get camp squared away before dark rolls in.",
            "I'll help keep the place running - barricades, fuel, and dry stores come first.",
        },
    },
    {
        id = "base_chores_fallback",
        tier = "fallback",
        lines = {
            "Smart thinking - boards, fuel, and clean water beat scavenging in the dark.",
            "Camp upkeep never ends, but it's what keeps walkers off the porch.",
            "I'll keep an eye on the chores and make sure the essentials don't run dry.",
        },
    },
})

return true
