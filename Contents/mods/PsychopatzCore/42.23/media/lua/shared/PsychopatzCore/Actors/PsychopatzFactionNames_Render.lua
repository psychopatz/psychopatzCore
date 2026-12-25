-- Faction name template rendering, collision resolution, short names, tags, and site selection.
local Geo = require "PsychopatzCore/Actors/PsychopatzFactionGeography"

return function(FactionNames, Internal)
    local trimAndCollapse = Internal.trimAndCollapse
    local clearArray = Internal.clearArray
    local mixHash = Internal.mixHash
    local pick = Internal.pick
    local formatPossessive = Internal.formatPossessive
    local getDefaultSurnames = Internal.getDefaultSurnames
    local resolvePool = Internal.resolvePool
    local metaFor = Internal.metaFor
    local resolveUsedSet = Internal.resolveUsedSet
    local stripArticle = Internal.stripArticle
    local ensureLeadingArticle = Internal.ensureLeadingArticle
    local extractWordsIntoArray = Internal.extractWordsIntoArray
    local sharesPrecomputedWord = Internal.sharesPrecomputedWord
    local collapseDuplicateAdjacentWords = Internal.collapseDuplicateAdjacentWords
    local scratchTokens = Internal.scratchTokens
    local scratchParts = Internal.scratchParts

    local DEFAULT_QUALIFIERS = {
        "North", "South", "East", "West", "Upper", "Lower",
        "Old", "New", "Far", "Deep", "Second", "Last",
    }
    local DEFAULT_ROUTES = {
        "Route 31W", "Highway 60", "Dixie Line", "Rail Line", "Backroad", "Creek Road",
        "River Road", "Old Turnpike", "Toll Road", "Milepost 14", "Milepost 42", "Milepost 77",
    }
    local SHORT_NAME_STOP_SUFFIXES = {
        ["co."] = true, co = true, company = true, inc = true, ["inc."] = true,
        freight = true, supply = true, outfitters = true, provisioners = true,
        mercantile = true, merchants = true, barterers = true, brokers = true,
        peddlers = true, dealers = true, carriers = true, trading = true,
        traders = true, exchange = true, group = true, collective = true,
        cooperative = true, community = true, charter = true, union = true,
        council = true, commons = true, settlement = true,
    }
    local TAG_STOPWORDS = {
        the = true, of = true, and_ = true, ["&"] = true, sons = true,
        co = true, ["co."] = true, road = true, highway = true, route = true,
    }

    Internal.DEFAULT_QUALIFIERS = DEFAULT_QUALIFIERS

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
            if state and chosen then state.leaderSurname = chosen end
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
                if seg.possessive then val = formatPossessive(val) end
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
            if tpl then name = renderCompiledTemplate(tpl, pool, seed, options, state) end
        end
        if not name then
            local first = pick(pool.first, seed, "first") or "Cedar"
            local second = pick(pool.second, seed, "second") or "Watch"
            name = (string.lower(first) == string.lower(second)) and first or (first .. " " .. second)
        end
        name = ensureLeadingArticle(name, pool.article == true)
        if #name > FactionNames.MAX_NAME_LENGTH then
            name = trimAndCollapse(string.sub(name, 1, FactionNames.MAX_NAME_LENGTH))
        end
        return name
    end

    local function enrichGeoOptions(options)
        if type(options) ~= "table" or options.location == nil then return options end
        if options.geoPlace ~= nil or options.geoRoute ~= nil then return options end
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
        if count <= 2 then return cleaned end

        local finish = count
        while finish > 2 and SHORT_NAME_STOP_SUFFIXES[string.lower(scratchTokens[finish])] do
            finish = finish - 1
        end
        if finish == count then
            if count >= 4 and scratchTokens[2] == "&" and string.lower(scratchTokens[3]) == "sons" then
                finish = 3
            elseif hasArticle and count >= 3 then
                return body
            end
        end
        local result = table.concat(scratchTokens, " ", 1, finish)
        return hasArticle and ("The " .. result) or result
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
            return string.sub(scratchTokens[1], 1, 2) .. string.sub(scratchTokens[2], 1, 1)
        else
            return string.sub(scratchTokens[1], 1, 1)
                .. string.sub(scratchTokens[2], 1, 1)
                .. string.sub(scratchTokens[3], 1, 1)
        end
    end

    function Internal.generateFactionNameInternal(archetypeID, seed, options, state)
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
            if not used[string.lower(candidate)] then return candidate end
        end

        local qualifiers = pool.qualifiers or DEFAULT_QUALIFIERS
        local base = stripArticle(candidateFactionName(pool, meta, seed, options, state))
        for i = 1, #qualifiers do
            local q = pick(qualifiers, tostring(seed) .. ":q" .. tostring(i), "qual") or qualifiers[i]
            local qualified = ensureLeadingArticle(q .. " " .. base, pool.article == true)
            if #qualified > FactionNames.MAX_NAME_LENGTH then
                qualified = trimAndCollapse(string.sub(qualified, 1, FactionNames.MAX_NAME_LENGTH))
            end
            if not used[string.lower(qualified)] then return qualified end
        end

        local fallbackNum = (mixHash(FactionNames.Seed("fbnum:" .. tostring(seed))) % 89) + 11
        return ensureLeadingArticle(base .. " #" .. tostring(fallbackNum), pool.article == true)
    end

    function Internal.pickSiteWord(pool, meta, baseWordSet, seed, locationKind)
        local kindSites = locationKind and Geo.SiteCandidatesForKind(locationKind) or nil
        if kindSites and #kindSites > 0 then
            local initial = pick(kindSites, seed, "ksite")
            local tmpWords = {}
            extractWordsIntoArray(initial, tmpWords)
            if initial and not sharesPrecomputedWord(baseWordSet, tmpWords) then return initial end
            for i = 1, #kindSites do
                extractWordsIntoArray(kindSites[i], tmpWords)
                if not sharesPrecomputedWord(baseWordSet, tmpWords) then return kindSites[i] end
            end
        end
        local sites = pool.site
        local siteWords = meta.siteWords
        local initialIdx = (mixHash(FactionNames.Seed("site:" .. tostring(seed))) % #sites) + 1
        if not sharesPrecomputedWord(baseWordSet, siteWords[initialIdx]) then return sites[initialIdx] end
        local startIdx = (mixHash(FactionNames.Seed("site_alt:" .. tostring(seed))) % #sites) + 1
        for offset = 0, #sites - 1 do
            local idx = ((startIdx - 1 + offset) % #sites) + 1
            if not sharesPrecomputedWord(baseWordSet, siteWords[idx]) then return sites[idx] end
        end
        return sites[initialIdx] or "Camp"
    end
end
