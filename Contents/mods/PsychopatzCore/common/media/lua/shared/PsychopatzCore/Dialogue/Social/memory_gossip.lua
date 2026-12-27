-- Core memory & gossip reaction pools (corpse, revenge, death, sighting, praise,
-- warnings). Distinguishes firsthand sightings from secondhand rumors.
-- Self-registering Lua Dialogue pack. Pure ASCII, domain-neutral.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["corpse.comrade"] = {
            {
                id = "corpse_comrade_admire",
                when = { relationQuadrant = "admire", requiresTokens = { "target.name" } },
                lines = {
                    "Not {target.name}... damn it, you were one of the best we had.",
                    "Rest easy, {target.name}. We won't forget how you stood by us.",
                },
            },
            {
                id = "corpse_comrade_sad",
                when = { feeling = "sad", requiresTokens = { "target.name" } },
                lines = {
                    "Still can't believe you're gone, {target.name}... rest easy.",
                },
            },
            {
                id = "corpse_comrade_cold",
                when = { feelingFamily = "aversive", requiresTokens = { "target.name" } },
                lines = {
                    "One less pair of hands. Grab what's usable from {target.name} and keep moving.",
                },
            },
            {
                id = "corpse_comrade_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "One less of us, {target.name}. Damn.",
                    "Not {target.name}... hate losing one of our own.",
                },
            },
        },
        ["corpse.friend"] = {
            {
                id = "corpse_friend_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "target.name" } },
                lines = {
                    "No, no... not {target.name}. Hold on, we're not leaving you like this.",
                    "God damn it, {target.name} - you were supposed to come home with us.",
                },
            },
            {
                id = "corpse_friend_guilty",
                when = { feeling = "guilty", requiresTokens = { "target.name" } },
                lines = {
                    "I should've been right beside you, {target.name}... this is on me.",
                },
            },
            {
                id = "corpse_friend_warm",
                when = { feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "No... {target.name}, we were supposed to make it out of Kentucky together.",
                    "Damn it, {target.name}... you watched my back and I couldn't save you.",
                },
            },
            {
                id = "corpse_friend_cold",
                when = { feelingFamily = "aversive", requiresTokens = { "target.name" } },
                lines = {
                    "Damn it, {target.name}. Should've kept your guard up... grab their gear so it doesn't go to waste.",
                    "Even good folks drop fast out here. Rest easy, {target.name}.",
                },
            },
            {
                id = "corpse_friend_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "We were supposed to get through this together, {target.name}.",
                    "Damn it, {target.name}... you didn't deserve this.",
                },
            },
        },
        ["corpse.hostile"] = {
            {
                id = "corpse_hostile_nemesis",
                when = { relBond = "nemesis", requiresTokens = { "target.name" } },
                lines = {
                    "Finally in the dirt, {target.name}. Should've happened sooner.",
                    "Rot right there, {target.name}. We're finally even.",
                },
            },
            {
                id = "corpse_hostile_disgust",
                when = { feeling = "disgust", requiresTokens = { "target.name" } },
                lines = {
                    "Ugh - rot in the street, {target.name}. You earned every bit of that.",
                },
            },
            {
                id = "corpse_hostile_warm",
                when = { feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "You didn't have to push it this far, {target.name}. Waste of a life.",
                    "Wish it hadn't come to this, {target.name} - you left us no choice.",
                },
            },
            {
                id = "corpse_hostile_neg",
                when = { feelingFamily = "aversive", requiresTokens = { "target.name" } },
                lines = {
                    "Good riddance, {target.name}. One less vulture on the highway.",
                    "Tried to rob the wrong crew, {target.name}. Stay down.",
                },
            },
            {
                id = "corpse_hostile_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "So this is how it ends for you, {target.name}.",
                    "Guess your luck finally ran out, {target.name}.",
                },
            },
        },
        ["corpse.neutral"] = {
            {
                id = "corpse_neutral_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "target.name" } },
                lines = {
                    "Don't stare too long, {listener.vocative}... {target.name} was just trying to survive like us.",
                    "Stay close to me, {listener.vocative}. Nobody deserves to end up on the pavement like {target.name}.",
                },
            },
            {
                id = "corpse_neutral_afraid",
                when = { feeling = "afraid", requiresTokens = { "target.name" } },
                lines = {
                    "Whatever got {target.name} might still be close - let's not stay here!",
                },
            },
            {
                id = "corpse_neutral_warm",
                when = { feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "Poor soul... didn't even know you, {target.name}, and it still hurts to see.",
                    "Hope whoever loved {target.name} isn't waiting up for them.",
                },
            },
            {
                id = "corpse_neutral_cold",
                when = { feelingFamily = "aversive", requiresTokens = { "target.name" } },
                lines = {
                    "Another body on the road. Check {target.name}'s pockets and move on.",
                    "Should've watched their six, {target.name}. Grab anything useful.",
                },
            },
            {
                id = "corpse_neutral_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "I didn't know you, {target.name}. You deserved better.",
                    "Rough way to go, {target.name}.",
                },
            },
        },
        ["corpse.relative"] = {
            {
                id = "corpse_relative_lover",
                when = { relBond = { "lover", "spouse" }, requiresTokens = { "target.name" } },
                lines = {
                    "No, no, please not {target.name}... don't leave me alone in this world!",
                    "God damn it, {target.name}... I loved you!",
                },
            },
            {
                id = "corpse_relative_estranged",
                when = { bondClass = "family", isEstranged = true, requiresTokens = { "target.name" } },
                lines = {
                    "We never even fixed things, {target.name}... damn it.",
                    "Thought I hated you, {target.name}, and it still hits like a brick.",
                },
            },
            {
                id = "corpse_relative_sad",
                when = { feeling = "sad", requiresTokens = { "target.name" } },
                lines = {
                    "Not {target.name}... how am I supposed to keep going after losing family?",
                },
            },
            {
                id = "corpse_relative_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "No, {target.name}. You were family.",
                    "God damn it, {target.name}... not my own blood.",
                },
            },
        },

        ["corpse.revenge.comrade"] = {
            {
                id = "corpse_rev_comrade_admire",
                when = { relationQuadrant = "admire", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "{slot.killer.name} murdered {target.name}. I'm not resting until we make them pay.",
                    "You killed one of our best, {slot.killer.name} - {target.name} won't go unavenged.",
                },
            },
            {
                id = "corpse_rev_comrade_rough",
                when = { feelingFamily = "aversive", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "{slot.killer.name} put {target.name} in the dirt. Next time I see them, I'm emptying the mag.",
                    "Dead man walking, {slot.killer.name}. Nobody hits our crew and gets away with it.",
                },
            },
            {
                id = "corpse_rev_comrade_warm",
                when = { feelingFamily = "positive", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "I swear to you, {target.name} - {slot.killer.name} isn't walking away from what they did.",
                    "We stood together, {target.name}. {slot.killer.name} is going to answer for every shot.",
                },
            },
            {
                id = "corpse_rev_comrade",
                tier = "fallback",
                when = { requiresTokens = { "slot.killer.name", "target.name", "slot.faction.name" } },
                lines = {
                    "Damn {slot.killer.name}. {target.name} stood with {slot.faction.name} - we'll answer for this.",
                    "{slot.killer.name} drew blood on {slot.faction.name}. We remember {target.name}.",
                },
            },
        },
        ["corpse.revenge.friend"] = {
            {
                id = "corpse_rev_friend_admire",
                when = { relationQuadrant = "admire", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "{slot.killer.name} killed {target.name}... I'll follow your trail to the end of Kentucky.",
                    "You took my closest friend, {slot.killer.name}. You're dead the second I spot you.",
                },
            },
            {
                id = "corpse_rev_friend_warm",
                when = { feelingFamily = "positive", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "I'm sorry I wasn't faster, {target.name}. I promise {slot.killer.name} pays for this.",
                    "You deserved better, {target.name} - {slot.killer.name} won't get off clean.",
                },
            },
            {
                id = "corpse_rev_friend_neg",
                when = { feelingFamily = "aversive", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "You just signed your own death warrant, {slot.killer.name}. {target.name} was with me.",
                    "Better keep looking over your shoulder, {slot.killer.name}. I owe you for {target.name}.",
                },
            },
            {
                id = "corpse_rev_friend",
                tier = "fallback",
                when = { requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "Damn {slot.killer.name}. {target.name} was my friend, and this will cost you.",
                    "I'll remember your face, {slot.killer.name}. You don't kill {target.name} and walk free.",
                },
            },
        },
        ["corpse.revenge.relative"] = {
            {
                id = "corpse_rev_relative_lover",
                when = { relBond = { "lover", "spouse" }, requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "{slot.killer.name} took {target.name} from me. I swear I'll hunt them across all of Knox County.",
                    "You murdered the person I loved, {slot.killer.name}. Nothing left to stop me now.",
                },
            },
            {
                id = "corpse_rev_relative_warm",
                when = { feelingFamily = "positive", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "I won't let your death mean nothing, {target.name}. {slot.killer.name} is going to pay.",
                    "Forgive me, {target.name}... I'm finding {slot.killer.name} myself.",
                },
            },
            {
                id = "corpse_rev_relative_neg",
                when = { feelingFamily = "aversive", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "You butchered my blood, {slot.killer.name}. Pray the dead reach you before I do.",
                    "I'm going to bury you myself, {slot.killer.name}. Nobody touches {target.name}.",
                },
            },
            {
                id = "corpse_rev_relative",
                tier = "fallback",
                when = { requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "Damn it, {slot.killer.name}. You took {target.name} from their family. This won't go unanswered.",
                    "Blood for blood, {slot.killer.name}. You killed {target.name} - you're dead to me.",
                },
            },
        },

        ["death.report"] = {
            {
                id = "death_report_firsthand_kin",
                when = { firsthand = true, bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "target.name" } },
                lines = {
                    "I watched {target.name} fall right in front of me... couldn't reach them in time.",
                    "They're gone, {listener.vocative}... {target.name} didn't make it out and I saw the whole thing.",
                },
            },
            {
                id = "death_report_firsthand",
                when = { firsthand = true, requiresTokens = { "target.name" } },
                lines = {
                    "I saw it happen - {target.name} didn't make it out.",
                    "Was right there when {target.name} went down. Nothing anyone could do.",
                },
            },
            {
                id = "death_report_sad",
                when = { feeling = "sad", requiresTokens = { "target.name" } },
                lines = {
                    "Still hurts saying it out loud... {target.name} didn't make it home.",
                },
            },
            {
                id = "death_report_warm",
                when = { feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "Hate telling you this... word is {target.name} didn't make it back alive.",
                    "I'm sorry to break it to you - folks say {target.name} is gone.",
                },
            },
            {
                id = "death_report_cold",
                when = { feelingFamily = "aversive", requiresTokens = { "target.name" } },
                lines = {
                    "Heard {target.name} finally ran out of luck out there.",
                    "{target.name} is dead. Another reminder not to slip up.",
                },
            },
            {
                id = "death_report_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "Word is {target.name} didn't make it back.",
                    "I heard {target.name} didn't survive the run.",
                },
            },
        },
        ["death.sacrifice"] = {
            {
                id = "death_sacrifice_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "target.name" } },
                lines = {
                    "{target.name} stood in the doorway so I'd get out alive... I'll carry that forever.",
                    "Still can't breathe thinking about {target.name} staying behind for us.",
                },
            },
            {
                id = "death_sacrifice_grateful",
                when = { feeling = "grateful", requiresTokens = { "target.name" } },
                lines = {
                    "Owe my life to {target.name} - they held the line so we could get clear.",
                },
            },
            {
                id = "death_sacrifice_warm",
                when = { feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "{target.name} held that doorway so the rest of us could live. Won't ever forget that.",
                    "We're only still standing because {target.name} refused to run first.",
                },
            },
            {
                id = "death_sacrifice_cold",
                when = { feelingFamily = "aversive", requiresTokens = { "target.name" } },
                lines = {
                    "{target.name} bought everyone else time. Don't waste what they paid for.",
                    "Heroics get you killed out here - still, {target.name} had real grit.",
                },
            },
            {
                id = "death_sacrifice_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "They say {target.name} stayed behind so the rest could get clear.",
                    "Word's going around that {target.name} bought time for everyone else.",
                },
            },
        },

        ["negative.mockery.gear"] = {
            { id = "gossip_mock_gear_ann", when = { feelingFamily = "aversive", requiresTokens = { "target.name" } }, lines = { "Sloppy as hell - heard {target.name} lost half their kit again." } },
            {
                id = "gossip_mock_gear",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "Someone says {target.name} can't even keep track of their own gear." },
            },
        },
        ["negative.mockery.retreat"] = {
            { id = "gossip_mock_ret_disg", when = { feeling = "disgust", requiresTokens = { "target.name" } }, lines = { "Makes me sick - {target.name} bragged all day then ran at the first groan." } },
            {
                id = "gossip_mock_retreat",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} talked big, then bolted when it mattered." },
            },
        },
        ["negative.suspicion.story"] = {
            { id = "gossip_susp_story_susp", when = { feeling = "suspicious", requiresTokens = { "target.name" } }, lines = { "Don't trust a word out of {target.name} - their story shifts every time." } },
            {
                id = "gossip_susp_story",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "Watch {target.name} - their story keeps changing." },
            },
        },
        ["negative.warning.abandoned"] = {
            { id = "gossip_warn_ab_angry", when = { feeling = "angry", requiresTokens = { "target.name" } }, lines = { "Watch your back around {target.name} - they'll leave you to the dead without blinking." } },
            {
                id = "gossip_warn_abandoned",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} left someone behind when the dead closed in." },
            },
        },
        ["negative.warning.danger"] = {
            { id = "gossip_warn_danger_afraid", when = { feeling = "afraid", requiresTokens = { "slot.place.name" } }, lines = { "Stay far away from {slot.place.name} - it's crawling with trouble over there!" } },
            {
                id = "gossip_warn_danger_firsthand",
                when = { firsthand = true, requiresTokens = { "slot.place.name" } },
                lines = { "Steer clear of {slot.place.name} - saw trouble there myself." },
            },
            {
                id = "gossip_warn_danger",
                tier = "fallback",
                when = { requiresTokens = { "slot.place.name" } },
                lines = {
                    "People spotted danger near {slot.place.name}.",
                    "Word's going around to avoid {slot.place.name} for now.",
                },
            },
        },
        ["neutral.horde_survival"] = {
            { id = "gossip_horde_afraid", when = { feeling = "afraid" }, lines = { "Hands are still shaking from outrunning that pack back down the road." } },
            { id = "gossip_horde_proud", when = { feeling = "proud" }, lines = { "Punched straight through a thick horde and walked out without a scratch." } },
            {
                id = "gossip_horde_survival",
                tier = "fallback",
                lines = {
                    "Barely got clear when a whole horde came down on me.",
                    "Outran a thick pack not long ago - still catching my breath.",
                },
            },
        },
        ["neutral.sighting"] = {
            { id = "gossip_sight_susp", when = { feeling = "suspicious", requiresTokens = { "target.name", "slot.place.name" } }, lines = { "Saw {target.name} skulking around {slot.place.name} - keep an eye out." } },
            {
                id = "gossip_sighting_firsthand",
                when = { firsthand = true, requiresTokens = { "target.name", "slot.place.name" } },
                lines = { "Spotted {target.name} over near {slot.place.name} myself." },
            },
            {
                id = "gossip_sighting",
                tier = "fallback",
                when = { requiresTokens = { "target.name", "slot.place.name" } },
                lines = { "Word is {target.name} was seen near {slot.place.name}." },
            },
        },
        ["positive.praise.help"] = {
            { id = "gossip_praise_grat", when = { feeling = "grateful", requiresTokens = { "target.name" } }, lines = { "Folks owe {target.name} a lot - they actually step up when it counts." } },
            {
                id = "gossip_praise_help",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name}'s been looking out for folks around here." },
            },
        },
        ["positive.protection"] = {
            { id = "gossip_prot_proud", when = { feeling = "proud", requiresTokens = { "target.name" } }, lines = { "Solid backbone on {target.name} - held the line when everything went sideways." } },
            {
                id = "gossip_protection",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} stepped up when things went sideways." },
            },
        },
        ["positive.rescue.return"] = {
            { id = "gossip_resc_grat", when = { feeling = "grateful", requiresTokens = { "target.name" } }, lines = { "Still glad to hear {target.name} pulled someone out alive - rare as gold now." } },
            {
                id = "gossip_rescue_return",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} got someone home alive." },
            },
        },
        ["positive.sympathy.loss"] = {
            { id = "gossip_symp_sad", when = { feeling = "sad", requiresTokens = { "target.name" } }, lines = { "Breaks my heart hearing what {target.name} lost... hope they don't give up." } },
            {
                id = "gossip_sympathy_loss",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "Heard what happened to {target.name}. Hope they're holding up." },
            },
        },
    },
})
