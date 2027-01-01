-- Dialogue_Compile: pool/variant/chain/overlay compilation and registration.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Util = require "PsychopatzCore/Collections/PC_Util"
local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local Internal = Dialogue.Internal
local trim = Internal.Trim
local canonicalRole = Internal.CanonicalRole
local recordDiag = Internal.RecordDiag
local resolveActiveLang = Internal.ResolveActiveLang
local compileLines = Internal.CompileLines

local KNOWN_ROLES = Internal.KnownRoles
local RESERVED_WHEN_KEYS = Internal.ReservedWhenKeys
local RELATIONSHIP_KEYS = Internal.RelationshipKeys
local MOOD_KEYS = Internal.MoodKeys
local PERSONALITY_KEYS = Internal.PersonalityKeys
local CHANNEL_KEYS = Internal.ChannelKeys
local STANCE_KEYS = Internal.StanceKeys
local ENV_FLAG_KEYS = Internal.EnvFlagKeys
local BEAT_KEYS = Internal.BeatKeys or {}

Dialogue._conditionFields = Dialogue._conditionFields or {}
Dialogue._poolMeta = Dialogue._poolMeta or {}

function Dialogue.RegisterConditionField(fieldName)
    local key = trim(fieldName)
    if key == "" or RESERVED_WHEN_KEYS[key] then return false end
    Dialogue._conditionFields[key] = true
    Dialogue.KnownWhenKeys[key] = true
    return true
end

function Dialogue.ConditionFields()
    return Dialogue._conditionFields
end

function Dialogue.PoolMeta(poolID)
    return Dialogue._poolMeta[trim(poolID)]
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
        score = score + (#when.requiresTokens * W.flag); count = count + #when.requiresTokens
    end

    for k, _ in pairs(when) do
        if not RESERVED_WHEN_KEYS[k] or k == "familiarity" or k == "effectiveFamiliarity"
            or k == "trust" or k == "approval" or k == "askCount"
        then
            if BEAT_KEYS[k] then
                score = score + (W.beat or 50)
            elseif k == "role" or k == "roleID" or k == "actorRole" or k == "voiceRegister" then
                score = score + W.role
            elseif k == "feeling" then
                score = score + (W.feeling or 18)
            elseif k == "feelingFamily" or k == "secondaryFeeling" or k == "notFeeling" or k == "notFeelingFamily" then
                score = score + (W.feelingFamily or 8)
            elseif k == "feelingIntensity" then
                score = score + (W.feelingIntensity or 4)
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

local function normalizePerformance(rawPerf)
    if type(rawPerf) == "string" then
        local s = trim(rawPerf)
        if s == "" then return nil end
        return { anim = s }
    end
    if type(rawPerf) ~= "table" then return nil end
    local out = {}
    local any = false
    local fields = {
        "anim", "portraitAnim", "bodyAnim", "playerAnim",
        "voiceEvent", "voice", "feeling", "feelingIntensity",
        "choreographyEvent", "choreographyContext",
        "durationMs", "allowInCombat", "requiresPhysicalContact",
        "reflex", "facial",
    }
    for i = 1, #fields do
        local k = fields[i]
        local v = rawPerf[k]
        if v ~= nil then
            if type(v) == "string" then
                local sv = trim(v)
                if sv ~= "" then
                    out[k] = sv
                    any = true
                end
            else
                out[k] = v
                any = true
            end
        end
    end
    return any and out or nil
end

local function inferWhenString(val)
    if type(val) == "string" then
        local s = string.lower(trim(val))
        return s ~= "" and s or nil
    end
    if type(val) == "table" and #val == 1 and type(val[1]) == "string" then
        local s = string.lower(trim(val[1]))
        return s ~= "" and s or nil
    end
    return nil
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
    if when then
        for wk in pairs(when) do
            if type(wk) == "string" and not RESERVED_WHEN_KEYS[wk] then
                Dialogue._conditionFields[wk] = true
            end
        end
    end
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

    local performance = normalizePerformance(raw.performance)
    local inferredFeeling = when and inferWhenString(when.feeling) or nil
    local inferredFeelingIntensity = when and inferWhenString(when.feelingIntensity) or nil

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
        meta = type(raw.meta) == "table" and raw.meta or nil,
        performance = performance,
        inferredFeeling = inferredFeeling,
        inferredFeelingIntensity = inferredFeelingIntensity,
        override = raw.override == true,
    }
end

local function compareVariants(a, b)
    if a.tierRank ~= b.tierRank then return a.tierRank > b.tierRank end
    if a.autoScore ~= b.autoScore then return a.autoScore > b.autoScore end
    if a.specificity ~= b.specificity then return a.specificity > b.specificity end
    return a.id < b.id
end

function Internal.RebuildPoolIndex(pool)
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
    if opts.presentationClass ~= nil or opts.offers ~= nil then
        local pm = Dialogue._poolMeta[poolID] or {}
        if opts.presentationClass ~= nil then pm.presentationClass = opts.presentationClass end
        if opts.offers ~= nil then pm.offers = opts.offers end
        Dialogue._poolMeta[poolID] = pm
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
    if type(pack.poolMeta) == "table" then
        for poolID, meta in pairs(pack.poolMeta) do
            local key = trim(poolID)
            if key ~= "" and type(meta) == "table" then
                local pm = Dialogue._poolMeta[key] or {}
                for k, v in pairs(meta) do pm[k] = v end
                Dialogue._poolMeta[key] = pm
            end
        end
    end
    if type(pack.overlays) == "table" then
        for lang, map in pairs(pack.overlays) do
            Dialogue.RegisterOverlay(lang, map)
        end
    end
    return true
end
