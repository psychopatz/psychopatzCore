-- Heard log, discovery history, device memory slots, and signal identification.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RadioOS = PsychopatzCore.RadioOS or {}

local OS = PsychopatzCore.RadioOS
local Signals = OS.Signals
local Internal = Signals.Internal

local MAX_HEARD_LOG = 12
local validID = Internal.validID
local safeCall = Internal.safeCall
local currentTimeSeconds = Internal.currentTimeSeconds

local function heardLogStore(player)
    if not player then return nil end
    local modData = safeCall(player, "getModData")
    if type(modData) ~= "table" then return nil end
    if type(modData.pcRadioHeardLog) ~= "table" then
        modData.pcRadioHeardLog = {}
    end
    return modData.pcRadioHeardLog
end

function Signals.RecordHeard(player, signal)
    if type(signal) ~= "table" then return false end
    local store = heardLogStore(player)
    if not store then return false end
    local freq = math.floor(tonumber(signal.freqKhz) or 0)
    if freq <= 0 then return false end
    local entry = {
        freqKhz = freq,
        id = validID(signal.id) and signal.id or nil,
        title = Signals.PublicLabel(player, signal),
        bars = math.floor(tonumber(signal.bars) or 4),
        bearing = signal.bearing,
        distBand = signal.distBand,
        timeSec = currentTimeSeconds(),
    }
    for i = #store, 1, -1 do
        local row = store[i]
        if type(row) == "table" and math.abs((tonumber(row.freqKhz) or 0) - freq) < 50 then
            table.remove(store, i)
        end
    end
    table.insert(store, 1, entry)
    while #store > MAX_HEARD_LOG do
        table.remove(store)
    end
    return true
end

function Signals.ListHeard(player)
    local store = heardLogStore(player)
    if not store then return {} end
    local out = {}
    for i = 1, #store do
        if type(store[i]) == "table" and tonumber(store[i].freqKhz) then
            out[#out + 1] = store[i]
        end
    end
    return out
end

function Signals.GetDiscoveredSet(player)
    if not player then return {} end
    local modData = safeCall(player, "getModData")
    if type(modData) ~= "table" then return {} end
    if type(modData.pcRadioDiscovered) ~= "table" then
        modData.pcRadioDiscovered = {}
    end
    return modData.pcRadioDiscovered
end

function Signals.IsDiscovered(player, signalID)
    if not validID(signalID) then return false end
    local set = Signals.GetDiscoveredSet(player)
    return set[signalID] == true
end

function Signals.RecordDiscovery(player, signal)
    if not player or type(signal) ~= "table" or not validID(signal.id) then
        return false, 0
    end
    local set = Signals.GetDiscoveredSet(player)
    if set[signal.id] == true then return false, 0 end
    set[signal.id] = true
    local xp = Signals.DiscoveryXP(signal.bars, signal.persistence, signal.xpBase)
    if Perks and Perks.Tracking and xp > 0 then
        local xpObj = safeCall(player, "getXp")
        if xpObj and type(xpObj.AddXP) == "function" then
            pcall(xpObj.AddXP, xpObj, Perks.Tracking, xp)
        end
    end
    return true, xp
end

local MEMORY_CAPACITY_BY_ID = {
    walkie_1 = 4,
    walkie_makeshift = 4,
    walkie_2 = 6,
    walkie_3 = 8,
    walkie_4 = 8,
    ham_makeshift = 8,
    walkie_5 = 12,
    manpack = 12,
    ham_1 = 16,
    ham_2 = 20,
}

function Signals.MemoryCapacity(context)
    local skinID = context and context.skin and tostring(context.skin.id or "") or ""
    if MEMORY_CAPACITY_BY_ID[skinID] then
        return MEMORY_CAPACITY_BY_ID[skinID]
    end
    local fullType = context and tostring(context.fullType or "") or ""
    if string.find(fullType, "HamRadio2", 1, true) then return 20 end
    if string.find(fullType, "HamRadio1", 1, true) then return 16 end
    if string.find(fullType, "HamRadio", 1, true) then return 8 end
    if string.find(fullType, "WalkieTalkie5", 1, true) or string.find(fullType, "ManPack", 1, true) then
        return 12
    end
    return 6
end

local function deviceMemoryStore(device)
    if not device then return nil end
    local modData = safeCall(device, "getModData")
    if type(modData) ~= "table" then return nil end
    if type(modData.pcRadioMemory) ~= "table" then
        modData.pcRadioMemory = {}
    end
    return modData.pcRadioMemory
end

function Signals.ListMemorySlots(context)
    local device = context and context.device
    local store = deviceMemoryStore(device)
    if not store then return {}, Signals.MemoryCapacity(context) end
    local out = {}
    for _, entry in ipairs(store) do
        if type(entry) == "table" and tonumber(entry.freqKhz) then
            out[#out + 1] = entry
        end
    end
    return out, Signals.MemoryCapacity(context)
end

function Signals.FindMemorySlot(context, freqKhz)
    local freq = math.floor(tonumber(freqKhz) or 0)
    local slots = Signals.ListMemorySlots(context)
    for index, entry in ipairs(slots) do
        if math.abs((tonumber(entry.freqKhz) or 0) - freq) < 50 then
            return entry, index
        end
    end
    return nil, nil
end

function Signals.SaveMemorySlot(context, freqKhz, meta)
    local device = context and context.device
    local store = deviceMemoryStore(device)
    if not store then return false, "no_device_memory" end
    local freq = math.floor(tonumber(freqKhz) or 0)
    if freq <= 0 then return false, "invalid_frequency" end
    meta = type(meta) == "table" and meta or {}
    local cap = Signals.MemoryCapacity(context)
    local label = tostring(meta.label or "")
    if label == "" then label = string.format("CH %.1f", freq / 1000) end
    for _, entry in ipairs(store) do
        if type(entry) == "table" and math.abs((tonumber(entry.freqKhz) or 0) - freq) < 50 then
            entry.label = label
            if validID(meta.signalID) then entry.signalID = meta.signalID end
            if validID(meta.providerID) then entry.providerID = meta.providerID end
            return true, "updated", #store, cap
        end
    end
    if #store >= cap then return false, "memory_full", #store, cap end
    store[#store + 1] = {
        freqKhz = freq,
        label = label,
        signalID = validID(meta.signalID) and meta.signalID or nil,
        providerID = validID(meta.providerID) and meta.providerID or nil,
    }
    return true, "saved", #store, cap
end

function Signals.DeleteMemorySlot(context, freqKhz)
    local device = context and context.device
    local store = deviceMemoryStore(device)
    if not store then return false end
    local freq = math.floor(tonumber(freqKhz) or 0)
    for index = #store, 1, -1 do
        local entry = store[index]
        if type(entry) == "table" and math.abs((tonumber(entry.freqKhz) or 0) - freq) < 50 then
            table.remove(store, index)
            return true
        end
    end
    return false
end

function Signals.IsIdentified(player, signal)
    if type(signal) ~= "table" then return false end
    if signal.identified == true then return true end
    if not player or not validID(signal.id) then return false end
    local modData = safeCall(player, "getModData")
    local idMap = type(modData) == "table" and modData.pcRadioIdentified or nil
    return type(idMap) == "table" and idMap[signal.id] == true
end

function Signals.MarkIdentified(player, signalID)
    if not player or not validID(signalID) then return false end
    local modData = safeCall(player, "getModData")
    if type(modData) ~= "table" then return false end
    if type(modData.pcRadioIdentified) ~= "table" then
        modData.pcRadioIdentified = {}
    end
    modData.pcRadioIdentified[signalID] = true
    return true
end

function Signals.PublicLabel(player, signal)
    if type(signal) ~= "table" then return "SIGNAL" end
    if Signals.IsIdentified(player, signal) and validID(signal.title) then
        return signal.title
    end
    local freq = tonumber(signal.freqKhz) or 0
    if signal.persistence == "ephemeral" then
        return string.format("CHATTER %.1f", freq / 1000)
    end
    return string.format("SIGNAL %.1f", freq / 1000)
end
