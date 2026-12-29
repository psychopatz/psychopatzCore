-- Unified self-registering Lua dialogue registry, automated priority scorer,
-- trait/relationship/mood predicate matcher, composable chain runner,
-- O(1) PC_RingCache anti-repeat buffer, and active-language overlay resolver.

local Util = require "PsychopatzCore/Collections/PC_Util"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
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

require "PsychopatzCore/ConvoEngine/Dialogue_Schema"
local ROLE_ALIASES = Internal.RoleAliases

Dialogue._pools = Dialogue._pools or {}
Dialogue._variantIndex = Dialogue._variantIndex or {}
Dialogue._chains = Dialogue._chains or {}
Dialogue._overlays = Dialogue._overlays or {}
Dialogue._activeLang = Dialogue._activeLang or nil
Dialogue._diagnostics = Dialogue._diagnostics or { errors = {}, warnings = {} }

Dialogue._historyCache = Dialogue._historyCache or RingCache.NewMap(Dialogue.MAX_HISTORY_KEYS)
Dialogue._history = Dialogue._historyCache.map
Dialogue._historyCount = Dialogue._historyCache:Count()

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
    local cache = Dialogue._historyCache
    local ring = cache:Get(key)
    if not ring then
        ring = { idx = 0 }
        cache:Put(key, ring)
        Dialogue._historyCount = cache:Count()
    end
    ring.idx = (ring.idx % Dialogue.RING_SIZE) + 1
    ring[ring.idx] = pickID
end

function Internal.InHistory(key, pickID)
    local ring = Dialogue._historyCache:Get(key)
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
        historyKeys = Dialogue._historyCache:Count(),
        errors = #Dialogue._diagnostics.errors,
        warnings = #Dialogue._diagnostics.warnings,
    }
end

function Dialogue.ResetAntiRepeat()
    Dialogue._historyCache:Clear()
    Dialogue._history = Dialogue._historyCache.map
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
