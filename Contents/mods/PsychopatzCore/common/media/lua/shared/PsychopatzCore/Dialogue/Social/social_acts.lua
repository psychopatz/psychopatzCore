-- Core social act reactions (apologize, complain, compliment, gift, hostile_remark,
-- insult, thank, threaten). Self-registering Lua Dialogue pack.
-- emotional memory (first hit vs annoyed vs fed_up), forgiveness gating, traits,
-- and radio/in_person voice parity. Pure ASCII, domain-neutral.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "insultForm",
        "insultKind",
        "insultSeverity",
        "insultMirrorable",
        "realityMismatch",
        "factuality",
        "repairGuarded",
    })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.act.apologize"] = {
            {
                id = "apologize_unforgivable",
                tier = "override",
                when = { topic = "apology_unforgivable" },
                lines = {
                    "You killed one of mine. There is nothing you can say to fix that.",
                    "Save your breath. Blood like that doesn't wash off with a sorry.",
                },
            },
            {
                id = "apologize_no_grievance",
                tier = "override",
                when = { topic = "apology_no_grievance" },
                lines = {
                    "For what? We're fine.",
                    "You didn't do anything - no need to apologize.",
                },
            },
            {
                id = "apologize_mismatch",
                tier = "override",
                when = { topic = "apology_mismatch" },
                lines = {
                    "A quick sorry isn't going to cut it after what you pulled.",
                    "You think a casual my bad covers that? Think again.",
                },
            },
            {
                id = "apologize_needs_gift",
                tier = "override",
                when = { topic = "apology_needs_gift" },
                lines = {
                    "Words are cheap after that. Show me you mean it - bring a peace offering or do right by us.",
                    "I hear you, but talk alone won't square us. Prove it with actions or something useful.",
                },
            },
            {
                id = "apologize_assault",
                tier = "override",
                when = { topic = "apology_assault" },
                lines = {
                    "Alright... keep your hands and your muzzle to yourself from now on.",
                    "You hit me once - don't let there be a second time. We'll move on.",
                },
            },
            {
                id = "apologize_threat",
                tier = "override",
                when = { topic = "apology_threat" },
                lines = {
                    "Big talk gets people killed out here. Glad you cooled off - we're square.",
                    "Alright, forget the threats. Keep it civil from here on out.",
                },
            },
            {
                id = "apologize_profanity",
                tier = "override",
                when = { topic = "apology_profanity" },
                lines = {
                    "Fair enough - nerves are frayed everywhere. Watch the tone next time and we're good.",
                    "Alright, forget the mouthing off. Let's start fresh.",
                },
            },
            {
                id = "apologize_time_waster",
                tier = "override",
                when = { topic = "apology_time_waster" },
                lines = {
                    "Just don't drag me out here for nothing next time. We're square.",
                    "Alright - time is daylight out here, so mean business next time.",
                },
            },
            {
                id = "apologize_ripoff",
                tier = "override",
                when = { topic = "apology_ripoff" },
                lines = {
                    "Fair deals keep folks alive. Play it straight from here and we're fine.",
                    "Alright, we'll call that deal settled. Keep it honest next time.",
                },
            },
            {
                id = "apologize_betrayal",
                tier = "override",
                when = { topic = "apology_betrayal" },
                lines = {
                    "Trust is hard to rebuild once you crack it - don't burn me again.",
                    "Alright. You're on thin ice, but I'll hear you out.",
                },
            },
            {
                id = "apologize_feeling_guilty",
                when = { feeling = "guilty" },
                lines = {
                    "Look, I wasn't exactly clean myself - let's call it even.",
                },
            },
            {
                id = "apologize_feeling_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Easy to say sorry - prove it by how you act next.",
                },
            },
            {
                id = "apologize_unforgiving",
                when = { personalityForgiveness = "low", stance = "negative" },
                lines = {
                    "Fine. Just don't expect me to forget it.",
                    "Alright - I heard you. Doesn't erase it though.",
                },
            },
            {
                id = "apologize_radio_hostile",
                when = { channel = "radio", stance = "negative" },
                lines = {
                    "Words are cheap over a radio, but alright - let's start over.",
                    "Copy. Keep it clean this time and we'll move on.",
                },
            },
            {
                id = "apologize_radio",
                when = { channel = "radio" },
                lines = {
                    "Copy that. Forget about it - what's up?",
                    "Fair enough. Apology accepted, keep the channel clean.",
                },
            },
            {
                id = "apologize_forthcoming",
                when = { traits = { "Forthcoming" } },
                lines = {
                    "Hey, no harm done. Hard enough out here without holding grudges.",
                    "Takes guts to own it - we're square.",
                },
            },
            {
                id = "apologize_live_hostile",
                when = { stance = "negative" },
                lines = {
                    "Hmm. Watch yourself next time and maybe we'll call it even.",
                    "Alright. Let's leave it there for now.",
                },
            },
            {
                id = "apologize_default",
                tier = "fallback",
                lines = {
                    "Alright, forget about it. Let's move on.",
                    "Fair enough - we're good.",
                    "Water under the bridge.",
                },
            },
        },

        ["social.act.complain"] = {
            {
                id = "complain_radio",
                when = { channel = "radio" },
                lines = {
                    "Tell me about it. Rough out there on every frequency.",
                    "Copy that - same story everywhere we roll through.",
                },
            },
            {
                id = "complain_feeling_sad",
                when = { feeling = "sad" },
                lines = {
                    "Yeah... feels like the weight never lets up anymore.",
                },
            },
            {
                id = "complain_feeling_annoyed",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Save the whining - everybody's got it rough out here.",
                },
            },
            {
                id = "complain_injured",
                when = { injured = true },
                lines = {
                    "Yeah, tell me about it. Felt worse all week.",
                    "No kidding. Could use a quiet hour myself.",
                },
            },
            {
                id = "complain_default",
                tier = "fallback",
                lines = {
                    "Yeah, things have been rough lately.",
                    "Can't blame you for feeling that way.",
                    "Long week for all of us.",
                },
            },
        },

        ["social.act.self_reflection"] = {
            {
                id = "self_feeling_sad",
                when = { feelingFamily = "vulnerable" },
                lines = {
                    "Hey... we're all carrying mistakes we can't undo. Don't fold now.",
                },
            },
            {
                id = "self_radio",
                when = { channel = "radio" },
                lines = {
                    "Don't beat yourself up. Everybody slips up out here.",
                    "Copy - give yourself a break. Hard enough staying upright.",
                },
            },
            {
                id = "self_default",
                tier = "fallback",
                lines = {
                    "Hey, don't be too hard on yourself.",
                    "We all make mistakes out here.",
                },
            },
        },

        ["social.act.compliment"] = {
            {
                id = "compliment_radio",
                when = { channel = "radio" },
                lines = {
                    "Appreciate that. Nice to hear something decent on the band.",
                    "Heh, thanks. Makes radio watch a little easier.",
                },
            },
            {
                id = "compliment_hostile",
                when = { stance = "negative" },
                lines = {
                    "Flattery won't fix things between us.",
                    "Save it. Actions talk louder.",
                },
            },
            {
                id = "compliment_forthcoming",
                when = { traits = { "Forthcoming" } },
                lines = {
                    "Appreciate that - really means something these days.",
                    "Thanks! Always nice hearing a kind word on the road.",
                },
            },
            {
                id = "compliment_default",
                tier = "fallback",
                lines = {
                    "Thanks, I appreciate that.",
                    "That's good of you to say.",
                },
            },
        },

        ["social.act.gift"] = {
            {
                id = "gift_unforgivable",
                tier = "override",
                when = { topic = "gift_unforgivable" },
                lines = {
                    "Keep your stuff. You can't buy your way out of killing one of mine.",
                    "Get that out of my face. Nothing you hand me makes us even.",
                },
            },
            {
                id = "gift_spoiled_backfire",
                tier = "override",
                when = { topic = "gift_spoiled_backfire" },
                lines = {
                    "Are you kidding me? Trying to pawn off garbage on me?",
                    "Keep that spoiled junk to yourself - that's an insult.",
                },
            },
            {
                id = "gift_radio",
                when = { channel = "radio" },
                lines = {
                    "Can't hand things through a radio - hold onto it until we meet up.",
                    "Save it for when we cross paths face to face.",
                },
            },
            {
                id = "gift_warm",
                when = { stance = "positive" },
                lines = {
                    "Hey, you didn't have to - I really appreciate that.",
                    "Thanks! I'll make sure this goes to good use.",
                },
            },
            {
                id = "gift_default",
                tier = "fallback",
                lines = {
                    "Hey, I appreciate that.",
                    "Thanks - I'll put this to good use.",
                },
            },
        },

        ["social.act.hostile_remark"] = {
            {
                id = "hostile_feeling_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Easy - please, I'm not looking for a fight here!",
                },
            },
            {
                id = "hostile_feeling_angry",
                when = { feeling = "angry" },
                lines = {
                    "Watch who you bark at before this turns ugly.",
                },
            },
            {
                id = "hostile_radio_fed_up",
                tier = "override",
                when = { channel = "radio", fed_up = true },
                lines = {
                    "Fine. Find another channel. *click*",
                    "Enough of that. Radio off. *click*",
                },
            },
            {
                id = "hostile_radio_annoyed",
                when = { channel = "radio", annoyed = true },
                lines = {
                    "One more crack like that and I'm shutting the radio off.",
                    "Watch it - I'm this close to dropping this frequency.",
                },
            },
            {
                id = "hostile_radio",
                when = { channel = "radio" },
                lines = {
                    "Keep it civil on the band or switch off.",
                    "Take a breath and try that again.",
                },
            },
            {
                id = "hostile_live_fed_up",
                tier = "override",
                when = { channel = "in_person", fed_up = true },
                lines = {
                    "Alright, enough. I'm walking away.",
                    "We're done here. Back off.",
                },
            },
            {
                id = "hostile_live_annoyed",
                when = { channel = "in_person", annoyed = true },
                lines = {
                    "Last warning - lower your voice.",
                    "Try pushing me again and we're through.",
                },
            },
            {
                id = "hostile_default",
                tier = "fallback",
                lines = {
                    "Easy. Nobody needs that kind of attitude.",
                    "Back off with the attitude.",
                },
            },
        },

        ["social.act.insult"] = {
            {
                id = "insult_radio_fed_up",
                tier = "override",
                when = { channel = "radio", fed_up = true },
                lines = {
                    "That's it. You're done on this frequency. *click*",
                    "Enough. Don't call this band again. *click*",
                },
            },
            {
                id = "insult_radio_annoyed",
                when = { channel = "radio", annoyed = true },
                lines = {
                    "Keep running your mouth like that and I'm cutting this channel.",
                    "One more crack like that and you're off my frequency.",
                },
            },
            {
                id = "insult_radio_hostile",
                when = { channel = "radio", stance = "negative" },
                lines = {
                    "You've got nerve talking tough over a radio. Stay off my channel.",
                    "Easy to run your mouth behind a mic. Call someone who cares.",
                },
            },
            {
                id = "insult_radio_friendly",
                when = { channel = "radio", stance = "positive" },
                lines = {
                    "Whoa - what's gotten into you? Bad static or just a bad day?",
                    "Ease up. Thought we were on the same side here.",
                },
            },
            {
                id = "insult_radio",
                when = { channel = "radio" },
                lines = {
                    "Watch your mouth over the airwaves, stranger.",
                    "Easy on the frequency. You looking for help or trouble?",
                },
            },
            {
                id = "insult_live_fed_up",
                tier = "override",
                when = { channel = "in_person", fed_up = true },
                lines = {
                    "I'm done listening to you. We're through here.",
                    "Walk away. I've heard enough.",
                },
            },
            {
                id = "insult_live_annoyed",
                when = { channel = "in_person", annoyed = true },
                lines = {
                    "Try that again and this conversation is over.",
                    "Keep pushing it and you can talk to yourself.",
                    "I warned you. Drop it.",
                },
            },
            {
                id = "insult_trade_noun",
                when = { channel = "in_person", insultKind = "trade", insultForm = "noun" },
                lines = {
                    "Calling me {slot.insult_term|a}? Check your own math first.",
                    "You think I'm {slot.insult_term|a}? Take your scrap somewhere else.",
                    "If you don't like my prices, nobody's forcing you to buy.",
                    "Fair deals keep the lights on. Don't like it, walk.",
                    "Every item on this table cost blood to haul here.",
                    "Run your mouth about my terms again and the counter closes.",
                },
            },
            {
                id = "insult_kind_character_noun",
                when = { channel = "in_person", insultKind = "character", insultForm = "noun" },
                lines = {
                    "Funny you're calling me {slot.insult_term|a}. Look in a mirror.",
                    "No, you're the {slot.insult_term} here.",
                    "You don't know half of what I've been through.",
                    "Say what you want. I know where I stand.",
                    "Easy talk from someone who wasn't there.",
                    "Watch how you throw accusations around.",
                },
            },
            {
                id = "insult_kind_intelligence_noun",
                when = { channel = "in_person", insultKind = "intelligence", insultForm = "noun" },
                lines = {
                    "Takes one to know one, {slot.insult_term}.",
                    "Calling me {slot.insult_term|a}? Real clever.",
                    "Keep that sharp tongue checked.",
                    "Yeah, well, I'm still breathing, aren't I?",
                    "If that's the best you've got, save your breath.",
                    "Keep talking like that and see where it gets you.",
                },
            },
            {
                id = "insult_kind_competence_adj",
                when = { channel = "in_person", insultKind = "competence", insultForm = "adj" },
                lines = {
                    "Sure - call me {slot.insult_term} while I watch your back.",
                    "Call me {slot.insult_term} again and pull your own weight next time.",
                    "Funny - I'm the one keeping things moving out here.",
                    "You want it done better? Step up and do it yourself.",
                    "Watch your tone. I've earned my keep.",
                    "I'm not standing here to be talked down to.",
                },
            },
            {
                id = "insult_kind_phrase",
                when = { channel = "in_person", insultForm = "phrase" },
                lines = {
                    "Calling me a {slot.insult_term}? Watch yourself.",
                    "Big words from someone standing right in front of me.",
                    "Say that again and we're going to have a real problem.",
                    "Keep your mouth shut before you regret it.",
                    "I'm not taking that kind of talk.",
                },
            },
            {
                id = "insult_form_noun",
                when = { channel = "in_person", insultForm = "noun" },
                lines = {
                    "Look who's calling me {slot.insult_term|a}.",
                    "Calling me {slot.insult_term|a}?",
                    "Mind your tongue around me.",
                    "Don't start with me.",
                    "You're asking for trouble talking like that.",
                },
            },
            {
                id = "insult_form_adj",
                when = { channel = "in_person", insultForm = "adj" },
                lines = {
                    "I'm not the {slot.insult_term} one here.",
                    "Calling me {slot.insult_term}? Think again.",
                    "Quit running your mouth at me.",
                    "Say that to someone who cares.",
                    "Keep that attitude to yourself.",
                },
            },
            {
                id = "insult_live_hostile",
                when = { channel = "in_person", stance = "negative" },
                lines = {
                    "Say that again and see how far it gets you.",
                    "Keep running your mouth. See what happens.",
                },
            },
            {
                id = "insult_live_friendly",
                when = { channel = "in_person", stance = "positive" },
                lines = {
                    "Come on, I thought we were past talking like that.",
                    "What's gotten into you? That's not like you.",
                },
            },
            {
                id = "insult_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "Watch your damn mouth.",
                    "Keep that crap to yourself.",
                },
            },
            {
                id = "insult_default",
                tier = "fallback",
                lines = {
                    "Watch how you talk to me.",
                    "No need for that.",
                    "Easy. Drop the attitude.",
                },
            },
        },

        ["social.act.thank"] = {
            {
                id = "thank_feeling_proud",
                when = { feeling = "proud" },
                lines = {
                    "Glad to pull my weight - anytime.",
                },
            },
            {
                id = "thank_feeling_happy",
                when = { feelingFamily = "positive" },
                lines = {
                    "Happy to help - nice hearing manners still exist in Kentucky.",
                },
            },
            {
                id = "thank_radio",
                when = { channel = "radio" },
                lines = {
                    "Anytime. Stay safe out there.",
                    "Copy that - glad to help.",
                },
            },
            {
                id = "thank_default",
                tier = "fallback",
                lines = {
                    "No problem.",
                    "Anytime.",
                    "Don't mention it.",
                },
            },
        },

        ["social.act.threaten"] = {
            {
                id = "threaten_radio_fed_up",
                tier = "override",
                when = { channel = "radio", fed_up = true },
                lines = {
                    "Threaten me again and I'll remember your signal. Channel closed. *click*",
                },
            },
            {
                id = "threaten_radio",
                when = { channel = "radio" },
                lines = {
                    "Big talk over a radio. Watch yourself out there.",
                    "Keep threatening me and you're cut off.",
                },
            },
            {
                id = "threaten_live_fed_up",
                tier = "override",
                when = { channel = "in_person", fed_up = true },
                lines = {
                    "You just made a serious mistake. We're done talking.",
                },
            },
            {
                id = "threaten_guard",
                when = { role = "guard" },
                lines = {
                    "Think twice before making threats around me.",
                    "Try it and find out how fast that goes bad.",
                },
            },
            {
                id = "threaten_default",
                tier = "fallback",
                lines = {
                    "Careful what you say next.",
                    "Don't threaten me.",
                },
            },
        },
    },
})
