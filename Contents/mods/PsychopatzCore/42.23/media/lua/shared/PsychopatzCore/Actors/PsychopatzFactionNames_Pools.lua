-- Faction name pool registry, archetype bucket indexing, and template pre-compilation.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

return function(FactionNames, Internal)
    local trimAndCollapse = Internal.trimAndCollapse
    local clearArray = Internal.clearArray
    local extractWordsIntoArray = Internal.extractWordsIntoArray

    local POOLS = {}
    local POOLS_LOWER = {}
    local POOLS_BY_BUCKET = {}
    local POOL_META = {}

    local FALLBACK_POOL = {
        id = "neutral",
        first = { "Cedar", "Limestone", "Pine", "River", "Stone", "Timber" },
        second = { "Collective", "Crew", "Hold", "Neighbors", "Watch" },
        site = { "Camp", "Crossing", "Hollow", "Landing", "Lot", "Post" },
    }

    local function sortAsc(a, b)
        return a < b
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

    local function buildPoolMeta(pool)
        local meta = { compiledTemplates = nil, siteWords = {} }
        if type(pool.templates) == "table" and #pool.templates > 0 then
            local compiled = {}
            for i = 1, #pool.templates do
                local raw = pool.templates[i]
                if type(raw) == "string" and raw ~= "" then
                    compiled[#compiled + 1] = compileTemplate(raw)
                end
            end
            if #compiled > 0 then meta.compiledTemplates = compiled end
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

    Internal.resolvePool = resolvePool
    Internal.metaFor = function(pool)
        return POOL_META[pool] or FALLBACK_META
    end
end
