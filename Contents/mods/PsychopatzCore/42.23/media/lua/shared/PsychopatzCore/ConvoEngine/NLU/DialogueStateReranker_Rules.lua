-- Pure-data safety & precedence phrase predicates for DialogueStateReranker.
-- Pure Lua 5.1 / Kahlua2-safe; zero closures, O(n) plain substring scans.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Reranker = Semantics.DialogueStateReranker or {}
Semantics.DialogueStateReranker = Reranker

local function hasAnyNeedle(text, needles)
    for i = 1, #needles do
        if string.find(text, needles[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

Reranker.TACTICAL_INTENTS = {
    HOLD_FIRE = true,
    CEASEFIRE = true,
    RETREAT = true,
    RETREAT_FLEE = true,
    TACTICAL_ASSESS = true,
    WARN_DANGER = true,
    FOLLOW = true,
    DEFEND = true,
}

Reranker.TRADE_INTENTS = {
    TRADE = true,
    TRADE_OPEN = true,
    HAGGLE = true,
    STOCK_QUERY = true,
    BUYING_POLICY = true,
}

Reranker.MEDICAL_SUBJECTS = {
    MEDICAL = true,
    WELLBEING = true,
    HEALTH = true,
    INJURY = true,
    WOUND = true,
}

local SALE_NEEDLES = {
    "for sale", "selling", "to sell", "sell me",
    "want to trade", "wanna trade", "let's trade", "lets trade",
    "got to buy", "to buy",
}

local COMBAT_TAKE_NEEDLES = {
    "take them", "take him", "take her", "take us", "take it on", "take those",
}

local NEGATE_SHOOT_NEEDLES = {
    "don't shoot", "dont shoot", "do not shoot",
    "don't fire", "dont fire", "do not fire",
    "hold your fire", "hold fire", "stop shooting",
    "stop firing", "no shooting", "cease fire", "ceasefire",
}

local WATCH_ROAD_FAREWELL_NEEDLES = {
    "watch the road", "watch the roads", "watch yourself",
    "watch your back", "watch your six",
}

local VEHICLE_BOARD_NEEDLES = {
    "get in the car", "get in the truck", "get in the van", "get in the ride",
    "get in the vehicle", "get in the jeep", "get in the pickup", "get in the suv",
    "get into the car", "get into the truck", "get into the van", "get into the ride",
    "get into the vehicle", "hop in the car", "hop in the truck", "hop in the ride",
    "hop in the van", "climb in the car", "climb in the truck", "climb in the van",
    "pile in the car", "pile in the truck", "ride shotgun",
}

local VEHICLE_EXIT_NEEDLES = {
    "get out of the car", "get out of the truck", "get out of the van",
    "get out of the ride", "get out of the vehicle", "step out of the truck",
    "step out of the car", "hop out of the car", "hop out of the truck",
}

function Reranker.IsStockQueryBlockedFromGift(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, SALE_NEEDLES)
end

function Reranker.IsBuyingPolicyBlocked(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, COMBAT_TAKE_NEEDLES)
end

function Reranker.IsNegatedFirePhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, NEGATE_SHOOT_NEEDLES)
end

function Reranker.IsWatchRoadFarewell(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, WATCH_ROAD_FAREWELL_NEEDLES)
end

function Reranker.IsVehicleBoardPhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, VEHICLE_BOARD_NEEDLES)
end

function Reranker.IsVehicleExitPhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, VEHICLE_EXIT_NEEDLES)
end

function Reranker.IsTacticalTakeQuestion(rawLower)
    if not Reranker.IsBuyingPolicyBlocked(rawLower) then return false end
    return string.find(rawLower, "can we", 1, true) ~= nil
        or string.find(rawLower, "could we", 1, true) ~= nil
        or string.find(rawLower, "should we", 1, true) ~= nil
        or string.find(rawLower, "think we", 1, true) ~= nil
        or string.find(rawLower, "or run", 1, true) ~= nil
        or string.find(rawLower, "?", 1, true) ~= nil
end

return Reranker
