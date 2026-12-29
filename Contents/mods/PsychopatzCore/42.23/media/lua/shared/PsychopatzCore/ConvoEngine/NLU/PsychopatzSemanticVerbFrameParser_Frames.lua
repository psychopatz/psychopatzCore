-- PsychopatzSemanticVerbFrameParser_Frames: concept-bound built-in verb frame registrations.
-- English verb surface forms are authored once in tools/nlp_datasets/lexicons/verb_lexemes_en.json
-- (compiled to VerbLexemesLexicon_EN.lua) and synced automatically via canonical PRED_* concepts.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local VerbFrame = PsychopatzCore.ConvoEngine.NLU.VerbFrameParser

VerbFrame.RegisterVerbFrame("WAIT", {
    concepts = { "PRED_HOLD", "WAIT", "STAY" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "STAY",
    spatialAction = "WAIT_AT",
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("CAMP", {
    concepts = { "PRED_CAMP", "CAMP" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "CAMP",
    spatialAction = "CAMP",
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("MOVE", {
    concepts = { "PRED_MOVE", "MOVE", "GO" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = nil,
    spatialAction = "MOVE_TO",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("FOLLOW", {
    concepts = { "PRED_FOLLOW", "FOLLOW" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "FOLLOW",
    spatialAction = "FOLLOW",
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("GUARD", {
    concepts = { "PRED_GUARD", "GUARD" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "GUARD",
    spatialAction = "GUARD",
    objectAction = "GUARD",
    objectAsTarget = true,
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("SIT", {
    concepts = { "PRED_POSTURE", "SIT", "REST", "STAND", "SNEAK", "SLEEP" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "POSTURE",
    spatialAction = "POSTURE",
    confidence = 0.84,
})

VerbFrame.RegisterVerbFrame("INTERACT", {
    concepts = { "PRED_WORLD_OP", "OPEN", "CLOSE", "BARRICADE", "TOGGLE", "LOCK" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "INTERACT",
    spatialAction = "INTERACT",
    objectAsTarget = true,
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("EQUIP", {
    concepts = { "PRED_EQUIP", "EQUIP", "WIELD", "WEAR" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "EQUIP",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("USE_ITEM", {
    concepts = { "PRED_USE_ITEM", "EAT", "DRINK", "READ", "RELOAD", "USE" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "USE_ITEM",
    objectAction = "USE_ITEM",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("FETCH", {
    concepts = { "PRED_TRANSFER_TAKE", "FETCH", "GET", "GRAB", "PICKUP", "LOOT", "SCAVENGE" },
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
    concepts = { "PRED_EMOTE", "DANCE", "EMOTE" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "EMOTE",
    spatialAction = "EMOTE",
    confidence = 0.84,
})

VerbFrame.RegisterVerbFrame("GIVE", {
    concepts = { "PRED_TRANSFER_GIVE", "GIVE", "HAND" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "GIVE",
    ditransitive = true,
    toRole = "recipient",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("GIFT_OFFER", {
    concepts = { "PRED_GIFT_OFFER" },
    intent = "OFFER",
    speechAct = "OFFER",
    objectAction = "GIFT",
    confidence = 0.90,
})

VerbFrame.RegisterVerbFrame("PUT", {
    concepts = { "PRED_TRANSFER_STORE", "STORE", "PUT" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "STORE",
    spatialAction = "STORE",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("DROP", {
    concepts = { "PRED_TRANSFER_DROP", "DROP" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    objectAction = "DROP",
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("HEAL", {
    concepts = { "PRED_HEAL", "HEAL", "BANDAGE" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "HEAL",
    objectAction = "HEAL",
    objectAsTarget = true,
    confidence = 0.86,
})

VerbFrame.RegisterVerbFrame("VEHICLE", {
    concepts = { "PRED_VEHICLE", "VEHICLE" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "VEHICLE",
    objectAction = "VEHICLE",
    spatialAction = "VEHICLE",
    objectAsTarget = true,
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("ATTACK", {
    concepts = { "PRED_COMBAT", "ATTACK", "SHOOT" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "ATTACK",
    objectAction = "ATTACK",
    objectAsTarget = true,
    confidence = 0.85,
})

VerbFrame.RegisterVerbFrame("CONTROL", {
    concepts = { "PRED_CONTROL", "CONTROL" },
    intent = "REQUEST",
    speechAct = "REQUEST",
    bareAction = "CONTROL",
    confidence = 0.85,
})
