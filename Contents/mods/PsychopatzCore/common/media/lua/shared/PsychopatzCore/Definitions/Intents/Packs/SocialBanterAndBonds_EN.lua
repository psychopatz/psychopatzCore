-- Intent phrase dataset for ConvoEngine / PsychopatzCore.ConvoEngine.NLU.IntentClassifier.
-- Synced from companion_intents.json via compile_intent_dataset.py (no pre-exploded weight bloat).

local dataset = {
    packID = "core.social_banter_bonds.en",
    owner = "PsychopatzCore",
    intents = {
        {
            id = "e7b_banter_backchannel_ack",
            intent = "DISCOURSE_BACKCHANNEL",
            speechAct = "DISCOURSE_BACKCHANNEL",
            topic = "backchannel",
            subject = "BACKCHANNEL",
            examples = {
                "fair enough",
                "makes sense",
                "gotcha",
                "right on",
                "good to know",
                "i hear that",
                "sounds about right",
                "that figures",
                "true enough",
            },
        },
        {
            id = "e7b_banter_backchannel_react",
            intent = "DISCOURSE_BACKCHANNEL",
            speechAct = "DISCOURSE_BACKCHANNEL",
            topic = "backchannel",
            subject = "BACKCHANNEL",
            examples = {
                "no way",
                "for real",
                "youre kidding",
                "no kidding",
                "damn really",
                "well ill be",
            },
        },
        {
            id = "e7b_banter_about_yourself",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "about_you",
            subject = "CONVERSATION_TOPIC",
            examples = {
                "tell me about yourself",
                "tell me about your past",
                "whats your background",
                "whats your story before july",
                "how did you end up out here",
                "what did you do before all this",
            },
        },
        {
            id = "e7b_banter_campfire_watch",
            intent = "INFORM",
            speechAct = "INFORM",
            topic = "campfire",
            subject = "CAMPFIRE",
            examples = {
                "quiet night on watch tonight",
                "nothing beats a warm fire after a long haul",
                "stars look brighter with the power grid dead",
                "glad im not pulling night watch alone",
                "hot coffee sure would hit the spot right now",
            },
        },
        {
            id = "e7b_banter_nostalgia",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "backstory",
            subject = "BACKSTORY",
            examples = {
                "what do you miss most from before july",
                "miss cold beer and air conditioning",
                "whats the first thing youd eat if things went back",
                "ever think about how normal last summer felt",
                "what music did you listen to before all this",
            },
        },
        {
            id = "e7b_banter_dark_humor",
            intent = "JOKE",
            speechAct = "JOKE",
            topic = "humor",
            subject = "HUMOR",
            examples = {
                "at least we dont have to pay rent anymore",
                "beats sitting in louisville rush hour traffic",
                "no more boss yelling about monday mornings",
                "guess my dentist appointment is canceled",
                "silver lining is free parking everywhere",
            },
        },
    },
}

if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then
    PsychopatzCore.ConvoEngine.NLU.IntentClassifier.RegisterDataset("core.social_banter_bonds.en", dataset)
end

return dataset
