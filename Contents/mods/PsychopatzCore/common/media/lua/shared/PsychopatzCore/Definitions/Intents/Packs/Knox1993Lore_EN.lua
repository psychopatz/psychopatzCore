-- Intent phrase dataset for ConvoEngine / PsychopatzCore.ConvoEngine.NLU.IntentClassifier.
-- Synced from companion_intents.json via compile_intent_dataset.py (no pre-exploded weight bloat).

local dataset = {
    packID = "core.knox_1993_lore.en",
    owner = "PsychopatzCore",
    intents = {
        {
            id = "e7b_lore_spiffos_gigamart",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "knox_lore",
            subject = "KNOX_LORE",
            examples = {
                "ever eat at spiffos before all this",
                "miss spiffos burgers",
                "think gigamart still has supplies",
                "was gigamart already stripped clean",
                "remember spiffos down the strip",
                "is the gigamart worth checking",
            },
        },
        {
            id = "e7b_lore_knox_landmarks",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "survival_lore",
            subject = "TOWN_HISTORY",
            examples = {
                "hear anything out of rosewood prison",
                "is rosewood prison completely overrun",
                "what happened down at march ridge",
                "anyone still holding out in valley station",
                "is crossroads mall a death trap",
                "how bad did riverside get hit",
            },
        },
        {
            id = "e7b_lore_louisville_checkpoint",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "world_event",
            subject = "WORLD_EVENT",
            examples = {
                "did the military checkpoint at louisville hold",
                "think louisville is still standing",
                "is the louisville border still sealed",
                "what happened to the army cordon",
                "did the national guard abandon the checkpoint",
            },
        },
        {
            id = "e7b_lore_life_and_living",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "knox_lore",
            subject = "KNOX_LORE",
            examples = {
                "did you catch woodcraft on life and living",
                "remember that guy on life and living tv",
                "learn anything from the cook show",
                "did exposure survival teach you anything",
                "miss watching life and living on tv",
            },
        },
        {
            id = "e7b_lore_broadcast_qa",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "broadcast",
            subject = "WORLD_EVENT",
            examples = {
                "did you hear what they just said on the tv",
                "anything new on triple n",
                "catch the automated emergency broadcast",
                "hear anything on the emergency frequency",
                "what did the radio just announce",
                "did the emergency broadcast warn about a storm",
            },
        },
        {
            id = "e7b_lore_outage_and_chopper",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "world_event",
            subject = "WORLD_EVENT",
            examples = {
                "think the power grid is ever coming back",
                "how long since the water mains died",
                "remember when that chopper hovered over town",
                "why did that helicopter lure the whole horde here",
                "think the water shutoff is permanent",
            },
        },
        {
            id = "e7b_lore_infection_rumors",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "knox_lore",
            subject = "KNOX_LORE",
            examples = {
                "think the knox virus really went airborne",
                "can you catch the knox infection from a scratch",
                "hear any rumors about a cure",
                "why didnt we get sick when everyone else turned",
                "what caused the knox event anyway",
            },
        },
    },
}

if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then
    PsychopatzCore.ConvoEngine.NLU.IntentClassifier.RegisterDataset("core.knox_1993_lore.en", dataset)
end

return dataset
