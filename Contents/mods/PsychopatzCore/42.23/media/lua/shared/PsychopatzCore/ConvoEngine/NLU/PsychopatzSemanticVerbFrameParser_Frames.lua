-- PsychopatzSemanticVerbFrameParser_Frames: built-in verb frame registrations.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local VerbFrame = PsychopatzCore.ConvoEngine.NLU.VerbFrameParser

VerbFrame.RegisterVerbFrame("WAIT", {
    concepts = { "WAIT", "STAY" },
    verbs = { "stay", "staying", "wait", "waiting", "hold", "holding", "remain", "stop", "hang" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "STAY",
    spatialAction = "WAIT_AT",
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("CAMP", {
    concepts = { "CAMP" },
    verbs = { "camp", "camping", "bivouac", "encamp" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "CAMP",
    spatialAction = "CAMP",
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("MOVE", {
    concepts = { "MOVE", "GO" },
    verbs = { "go", "going", "head", "heading", "walk", "walking", "move", "moving", "run", "running" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = nil,
    spatialAction = "WAIT_AT",
    confidence = 0.84,
})

VerbFrame.RegisterVerbFrame("FOLLOW", {
    concepts = { "FOLLOW" },
    verbs = { "follow", "following", "come", "coming", "stick", "accompany" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "FOLLOW",
    spatialAction = "FOLLOW",
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("GUARD", {
    concepts = { "GUARD" },
    verbs = { "guard", "guarding", "watch", "watching", "defend", "defending", "protect", "cover" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "GUARD",
    spatialAction = "GUARD",
    objectAction = "GUARD",
    objectAsTarget = true,
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("SIT", {
    concepts = { "SIT", "REST", "STAND", "SNEAK", "SLEEP" },
    verbs = { "sit", "sitting", "rest", "resting", "stand", "standing", "crouch", "sneak", "sneaking", "sleep", "sleeping" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "POSTURE",
    spatialAction = "POSTURE",
    confidence = 0.84,
})

VerbFrame.RegisterVerbFrame("INTERACT", {
    concepts = { "OPEN", "CLOSE", "BARRICADE", "TOGGLE", "LOCK" },
    verbs = { "open", "close", "shut", "lock", "unlock", "barricade", "unbarricade", "turn", "switch", "toggle", "extinguish" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "INTERACT",
    spatialAction = "INTERACT",
    objectAsTarget = true,
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("EQUIP", {
    concepts = { "EQUIP", "WIELD", "WEAR" },
    verbs = { "equip", "wield", "wear", "arm", "holster", "unequip" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "EQUIP",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("USE_ITEM", {
    concepts = { "EAT", "DRINK", "READ", "RELOAD", "USE" },
    verbs = { "eat", "drink", "consume", "read", "smoke", "reload", "use" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "USE_ITEM",
    objectAction = "USE_ITEM",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("FETCH", {
    concepts = { "FETCH", "GET", "GRAB", "PICKUP", "LOOT", "SCAVENGE" },
    verbs = {
        "grab", "get", "fetch", "bring", "take", "pick", "pickup",
        "collect", "gather", "loot", "scavenge", "search", "ransack", "empty",
    },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "FETCH",
    objectAction = "FETCH",
    spatialAction = "FETCH",
    ditransitive = true,
    toRole = "recipient",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("EMOTE", {
    concepts = { "DANCE", "EMOTE" },
    verbs = { "dance", "wave", "salute", "clap", "cheer" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "EMOTE",
    spatialAction = "EMOTE",
    confidence = 0.84,
})

VerbFrame.RegisterVerbFrame("GIVE", {
    concepts = { "GIVE", "HAND" },
    verbs = { "give", "hand", "pass", "share", "toss", "gift", "offer" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "GIVE",
    ditransitive = true,
    toRole = "recipient",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("PUT", {
    concepts = { "STORE", "PUT" },
    verbs = { "put", "store", "stash", "place", "pack", "stow" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "STORE",
    spatialAction = "STORE",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("DROP", {
    concepts = { "DROP" },
    verbs = { "drop", "dump", "leave" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "DROP",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("HEAL", {
    concepts = { "HEAL", "BANDAGE" },
    verbs = { "heal", "bandage", "patch", "treat", "fix" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "HEAL",
    objectAction = "HEAL",
    objectAsTarget = true,
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("ATTACK", {
    concepts = { "ATTACK", "SHOOT" },
    verbs = { "attack", "attacking", "shoot", "shooting", "kill", "killing", "fight", "fighting", "engage", "fire", "firing" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "ATTACK",
    objectAction = "ATTACK",
    objectAsTarget = true,
    confidence = 0.85,
})
