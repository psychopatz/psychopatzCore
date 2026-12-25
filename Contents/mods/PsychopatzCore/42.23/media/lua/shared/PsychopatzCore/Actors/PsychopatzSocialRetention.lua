local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"

local Retention = {}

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

function Retention.NormalizeClass(value, permanent)
    if type(value) == "string" then
        local upper = string.upper(value)
        if Retention.VALID_CLASSES[upper] then
            return upper
        end
    end
    if permanent == true then
        return Retention.ANCHOR
    end
    return nil
end

function Retention.NormalizeRefStrength(value, defaultValue)
    if type(value) == "string" then
        local upper = string.upper(value)
        if Retention.VALID_REF_STRENGTHS[upper] then
            return upper
        end
    end
    if type(defaultValue) == "string" then
        local upper = string.upper(defaultValue)
        if Retention.VALID_REF_STRENGTHS[upper] then
            return upper
        end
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
    if s ~= nil then
        return math.floor(clamp(s, 0, 255))
    end
    if memory.permanent == true or memory.retentionClass == Retention.ANCHOR then
        return 200
    end
    return Retention.DEFAULT_SALIENCE
end

function Retention.CalculateMemoryStrength(memory, worldAgeHours)
    if type(memory) ~= "table" then return 0 end
    local cls = Retention.EffectiveClass(memory)
    local strength = clamp(memory.strength ~= nil and memory.strength or 1, 0, 1)
    local createdAt = tonumber(memory.createdAt) or 0
    if cls == Retention.SCENE then
        if worldAgeHours == nil or tonumber(worldAgeHours) <= createdAt then
            return strength
        end
        return 0
    end
    if cls == Retention.ANCHOR or memory.permanent == true then
        return strength
    end
    if worldAgeHours == nil then
        return strength
    end
    local decay = tonumber(memory.decayPerDay)
    if decay == nil then
        decay = Retention.DEFAULT_DECAY[cls] or 0.05
    end
    if decay <= 0 then return strength end
    local elapsedDays = math.max(0, (tonumber(worldAgeHours) - createdAt) / 24)
    return math.max(0, strength - (decay * elapsedDays))
end

local function isActorSocialContainer(container)
    return type(container) == "table"
        and (type(container.memoryBank) == "table" or type(container.relationships) == "table")
end

local function getContainerMemories(container)
    if isActorSocialContainer(container) then
        return container.memoryBank or {}
    end
    return type(container) == "table" and container.memories or {}
end

local function setContainerMemories(container, list)
    if isActorSocialContainer(container) then
        container.memoryBank = list
    else
        container.memories = list
    end
end

local function resolvePromoteTarget(container, memory)
    if isActorSocialContainer(container) then
        local targetKey = memory and memory.aboutKey
        if type(targetKey) ~= "string" or type(container.relationships) ~= "table" then
            return nil
        end
        return container.relationships[targetKey]
    end
    return container
end

local REF_STRENGTH_RANK = {
    LABEL_ONLY = 1,
    WEAK = 2,
    STRONG = 3,
}

local function mergeRefStrength(left, right)
    local lNorm = left ~= nil and Retention.NormalizeRefStrength(left) or nil
    local rNorm = right ~= nil and Retention.NormalizeRefStrength(right) or nil
    if not lNorm then return rNorm end
    if not rNorm then return lNorm end
    if (REF_STRENGTH_RANK[rNorm] or 0) > (REF_STRENGTH_RANK[lNorm] or 0) then
        return rNorm
    end
    return lNorm
end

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
            approvalDelta = app,
            respectDelta = resp,
            familiarityDelta = fam,
            decayPerDay = decay,
            salience = salience,
        }
    end
    local forgiveness = clamp(personality.forgiveness ~= nil and personality.forgiveness or 0.5, 0, 1)
    local sociability = clamp(personality.sociability ~= nil and personality.sociability or 0.5, 0, 1)
    local greed = clamp(personality.greed ~= nil and personality.greed or 0.5, 0, 1)
    if app < 0 then
        app = app * (1.3 - (0.6 * forgiveness))
        if decay ~= nil and tonumber(decay) > 0 then
            decay = tonumber(decay) * (0.6 + (0.8 * forgiveness))
        end
    elseif app > 0 then
        local mult = 0.8 + (0.4 * sociability)
        if type(event and event.tags) == "table" and event.tags.trade then
            mult = mult * (0.85 + (0.3 * (1 - greed)))
        end
        app = app * mult
    end
    if fam > 0 then
        fam = fam * (0.8 + (0.4 * sociability))
    end
    return {
        approvalDelta = app,
        respectDelta = resp,
        familiarityDelta = fam,
        decayPerDay = decay,
        salience = salience,
    }
end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local _activeScores = {}

local function compareCombinedMemories(a, b)
    local aTime = tonumber(a.createdAt) or 0
    local bTime = tonumber(b.createdAt) or 0
    if aTime ~= bTime then return aTime < bTime end
    local aSeq = tonumber(a.eventSequence) or 0
    local bSeq = tonumber(b.eventSequence) or 0
    if aSeq ~= bSeq then return aSeq < bSeq end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function isSortedByCombined(list)
    for i = 2, #list do
        if compareCombinedMemories(list[i], list[i - 1]) then
            return false
        end
    end
    return true
end

local function computeMemoryScore(mem, worldAgeHours, precomputedStrength)
    local str = precomputedStrength
    if str == nil then
        str = Retention.CalculateMemoryStrength(mem, worldAgeHours)
    end
    return str * (Retention.MemorySalience(mem) / 100)
end

local function compareActiveMemoryRank(left, right)
    local lScore = _activeScores[left] or 0
    local rScore = _activeScores[right] or 0
    if lScore ~= rScore then return lScore < rScore end
    local lMag = math.abs(tonumber(left.approvalEffect) or 0) + math.abs(tonumber(left.respectEffect) or 0)
    local rMag = math.abs(tonumber(right.approvalEffect) or 0) + math.abs(tonumber(right.respectEffect) or 0)
    if lMag ~= rMag then return lMag < rMag end
    local lCreated = tonumber(left.createdAt) or 0
    local rCreated = tonumber(right.createdAt) or 0
    if lCreated ~= rCreated then return lCreated < rCreated end
    local lSeq = tonumber(left.eventSequence) or 0
    local rSeq = tonumber(right.eventSequence) or 0
    if lSeq ~= rSeq then return lSeq < rSeq end
    return tostring(left.id or "") < tostring(right.id or "")
end

local function findMinRankIndex(list)
    local minIdx = 1
    local minItem = list[1]
    for i = 2, #list do
        local cur = list[i]
        if compareActiveMemoryRank(cur, minItem) then
            minIdx = i
            minItem = cur
        end
    end
    return minIdx
end

local function promoteToBaseline(container, memory, worldAgeHours)
    local relationship = resolvePromoteTarget(container, memory)
    if type(relationship) ~= "table" then return end
    local str = Retention.CalculateMemoryStrength(memory, worldAgeHours)
    if str <= 0 then return end
    local appEff = (tonumber(memory.approvalEffect) or 0) * str
    local respEff = (tonumber(memory.respectEffect) or 0) * str
    if appEff ~= 0 or relationship.baselineApproval ~= nil then
        relationship.baselineApproval = clamp((tonumber(relationship.baselineApproval) or 0) + appEff, -100, 100)
    end
    if respEff ~= 0 or relationship.baselineRespect ~= nil then
        relationship.baselineRespect = clamp((tonumber(relationship.baselineRespect) or 0) + respEff, -100, 100)
    end
end

function Retention.PruneMemories(container, worldAgeHours, options)
    if type(container) ~= "table" then return 0, 0 end
    options = type(options) == "table" and options or {}
    local useBank = isActorSocialContainer(container)
    local defaultTotal = useBank and Retention.MAX_ACTOR_MEMORIES or Retention.MAX_MEMORIES
    local maxTotal = math.floor(clamp(options.maxMemories or defaultTotal, 1, Retention.MAX_ACTOR_MEMORIES))
    local maxAnchors = math.floor(clamp(options.maxAnchors or Retention.MAX_ANCHOR_MEMORIES, 1, Retention.MAX_ANCHOR_MEMORIES))
    local maxShort = math.floor(clamp(options.maxShort or Retention.MAX_SHORT_MEMORIES, 1, Retention.MAX_SHORT_MEMORIES))
    local maxLong = math.floor(clamp(options.maxLong or Retention.MAX_LONG_MEMORIES, 1, Retention.MAX_LONG_MEMORIES))
    local promote = options.promoteEvictedToBaseline ~= false
    local demoteAnchors = options.demoteOverflowAnchors ~= false

    local rawMemories = getContainerMemories(container)
    local expiredCount, evictedCount = 0, 0
    local anchors, shorts, longs = {}, {}, {}
    local dropSet = nil
    local function markDropped(mem)
        dropSet = dropSet or {}
        dropSet[mem] = true
    end

    PC_Util.clearTable(_activeScores)
    for i = 1, #rawMemories do
        local mem = rawMemories[i]
        local cls = Retention.EffectiveClass(mem)
        local str = Retention.CalculateMemoryStrength(mem, worldAgeHours)
        if cls == Retention.SCENE or (worldAgeHours ~= nil and cls ~= Retention.ANCHOR and str <= 0) then
            expiredCount = expiredCount + 1
            markDropped(mem)
        else
            _activeScores[mem] = computeMemoryScore(mem, worldAgeHours, str)
            if cls == Retention.ANCHOR then
                anchors[#anchors + 1] = mem
            elseif cls == Retention.SHORT then
                shorts[#shorts + 1] = mem
            else
                longs[#longs + 1] = mem
            end
        end
    end

    local function demoteOrEvict(item, isAnchorDemote)
        if isAnchorDemote and demoteAnchors then
            item.retentionClass = Retention.LONG
            item.permanent = false
            item.decayPerDay = Retention.DEFAULT_DECAY.LONG
            _activeScores[item] = computeMemoryScore(item, worldAgeHours)
            longs[#longs + 1] = item
        else
            markDropped(item)
            evictedCount = evictedCount + 1
            if promote then promoteToBaseline(container, item, worldAgeHours) end
        end
    end

    local function evictFromBucket(bucket, dropCount, isAnchorDemote)
        if dropCount <= 0 then return end
        if dropCount == 1 then
            demoteOrEvict(table.remove(bucket, findMinRankIndex(bucket)), isAnchorDemote)
            return
        end
        PC_Util.sort(bucket, compareActiveMemoryRank)
        local writeIdx = 0
        for idx = 1, #bucket do
            local item = bucket[idx]
            if idx <= dropCount then
                demoteOrEvict(item, isAnchorDemote)
            else
                writeIdx = writeIdx + 1
                bucket[writeIdx] = item
            end
        end
        PC_Util.clearArray(bucket, writeIdx + 1)
    end

    if #anchors > maxAnchors then evictFromBucket(anchors, #anchors - maxAnchors, true) end
    if #shorts > maxShort then evictFromBucket(shorts, #shorts - maxShort, false) end
    if #longs > maxLong then evictFromBucket(longs, #longs - maxLong, false) end

    local surviving = #anchors + #shorts + #longs
    if surviving > maxTotal then
        local nonAnchors = {}
        for i = 1, #shorts do nonAnchors[#nonAnchors + 1] = shorts[i] end
        for i = 1, #longs do nonAnchors[#nonAnchors + 1] = longs[i] end
        local needDrop = surviving - maxTotal
        local dropNonAnchor = math.min(needDrop, #nonAnchors)
        if dropNonAnchor > 0 then
            evictFromBucket(nonAnchors, dropNonAnchor, false)
        end
        local remDrop = needDrop - dropNonAnchor
        if remDrop > 0 and #anchors > 0 then
            evictFromBucket(anchors, math.min(remDrop, #anchors), false)
        end
    end

    PC_Util.clearTable(_activeScores)

    local combined
    if dropSet == nil then
        combined = rawMemories
    else
        combined = {}
        for i = 1, #rawMemories do
            local mem = rawMemories[i]
            if not dropSet[mem] then
                combined[#combined + 1] = mem
            end
        end
    end

    if not isSortedByCombined(combined) then PC_Util.sort(combined, compareCombinedMemories) end
    setContainerMemories(container, combined)
    return expiredCount, evictedCount
end

local function clampDeltaForCap(currentEffect, delta, maxCap)
    if maxCap == nil then return delta end
    local cap = math.abs(tonumber(maxCap) or 0)
    if cap <= 0 then return 0 end
    local nextTotal = clamp((tonumber(currentEffect) or 0) + delta, -cap, cap)
    return nextTotal - (tonumber(currentEffect) or 0), nextTotal
end

function Retention.ConsolidateOrInsertMemory(container, memory, options)
    if type(container) ~= "table" or type(memory) ~= "table" then
        return { status = "invalid" }
    end
    options = type(options) == "table" and options or {}
    local cls = Retention.EffectiveClass(memory)
    if cls == Retention.SCENE then
        return { status = "scene_ephemeral", memory = memory }
    end

    local useBank = isActorSocialContainer(container)
    local memories
    if useBank then
        container.memoryBank = container.memoryBank or {}
        memories = container.memoryBank
    else
        container.memories = container.memories or {}
        memories = container.memories
    end

    local consolKey = memory.consolidationKey
    if (type(consolKey) ~= "string" or consolKey == "")
        and type(memory.consolidationFamily) == "string" and memory.consolidationFamily ~= ""
    then
        consolKey = memory.consolidationFamily .. ":" .. tostring(memory.aboutKey or "")
            .. ":" .. tostring(Retention.NormalizeSourceMode(memory.sourceMode, memory.knowledgeSource))
    end
    if (type(consolKey) ~= "string" or consolKey == "")
        and (options.stackLimit ~= nil or options.stackedEffectMultiplier ~= nil)
        and type(memory.type) == "string" and memory.type ~= ""
    then
        consolKey = tostring(memory.type) .. ":" .. tostring(memory.aboutKey or "")
            .. ":" .. tostring(Retention.NormalizeSourceMode(memory.sourceMode, memory.knowledgeSource))
    end

    if type(consolKey) == "string" and consolKey ~= "" and options.consolidate ~= false then
        for idx = #memories, 1, -1 do
            local existing = memories[idx]
            if existing.consolidationKey == consolKey
                and Retention.EffectiveClass(existing) == cls
                and (not useBank or existing.aboutKey == memory.aboutKey)
            then
                if options.worldAgeHours ~= nil and cls ~= Retention.ANCHOR
                    and Retention.CalculateMemoryStrength(existing, options.worldAgeHours) <= 0
                then
                    table.remove(memories, idx)
                    break
                end
                local existingCount = tonumber(existing.count) or 1
                local stackLimit = tonumber(options.stackLimit)
                if stackLimit and stackLimit >= 1 then
                    stackLimit = math.floor(stackLimit)
                else
                    stackLimit = nil
                end
                if stackLimit and existingCount >= stackLimit then
                    local incomingAt = tonumber(memory.createdAt)
                    if incomingAt ~= nil then
                        existing.createdAt = math.max(tonumber(existing.createdAt) or incomingAt, incomingAt)
                    end
                    existing.lastEventID = memory.id
                    existing.eventSequence = Retention.NextMemorySequence(container)
                    existing.strength = math.max(tonumber(existing.strength) or 1, tonumber(memory.strength) or 1)
                    return {
                        status = "stack_capped",
                        memory = existing,
                        count = existingCount,
                        appliedApprovalDelta = 0,
                        appliedRespectDelta = 0,
                        appliedFamiliarityDelta = 0,
                    }
                end
                local appDelta = tonumber(memory.approvalEffect) or 0
                local respDelta = tonumber(memory.respectEffect) or 0
                local famDelta = tonumber(memory.familiarityEffect) or 0
                local stackMult = tonumber(options.stackedEffectMultiplier)
                if stackMult ~= nil then
                    if stackMult < 0 then stackMult = 0 end
                    if stackMult > 1 then stackMult = 1 end
                    local scale = stackMult ^ existingCount
                    appDelta = appDelta * scale
                    respDelta = respDelta * scale
                    famDelta = famDelta * scale
                end
                local nextApp, nextResp, nextFam
                appDelta, nextApp = clampDeltaForCap(existing.approvalEffect, appDelta, options.maxConsolidatedApproval)
                respDelta, nextResp = clampDeltaForCap(existing.respectEffect, respDelta, options.maxConsolidatedRespect)
                famDelta, nextFam = clampDeltaForCap(existing.familiarityEffect, famDelta, options.maxConsolidatedFamiliarity)

                existing.count = (tonumber(existing.count) or 1) + (tonumber(memory.count) or 1)
                existing.firstCreatedAt = existing.firstCreatedAt or existing.createdAt or memory.createdAt
                local incomingAt = tonumber(memory.createdAt)
                if incomingAt ~= nil then
                    existing.createdAt = math.max(tonumber(existing.createdAt) or incomingAt, incomingAt)
                end
                existing.lastEventID = memory.id
                existing.eventSequence = Retention.NextMemorySequence(container)
                existing.approvalEffect = nextApp ~= nil and nextApp or ((tonumber(existing.approvalEffect) or 0) + appDelta)
                existing.respectEffect = nextResp ~= nil and nextResp or ((tonumber(existing.respectEffect) or 0) + respDelta)
                existing.familiarityEffect = nextFam ~= nil and nextFam or ((tonumber(existing.familiarityEffect) or 0) + famDelta)
                existing.strength = math.max(tonumber(existing.strength) or 1, tonumber(memory.strength) or 1)
                existing.salience = math.max(Retention.MemorySalience(existing), Retention.MemorySalience(memory))
                existing.refStrength = mergeRefStrength(existing.refStrength, memory.refStrength)
                if type(memory.tags) == "table" then
                    existing.tags = existing.tags or {}
                    for tk, tv in pairs(memory.tags) do
                        existing.tags[tk] = Util.clone(tv)
                    end
                end
                return {
                    status = "consolidated",
                    memory = existing,
                    count = existing.count,
                    appliedApprovalDelta = appDelta,
                    appliedRespectDelta = respDelta,
                    appliedFamiliarityDelta = famDelta,
                }
            end
        end
    end

    local inserted = Util.clone(memory)
    if inserted.refStrength ~= nil then
        inserted.refStrength = Retention.NormalizeRefStrength(inserted.refStrength)
    end
    if type(consolKey) == "string" and consolKey ~= "" then
        inserted.consolidationKey = consolKey
        inserted.count = tonumber(inserted.count) or 1
        inserted.firstCreatedAt = inserted.firstCreatedAt or inserted.createdAt
    end
    inserted.eventSequence = inserted.eventSequence or Retention.NextMemorySequence(container)
    memories[#memories + 1] = inserted
    Retention.PruneMemories(container, options.worldAgeHours, options)
    return {
        status = "inserted",
        memory = inserted,
        appliedApprovalDelta = tonumber(inserted.approvalEffect) or 0,
        appliedRespectDelta = tonumber(inserted.respectEffect) or 0,
        appliedFamiliarityDelta = tonumber(inserted.familiarityEffect) or 0,
    }
end

return Retention
