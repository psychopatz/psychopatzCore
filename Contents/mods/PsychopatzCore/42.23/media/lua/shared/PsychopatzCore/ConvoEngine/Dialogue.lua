-- Unified self-registering Lua dialogue registry, automated priority scorer,
-- trait/relationship/mood predicate matcher, composable chain runner,
-- bounded anti-repeat ring buffer, and active-language overlay resolver.

local Util = require "PsychopatzCore/Collections/PC_Util"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.Dialogue = PsychopatzCore.ConvoEngine.Dialogue or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local Internal = Dialogue.Internal or {}
Dialogue.Internal = Internal

Dialogue.SCHEMA_VERSION = 1
Dialogue.MAX_CLAUSES = 3
Dialogue.MAX_CHAIN_DEPTH = 2
Dialogue.MAX_HISTORY_KEYS = 256
Dialogue.RING_SIZE = 4
Dialogue.ENGLISH = "EN"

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

local ROLE_ALIASES = {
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

Dialogue._pools = Dialogue._pools or {}
Dialogue._variantIndex = Dialogue._variantIndex or {}
Dialogue._chains = Dialogue._chains or {}
Dialogue._overlays = Dialogue._overlays or {}
Dialogue._activeLang = Dialogue._activeLang or nil
Dialogue._diagnostics = Dialogue._diagnostics or { errors = {}, warnings = {} }

Dialogue._history = Dialogue._history or {}
Dialogue._historyOrder = Dialogue._historyOrder or {}
Dialogue._historyCount = Dialogue._historyCount or 0

Internal.ScratchCandidates = Internal.ScratchCandidates or {}
Internal.ScratchWeights = Internal.ScratchWeights or {}
Internal.ScratchLines = Internal.ScratchLines or {}
Internal.ScratchTraits = Internal.ScratchTraits or {}
Internal.ScratchPlayerTraits = Internal.ScratchPlayerTraits or {}
Internal.ScratchKnows = Internal.ScratchKnows or {}
Internal.ScratchClauses = Internal.ScratchClauses or {}
Internal.ScratchUsedIDs = Internal.ScratchUsedIDs or {}
Internal.ScratchEligible = Internal.ScratchEligible or {}

function Internal.ClearArray(t)
    for i = #t, 1, -1 do t[i] = nil end
end

local function clearMap(t)
    for k in pairs(t) do t[k] = nil end
end

function Internal.Trim(value)
    if value == nil then return "" end
    local text = tostring(value)
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    text = string.gsub(text, "%s+", " ")
    return text
end

local trim = Internal.Trim

function Internal.HashString(value)
    local h = 5381
    local s = tostring(value or "")
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    return h
end

function Internal.MixHash(h)
    local lo = h % 65536
    local hi = math.floor(h / 65536)
    local mixed = (lo * 40503 + hi * 25937 + 1013904223) % 2147483647
    return (mixed * 16807) % 2147483647
end

function Internal.CanonicalRole(role)
    if role == nil then return nil end
    local r = string.lower(trim(role))
    if r == "" then return nil end
    return ROLE_ALIASES[r] or r
end

function Internal.RecordDiag(kind, msg)
    local list = (kind == "error") and Dialogue._diagnostics.errors or Dialogue._diagnostics.warnings
    if #list < 128 then
        list[#list + 1] = tostring(msg)
    end
    if print and kind == "error" then
        print("[PsychopatzCore][Dialogue][ERROR] " .. tostring(msg))
    end
end

function Internal.ResolveActiveLang()
    if Dialogue._activeLang and Dialogue._activeLang ~= "" then
        return Dialogue._activeLang
    end
    local tr = rawget(_G, "Translator")
    if tr and type(tr.getLanguage) == "function" then
        local ok, langObj = pcall(tr.getLanguage)
        if ok and langObj and type(langObj.toString) == "function" then
            local okS, s = pcall(langObj.toString, langObj)
            if okS and type(s) == "string" and s ~= "" then
                return string.upper(s)
            end
        end
    end
    return Dialogue.ENGLISH
end

local resolveActiveLang = Internal.ResolveActiveLang

function Internal.PopulateSet(src, dest)
    clearMap(dest)
    if type(src) ~= "table" then return end
    for k, v in pairs(src) do
        if type(k) == "number" and type(v) == "string" then
            dest[string.lower(v)] = true
        elseif v == true and type(k) == "string" then
            dest[string.lower(k)] = true
        elseif type(v) == "table" and type(v.id) == "string" then
            dest[string.lower(v.id)] = true
        end
    end
end

local function extractLineTokens(line)
    if type(line) ~= "string" or not string.find(line, "{", 1, true) then
        return false, nil
    end
    local tokens = {}
    local seen = {}
    for key in string.gmatch(line, "{([%w_%.]+)}") do
        if not seen[key] then
            seen[key] = true
            tokens[#tokens + 1] = key
        end
    end
    return #tokens > 0, #tokens > 0 and tokens or nil
end

function Internal.CompileLines(rawLines)
    local out = {}
    if type(rawLines) == "string" then
        local hasT, toks = extractLineTokens(rawLines)
        out[1] = { text = rawLines, hasTokens = hasT, tokens = toks }
        return out
    end
    if type(rawLines) ~= "table" then return out end
    for i = 1, #rawLines do
        local entry = rawLines[i]
        if type(entry) == "string" and entry ~= "" then
            local hasT, toks = extractLineTokens(entry)
            out[#out + 1] = { text = entry, hasTokens = hasT, tokens = toks }
        end
    end
    return out
end

function Internal.RecordHistory(key, pickID)
    local ring = Dialogue._history[key]
    if not ring then
        if Dialogue._historyCount >= Dialogue.MAX_HISTORY_KEYS then
            local evict = table.remove(Dialogue._historyOrder, 1)
            if evict then
                Dialogue._history[evict] = nil
                Dialogue._historyCount = Dialogue._historyCount - 1
            end
        end
        ring = { idx = 0 }
        Dialogue._history[key] = ring
        Dialogue._historyOrder[#Dialogue._historyOrder + 1] = key
        Dialogue._historyCount = Dialogue._historyCount + 1
    end
    ring.idx = (ring.idx % Dialogue.RING_SIZE) + 1
    ring[ring.idx] = pickID
end

function Internal.InHistory(key, pickID)
    local ring = Dialogue._history[key]
    if not ring then return false end
    for i = 1, Dialogue.RING_SIZE do
        if ring[i] == pickID then return true end
    end
    return false
end

function Dialogue.ActiveLanguage()
    return resolveActiveLang()
end

function Dialogue.SetLanguage(lang)
    local nextLang = string.upper(trim(lang or Dialogue.ENGLISH))
    if nextLang == "" then nextLang = Dialogue.ENGLISH end
    local prev = Dialogue._activeLang
    if prev and prev ~= Dialogue.ENGLISH and prev ~= nextLang then
        Dialogue._overlays[prev] = nil
    end
    Dialogue._activeLang = nextLang
    return nextLang
end

function Dialogue.HasPool(poolID)
    local p = Dialogue._pools[trim(poolID)]
    return p ~= nil and #p.variants > 0
end

function Dialogue.HasChain(chainID)
    return Dialogue._chains[trim(chainID)] ~= nil
end

function Dialogue.ListPools()
    local out = {}
    for id in pairs(Dialogue._pools) do out[#out + 1] = id end
    Util.sort(out)
    return out
end

function Dialogue.ListChains()
    local out = {}
    for id in pairs(Dialogue._chains) do out[#out + 1] = id end
    Util.sort(out)
    return out
end

function Dialogue.GetStats()
    local poolCount, variantCount, chainCount = 0, 0, 0
    for _, p in pairs(Dialogue._pools) do
        poolCount = poolCount + 1
        variantCount = variantCount + #p.variants
    end
    for _ in pairs(Dialogue._chains) do chainCount = chainCount + 1 end
    return {
        pools = poolCount,
        variants = variantCount,
        chains = chainCount,
        historyKeys = Dialogue._historyCount,
        errors = #Dialogue._diagnostics.errors,
        warnings = #Dialogue._diagnostics.warnings,
    }
end

function Dialogue.ResetAntiRepeat()
    Dialogue._history = {}
    Dialogue._historyOrder = {}
    Dialogue._historyCount = 0
end

function Dialogue.BandPersonalityValue(value)
    local n = tonumber(value)
    if n == nil then return "mid" end
    if n <= 0.35 then return "low" end
    if n >= 0.65 then return "high" end
    return "mid"
end

function Dialogue.ProjectPersonalityContext(personality, outCtx)
    local ctx = type(outCtx) == "table" and outCtx or {}
    if type(personality) ~= "table" then return ctx end
    if personality.socialStyle and not ctx.socialStyle then
        ctx.socialStyle = tostring(personality.socialStyle)
    end
    ctx.personalityCompassion = Dialogue.BandPersonalityValue(personality.compassion)
    ctx.personalitySociability = Dialogue.BandPersonalityValue(personality.sociability)
    ctx.personalityForgiveness = Dialogue.BandPersonalityValue(personality.forgiveness)
    ctx.personalityBravery = Dialogue.BandPersonalityValue(personality.bravery)
    ctx.personalityMaterialism = Dialogue.BandPersonalityValue(personality.materialism)
    ctx.personalityAggression = Dialogue.BandPersonalityValue(personality.aggression)
    ctx.personalityLoyalty = Dialogue.BandPersonalityValue(personality.loyalty)
    return ctx
end

local _d = Disclosure
require "PsychopatzCore/ConvoEngine/Dialogue_Compile"
require "PsychopatzCore/ConvoEngine/Dialogue_Match"
require "PsychopatzCore/ConvoEngine/Dialogue_Select"

return Dialogue
