-- World Map right-click context menu for triggering detected Build 42 world events
-- (House Alarm, Helicopter, Gunfire, Scream, Thunder, Weather, Power Shutoff, Gossip)
-- directly at the clicked (worldX, worldY) map coordinates.
-- Reuses PsychopatzCore.MapHost.Contexts + PsychopatzCore.WorldEventDebugTriggers.
-- Zero overhead when Debug is OFF; Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local MapHost = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
local Hub = require "PsychopatzCore/UI/PsychopatzDebugHubRegistry"
local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"

PsychopatzCore = PsychopatzCore or {}
local MapContext = PsychopatzCore.WorldEventDebugMapContext or {}
PsychopatzCore.WorldEventDebugMapContext = MapContext

local function call(object, method, ...)
    local fn = object and object[method]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, object, ...)
    return ok and value or nil
end

local function canUseDebug(player)
    local dbg = PsychopatzCore and PsychopatzCore.Debug or nil
    if not dbg or type(dbg.CanUse) ~= "function" then return false end
    return player ~= nil and dbg.CanUse(player) == true
end

local function resolveState(map, x, y)
    local playerNum = tonumber(map and map.playerNum) or 0
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(playerNum))
        or (type(getPlayer) == "function" and getPlayer()) or nil
    if not canUseDebug(player) or not map or not map.mapAPI then
        return nil
    end
    local worldX = call(map.mapAPI, "uiToWorldX", x, y)
    local worldY = call(map.mapAPI, "uiToWorldY", x, y)
    if worldX == nil or worldY == nil then return nil end
    return {
        player = player,
        worldX = math.floor(tonumber(worldX) or 0),
        worldY = math.floor(tonumber(worldY) or 0),
        z = math.floor(tonumber(call(player, "getZ")) or 0),
    }
end

local function buildSubmenu(context, state)
    if not context or not state or type(context.addOption) ~= "function" then
        return false
    end
    local rootLabel = "[Debug] Trigger World Event Here ("
        .. tostring(state.worldX) .. ", " .. tostring(state.worldY) .. ")"
    local rootOpt = context:addOption(rootLabel, nil, nil)
    if not rootOpt or type(context.getNew) ~= "function" or type(context.addSubMenu) ~= "function" then
        return false
    end

    local rootSub = context:getNew(context)
    context:addSubMenu(rootOpt, rootSub)

    local wx, wy, wz = state.worldX, state.worldY, state.z
    Triggers.SyncDynamicWeatherTriggers()
    if type(Triggers.SyncWorldEventArchetypes) == "function" then
        Triggers.SyncWorldEventArchetypes()
    end

    rootSub:addOption("Open World Event Debug Lab (Target: " .. tostring(wx) .. ", " .. tostring(wy) .. ")", nil, function()
        local ui = require "PsychopatzCore/UI/PsychopatzWorldEventDebugWindow"
        if ui and type(ui.Open) == "function" then
            ui.Open({ x = wx, y = wy, z = wz })
        end
    end)

    local categories = Triggers.CATEGORIES or {}
    for cIdx = 1, #categories do
        local cat = categories[cIdx]
        local items = Triggers.List(cat.id)
        if #items > 0 then
            local catOpt = rootSub:addOption(tostring(cat.label or cat.id), nil, nil)
            local catSub = rootSub:getNew(rootSub)
            rootSub:addSubMenu(catOpt, catSub)
            for i = 1, #items do
                local trig = items[i]
                local trigID = trig.id
                catSub:addOption(tostring(trig.label or trigID), nil, function()
                    Triggers.RequestFromClient(trigID, wx, wy, wz)
                end)
            end
        end
    end
    return true
end

MapHost.Contexts.Register("PsychopatzCore:world_event_debug", {
    order = 25,
    available = function(map, x, y)
        return resolveState(map, x, y) ~= nil
    end,
    augment = function(map, context, x, y)
        local ok, added = pcall(buildSubmenu, context, resolveState(map, x, y))
        return ok and added == true
    end,
})

Hub.RegisterTool({
    id = "psychopatz.world_event_triggers",
    source = "Psychopatz Core",
    surface = "global",
    order = 45,
    title = "World Event & Signal Debug Lab",
    description = "Trigger real native Build 42 world events (alarms, chopper, gunfire, thunder, weather, power/water), inspect dynamically detected vanilla & modded pipelines, and watch live EngineSignals flow.",
    available = function()
        local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
            or (type(getPlayer) == "function" and getPlayer()) or nil
        return canUseDebug(player)
    end,
    action = function()
        local ui = require "PsychopatzCore/UI/PsychopatzWorldEventDebugWindow"
        if ui and type(ui.Toggle) == "function" then
            return ui.Toggle()
        end
        return false
    end,
})

MapContext.Installed = true

return MapContext
