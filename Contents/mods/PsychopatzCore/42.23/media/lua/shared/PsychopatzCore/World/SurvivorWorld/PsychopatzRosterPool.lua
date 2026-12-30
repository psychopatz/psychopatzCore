-- Shared multi-member archetype roster pool aggregator, organic rank stacking,
-- global rarity-weighted archetype rolling, and 6-resource run yield calculation.
-- 100% RAM-derived (0 bytes persisted), Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"

local RosterPool = {
    VERSION = 1,
    MAX_CACHE = 256,
    RESOURCE_KEYS = { "food", "water", "medical", "ammo", "materials", "weapons" },
}

local DEFAULT_WEIGHTS = {
    food = 0.25, water = 0.20, medical = 0.15, ammo = 0.15, materials = 0.15, weapons = 0.10,
}

local _cache = {}
local _cacheCount = 0

local function finite(v, fb)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fb end
    return n
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function resolveArchetypeRegistry(options)
    if type(options) == "table" and type(options.archetypeRegistry) == "table" then
        return options.archetypeRegistry
    end
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActors")
        if ok and type(loaded) == "table" then actors = loaded end
    end
    return actors and actors.Archetypes or nil
end

local function resolveActorRegistry(options)
    if type(options) == "table" and type(options.actorRegistry) == "table" then
        return options.actorRegistry
    end
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    return actors and actors.DefaultRegistry or nil
end

local function compareOrderedArchetypes(a, b)
    if a.powerWeight ~= b.powerWeight then return a.powerWeight > b.powerWeight end
    return tostring(a.id) < tostring(b.id)
end

local function compareDefByID(a, b)
    return tostring(a.id) < tostring(b.id)
end

-- Park-Miller MINSTD avalanche mix (Kahlua2-safe IEEE-754 double: max product 1.036e14 < 2^53).
local function mixSeed(seed)
    local h = (Util.hash(tostring(seed or "roster_roll")) % 2147483646) + 1
    h = (h * 48271) % 2147483647
    h = (h * 48271) % 2147483647
    h = (h * 48271) % 2147483647
    return h
end

-- Diminishing power curve for organic same-archetype stacking:
-- Rank I (1): 1.00 weight, 1.00x yield, Grade 1-2 (3 wealthy)
-- Rank II (2): 1.85 weight, 1.25x yield, Grade 1-3 (4 rare wealthy)
-- Rank III (3+): 2.50 (+0.35/extra, cap 4.0), 1.50x yield, Grade 1-4
function RosterPool.RankForCount(count)
    local n = math.max(1, math.floor(finite(count, 1)))
    if n == 1 then
        return { count = 1, rank = 1, powerWeight = 1.00, yieldMult = 1.00, maxGrade = 2, wealthyMaxGrade = 3 }
    elseif n == 2 then
        return { count = 2, rank = 2, powerWeight = 1.85, yieldMult = 1.25, maxGrade = 3, wealthyMaxGrade = 4 }
    end
    return {
        count = n, rank = 3, powerWeight = math.min(4.0, 2.50 + (n - 3) * 0.35),
        yieldMult = 1.50, maxGrade = 4, wealthyMaxGrade = 4,
    }
end

local function classifyTokenToBucket(token)
    local low = string.lower(tostring(token or ""))
    if low == "" then return nil end
    if string.find(low, "ammo", 1, true) then return "ammo" end
    if string.find(low, "fuel", 1, true) then return "materials" end
    if string.find(low, "beverage", 1, true) or string.sub(low, 1, 6) == "liquid" then return "water" end
    if string.sub(low, 1, 4) == "food" then return "food" end
    if string.sub(low, 1, 7) == "medical" or string.find(low, "firstaid", 1, true) then return "medical" end
    if string.sub(low, 1, 6) == "weapon" or string.find(low, "firearm", 1, true)
        or string.find(low, "protectivegear", 1, true)
    then
        return "weapons"
    end
    return "materials"
end

-- Derives normalized 6-resource weights from Core `resourceWeights`, falling back
-- automatically to MarketSense `dt.trade` stockPolicy categories for modder archetypes.
function RosterPool.DeriveResourceWeights(coreDef)
    local raw, total = {}, 0
    if type(coreDef) == "table" and type(coreDef.resourceWeights) == "table" then
        for i = 1, #RosterPool.RESOURCE_KEYS do
            local key = RosterPool.RESOURCE_KEYS[i]
            local w = finite(coreDef.resourceWeights[key], 0)
            if w > 0 then raw[key] = w; total = total + w end
        end
    end
    if total <= 0 and type(coreDef) == "table" and type(coreDef.extensions) == "table" then
        local ext = coreDef.extensions["dt.trade"]
        local pol = type(ext) == "table" and type(ext.stockPolicy) == "table" and ext.stockPolicy or nil
        if pol then
            local lists = { pol.categories, pol.subcategories, pol.tags }
            for l = 1, #lists do
                local arr = lists[l]
                if type(arr) == "table" then
                    local unit = (l == 1) and 2.0 or 1.0
                    for i = 1, #arr do
                        local b = classifyTokenToBucket(arr[i])
                        if b then raw[b] = (raw[b] or 0) + unit; total = total + unit end
                    end
                end
            end
        end
    end
    local out = {}
    for i = 1, #RosterPool.RESOURCE_KEYS do
        local key = RosterPool.RESOURCE_KEYS[i]
        out[key] = total > 0 and ((raw[key] or 0) / total) or DEFAULT_WEIGHTS[key]
    end
    return out
end

local function resolveMemberArchetypeList(memberActorIDs, options)
    local archIDs = {}
    local leaderArchID = options.leaderArchetypeID and string.lower(tostring(options.leaderArchetypeID)) or nil
    if type(options.memberArchetypes) == "table" and #options.memberArchetypes > 0 then
        for i = 1, #options.memberArchetypes do
            local aid = string.lower(tostring(options.memberArchetypes[i] or ""))
            if aid ~= "" then archIDs[#archIDs + 1] = aid end
        end
        return archIDs, leaderArchID or archIDs[1]
    end

    local actorReg = resolveActorRegistry(options)
    local pncReg = rawget(_G, "PNC") and PNC.Registry or nil
    local leaderActorID = options.leaderActorID and tostring(options.leaderActorID) or nil
    local list = type(memberActorIDs) == "table" and memberActorIDs or {}
    for i = 1, #list do
        local actorID = tostring(list[i] or "")
        if actorID ~= "" then
            local alive, aid = true, nil
            if actorReg and type(actorReg.Get) == "function" then
                if type(actorReg.GetLifecycleState) == "function"
                    and actorReg:GetLifecycleState(actorID) == "RETIRED"
                then
                    alive = false
                else
                    local actor = actorReg:Get(actorID)
                    if type(actor) == "table" then
                        if actor.alive == false or actor.lifecycleState == "RETIRED" then
                            alive = false
                        else
                            aid = actor.archetypeID
                                or (type(actor.identity) == "table" and actor.identity.archetypeID)
                                or (type(actor.source) == "table" and actor.source.archetypeID)
                        end
                    end
                end
            end
            if alive and (not aid or aid == "") and pncReg and type(pncReg.Get) == "function" then
                local pncRec = pncReg.Get(actorID)
                if type(pncRec) == "table" then
                    if pncRec.alive == false then alive = false else aid = pncRec.archetypeID end
                end
            end
            if alive then
                local norm = string.lower(tostring(aid or options.fallbackArchetypeID or "general"))
                if norm == "" then norm = "general" end
                archIDs[#archIDs + 1] = norm
                if not leaderArchID and (leaderActorID == nil or actorID == leaderActorID) then
                    leaderArchID = norm
                end
            end
        end
    end
    return archIDs, leaderArchID or archIDs[1]
end

function RosterPool.Resolve(memberActorIDs, options)
    options = type(options) == "table" and options or {}
    local archReg = resolveArchetypeRegistry(options)
    local archIDs, leaderArchID = resolveMemberArchetypeList(memberActorIDs, options)
    local counts, keys = {}, {}
    for i = 1, #archIDs do
        local aid = archIDs[i]
        if counts[aid] == nil then
            counts[aid] = 1
            keys[#keys + 1] = aid
        else
            counts[aid] = counts[aid] + 1
        end
    end
    PC_Util.sort(keys, PC_Util.compareStringAsc)

    local sigParts = {}
    for i = 1, #keys do sigParts[i] = keys[i] .. ":" .. tostring(counts[keys[i]]) end
    local signature = #sigParts > 0 and table.concat(sigParts, "|") or "empty"
    local regRev = archReg and tonumber(archReg.revision) or 0
    local cacheKey = signature .. "#" .. tostring(leaderArchID or "") .. "#" .. tostring(regRev)
    if _cache[cacheKey] ~= nil then return _cache[cacheKey] end

    local byArchetype, ordered = {}, {}
    local totalPower, yieldWeightSum, weightedYieldMultSum = 0, 0, 0
    local rawYield = { food = 0, water = 0, medical = 0, ammo = 0, materials = 0, weapons = 0 }

    for i = 1, #keys do
        local aid = keys[i]
        local info = RosterPool.RankForCount(counts[aid])
        local entry = {
            id = aid, count = info.count, rank = info.rank,
            powerWeight = info.powerWeight, yieldMult = info.yieldMult,
            maxGrade = info.maxGrade, wealthyMaxGrade = info.wealthyMaxGrade, share = 0,
        }
        byArchetype[aid] = entry
        ordered[#ordered + 1] = entry
        totalPower = totalPower + info.powerWeight

        local def = archReg and type(archReg.Get) == "function" and archReg:Get(aid) or nil
        local wMap = RosterPool.DeriveResourceWeights(def)
        local contrib = info.powerWeight * info.yieldMult
        yieldWeightSum = yieldWeightSum + contrib
        weightedYieldMultSum = weightedYieldMultSum + contrib
        for r = 1, #RosterPool.RESOURCE_KEYS do
            local rk = RosterPool.RESOURCE_KEYS[r]
            rawYield[rk] = rawYield[rk] + (wMap[rk] or 0) * contrib
        end
    end

    if totalPower > 0 then
        for i = 1, #ordered do ordered[i].share = ordered[i].powerWeight / totalPower end
    end
    PC_Util.sort(ordered, compareOrderedArchetypes)

    local yieldWeights = {}
    for r = 1, #RosterPool.RESOURCE_KEYS do
        local rk = RosterPool.RESOURCE_KEYS[r]
        yieldWeights[rk] = yieldWeightSum > 0 and (rawYield[rk] / yieldWeightSum) or DEFAULT_WEIGHTS[rk]
    end

    local result = {
        signature = signature,
        livingCount = #archIDs,
        leaderArchetypeID = leaderArchID,
        totalPower = totalPower,
        avgYieldMult = totalPower > 0 and (weightedYieldMultSum / totalPower) or 1.0,
        byArchetype = byArchetype,
        orderedArchetypes = ordered,
        yieldWeights = yieldWeights,
    }
    if _cacheCount >= RosterPool.MAX_CACHE then _cache, _cacheCount = {}, 0 end
    _cache[cacheKey] = result
    _cacheCount = _cacheCount + 1
    return result
end

function RosterPool.ComputeRunYield(memberActorIDs, baseUnits, effectModifiers, options)
    local pool = RosterPool.Resolve(memberActorIDs, options)
    local units = math.max(0, finite(baseUnits, 0))
    local mods = type(effectModifiers) == "table" and effectModifiers or {}
    local scavMult = clamp(finite(mods.scavengingYieldMultiplier, 1.0), 0.1, 4.0)
    local foodMod = clamp(1.0 - clamp(finite(mods.foodAvailabilityPressure, 0), -1.0, 2.0) * 0.40, 0.25, 1.80)
    local waterMod = clamp(1.0 - clamp(finite(mods.waterAvailabilityPressure, 0), -1.0, 2.0) * 0.40, 0.25, 1.80)
    local totalUnits = units * (pool.avgYieldMult or 1.0) * scavMult

    local out = {}
    for i = 1, #RosterPool.RESOURCE_KEYS do
        local rk = RosterPool.RESOURCE_KEYS[i]
        local val = totalUnits * (tonumber(pool.yieldWeights[rk]) or 0)
        if rk == "food" then val = val * foodMod elseif rk == "water" then val = val * waterMod end
        out[rk] = math.floor(val * 100 + 0.5) / 100
    end
    return out, pool
end

function RosterPool.RollArchetype(seed, options)
    options = type(options) == "table" and options or {}
    local archReg = resolveArchetypeRegistry(options)
    if not archReg or type(archReg.List) ~= "function" then return "general", nil end

    local requireExt = options.requireExtension
    local requireTag = options.tag and string.lower(tostring(options.tag)) or nil
    local excludeIDs = type(options.excludeIDs) == "table" and options.excludeIDs or nil
    local rawList = requireExt and type(archReg.ListByExtension) == "function"
        and archReg:ListByExtension(requireExt) or archReg:List()

    local eligible, totalWeight = {}, 0
    for i = 1, #(rawList or {}) do
        local def = rawList[i]
        if type(def) == "table" and def.id and def.excludeFromRandomRoll ~= true
            and not (excludeIDs and excludeIDs[def.id] == true)
        then
            local tradeExt = requireExt == "dt.trade" and type(def.extensions) == "table"
                and def.extensions["dt.trade"] or nil
            local tagOk = not requireTag
            if requireTag then
                for t = 1, #(def.tags or {}) do
                    if string.lower(tostring(def.tags[t])) == requireTag then tagOk = true; break end
                end
            end
            if not (tradeExt and tradeExt.excludeFromMerchantPool == true) and tagOk then
                local w = math.max(1, math.floor(finite(def.spawnWeight, 6) + 0.5))
                eligible[#eligible + 1] = { id = def.id, def = def, weight = w }
                totalWeight = totalWeight + w
            end
        end
    end

    if #eligible == 0 or totalWeight <= 0 then return "general", archReg:Get("general") end
    PC_Util.sort(eligible, compareDefByID)

    local ticket = mixSeed(seed) % totalWeight
    for i = 1, #eligible do
        ticket = ticket - eligible[i].weight
        if ticket < 0 then return eligible[i].id, eligible[i].def end
    end
    return eligible[1].id, eligible[1].def
end

function RosterPool.ClearCache()
    _cache, _cacheCount = {}, 0
end

return RosterPool
