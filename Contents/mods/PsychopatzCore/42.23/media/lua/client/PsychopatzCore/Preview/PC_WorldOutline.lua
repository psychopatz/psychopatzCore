-- Shared leased priority outline primitive over PZ's native
-- IsoObject:setOutlineHighlight / setOutlineHighlightCol.
-- Event-driven (zero OnTick loops): multiple consumers (context hover, inline
-- chat, NPC monitor, Preview Hub corpses/turned zombies) can outline objects
-- cleanly without wiping one another's active highlight.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and PsychopatzCore.RuntimeRole.AllowsClientCode
    and not PsychopatzCore.RuntimeRole.AllowsClientCode()
then return end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldOutline = PsychopatzCore.WorldOutline or {}

local Outline = PsychopatzCore.WorldOutline
Outline.VERSION = 1

-- leases[playerNum][object][ownerKey] = { priority = number, color = { r, g, b, a } }
-- ownerObjects[playerNum][ownerKey][object] = true
Outline._leases = Outline._leases or {}
Outline._ownerObjects = Outline._ownerObjects or {}

local DEFAULT_COLOR = { r = 0.25, g = 0.85, b = 1.0, a = 1.0 }

local function normalizePlayer(playerNum)
    local idx = math.floor(tonumber(playerNum) or 0)
    return idx >= 0 and idx or 0
end

local function normalizeColor(color)
    if type(color) ~= "table" then return DEFAULT_COLOR end
    return {
        r = tonumber(color.r) or DEFAULT_COLOR.r,
        g = tonumber(color.g) or DEFAULT_COLOR.g,
        b = tonumber(color.b) or DEFAULT_COLOR.b,
        a = tonumber(color.a) or 1.0,
    }
end

local function applyNative(playerNum, obj, enabled, color)
    if not obj or type(obj.setOutlineHighlight) ~= "function" then
        return false
    end
    if enabled == true then
        pcall(obj.setOutlineHighlight, obj, playerNum, true)
        if type(obj.setOutlineHighlightCol) == "function" then
            local c = normalizeColor(color)
            pcall(obj.setOutlineHighlightCol, obj, playerNum, c.r, c.g, c.b, c.a)
        end
    else
        pcall(obj.setOutlineHighlight, obj, playerNum, false)
    end
    return true
end

local function reconcileObject(playerNum, obj)
    local byObj = Outline._leases[playerNum]
    local owners = byObj and byObj[obj] or nil
    if not owners then
        applyNative(playerNum, obj, false, nil)
        return nil
    end
    local bestOwner = nil
    local bestPri = -math.huge
    local bestColor = nil
    for ownerKey, entry in pairs(owners) do
        local pri = tonumber(entry and entry.priority) or 0
        if pri > bestPri or (pri == bestPri and tostring(ownerKey) < tostring(bestOwner or "")) then
            bestPri = pri
            bestOwner = ownerKey
            bestColor = entry.color
        end
    end
    if bestOwner ~= nil then
        applyNative(playerNum, obj, true, bestColor)
        return bestOwner
    end
    byObj[obj] = nil
    applyNative(playerNum, obj, false, nil)
    return nil
end

function Outline.Set(ownerKey, playerNum, obj, color, priority)
    ownerKey = tostring(ownerKey or "")
    if ownerKey == "" or not obj then return false end
    playerNum = normalizePlayer(playerNum)
    local byObj = Outline._leases[playerNum]
    if not byObj then
        byObj = {}
        Outline._leases[playerNum] = byObj
    end
    local owners = byObj[obj]
    if not owners then
        owners = {}
        byObj[obj] = owners
    end
    owners[ownerKey] = {
        priority = tonumber(priority) or 50,
        color = normalizeColor(color),
    }
    local byOwner = Outline._ownerObjects[playerNum]
    if not byOwner then
        byOwner = {}
        Outline._ownerObjects[playerNum] = byOwner
    end
    local objSet = byOwner[ownerKey]
    if not objSet then
        objSet = {}
        byOwner[ownerKey] = objSet
    end
    objSet[obj] = true
    reconcileObject(playerNum, obj)
    return true
end

local function isEmpty(tbl)
    if type(tbl) ~= "table" then return true end
    for _ in pairs(tbl) do
        return false
    end
    return true
end

function Outline.Clear(ownerKey, playerNum, obj)
    ownerKey = tostring(ownerKey or "")
    if ownerKey == "" or not obj then return false end
    playerNum = normalizePlayer(playerNum)
    local byObj = Outline._leases[playerNum]
    local owners = byObj and byObj[obj] or nil
    if owners then
        owners[ownerKey] = nil
        if isEmpty(owners) then
            byObj[obj] = nil
        end
    end
    local byOwner = Outline._ownerObjects[playerNum]
    local objSet = byOwner and byOwner[ownerKey] or nil
    if objSet then
        objSet[obj] = nil
        if isEmpty(objSet) then
            byOwner[ownerKey] = nil
        end
    end
    reconcileObject(playerNum, obj)
    return true
end

function Outline.ClearOwner(ownerKey, playerNum)
    ownerKey = tostring(ownerKey or "")
    if ownerKey == "" then return 0 end
    playerNum = normalizePlayer(playerNum)
    local byOwner = Outline._ownerObjects[playerNum]
    local objSet = byOwner and byOwner[ownerKey] or nil
    if not objSet then return 0 end
    local objs = {}
    for obj in pairs(objSet) do
        objs[#objs + 1] = obj
    end
    byOwner[ownerKey] = nil
    local byObj = Outline._leases[playerNum]
    for i = 1, #objs do
        local obj = objs[i]
        local owners = byObj and byObj[obj] or nil
        if owners then
            owners[ownerKey] = nil
            if isEmpty(owners) then
                byObj[obj] = nil
            end
        end
        reconcileObject(playerNum, obj)
    end
    return #objs
end

function Outline.IsHighlightedBy(ownerKey, playerNum, obj)
    ownerKey = tostring(ownerKey or "")
    if ownerKey == "" or not obj then return false end
    playerNum = normalizePlayer(playerNum)
    local byObj = Outline._leases[playerNum]
    local owners = byObj and byObj[obj] or nil
    return owners ~= nil and owners[ownerKey] ~= nil
end

function Outline.ActiveOwner(playerNum, obj)
    if not obj then return nil end
    playerNum = normalizePlayer(playerNum)
    local byObj = Outline._leases[playerNum]
    local owners = byObj and byObj[obj] or nil
    if not owners then return nil end
    local bestOwner = nil
    local bestPri = -math.huge
    for ownerKey, entry in pairs(owners) do
        local pri = tonumber(entry and entry.priority) or 0
        if pri > bestPri or (pri == bestPri and tostring(ownerKey) < tostring(bestOwner or "")) then
            bestPri = pri
            bestOwner = ownerKey
        end
    end
    return bestOwner
end

function Outline.ResetAll()
    for playerNum, byObj in pairs(Outline._leases) do
        for obj in pairs(byObj) do
            applyNative(playerNum, obj, false, nil)
        end
    end
    Outline._leases = {}
    Outline._ownerObjects = {}
end

if Events and not Outline._resetHooked then
    Outline._resetHooked = true
    if Events.OnMainMenuEnter and Events.OnMainMenuEnter.Add then
        Events.OnMainMenuEnter.Add(Outline.ResetAll)
    end
    if Events.OnResetLua and Events.OnResetLua.Add then
        Events.OnResetLua.Add(Outline.ResetAll)
    end
end

return Outline
