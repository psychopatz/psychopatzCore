-- Declarative Dialogue schema constants, known `when` keys, role aliases, and axis weights.
-- Extracted cohesive slice owned by PsychopatzCore.ConvoEngine.Dialogue (<= 175 LOC).
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.Dialogue = PsychopatzCore.ConvoEngine.Dialogue or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local Internal = Dialogue.Internal or {}
Dialogue.Internal = Internal

Dialogue.TIER_RANK = {
    fallback = 0,
    normal = 1,
    override = 2,
}

Dialogue.AXIS_WEIGHT = {
    beat = 50,
    trait = 30,
    relationship = 20,
    feeling = 18,
    role = 15,
    channel = 12,
    mood = 10,
    feelingFamily = 8,
    personality = 8,
    stance = 6,
    env = 5,
    feelingIntensity = 4,
    flag = 2,
}

Internal.RoleAliases = {
    merchant = "trader",
    merchant_trader = "trader",
    caravan_guard = "guard",
}

Internal.KnownRoles = {
    trader = true, guard = true, colonist = true, companion = true,
    survivor = true, looter = true, bandit = true, raider = true,
    settler = true, refugee = true,
    medic = true, leader = true, farmer = true, neutral = true,
    scavenger = true, builder = true, mechanic = true, cook = true,
    enforcer = true, lieutenant = true, caregiver = true, laborer = true,
}

Internal.ReservedWhenKeys = {
    traits = true, notTraits = true, playerTraits = true,
    env = true, knows = true, missing = true, requiresTokens = true,
    familiarity = true, effectiveFamiliarity = true, trust = true,
    approval = true, askCount = true,
}

Internal.RelationshipKeys = {
    relTier = true, relationshipTier = true, relBond = true,
    bondClass = true, bondKind = true, isEstranged = true,
    relationQuadrant = true, isFirstMeet = true,
    isColonist = true, isCompanion = true, sameFaction = true,
    topAnchorType = true,
    identityTrust = true, isCrossGroup = true, familiarity = true,
    effectiveFamiliarity = true, trust = true, approval = true,
}

Internal.MoodKeys = {
    mood = true, annoyance = true, annoyed = true, fed_up = true, injured = true, tired = true,
    hungry = true, activity = true, orderKind = true, inSettlement = true,
    speakerInjured = true, healthState = true, needUrgency = true, emotionUrgency = true,
}

Internal.BeatKeys = {
    combatReactionRole = true,
    commandID = true,
    commandOutcome = true,
    action = true,
    topic = true,
    downedNeed = true,
    downedVitalityPhase = true,
    downedAudience = true,
    hordePhase = true,
    milestoneStage = true,
    eventType = true,
    combatWoundType = true,
    needType = true,
    assaultKind = true,
    reasonClass = true,
    factStatus = true,
    previousTopic = true,
    projectALifeKind = true,
    projectALifeStance = true,
    projectALifeConflictDirection = true,
    companionDogSex = true,
    medicalBandageStatus = true,
}

Internal.FeelingKeys = {
    feeling = true,
    feelingFamily = true,
    feelingIntensity = true,
    secondaryFeeling = true,
    notFeeling = true,
    notFeelingFamily = true,
}

Internal.PersonalityKeys = {
    personalitySociability = true, personalityLoyalty = true,
    personalityAggression = true, personalityCompassion = true,
    personalityBravery = true, personalityMaterialism = true,
    personalityForgiveness = true,
}

Internal.ChannelKeys = {
    channel = true, channelMedium = true, signalQuality = true,
    channelSignalQuality = true,
}

Internal.StanceKeys = {
    stance = true, socialStyle = true,
}

Internal.EnvFlagKeys = {
    foggy = true, raining = true, snowing = true, wind = true, hot = true,
    cold = true, isNightOrDusk = true, indoors = true, envTopic = true, timeOfDay = true,
}

Dialogue.KnownWhenKeys = Dialogue.KnownWhenKeys or {}
for _, group in ipairs({
    Internal.ReservedWhenKeys,
    Internal.RelationshipKeys,
    Internal.MoodKeys,
    Internal.FeelingKeys,
    Internal.PersonalityKeys,
    Internal.ChannelKeys,
    Internal.StanceKeys,
    Internal.EnvFlagKeys,
}) do
    for k in pairs(group) do Dialogue.KnownWhenKeys[k] = true end
end
for _, extra in ipairs({
    "role", "archetype", "topic", "previousTopic", "action", "subject",
    "eventType", "commandID", "commandOutcome", "interjectionKind", "kind",
    "route", "reasonClass", "rejectReason", "giftDisposition", "giftVariant",
    "epistemicProvenance", "firsthand", "alreadyDisclosed", "repeated",
    "didTrade", "refused", "truthful", "voiceRegister", "verbosity", "worldEra", "patienceLevel", "hostile",
    "needType", "emotionType", "stateSitting", "stateSleeping", "stateWorking",
    "busy", "hostilityCount", "insultCount", "hasMate", "hasBondedGroupKin",
    "hasPendingRequest", "hasPlayerName", "revealName",
    "placeInSettlement", "baseEstablished", "milestoneStage", "signal", "nearbyLive",
    "combatStyle", "combatWeaponFamily", "combatWeaponNamed", "combatWoundType",
    "combatHitZone", "combatSkillBand", "combatTagTeamStomp", "combatReactionRole",
    "bandageStatus", "downedAudience", "downedNeed", "downedVitalityPhase", "hordePhase",
    "minFamiliarity", "maxFamiliarity", "minTrust", "maxTrust",
    "minApproval", "maxApproval", "minAskCount", "maxAskCount",
    "minAnnoyance", "maxAnnoyance", "minPatience", "maxPatience",
    "minStamina", "maxStamina", "notStance", "notMood", "notActivity", "notRole",
    "speakerKinRole", "bondProfile", "defenseKind", "disagreeDomain", "disagreeReason", "utilityOutcome",
}) do
    Dialogue.KnownWhenKeys[extra] = true
end

function Dialogue.RegisterKnownWhenKeys(keys)
    if type(keys) ~= "table" then return 0 end
    local added = 0
    for k, v in pairs(keys) do
        local name = (type(k) == "number" and type(v) == "string") and v
            or ((type(k) == "string" and v == true) and k or nil)
        if name and name ~= "" and not Dialogue.KnownWhenKeys[name] then
            Dialogue.KnownWhenKeys[name] = true
            added = added + 1
        end
    end
    return added
end

return Dialogue
