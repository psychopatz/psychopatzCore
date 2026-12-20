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

return RadioDeviceState
