-- Social memory retention classification, decay math, and scale-safe personality modulation.
-- Pruning and consolidation live in PsychopatzSocialRetention_Store.lua.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local Retention = {}
local Internal = {}

Retention.SCENE = "SCENE"
Retention.SHORT = "SHORT"
Retention.LONG = "LONG"
Retention.ANCHOR = "ANCHOR"

Retention.MAX_ACTOR_MEMORIES = 96
Retention.MAX_MEMORIES = Retention.MAX_ACTOR_MEMORIES
Retention.MAX_SHORT_MEMORIES = 24
Retention.MAX_LONG_MEMORIES = 56
Retention.MAX_ANCHOR_MEMORIES = 16
Retention.ANCHOR_MIN_SALIENCE = 180
Retention.DEFAULT_SALIENCE = 100

Retention.REF_STRONG = "STRONG"
Retention.REF_WEAK = "WEAK"
Retention.REF_LABEL_ONLY = "LABEL_ONLY"

Retention.VALID_REF_STRENGTHS = {
    STRONG = true,
    WEAK = true,
    LABEL_ONLY = true,
}

Retention.VALID_CLASSES = {
    SCENE = true,
    SHORT = true,
    LONG = true,
    ANCHOR = true,
}

Retention.DEFAULT_DECAY = {
    SCENE = 0,
    SHORT = 1.0,
    LONG = 0.05,
    ANCHOR = 0,
}

local function clamp(value, low, high)
    value = tonumber(value) or low
    if value ~= value or value == math.huge or value == -math.huge then
        return low
    end
    return math.max(low, math.min(high, value))
end
Internal.clamp = clamp

local function isScale100(tbl)
    if type(tbl) ~= "table" then return false end
    if tbl.scale == 100 then return true end
    for _, v in pairs(tbl) do
        if type(v) == "number" and v > 1 then return true end
    end
    return false
end

local function normalizeUnitAxis(raw, scale100, fallback)
    local n = tonumber(raw)
    if n == nil then return fallback end
    if scale100 or n > 1 then n = n / 100 end
    return clamp(n, 0, 1)
end

function Retention.NormalizeClass(value, permanent)
    if type(value) == "string" then
        local upper = string.upper(value)
        if Retention.VALID_CLASSES[upper] then return upper end
    end
    if permanent == true then return Retention.ANCHOR end
    return nil
end

function Retention.NormalizeRefStrength(value, defaultValue)
    if type(value) == "string" then
        local upper = string.upper(value)
        if Retention.VALID_REF_STRENGTHS[upper] then return upper end
    end
    if type(defaultValue) == "string" then
        local upper = string.upper(defaultValue)
        if Retention.VALID_REF_STRENGTHS[upper] then return upper end
    end
    return Retention.REF_WEAK
end

function Retention.EffectiveClass(memory)
    if type(memory) ~= "table" then return Retention.LONG end
    local explicit = Retention.NormalizeClass(memory.retentionClass, memory.permanent)
    if explicit then return explicit end
    local decay = tonumber(memory.decayPerDay) or 0
    if decay >= 0.5 then return Retention.SHORT end
    return Retention.LONG
end

function Retention.NormalizeSourceMode(sourceMode, knowledgeSource)
    local raw = type(sourceMode) == "string" and string.lower(sourceMode) or nil
    if raw == "direct" or raw == "experienced" then return "direct" end
    if raw == "witnessed" or raw == "witness" then return "witnessed" end
    if raw == "hearsay" or raw == "gossip" then return "hearsay" end
    if raw == "system" or raw == "inferred" then return "system" end
    local ks = type(knowledgeSource) == "string" and string.lower(knowledgeSource) or nil
    if ks == "experienced" or ks == "direct" then return "direct" end
    if ks == "witnessed" then return "witnessed" end
    if ks == "told_by_trusted_person" or ks == "told_by_stranger"
        or ks == "community_rumor" or ks == "hearsay"
    then
        return "hearsay"
    end
    if ks == "inferred" or ks == "system" then return "system" end
    return "direct"
end

function Retention.DefaultConfidence(sourceMode, knowledgeSource)
    local ks = type(knowledgeSource) == "string" and string.lower(knowledgeSource) or ""
    if ks == "told_by_trusted_person" then return 0.75 end
    if ks == "community_rumor" then return 0.45 end
    if ks == "told_by_stranger" then return 0.55 end
    local mode = Retention.NormalizeSourceMode(sourceMode, knowledgeSource)
    if mode == "hearsay" then return 0.6 end
    return 1.0
end

function Retention.MemorySalience(memory)
    if type(memory) ~= "table" then return Retention.DEFAULT_SALIENCE end
    local s = tonumber(memory.salience)
    if s ~= nil then return math.floor(clamp(s, 0, 255)) end
    if memory.permanent == true or memory.retentionClass == Retention.ANCHOR then return 200 end
    return Retention.DEFAULT_SALIENCE
end

function Retention.CalculateMemoryStrength(memory, worldAgeHours)
    if type(memory) ~= "table" then return 0 end
    local cls = Retention.EffectiveClass(memory)
    local strength = clamp(memory.strength ~= nil and memory.strength or 1, 0, 1)
    local createdAt = tonumber(memory.createdAt) or 0
    if cls == Retention.SCENE then
        if worldAgeHours == nil or tonumber(worldAgeHours) <= createdAt then return strength end
        return 0
    end
    if cls == Retention.ANCHOR or memory.permanent == true then return strength end
    if worldAgeHours == nil then return strength end
    local decay = tonumber(memory.decayPerDay)
    if decay == nil then decay = Retention.DEFAULT_DECAY[cls] or 0.05 end
    if decay <= 0 then return strength end
    local elapsedDays = math.max(0, (tonumber(worldAgeHours) - createdAt) / 24)
    return math.max(0, strength - (decay * elapsedDays))
end

local function isActorSocialContainer(container)
    return type(container) == "table"
        and (type(container.memoryBank) == "table" or type(container.relationships) == "table")
end
Internal.isActorSocialContainer = isActorSocialContainer

local function getContainerMemories(container)
    if isActorSocialContainer(container) then return container.memoryBank or {} end
    return type(container) == "table" and container.memories or {}
end
Internal.getContainerMemories = getContainerMemories

local function setContainerMemories(container, list)
    if isActorSocialContainer(container) then container.memoryBank = list
    else container.memories = list end
end
Internal.setContainerMemories = setContainerMemories

local function resolvePromoteTarget(container, memory)
    if isActorSocialContainer(container) then
        local targetKey = memory and memory.aboutKey
        if type(targetKey) ~= "string" or type(container.relationships) ~= "table" then return nil end
        return container.relationships[targetKey]
    end
    return container
end
Internal.resolvePromoteTarget = resolvePromoteTarget

local REF_STRENGTH_RANK = { LABEL_ONLY = 1, WEAK = 2, STRONG = 3 }

local function mergeRefStrength(left, right)
    local lNorm = left ~= nil and Retention.NormalizeRefStrength(left) or nil
    local rNorm = right ~= nil and Retention.NormalizeRefStrength(right) or nil
    if not lNorm then return rNorm end
    if not rNorm then return lNorm end
    if (REF_STRENGTH_RANK[rNorm] or 0) > (REF_STRENGTH_RANK[lNorm] or 0) then return rNorm end
    return lNorm
end
Internal.mergeRefStrength = mergeRefStrength

function Retention.NextMemorySequence(container)
    local memories = getContainerMemories(container)
    local seq = math.max(
        tonumber(container and container.revision) or 0,
        tonumber(container and container.memoryBankSequence) or 0,
        #memories
    )
    for index = 1, #memories do
        seq = math.max(seq, tonumber(memories[index].eventSequence) or 0)
    end
    return math.min(2147483646, seq + 1)
end

-- Scale-safe personality modulation: accepts BOTH 0..100 Core profiles and legacy 0..1
-- float profiles cleanly, reading `materialism` (aliasing `greed`).
function Retention.ApplyPersonalityModulation(personality, event, policy)
    local app = tonumber(event and event.approvalDelta) or 0
    local resp = tonumber(event and event.respectDelta) or 0
    local fam = tonumber(event and event.familiarityDelta) or 0
    local decay = event and event.decayPerDay or (policy and policy.decayPerDay)
    local salience = event and event.salience or (policy and policy.salience)
    local enabled = (event and event.applyPersonality == true)
        or (policy and policy.personalityModulation == true)
    if not enabled or type(personality) ~= "table" then
        return {
            approvalDelta = app, respectDelta = resp, familiarityDelta = fam,
            decayPerDay = decay, salience = salience,
        }
    end
    local scale100 = isScale100(personality)
    local forgiveness = normalizeUnitAxis(personality.forgiveness, scale100, 0.5)
    local sociability = normalizeUnitAxis(personality.sociability, scale100, 0.5)
    local rawMat = personality.materialism ~= nil and personality.materialism or personality.greed
    local materialism = normalizeUnitAxis(rawMat, scale100, 0.5)
    if app < 0 then
        app = app * (1.3 - (0.6 * forgiveness))
        if decay ~= nil and tonumber(decay) > 0 then
            decay = tonumber(decay) * (0.6 + (0.8 * forgiveness))
        end
    elseif app > 0 then
        local mult = 0.8 + (0.4 * sociability)
        if type(event and event.tags) == "table" and event.tags.trade then
            mult = mult * (0.85 + (0.3 * (1 - materialism)))
        end
        app = app * mult
    end
    if fam > 0 then fam = fam * (0.8 + (0.4 * sociability)) end
    return {
        approvalDelta = app, respectDelta = resp, familiarityDelta = fam,
        decayPerDay = decay, salience = salience,
    }
end

local attachStore = require "PsychopatzCore/Actors/PsychopatzSocialRetention_Store"
if type(attachStore) == "function" then attachStore(Retention, Internal) end

return Retention
