-- Intent phrase dataset for ConvoEngine / PsychopatzCore.ConvoEngine.NLU.IntentClassifier.
-- Synced from companion_intents.json via compile_intent_dataset.py (no pre-exploded weight bloat).

local dataset = {
    packID = "core.conflict_deescalation.en",
    owner = "PsychopatzCore",
    intents = {
        {
            id = "e7b_conflict_surrender_hands_up",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "HOLD_FIRE",
            topic = "safety",
            subject = "CEASEFIRE",
            examples = {
                "hands up dont shoot",
                "im unarmed dont fire",
                "i surrender hold your fire",
                "dont pull the trigger im friendly",
                "im dropping my weapon hold fire",
                "easy im not armed",
            },
        },
        {
            id = "e7b_conflict_standoff_cooldown",
            intent = "DEESCALATE",
            speechAct = "DEESCALATE",
            topic = "deescalate",
            subject = "CONFLICT_REPAIR",
            examples = {
                "lower the gun lets talk",
                "nobody needs to get hurt here",
                "put the weapon down we can talk",
                "take a breath and lower your gun",
                "lets talk this out calmly",
                "we dont have to fight over this",
                "easy now lets not do something stupid",
            },
        },
        {
            id = "e7b_conflict_truce_fresh_start",
            intent = "DEESCALATE",
            speechAct = "DEESCALATE",
            topic = "deescalate",
            subject = "CONFLICT_REPAIR",
            examples = {
                "lets call a truce",
                "can we bury the hatchet",
                "lets put this behind us",
                "i dont want bad blood between us",
                "can we start fresh",
                "lets call it even",
            },
        },
        {
            id = "e7b_conflict_peace_offering",
            intent = "OFFER",
            speechAct = "OFFER",
            action = "GIFT",
            topic = "peace_offering",
            subject = "PEACE_OFFERING",
            examples = {
                "take these supplies as a peace offering",
                "i brought you something to make peace",
                "here take this to square things between us",
                "can i offer you supplies to make up for it",
                "let me give you some gear to patch things up",
            },
        },
        {
            id = "e7b_conflict_plead_walk_away",
            intent = "DEESCALATE",
            speechAct = "DEESCALATE",
            topic = "deescalate",
            subject = "CONFLICT_REPAIR",
            examples = {
                "please dont kill me",
                "just let me walk away",
                "im backing off right now",
                "i dont want trouble just let me go",
                "im leaving you alone now",
            },
        },
        {
            id = "e7b_conflict_own_mistake",
            intent = "APOLOGIZE",
            speechAct = "APOLOGIZE",
            topic = "apology",
            subject = "CONFLICT_REPAIR",
            examples = {
                "i messed up badly earlier",
                "that was completely on me im sorry",
                "i shouldnt have snapped at you",
                "you were right and i was out of line",
                "i owe you a real apology",
            },
        },
    },
}

if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then
    PsychopatzCore.ConvoEngine.NLU.IntentClassifier.RegisterDataset("core.conflict_deescalation.en", dataset)
end

return dataset
