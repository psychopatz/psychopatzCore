local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareRadioChannels(left, right)
    if left.frequency ~= right.frequency then
        return (left.frequency or 0) < (right.frequency or 0)
    end
    return tostring(left.id) < tostring(right.id)
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.CustomRadio = rawget(PsychopatzCore, "CustomRadio") or {}
-- Inlined from PsychopatzCustomRadio_Registry.lua
do
local Radio = PsychopatzCore.CustomRadio

Radio.Channels = Radio.Channels or {}
Radio.ChannelsByFrequency = Radio.ChannelsByFrequency or {}
Radio.Listeners = Radio.Listeners or {}

local function channelID(value)
    value = tostring(value or "")
    return value ~= "" and value or nil
end

function Radio.RegisterChannel(definition)
    if type(definition) ~= "table" then return false end
    local id = channelID(definition.id)
    local frequency = math.floor(tonumber(definition.frequency) or 0)
    if not id or frequency <= 0 then return false end
    local occupied = Radio.ChannelsByFrequency[frequency]
    if occupied and occupied.id ~= id then return false end
    local previous = Radio.Channels[id]
    if previous then Radio.ChannelsByFrequency[previous.frequency] = nil end
    definition.id = id
    definition.frequency = frequency
    definition.name = tostring(definition.name or id)
    definition.guid = tostring(definition.guid or id)
    definition.category = tostring(definition.category or "Other")
    Radio.Channels[id] = definition
    Radio.ChannelsByFrequency[frequency] = definition
    return true
end

function Radio.GetChannel(id)
    return Radio.Channels[channelID(id)]
end

function Radio.GetChannelByFrequency(frequency)
    return Radio.ChannelsByFrequency[
        math.floor(tonumber(frequency) or 0)]
end

function Radio.ListChannels()
    local output = {}
    for _, definition in pairs(Radio.Channels) do
        output[#output + 1] = definition
    end
    PC_Util.sort(output, compareRadioChannels)
    return output
end

function Radio.RegisterListener(channel, id, callback)
    channel = channelID(channel)
    id = channelID(id)
    if not channel or not id or type(callback) ~= "function" then
        return false
    end
    Radio.Listeners[channel] = Radio.Listeners[channel] or {}
    Radio.Listeners[channel][id] = callback
    return true
end

function Radio.UnregisterListener(channel, id)
    local listeners = Radio.Listeners[channelID(channel)]
    id = channelID(id)
    if not listeners or not id or listeners[id] == nil then return false end
    listeners[id] = nil
    return true
end

function Radio.NotifyTuned(channel, context)
    local count = 0
    for id, callback in pairs(Radio.Listeners[channel] or {}) do
        local ok, handled = pcall(callback, context or {}, id)
        if ok and handled ~= false then count = count + 1 end
    end
    return count
end

end
-- Inlined from PsychopatzCustomRadio_Messages.lua
do
local Radio = PsychopatzCore.CustomRadio
local Translation = PsychopatzCore.Translation

Radio.MessagePacks = Radio.MessagePacks or {}

local function copyLine(value)
    if type(value) == "table" then
        return {
            text = tostring(value.text or ""),
            textKey = value.textKey and tostring(value.textKey) or nil,
            textFallback = value.textFallback
                and tostring(value.textFallback) or nil,
            textSource = value.textSource
                and tostring(value.textSource) or nil,
            textArgs = type(value.textArgs) == "table"
                and value.textArgs or nil,
            r = tonumber(value.r) or 0.75,
            g = tonumber(value.g) or 0.82,
            b = tonumber(value.b) or 0.72,
            airTime = tonumber(value.airTime),
            effects = value.effects and tostring(value.effects) or nil,
            speakerRole = value.speakerRole and tostring(value.speakerRole) or nil,
        }
    end
    return { text = tostring(value or ""), r = 0.75, g = 0.82, b = 0.72 }
end

local function formatIndexed(value, args)
    if type(args) ~= "table" then return value end
    value = string.gsub(value, "%%(%d+)", function(index)
        local replacement = args[tonumber(index)]
        return replacement ~= nil and tostring(replacement)
            or "%%" .. index
    end)
    local ok, formatted = pcall(string.format, value,
        args[1], args[2], args[3], args[4])
    return ok and formatted or value
end

local function resolveLineText(line)
    local value = line.text
    if line.textKey and Translation
        and type(Translation.GetKey) == "function"
    then
        local fallback = line.textFallback or value
        local ok, translated = pcall(Translation.GetKey,
            line.textKey, fallback, line.textSource)
        value = ok and type(translated) == "string"
            and translated ~= "" and translated or fallback
        value = formatIndexed(value, line.textArgs)
    end
    return value
end

local function expand(text, context)
    return (tostring(text or ""):gsub("{([%w_]+)}", function(key)
        local value = context and context[key]
        return value == nil and "?" or tostring(value)
    end))
end

local function randomIndex(count, context)
    if count <= 1 then return 1 end
    if context and type(context.random) == "function" then
        return math.max(1, math.min(count,
            math.floor(tonumber(context.random(count)) or 1)))
    end
    if ZombRand then return ZombRand(count) + 1 end
    return math.random(count)
end

function Radio.RegisterMessagePack(id, definition)
    id = tostring(id or "")
    if id == "" or type(definition) ~= "table"
        or type(definition.messages) ~= "table"
    then return false end
    definition.id = id
    definition.priority = tonumber(definition.priority) or 0
    Radio.MessagePacks[id] = definition
    return true
end

function Radio.UnregisterMessagePack(id)
    id = tostring(id or "")
    if id == "" or Radio.MessagePacks[id] == nil then return false end
    Radio.MessagePacks[id] = nil
    return true
end

function Radio.SelectMessage(channel, eventType, context)
    local eligible = {}
    local priority
    for _, pack in pairs(Radio.MessagePacks) do
        local packEvent = tostring(pack.eventType or "*")
        local matches = pack.channel == channel
            and (packEvent == "*"
                or packEvent == tostring(eventType or "*"))
        if matches and type(pack.matches) == "function" then
            local ok, result = pcall(pack.matches, context or {})
            matches = ok and result == true
        end
        if matches and (priority == nil or pack.priority >= priority) then
            if priority == nil or pack.priority > priority then eligible = {} end
            priority = pack.priority
            eligible[#eligible + 1] = pack
        end
    end
    if #eligible == 0 then return nil end
    local pack = eligible[randomIndex(#eligible, context)]
    local source = pack.messages[randomIndex(#pack.messages, context)]
    if type(source) == "function" then source = source(context or {}) end
    local lines = type(source) == "table" and source.lines or source
    if type(lines) ~= "table" then lines = { lines } end
    local output = {}
    for _, value in ipairs(lines) do
        local line = copyLine(value)
        line.text = expand(resolveLineText(line), context)
        if line.text ~= "" then output[#output + 1] = line end
    end
    return {
        packID = pack.id,
        lines = output,
        metadata = type(source) == "table" and source.metadata or nil,
    }
end

end
return PsychopatzCore.CustomRadio
