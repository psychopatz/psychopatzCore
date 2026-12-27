-- Emotional Social Act Pools & Feeling-Aware Extensions (PsychopatzCore).
-- Covers FLIRT, COMFORT, JOKE, BRAG, MOCK, CONFESS and enriches existing
-- social.act.* pools with canonical 12-feeling reactions (1993 Knox Country voice).
-- Pure ASCII (-), zero duplicate lines, domain-neutral.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.act.flirt"] = {
            {
                id = "flirt_radio_warm",
                when = { channel = "radio", feeling = "flirty" },
                lines = {
                    "Heh, save that smooth voice for when we're off the open band.",
                    "Careful talking like that over the air - folks might listen in.",
                },
            },
            {
                id = "flirt_reciprocated_strong",
                when = { feeling = "flirty", feelingIntensity = "strong" },
                lines = {
                    "Keep looking at me like that and I'll forget the dead are out there.",
                    "You know just how to make a rough week feel worth surviving.",
                },
            },
            {
                id = "flirt_reciprocated",
                when = { feeling = "flirty" },
                lines = {
                    "Well aren't you a charmer. Nice to hear out here.",
                    "Heh - you're not half bad yourself, you know.",
                },
            },
            {
                id = "flirt_happy",
                when = { feeling = "happy" },
                lines = {
                    "Hah, alright smooth talker - you got a smile out of me.",
                    "Flattery's still alive in Knox County, huh?",
                },
            },
            {
                id = "flirt_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Whoa, slow down. What's the angle here?",
                    "Cute line - now tell me what you actually want.",
                },
            },
            {
                id = "flirt_annoyed",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Save it. Not in the mood for sweet talk.",
                    "Yeah, no. Keep your distance and keep it practical.",
                },
            },
            {
                id = "flirt_default",
                tier = "fallback",
                lines = {
                    "Easy there - let's keep our heads on straight.",
                    "Heh, maybe after we survive the week.",
                },
            },
        },

        ["social.act.comfort"] = {
            {
                id = "comfort_radio",
                when = { channel = "radio" },
                lines = {
                    "Appreciate hearing a steady voice on the band. Really.",
                    "Thanks for checking in over the air - helps more than you know.",
                },
            },
            {
                id = "comfort_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "Thank you... needed someone to say that today.",
                    "Means a lot that you actually took a minute to care.",
                },
            },
            {
                id = "comfort_sad",
                when = { feeling = "sad" },
                lines = {
                    "Yeah... one day at a time, right? Thanks for sitting with me.",
                    "Hard to shake it off, but hearing that helps a little.",
                },
            },
            {
                id = "comfort_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "I don't need pity, alright? I'm fine.",
                    "Save the pep talk - just let me handle my own head.",
                },
            },
            {
                id = "comfort_default",
                tier = "fallback",
                lines = {
                    "Appreciate that. We'll pull through somehow.",
                    "Thanks - good to know someone still gives a damn.",
                },
            },
        },

        ["social.act.joke"] = {
            {
                id = "joke_radio",
                when = { channel = "radio", feelingFamily = "positive" },
                lines = {
                    "Hah - best thing I've heard on this frequency all week.",
                    "Needed a laugh on watch. Keep 'em coming.",
                },
            },
            {
                id = "joke_happy",
                when = { feeling = "happy" },
                lines = {
                    "Hah! Alright, that one actually caught me off guard.",
                    "Good to know somebody out here still has a sense of humor.",
                },
            },
            {
                id = "joke_annoyed",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Not really in a laughing mood right now.",
                    "Read the room - save the comedy act for later.",
                },
            },
            {
                id = "joke_vulnerable",
                when = { feelingFamily = "vulnerable" },
                lines = {
                    "Heh... weak smile's all I've got today, but thanks for trying.",
                    "Appreciated, even if my nerves are still shot.",
                },
            },
            {
                id = "joke_default",
                tier = "fallback",
                lines = {
                    "Heh, not bad. Keeps the quiet from getting too heavy.",
                    "Alright, I'll give you a chuckle for that one.",
                },
            },
        },

        ["social.act.brag"] = {
            {
                id = "brag_proud",
                when = { feeling = "proud" },
                lines = {
                    "Sounds like you earned the bragging rights - respect.",
                    "Not bad at all. Good to have capable folks around.",
                },
            },
            {
                id = "brag_annoyed",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Big talk. Let's see how long that lasts when a herd rolls in.",
                    "Yeah, yeah - everybody's a hero until the ammo runs dry.",
                },
            },
            {
                id = "brag_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Uh-huh. I'll believe it when I see it with my own eyes.",
                    "Tall story, friend - hope you can back it up.",
                },
            },
            {
                id = "brag_default",
                tier = "fallback",
                lines = {
                    "Good for you - just don't get sloppy out there.",
                    "Fair enough, sounds like you're holding your own.",
                },
            },
        },

        ["social.act.mock"] = {
            {
                id = "mock_fed_up",
                tier = "override",
                when = { fed_up = true },
                lines = {
                    "Laugh somewhere else. I'm done wasting breath on you.",
                    "That's enough out of you. Take a hike.",
                },
            },
            {
                id = "mock_angry",
                when = { feeling = "angry" },
                lines = {
                    "Think that's funny? Keep pushing and find out.",
                    "Cut the smart-aleck crap right now.",
                },
            },
            {
                id = "mock_sad",
                when = { feeling = "sad" },
                lines = {
                    "Yeah, kick someone while they're down. Real classy.",
                    "Didn't think you'd stoop to that.",
                },
            },
            {
                id = "mock_annoyed",
                when = { feeling = "annoyed" },
                lines = {
                    "Real mature. You done?",
                    "Save the cheap shots for somebody who cares.",
                },
            },
            {
                id = "mock_default",
                tier = "fallback",
                lines = {
                    "Knock it off. Nobody's laughing.",
                    "Drop the attitude, alright?",
                },
            },
        },

        ["social.act.confess"] = {
            {
                id = "confess_sad",
                when = { feeling = "sad" },
                lines = {
                    "Takes nerve to own up to that. I hear you.",
                    "Appreciate you telling me straight instead of hiding it.",
                },
            },
            {
                id = "confess_angry",
                when = { feeling = "angry" },
                lines = {
                    "You're telling me this NOW? Give me some space before I lose it.",
                    "Honesty doesn't magically fix what you broke.",
                },
            },
            {
                id = "confess_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Alright... and is that the whole truth, or just the easy half?",
                    "Thanks for coming clean, I guess - still going to take time to trust it.",
                },
            },
            {
                id = "confess_default",
                tier = "fallback",
                lines = {
                    "Fair enough. Better out in the open than festering.",
                    "Alright - glad you told me straight.",
                },
            },
        },

        -- Additive feeling-aware enrichments to existing Core social.act.* pools
        ["social.act.insult"] = {
            {
                id = "insult_feeling_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Hey, back off - I don't want trouble with you.",
                    "Alright, alright, just leave me be!",
                },
            },
            {
                id = "insult_feeling_sad",
                when = { feeling = "sad" },
                lines = {
                    "Didn't really need to hear that today...",
                    "That's cold, even for how things are now.",
                },
            },
        },

        ["social.act.threaten"] = {
            {
                id = "threaten_feeling_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Easy! Hands off the weapon - I'm not looking for a fight!",
                    "Whoa, take it easy - don't do anything crazy!",
                },
            },
            {
                id = "threaten_feeling_angry",
                when = { feeling = "angry" },
                lines = {
                    "Try it. See how fast that turns ugly for both of us.",
                    "You're barking up the wrong tree with threats like that.",
                },
            },
        },

        ["social.act.compliment"] = {
            {
                id = "compliment_feeling_flirty",
                when = { feeling = "flirty" },
                lines = {
                    "Heh, keep talking like that and I might start blushing.",
                    "Well thank you - coming from you, that actually means something.",
                },
            },
            {
                id = "compliment_feeling_proud",
                when = { feeling = "proud" },
                lines = {
                    "Appreciate it - put plenty of sweat into earning that.",
                    "Good eye. Nice when someone recognizes solid work.",
                },
            },
            {
                id = "compliment_feeling_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Uh-huh. Flattery usually costs extra around here - what do you need?",
                    "Smooth words. Still keeping my guard up though.",
                },
            },
        },

        ["social.act.gift"] = {
            {
                id = "gift_feeling_grateful_strong",
                when = { feeling = "grateful", feelingIntensity = "strong" },
                lines = {
                    "Whoa - you're really giving me this? I owe you big time.",
                    "Seriously, thank you. People like you are rare as gold right now.",
                },
            },
            {
                id = "gift_feeling_disgust",
                when = { feeling = "disgust" },
                lines = {
                    "Uh, no thanks - keep that mess to yourself.",
                    "Is this a joke? I'm not touching that.",
                },
            },
            {
                id = "gift_feeling_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Alright... what's the catch with handing this over?",
                    "Generous all of a sudden. I'll take it, but I'm not naive.",
                },
            },
        },
    },
})
