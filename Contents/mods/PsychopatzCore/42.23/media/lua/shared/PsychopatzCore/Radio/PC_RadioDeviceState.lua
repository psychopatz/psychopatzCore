PsychopatzCore = PsychopatzCore or {}

local RadioDeviceState = PsychopatzCore.RadioDeviceState or {}
PsychopatzCore.RadioDeviceState = RadioDeviceState

local function getDeviceData(device)
    if not device then return nil end
    if device.getDeviceData then
        return device:getDeviceData()
    end
    return device
end

-- DeviceData stores volume as a normalized value from 0 to 1.  The vanilla
-- radio UI treats any value above zero as at least one audible volume step.
local function validateAudible(device, allowStationary)
    local data = getDeviceData(device)
    if not data then return false, "missing_device_data" end
    if not allowStationary and (not data.getIsPortable or not data:getIsPortable()) then
        return false, "not_portable"
    end
    if not data.getIsTwoWay or not data:getIsTwoWay() then
        return false, "not_two_way"
    end
    if not data.getIsTelevision or data:getIsTelevision() then
        return false, "television"
    end
    if not data.getIsTurnedOn or not data:getIsTurnedOn() then
        return false, "turned_off"
    end
    if not data.getPower or data:getPower() <= 0 then
        return false, "no_power"
    end
    if not data.getDeviceVolume or data:getDeviceVolume() <= 0 then
        return false, "muted_volume"
    end
    return true, nil
end

function RadioDeviceState.Validate(device, allowStationary)
    local valid, reason = validateAudible(device, allowStationary)
    if not valid then return false, reason end
    local data = getDeviceData(device)
    if not data.getMicIsMuted or data:getMicIsMuted() then
        return false, "muted_microphone"
    end
    return true, nil
end

function RadioDeviceState.IsAudible(device, allowStationary)
    local valid = validateAudible(device, allowStationary)
    return valid == true
end

function RadioDeviceState.IsActive(device, allowStationary)
    local valid = RadioDeviceState.Validate(device, allowStationary)
    return valid == true
end

function RadioDeviceState.GetDeviceData(device)
    return getDeviceData(device)
end

local function isRadioItem(item)
    if not item then return false end
    if instanceof then return instanceof(item, "Radio") end
    local data = getDeviceData(item)
    return data and data.getIsPortable and data:getIsPortable()
        and data.getIsTwoWay and data:getIsTwoWay() or false
end

function RadioDeviceState.GetPlayerDevices(player)
    local output, seen = {}, {}
    local function add(item)
        if not isRadioItem(item) or seen[item] then return end
        seen[item] = true
        output[#output + 1] = item
    end
    if player and player.getEquipedRadio then
        add(player:getEquipedRadio())
    end
    if player and player.getPrimaryHandItem then
        add(player:getPrimaryHandItem())
    end
    if player and player.getSecondaryHandItem then
        add(player:getSecondaryHandItem())
    end
    local attached = player and player.getAttachedItems
        and player:getAttachedItems() or nil
    if attached then
        for index = 0, attached:size() - 1 do
            local attachment = attached:get(index)
            add(attachment and attachment:getItem() or nil)
        end
    end
    local inventory = player and type(player.getInventory) == "function"
        and player:getInventory() or nil
    local invItems = inventory and type(inventory.getItems) == "function"
        and inventory:getItems() or nil
    if invItems and type(invItems.size) == "function" and type(invItems.get) == "function" then
        for index = 0, invItems:size() - 1 do
            add(invItems:get(index))
        end
    elseif type(invItems) == "table" then
        for index = 1, #invItems do
            add(invItems[index])
        end
    end
    return output
end

local STATIONARY_RADIO_RADIUS = 4

local function findNearbyStationaryDevice(player, requireUnmuted)
    if not player or type(player.getSquare) ~= "function" then return nil end
    local okSq, sq = pcall(player.getSquare, player)
    if not okSq or not sq then return nil end
    local cell = (type(getCell) == "function" and getCell())
        or (type(sq.getCell) == "function" and sq:getCell())
        or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end
    local px = type(sq.getX) == "function" and sq:getX() or nil
    local py = type(sq.getY) == "function" and sq:getY() or nil
    local pz = type(sq.getZ) == "function" and sq:getZ() or 0
    if not px or not py then return nil end

    for dx = -STATIONARY_RADIO_RADIUS, STATIONARY_RADIO_RADIUS do
        for dy = -STATIONARY_RADIO_RADIUS, STATIONARY_RADIO_RADIUS do
            local okCell, checkSq = pcall(cell.getGridSquare, cell, px + dx, py + dy, pz)
            if okCell and checkSq and type(checkSq.getObjects) == "function" then
                local objs = checkSq:getObjects()
                if objs and type(objs.size) == "function" and type(objs.get) == "function" then
                    for i = 0, objs:size() - 1 do
                        local obj = objs:get(i)
                        if obj and type(obj.getDeviceData) == "function" then
                            local data = obj:getDeviceData()
                            if data and (requireUnmuted
                                and RadioDeviceState.IsActive(data, true)
                                or (not requireUnmuted and RadioDeviceState.IsAudible(data, true)))
                            then
                                return obj
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- The immersive Radio OS must only react to an item physically held by the
-- player.  GetPlayerDevices intentionally includes attached and equipped
-- radios for audio/state queries, so keep this narrower query separate.
function RadioDeviceState.GetHandheldDevices(player)
    local output, seen = {}, {}
    local function add(item)
        if not isRadioItem(item) or seen[item] then return end
        seen[item] = true
        output[#output + 1] = item
    end
    if player and player.getPrimaryHandItem then
        add(player:getPrimaryHandItem())
    end
    if player and player.getSecondaryHandItem then
        add(player:getSecondaryHandItem())
    end
    return output
end

function RadioDeviceState.FindHandheldDevice(player)
    for _, item in ipairs(RadioDeviceState.GetHandheldDevices(player)) do
        return item
    end
    return nil
end

function RadioDeviceState.FindPlayerDevice(player)
    for _, item in ipairs(RadioDeviceState.GetPlayerDevices(player)) do
        return item
    end
    return nil
end

function RadioDeviceState.HasPlayerDevice(player)
    return RadioDeviceState.FindPlayerDevice(player) ~= nil
end

function RadioDeviceState.FindActivePlayerDevice(player)
    for _, item in ipairs(RadioDeviceState.GetPlayerDevices(player)) do
        if RadioDeviceState.IsActive(item) then return item end
    end
    return findNearbyStationaryDevice(player, true)
end

function RadioDeviceState.FindAudiblePlayerDevice(player)
    for _, item in ipairs(RadioDeviceState.GetPlayerDevices(player)) do
        if RadioDeviceState.IsAudible(item) then return item end
    end
    return findNearbyStationaryDevice(player, false)
end

local DEFAULT_BASE_RANGE = 1500

local function safeCallMethod(obj, method, ...)
    if obj == nil or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

local function clamp01(v)
    v = tonumber(v) or 1.0
    if v < 0 then return 0 end
    if v > 1 then return 1 end
    return v
end

-- Shared authoritative RF range math (reused by both client Radio OS Signals
-- and server ActorInteraction / CommandRelayGate so SP & MP match identically).
function RadioDeviceState.EffectiveRange(device, player, trackingLevel)
    local data = getDeviceData(device)
    local baseRange = tonumber(safeCallMethod(data, "getTransmitRange")) or DEFAULT_BASE_RANGE
    if baseRange < 100 then baseRange = 100 end

    local condRatio = nil
    local durability = PsychopatzCore and PsychopatzCore.ItemDurability or nil
    if durability and type(durability.Get) == "function" and device then
        local okD, dur = pcall(durability.Get, device)
        if okD and type(dur) == "table" and tonumber(dur.ratio) ~= nil then
            condRatio = clamp01(dur.ratio)
        end
    end
    if condRatio == nil and device then
        local c = tonumber(safeCallMethod(device, "getCondition"))
        local cm = tonumber(safeCallMethod(device, "getConditionMax"))
        if c ~= nil and cm ~= nil and cm > 0 then
            condRatio = clamp01(c / cm)
        end
    end
    if condRatio == nil then condRatio = 1.0 end

    local lvl = tonumber(trackingLevel)
    if lvl == nil and player and Perks and Perks.Tracking then
        lvl = tonumber(safeCallMethod(player, "getPerkLevel", Perks.Tracking))
    end
    lvl = math.max(0, math.min(10, math.floor(lvl or 0)))

    local condMult = 0.70 + 0.30 * condRatio
    local skillMult = 1.0 + 0.025 * lvl
    return baseRange * condMult * skillMult
end

function RadioDeviceState.IsWithinEffectiveRange(player, targetX, targetY, device, trackingLevel)
    local tx, ty = tonumber(targetX), tonumber(targetY)
    if not tx or not ty then return true, 0, DEFAULT_BASE_RANGE end
    local px = player and tonumber(safeCallMethod(player, "getX")) or nil
    local py = player and tonumber(safeCallMethod(player, "getY")) or nil
    if not px or not py then return true, 0, DEFAULT_BASE_RANGE end
    local activeDev = device or RadioDeviceState.FindActivePlayerDevice(player)
    if not activeDev then return false, math.huge, 0 end
    local effRange = RadioDeviceState.EffectiveRange(activeDev, player, trackingLevel)
    local dx, dy = tx - px, ty - py
    local dist = math.sqrt(dx * dx + dy * dy)
    return dist <= effRange, dist, effRange
end

return RadioDeviceState
