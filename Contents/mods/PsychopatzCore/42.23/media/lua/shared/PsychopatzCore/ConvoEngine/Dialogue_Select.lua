-- Dialogue_Select: weighted pool selection with bounded anti-repeat.
-- Chain composition & Explain live in Dialogue_Compose (loaded below).
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local Internal = Dialogue.Internal
local clearArray = Internal.ClearArray
local trim = Internal.Trim
local hashString = Internal.HashString
local mixHash = Internal.MixHash
local canonicalRole = Internal.CanonicalRole
local resolveActiveLang = Internal.ResolveActiveLang
local populateSet = Internal.PopulateSet
local recordHistory = Internal.RecordHistory
local inHistory = Internal.InHistory
local rebuildPoolIndex = Internal.RebuildPoolIndex
local checkWhen = Internal.CheckWhen
local normalizeContext = Internal.NormalizeContext

local SCRATCH_CANDIDATES = Internal.ScratchCandidates
local SCRATCH_WEIGHTS = Internal.ScratchWeights
local SCRATCH_LINES = Internal.ScratchLines
local SCRATCH_TRAITS = Internal.ScratchTraits
local SCRATCH_PLAYER_TRAITS = Internal.ScratchPlayerTraits
local SCRATCH_KNOWS = Internal.ScratchKnows
local SCRATCH_ELIGIBLE = Internal.ScratchEligible

-- Bounded O(1) last-picked line index per histKey (prevents consecutive exact duplicates).
local LAST_LINE_MAX = 128
local LAST_LINE_CACHE = RingCache.NewMap(LAST_LINE_MAX)
local _surfaceLexiconMod = nil
local _surfaceBuiltinsLoaded = nil

local function getSurfaceLexicon()
    if _surfaceLexiconMod ~= nil then return _surfaceLexiconMod or nil end
    local sl = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SurfaceLexicon or nil
    if not sl then
        local okS, modS = pcall(require, "PsychopatzCore/ConvoEngine/SurfaceLexicon")
        sl = (okS and type(modS) == "table") and modS or false
    end
    _surfaceLexiconMod = sl
    return sl or nil
end

local function ensureSurfaceBuiltins(sl)
    if _surfaceBuiltinsLoaded ~= nil then return end
    if sl and type(sl.Stats) == "function" and (sl.Stats().keys or 0) == 0 then
        local ok = pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
        _surfaceBuiltinsLoaded = ok == true
    else
        _surfaceBuiltinsLoaded = true
    end
end

local function recordLastLine(histKey, lineKey)
    LAST_LINE_CACHE:Put(histKey, lineKey)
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
        local tok = lineObj.tokens[i]
        -- Exempt {lex.*} surface tokens; they are expanded by SurfaceLexicon before RenderTokens.
        if type(tok) == "string" and string.sub(tok, 1, 4) ~= "lex." then
            local v = tokens and tokens[tok]
            if v == nil or trim(v) == "" then return false end
        end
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
        local lnCount = #SCRATCH_LINES
        local baseIdx = (mixHash(hashString("ln:" .. tostring(salt))) % lnCount) + 1
        local lnHistKey = histKey .. ":ln"
        local lastKey = LAST_LINE_CACHE:Get(lnHistKey)
        local pickedIdx = baseIdx
        if lnCount > 1 then
            local foundFresh = false
            for step = 0, lnCount - 1 do
                local candIdx = ((baseIdx - 1 + step) % lnCount) + 1
                local candKey = chosen.id .. ":" .. tostring(candIdx)
                if candKey ~= lastKey and not inHistory(lnHistKey, candKey) then
                    pickedIdx = candIdx
                    foundFresh = true
                    break
                end
            end
            if not foundFresh then
                for step = 0, lnCount - 1 do
                    local candIdx = ((baseIdx - 1 + step) % lnCount) + 1
                    local candKey = chosen.id .. ":" .. tostring(candIdx)
                    if candKey ~= lastKey then
                        pickedIdx = candIdx
                        break
                    end
                end
            end
        end
        pickedLineObj = SCRATCH_LINES[pickedIdx]
        local finalKey = chosen.id .. ":" .. tostring(pickedIdx)
        recordHistory(lnHistKey, finalKey)
        recordLastLine(lnHistKey, finalKey)
    else
        pickedLineObj = lines[1]
    end
    recordHistory(histKey, chosen.id)

    local text = pickedLineObj.text
    if type(text) == "string" and string.find(text, "{lex.", 1, true) then
        local sl = getSurfaceLexicon()
        if sl then
            ensureSurfaceBuiltins(sl)
            if type(sl.Expand) == "function" then
                text = sl.Expand(text, ctx, tokens, { salt = salt })
            end
        end
    end
    if pickedLineObj.hasTokens and type(text) == "string" and string.find(text, "{", 1, true) then
        text = Dialogue.RenderTokens(text, tokens)
    end
    return text, chosen.id, chosen
end

Internal.SelectFromPool = selectFromPool

function Dialogue.Select(poolID, rawCtx, tokens, salt)
    local ctx = normalizeContext(rawCtx)
    populateSet(ctx.traits, SCRATCH_TRAITS)
    populateSet(ctx.playerTraits, SCRATCH_PLAYER_TRAITS)
    populateSet(ctx.knows, SCRATCH_KNOWS)
    local useTokens = tokens or ctx.tokens
    local seed = tostring(salt or (tostring(ctx.actorID or "npc") .. ":" .. poolID .. ":t" .. tostring(ctx.turnIndex)))
    return selectFromPool(poolID, ctx, useTokens, seed, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS)
end

require "PsychopatzCore/ConvoEngine/Dialogue_Compose"
