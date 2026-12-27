-- Core social lifecycle pools: departure, recruitment outcomes, and gift preferences.
-- Consolidates core_social_departure, core_social_recruitment, core_needs_gifts
-- (duplicates core_social_greetings/goodbye/identity retired outright).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["departure.confirmed"] = {
            {
                id = "dep_confirmed_sad",
                when = { feeling = "sad" },
                lines = { "Hate walking away like this... take care of yourself anyway." },
            },
            {
                id = "dep_confirmed_angry",
                when = { feelingFamily = "aversive" },
                lines = { "Fine by me - better off on my own than stuck under you." },
            },
            {
                id = "dep_confirmed_default",
                tier = "fallback",
                lines = {
                    "Understood. I'll take my chances elsewhere. Remember what you chose.",
                    "Alright, I hear you. I'll make my own way from here.",
                },
            },
        },
        ["departure.rejected"] = {
            {
                id = "dep_rejected_angry",
                when = { feelingFamily = "aversive" },
                lines = { "You don't get to order me around anymore. I stay where I want." },
            },
            {
                id = "dep_rejected_default",
                tier = "fallback",
                lines = {
                    "I'm not leaving with you. That decision isn't yours right now.",
                    "No - I'm staying put where I am.",
                },
            },
        },
        ["departure.warning"] = {
            {
                id = "dep_warning_sad",
                when = { feelingFamily = "vulnerable" },
                lines = { "Please think about this - once I walk out that gate, I'm gone for good." },
            },
            {
                id = "dep_warning_angry",
                when = { feelingFamily = "aversive" },
                lines = { "Go ahead and push me out - just don't come begging when you need another rifle." },
            },
            {
                id = "dep_warning_default",
                tier = "fallback",
                lines = {
                    "If you cast me out, I'll leave this group and make my own way. You can't take that back.",
                    "Push me out and I won't be coming back. Think carefully.",
                },
            },
        },

        ["recruitment.admire"] = {
            {
                id = "rec_admire_grateful",
                when = { feeling = "grateful" },
                lines = { "After how you had my back? Count me in - I'll follow your lead." },
            },
            {
                id = "rec_admire_proud",
                when = { feelingFamily = "positive" },
                lines = { "Good crew, solid leader - yeah, I'm throwing in with you." },
            },
            {
                id = "rec_admire_default",
                tier = "fallback",
                lines = {
                    "Alright. I can see the sense in following someone who's earned my trust.",
                    "You've kept your word out here. I'm in.",
                },
            },
        },
        ["recruitment.fear"] = {
            {
                id = "rec_fear_afraid",
                when = { feeling = "afraid" },
                lines = { "Alright, alright - put the threat away. I'll come with you, just don't hurt me." },
            },
            {
                id = "rec_fear_default",
                tier = "fallback",
                lines = {
                    "I don't like being cornered, but I know when I'm outmatched. I'll come with you.",
                    "Fine - I'll go along with you for now.",
                },
            },
        },
        ["recruitment.reject.cooldown"] = {
            { id = "rec_rej_cd_annoyed", when = { feelingFamily = "aversive" }, lines = { "I said not today - quit pestering me about it." } },
            {
                id = "rec_rej_cooldown",
                tier = "fallback",
                lines = {
                    "We already talked about this today. Give me time to think before pushing again.",
                    "Still thinking on it - ask me again later.",
                },
            },
        },
        ["recruitment.reject.general"] = {
            { id = "rec_rej_gen_afraid", when = { feeling = "afraid" }, lines = { "Can't risk it right now - too much can go wrong out there." } },
            {
                id = "rec_rej_general",
                tier = "fallback",
                lines = {
                    "Can't make that call right now. Too much working against it.",
                    "Not today - got too much on my plate already.",
                },
            },
        },
        ["recruitment.reject.hostile"] = {
            { id = "rec_rej_hos_angry", when = { feelingFamily = "aversive" }, lines = { "Join YOU? Not a chance in hell - back off." } },
            {
                id = "rec_rej_hostile",
                tier = "fallback",
                lines = {
                    "You want me to join you? Keep your distance.",
                    "No chance. Not after how things stand between us.",
                },
            },
        },
        ["recruitment.reject.leader"] = {
            { id = "rec_rej_ldr_proud", when = { feeling = "proud" }, lines = { "I built my own outfit and they count on me - I'm not leaving them behind." } },
            {
                id = "rec_rej_leader",
                tier = "fallback",
                lines = {
                    "I already have people depending on me. Can't walk away from them for your group.",
                    "Got my own crew to look after - I'm staying with them.",
                },
            },
        },
        ["recruitment.reject.member"] = {
            { id = "rec_rej_mem_happy", when = { feelingFamily = "positive" }, lines = { "Hah - already on your roster, boss! Just point me where you need me." } },
            {
                id = "rec_rej_member",
                tier = "fallback",
                lines = {
                    "You're already with us. Give me orders instead of recruiting me again.",
                    "Already on your side - what do you need me doing?",
                },
            },
        },
        ["recruitment.reject.relationship"] = {
            { id = "rec_rej_rel_susp", when = { feeling = "suspicious" }, lines = { "Barely know who you are yet - earn some trust before asking me to follow you." } },
            {
                id = "rec_rej_rel",
                tier = "fallback",
                lines = {
                    "I'm not ready to put my life in your hands. Give it more time first.",
                    "Don't know you well enough to throw in with you yet.",
                },
            },
        },
        ["recruitment.reject.unavailable"] = {
            { id = "rec_rej_unavail_annoyed", when = { feelingFamily = "aversive" }, lines = { "Hands are full right now - ask me when I'm not busy." } },
            {
                id = "rec_rej_unavail",
                tier = "fallback",
                lines = {
                    "Can't make that call while I'm tied up.",
                    "Not a good moment for that.",
                },
            },
        },

        ["gift.preference.dislike"] = {
            { id = "gift_pref_dislike_disgust", when = { feeling = "disgust" }, lines = { "Ugh - keep that thing away from me." } },
            {
                id = "gift_pref_dislike",
                tier = "fallback",
                lines = { "Not really my thing.", "I'll pass on that one." },
            },
        },
        ["gift.preference.like"] = {
            { id = "gift_pref_like_happy", when = { feelingFamily = "positive" }, lines = { "Oh, I'd love one of those - you've got a good eye." } },
            {
                id = "gift_pref_like",
                tier = "fallback",
                lines = { "Now that's useful - I like that.", "Good pick, I appreciate it." },
            },
        },
        ["gift.preference.neutral"] = {
            { id = "gift_pref_neu_annoyed", when = { feelingFamily = "aversive" }, lines = { "Take it or leave it, doesn't matter much to me." } },
            {
                id = "gift_pref_neutral",
                tier = "fallback",
                lines = { "No strong feelings either way.", "Could be handy, I suppose." },
            },
        },
        ["gift.preference.unknown"] = {
            { id = "gift_pref_unk_susp", when = { feelingFamily = "aversive" }, lines = { "No idea what you're even talking about." } },
            {
                id = "gift_pref_unknown",
                tier = "fallback",
                lines = { "Not sure which item you mean.", "Didn't catch what you're offering." },
            },
        },

        -- Urgency-aware gift reception
        ["gift.received.food"] = {
            { id = "gift_rec_food_crit", tier = "override", when = { needUrgency = { "critical", "emergency" } }, lines = { "God, thank you - I was about to drop from hunger." } },
            { id = "gift_rec_food_grat", when = { feeling = "grateful" }, lines = { "You're keeping me on my feet out here - really appreciate the food." } },
            { id = "gift_rec_food_lov", when = { relBond = { "lover", "spouse" } }, lines = { "You remembered me. I won't forget the gesture." } },
            { id = "gift_rec_food_mem", when = { relBond = "member" }, lines = { "Perfect timing. I'll make sure this reaches whoever needs it." } },
            { id = "gift_rec_food_def", tier = "fallback", lines = { "This won't go to waste. Appreciate you sharing." } },
        },
        ["gift.received.medical"] = {
            { id = "gift_rec_med_crit", tier = "override", when = { needUrgency = { "critical", "emergency" } }, lines = { "Thank god - this saves my life right now." } },
            { id = "gift_rec_med_grat", when = { feeling = "grateful" }, lines = { "Meds are worth their weight in gold now - thank you for looking out." } },
            { id = "gift_rec_med_lov", when = { relBond = { "lover", "spouse" } }, lines = { "You noticed what I needed before I had to ask. Means everything." } },
            { id = "gift_rec_med_mem", when = { relBond = "member" }, lines = { "Straight into our reserves. Whole group's safer now." } },
            { id = "gift_rec_med_def", tier = "fallback", lines = { "Smart thinking ahead instead of waiting for a crisis. Thank you." } },
        },
        ["gift.received.equipment"] = {
            { id = "gift_rec_eq_grat", when = { feeling = "grateful" }, lines = { "Solid gear like this makes all the difference - much obliged." } },
            { id = "gift_rec_eq_lov", when = { relBond = { "lover", "spouse" } }, lines = { "Useful and well chosen. You know how I think." } },
            { id = "gift_rec_eq_mem", when = { relBond = "member" }, lines = { "Exactly what keeps a community moving." } },
            { id = "gift_rec_eq_def", tier = "fallback", lines = { "Good pick - keeps a bad day from getting worse." } },
        },
        ["gift.received.general"] = {
            { id = "gift_rec_gen_grat", when = { feeling = "grateful" }, lines = { "Appreciate you thinking of me - means a lot out here." } },
            { id = "gift_rec_gen_susp", when = { feeling = "suspicious" }, lines = { "Alright... I'll take it, though I'm wondering what the catch is." } },
            { id = "gift_rec_gen_mem", when = { relBond = "member" }, lines = { "Thank you. I'll put it where it does the most good." } },
            { id = "gift_rec_gen_def", tier = "fallback", lines = { "I can make use of this. Thank you." } },
        },

        -- Settlement admission & territory claim
        ["recruitment.admission.opening"] = {
            { id = "rec_adm_desp", tier = "override", when = { injured = true }, lines = { "Please - let me stay. Hurt and walking for days, I'll earn my keep." } },
            { id = "rec_adm_afraid", when = { feeling = "afraid" }, lines = { "Please open the gate - we barely outran a herd back down the highway!" } },
            { id = "rec_adm_tired", when = { tired = true }, lines = { "A roof, a meal, and a chance to be useful. Please let us join." } },
            { id = "rec_adm_with", when = { traits = { "Withdrawn" } }, lines = { "Don't like asking, but we're out of options. If you've got room, I'll pull weight." } },
            { id = "rec_adm_def", tier = "fallback", lines = { "You've got a settlement. We've got nothing left - if there's room, I'll work for it." } },
        },
        ["recruitment.admission.accepted"] = {
            { id = "rec_adm_acc_grat", when = { feeling = "grateful" }, lines = { "Thank god... you just saved our lives. We'll work twice as hard to earn our place." } },
            { id = "rec_adm_acc", tier = "fallback", lines = { "Thank you. Thought I'd keep walking till there was nowhere left." } },
        },
        ["social.territory.claim"] = {
            { id = "soc_terr_est", tier = "override", when = { baseEstablished = true }, lines = { "Our territory is already established." } },
            { id = "soc_terr_proud", when = { topic = "accepted", feeling = "proud" }, lines = { "This ground's ours now - let's build something that lasts." } },
            { id = "soc_terr_ok", when = { topic = "accepted" }, lines = { "Territory marked. Let's turn it into home." } },
            { id = "soc_terr_blk", when = { topic = "blocked" }, lines = { "I don't belong to your settlement." } },
            { id = "soc_terr_def", tier = "fallback", lines = { "Pick a place worth defending and mark it as ours." } },
        },
    },
})
