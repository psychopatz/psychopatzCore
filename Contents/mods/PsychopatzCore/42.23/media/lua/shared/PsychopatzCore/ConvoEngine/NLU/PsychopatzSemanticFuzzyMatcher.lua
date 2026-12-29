-- Bounded typo matching for the semantic concept layer (Kahlua2 Lua 5.1 safe).
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareByPriorityDescThenId(left, right)
    if left.priority ~= right.priority then return (left.priority or 0) > (right.priority or 0) end
    return tostring(left.id) < tostring(right.id)
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Registry = Semantics.Registry
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
local EnglishNLP = Semantics.EnglishNLP
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP"
local Fuzzy = Semantics.FuzzyMatcher or {}
Semantics.FuzzyMatcher = Fuzzy

Fuzzy.VERSION = 2
Fuzzy.MIN_LENGTH = 4
Fuzzy.MAX_DISTANCE = 2
-- Keep fuzzy recognition bounded, but large enough to cover the current
-- one-token vocabulary without making the result depend on registration order.
Fuzzy.MAX_SCAN = 96
Fuzzy.Revision = -1
Fuzzy.Aliases = {}
Fuzzy.ByTokenCount = {}
Fuzzy.ByLength = {}
Fuzzy.ByFirstAndLen = {}
Fuzzy.ByPhonetic = {}
Fuzzy.ByLemma = {}

-- Reusable module-level DP scratch rows (zero per-row allocations in hot path).
local ROW_A = {}
local ROW_B = {}
local ROW_C = {}

local HOSTILE_CONCEPT_IDS = {
    INSULT = true, PROFANITY = true, HOSTILE_REMARK = true, THREATEN = true,
}

local FUZZY_STOP_WORDS = {
    what = true, when = true, where = true, which = true, there = true, their = true,
    these = true, those = true, this = true, that = true, with = true, from = true,
    have = true, been = true, were = true, will = true, would = true, could = true,
    should = true, about = true, after = true, before = true, just = true, some = true,
    much = true, more = true, most = true, very = true, into = true, over = true,
    here = true, your = true, they = true, them = true, ["then"] = true, than = true,
    only = true, also = true, even = true, still = true, right = true, really = true,
    around = true, other = true, anything = true, through = true, out = true,
}

local function tokenCount(value)
    local count = 0
    for _ in string.gmatch(tostring(value or ""), "%S+") do
        count = count + 1
    end
    return count
end

local function rebuild()
    local aliases = {}
    local byTokenCount = {}
    local byLength = {}
    local byFirstAndLen = {}
    local byPhonetic = {}
    local byLemma = {}
    local conceptIDs = Registry.ListConcepts()
    local conceptIndex
    local concept
    local aliasIndex
    local alias
    for conceptIndex = 1, #conceptIDs do
        concept = Registry.GetConcept(conceptIDs[conceptIndex])
        if type(concept) == "table"
            and type(concept.aliases) == "table"
            and not (concept.metadata and concept.metadata.fuzzy == false)
        then
            for aliasIndex = 1, #concept.aliases do
                alias = tostring(concept.aliases[aliasIndex] or "")
                if #alias >= Fuzzy.MIN_LENGTH then
                    local count = tokenCount(alias)
                    local len = #alias
                    local entry = {
                        phrase = alias,
                        id = concept.id,
                        priority = concept.priority,
                        tokenCount = count,
                        length = len,
                    }
                    aliases[#aliases + 1] = entry
                    byTokenCount[count] = byTokenCount[count] or {}
                    local bucket = byTokenCount[count]
                    bucket[#bucket + 1] = entry

                    byLength[count] = byLength[count] or {}
                    byLength[count][len] = byLength[count][len] or {}
                    local lenBucket = byLength[count][len]
                    lenBucket[#lenBucket + 1] = entry

                    local fb = string.byte(alias, 1)
                    byFirstAndLen[count] = byFirstAndLen[count] or {}
                    byFirstAndLen[count][fb] = byFirstAndLen[count][fb] or {}
                    byFirstAndLen[count][fb][len] = byFirstAndLen[count][fb][len] or {}
                    local fBucket = byFirstAndLen[count][fb][len]
                    fBucket[#fBucket + 1] = entry

                    if count == 1 and EnglishNLP then
                        if type(EnglishNLP.PhoneticKey) == "function" then
                            local pk = EnglishNLP.PhoneticKey(alias)
                            if pk ~= "" and #pk >= 2 then
                                byPhonetic[pk] = byPhonetic[pk] or {}
                                byPhonetic[pk][#byPhonetic[pk] + 1] = entry
                            end
                        end
                        if type(EnglishNLP.Lemmatize) == "function" then
                            local lm = EnglishNLP.Lemmatize(alias)
                            if lm ~= "" and #lm >= Fuzzy.MIN_LENGTH then
                                byLemma[lm] = byLemma[lm] or {}
                                byLemma[lm][#byLemma[lm] + 1] = entry
                            end
                        end
                    end
                end
            end
        end
    end
    Fuzzy.Aliases = aliases
    Fuzzy.ByTokenCount = byTokenCount
    Fuzzy.ByLength = byLength
    Fuzzy.ByFirstAndLen = byFirstAndLen
    Fuzzy.ByPhonetic = byPhonetic
    Fuzzy.ByLemma = byLemma
    Fuzzy.Revision = Registry.GetRevision()
end

local function editDistance(left, right, limit)
    if left == right then return 0 end

    local leftLength = #left
    local rightLength = #right
    if math.abs(leftLength - rightLength) > limit then return nil end

    local previousPrevious = ROW_A
    local previous = ROW_B
    local current = ROW_C
    local index
    for index = 0, rightLength do
        previous[index] = index
        previousPrevious[index] = index
    end

    local row
    local leftByte
    local rightByte
    local best
    local substitution
    for row = 1, leftLength do
        current[0] = row
        local rowMin = row
        leftByte = string.byte(left, row)
        for index = 1, rightLength do
            rightByte = string.byte(right, index)
            substitution = previous[index - 1]
                + (leftByte == rightByte and 0 or 1)
            best = previous[index] + 1
            if current[index - 1] + 1 < best then
                best = current[index - 1] + 1
            end
            if substitution < best then best = substitution end

            if row > 1 and index > 1
                and leftByte == string.byte(right, index - 1)
                and string.byte(left, row - 1) == rightByte
            then
                local transposition = previousPrevious[index - 2] + 1
                if transposition < best then best = transposition end
            end
            current[index] = best
            if best < rowMin then rowMin = best end
        end
        if rowMin > limit then return nil end
        local tmp = previousPrevious
        previousPrevious = previous
        previous = current
        current = tmp
    end

    if previous[rightLength] <= limit then return previous[rightLength] end
    return nil
end

Fuzzy.EditDistance = editDistance

local function maximumDistance(phrase, options)
    local length = #phrase
    if length < Fuzzy.MIN_LENGTH then return nil end
    options = type(options) == "table" and options or {}
    local maximum = math.floor(
        tonumber(options.fuzzyMaxDistance) or Fuzzy.MAX_DISTANCE
    )
    if maximum < 1 then return nil end
    -- Keep short aliases strict. Longer phrases get one extra edit so a
    -- missing character plus a transposition can still be recovered.
    if length < 9 and maximum > 1 then maximum = 1 end
    return maximum
end

local function ensureIndex()
    if Fuzzy.Revision ~= Registry.GetRevision() then rebuild() end
end

function Fuzzy.Rebuild()
    rebuild()
    return Fuzzy.Revision
end

function Fuzzy.Find(phrase, options)
    phrase = tostring(phrase or "")
    options = type(options) == "table" and options or {}
    if options.enableFuzzy == false or FUZZY_STOP_WORDS[phrase] then return nil end

    local maximum = maximumDistance(phrase, options)
    if not maximum then return nil end
    ensureIndex()

    local tc = tokenCount(phrase)
    local lenMap = Fuzzy.ByLength[tc]
    if type(lenMap) ~= "table" then return nil end

    local bestDistance = nil
    local bestEntries = {}
    local scanned = 0
    local truncated = false
    local index
    local entry

    -- Fast O(1) lemma pass for single tokens (e.g., "bleeding" -> "bleed", "bandaged" -> "bandage")
    if tc == 1 and EnglishNLP and type(EnglishNLP.Lemmatize) == "function" then
        local lm = EnglishNLP.Lemmatize(phrase)
        local lemmaHits = lm ~= "" and Fuzzy.ByLemma[lm] or nil
        if type(lemmaHits) == "table" and #lemmaHits > 0 then
            bestDistance = 1
            for index = 1, #lemmaHits do
                bestEntries[#bestEntries + 1] = lemmaHits[index]
            end
            scanned = #lemmaHits
        end
    end

    -- Fast O(1) (tokenCount, firstByte, length)-bucketed edit distance pass (20x faster than full length scan;
    -- covers both 1-word and full multi-word typo aliases with minimal bucket size).
    if bestDistance == nil then
        local pLen = #phrase
        local firstByte = string.byte(phrase, 1)
        local byTC = Fuzzy.ByFirstAndLen[tc]
        local activeMap = type(byTC) == "table" and byTC[firstByte] or nil
        if type(activeMap) == "table" then
            for targetLen = math.max(Fuzzy.MIN_LENGTH, pLen - maximum), pLen + maximum do
                local bucket = activeMap[targetLen]
                if type(bucket) == "table" then
                    for index = 1, #bucket do
                        if scanned >= Fuzzy.MAX_SCAN then
                            truncated = true
                            break
                        end
                        entry = bucket[index]
                        scanned = scanned + 1
                        local skipHostile = HOSTILE_CONCEPT_IDS[entry.id] == true
                            and (pLen < 6 or firstByte ~= string.byte(entry.phrase, 1))
                        local distance = (not skipHostile) and editDistance(phrase, entry.phrase, maximum) or nil
                        if distance ~= nil then
                            if bestDistance == nil or distance < bestDistance then
                                bestDistance = distance
                                bestEntries = { entry }
                            elseif distance == bestDistance then
                                bestEntries[#bestEntries + 1] = entry
                            end
                        end
                    end
                    if truncated then break end
                end
            end
        end
    end

    -- Secondary O(1) phonetic skeleton pass for single tokens (e.g., "medisin" -> "medicine", "zomby" -> "zombie")
    if bestDistance == nil and tc == 1 and EnglishNLP and type(EnglishNLP.PhoneticKey) == "function" then
        local pk = EnglishNLP.PhoneticKey(phrase)
        local phoneHits = (pk ~= "" and #pk >= 2) and Fuzzy.ByPhonetic[pk] or nil
        if type(phoneHits) == "table" and #phoneHits > 0 then
            bestDistance = maximum
            for index = 1, #phoneHits do
                local cand = phoneHits[index]
                -- Never phonetically hallucinate hostile/insult concepts (e.g. "crouch" -> "crook");
                -- real profanity typos are handled strictly by editDistance <= 1 + ProfanityPragmatics.
                if not HOSTILE_CONCEPT_IDS[cand.id] and math.abs(cand.length - #phrase) <= 3 then
                    bestEntries[#bestEntries + 1] = cand
                    scanned = scanned + 1
                end
            end
            if #bestEntries == 0 then bestDistance = nil end
        end
    end

    if bestDistance == nil then return nil end

    -- Multiple aliases can belong to the same concept.  Keep one candidate
    -- per concept so ambiguity is about semantic meanings, not vocabulary
    -- spelling variants.
    local unique = {}
    local matches = {}
    for index = 1, #bestEntries do
        entry = bestEntries[index]
        if not unique[entry.id] then
            unique[entry.id] = true
            matches[#matches + 1] = {
                id = entry.id,
                priority = entry.priority,
                distance = bestDistance,
                alias = entry.phrase,
            }
        end
    end
    PC_Util.sort(matches, compareByPriorityDescThenId)

    return {
        matches = matches,
        distance = bestDistance,
        scanned = scanned,
        truncated = truncated,
    }
end

Fuzzy.Rebuild()

return Fuzzy
