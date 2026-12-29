-- Runtime gossip ring (PC_RingCache), rumor emission, rendering, and group dedup
-- for PsychopatzGossip (E7A Boy-Scout <= 220 LOC slice; zero table.remove shifts).
-- Kahlua2-safe Lua 5.1.

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

local Runtime = {}

function Runtime.attach(Gossip, copy)
    Gossip._recentRing = Gossip._recentRing or RingCache.NewList(Gossip.MAX_RECENT)
    Gossip._recentTemplateRing = Gossip._recentTemplateRing or RingCache.NewList(Gossip.MAX_RECENT_TEMPLATES)
    Gossip._recent = Gossip._recent or {}
    Gossip._recentTemplateIDs = Gossip._recentTemplateIDs or {}
    Gossip._spokenByGroup = Gossip._spokenByGroup or {}

    function Gossip._recordRecentTemplate(id)
        if not id then return end
        Gossip._recentTemplateRing:Push(id)
        Gossip._recentTemplateRing:ToArray(Gossip._recentTemplateIDs)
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
            code = entry.code, id = entry.id, event = entry.event,
            topic = entry.topic, sentiment = entry.sentiment,
            tone = entry.tone, args = args,
        }
    end

    function Gossip.Emit(spec)
        if type(spec) ~= "table" then return nil, "invalid_gossip_spec" end
        local event = string.lower(tostring(spec.event or spec.topic or ""))
        if event == "" then return nil, "gossip_event_required" end
        local args = type(spec.args) == "table" and copy(spec.args) or {}
        local template = Gossip.SelectTemplate(event, spec.seed or spec.timestamp or 1, spec.salt or spec.factID, {
            sentiment = spec.sentiment, tone = spec.tone,
            speakerClass = spec.speakerClass, tag = spec.tag, context = spec.context or args,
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
            args = args, text = rendered,
            settlementID = spec.settlementID and tostring(spec.settlementID) or nil,
            actorID = spec.actorID and tostring(spec.actorID) or nil,
            factID = spec.factID and tostring(spec.factID) or ("gossip:" .. tostring(event) .. ":" .. tostring(Gossip._serial)),
            timestamp = ts, expiresAt = ts + ttlHours, hops = tonumber(spec.hops) or 0,
        }
        -- Deduplicate identical active factIDs in place on ring scan; push new record O(1).
        local ring = Gossip._recentRing
        for i = 1, ring:Len() do
            local existing = ring:At(i)
            if type(existing) == "table" and existing.factID == record.factID then
                existing._superseded = true
            end
        end
        ring:Push(record)
        local raw = ring:ToArray()
        local out, n = Gossip._recent, 0
        for i = 1, #raw do
            if type(raw[i]) == "table" and raw[i]._superseded ~= true then
                n = n + 1
                out[n] = raw[i]
            end
        end
        for i = #out, n + 1, -1 do out[i] = nil end
        return record
    end

    function Gossip.MarkSpoken(factID, groupKey, nowHours)
        local fid = tostring(factID or "")
        if fid == "" then return false end
        local gKey = tostring(groupKey or "global")
        local map = Gossip._spokenByGroup[gKey]
        if not map then map = {}; Gossip._spokenByGroup[gKey] = map end
        map[fid] = tonumber(nowHours) or 0
        return true
    end

    function Gossip.HasGroupSpoken(factID, groupKey)
        local fid = tostring(factID or "")
        if fid == "" then return false end
        local map = Gossip._spokenByGroup[tostring(groupKey or "global")]
        return type(map) == "table" and map[fid] ~= nil
    end

    function Gossip.PickFreshRumor(options)
        options = type(options) == "table" and options or {}
        local groupKey = tostring(options.groupKey or "global")
        local nowHours = tonumber(options.nowHours)
        local domainFilter = options.domain and string.lower(tostring(options.domain)) or nil
        local mark = options.markSpoken == true

        for i = #Gossip._recent, 1, -1 do
            local rec = Gossip._recent[i]
            if type(rec) == "table" and type(rec.text) == "string" and rec.text ~= "" then
                local expired = nowHours ~= nil and tonumber(rec.expiresAt) ~= nil and nowHours > tonumber(rec.expiresAt)
                local matchesDomain = (not domainFilter) or string.lower(tostring(rec.domain or "world")) == domainFilter
                if not expired and matchesDomain and not Gossip.HasGroupSpoken(rec.factID, groupKey) then
                    if mark then Gossip.MarkSpoken(rec.factID, groupKey, nowHours or rec.timestamp or 0) end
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
            local expired = nowHours ~= nil and tonumber(rec.expiresAt) ~= nil and nowHours > tonumber(rec.expiresAt)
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
        Gossip._recentRing:Clear()
        Gossip._recentTemplateRing:Clear()
        Gossip._recent = {}
        Gossip._spokenByGroup = {}
        Gossip._recentTemplateIDs = {}
    end
end

return Runtime
