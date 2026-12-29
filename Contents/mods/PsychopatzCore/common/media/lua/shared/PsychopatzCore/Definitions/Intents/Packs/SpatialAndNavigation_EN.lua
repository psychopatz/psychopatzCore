-- Intent phrase dataset for ConvoEngine / PsychopatzCore.ConvoEngine.NLU.IntentClassifier.
-- Synced from companion_intents.json via compile_intent_dataset.py (no pre-exploded weight bloat).

local dataset = {
    packID = "core.spatial_navigation.en",
    owner = "PsychopatzCore",
    capabilitiesRequired = { "hoomans.companion_orders" },
    modes = { "in_person" },
    intents = {
        {
            id = "e7b_nav_follow_vertical",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "FOLLOW",
            topic = "navigation",
            subject = "SPATIAL_NAV",
            examples = {
                "head upstairs with me",
                "follow me downstairs",
                "come up to the roof with me",
                "head out the back door with me",
                "stick with me down this hallway",
                "follow me into the parking lot",
            },
        },
        {
            id = "e7b_nav_guard_chokepoint",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GUARD",
            topic = "navigation",
            subject = "SPATIAL_NAV",
            examples = {
                "watch the stairwell for walkers",
                "cover the back door",
                "guard the upstairs landing",
                "watch the hallway while i loot",
                "hold the doorway right here",
                "cover the roof access",
            },
        },
        {
            id = "e7b_nav_stay_landmark",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "STAY",
            topic = "navigation",
            subject = "SPATIAL_NAV",
            examples = {
                "stay by the truck",
                "wait out in the parking lot",
                "hold tight by the back door",
                "stay downstairs until i call",
                "wait on the porch for me",
                "stay right outside this room",
            },
        },
        {
            id = "e7b_nav_check_room",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "SCAVENGE",
            topic = "navigation",
            subject = "SPATIAL_NAV",
            examples = {
                "check upstairs",
                "check upstairs for me",
                "check downstairs",
                "check the next room",
                "check the next room for loot",
                "sweep the back room",
                "clear the upstairs bedrooms",
                "check the garage for supplies",
                "search the storage closet",
                "look through the kitchen cabinets",
            },
        },
        {
            id = "e7b_nav_stealth_move",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "STEALTH",
            topic = "navigation",
            subject = "SPATIAL_NAV",
            examples = {
                "crouch down and hug the wall",
                "keep low through the alley",
                "sneak around the back fence",
                "slip past the parking lot quietly",
                "stay quiet up the stairs",
            },
        },
        {
            id = "e7b_nav_regroup_vehicle",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "BOARD_VEHICLE",
            topic = "navigation",
            subject = "SPATIAL_NAV",
            examples = {
                "fall back to the truck now",
                "pile into the pickup",
                "everyone back to the van",
                "get back to the car lets roll",
                "hop in the back of the truck",
            },
        },
    },
}

if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then
    PsychopatzCore.ConvoEngine.NLU.IntentClassifier.RegisterDataset("core.spatial_navigation.en", dataset)
end

return dataset
