-- Canonical, provider-neutral faction and community name generator for
-- PsychopatzCore, ProjectHoomans, and DynamicTrading.
--
-- Features:
--   - Single pool registry with O(1) lower-case and archetype-bucket indexes
--   - Pre-compiled templates (zero per-attempt gsub/closure allocations)
--   - Knox Country geography awareness via options.location ({ x, y })
--   - Full identity bundle: formal name, shortName, stencil tag, siteName, leaderSurname
--   - Collision avoidance with reusable scratch tables (Kahlua2-safe Lua 5.1)

local Motifs = require "PsychopatzCore/Actors/PsychopatzFactionMotifs"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionNames = PsychopatzCore.FactionNames or {}

local FactionNames = PsychopatzCore.FactionNames
local Internal = {}

FactionNames.SCHEMA_VERSION = 2
FactionNames.MAX_COLLISION_ATTEMPTS = 32
FactionNames.MAX_NAME_LENGTH = 96
FactionNames.LEGACY_FALLBACK_NAME = "Survivor Group"

local cachedSurnames = nil
local surnamesLoaded = false

-- Reusable module-level scratch tables to avoid hot-path allocations in Kahlua2.
local scratchUsed = {}
local scratchWordSet = {}
local scratchTokens = {}
local scratchParts = {}

local function clearMap(tbl)
    for key in pairs(tbl) do
        tbl[key] = nil
    end
end

local function clearArray(tbl)
    for i = #tbl, 1, -1 do
        tbl[i] = nil
    end
end

local function trimAndCollapse(value)
    if value == nil then return "" end
    local text = tostring(value)
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    text = string.gsub(text, "%s+", " ")
    return text
end

function FactionNames.NormalizeName(value)
    return trimAndCollapse(value)
end

function FactionNames.IsLegacyFallbackName(value)
    local norm = string.lower(trimAndCollapse(value))
    return norm == "survivor group" or norm == "the survivor group"
end

function FactionNames.Seed(value)
    local hash = 5381
    local source = tostring(value or "")
    local len = #source
    for index = 1, len do
        hash = (hash * 33 + string.byte(source, index)) % 2147483647
    end
    return hash
end

local function mixHash(hash)
    -- Pure Kahlua2-safe (53-bit IEEE-754 double) avalanche mix so pool sizes
    -- sharing factors with 33 (e.g. 3, 11, 33) never lock to one index when
    -- only the trailing digit of a seed changes.
    local lo = hash % 65536
    local hi = math.floor(hash / 65536)
    local mixed = (lo * 40503 + hi * 25937 + 1013904223) % 2147483647
    return (mixed * 16807) % 2147483647
end

local function pick(values, seed, salt)
    if type(values) ~= "table" or #values == 0 then return nil end
    local hash = FactionNames.Seed(tostring(salt) .. ":" .. tostring(seed))
    local index = (mixHash(hash) % #values) + 1
    return values[index]
end

local function formatPossessive(word)
    local clean = trimAndCollapse(word)
    if clean == "" then return "" end
    local last = string.lower(string.sub(clean, -1))
    if last == "s" then
        return clean .. "'"
    end
    return clean .. "'s"
end

local function getDefaultSurnames()
    if not surnamesLoaded then
        surnamesLoaded = true
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/Definitions/Surnames")
        if ok and type(loaded) == "table" and #loaded > 0 then
            cachedSurnames = loaded
        end
    end
    return cachedSurnames
end

local function extractWordsIntoArray(text, out)
    clearArray(out)
    local lowered = string.lower(tostring(text or ""))
    lowered = string.gsub(lowered, "[^%w]+", " ")
    for word in string.gmatch(lowered, "%S+") do
        if #word >= 3 then
            out[#out + 1] = word
        end
    end
    return out
end

local function resolveUsedSet(options)
    if type(options) ~= "table" then return nil end
    local raw = options.usedNames or options.existingNames
    if type(raw) ~= "table" then return nil end
    if options.usedNamesNormalized == true then
        return raw
    end
    clearMap(scratchUsed)
    local hasAny = false
    for key, value in pairs(raw) do
        if type(key) == "number" and type(value) == "string" then
            local normalized = string.lower(trimAndCollapse(value))
            if normalized ~= "" then
                scratchUsed[normalized] = true
                hasAny = true
            end
        elseif value == true and type(key) == "string" then
            local normalized = string.lower(trimAndCollapse(key))
            if normalized ~= "" then
                scratchUsed[normalized] = true
                hasAny = true
            end
        end
    end
    return hasAny and scratchUsed or nil
end

local function stripArticle(value)
    value = trimAndCollapse(value)
    if string.sub(string.lower(value), 1, 4) == "the " then
        return trimAndCollapse(string.sub(value, 5))
    end
    return value
end

local function ensureLeadingArticle(name, wantArticle)
    name = trimAndCollapse(name)
    if wantArticle and string.sub(string.lower(name), 1, 4) ~= "the " then
        name = "The " .. name
    end
    return name
end

local function fillWordSet(text, target)
    clearMap(target)
    local lowered = string.lower(tostring(text or ""))
    lowered = string.gsub(lowered, "[^%w]+", " ")
    for word in string.gmatch(lowered, "%S+") do
        target[word] = true
    end
    return target
end

local function sharesPrecomputedWord(baseWordSet, candidateWords)
    if type(candidateWords) ~= "table" then return false end
    for i = 1, #candidateWords do
        if baseWordSet[candidateWords[i]] then
            return true
        end
    end
    return false
end

local function collapseDuplicateAdjacentWords(name)
    clearArray(scratchTokens)
    local prevLower = nil
    local count = 0
    local hasDup = false
    for word in string.gmatch(name, "%S+") do
        local low = string.lower(word)
        if low ~= prevLower then
            count = count + 1
            scratchTokens[count] = word
            prevLower = low
        else
            hasDup = true
        end
    end
    if not hasDup then return name end
    return table.concat(scratchTokens, " ", 1, count)
end

Internal.trimAndCollapse = trimAndCollapse
Internal.clearArray = clearArray
Internal.mixHash = mixHash
Internal.pick = pick
Internal.formatPossessive = formatPossessive
Internal.getDefaultSurnames = getDefaultSurnames
Internal.resolveUsedSet = resolveUsedSet
Internal.stripArticle = stripArticle
Internal.ensureLeadingArticle = ensureLeadingArticle
Internal.extractWordsIntoArray = extractWordsIntoArray
Internal.sharesPrecomputedWord = sharesPrecomputedWord
Internal.collapseDuplicateAdjacentWords = collapseDuplicateAdjacentWords
Internal.scratchTokens = scratchTokens
Internal.scratchParts = scratchParts

do local _m = require "PsychopatzCore/Actors/PsychopatzFactionNames_Pools"; _m(FactionNames, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzFactionNames_Render"; _m(FactionNames, Internal) end

local resolvePool = Internal.resolvePool
local metaFor = Internal.metaFor
local generateFactionNameInternal = Internal.generateFactionNameInternal
local pickSiteWord = Internal.pickSiteWord
local DEFAULT_QUALIFIERS = Internal.DEFAULT_QUALIFIERS

function FactionNames.GenerateFactionName(archetypeID, seed, options)
    return generateFactionNameInternal(archetypeID, seed, options, nil)
end

function FactionNames.GenerateCommunityName(archetypeID, factionName, seed, options)
    options = type(options) == "table" and options or nil
    local pool = resolvePool(archetypeID)
    local meta = metaFor(pool)
    local base = stripArticle(factionName)
    if base == "" then
        base = stripArticle(FactionNames.GenerateFactionName(archetypeID, seed, options))
    end
    local baseWordSet = fillWordSet(base, scratchWordSet)
    local used = resolveUsedSet(options)
    local locationKind = options and options.locationKind or nil

    local attempts = used and 16 or 1
    for attempt = 1, attempts do
        local attemptSeed = attempt == 1 and seed or (tostring(seed) .. ":s" .. tostring(attempt))
        local suffix = pickSiteWord(pool, meta, baseWordSet, attemptSeed, locationKind)
        local candidate = collapseDuplicateAdjacentWords(trimAndCollapse(base .. " " .. suffix))
        if #candidate > FactionNames.MAX_NAME_LENGTH then
            candidate = trimAndCollapse(string.sub(candidate, 1, FactionNames.MAX_NAME_LENGTH))
        end
        if not used or not used[string.lower(candidate)] then
            return candidate
        end
    end

    local suffix = pickSiteWord(pool, meta, baseWordSet, seed, locationKind)
    local qualifier = pick(pool.qualifiers or DEFAULT_QUALIFIERS, seed, "site_qual") or "North"
    return collapseDuplicateAdjacentWords(trimAndCollapse(qualifier .. " " .. base .. " " .. suffix))
end

-- Generates a complete, serializable faction identity bundle in one pass.
function FactionNames.BuildIdentity(archetypeID, seed, options)
    options = type(options) == "table" and options or nil
    local state = {}
    local name = generateFactionNameInternal(archetypeID, seed, options, state)
    local shortName = FactionNames.BuildShortName(name)
    local tag = FactionNames.BuildTag(name)
    local siteName = FactionNames.GenerateCommunityName(archetypeID, name, seed, {
        locationKind = options and options.locationKind or nil,
        usedNames = options and options.usedCommunityNames or nil,
        usedNamesNormalized = options and options.usedCommunityNamesNormalized or nil,
    })
    local colorMatch, symbolMatch = Motifs.MatchFactionName(name)
    local rumorLabel = nil
    if colorMatch or symbolMatch then
        local c = colorMatch and (colorMatch .. " ") or ""
        local s = symbolMatch and (string.lower(symbolMatch) .. " ") or ""
        rumorLabel = trimAndCollapse(c .. s .. "group")
    end
    return {
        name = name,
        shortName = shortName,
        tag = tag,
        siteName = siteName,
        leaderSurname = state.leaderSurname,
        rumorLabel = rumorLabel,
        archetypeID = tostring(archetypeID or "settler"),
        seed = seed,
    }
end

-- Auto-register Core baseline faction name pools (settler, looter, refugee).
local okReg, reg = pcall(require, "PsychopatzCore/Actors/Definitions/Factions/Register")
if okReg and type(reg) == "table" and type(reg.Apply) == "function" then
    reg.Apply(FactionNames)
end

return FactionNames
