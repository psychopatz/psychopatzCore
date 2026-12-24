-- Self-registering narrative gossip template, topic, and rumor ring built on
-- top of PsychopatzWorldKnowledge. Shared by ProjectHoomans, DynamicTrading,
-- and any future addon so mods register variants effortlessly with zero duplication.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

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
Gossip._recent = Gossip._recent or {}
Gossip._spokenByGroup = Gossip._spokenByGroup or {}
Gossip._recentTemplateIDs = Gossip._recentTemplateIDs or {}
Gossip._serial = tonumber(Gossip._serial) or 0

local function sortTopicById(a, b)
    return tostring(a.id) < tostring(b.id)
end

local function stableHash(text)
    local hash = 5381
    text = tostring(text or "")
    for i = 1, #text do
        hash = ((hash * 33) + string.byte(text, i)) % 2147483647
    end
    return hash
end

local function copy(value, depth)
    depth = depth or 0
    if type(value) ~= "table" or depth >= 3 then return value end
    local out = {}
    for k, v in pairs(value) do
        out[k] = copy(v, depth + 1)
    end
    return out
end

local function normalizeStringList(raw, limit)
    if raw == nil then return nil end
    if type(raw) ~= "table" then return nil, "string_list_required" end
    local out = {}
    local seen = {}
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

-- Topics are declarative namespaces that mods register variants under.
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
            if fk ~= "" then
                Gossip._factKindToTopic[fk] = id
            end
        end
    end
    if def.isBanter == true then
        local exists = false
        for i = 1, #Gossip._banter do
            if Gossip._banter[i].topic == id then
                Gossip._banter[i] = {
                    topic = id,
                    subjectLabel = tostring(def.subjectLabel or def.label or id),
                    maxDepth = tonumber(def.maxDepth) or 1,
                }
                exists = true
                break
            end
        end
        if not exists then
            Gossip._banter[#Gossip._banter + 1] = {
                topic = id,
                subjectLabel = tostring(def.subjectLabel or def.label or id),
                maxDepth = tonumber(def.maxDepth) or 1,
            }
        end
    end
    return true, def
end

function Gossip.ResolveTopicForFactKind(factKind)
    if factKind == nil then return nil end
    return Gossip._factKindToTopic[tostring(factKind)]
end

function Gossip.ListBanter()
    local out = {}
    for i = 1, #Gossip._banter do
        out[i] = copy(Gossip._banter[i])
    end
    return out
end

function Gossip.GetTopic(id)
    local def = Gossip._topics[string.lower(tostring(id or ""))]
    return def and copy(def) or nil
end

function Gossip.ListTopics()
    local out = {}
    for _, def in pairs(Gossip._topics) do
        out[#out + 1] = copy(def)
    end
    PC_Util.sort(out, sortTopicById)
    return out
end

-- Register a gossip template / variant. Supports both explicit numeric codes
-- (for compact MP wire packets) and auto-assigned hashes when omitted.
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
    then
        return false, "invalid_gossip_identity"
    end
    local code
    if definition.code ~= nil then
        local num = tonumber(definition.code)
        code = math.floor(num or 0)
        if not num or code ~= num or code < 1 or code > 65535 then
            return false, "invalid_gossip_code"
        end
    else
        -- Auto-assign stable high-range code (40000..65535) for addons.
        local candidate = 40000 + (stableHash(id) % 25535)
        local tries = 0
        while Gossip._byCode[candidate] and Gossip._byCode[candidate].id ~= id and tries < 256 do
            candidate = 40000 + ((candidate - 40000 + 1) % 25535)
            tries = tries + 1
        end
        code = candidate
    end
    if Gossip._byID[id] and options.override ~= true then
        return false, "duplicate_gossip_id_or_code"
    end
    if Gossip._byCode[code] and Gossip._byCode[code].id ~= id then
        return false, "duplicate_gossip_id_or_code"
    end
    local speakerClasses, scErr = normalizeStringList(definition.speakerClasses, 8)
    if scErr then return false, scErr end
    local arguments, argErr = normalizeStringList(definition.arguments or {}, 8)
    if argErr then return false, "invalid_gossip_arguments" end
    local tags = normalizeStringList(definition.tags, 12)
    local entry = {
        id = id,
        code = code,
        event = event,
        topic = string.lower(tostring(definition.topic or event)),
        mod = tostring(definition.mod or "core"),
        sentiment = sentiment,
        tone = tone,
        speakerClasses = speakerClasses,
        arguments = arguments or {},
        tags = tags,
        textSource = definition.textSource,
        textKey = textKey,
        fallbackText = fallbackText,
        condition = type(definition.condition) == "function" and definition.condition or nil,
        weight = math.max(1, math.min(10000, math.floor(tonumber(definition.weight) or 1))),
    }
    Gossip._byID[id] = entry
    Gossip._byCode[code] = entry
    Gossip._list[#Gossip._list + 1] = entry
    local bucket = Gossip._byEvent[event]
    if not bucket then
        bucket = {}
        Gossip._byEvent[event] = bucket
    end
    bucket[#bucket + 1] = entry
    if not Gossip._topics[entry.topic] then
        Gossip.RegisterTopic(entry.topic, { defaultSentiment = sentiment })
    end
    return true, entry
end

function Gossip.GetTemplate(idOrCode)
    if type(idOrCode) == "number" then return Gossip._byCode[idOrCode] end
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
    if type(criteria) == "string" then
        criteria = { event = criteria }
    end
    criteria = type(criteria) == "table" and criteria or {}
    local candidates = Gossip._list
    if criteria.event ~= nil then
        candidates = Gossip._byEvent[string.lower(tostring(criteria.event))] or {}
    end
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
        event = event,
        sentiment = filters.sentiment,
        tone = filters.tone,
        speakerClass = filters.speakerClass,
        mod = filters.mod,
        tag = filters.tag,
        context = filters.context,
    })
    local totalWeight = 0
    local recentSet = {}
    for i = 1, #(Gossip._recentTemplateIDs or {}) do
        recentSet[Gossip._recentTemplateIDs[i]] = true
    end
    local freshCandidates = {}
    for i = 1, #candidates do
        if not recentSet[candidates[i].id] then
            freshCandidates[#freshCandidates + 1] = candidates[i]
        end
    end
    local pool = (#freshCandidates > 0) and freshCandidates or candidates
    for i = 1, #pool do
        totalWeight = totalWeight + pool[i].weight
    end
    if totalWeight <= 0 then return nil end
    local roll
    if type(filters.rangeFn) == "function" then
        roll = filters.rangeFn(seed, "core:gossip:" .. tostring(event) .. ":" .. tostring(salt or ""), 1, totalWeight)
    else
        roll = (stableHash(tostring(seed or 1) .. "|" .. tostring(event) .. "|" .. tostring(salt or "")) % totalWeight) + 1
    end
    local picked = pool[#pool]
    for i = 1, #pool do
        local entry = pool[i]
        if roll <= entry.weight then
            picked = entry
            break
        end
        roll = roll - entry.weight
    end
    if picked and picked.id then
        Gossip._recentTemplateIDs[#Gossip._recentTemplateIDs + 1] = picked.id
        while #Gossip._recentTemplateIDs > Gossip.MAX_RECENT_TEMPLATES do
            table.remove(Gossip._recentTemplateIDs, 1)
        end
    end
    return picked
end

function Gossip.RenderText(templateText, arguments)
    local out = tostring(templateText or "")
    if type(arguments) ~= "table" then return out end
    out = string.gsub(out, "{([%w_%.]+)}", function(key)
        local v = arguments[key]
        if v == nil then return "{" .. key .. "}" end
        return tostring(v)
    end)
    return out
end

function Gossip.RenderTemplate(template, arguments, textResolver)
    local entry = type(template) == "table" and template or Gossip.GetTemplate(template)
    if not entry then return nil, "unknown_gossip_template" end
    local raw = nil
    if type(textResolver) == "function" and entry.textKey ~= "" then
        raw = textResolver(entry)
    end
    if (not raw or raw == "") and entry.textKey ~= "" and type(getText) == "function" then
        local ok, value = pcall(getText, entry.textKey)
        if ok and value and value ~= "" and value ~= entry.textKey then
            raw = tostring(value)
        end
    end
    if not raw or raw == "" then
        raw = entry.fallbackText ~= "" and entry.fallbackText or entry.textKey
    end
    return Gossip.RenderText(raw, arguments), nil, entry
end

function Gossip.BuildPacket(template, arguments)
    local entry = type(template) == "table" and template or Gossip.GetTemplate(template)
    if not entry then return nil, "unknown_gossip_template" end
    local args = {}
    if type(arguments) == "table" then
        for i = 1, #(entry.arguments or {}) do
            local k = entry.arguments[i]
            if arguments[k] ~= nil then args[k] = tostring(arguments[k]) end
        end
        if #(entry.arguments or {}) == 0 then
            for k, v in pairs(arguments) do
                if v ~= nil then args[tostring(k)] = tostring(v) end
            end
        end
    end
    return {
        code = entry.code,
        id = entry.id,
        event = entry.event,
        topic = entry.topic,
        sentiment = entry.sentiment,
        tone = entry.tone,
        args = args,
    }
end

-- Record a grounded gossip occurrence into the bounded ring and optionally
-- select a matching variant line ready for conversation / ambient display.
function Gossip.Emit(spec)
    if type(spec) ~= "table" then return nil, "invalid_gossip_spec" end
    local event = string.lower(tostring(spec.event or spec.topic or ""))
    if event == "" then return nil, "gossip_event_required" end
    local args = type(spec.args) == "table" and copy(spec.args) or {}
    local template = Gossip.SelectTemplate(event, spec.seed or spec.timestamp or 1, spec.salt or spec.factID, {
        sentiment = spec.sentiment,
        tone = spec.tone,
        speakerClass = spec.speakerClass,
        tag = spec.tag,
        context = spec.context or args,
    })
    local rendered = template and Gossip.RenderTemplate(template, args) or spec.fallbackText
    Gossip._serial = (tonumber(Gossip._serial) or 0) + 1
    local ts = tonumber(spec.timestamp) or 0
    local ttlHours = math.max(1, tonumber(spec.ttlHours) or Gossip.DEFAULT_TTL_HOURS)
    local topicDef = Gossip._topics[template and template.topic or event]
    local record = {
        event = event,
        topic = template and template.topic or event,
        domain = (topicDef and topicDef.domain) or tostring(spec.domain or "world"),
        templateID = template and template.id or nil,
        code = template and template.code or nil,
        sentiment = template and template.sentiment or tostring(spec.sentiment or "neutral"),
        args = args,
        text = rendered,
        settlementID = spec.settlementID and tostring(spec.settlementID) or nil,
        actorID = spec.actorID and tostring(spec.actorID) or nil,
        factID = spec.factID and tostring(spec.factID) or ("gossip:" .. tostring(event) .. ":" .. tostring(Gossip._serial)),
        timestamp = ts,
        expiresAt = ts + ttlHours,
        hops = tonumber(spec.hops) or 0,
    }
    -- Deduplicate identical active factIDs in the ring
    for i = #Gossip._recent, 1, -1 do
        if Gossip._recent[i] and Gossip._recent[i].factID == record.factID then
            table.remove(Gossip._recent, i)
        end
    end
    Gossip._recent[#Gossip._recent + 1] = record
    while #Gossip._recent > Gossip.MAX_RECENT do
        table.remove(Gossip._recent, 1)
    end
    return record
end

function Gossip.MarkSpoken(factID, groupKey, nowHours)
    local fid = tostring(factID or "")
    if fid == "" then return false end
    local gKey = tostring(groupKey or "global")
    local map = Gossip._spokenByGroup[gKey]
    if not map then
        map = {}
        Gossip._spokenByGroup[gKey] = map
    end
    map[fid] = tonumber(nowHours) or 0
    return true
end

function Gossip.HasGroupSpoken(factID, groupKey)
    local fid = tostring(factID or "")
    if fid == "" then return false end
    local gKey = tostring(groupKey or "global")
    local map = Gossip._spokenByGroup[gKey]
    return type(map) == "table" and map[fid] ~= nil
end

-- Picks the newest fresh, unexpired, unspoken grounded rumor for `groupKey`.
-- Returns nil when no fresh grounded rumor exists (so ambient banter never
-- falls back to repetitive vague gossip when nothing actually happened).
function Gossip.PickFreshRumor(options)
    options = type(options) == "table" and options or {}
    local groupKey = tostring(options.groupKey or "global")
    local nowHours = tonumber(options.nowHours)
    local domainFilter = options.domain and string.lower(tostring(options.domain)) or nil
    local mark = options.markSpoken == true

    for i = #Gossip._recent, 1, -1 do
        local rec = Gossip._recent[i]
        if type(rec) == "table" and type(rec.text) == "string" and rec.text ~= "" then
            local expired = nowHours ~= nil and tonumber(rec.expiresAt) ~= nil
                and nowHours > tonumber(rec.expiresAt)
            local matchesDomain = (not domainFilter)
                or string.lower(tostring(rec.domain or "world")) == domainFilter
            if not expired and matchesDomain and not Gossip.HasGroupSpoken(rec.factID, groupKey) then
                if mark then
                    Gossip.MarkSpoken(rec.factID, groupKey, nowHours or rec.timestamp or 0)
                end
                return copy(rec)
            end
        end
    end
    return nil
end

function Gossip.GetRecent(criteria)
    criteria = type(criteria) == "table" and criteria or {}
    local limit = math.max(1, math.min(Gossip.MAX_RECENT, tonumber(criteria.limit) or 10))
    local nowHours = tonumber(criteria.nowHours)
    local out = {}
    for i = #Gossip._recent, 1, -1 do
        local rec = Gossip._recent[i]
        local expired = nowHours ~= nil and tonumber(rec.expiresAt) ~= nil
            and nowHours > tonumber(rec.expiresAt)
        local ok = (not expired)
            and (not criteria.event or rec.event == string.lower(tostring(criteria.event)))
            and (not criteria.topic or rec.topic == string.lower(tostring(criteria.topic)))
            and (not criteria.domain or string.lower(tostring(rec.domain or "")) == string.lower(tostring(criteria.domain)))
            and (not criteria.settlementID or rec.settlementID == tostring(criteria.settlementID))
            and (not criteria.actorID or rec.actorID == tostring(criteria.actorID))
        if ok then
            out[#out + 1] = copy(rec)
            if #out >= limit then break end
        end
    end
    return out
end

function Gossip.ClearRecent()
    Gossip._recent = {}
    Gossip._spokenByGroup = {}
    Gossip._recentTemplateIDs = {}
end

return Gossip
