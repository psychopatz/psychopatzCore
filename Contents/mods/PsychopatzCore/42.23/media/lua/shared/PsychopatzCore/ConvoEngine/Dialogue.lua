-- Unified self-registering Lua dialogue registry, automated priority scorer,
-- trait/relationship/mood predicate matcher, composable chain runner,
-- bounded anti-repeat ring buffer, and active-language overlay resolver.
--
-- Unified self-registering Dialogue engine replacing hardcoded
-- fallback prose while staying Kahlua2-safe (Lua 5.1), zero-alloc on hot
-- paths, and safe for hundreds of NPCs in Build 42 SP/MP.

local Util = require "PsychopatzCore/Collections/PC_Util"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.Dialogue = PsychopatzCore.ConvoEngine.Dialogue or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue

Dialogue.SCHEMA_VERSION = 1
Dialogue.MAX_CLAUSES = 3
Dialogue.MAX_CHAIN_DEPTH = 2
Dialogue.MAX_HISTORY_KEYS = 256
Dialogue.RING_SIZE = 4
Dialogue.ENGLISH = "EN"

-- Semantic tier ranks (rarely specified explicitly; defaults to "normal").
Dialogue.TIER_RANK = {
    fallback = 0,
    normal = 1,
    override = 2,
}

-- Automatic axis specificity weights (zero magic priority numbers for authors).
Dialogue.AXIS_WEIGHT = {
    trait = 30,
    relationship = 20,
    role = 15,
    channel = 12,
    mood = 10,
    personality = 8,
    stance = 6,
    env = 5,
    flag = 2,
}

local ROLE_ALIASES = {
    merchant = "trader",
    merchant_trader = "trader",
    caravan_guard = "guard",
}

local KNOWN_ROLES = {
    trader = true, guard = true, colonist = true, companion = true,
    survivor = true, looter = true, bandit = true, raider = true,
    settler = true, refugee = true,
    medic = true, leader = true, farmer = true, neutral = true,
    scavenger = true, builder = true, mechanic = true, cook = true,
    enforcer = true, lieutenant = true, caregiver = true, laborer = true,
}

local RESERVED_WHEN_KEYS = {
    traits = true, notTraits = true, playerTraits = true,
    env = true, knows = true, missing = true, requiresTokens = true,
    familiarity = true, effectiveFamiliarity = true, trust = true,
    approval = true, askCount = true,
}

local RELATIONSHIP_KEYS = {
    relTier = true, relationshipTier = true, relBond = true,
    bondClass = true, bondKind = true, isEstranged = true,
    relationQuadrant = true, isFirstMeet = true,
    isColonist = true, isCompanion = true, sameFaction = true,
    topAnchorType = true,
    identityTrust = true, isCrossGroup = true, familiarity = true,
    effectiveFamiliarity = true, trust = true, approval = true,
}

local MOOD_KEYS = {
    mood = true, annoyance = true, annoyed = true, fed_up = true, injured = true, tired = true,
    hungry = true, activity = true, orderKind = true, inSettlement = true,
    speakerInjured = true, healthState = true, needUrgency = true, emotionUrgency = true,
}

local PERSONALITY_KEYS = {
    personalitySociability = true, personalityLoyalty = true,
    personalityAggression = true, personalityCompassion = true,
    personalityBravery = true, personalityMaterialism = true,
    personalityForgiveness = true,
}

local CHANNEL_KEYS = {
    channel = true, channelMedium = true, signalQuality = true,
    channelSignalQuality = true,
}

local STANCE_KEYS = {
    stance = true, socialStyle = true,
}

local ENV_FLAG_KEYS = {
    foggy = true, raining = true, snowing = true, wind = true, hot = true,
    cold = true, isNightOrDusk = true, indoors = true, envTopic = true, timeOfDay = true,
}

-- Registries (additive across mods and load orders).
Dialogue._pools = Dialogue._pools or {}
Dialogue._variantIndex = Dialogue._variantIndex or {}
Dialogue._chains = Dialogue._chains or {}
Dialogue._overlays = Dialogue._overlays or {}
Dialogue._activeLang = Dialogue._activeLang or nil
Dialogue._diagnostics = Dialogue._diagnostics or { errors = {}, warnings = {} }

-- Bounded in-memory anti-repeat LRU/FIFO ring buffer (zero ModData bloat).
Dialogue._history = Dialogue._history or {}
Dialogue._historyOrder = Dialogue._historyOrder or {}
Dialogue._historyCount = Dialogue._historyCount or 0

-- Reusable module-level scratch tables (zero hot-path allocations).
local SCRATCH_CANDIDATES = {}
local SCRATCH_WEIGHTS = {}
local SCRATCH_LINES = {}
local SCRATCH_TRAITS = {}
local SCRATCH_PLAYER_TRAITS = {}
local SCRATCH_KNOWS = {}
local SCRATCH_CLAUSES = {}
local SCRATCH_USED_IDS = {}
local SCRATCH_ELIGIBLE = {}

local function clearArray(t)
    for i = #t, 1, -1 do t[i] = nil end
end

local function clearMap(t)
    for k in pairs(t) do t[k] = nil end
end

local function trim(value)
    if value == nil then return "" end
    local text = tostring(value)
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    text = string.gsub(text, "%s+", " ")
    return text
end

local function hashString(value)
    local h = 5381
    local s = tostring(value or "")
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    return h
end

local function mixHash(h)
    local lo = h % 65536
    local hi = math.floor(h / 65536)
    local mixed = (lo * 40503 + hi * 25937 + 1013904223) % 2147483647
    return (mixed * 16807) % 2147483647
end

local function canonicalRole(role)
    if role == nil then return nil end
    local r = string.lower(trim(role))
    if r == "" then return nil end
    return ROLE_ALIASES[r] or r
end

local function recordDiag(kind, msg)
    local list = (kind == "error") and Dialogue._diagnostics.errors or Dialogue._diagnostics.warnings
    if #list < 128 then
        list[#list + 1] = tostring(msg)
    end
    if print and kind == "error" then
        print("[PsychopatzCore][Dialogue][ERROR] " .. tostring(msg))
    end
end

local function resolveActiveLang()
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

local function populateSet(src, dest)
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

local function computeAutoScore(when)
    if type(when) ~= "table" then return 0, 0 end
    local score = 0
    local count = 0
    local W = Dialogue.AXIS_WEIGHT

    if type(when.traits) == "table" then
        score = score + (#when.traits * W.trait); count = count + #when.traits
    end
    if type(when.notTraits) == "table" then
        score = score + (#when.notTraits * W.trait); count = count + #when.notTraits
    end
    if type(when.playerTraits) == "table" then
        score = score + (#when.playerTraits * W.trait); count = count + #when.playerTraits
    end
    if type(when.env) == "table" then
        for _ in pairs(when.env) do
            score = score + W.env; count = count + 1
        end
    end
    if type(when.knows) == "table" then
        score = score + (#when.knows * W.flag); count = count + #when.knows
    end
    if type(when.missing) == "table" then
        score = score + (#when.missing * W.flag); count = count + #when.missing
    end
    if type(when.requiresTokens) == "table" then
        count = count + #when.requiresTokens
    end

    for k, _ in pairs(when) do
        if not RESERVED_WHEN_KEYS[k] or k == "familiarity" or k == "effectiveFamiliarity"
            or k == "trust" or k == "approval" or k == "askCount"
        then
            if k == "role" or k == "roleID" or k == "actorRole" or k == "voiceRegister" then
                score = score + W.role
            elseif RELATIONSHIP_KEYS[k] then
                score = score + W.relationship
            elseif CHANNEL_KEYS[k] then
                score = score + W.channel
            elseif MOOD_KEYS[k] then
                score = score + W.mood
            elseif PERSONALITY_KEYS[k] then
                score = score + W.personality
            elseif STANCE_KEYS[k] then
                score = score + W.stance
            elseif ENV_FLAG_KEYS[k] then
                score = score + W.env
            else
                score = score + W.flag
            end
            count = count + 1
        end
    end
    return score, count
end

local function compileLines(rawLines)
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

local function compileVariant(poolID, raw, owner)
    if type(raw) ~= "table" then
        recordDiag("error", "pool " .. poolID .. ": variant must be a table")
        return nil
    end
    local id = trim(raw.id)
    if id == "" then
        recordDiag("error", "pool " .. poolID .. ": variant missing id")
        return nil
    end
    local lines = compileLines(raw.lines or raw.text)
    if #lines == 0 then
        recordDiag("error", "pool " .. poolID .. " variant " .. id .. ": missing lines")
        return nil
    end
    local tierName = trim(raw.tier or "normal")
    local tierRank = Dialogue.TIER_RANK[tierName]
    if tierRank == nil then
        recordDiag("error", "pool " .. poolID .. " variant " .. id .. ": invalid tier '" .. tierName .. "'")
        tierRank = Dialogue.TIER_RANK.normal
        tierName = "normal"
    end

    local when = type(raw.when) == "table" and raw.when or nil
    local roles = nil
    if when then
        local r = when.role or when.roleID or when.actorRole
        if type(r) == "string" then
            local cr = canonicalRole(r)
            if cr and not KNOWN_ROLES[cr] then
                recordDiag("warning", "pool " .. poolID .. " variant " .. id .. ": unknown role '" .. cr .. "'")
            end
            if cr then roles = { cr } end
        elseif type(r) == "table" then
            roles = {}
            for i = 1, #r do
                local cr = canonicalRole(r[i])
                if cr then roles[#roles + 1] = cr end
            end
            if #roles == 0 then roles = nil end
        end
    end

    local autoScore, specificity = computeAutoScore(when)
    local lowerTraits = nil
    if when and type(when.traits) == "table" and #when.traits > 0 then
        lowerTraits = {}
        for i = 1, #when.traits do lowerTraits[i] = string.lower(tostring(when.traits[i])) end
    end
    local lowerNotTraits = nil
    if when and type(when.notTraits) == "table" and #when.notTraits > 0 then
        lowerNotTraits = {}
        for i = 1, #when.notTraits do lowerNotTraits[i] = string.lower(tostring(when.notTraits[i])) end
    end
    local lowerPlayerTraits = nil
    if when and type(when.playerTraits) == "table" and #when.playerTraits > 0 then
        lowerPlayerTraits = {}
        for i = 1, #when.playerTraits do lowerPlayerTraits[i] = string.lower(tostring(when.playerTraits[i])) end
    end

    return {
        id = id,
        poolID = poolID,
        owner = owner or "core",
        tier = tierName,
        tierRank = tierRank,
        autoScore = autoScore,
        specificity = specificity,
        weight = math.max(1, tonumber(raw.weight) or 1),
        when = when,
        roles = roles,
        lowerTraits = lowerTraits,
        lowerNotTraits = lowerNotTraits,
        lowerPlayerTraits = lowerPlayerTraits,
        lines = lines,
        facts = type(raw.facts) == "table" and raw.facts or nil,
        tags = type(raw.tags) == "table" and raw.tags or nil,
        override = raw.override == true,
    }
end

local function compareVariants(a, b)
    if a.tierRank ~= b.tierRank then return a.tierRank > b.tierRank end
    if a.autoScore ~= b.autoScore then return a.autoScore > b.autoScore end
    if a.specificity ~= b.specificity then return a.specificity > b.specificity end
    return a.id < b.id
end

local function rebuildPoolIndex(pool)
    local byRole = { ["*"] = {} }
    local all = {}
    for i = 1, #pool.variants do
        local v = pool.variants[i]
        all[#all + 1] = v
        if v.roles and #v.roles > 0 then
            for r = 1, #v.roles do
                local rk = v.roles[r]
                if not byRole[rk] then byRole[rk] = {} end
                byRole[rk][#byRole[rk] + 1] = v
            end
        else
            byRole["*"][#byRole["*"] + 1] = v
        end
    end
    Util.sort(all, compareVariants)
    for rk, list in pairs(byRole) do
        if rk ~= "*" then
            local wild = byRole["*"]
            for w = 1, #wild do list[#list + 1] = wild[w] end
        end
        Util.sort(list, compareVariants)
    end
    pool.sortedAll = all
    pool.byRole = byRole
    pool.dirty = false
end

function Dialogue.RegisterPool(poolID, variants, opts)
    poolID = trim(poolID)
    if poolID == "" or type(variants) ~= "table" then return false end
    opts = type(opts) == "table" and opts or {}
    local owner = trim(opts.owner or "core")

    local pool = Dialogue._pools[poolID]
    if not pool then
        pool = { id = poolID, variants = {}, byID = {}, sortedAll = {}, byRole = {}, dirty = true }
        Dialogue._pools[poolID] = pool
    end

    local added = 0
    for i = 1, #variants do
        local compiled = compileVariant(poolID, variants[i], owner)
        if compiled then
            local existing = Dialogue._variantIndex[compiled.id]
            if existing and not compiled.override then
                recordDiag("warning", "duplicate variant id '" .. compiled.id .. "' in pool " .. poolID .. " (skipping)")
            else
                if existing and existing.poolID == poolID and pool.byID[compiled.id] then
                    for vi = 1, #pool.variants do
                        if pool.variants[vi].id == compiled.id then
                            pool.variants[vi] = compiled
                            break
                        end
                    end
                else
                    pool.variants[#pool.variants + 1] = compiled
                end
                pool.byID[compiled.id] = compiled
                Dialogue._variantIndex[compiled.id] = compiled
                added = added + 1
            end
        end
    end
    if added > 0 then pool.dirty = true end
    return added > 0
end

local function checkChainCycle(chainID, chainDef, visiting)
    if type(chainDef) ~= "table" or type(chainDef.steps) ~= "table" then return false end
    if visiting[chainID] then return true end
    visiting[chainID] = true
    local function checkStep(step)
        if type(step) ~= "table" then return false end
        if type(step.ref) == "string" and step.ref ~= "" then
            if visiting[step.ref] then return true end
            local target = Dialogue._chains[step.ref]
            if target and checkChainCycle(step.ref, target, visiting) then return true end
        end
        if type(step.oneOf) == "table" then
            for i = 1, #step.oneOf do
                if checkStep(step.oneOf[i]) then return true end
            end
        end
        return false
    end
    for i = 1, #chainDef.steps do
        if checkStep(chainDef.steps[i]) then
            visiting[chainID] = nil
            return true
        end
    end
    visiting[chainID] = nil
    return false
end

function Dialogue.RegisterChain(chainID, chainDef)
    chainID = trim(chainID)
    if chainID == "" or type(chainDef) ~= "table" then return false end
    if checkChainCycle(chainID, chainDef, {}) then
        recordDiag("error", "chain cycle detected for '" .. chainID .. "'")
        return false
    end
    Dialogue._chains[chainID] = chainDef
    return true
end

function Dialogue.RegisterOverlay(lang, map)
    lang = string.upper(trim(lang))
    if lang == "" or type(map) ~= "table" then return false end
    -- Keep only EN + the active language in memory (ignore inactive overlays).
    local active = resolveActiveLang()
    if lang ~= Dialogue.ENGLISH and active ~= Dialogue.ENGLISH and lang ~= active then
        return false
    end
    local bucket = Dialogue._overlays[lang]
    if not bucket then
        bucket = {}
        Dialogue._overlays[lang] = bucket
    end
    for variantID, lines in pairs(map) do
        if type(variantID) == "string" then
            local compiled = compileLines(lines)
            if #compiled > 0 then
                bucket[variantID] = compiled
            end
        end
    end
    return true
end

function Dialogue.Define(pack)
    if type(pack) ~= "table" then return false end
    local owner = trim(pack.owner or "core")
    if type(pack.pools) == "table" then
        for poolID, variants in pairs(pack.pools) do
            Dialogue.RegisterPool(poolID, variants, { owner = owner })
        end
    end
    if type(pack.chains) == "table" then
        for chainID, chainDef in pairs(pack.chains) do
            Dialogue.RegisterChain(chainID, chainDef)
        end
    end
    if type(pack.overlays) == "table" then
        for lang, map in pairs(pack.overlays) do
            Dialogue.RegisterOverlay(lang, map)
        end
    end
    return true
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
    Util.sort(out, function(a, b) return a < b end)
    return out
end

function Dialogue.ListChains()
    local out = {}
    for id in pairs(Dialogue._chains) do out[#out + 1] = id end
    Util.sort(out, function(a, b) return a < b end)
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

local function recordHistory(key, pickID)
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

local function inHistory(key, pickID)
    local ring = Dialogue._history[key]
    if not ring then return false end
    for i = 1, Dialogue.RING_SIZE do
        if ring[i] == pickID then return true end
    end
    return false
end

local function matchValue(actual, expected)
    if type(expected) == "table" then
        if expected.min ~= nil or expected.max ~= nil then
            local n = tonumber(actual)
            if n == nil then return false end
            if expected.min ~= nil and n < expected.min then return false end
            if expected.max ~= nil and n > expected.max then return false end
            return true
        end
        for i = 1, #expected do
            if matchValue(actual, expected[i]) then return true end
        end
        return false
    end
    if type(expected) == "boolean" then
        if actual == nil then return false end
        return actual == expected
    end
    if type(expected) == "number" then
        return tonumber(actual) == expected
    end
    if actual == nil then return false end
    return string.lower(tostring(actual)) == string.lower(tostring(expected))
end

local function matchesRangeOrEq(actual, expected)
    return matchValue(actual, expected)
end

local function checkWhen(variant, ctx, tokens, traitSet, playerTraitSet, knowsSet)
    local when = variant.when
    if not when then return true, nil end

    local traitsList = variant.lowerTraits or when.traits
    if type(traitsList) == "table" then
        for i = 1, #traitsList do
            local tid = string.lower(tostring(traitsList[i]))
            if tid == "forthcoming" then
                if not ctx.isForthcoming and not traitSet[tid] then return false, "trait:" .. tid end
            elseif tid == "guarded" or tid == "withdrawn" then
                if not ctx.isGuarded and not traitSet[tid] then return false, "trait:" .. tid end
            elseif not traitSet[tid] then
                return false, "trait:" .. tid
            end
        end
    end
    local notTraitsList = variant.lowerNotTraits or when.notTraits
    if type(notTraitsList) == "table" then
        for i = 1, #notTraitsList do
            local tid = string.lower(tostring(notTraitsList[i]))
            if tid == "forthcoming" and ctx.isForthcoming then return false, "notTrait:" .. tid end
            if (tid == "guarded" or tid == "withdrawn") and ctx.isGuarded then return false, "notTrait:" .. tid end
            if traitSet[tid] then return false, "notTrait:" .. tid end
        end
    end
    local playerTraitsList = variant.lowerPlayerTraits or when.playerTraits
    if type(playerTraitsList) == "table" then
        for i = 1, #playerTraitsList do
            local ptid = string.lower(tostring(playerTraitsList[i]))
            if not playerTraitSet[ptid] then
                return false, "playerTrait:" .. ptid
            end
        end
    end
    if type(when.knows) == "table" then
        for i = 1, #when.knows do
            if not knowsSet[string.lower(tostring(when.knows[i]))] then
                return false, "missing_fact:" .. tostring(when.knows[i])
            end
        end
    end
    if type(when.missing) == "table" then
        for i = 1, #when.missing do
            if knowsSet[string.lower(tostring(when.missing[i]))] then
                return false, "already_known:" .. tostring(when.missing[i])
            end
        end
    end
    if type(when.requiresTokens) == "table" then
        for i = 1, #when.requiresTokens do
            local tk = when.requiresTokens[i]
            local tv = tokens and tokens[tk]
            if tv == nil or trim(tv) == "" then return false, "token:" .. tk end
        end
    end
    if type(when.env) == "table" then
        for ek, ev in pairs(when.env) do
            if not matchValue(ctx[ek], ev) then return false, "env." .. ek end
        end
    end

    for k, expected in pairs(when) do
        if k == "role" or k == "roleID" or k == "actorRole" then
            local actualRole = canonicalRole(ctx.roleID or ctx.actorRole or ctx.role)
            if type(expected) == "table" then
                local matched = false
                for i = 1, #expected do
                    if actualRole == canonicalRole(expected[i]) then matched = true; break end
                end
                if not matched then return false, "role" end
            elseif actualRole ~= canonicalRole(expected) then
                return false, "role"
            end
        elseif k == "channel" or k == "channelMedium" then
            local actualCh = ctx.channelMedium or ctx.channel or "in_person"
            if not matchValue(actualCh, expected) then return false, "channel" end
        elseif k == "signal" or k == "signalQuality" or k == "channelSignalQuality" then
            if not matchValue(ctx.signalQuality or ctx.channelSignalQuality, expected) then
                return false, "signal"
            end
        elseif k == "familiarity" then
            if not matchesRangeOrEq(ctx.effectiveFamiliarity or ctx.familiarity, expected) then
                return false, "familiarity"
            end
        elseif k == "traits" or k == "notTraits" or k == "playerTraits"
            or k == "env" or k == "knows" or k == "missing" or k == "requiresTokens"
        then
            -- handled above
        else
            if not matchesRangeOrEq(ctx[k], expected) then return false, k end
        end
    end
    return true, nil
end

function Dialogue.RenderTokens(template, tokens)
    if type(template) ~= "string" or template == "" then return "" end
    local out = string.gsub(template, "{([%w_%.]+)}", function(key)
        local val = tokens and tokens[key] or nil
        if val == nil then return "" end
        return tostring(val)
    end)
    out = trim(out)
    out = string.gsub(out, "([^%.])%.%.([^%.])", "%1.%2")
    out = string.gsub(out, "%s+([%.,!%?])", "%1")
    return out
end

function Dialogue.EnsureSentence(clause)
    clause = trim(clause)
    if clause == "" then return "" end
    local last = string.sub(clause, -1)
    if last ~= "." and last ~= "!" and last ~= "?" then
        return clause .. "."
    end
    return clause
end

function Dialogue.JoinClauses(clauses)
    local out = ""
    for i = 1, #clauses do
        local c = Dialogue.EnsureSentence(clauses[i])
        if c ~= "" then
            out = (out == "") and c or (out .. " " .. c)
        end
    end
    return out
end

function Dialogue.ResolveStance(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local explicit = type(ctx.stance) == "string" and string.lower(ctx.stance) or nil
    if explicit == "positive" or explicit == "neutral" or explicit == "negative" then
        return explicit
    end
    local style = string.lower(tostring(ctx.socialStyle or ""))
    if style == "warm" or style == "friendly" or style == "protective" then return "positive" end
    if style == "hostile" or style == "guarded" or style == "withdrawn" or style == "cautious" then
        return "negative"
    end
    local rel = type(ctx.relationship) == "table" and ctx.relationship or nil
    local relTier = string.lower(tostring(ctx.relationshipTier or ctx.relTier or ""))
    if relTier == "friendly" or relTier == "trusted" or relTier == "ally" then return "positive" end
    if relTier == "hostile" or relTier == "wary" then return "negative" end
    local trust = tonumber(ctx.trust or (rel and rel.trust)) or 0
    local approval = tonumber(ctx.approval or (rel and rel.approval)) or 0
    local fam = tonumber(ctx.effectiveFamiliarity or ctx.familiarity or (rel and rel.familiarity)) or 0
    if trust <= -10 or approval <= -15 then return "negative" end
    if trust >= 20 or approval >= 20 or fam >= 35 then return "positive" end
    if ctx.personalityAggression == "high" and fam < 25 then return "negative" end
    if ctx.personalitySociability == "high" and fam >= 10 then return "positive" end
    return "neutral"
end

function Dialogue.PickEnvHookTopic(ctx)
    if type(ctx) ~= "table" then return nil end
    if ctx.injured == true then return "injured" end
    if ctx.foggy == true then return "fog" end
    if ctx.raining == true then return "rain" end
    if ctx.snowing == true then return "snow" end
    if ctx.wind == true then return "wind" end
    if ctx.cold == true then return "cold" end
    if ctx.hot == true then return "hot" end
    if ctx.isNightOrDusk == true then return "night" end
    if ctx.tired == true then return "tired" end
    return nil
end

local function normalizeContext(rawCtx, outCtx)
    local ctx = outCtx or {}
    if type(rawCtx) == "table" then
        for k, v in pairs(rawCtx) do ctx[k] = v end
    end
    local eff, delta, hasForth, hasGuard = Disclosure.EffectiveFamiliarity(ctx.familiarity, ctx.traits)
    ctx.familiarity = tonumber(ctx.familiarity) or 0
    ctx.effectiveFamiliarity = eff
    ctx.disclosureDelta = delta
    ctx.isForthcoming = hasForth
    ctx.isGuarded = hasGuard
    ctx.stance = Dialogue.ResolveStance(ctx)
    ctx.channelMedium = ctx.channelMedium or ctx.channel or "in_person"
    ctx.turnIndex = tonumber(ctx.turnIndex) or 0
    ctx.envTopic = Dialogue.PickEnvHookTopic(ctx)
    ctx.hasEnvHook = ctx.envTopic ~= nil
    if ctx.timeOfDay == nil then
        local hr = tonumber(ctx.hour or ctx.worldHour)
        if hr ~= nil then
            if hr >= 5 and hr < 6.5 then ctx.timeOfDay = "dawn"
            elseif hr >= 6.5 and hr < 12 then ctx.timeOfDay = "morning"
            elseif hr >= 12 and hr < 18 then ctx.timeOfDay = "afternoon"
            elseif hr >= 18 and hr < 21 then ctx.timeOfDay = "dusk"
            else ctx.timeOfDay = "night"
            end
        end
    end
    if ctx.annoyed == nil and ctx.npcAnnoyed ~= nil then ctx.annoyed = ctx.npcAnnoyed end
    if ctx.fed_up == nil and ctx.npcFedUp ~= nil then ctx.fed_up = ctx.npcFedUp end
    if ctx.combatStyle == nil then
        if ctx.combatReactionStyle ~= nil then ctx.combatStyle = ctx.combatReactionStyle
        elseif ctx.speakerStyle ~= nil then ctx.combatStyle = ctx.speakerStyle end
    end
    if ctx.voiceRegister == nil and ctx.actorVoiceRegister ~= nil then ctx.voiceRegister = ctx.actorVoiceRegister end
    if ctx.role == nil and ctx.actorRole ~= nil then ctx.role = ctx.actorRole end
    if ctx.mood == nil then
        if ctx.moodPanicked == true then ctx.mood = "panicked"
        elseif ctx.moodInPain == true then ctx.mood = "in_pain"
        elseif ctx.moodStressed == true then ctx.mood = "stressed"
        elseif ctx.moodTired == true then ctx.mood = "tired"
        elseif ctx.moodUnhappy == true then ctx.mood = "unhappy"
        elseif ctx.moodBored == true then ctx.mood = "bored"
        elseif ctx.moodCheerful == true then ctx.mood = "cheerful"
        end
    end
    return ctx
end

local function getVariantLines(variant)
    local lang = resolveActiveLang()
    if lang ~= Dialogue.ENGLISH then
        local ov = Dialogue._overlays[lang]
        if ov and ov[variant.id] then return ov[variant.id] end
    end
    return variant.lines
end

local function lineTokensPresent(lineObj, tokens)
    if not lineObj.hasTokens or not lineObj.tokens then return true end
    for i = 1, #lineObj.tokens do
        local v = tokens and tokens[lineObj.tokens[i]]
        if v == nil or trim(v) == "" then return false end
    end
    return true
end

local function pickWeightedCandidate(candidates, weights, salt)
    local total = 0
    for i = 1, #weights do total = total + weights[i] end
    if total <= 0 then return candidates[1] end
    local roll = (mixHash(hashString(salt)) % total) + 1
    local acc = 0
    for i = 1, #candidates do
        acc = acc + weights[i]
        if roll <= acc then return candidates[i] end
    end
    return candidates[#candidates]
end

local function selectFromPool(poolID, ctx, tokens, salt, traitSet, playerTraitSet, knowsSet)
    local pool = Dialogue._pools[poolID]
    if not pool or #pool.variants == 0 then return nil, nil, nil end
    if pool.dirty then rebuildPoolIndex(pool) end

    local role = canonicalRole(ctx.roleID or ctx.actorRole or ctx.role)
    local bucket = (role and pool.byRole[role]) or pool.byRole["*"] or pool.sortedAll

    clearArray(SCRATCH_CANDIDATES)
    clearArray(SCRATCH_WEIGHTS)
    local bestTier = -1
    local bestScore = -1
    for i = 1, #bucket do
        local v = bucket[i]
        -- Early-out: sorted descending by (tierRank, autoScore).
        if bestTier ~= -1 and (v.tierRank < bestTier or (v.tierRank == bestTier and v.autoScore < bestScore)) then
            break
        end
        local matched = checkWhen(v, ctx, tokens, traitSet, playerTraitSet, knowsSet)
        if matched then
            if bestTier == -1 then
                bestTier = v.tierRank
                bestScore = v.autoScore
            end
            SCRATCH_CANDIDATES[#SCRATCH_CANDIDATES + 1] = v
            SCRATCH_WEIGHTS[#SCRATCH_WEIGHTS + 1] = v.weight
        end
    end

    if #SCRATCH_CANDIDATES == 0 then return nil, nil, nil end

    local actorKey = tostring(ctx.actorID or ctx.npcID or "npc")
    local histKey = actorKey .. "|" .. poolID

    -- Filter out recently spoken variants when multiple candidates tie.
    local chosen = nil
    if #SCRATCH_CANDIDATES > 1 then
        clearArray(SCRATCH_ELIGIBLE)
        local freshWeights = {}
        for i = 1, #SCRATCH_CANDIDATES do
            if not inHistory(histKey, SCRATCH_CANDIDATES[i].id) then
                SCRATCH_ELIGIBLE[#SCRATCH_ELIGIBLE + 1] = SCRATCH_CANDIDATES[i]
                freshWeights[#freshWeights + 1] = SCRATCH_WEIGHTS[i]
            end
        end
        if #SCRATCH_ELIGIBLE > 0 then
            chosen = pickWeightedCandidate(SCRATCH_ELIGIBLE, freshWeights, salt)
        end
    end
    if not chosen then
        chosen = pickWeightedCandidate(SCRATCH_CANDIDATES, SCRATCH_WEIGHTS, salt)
    end
    if not chosen then return nil, nil, nil end

    local lines = getVariantLines(chosen)
    clearArray(SCRATCH_LINES)
    for i = 1, #lines do
        if lineTokensPresent(lines[i], tokens) then
            SCRATCH_LINES[#SCRATCH_LINES + 1] = lines[i]
        end
    end
    local pickedLineObj = nil
    if #SCRATCH_LINES > 0 then
        local startIdx = (mixHash(hashString("ln:" .. tostring(salt))) % #SCRATCH_LINES) + 1
        pickedLineObj = SCRATCH_LINES[startIdx]
        if #SCRATCH_LINES > 1 and inHistory(histKey .. ":ln", chosen.id .. ":" .. tostring(startIdx)) then
            startIdx = (startIdx % #SCRATCH_LINES) + 1
            pickedLineObj = SCRATCH_LINES[startIdx]
        end
        recordHistory(histKey .. ":ln", chosen.id .. ":" .. tostring(startIdx))
    else
        pickedLineObj = lines[1]
    end
    recordHistory(histKey, chosen.id)

    local text = pickedLineObj.hasTokens
        and Dialogue.RenderTokens(pickedLineObj.text, tokens)
        or pickedLineObj.text
    return text, chosen.id, chosen
end

function Dialogue.Select(poolID, rawCtx, tokens, salt)
    local ctx = normalizeContext(rawCtx)
    populateSet(ctx.traits, SCRATCH_TRAITS)
    populateSet(ctx.playerTraits, SCRATCH_PLAYER_TRAITS)
    populateSet(ctx.knows, SCRATCH_KNOWS)
    local useTokens = tokens or ctx.tokens
    local seed = tostring(salt or (tostring(ctx.actorID or "npc") .. ":" .. poolID .. ":t" .. tostring(ctx.turnIndex)))
    return selectFromPool(poolID, ctx, useTokens, seed, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS)
end

local function shouldEmit(seed, salt, chance)
    if type(chance) ~= "number" then return true end
    if chance <= 0 then return false end
    if chance >= 100 then return true end
    return (mixHash(hashString(tostring(salt) .. ":" .. tostring(seed))) % 100) < chance
end

function Dialogue.Compose(chainID, rawCtx, depth)
    depth = tonumber(depth) or 0
    if depth > Dialogue.MAX_CHAIN_DEPTH then
        return { reply = "", chainID = chainID, disclosedFacts = {}, usedClauseIDs = {} }
    end
    local chain = Dialogue._chains[trim(chainID)]
    if not chain then
        return nil, "chain_not_found"
    end

    local ctx = (depth == 0) and normalizeContext(rawCtx) or rawCtx
    if type(chain.prepare) == "function" then
        ctx = chain.prepare(ctx) or ctx
    end
    if depth == 0 then
        populateSet(ctx.traits, SCRATCH_TRAITS)
        populateSet(ctx.playerTraits, SCRATCH_PLAYER_TRAITS)
        populateSet(ctx.knows, SCRATCH_KNOWS)
    end
    local tokens = (type(chain.buildTokens) == "function" and chain.buildTokens(ctx)) or ctx.tokens
    local maxClauses = math.min(Dialogue.MAX_CLAUSES, tonumber(chain.maxClauses) or Dialogue.MAX_CLAUSES)
    local baseSeed = tostring(ctx.seed or ctx.actorID or "npc") .. ":" .. tostring(chainID) .. ":t" .. tostring(ctx.turnIndex)

    local clauses = (depth == 0) and SCRATCH_CLAUSES or {}
    local usedIDs = (depth == 0) and SCRATCH_USED_IDS or {}
    if depth == 0 then
        clearArray(clauses)
        clearArray(usedIDs)
    end
    local disclosedFacts = {}
    local emittedStepIDs = {}
    local teammateRef = nil
    local regionDisclosed = false
    local envHookUsed = nil

    local function evalStep(step, saltPrefix)
        if #clauses >= maxClauses or type(step) ~= "table" then return false end
        if step.requires and not ctx[step.requires] then return false end
        if step.after and not emittedStepIDs[step.after] then return false end
        if step.unlessEmitted and disclosedFacts[step.unlessEmitted] then return false end
        if step.when then
            local ok = checkWhen({ when = step.when }, ctx, tokens, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS)
            if not ok then return false end
        end
        local chance = step.chance
        if type(chance) == "function" then chance = chance(ctx) end
        if chance ~= nil and not shouldEmit(baseSeed, saltPrefix, chance) then return false end

        if type(step.ref) == "string" and step.ref ~= "" then
            local sub = Dialogue.Compose(step.ref, ctx, depth + 1)
            if sub and type(sub.reply) == "string" and sub.reply ~= "" then
                clauses[#clauses + 1] = sub.reply
                for _, cid in ipairs(sub.usedClauseIDs or {}) do usedIDs[#usedIDs + 1] = cid end
                for fk, fv in pairs(sub.disclosedFacts or {}) do
                    if fv then disclosedFacts[fk] = true end
                end
                if sub.teammateRef then teammateRef = sub.teammateRef end
                if sub.regionDisclosed then regionDisclosed = true end
                if sub.envHookUsed then envHookUsed = sub.envHookUsed end
                if step.id then emittedStepIDs[step.id] = true end
                return true
            end
            return false
        end

        if type(step.oneOf) == "table" then
            local elig = {}
            for i = 1, #step.oneOf do
                local opt = step.oneOf[i]
                if type(opt) == "table"
                    and (not opt.requires or ctx[opt.requires])
                    and (not opt.unlessEmitted or not disclosedFacts[opt.unlessEmitted])
                    and (not opt.when or checkWhen({ when = opt.when }, ctx, tokens, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS))
                then
                    elig[#elig + 1] = opt
                end
            end
            if #elig == 0 then return false end
            local idx = (mixHash(hashString(baseSeed .. ":" .. saltPrefix)) % #elig) + 1
            local ok = evalStep(elig[idx], saltPrefix .. ":opt")
            if ok and step.id then emittedStepIDs[step.id] = true end
            return ok
        end

        if type(step.pool) == "string" and step.pool ~= "" then
            local text, vid, vObj = selectFromPool(
                step.pool, ctx, tokens, baseSeed .. ":" .. saltPrefix,
                SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS
            )
            if text and text ~= "" then
                clauses[#clauses + 1] = text
                if vid then usedIDs[#usedIDs + 1] = vid end
                if vObj and vObj.facts then
                    for fi = 1, #vObj.facts do disclosedFacts[vObj.facts[fi]] = true end
                end
                if step.facts then
                    for fi = 1, #step.facts do disclosedFacts[step.facts[fi]] = true end
                end
                if step.marksRegion then regionDisclosed = true end
                if step.marksEnvHook then envHookUsed = ctx.envTopic end
                if step.marksTeammate and type(ctx.teammate) == "table" then
                    teammateRef = {
                        actorID = ctx.teammate.actorID,
                        name = ctx.teammate.firstName or ctx.teammate.name,
                        roleID = ctx.teammate.roleID,
                        roleLabel = ctx.teammate.roleLabel,
                    }
                end
                if step.id then emittedStepIDs[step.id] = true end
                return true
            end
        end
        return false
    end

    local steps = chain.steps or {}
    for i = 1, #steps do
        evalStep(steps[i], "s" .. tostring(i))
        if #clauses >= maxClauses then break end
    end

    local reply = Dialogue.JoinClauses(clauses)
    local outIDs = {}
    for i = 1, #usedIDs do outIDs[i] = usedIDs[i] end

    return {
        reply = reply,
        chainID = chainID,
        stance = ctx.stance,
        disclosedFacts = disclosedFacts,
        usedClauseIDs = outIDs,
        teammateRef = teammateRef,
        regionDisclosed = regionDisclosed,
        envHookUsed = envHookUsed,
        effectiveFamiliarity = ctx.effectiveFamiliarity,
    }
end

---Normalizes context and populates reusable trait/knowledge sets once so
---multi-choice callers (e.g. DialogueStories.filterChoices) evaluate N choices
---without repeating context normalization or set population.
function Dialogue.PrepareContext(rawCtx, tokens)
    local ctx = normalizeContext(rawCtx)
    local traitSet, playerTraitSet, knowsSet = {}, {}, {}
    populateSet(ctx.traits, traitSet)
    populateSet(ctx.playerTraits, playerTraitSet)
    populateSet(ctx.knows, knowsSet)
    return {
        ctx = ctx,
        tokens = tokens or ctx.tokens,
        traitSet = traitSet,
        playerTraitSet = playerTraitSet,
        knowsSet = knowsSet,
    }
end

function Dialogue.MatchesPrepared(when, prepared, tokensOverride)
    if type(when) ~= "table" then return true, nil end
    if type(prepared) ~= "table" or type(prepared.ctx) ~= "table" then
        return Dialogue.MatchesWhen(when, prepared, tokensOverride)
    end
    return checkWhen(
        { when = when },
        prepared.ctx,
        tokensOverride or prepared.tokens,
        prepared.traitSet,
        prepared.playerTraitSet,
        prepared.knowsSet
    )
end

function Dialogue.MatchesWhen(when, rawCtx, tokens)
    if type(when) ~= "table" then return true, nil end
    local ctx = normalizeContext(rawCtx)
    populateSet(ctx.traits, SCRATCH_TRAITS)
    populateSet(ctx.playerTraits, SCRATCH_PLAYER_TRAITS)
    populateSet(ctx.knows, SCRATCH_KNOWS)
    local useTokens = tokens or ctx.tokens
    return checkWhen({ when = when }, ctx, useTokens, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS)
end

function Dialogue.Explain(poolID, rawCtx, tokens)
    local pool = Dialogue._pools[trim(poolID)]
    if not pool then return { poolID = poolID, error = "pool_not_found" } end
    if pool.dirty then rebuildPoolIndex(pool) end
    local ctx = normalizeContext(rawCtx)
    local tSet, ptSet, kSet = {}, {}, {}
    populateSet(ctx.traits, tSet)
    populateSet(ctx.playerTraits, ptSet)
    populateSet(ctx.knows, kSet)
    local useTokens = tokens or ctx.tokens

    local matched, rejected = {}, {}
    for i = 1, #pool.sortedAll do
        local v = pool.sortedAll[i]
        local ok, reason = checkWhen(v, ctx, useTokens, tSet, ptSet, kSet)
        if ok then
            matched[#matched + 1] = {
                id = v.id,
                tier = v.tier,
                autoScore = v.autoScore,
                weight = v.weight,
                lineCount = #v.lines,
            }
        else
            rejected[#rejected + 1] = {
                id = v.id,
                tier = v.tier,
                autoScore = v.autoScore,
                reason = reason,
            }
        end
    end
    return {
        poolID = poolID,
        stance = ctx.stance,
        effectiveFamiliarity = ctx.effectiveFamiliarity,
        matched = matched,
        rejected = rejected,
    }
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

return Dialogue
