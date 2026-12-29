-- Bounded edit-distance (<= 2) proper-noun entity linker.
-- Canonicalizes misspelled NPC names, Knox Country towns, and known factions
-- strictly against a caller-provided candidate list (zero global scans).
-- Kahlua2-safe Lua 5.1; iterative DP matrix, zero closures.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Linker = PsychopatzCore.ConvoEngine.NLU.FuzzyEntityLinker or {}
PsychopatzCore.ConvoEngine.NLU.FuzzyEntityLinker = Linker

Linker.VERSION = 1
Linker.MAX_DISTANCE = 2

local DEFAULT_KNOX_TOWNS = {
    "Muldraugh", "West Point", "Rosewood", "Riverside", "Louisville",
    "March Ridge", "Ekron", "Fallas Lake", "Brandenburg", "Irvington",
}

local function normLower(s)
    if type(s) ~= "string" then return "" end
    s = string.lower(s)
    s = string.gsub(s, "[^a-z0-9%s]", "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

-- Iterative Levenshtein distance with early exit when > maxDist.
function Linker.EditDistance(a, b, maxDist)
    a = normLower(a)
    b = normLower(b)
    local la = #a
    local lb = #b
    if a == b then return 0 end
    local limit = tonumber(maxDist) or Linker.MAX_DISTANCE
    if math.abs(la - lb) > limit then return limit + 1 end
    if la == 0 then return lb end
    if lb == 0 then return la end

    local prev = {}
    local curr = {}
    for j = 0, lb do prev[j] = j end

    for i = 1, la do
        curr[0] = i
        local rowMin = i
        local ca = string.byte(a, i)
        for j = 1, lb do
            local cb = string.byte(b, j)
            local cost = (ca == cb) and 0 or 1
            local del = prev[j] + 1
            local ins = curr[j - 1] + 1
            local sub = prev[j - 1] + cost
            local best = del
            if ins < best then best = ins end
            if sub < best then best = sub end
            curr[j] = best
            if best < rowMin then rowMin = best end
        end
        if rowMin > limit then return limit + 1 end
        local tmp = prev
        prev = curr
        curr = tmp
    end
    return prev[lb]
end

local function matchInList(token, list, maxDist)
    if type(list) ~= "table" or #token < 4 then return nil, nil end
    local tokLow = normLower(token)
    if tokLow == "" then return nil, nil end

    local bestName = nil
    local bestDist = (tonumber(maxDist) or Linker.MAX_DISTANCE) + 1
    for i = 1, #list do
        local cand = tostring(list[i] or "")
        local candLow = normLower(cand)
        if candLow ~= "" then
            if candLow == tokLow then return cand, 0 end
            local dist = Linker.EditDistance(tokLow, candLow, bestDist - 1)
            if dist < bestDist then
                bestDist = dist
                bestName = cand
            end
        end
    end
    if bestName and bestDist <= (tonumber(maxDist) or Linker.MAX_DISTANCE) then
        return bestName, bestDist
    end
    return nil, nil
end

-- Link a single token against { nearbyNPCNames, knoxTowns, knownFactions }.
-- Returns { canonical, kind, distance } or nil.
function Linker.ResolveToken(token, sources, maxDist)
    sources = type(sources) == "table" and sources or {}
    local limit = tonumber(maxDist) or Linker.MAX_DISTANCE

    local name, dist = matchInList(token, sources.nearbyNPCNames, limit)
    if name then return { canonical = name, kind = "person", distance = dist } end

    local towns = sources.knoxTowns or DEFAULT_KNOX_TOWNS
    name, dist = matchInList(token, towns, limit)
    if name then return { canonical = name, kind = "place", distance = dist } end

    name, dist = matchInList(token, sources.knownFactions, limit)
    if name then return { canonical = name, kind = "faction", distance = dist } end

    return nil
end

-- Scan all tokens in rawText and return matches whose distance is 1..maxDist (or 0 exact).
function Linker.LinkText(rawText, sources, maxDist)
    if type(rawText) ~= "string" or rawText == "" then return {} end
    local matches = {}
    local seen = {}
    for tok in string.gmatch(rawText, "[%a]+") do
        if #tok >= 4 then
            local hit = Linker.ResolveToken(tok, sources, maxDist)
            if hit and not seen[hit.canonical] then
                seen[hit.canonical] = true
                hit.rawToken = tok
                matches[#matches + 1] = hit
            end
        end
    end
    return matches
end

return Linker
