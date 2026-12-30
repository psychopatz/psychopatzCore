PsychopatzCore = PsychopatzCore or {}

local RadioDeviceState = rawget(PsychopatzCore, "RadioDeviceState") or {}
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

local function collectContainerRadios(container, addFn, depth)
    if not container or (depth or 0) > 2 then return end
    local invItems = type(container.getItems) == "function" and container:getItems() or nil
    if invItems and type(invItems.size) == "function" and type(invItems.get) == "function" then
        local count = tonumber(invItems:size()) or 0
        for index = 0, count - 1 do
            local item = invItems:get(index)
            if item then
                addFn(item)
                if (depth or 0) < 2 and type(item.getInventory) == "function" then
                    local okSub, subInv = pcall(item.getInventory, item)
                    if okSub and subInv and subInv ~= container then
                        collectContainerRadios(subInv, addFn, (depth or 0) + 1)
                    end
                end
            end
        end
    elseif type(invItems) == "table" then
        for index = 1, #invItems do
            local item = invItems[index]
            if item then
                addFn(item)
                if (depth or 0) < 2 and type(item.getInventory) == "function" then
                    local okSub, subInv = pcall(item.getInventory, item)
                    if okSub and subInv and subInv ~= container then
                        collectContainerRadios(subInv, addFn, (depth or 0) + 1)
                    end
                end
            end
        end
    end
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
    if inventory then
        collectContainerRadios(inventory, add, 0)
    end
    return output
end

-- Returns a human-readable placement tag ("held" | "belt" | "inventory" | "bag" | "ham")
-- so incoming call alarms and debug panels can show where the ringing radio is located.
function RadioDeviceState.DescribeDevicePlacement(player, device)
    if not device then return "none" end
    if RadioDeviceState.IsStationaryHam and RadioDeviceState.IsStationaryHam(device) then
        return "ham"
    end
    if not player then return "inventory" end
    if (player.getPrimaryHandItem and player:getPrimaryHandItem() == device)
        or (player.getSecondaryHandItem and player:getSecondaryHandItem() == device)
    then
        return "held"
    end
    local attached = player.getAttachedItems and player:getAttachedItems() or nil
    if attached and type(attached.size) == "function" and type(attached.get) == "function" then
        for i = 0, attached:size() - 1 do
            local att = attached:get(i)
            if att and type(att.getItem) == "function" and att:getItem() == device then
                return "belt"
            end
        end
    end
    local inv = type(player.getInventory) == "function" and player:getInventory() or nil
    if inv and type(inv.getItems) == "function" then
        local items = inv:getItems()
        if items and type(items.size) == "function" and type(items.get) == "function" then
            for i = 0, items:size() - 1 do
                if items:get(i) == device then return "inventory" end
            end
            return "bag"
        elseif type(items) == "table" then
            for i = 1, #items do
                if items[i] == device then return "inventory" end
            end
            return "bag"
        end
    end
    return "inventory"
end

local STATIONARY_RADIO_RADIUS = 4
RadioDeviceState._repeaters = RadioDeviceState._repeaters or {}
RadioDeviceState.MAX_REPEATERS = 8

local function safeCallMethod(obj, method, ...)
    if obj == nil or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

function RadioDeviceState.IsStationaryHam(device)
    if not device then return false end
    local data = getDeviceData(device)
    if data and type(data.getIsTwoWay) == "function" and data:getIsTwoWay() == true
        and type(data.getIsPortable) == "function" and data:getIsPortable() == false
    then
        return true
    end
    local ft = tostring(safeCallMethod(device, "getFullType") or "")
    if ft ~= "" and string.find(ft, "HamRadio", 1, true) ~= nil then
        return true
    end
    return false
end

local function saveRepeatersToPlayer(player)
    local p = player
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer()) or nil
    if not p or type(p.getModData) ~= "function" then return end
    local ok, md = pcall(p.getModData, p)
    if not ok or type(md) ~= "table" then return end
    local list = {}
    for _, rep in pairs(RadioDeviceState._repeaters) do
        if type(rep) == "table" and tonumber(rep.x) and tonumber(rep.y) then
            list[#list + 1] = {
                key = tostring(rep.key),
                x = tonumber(rep.x),
                y = tonumber(rep.y),
                z = tonumber(rep.z) or 0,
                range = tonumber(rep.range) or 7500,
            }
        end
    end
    md.pcBaseHamRepeaters = list
end

local function hydrateRepeatersFromPlayer(player)
    if not player or RadioDeviceState._hydratedRepeatersPlayer == player then return end
    RadioDeviceState._hydratedRepeatersPlayer = player
    if type(player.getModData) ~= "function" then return end
    local ok, md = pcall(player.getModData, player)
    if not ok or type(md) ~= "table" or type(md.pcBaseHamRepeaters) ~= "table" then return end
    for i = 1, #md.pcBaseHamRepeaters do
        local raw = md.pcBaseHamRepeaters[i]
        if type(raw) == "table" and tonumber(raw.x) and tonumber(raw.y) then
            local key = tostring(raw.key or string.format("%d:%d:%d", math.floor(raw.x), math.floor(raw.y), math.floor(raw.z or 0)))
            if not RadioDeviceState._repeaters[key] then
                RadioDeviceState._repeaters[key] = {
                    key = key,
                    x = tonumber(raw.x),
                    y = tonumber(raw.y),
                    z = tonumber(raw.z) or 0,
                    range = math.max(1500, tonumber(raw.range) or 7500),
                }
            end
        end
    end
end

function RadioDeviceState.RegisterBaseRepeater(device, x, y, z, player)
    if not device then return nil end
    local data = getDeviceData(device)
    if not data or not RadioDeviceState.IsActive(data, true) then return nil end
    if not RadioDeviceState.IsStationaryHam(device) then return nil end
    local rx = tonumber(x) or tonumber(safeCallMethod(device, "getX"))
    local ry = tonumber(y) or tonumber(safeCallMethod(device, "getY"))
    local rz = tonumber(z) or tonumber(safeCallMethod(device, "getZ")) or 0
    if not rx or not ry then return nil end
    local key = string.format("%d:%d:%d", math.floor(rx), math.floor(ry), math.floor(rz))
    local range = tonumber(safeCallMethod(data, "getTransmitRange")) or 7500
    if range < 1500 then range = 1500 end
    local entry = {
        key = key,
        x = rx,
        y = ry,
        z = rz,
        range = range,
        device = device,
    }
    RadioDeviceState._repeaters[key] = entry
    -- Cap bounded repeater table
    local count, oldestKey = 0, nil
    for k in pairs(RadioDeviceState._repeaters) do
        count = count + 1
        if not oldestKey and k ~= key then oldestKey = k end
    end
    if count > RadioDeviceState.MAX_REPEATERS and oldestKey then
        RadioDeviceState._repeaters[oldestKey] = nil
    end
    saveRepeatersToPlayer(player)
    return entry
end

function RadioDeviceState.ClearRepeaters()
    RadioDeviceState._repeaters = {}
    RadioDeviceState._hydratedRepeatersPlayer = nil
end

local function isRepeaterPowered(rep)
    if type(rep) ~= "table" then return false end
    local cell = type(getCell) == "function" and getCell() or nil
    if cell and type(cell.getGridSquare) == "function" then
        local okSq, sq = pcall(cell.getGridSquare, cell, math.floor(rep.x), math.floor(rep.y), math.floor(rep.z or 0))
        if okSq and sq and type(sq.getObjects) == "function" then
            -- Chunk is loaded: verify the HAM radio is actually still there, ON, and powered!
            local objs = sq:getObjects()
            local foundActive = false
            if objs and type(objs.size) == "function" and type(objs.get) == "function" then
                for i = 0, objs:size() - 1 do
                    local obj = objs:get(i)
                    if obj and type(obj.getDeviceData) == "function" then
                        local data = obj:getDeviceData()
                        if data and RadioDeviceState.IsActive(data, true) and RadioDeviceState.IsStationaryHam(obj) then
                            rep.range = math.max(1500, tonumber(safeCallMethod(data, "getTransmitRange")) or rep.range)
                            foundActive = true
                            break
                        end
                    end
                end
            end
            return foundActive
        end
    end
    -- Chunk unloaded: keep repeater active if we have no loaded proof of power loss
    if rep.device then
        local data = getDeviceData(rep.device)
        if data and type(data.getIsTurnedOn) == "function" then
            local okOn, isOn = pcall(data.getIsTurnedOn, data)
            if okOn and isOn == false then return false end
        end
        if data and type(data.getPower) == "function" then
            local okP, pwr = pcall(data.getPower, data)
            if okP and tonumber(pwr) ~= nil and tonumber(pwr) <= 0 then return false end
        end
    end
    return true
end

function RadioDeviceState.FindNearbyStationaryHam(player)
    local dev = RadioDeviceState.FindNearbyStationaryDevice
        and RadioDeviceState.FindNearbyStationaryDevice(player, true) or nil
    if dev and RadioDeviceState.IsStationaryHam(dev) then
        return dev
    end
    return nil
end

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
                                if RadioDeviceState.IsStationaryHam(obj) then
                                    RadioDeviceState.RegisterBaseRepeater(obj, px + dx, py + dy, pz)
                                end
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

RadioDeviceState.FindNearbyStationaryDevice = findNearbyStationaryDevice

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

function RadioDeviceState.GetActiveBaseRepeater(player, targetX, targetY)
    if not player then return nil end
    hydrateRepeatersFromPlayer(player)
    local px = tonumber(safeCallMethod(player, "getX"))
    local py = tonumber(safeCallMethod(player, "getY"))
    if not px or not py then return nil end
    local tx, ty = tonumber(targetX), tonumber(targetY)
    local best, bestRange = nil, 0
    local deadKeys = {}
    for k, rep in pairs(RadioDeviceState._repeaters) do
        if not isRepeaterPowered(rep) then
            deadKeys[#deadKeys + 1] = k
        else
            local dxP, dyP = rep.x - px, rep.y - py
            local distP = math.sqrt(dxP * dxP + dyP * dyP)
            local repRange = tonumber(rep.range) or 7500
            if distP <= repRange then
                local targetOk = true
                if tx and ty then
                    local dxT, dyT = tx - rep.x, ty - rep.y
                    targetOk = math.sqrt(dxT * dxT + dyT * dyT) <= repRange
                end
                if targetOk and repRange > bestRange then
                    best = rep
                    bestRange = repRange
                end
            end
        end
    end
    if #deadKeys > 0 then
        for i = 1, #deadKeys do
            RadioDeviceState._repeaters[deadKeys[i]] = nil
        end
        saveRepeatersToPlayer(player)
    end
    return best
end

-- Unified radio link check:
--   1. Player MUST have an active powered radio ON (handheld/holstered/inventory/bag or nearby HAM).
--      When `opts.allowMutedMic == true` (for receiving incoming call alarms), any turned-on,
--      powered, audible radio suffices even if the microphone is muted.
--   2. Succeeds directly if target is within handheld EffectiveRange, OR via a powered Base HAM Repeater.
function RadioDeviceState.ResolveRadioLink(player, targetX, targetY, device, trackingLevel, opts)
    opts = type(opts) == "table" and opts or nil
    local allowMutedMic = opts and opts.allowMutedMic == true
    local activeDev = device or RadioDeviceState.FindActivePlayerDevice(player)
    if not activeDev and allowMutedMic then
        activeDev = RadioDeviceState.FindAudiblePlayerDevice(player)
    end
    if not activeDev then
        local anyDev = RadioDeviceState.FindPlayerDevice(player)
        local reason = "no_radio"
        if anyDev then
            local _, valErr
            if allowMutedMic then
                _, valErr = validateAudible(anyDev, true)
            else
                _, valErr = RadioDeviceState.Validate(anyDev, true)
            end
            reason = valErr or "turned_off"
        end
        return {
            active = false,
            inRange = false,
            viaRepeater = false,
            isHam = false,
            reason = reason,
            distance = math.huge,
            effectiveRange = 0,
        }
    end
    local isHam = RadioDeviceState.IsStationaryHam(activeDev)
    local effRange = RadioDeviceState.EffectiveRange(activeDev, player, trackingLevel)
    local tx, ty = tonumber(targetX), tonumber(targetY)
    if not tx or not ty then
        return {
            active = true,
            inRange = true,
            viaRepeater = false,
            isHam = isHam,
            device = activeDev,
            distance = 0,
            effectiveRange = effRange,
        }
    end
    local px = player and tonumber(safeCallMethod(player, "getX")) or nil
    local py = player and tonumber(safeCallMethod(player, "getY")) or nil
    if not px or not py then
        return {
            active = true,
            inRange = true,
            viaRepeater = false,
            isHam = isHam,
            device = activeDev,
            distance = 0,
            effectiveRange = effRange,
        }
    end
    local dx, dy = tx - px, ty - py
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= effRange then
        return {
            active = true,
            inRange = true,
            viaRepeater = false,
            isHam = isHam,
            device = activeDev,
            distance = dist,
            effectiveRange = effRange,
        }
    end
    local rep = RadioDeviceState.GetActiveBaseRepeater(player, tx, ty)
    if rep then
        return {
            active = true,
            inRange = true,
            viaRepeater = true,
            isHam = true,
            device = activeDev,
            repeater = rep,
            distance = dist,
            effectiveRange = math.max(effRange, tonumber(rep.range) or effRange),
        }
    end
    return {
        active = true,
        inRange = false,
        viaRepeater = false,
        isHam = isHam,
        device = activeDev,
        reason = "out_of_range",
        distance = dist,
        effectiveRange = effRange,
    }
end

function RadioDeviceState.IsWithinEffectiveRange(player, targetX, targetY, device, trackingLevel)
    local link = RadioDeviceState.ResolveRadioLink(player, targetX, targetY, device, trackingLevel)
    return link.active == true and link.inRange == true, link.distance, link.effectiveRange, link.viaRepeater == true
end

if Events and not RadioDeviceState._repeaterResetInstalled then
    RadioDeviceState._repeaterResetInstalled = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(RadioDeviceState.ClearRepeaters)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(RadioDeviceState.ClearRepeaters)
    end
end

return RadioDeviceState
