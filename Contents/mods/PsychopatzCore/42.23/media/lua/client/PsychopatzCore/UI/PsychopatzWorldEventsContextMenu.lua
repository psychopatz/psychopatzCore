-- Player-facing Right-Click Context Menu for Unified World Events (PsychopatzCore).
-- Adds "World Events (N)" to World Right-Click and World Map Right-Click.
-- Available to all players (non-debug). Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local okMH, MapHost = pcall(require, "PsychopatzCore/UI/Map/PsychopatzMapHost")
if not okMH then MapHost = nil end

PsychopatzCore = PsychopatzCore or {}
local ContextMenu = rawget(PsychopatzCore, "WorldEventsContextMenu") or {}
PsychopatzCore.WorldEventsContextMenu = ContextMenu

if ContextMenu._installed then
    return ContextMenu
end
ContextMenu._installed = true

local function getSync()
    local sync = PsychopatzCore and rawget(PsychopatzCore, "WorldEventsSync") or nil
    if not sync then
        local ok, loaded = pcall(require, "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync")
        if ok and type(loaded) == "table" then sync = loaded end
    end
    return sync
end

local function formatLabel()
    local base = "World Events"
    local tr = PsychopatzCore and PsychopatzCore.Translation or nil
    if tr and type(tr.GetKey) == "function" then
        base = tr.GetKey("ContextMenu_Psychopatz_WorldEvents", base)
    elseif type(getTextOrNull) == "function" then
        local ok, txt = pcall(getTextOrNull, "ContextMenu_Psychopatz_WorldEvents")
        if ok and type(txt) == "string" and txt ~= "" then base = txt end
    end
    local sync = getSync()
    local count = (sync and type(sync.GetActiveCount) == "function") and (tonumber(sync.GetActiveCount()) or 0) or 0
    if count > 0 then
        return base .. " (" .. tostring(count) .. ")"
    end
    return base
end

local function openBoard()
    pcall(require, "PsychopatzCore/UI/PsychopatzWorldEventsWindow")
    local ui = PsychopatzCore and PsychopatzCore.WorldEventsUI or nil
    if ui and type(ui.Open) == "function" then
        ui.Open()
    end
end

function ContextMenu.OnFillWorldObjectContextMenu(playerNum, context, worldObjects, test)
    if test or not context or type(context.addOption) ~= "function" then return end
    context:addOption(formatLabel(), nil, openBoard)
end

if Events and Events.OnFillWorldObjectContextMenu
    and type(Events.OnFillWorldObjectContextMenu.Add) == "function"
then
    Events.OnFillWorldObjectContextMenu.Add(ContextMenu.OnFillWorldObjectContextMenu)
end

if MapHost and MapHost.Contexts and type(MapHost.Contexts.Register) == "function" then
    MapHost.Contexts.Register("PsychopatzCore:world_events_board", {
        order = 15,
        available = function() return true end,
        augment = function(_, context)
            if not context or type(context.addOption) ~= "function" then return false end
            context:addOption(formatLabel(), nil, openBoard)
            return true
        end,
    })
end

return ContextMenu
