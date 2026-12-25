-- Canonical, provider-neutral faction and community name generator for
-- PsychopatzCore, ProjectHoomans, and DynamicTrading.
--
-- Features:
--   - Single pool registry with O(1) lower-case and archetype-bucket indexes
--   - Pre-compiled templates (zero per-attempt gsub/closure allocations)
--   - Knox Country geography awareness via options.location ({ x, y })
--   - Full identity bundle: formal name, shortName, stencil tag, siteName, leaderSurname
--   - Collision avoidance with reusable scratch tables (Kahlua2-safe Lua 5.1)

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Geo = require "PsychopatzCore/Actors/PsychopatzFactionGeography"
local Motifs = require "PsychopatzCore/Actors/PsychopatzFactionMotifs"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionNames = PsychopatzCore.FactionNames or {}

local FactionNames = PsychopatzCore.FactionNames

FactionNames.SCHEMA_VERSION = 2
FactionNames.MAX_COLLISION_ATTEMPTS = 32
FactionNames.MAX_NAME_LENGTH = 96
FactionNames.LEGACY_FALLBACK_NAME = "Survivor Group"

local POOLS = {}
local POOLS_LOWER = {}
local POOLS_BY_BUCKET = {}
local POOL_META = {}

local cachedSurnames = nil
local surnamesLoaded = false

-- Reusable module-level scratch tables to avoid hot-path allocations in Kahlua2.
local scratchUsed = {}
local scratchWordSet = {}
local scratchTokens = {}
local scratchParts = {}

local DEFAULT_QUALIFIERS = {
    "North",
    "South",
    "East",
    "West",
    "Upper",
    "Lower",
    "Old",
    "New",
    "Far",
    "Deep",
    "Second",
    "Last",
}

local DEFAULT_ROUTES = {
    "Route 31W",
    "Highway 60",
    "Dixie Line",
    "Rail Line",
    "Backroad",
    "Creek Road",
    "River Road",
    "Old Turnpike",
    "Toll Road",
    "Milepost 14",
    "Milepost 42",
    "Milepost 77",
}

local SHORT_NAME_STOP_SUFFIXES = {
    ["co."] = true,
    co = true,
    company = true,
    inc = true,
    ["inc."] = true,
    freight = true,
    supply = true,
    outfitters = true,
    provisioners = true,
    mercantile = true,
    merchants = true,
    barterers = true,
    brokers = true,
    peddlers = true,
    dealers = true,
    carriers = true,
    trading = true,
    traders = true,
    exchange = true,
    group = true,
    collective = true,
    cooperative = true,
    community = true,
    charter = true,
    union = true,
    council = true,
    commons = true,
    settlement = true,
}

local TAG_STOPWORDS = {
    the = true,
    of = true,
    and_ = true,
    ["&"] = true,
    sons = true,
    co = true,
    ["co."] = true,
    road = true,
    highway = true,
    route = true,
}

local FALLBACK_POOL = {
    id = "neutral",
    first = { "Cedar", "Limestone", "Pine", "River", "Stone", "Timber" },
    second = { "Collective", "Crew", "Hold", "Neighbors", "Watch" },
    site = { "Camp", "Crossing", "Hollow", "Landing", "Lot", "Post" },
}

local function sortAsc(a, b)
    return a < b
end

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

local function normalizeArchetypeKey(archetypeID)
    return string.lower(trimAndCollapse(archetypeID))
end

local function bucketFor(archetypeID)
    local raw = normalizeArchetypeKey(archetypeID)
    if raw == "" then return "settler" end
    if string.find(raw, "trader", 1, true)
        or string.find(raw, "merchant", 1, true)
        or string.find(raw, "caravan", 1, true)
        or string.find(raw, "broker", 1, true)
        or string.find(raw, "freight", 1, true)
        or string.find(raw, "mercantile", 1, true)
        or string.find(raw, "barter", 1, true)
    then
        return "trader"
    end
    if string.find(raw, "looter", 1, true)
        or string.find(raw, "raider", 1, true)
        or string.find(raw, "bandit", 1, true)
        or string.find(raw, "hostile", 1, true)
        or string.find(raw, "marauder", 1, true)
        or string.find(raw, "outlaw", 1, true)
    then
        return "looter"
    end
    if string.find(raw, "refugee", 1, true)
        or string.find(raw, "drifter", 1, true)
        or string.find(raw, "scavenger", 1, true)
        or string.find(raw, "wanderer", 1, true)
        or string.find(raw, "nomad", 1, true)
    then
        return "refugee"
    end
    return "settler"
end

-- Pre-compile template string into a flat list of segments:
--   { kind = "lit", value = "..." }
--   { kind = "tok", value = "place", possessive = true|false }
local function compileTemplate(template)
    local segments = {}
    local pos = 1
    local len = #template
    while pos <= len do
        local openIdx, closeIdx, token = string.find(template, "{([%w_]+)}", pos)
        if not openIdx then
            if pos <= len then
                segments[#segments + 1] = { kind = "lit", value = string.sub(template, pos) }
            end
            break
        end
        if openIdx > pos then
            segments[#segments + 1] = { kind = "lit", value = string.sub(template, pos, openIdx - 1) }
        end
        local possessive = false
        local nextPos = closeIdx + 1
        if string.sub(template, nextPos, nextPos + 1) == "'s" then
            possessive = true
            nextPos = nextPos + 2
        end
        segments[#segments + 1] = { kind = "tok", value = token, possessive = possessive }
        pos = nextPos
    end
    return segments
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

local function buildPoolMeta(pool)
    local meta = {
        compiledTemplates = nil,
        siteWords = {},
    }
    if type(pool.templates) == "table" and #pool.templates > 0 then
        local compiled = {}
        for i = 1, #pool.templates do
            local raw = pool.templates[i]
            if type(raw) == "string" and raw ~= "" then
                compiled[#compiled + 1] = compileTemplate(raw)
            end
        end
        if #compiled > 0 then
            meta.compiledTemplates = compiled
        end
    end
    local sites = pool.site
    if type(sites) == "table" then
        for i = 1, #sites do
            local words = {}
            extractWordsIntoArray(sites[i], words)
            meta.siteWords[i] = words
        end
    end
    return meta
end

local FALLBACK_META = buildPoolMeta(FALLBACK_POOL)

function FactionNames.RegisterPool(archetypeID, pool)
    archetypeID = trimAndCollapse(archetypeID)
    if archetypeID == "" or type(pool) ~= "table"
        or type(pool.first) ~= "table" or #pool.first == 0
        or type(pool.second) ~= "table" or #pool.second == 0
        or type(pool.site) ~= "table" or #pool.site == 0
    then
        return false
    end
    POOLS[archetypeID] = pool
    POOLS_LOWER[string.lower(archetypeID)] = pool
    POOL_META[pool] = buildPoolMeta(pool)
    local bucket = bucketFor(archetypeID)
    if archetypeID == bucket or POOLS_BY_BUCKET[bucket] == nil then
        POOLS_BY_BUCKET[bucket] = pool
    end
    return true
end

function FactionNames.GetPool(archetypeID)
    return POOLS[trimAndCollapse(archetypeID)]
end

function FactionNames.ListPools()
    local ids = {}
    for id in pairs(POOLS) do
        ids[#ids + 1] = id
    end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        util.sort(ids, sortAsc)
    else
        PC_Util.sort(ids, sortAsc)
    end
    return ids
end

local function resolvePool(archetypeID)
    local exact = trimAndCollapse(archetypeID)
    if exact ~= "" then
        local direct = POOLS[exact]
        if direct then return direct end
        local lower = POOLS_LOWER[string.lower(exact)]
        if lower then return lower end
    end
    local bucket = bucketFor(exact)
    return POOLS[bucket] or POOLS_BY_BUCKET[bucket] or POOLS.settler or FALLBACK_POOL
end

function FactionNames.ResolvePool(archetypeID)
    return resolvePool(archetypeID)
end

local function metaFor(pool)
    return POOL_META[pool] or FALLBACK_META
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

local function resolveToken(token, pool, seed, options, state)
    if token == "first" then
        return pick(pool.first, seed, "first")
    elseif token == "second" then
        return pick(pool.second, seed, "second")
    elseif token == "place" then
        if options and options.geoPlace and (mixHash(FactionNames.Seed("geobias:" .. tostring(seed))) % 4) ~= 0 then
            return options.geoPlace
        end
        return pick(pool.places or pool.first, seed, "place")
    elseif token == "adj" then
        return pick(pool.adjectives or pool.first, seed, "adj")
    elseif token == "noun" then
        return pick(pool.nouns or pool.second, seed, "noun")
    elseif token == "route" then
        if options and options.geoRoute and (mixHash(FactionNames.Seed("georoute:" .. tostring(seed))) % 3) ~= 0 then
            return options.geoRoute
        end
        return pick(pool.routes or DEFAULT_ROUTES, seed, "route")
    elseif token == "site" then
        return pick(pool.site, seed, "site")
    elseif token == "surname" then
        local surnames = (options and type(options.surnames) == "table" and #options.surnames > 0)
            and options.surnames
            or pool.surnames
            or getDefaultSurnames()
        local chosen
        if surnames and #surnames > 0 then
            chosen = pick(surnames, seed, "surname")
        else
            chosen = pick(pool.places or pool.first, seed, "surname_fb")
        end
        if state and chosen then
            state.leaderSurname = chosen
        end
        return chosen
    elseif token == "number" then
        local num = (mixHash(FactionNames.Seed("number:" .. tostring(seed))) % 89) + 11
        return tostring(num)
    end
    return nil
end

local function renderCompiledTemplate(segments, pool, seed, options, state)
    clearArray(scratchParts)
    local count = 0
    for i = 1, #segments do
        local seg = segments[i]
        if seg.kind == "lit" then
            count = count + 1
            scratchParts[count] = seg.value
        else
            local val = resolveToken(seg.value, pool, seed, options, state)
            if not val or val == "" then return nil end
            if seg.possessive then
                val = formatPossessive(val)
            end
            count = count + 1
            scratchParts[count] = val
        end
    end
    local rendered = collapseDuplicateAdjacentWords(trimAndCollapse(table.concat(scratchParts, "", 1, count)))
    return rendered ~= "" and rendered or nil
end

local function candidateFactionName(pool, meta, seed, options, state)
    if state then state.leaderSurname = nil end
    local name
    local compiled = meta.compiledTemplates
    if compiled and #compiled > 0 then
        local tpl = pick(compiled, seed, "tpl")
        if tpl then
            name = renderCompiledTemplate(tpl, pool, seed, options, state)
        end
    end
    if not name then
        local first = pick(pool.first, seed, "first") or "Cedar"
        local second = pick(pool.second, seed, "second") or "Watch"
        if string.lower(first) == string.lower(second) then
            name = first
        else
            name = first .. " " .. second
        end
    end
    name = ensureLeadingArticle(name, pool.article == true)
    if #name > FactionNames.MAX_NAME_LENGTH then
        name = trimAndCollapse(string.sub(name, 1, FactionNames.MAX_NAME_LENGTH))
    end
    return name
end

local function enrichGeoOptions(options)
    if type(options) ~= "table" or options.location == nil then
        return options
    end
    if options.geoPlace ~= nil or options.geoRoute ~= nil then
        return options
    end
    local region = Geo.ResolveRegion(options.location)
    if not region then return options end
    local enriched = {}
    for k, v in pairs(options) do enriched[k] = v end
    enriched.geoPlace = region.name
    enriched.geoRoute = region.road
    return enriched
end

function FactionNames.BuildShortName(fullName)
    local cleaned = trimAndCollapse(fullName)
    if cleaned == "" then return "" end
    local hasArticle = string.sub(string.lower(cleaned), 1, 4) == "the "
    local body = hasArticle and trimAndCollapse(string.sub(cleaned, 5)) or cleaned

    clearArray(scratchTokens)
    local count = 0
    for word in string.gmatch(body, "%S+") do
        count = count + 1
        scratchTokens[count] = word
    end
    if count <= 2 then
        return cleaned
    end

    -- Trim trailing legal/corporate suffixes while keeping at least 2 words (or 1 possessive).
    local finish = count
    while finish > 2 and SHORT_NAME_STOP_SUFFIXES[string.lower(scratchTokens[finish])] do
        finish = finish - 1
    end
    if finish == count then
        -- Handle "... & Sons <Noun>" -> keep first part ("Beasley & Sons").
        if count >= 4 and scratchTokens[2] == "&" and string.lower(scratchTokens[3]) == "sons" then
            finish = 3
        elseif hasArticle and count >= 3 then
            -- "The West Point Militia" -> "West Point Militia" or "the Cutthroats"
            return body
        end
    end
    local result = table.concat(scratchTokens, " ", 1, finish)
    if hasArticle then
        return "The " .. result
    end
    return result
end

function FactionNames.BuildTag(fullName)
    local body = stripArticle(fullName)
    if body == "" then return "FAC" end
    clearArray(scratchTokens)
    local count = 0
    for word in string.gmatch(body, "%S+") do
        local cleanWord = string.gsub(word, "[^%a%d]", "")
        if cleanWord ~= "" and not TAG_STOPWORDS[string.lower(cleanWord)] then
            count = count + 1
            scratchTokens[count] = string.upper(cleanWord)
        end
    end
    if count == 0 then
        local fallback = string.upper(string.gsub(body, "[^%a%d]", ""))
        return string.sub(fallback ~= "" and fallback or "FAC", 1, 3)
    elseif count == 1 then
        return string.sub(scratchTokens[1], 1, 3)
    elseif count == 2 then
        local a = string.sub(scratchTokens[1], 1, 2)
        local b = string.sub(scratchTokens[2], 1, 1)
        return a .. b
    else
        return string.sub(scratchTokens[1], 1, 1)
            .. string.sub(scratchTokens[2], 1, 1)
            .. string.sub(scratchTokens[3], 1, 1)
    end
end

local function generateFactionNameInternal(archetypeID, seed, options, state)
    options = enrichGeoOptions(type(options) == "table" and options or nil)
    local pool = resolvePool(archetypeID)
    local meta = metaFor(pool)
    local used = resolveUsedSet(options)
    if not used then
        return candidateFactionName(pool, meta, seed, options, state)
    end

    local maxAttempts = FactionNames.MAX_COLLISION_ATTEMPTS
    if options and options.maxAttempts then
        maxAttempts = math.max(1, math.min(128, math.floor(tonumber(options.maxAttempts) or maxAttempts)))
    end

    for attempt = 1, maxAttempts do
        local attemptSeed = attempt == 1 and seed or (tostring(seed) .. ":c" .. tostring(attempt))
        local candidate = candidateFactionName(pool, meta, attemptSeed, options, state)
        if not used[string.lower(candidate)] then
            return candidate
        end
    end

    local qualifiers = pool.qualifiers or DEFAULT_QUALIFIERS
    local base = stripArticle(candidateFactionName(pool, meta, seed, options, state))
    for i = 1, #qualifiers do
        local q = pick(qualifiers, tostring(seed) .. ":q" .. tostring(i), "qual") or qualifiers[i]
        local qualified = ensureLeadingArticle(q .. " " .. base, pool.article == true)
        if #qualified > FactionNames.MAX_NAME_LENGTH then
            qualified = trimAndCollapse(string.sub(qualified, 1, FactionNames.MAX_NAME_LENGTH))
        end
        if not used[string.lower(qualified)] then
            return qualified
        end
    end

    local fallbackNum = (mixHash(FactionNames.Seed("fbnum:" .. tostring(seed))) % 89) + 11
    return ensureLeadingArticle(base .. " #" .. tostring(fallbackNum), pool.article == true)
end

function FactionNames.GenerateFactionName(archetypeID, seed, options)
    return generateFactionNameInternal(archetypeID, seed, options, nil)
end

local function pickSiteWord(pool, meta, baseWordSet, seed, locationKind)
    local kindSites = locationKind and Geo.SiteCandidatesForKind(locationKind) or nil
    if kindSites and #kindSites > 0 then
        local initial = pick(kindSites, seed, "ksite")
        local tmpWords = {}
        extractWordsIntoArray(initial, tmpWords)
        if initial and not sharesPrecomputedWord(baseWordSet, tmpWords) then
            return initial
        end
        for i = 1, #kindSites do
            extractWordsIntoArray(kindSites[i], tmpWords)
            if not sharesPrecomputedWord(baseWordSet, tmpWords) then
                return kindSites[i]
            end
        end
    end

    local sites = pool.site
    local siteWords = meta.siteWords
    local initialIdx = (mixHash(FactionNames.Seed("site:" .. tostring(seed))) % #sites) + 1
    if not sharesPrecomputedWord(baseWordSet, siteWords[initialIdx]) then
        return sites[initialIdx]
    end
    local startIdx = (mixHash(FactionNames.Seed("site_alt:" .. tostring(seed))) % #sites) + 1
    for offset = 0, #sites - 1 do
        local idx = ((startIdx - 1 + offset) % #sites) + 1
        if not sharesPrecomputedWord(baseWordSet, siteWords[idx]) then
            return sites[idx]
        end
    end
    return sites[initialIdx] or "Camp"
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
