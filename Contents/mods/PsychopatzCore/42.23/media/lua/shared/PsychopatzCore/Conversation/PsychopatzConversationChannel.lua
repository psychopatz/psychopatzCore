-- Provider-neutral communication channel descriptor and capability contract.
-- Normalizes medium ("in_person", "radio", extensible), surface kind, signal
-- quality, and derived capabilities for all conversation surfaces and Dialogue.
-- Kahlua2 / Lua 5.1 safe; <= 340 LOC (session capability resolver in _Capabilities.lua).

local CapSlice = require "PsychopatzCore/Conversation/PsychopatzConversationChannel_Capabilities"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Channel = PsychopatzCore.Conversation.Channel or {}
PsychopatzCore.Conversation.Channel = Channel

local MEDIUMS = Channel._mediums or {
    in_person = {
        isRemote = false, defaultSurface = "full",
        capabilities = {
            physicalTrade = true, physicalExchange = true, physicalGift = true,
            physicalContact = true, followOrders = true, remoteSummon = false,
            remoteHangup = false, remoteIntel = true, squadSwitch = true,
        },
        transit = { maxUtteranceChars = 320, supportsSignalFlavor = false, escalationExit = "walk_away" },
    },
    radio = {
        isRemote = true, defaultSurface = "inline_radio",
        capabilities = {
            physicalTrade = false, physicalExchange = false, physicalGift = false,
            physicalContact = false, followOrders = false, remoteSummon = true,
            remoteHangup = true, remoteIntel = true, squadSwitch = false,
        },
        transit = { maxUtteranceChars = 180, supportsSignalFlavor = true, escalationExit = "disconnect_channel" },
    },
}
Channel._mediums = MEDIUMS

local VALID_QUALITIES = { clear = true, degraded = true, weak = true }
local WEAK_SIGNAL_SUFFIXES = { " ...*kssht*... copy?", " *static* ...breaking up." }
local DEGRADED_SIGNAL_SUFFIXES = { " ...*crackle*", " ...*bzzt*" }

local function copyCapabilities(src, overrides)
    local out = {}
    if type(src) == "table" then for k, v in pairs(src) do out[k] = v == true end end
    if type(overrides) == "table" then for k, v in pairs(overrides) do out[k] = v == true end end
    return out
end

local function normalizeFreqKhz(raw)
    local num = tonumber(raw)
    if num and num > 0 then
        return num < 1000 and math.floor(num * 1000 + 0.5) or math.floor(num + 0.5)
    end
    return nil
end

local function normalizeQuality(raw, isRemote)
    if not isRemote then return nil end
    if raw ~= nil then
        local q = string.lower(tostring(raw))
        if VALID_QUALITIES[q] then return q end
    end
    return "clear"
end

local function matchValue(actual, expected)
    if type(expected) == "table" then
        for i = 1, #expected do
            if matchValue(actual, expected[i]) then return true end
        end
        return false
    end
    if type(expected) == "boolean" then return (actual == true) == expected end
    if type(expected) == "number" then return tonumber(actual) == expected end
    return actual ~= nil and tostring(actual) == tostring(expected)
end

local function matchesCapabilityRule(channel, capRule, invert)
    if type(capRule) == "table" then
        for i = 1, #capRule do
            local has = Channel.HasCapability(channel, capRule[i])
            if invert then if has then return false end
            elseif has then return true end
        end
        return invert == true
    end
    local has = Channel.HasCapability(channel, capRule)
    return invert and (not has) or has
end

local function copyTransit(src, overrides)
    local out = { maxUtteranceChars = 320, supportsSignalFlavor = false, escalationExit = "end_conversation" }
    if type(src) == "table" then for k, v in pairs(src) do out[k] = v end end
    if type(overrides) == "table" then for k, v in pairs(overrides) do out[k] = v end end
    return out
end

local function hashPick(list, seed)
    if type(list) ~= "table" or #list == 0 then return nil end
    local text, h = tostring(seed or ""), 5381
    for i = 1, #text do h = (h * 33 + string.byte(text, i)) % 2147483647 end
    return list[(h % #list) + 1]
end

function Channel.RegisterMedium(mediumID, defaults)
    if type(mediumID) ~= "string" or mediumID == "" then return false, "invalid_medium_id" end
    local id = string.lower(mediumID)
    defaults = type(defaults) == "table" and defaults or {}
    local entry = {
        isRemote = defaults.isRemote == true,
        defaultSurface = tostring(defaults.defaultSurface or (defaults.isRemote and "inline_radio" or "full")),
        capabilities = copyCapabilities(defaults.capabilities, nil),
        transit = copyTransit(defaults.transit, defaults.isRemote and { supportsSignalFlavor = true } or nil),
    }
    MEDIUMS[id] = entry
    return true, entry
end

function Channel.GetMedium(mediumID)
    if type(mediumID) ~= "string" or mediumID == "" then return MEDIUMS.in_person end
    return MEDIUMS[string.lower(mediumID)] or MEDIUMS.in_person
end

function Channel.Resolve(input, options)
    options = type(options) == "table" and options or nil
    local rawChannel, spec, ctx, mediumID = nil, nil, nil, nil
    if type(input) == "string" then
        mediumID = string.lower(input)
    elseif type(input) == "table" then
        if input._isConversationChannel == true then
            rawChannel, mediumID = input, input.medium
        else
            spec = input
            ctx = type(spec.context) == "table" and spec.context or nil
            if type(spec.channel) == "table" then rawChannel = spec.channel end
            mediumID = (rawChannel and rawChannel.medium) or spec.medium or spec.mode or spec.channelMedium or spec.conversationMode
                or (ctx and (ctx.channelMedium or ctx.medium or ctx.mode or ctx.conversationMode))
        end
    end
    if mediumID ~= nil then
        mediumID = string.lower(tostring(mediumID))
        if mediumID == "" then mediumID = nil end
    end
    if not mediumID or mediumID == "nearby" or mediumID == "world" or mediumID == "live" or mediumID == "face_to_face" then
        mediumID = "in_person"
    end
    local def = MEDIUMS[mediumID]
    if not def then def, mediumID = MEDIUMS.in_person, "in_person" end

    local isRemote = (rawChannel and rawChannel.isRemote ~= nil) and (rawChannel.isRemote == true) or (def.isRemote == true)
    local surface = (options and options.surface) or (rawChannel and rawChannel.surface)
        or (spec and spec.surface) or (ctx and ctx.surface) or nil
    surface = (surface and tostring(surface) ~= "") and tostring(surface) or (isRemote and "inline_radio" or (def.defaultSurface or "full"))

    local sigInfo = (spec and (spec.signalInfo or (ctx and ctx.signalInfo))) or nil
    local rawQuality = (options and options.signalQuality) or (rawChannel and rawChannel.signalQuality)
        or (spec and spec.signalQuality) or (type(sigInfo) == "table" and sigInfo.quality) or (ctx and ctx.channelSignalQuality) or nil
    local signalQuality = normalizeQuality(rawQuality, isRemote)
    local freqKhz = normalizeFreqKhz((options and options.freqKhz) or (rawChannel and rawChannel.freqKhz)
        or (spec and spec.channelFreqKhz) or (ctx and ctx.channelFreqKhz))
    local callsign = (options and options.callsign) or (rawChannel and rawChannel.callsign)
        or (spec and spec.callsign) or (ctx and ctx.callsign) or (freqKhz and string.format("CH %.1f", freqKhz / 1000) or nil)

    local capOverrides = (rawChannel and type(rawChannel.capabilities) == "table" and rawChannel.capabilities)
        or (spec and type(spec.channelCapabilities) == "table" and spec.channelCapabilities) or nil
    local capabilities = copyCapabilities(def.capabilities, capOverrides)
    if spec and not (capOverrides and capOverrides.squadSwitch ~= nil) then
        local hasSquad = spec.sceneMode == "squad" or (type(spec.squadMembers) == "table" and #spec.squadMembers > 0)
        if not hasSquad then capabilities.squadSwitch = false end
    end

    local nearbyLive = (options and options.nearbyLive == true) or (rawChannel and rawChannel.nearbyLive == true)
        or (spec and spec.nearbyLive == true) or (ctx and ctx.channelNearbyLive == true) or false
    local nearbyDistance = tonumber((options and options.nearbyDistance) or (rawChannel and rawChannel.nearbyDistance)
        or (spec and spec.nearbyDistance) or (ctx and ctx.channelNearbyDistance))
    return {
        _isConversationChannel = true, medium = mediumID, surface = surface, isRemote = isRemote,
        nearbyLive = nearbyLive == true, nearbyDistance = nearbyDistance,
        signalQuality = signalQuality, freqKhz = freqKhz, callsign = callsign,
        capabilities = capabilities, transit = copyTransit(def.transit, rawChannel and rawChannel.transit or nil),
    }
end

function Channel.GetEscalationExit(channel)
    local resolved = Channel.Resolve(channel)
    local transit = resolved and resolved.transit or nil
    if type(transit) == "table" and type(transit.escalationExit) == "string" and transit.escalationExit ~= "" then
        return transit.escalationExit
    end
    return resolved.isRemote and "disconnect_channel" or "walk_away"
end

function Channel.WrapDelivery(text, channel, seed)
    if type(text) ~= "string" or text == "" then return text end
    local resolved = Channel.Resolve(channel)
    local transit = resolved and resolved.transit or nil
    if not transit or transit.supportsSignalFlavor ~= true then return text end
    if resolved.signalQuality == "weak" then
        return text .. (hashPick(WEAK_SIGNAL_SUFFIXES, seed) or " ...*kssht*")
    elseif resolved.signalQuality == "degraded" then
        return text .. (hashPick(DEGRADED_SIGNAL_SUFFIXES, seed) or " ...*crackle*")
    end
    return text
end

function Channel.HasCapability(channel, capID)
    if type(channel) ~= "table" or type(capID) ~= "string" or capID == "" then return false end
    local caps = channel.capabilities
    if type(caps) ~= "table" then return false end
    return caps[capID] == true or caps[string.lower(capID)] == true
end

function Channel.ToDSLContext(channel, targetCtx)
    local ctx = type(targetCtx) == "table" and targetCtx or {}
    local resolved = Channel.Resolve(channel)
    ctx.channel = resolved
    ctx.channelMedium = resolved.medium
    ctx.channelRemote = resolved.isRemote == true
    ctx.channelSignalQuality = resolved.signalQuality
    ctx.channelNearbyLive = resolved.nearbyLive == true
    ctx.channelNearbyDistance = resolved.nearbyDistance
    return ctx
end

function Channel.MatchesWhen(whenTable, channel, context)
    if type(whenTable) ~= "table" then return true end
    local resolved = Channel.Resolve(channel or (type(context) == "table" and context.channel or nil))
    local ctx = type(context) == "table" and context or {}
    for k, expected in pairs(whenTable) do
        if k == "medium" then if not matchValue(resolved.medium, expected) then return false end
        elseif k == "remote" then if not matchValue(resolved.isRemote, expected) then return false end
        elseif k == "nearby_live" or k == "nearbyLive" then if not matchValue(resolved.nearbyLive, expected) then return false end
        elseif k == "signal_quality" or k == "signalQuality" then if not matchValue(resolved.signalQuality, expected) then return false end
        elseif k == "surface" then if not matchValue(resolved.surface, expected) then return false end
        elseif k == "capability" then if not matchesCapabilityRule(resolved, expected, false) then return false end
        elseif k == "notCapability" then if not matchesCapabilityRule(resolved, expected, true) then return false end
        elseif not matchValue(ctx[k], expected) then return false end
    end
    return true
end

CapSlice.Attach(Channel)

return Channel
