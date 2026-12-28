-- Pure-data Lua Dialogue pools for physical & relational social affection:
-- accept, refuse, afterglow, contextual cancel reactions, NPC->Player offers,
-- witness banter, and rapid-session spam escalation.
-- Pure ASCII (-), 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterConditionField) == "function" then
    Dialogue.RegisterConditionField("cancelReason")
    Dialogue.RegisterConditionField("cadenceStage")
    Dialogue.RegisterConditionField("affectionContext")
    Dialogue.RegisterConditionField("witnessBond")
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.affection.hug.accept"] = {
            {
                id = "aff_hug_acc_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Come here, you.",
                    "Yeah - c'mere. Needed that.",
                },
            },
            {
                id = "aff_hug_acc_family",
                when = { bondClass = "family" },
                lines = {
                    "Come here. Always got a hug for you.",
                    "C'mere, sweetheart - let's catch our breath a second.",
                },
            },
            {
                id = "aff_hug_acc_friend",
                when = { bondClass = "friend" },
                lines = {
                    "Bring it in, pal. Been a long day.",
                    "Yeah, come here - we earned a breather.",
                },
            },
            {
                id = "aff_hug_acc_distressed",
                when = { feelingFamily = "vulnerable" },
                lines = {
                    "Yeah... please. Just for a second.",
                    "Come here... I really needed that today.",
                },
            },
            {
                id = "aff_hug_acc_default",
                tier = "fallback",
                lines = {
                    "Alright, bring it in.",
                    "Sure - come here.",
                },
            },
        },

        ["social.affection.kiss.accept"] = {
            {
                id = "aff_kiss_acc_lover_strong",
                when = { bondClass = "lover", feeling = "flirty" },
                lines = {
                    "Thought you'd never ask. Come here.",
                    "Come here, hon - just a quick second before the world gets loud again.",
                },
            },
            {
                id = "aff_kiss_acc_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Come here, you.",
                    "Yeah... right here.",
                },
            },
            {
                id = "aff_kiss_acc_default",
                tier = "fallback",
                lines = {
                    "Come here a second.",
                    "Alright - c'mere.",
                },
            },
        },

        ["social.affection.kiss_forehead.accept"] = {
            {
                id = "aff_fkiss_acc_family",
                when = { bondClass = "family" },
                lines = {
                    "Come here, sweetheart.",
                    "Hold still a second - c'mere.",
                },
            },
            {
                id = "aff_fkiss_acc_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Come here... I've got you.",
                    "Lean in a second, hon.",
                },
            },
            {
                id = "aff_fkiss_acc_default",
                tier = "fallback",
                lines = {
                    "Come here a second.",
                    "Alright, hold still.",
                },
            },
        },

        ["social.affection.refuse"] = {
            {
                id = "aff_ref_radio",
                when = { channel = "radio" },
                lines = {
                    "Bit hard to do that through a radio - hold onto it till we're face to face.",
                    "Save it for when we're in the same room, alright?",
                },
            },
            {
                id = "aff_ref_estranged",
                when = { isEstranged = true },
                lines = {
                    "Don't touch me. Not until we actually sort out what happened.",
                    "Keep your hands to yourself. We're not there right now.",
                },
            },
            {
                id = "aff_ref_despised",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Back off. Don't get that close to me.",
                    "Yeah, no. Keep your distance.",
                },
            },
            {
                id = "aff_ref_family_boundary",
                when = { bondClass = "family", topic = "kiss_boundary" },
                lines = {
                    "Whoa - easy there, we're family. Stick to a hug, alright?",
                    "Hey now - hug's fine, let's keep it family.",
                },
            },
            {
                id = "aff_ref_low_approval",
                when = { topic = "approval_too_low" },
                lines = {
                    "Whoa, slow down. We're not that close.",
                    "Easy there - let's keep a little breathing room.",
                },
            },
            {
                id = "aff_ref_default",
                tier = "fallback",
                lines = {
                    "Not right now, alright? Give me some space.",
                    "Let's hold off on that.",
                },
            },
        },

        ["social.affection.afterglow"] = {
            {
                id = "aff_after_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Feels good just to hold onto something real for a second.",
                    "Alright... back to surviving. Love you.",
                },
            },
            {
                id = "aff_after_family",
                when = { bondClass = "family" },
                lines = {
                    "There. Feels a little steadier already.",
                    "Glad we're still looking out for each other.",
                },
            },
            {
                id = "aff_after_friend",
                when = { bondClass = "friend" },
                lines = {
                    "Alright, back on our feet. Thanks for that.",
                    "Needed a breather. Let's keep moving.",
                },
            },
            {
                id = "aff_after_comfort",
                when = { feelingFamily = "vulnerable" },
                lines = {
                    "Thanks... my hands aren't shaking as bad now.",
                    "Appreciate that. Really helped steady my nerves.",
                },
            },
            {
                id = "aff_after_default",
                tier = "fallback",
                lines = {
                    "Alright - feels a bit lighter now.",
                    "Good. Back to keeping our eyes peeled.",
                },
            },
        },

        ["social.affection.cancelled"] = {
            {
                id = "aff_cancel_voluntary",
                when = { cancelReason = "voluntary_cancel" },
                lines = {
                    "Alright - rain check then.",
                    "Guess you're in a hurry. Later then.",
                },
            },
            {
                id = "aff_cancel_weapon",
                when = { cancelReason = "weapon_drawn" },
                lines = {
                    "Whoa - put the weapon down first if you're trying to come close.",
                    "Easy with that! Let's not do this while you're swinging.",
                },
            },
            {
                id = "aff_cancel_danger",
                when = { cancelReason = "danger_combat" },
                lines = {
                    "Not now - we've got company! Heads up!",
                    "Hold that thought - trouble's right on us!",
                },
            },
            {
                id = "aff_cancel_cramped",
                when = { cancelReason = "cramped_blocked" },
                lines = {
                    "Too cramped right here - step into a bit more room.",
                    "Can't get a clear footing here - let's move out a step.",
                },
            },
            {
                id = "aff_cancel_busy",
                when = { cancelReason = "distracted_busy" },
                lines = {
                    "Hold on a second - hands are tied right now.",
                    "Give me a minute to get squared away first.",
                },
            },
            {
                id = "aff_cancel_default",
                tier = "fallback",
                lines = {
                    "Alright - maybe in a minute.",
                    "Bad timing - we'll catch up in a second.",
                },
            },
        },

        ["social.affection.hug.offer"] = {
            {
                id = "aff_hug_offer_reunion",
                when = { affectionContext = "reunion_12h" },
                lines = {
                    "Hey - you're finally back! Come here, give me a hug.",
                    "Thank God you made it back. C'mere a second.",
                },
            },
            {
                id = "aff_hug_offer_combat",
                when = { affectionContext = "post_combat_relief" },
                lines = {
                    "That was way too close. Come here a second before we move on.",
                    "We're still in one piece... c'mere, I need a quick hug.",
                },
            },
            {
                id = "aff_hug_offer_injured",
                when = { affectionContext = "comfort_injured" },
                lines = {
                    "Hey, you look beat up. Come here a second and catch your breath.",
                    "Rough scrape out there... c'mere, let me hold you steady a second.",
                },
            },
            {
                id = "aff_hug_offer_grief",
                when = { affectionContext = "grief_support" },
                lines = {
                    "Hey... don't carry that all by yourself. Come here.",
                    "Rough day. Come here a second if you need it.",
                },
            },
            {
                id = "aff_hug_offer_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Hey hon - things are quiet for once. Come here a second?",
                    "Got a minute before we get back to work? Come here.",
                },
            },
            {
                id = "aff_hug_offer_family",
                when = { bondClass = "family" },
                lines = {
                    "Hey - got a second for a hug before we head out?",
                    "Quiet moment for once. Come here a second.",
                },
            },
            {
                id = "aff_hug_offer_default",
                tier = "fallback",
                lines = {
                    "Hey - long stretch out there. Got a second?",
                    "Quiet minute for once - come here a second.",
                },
            },
        },

        ["social.affection.kiss.offer"] = {
            {
                id = "aff_kiss_offer_reunion",
                when = { affectionContext = "reunion_12h" },
                lines = {
                    "God, I missed you. Come here a second, hon.",
                    "You're back in one piece - don't walk past without a kiss.",
                },
            },
            {
                id = "aff_kiss_offer_combat",
                when = { affectionContext = "post_combat_relief" },
                lines = {
                    "Thought we were done for back there. Come here, hon.",
                    "Still breathing. Come give me a quick kiss before my hands stop shaking.",
                },
            },
            {
                id = "aff_kiss_offer_default",
                tier = "fallback",
                lines = {
                    "Hey hon - quiet minute for once. Come here?",
                    "Got a second for me before we get back to it?",
                },
            },
        },

        ["social.affection.witness"] = {
            {
                id = "aff_wit_family_parents",
                when = { witnessBond = "family" },
                lines = {
                    "Alright you two, don't get too sappy while I'm standing right here.",
                    "Heh - good to see you two still got it, even at the end of the world.",
                },
            },
            {
                id = "aff_wit_friend",
                when = { witnessBond = "friend" },
                lines = {
                    "Heh - I'll keep watch while you two take a breather.",
                    "Good to see folks still holding onto each other out here.",
                },
            },
            {
                id = "aff_wit_default",
                tier = "fallback",
                lines = {
                    "Heh - alright, I'll look the other way.",
                    "Nice to see something normal for a change.",
                },
            },
        },

        ["social.affection.spam_amused"] = {
            {
                id = "aff_spam_amused_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Heh - clinging a little extra today, aren't you?",
                    "Again? Alright, smooth talker, you're lucky I like you.",
                },
            },
            {
                id = "aff_spam_amused_family",
                when = { bondClass = "family" },
                lines = {
                    "Heh - alright, alright, I heard you the first time.",
                    "Somebody's feeling extra sentimental today.",
                },
            },
            {
                id = "aff_spam_amused_default",
                tier = "fallback",
                lines = {
                    "Heh - didn't we just do this a minute ago?",
                    "Alright, easy now - I got the message.",
                },
            },
        },

        ["social.affection.spam_weirded"] = {
            {
                id = "aff_spam_weird_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Hey - stop a second. You keep saying that... did you get scratched?",
                    "Wait a minute - you're acting real weird right now. Everything alright?",
                },
            },
            {
                id = "aff_spam_weird_family",
                when = { bondClass = "family" },
                lines = {
                    "Hold on - why do you keep doing that? Are you hiding a bite or something?",
                    "You're starting to freak me out a little - tell me what's wrong.",
                },
            },
            {
                id = "aff_spam_weird_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "Alright, knock it off - you're acting strange and it's putting me on edge.",
                    "What's gotten into you? Cut it out and talk straight.",
                },
            },
            {
                id = "aff_spam_weird_default",
                tier = "fallback",
                lines = {
                    "You're acting weird right now - everything alright?",
                    "Hey, slow down. Why do you keep repeating that?",
                },
            },
        },

        ["social.affection.spam_annoyed"] = {
            {
                id = "aff_spam_annoyed_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Okay, enough - give me some space for a bit, alright?",
                    "Hon, seriously, let me breathe for five minutes.",
                },
            },
            {
                id = "aff_spam_annoyed_family",
                when = { bondClass = "family" },
                lines = {
                    "Alright, enough already - give me a little breathing room.",
                    "Seriously, knock it off for a bit. I need space.",
                },
            },
            {
                id = "aff_spam_annoyed_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "Enough! Back off and give me some room.",
                    "I'm done with this - step back and leave it alone.",
                },
            },
            {
                id = "aff_spam_annoyed_default",
                tier = "fallback",
                lines = {
                    "Okay, enough - give me some space.",
                    "Alright, that's plenty. Let's drop it for a while.",
                },
            },
        },
    },
})

return true
