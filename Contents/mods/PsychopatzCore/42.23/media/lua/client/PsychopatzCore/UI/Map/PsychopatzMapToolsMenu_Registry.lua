-- Provider-neutral registry for controls shown by the shared world-map tools
-- menu.  Consumers register actions; Core owns the menu lifecycle and UI.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"

local function compareByOrderThenId(left, right)
    local leftOrder = tonumber(left.order) or 100
    local rightOrder = tonumber(right.order) or 100
    if leftOrder == rightOrder then
        return tostring(left.id) < tostring(right.id)
    end
    return leftOrder < rightOrder
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.MapToolsMenu = PsychopatzCore.MapToolsMenu or {}

local Menu = PsychopatzCore.MapToolsMenu
local Store = PC_Registry.GetOrCreate("core.map_tools_menu", {
    onDuplicate = "replace",
    orderBy = compareByOrderThenId,
})
Menu.Registry = Store
Menu.EntriesByID = Store._entries

local function resolve(entry, field, fallback)
    local value = entry and entry[field]
    if type(value) == "function" then
        local ok, result = pcall(value, entry)
        if not ok then return fallback end
        value = result
    end
    if value == nil then return fallback end
    return value
end

function Menu.Resolve(entry, field, fallback)
    return resolve(entry, field, fallback)
end

function Menu.IsEntryVisible(entry)
    return resolve(entry, "visible", true) ~= false
end

function Menu.List()
    return Store:List()
end

function Menu.VisibleEntryCount()
    local count = 0
    for _, entry in ipairs(Menu.List()) do
        if Menu.IsEntryVisible(entry) then count = count + 1 end
    end
    return count
end

function Menu.Register(id, definition)
    id = tostring(id or "")
    if id == "" or type(definition) ~= "table"
        or type(definition.onActivate) ~= "function" then
        return false, "invalid_map_tools_entry"
    end

    definition.id = id
    definition.order = tonumber(definition.order) or 100
    Store:Register(id, definition, {
        owner = tostring(definition.source or definition.owner or "core"),
        replace = true,
    })
    if Menu.instance and type(Menu.instance.syncButtons) == "function" then
        Menu.instance:syncButtons()
    end
    return true
end

function Menu.Unregister(id)
    id = tostring(id or "")
    if id == "" or not Store:Unregister(id) then return false end
    if Menu.instance and type(Menu.instance.syncButtons) == "function" then
        Menu.instance:syncButtons()
    end
    return true
end

return Menu
