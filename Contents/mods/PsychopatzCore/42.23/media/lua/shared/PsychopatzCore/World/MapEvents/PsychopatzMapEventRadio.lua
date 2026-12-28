-- Declarative Radio Conversation & Lifecycle Executor for MapEventTypes (PsychopatzCore).
--
-- Matches incoming ephemeral radio signals against self-registered MapEventTypes
-- definitions, compiles flat choices OR multi-node graphs, interpolates i18n text
-- and tokens ({callerName}, {locText}, {freqTag}), executes declarative serverAction
-- and pinEvent hooks, and dispatches pinTrigger ("hail" / "intercept") + onServerAction.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local MapEventTypes = PsychopatzCore and PsychopatzCore.MapEventTypes
    or require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

PsychopatzCore = PsychopatzCore or {}
local EventRadio = PsychopatzCore.MapEventRadio or {}
PsychopatzCore.MapEventRadio = EventRadio

local function normalizeLower(v)
    local s = tostring(v or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return string.lower(s)
end

local function listContainsNormalized(list, value)
    if type(list) ~= "table" or value == "" then return false end
    for i = 1, #list do
        if normalizeLower(list[i]) == value then
            return true
        end
    end
    return false
end

local function buildTokens(entry, sigMeta)
    local payload = type(entry) == "table" and type(entry.payload) == "table" and entry.payload or {}
    local locText
    if type(sigMeta) == "table" and sigMeta.bearing and sigMeta.distBand and sigMeta.bearing ~= "HERE" then
        locText = tostring(sigMeta.distBand) .. " " .. tostring(sigMeta.bearing) .. " of you"
    elseif tonumber(entry and entry.x) and tonumber(entry and entry.y) then
        locText = string.format("grid %d, %d", math.floor(entry.x / 100), math.floor(entry.y / 100))
    else
        locText = "somewhere nearby"
    end
    local freqMhz = tonumber(entry and entry.freqKhz) and (tonumber(entry.freqKhz) / 1000) or nil
    local freqTag = freqMhz and string.format("%.1f MHz", freqMhz) or "Unknown MHz"
    local callerName = (payload.npcName and tostring(payload.npcName) ~= "")
        and tostring(payload.npcName)
        or (entry and entry.speakerName and tostring(entry.speakerName) ~= "" and tostring(entry.speakerName))
        or "Distress Caller"
    return {
        locText = locText,
        freqTag = freqTag,
        callerName = callerName,
    }
end

local function matchesRadioRule(def, entry, context)
    local radio = type(def) == "table" and type(def.radio) == "table" and def.radio or nil
    if not radio then return false end
    local match = radio.match
    if type(match) == "function" then
        local ok, matched = pcall(match, entry, context, def)
        return ok and matched == true
    end
    if type(match) ~= "table" then
        return false
    end
    local payload = type(entry.payload) == "table" and entry.payload or {}
    if match.ownerModID ~= nil and tostring(entry.ownerModID or "") ~= tostring(match.ownerModID) then
        return false
    end
    if match.any == true then
        return true
    end

    local hasCriteria = false
    local matchedAny = false

    local evType = normalizeLower(payload.eventType or entry.eventType or "")
    local gType = normalizeLower(payload.groupType or entry.kind or "")
    local cat = normalizeLower(entry.category or "")

    if type(match.eventTypes) == "table" and #match.eventTypes > 0 then
        hasCriteria = true
        local resolved = evType ~= "" and (MapEventTypes.ResolveID(evType) or evType) or ""
        if listContainsNormalized(match.eventTypes, evType)
            or (resolved ~= "" and listContainsNormalized(match.eventTypes, resolved))
        then
            matchedAny = true
        end
    end
    if type(match.groupTypes) == "table" and #match.groupTypes > 0 then
        hasCriteria = true
        if listContainsNormalized(match.groupTypes, gType) then
            matchedAny = true
        end
    end
    if type(match.categories) == "table" and #match.categories > 0 then
        hasCriteria = true
        if listContainsNormalized(match.categories, cat) then
            matchedAny = true
        end
    end

    return hasCriteria and matchedAny
end

function EventRadio.MatchDefinition(entry, context)
    if type(entry) ~= "table" then return nil end
    local defs = MapEventTypes.List()
    local candidates = {}
    for i = 1, #defs do
        local def = defs[i]
        if matchesRadioRule(def, entry, context) then
            candidates[#candidates + 1] = def
        end
    end
    if #candidates == 0 then return nil end
    PCUtil.sort(candidates, function(a, b)
        local pa = tonumber(a.radio and a.radio.priority) or 0
        local pb = tonumber(b.radio and b.radio.priority) or 0
        if pa ~= pb then return pa > pb end
        return tostring(a.id) < tostring(b.id)
    end)
    return candidates[1]
end

local function executePinEvent(def, pinSpec, entry, sigMeta, tokens)
    if not pinSpec or type(entry) ~= "table" then return nil end
    local x = tonumber(entry.x) or (type(sigMeta) == "table" and tonumber(sigMeta.x))
    local y = tonumber(entry.y) or (type(sigMeta) == "table" and tonumber(sigMeta.y))
    if x == nil or y == nil then return nil end
    local mt = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if not mt or type(mt.PinEvent) ~= "function" then return nil end

    local opts = type(pinSpec) == "table" and pinSpec or {}
    local label = opts.label ~= nil and MapEventTypes.ResolveText(opts.label, tokens) or nil
    local subtitle = opts.subtitle ~= nil and MapEventTypes.ResolveText(opts.subtitle, tokens)
        or (def and def.subtitle ~= nil and MapEventTypes.ResolveText(def.subtitle, tokens))
        or tokens.locText
    local status = opts.status ~= nil and MapEventTypes.ResolveText(opts.status, tokens) or nil

    return mt.PinEvent({
        id = tostring(opts.id or entry.id or ""),
        eventType = opts.eventType or (def and def.id) or "event",
        markerIcon = opts.markerIcon,
        label = label,
        subtitle = subtitle,
        status = status,
        x = x,
        y = y,
        z = tonumber(entry.z) or 0,
        frequencyKhz = tonumber(entry.freqKhz),
        radius = tonumber(opts.radius),
        expiresAtHours = tonumber(entry.expiresAtHours),
        ttlHours = tonumber(opts.ttlHours) or (tonumber(entry.expiresAtHours) == nil and (def and def.ttlHours or 3.0) or nil),
        pinnedBy = opts.pinnedBy or "radio_ephemeral_event",
        unpinOnArrival = opts.unpinOnArrival,
        arrivalDistance = opts.arrivalDistance,
        focus = opts.focus ~= false,
        navigate = opts.navigate == true,
    })
end

local function sendServerAction(entry, actionID, extra, context)
    if not actionID or tostring(actionID) == "" then return false end
    local eph = PsychopatzCore and PsychopatzCore.RadioEphemeralSignals or nil
    if eph and type(eph.SendServerAction) == "function" then
        return eph.SendServerAction(entry, tostring(actionID), extra, context and context.player)
    end
    return false
end

local function compileChoice(def, rawChoice, entry, context, sigMeta, tokens)
    local out = {
        id = rawChoice.id,
        text = MapEventTypes.ResolveText(rawChoice.text, tokens),
        utterance = rawChoice.utterance ~= nil and MapEventTypes.ResolveText(rawChoice.utterance, tokens) or nil,
        order = rawChoice.order,
        isFarewell = rawChoice.isFarewell == true,
        close = rawChoice.close == true,
        next = rawChoice.next,
    }
    local hasActions = rawChoice.serverAction ~= nil or rawChoice.pinEvent ~= nil
    if type(rawChoice.response) == "function" then
        out.response = function(sessionCtx)
            if rawChoice.serverAction ~= nil then
                sendServerAction(entry, rawChoice.serverAction, rawChoice.actionExtra, context)
            end
            if rawChoice.pinEvent ~= nil then
                executePinEvent(def, rawChoice.pinEvent, entry, sigMeta, tokens)
            end
            local ok, res = pcall(rawChoice.response, {
                entry = entry,
                context = context,
                sigMeta = sigMeta,
                tokens = tokens,
                def = def,
                session = sessionCtx,
            })
            if ok then return res end
            return nil
        end
    elseif hasActions then
        local staticReply = rawChoice.response ~= nil
            and MapEventTypes.ResolveText(rawChoice.response, tokens) or nil
        out.response = function()
            if rawChoice.serverAction ~= nil then
                sendServerAction(entry, rawChoice.serverAction, rawChoice.actionExtra, context)
            end
            if rawChoice.pinEvent ~= nil then
                executePinEvent(def, rawChoice.pinEvent, entry, sigMeta, tokens)
            end
            return staticReply
        end
    elseif rawChoice.response ~= nil then
        out.response = MapEventTypes.ResolveText(rawChoice.response, tokens)
    end
    return out
end

local function compileChoices(def, rawChoices, entry, context, sigMeta, tokens)
    local compiled = {}
    if type(rawChoices) ~= "table" then return compiled end
    for i = 1, #rawChoices do
        if type(rawChoices[i]) == "table" then
            compiled[#compiled + 1] = compileChoice(def, rawChoices[i], entry, context, sigMeta, tokens)
        end
    end
    return compiled
end

function EventRadio.BuildSessionSpec(entry, context, radioWindow, sigMeta)
    local def = EventRadio.MatchDefinition(entry, context)
    if not def or type(def.radio) ~= "table" then return nil end
    local radio = def.radio
    local tokens = buildTokens(entry, sigMeta)
    local speakerName = MapEventTypes.ResolveText(radio.speakerName, tokens) or "Unknown Voice"

    local nodes = nil
    local choices = nil
    if type(radio.nodes) == "table" then
        nodes = {}
        for nodeID, rawNode in pairs(radio.nodes) do
            if type(rawNode) == "table" then
                nodes[nodeID] = {
                    text = rawNode.text ~= nil and MapEventTypes.ResolveText(rawNode.text, tokens) or nil,
                    choices = compileChoices(def, rawNode.choices, entry, context, sigMeta, tokens),
                }
            end
        end
    elseif type(radio.choices) == "table" then
        choices = compileChoices(def, radio.choices, entry, context, sigMeta, tokens)
    end

    local onSubmitFn = nil
    if type(radio.onSubmit) == "function" then
        onSubmitFn = function(text, owner, ent)
            return radio.onSubmit(text, owner, ent, {
                context = context,
                sigMeta = sigMeta,
                tokens = tokens,
                def = def,
                pinEvent = function(override)
                    return executePinEvent(def, override ~= nil and override or true, entry, sigMeta, tokens)
                end,
                sendServerAction = function(actionID, extra)
                    return sendServerAction(entry, actionID, extra, context)
                end,
            })
        end
    elseif type(radio.onSubmit) == "table" then
        local sub = radio.onSubmit
        onSubmitFn = function()
            if sub.serverAction ~= nil then
                sendServerAction(entry, sub.serverAction, sub.actionExtra, context)
            end
            if sub.pinEvent ~= nil then
                executePinEvent(def, sub.pinEvent, entry, sigMeta, tokens)
            end
            local reply = sub.response ~= nil
                and MapEventTypes.ResolveText(sub.response, tokens)
                or "...*kssht*... copy that."
            return reply, sub.close == true
        end
    end

    return {
        def = def,
        speakerName = speakerName,
        start = radio.start or "landing",
        nodes = nodes,
        choices = choices,
        onSubmit = onSubmitFn,
        onClose = radio.onClose,
    }
end

function EventRadio.MaybePinOnTrigger(triggerKind, entry, sigMeta, context)
    if type(entry) ~= "table" then return nil end
    local def = EventRadio.MatchDefinition(entry, context)
    if not def or def.pinTrigger ~= tostring(triggerKind or "") then
        return nil
    end
    local tokens = buildTokens(entry, sigMeta)
    return executePinEvent(def, true, entry, sigMeta, tokens)
end

function EventRadio.DispatchServerAction(actionID, entry, extra, player)
    if type(entry) ~= "table" then return false end
    local def = EventRadio.MatchDefinition(entry, { player = player })
    if not def or type(def.onServerAction) ~= "function" then return false end
    local ok = pcall(def.onServerAction, tostring(actionID or "intercept"), entry, extra, player)
    return ok == true
end

return EventRadio
