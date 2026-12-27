-- Core-owned shared World Map display settings & Map Tools toggles.
-- Single source of truth consumed by PsychopatzCore, ProjectHoomans,
-- DynamicTrading (DTAbstract + DTLive), and future mods (zero duplicate toggles).
-- Persists cleanly to player:getModData().pcMapDisplaySettings.
-- Kahlua2-safe Lua 5.1.

local okMenu, Menu = pcall(require, "PsychopatzCore/UI/Map/PsychopatzMapToolsMenu_Registry")
if not okMenu or type(Menu) ~= "table" then Menu = nil end

PsychopatzCore = PsychopatzCore or {}
local Display = PsychopatzCore.MapDisplaySettings or {}
PsychopatzCore.MapDisplaySettings = Display

Display.MODDATA_KEY = "pcMapDisplaySettings"
if Display.SettlementsVisible == nil then Display.SettlementsVisible = true end
if Display.NamesVisible == nil then Display.NamesVisible = false end
if Display.RoutesVisible == nil then Display.RoutesVisible = true end
Display._listeners = Display._listeners or {}
Display._hydratedPlayer = Display._hydratedPlayer or nil
Display._revision = tonumber(Display._revision) or 0

local function tr(key, fallback)
    local translation = PsychopatzCore and PsychopatzCore.Translation
    if translation and type(translation.GetKey) == "function" then
        local ok, value = pcall(translation.GetKey, key, fallback)
        if ok and type(value) == "string" and value ~= "" then return value end
    end
    return fallback or key
end

local function currentPlayer(override)
    if override then return override end
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function hydrateFromPlayer(player)
    local p = currentPlayer(player)
    if not p or Display._hydratedPlayer == p then return end
    Display._hydratedPlayer = p
    if type(p.getModData) ~= "function" then return end
    local ok, md = pcall(p.getModData, p)
    if not ok or type(md) ~= "table" or type(md[Display.MODDATA_KEY]) ~= "table" then
        return
    end
    local saved = md[Display.MODDATA_KEY]
    if type(saved.settlements) == "boolean" then Display.SettlementsVisible = saved.settlements end
    if type(saved.names) == "boolean" then Display.NamesVisible = saved.names end
    if type(saved.routes) == "boolean" then Display.RoutesVisible = saved.routes end
end

local function saveToPlayer(player)
    local p = currentPlayer(player)
    if not p or type(p.getModData) ~= "function" then return end
    local ok, md = pcall(p.getModData, p)
    if not ok or type(md) ~= "table" then return end
    md[Display.MODDATA_KEY] = {
        settlements = Display.SettlementsVisible == true,
        names = Display.NamesVisible == true,
        routes = Display.RoutesVisible == true,
    }
end

local function notify(field, value)
    Display._revision = (tonumber(Display._revision) or 0) + 1
    saveToPlayer()
    for _, fn in pairs(Display._listeners) do
        if type(fn) == "function" then
            pcall(fn, field, value, Display._revision)
        end
    end
    local actorMap = PsychopatzCore and PsychopatzCore.SurvivorWorldActorMap or nil
    if actorMap and type(actorMap.InvalidateCache) == "function" then
        pcall(actorMap.InvalidateCache)
    end
    if type(Menu) == "table" and Menu.instance and type(Menu.instance.syncButtons) == "function" then
        pcall(Menu.instance.syncButtons, Menu.instance)
    end
end

function Display.GetRevision()
    return tonumber(Display._revision) or 0
end

function Display.Subscribe(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Display._listeners[id] = fn
    return true
end

function Display.AreSettlementsVisible()
    hydrateFromPlayer()
    return Display.SettlementsVisible == true
end

function Display.SetSettlementsVisible(visible)
    Display.SettlementsVisible = visible == true
    notify("settlements", Display.SettlementsVisible)
    return Display.SettlementsVisible
end

function Display.ToggleSettlements()
    return Display.SetSettlementsVisible(not Display.AreSettlementsVisible())
end

function Display.AreNamesVisible()
    hydrateFromPlayer()
    return Display.NamesVisible == true
end

function Display.SetNamesVisible(visible)
    Display.NamesVisible = visible == true
    notify("names", Display.NamesVisible)
    return Display.NamesVisible
end

function Display.ToggleNames()
    return Display.SetNamesVisible(not Display.AreNamesVisible())
end

function Display.AreRoutesVisible()
    hydrateFromPlayer()
    return Display.RoutesVisible == true
end

function Display.SetRoutesVisible(visible)
    Display.RoutesVisible = visible == true
    notify("routes", Display.RoutesVisible)
    return Display.RoutesVisible
end

function Display.ToggleRoutes()
    return Display.SetRoutesVisible(not Display.AreRoutesVisible())
end

function Display.GetSettlementsTitle()
    local on = Display.AreSettlementsVisible()
    return tr(
        on and "UI_PsychopatzMapTools_SettlementsOn" or "UI_PsychopatzMapTools_SettlementsOff",
        on and "SETTLEMENTS & ZONES: ON" or "SETTLEMENTS & ZONES: OFF"
    )
end

function Display.GetNamesTitle()
    local on = Display.AreNamesVisible()
    return tr(
        on and "UI_PsychopatzMapTools_NamesOn" or "UI_PsychopatzMapTools_NamesOff",
        on and "NAME TAGS: ON" or "NAME TAGS: OFF"
    )
end

function Display.GetRoutesTitle()
    local on = Display.AreRoutesVisible()
    return tr(
        on and "UI_PsychopatzMapTools_RoutesOn" or "UI_PsychopatzMapTools_RoutesOff",
        on and "TRAVEL ROUTES: ON" or "TRAVEL ROUTES: OFF"
    )
end

if type(Menu) == "table" and type(Menu.Register) == "function" then
    Menu.Register("PsychopatzCore:map_settlements", {
        order = 15,
        title = function() return Display.GetSettlementsTitle() end,
        tooltip = function()
            return Display.AreSettlementsVisible()
                and "Hide discovered settlement banners, territory zones, and base rings."
                or "Show discovered settlement banners, territory zones, and base rings."
        end,
        isActive = function() return Display.AreSettlementsVisible() end,
        onActivate = function() return Display.ToggleSettlements() end,
    })

    Menu.Register("PsychopatzCore:map_routes", {
        order = 18,
        title = function() return Display.GetRoutesTitle() end,
        tooltip = function()
            return Display.AreRoutesVisible()
                and "Hide active travel route lines for tracked caravans and survivors."
                or "Show active travel route lines for tracked caravans and survivors."
        end,
        isActive = function() return Display.AreRoutesVisible() end,
        onActivate = function() return Display.ToggleRoutes() end,
    })

    Menu.Register("PsychopatzCore:map_names", {
        order = 20,
        title = function() return Display.GetNamesTitle() end,
        tooltip = function()
            return Display.AreNamesVisible()
                and "Hide persistent name tags on map dots (focused and hovered still show)."
                or "Show persistent name tags on visible map dots."
        end,
        isActive = function() return Display.AreNamesVisible() end,
        onActivate = function() return Display.ToggleNames() end,
    })
end

local function resetSession()
    Display._hydratedPlayer = nil
end

if Events and not Display._hooksInstalled then
    Display._hooksInstalled = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(resetSession)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(resetSession)
    end
end

return Display
