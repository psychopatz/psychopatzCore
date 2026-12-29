-- Self-registering narrative gossip template & topic registry built on top of
-- PsychopatzWorldKnowledge. Shared by ProjectHoomans, DynamicTrading, and addons.
-- Runtime ring/rendering lives in PsychopatzGossip_Runtime.lua (<= 285 LOC).
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local GossipRuntime = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip_Runtime"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Gossip = PsychopatzCore.Gossip or {}

local Gossip = PsychopatzCore.Gossip

Gossip.VERSION = 2
Gossip.MAX_RECENT = 64
Gossip.DEFAULT_TTL_HOURS = 48
Gossip.MAX_RECENT_TEMPLATES = 12
Gossip.SENTIMENTS = { positive = true, negative = true, neutral = true, mixed = true }

Gossip._topics = Gossip._topics or {}
Gossip._factKindToTopic = Gossip._factKindToTopic or {}
Gossip._banter = Gossip._banter or {}
Gossip._byID = Gossip._byID or {}
Gossip._byCode = Gossip._byCode or {}
Gossip._byEvent = Gossip._byEvent or {}
Gossip._list = Gossip._list or {}
Gossip._serial = tonumber(Gossip._serial) or 0

local function stableHash(text)
    local hash = 5381
    text = tostring(text or "")
    for i = 1, #text do hash = ((hash * 33) + string.byte(text, i)) % 2147483647 end
    return hash
end

local function copy(value, depth)
    depth = depth or 0
    if type(value) ~= "table" or depth >= 3 then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v, depth + 1) end
    return out
end

local function normalizeStringList(raw, limit)
    if raw == nil then return nil end
    if type(raw) ~= "table" then return nil, "string_list_required" end
    local out, seen = {}, {}
    for i = 1, math.min(#raw, limit or 8) do
        local v = string.lower(tostring(raw[i] or ""))
        if v == "any" then return nil end
        if v ~= "" and not seen[v] then
            seen[v] = true
            out[#out + 1] = v
        end
    end
    return #out > 0 and out or nil
end

function Gossip.RegisterTopic(id, definition)
    id = string.lower(tostring(id or ""))
    if id == "" then return false, "invalid_topic_id" end
    local def = type(definition) == "table" and copy(definition) or {}
    def.id = id
    def.label = tostring(def.label or id)
    def.domain = tostring(def.domain or "world")
    def.defaultSentiment = Gossip.SENTIMENTS[tostring(def.defaultSentiment or "neutral")]
        and tostring(def.defaultSentiment) or "neutral"
    Gossip._topics[id] = def
    if type(def.factKinds) == "table" then
        for i = 1, #def.factKinds do
            local fk = tostring(def.factKinds[i] or "")
            if fk ~= "" then Gossip._factKindToTopic[fk] = id end
        end
    end
    if def.isBanter == true then
        local exists = false
        for i = 1, #Gossip._banter do
            if Gossip._banter[i].topic == id then
                Gossip._banter[i] = { topic = id, subjectLabel = tostring(def.subjectLabel or def.label or id), maxDepth = tonumber(def.maxDepth) or 1 }
                exists = true; break
            end
        end
        if not exists then
            Gossip._banter[#Gossip._banter + 1] = { topic = id, subjectLabel = tostring(def.subjectLabel or def.label or id), maxDepth = tonumber(def.maxDepth) or 1 }
        end
    end
    return true, def
end

function Gossip.ResolveTopicForFactKind(factKind)
    return factKind ~= nil and Gossip._factKindToTopic[tostring(factKind)] or nil
end

function Gossip.ListBanter()
    local out = {}
    for i = 1, #Gossip._banter do out[i] = copy(Gossip._banter[i]) end
    return out
end

function Gossip.GetTopic(id)
    local def = Gossip._topics[string.lower(tostring(id or ""))]
    return def and copy(def) or nil
end

function Gossip.ListTopics()
    local out = {}
    for _, def in pairs(Gossip._topics) do out[#out + 1] = copy(def) end
    PC_Util.sort(out, PC_Util.compareIdAsc)
    return out
end

function Gossip.RegisterTemplate(definition, options)
    options = type(options) == "table" and options or {}
    if type(definition) ~= "table" then return false, "gossip_definition_required" end
    local id = tostring(definition.id or "")
    local event = string.lower(tostring(definition.event or definition.topic or ""))
    local sentiment = string.lower(tostring(definition.sentiment or "neutral"))
    local tone = string.lower(tostring(definition.tone or "casual"))
    local textKey = type(definition.textKey) == "string" and definition.textKey or ""
    local fallbackText = type(definition.fallbackText) == "string" and definition.fallbackText or ""
    if id == "" or event == "" or not Gossip.SENTIMENTS[sentiment]
        or (textKey == "" and fallbackText == "")
    then return false, "invalid_gossip_identity" end

    local code
    if definition.code ~= nil then
        local num = tonumber(definition.code)
        code = math.floor(num or 0)
        if not num or code ~= num or code < 1 or code > 65535 then return false, "invalid_gossip_code" end
    else
        local candidate = 40000 + (stableHash(id) % 25535)
        local tries = 0
        while Gossip._byCode[candidate] and Gossip._byCode[candidate].id ~= id and tries < 256 do
            candidate = 40000 + ((candidate - 40000 + 1) % 25535)
            tries = tries + 1
        end
        code = candidate
    end
    if Gossip._byID[id] and options.override ~= true then return false, "duplicate_gossip_id_or_code" end
    if Gossip._byCode[code] and Gossip._byCode[code].id ~= id then return false, "duplicate_gossip_id_or_code" end

    local speakerClasses, scErr = normalizeStringList(definition.speakerClasses, 8)
    if scErr then return false, scErr end
    local arguments, argErr = normalizeStringList(definition.arguments or {}, 8)
    if argErr then return false, "invalid_gossip_arguments" end
    local tags = normalizeStringList(definition.tags, 12)

    local existing = Gossip._byID[id]
    local entry = {
        id = id, code = code, event = event,
        topic = string.lower(tostring(definition.topic or event)),
        mod = tostring(definition.mod or "core"),
        sentiment = sentiment, tone = tone,
        speakerClasses = speakerClasses, arguments = arguments or {}, tags = tags,
        textSource = definition.textSource, textKey = textKey, fallbackText = fallbackText,
        condition = type(definition.condition) == "function" and definition.condition or nil,
        weight = math.max(1, math.min(10000, math.floor(tonumber(definition.weight) or 1))),
    }
    Gossip._byID[id] = entry
    Gossip._byCode[code] = entry
    if existing then
        for i = 1, #Gossip._list do
            if Gossip._list[i].id == id then Gossip._list[i] = entry; break end
        end
        local oldBucket = Gossip._byEvent[existing.event]
        if oldBucket then
            for i = #oldBucket, 1, -1 do
                if oldBucket[i].id == id then table.remove(oldBucket, i) end
            end
        end
    else
        Gossip._list[#Gossip._list + 1] = entry
    end
    local bucket = Gossip._byEvent[event]
    if not bucket then bucket = {}; Gossip._byEvent[event] = bucket end
    bucket[#bucket + 1] = entry
    if not Gossip._topics[entry.topic] then
        Gossip.RegisterTopic(entry.topic, { defaultSentiment = sentiment })
    end
    return true, entry
end

function Gossip.GetTemplate(idOrCode)
    if type(idOrCode) == "number" then return Gossip._byCode[math.floor(idOrCode)] end
    return Gossip._byID[tostring(idOrCode or "")]
end

local function matchesSpeaker(entry, speakerClass)
    if not speakerClass or not entry.speakerClasses then return true end
    for i = 1, #entry.speakerClasses do
        if entry.speakerClasses[i] == speakerClass then return true end
    end
    return false
end

local function matchesTags(entry, requiredTag)
    if not requiredTag or not entry.tags then return requiredTag == nil end
    for i = 1, #entry.tags do
        if entry.tags[i] == requiredTag then return true end
    end
    return false
end

function Gossip.GetTemplates(criteria)
    if type(criteria) == "string" then criteria = { event = criteria } end
    criteria = type(criteria) == "table" and criteria or {}
    local candidates = criteria.event ~= nil and (Gossip._byEvent[string.lower(tostring(criteria.event))] or {}) or Gossip._list
    local speakerClass = criteria.speakerClass and string.lower(tostring(criteria.speakerClass)) or nil
    local sentiment = criteria.sentiment and string.lower(tostring(criteria.sentiment)) or nil
    local tone = criteria.tone and string.lower(tostring(criteria.tone)) or nil
    local modFilter = criteria.mod and string.lower(tostring(criteria.mod)) or nil
    local requiredTag = criteria.tag and string.lower(tostring(criteria.tag)) or nil
    local out = {}
    for i = 1, #candidates do
        local entry = candidates[i]
        local ok = (not sentiment or entry.sentiment == sentiment)
            and (not tone or entry.tone == tone)
            and (not modFilter or string.lower(entry.mod) == modFilter)
            and matchesSpeaker(entry, speakerClass)
            and matchesTags(entry, requiredTag)
        if ok and entry.condition and criteria.context ~= nil then
            local callOk, condResult = pcall(entry.condition, criteria.context)
            ok = callOk and condResult == true
        end
        if ok then out[#out + 1] = entry end
    end
    return out
end

function Gossip.SelectTemplate(event, seed, salt, filters)
    filters = type(filters) == "table" and filters or {}
    local candidates = Gossip.GetTemplates({
        event = event, sentiment = filters.sentiment, tone = filters.tone,
        speakerClass = filters.speakerClass, mod = filters.mod, tag = filters.tag,
        context = filters.context,
    })
    local pool = candidates
    if filters.skipRecentFilter ~= true then
        local recentSet = {}
        for i = 1, #(Gossip._recentTemplateIDs or {}) do
            recentSet[Gossip._recentTemplateIDs[i]] = true
        end
        local fresh = {}
        for i = 1, #candidates do
            if not recentSet[candidates[i].id] then fresh[#fresh + 1] = candidates[i] end
        end
        if #fresh > 0 then pool = fresh end
    end
    local totalWeight = 0
    for i = 1, #pool do totalWeight = totalWeight + pool[i].weight end
    if totalWeight <= 0 then return nil end
    local roll
    if type(filters.rangeFn) == "function" then
        roll = filters.rangeFn(seed, filters.rangeSalt or ("core:gossip:" .. tostring(event) .. ":" .. tostring(salt or "")), 1, totalWeight)
    else
        roll = (stableHash(tostring(seed or 1) .. "|" .. tostring(event) .. "|" .. tostring(salt or "")) % totalWeight) + 1
    end
    local picked = pool[#pool]
    for i = 1, #pool do
        if roll <= pool[i].weight then picked = pool[i]; break end
        roll = roll - pool[i].weight
    end
    if picked and picked.id and filters.skipRecentFilter ~= true then
        Gossip._recordRecentTemplate(picked.id)
    end
    return picked
end

GossipRuntime.attach(Gossip, copy)

return Gossip
