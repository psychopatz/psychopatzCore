local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"

local function compareByOrderThenTitle(left, right)
    if left.order == right.order then
        return tostring(left.title) < tostring(right.title)
    end
    return (left.order or 0) < (right.order or 0)
end

local function compareByOrderThenSource(left, right)
    if left.order == right.order then
        return tostring(left.source) < tostring(right.source)
    end
    return (left.order or 0) < (right.order or 0)
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.DebugHub = PsychopatzCore.DebugHub or {}

local Hub = PsychopatzCore.DebugHub
local Store = PC_Registry.GetOrCreate("core.debug_hub.tools", {
    onDuplicate = "replace",
    orderBy = compareByOrderThenTitle,
})
Hub.Registry = Store
Hub.tools = Store._entries
Hub.groupExpanded = Hub.groupExpanded or {}
Hub.DEFAULT_SOURCE = Hub.DEFAULT_SOURCE or "Psychopatz Core"
Hub.DEFAULT_SURFACE = Hub.DEFAULT_SURFACE or "global"

local function requestedSurface(filter)
    if type(filter) == "table" then
        filter = filter.surface
    end
    if filter == nil then return nil end
    filter = tostring(filter)
    return filter ~= "" and filter or nil
end

local function requestedQuery(filter)
    if type(filter) ~= "table" or filter.query == nil then return "" end
    local query = string.lower(tostring(filter.query))
    query = string.gsub(query, "^%s+", "")
    query = string.gsub(query, "%s+$", "")
    return query
end

function Hub.MatchesSurface(definition, filter)
    if type(definition) ~= "table" then return false end
    local surface = requestedSurface(filter)
    if not surface then return true end
    return tostring(definition.surface or Hub.DEFAULT_SURFACE) == surface
end

function Hub.MatchesQuery(definition, filter)
    if type(definition) ~= "table" then return false end
    local query = requestedQuery(filter)
    if query == "" then return true end
    return string.find(string.lower(tostring(definition.title or "")), query, 1, true) ~= nil
        or string.find(string.lower(tostring(definition.description or "")), query, 1, true) ~= nil
        or string.find(string.lower(tostring(definition.source or "")), query, 1, true) ~= nil
        or string.find(string.lower(tostring(definition.id or "")), query, 1, true) ~= nil
end

function Hub.IsAvailable(definition)
    if type(definition) ~= "table"
        or type(definition.available) ~= "function" then
        return false
    end
    -- Provider availability is an addon-owned callback boundary.  A broken
    -- provider must disable its row without taking down the shared UI.
    local ok, available = pcall(definition.available)
    return ok and available == true
end

function Hub.RegisterTool(definition)
    if type(definition) ~= "table" or type(definition.id) ~= "string" or definition.id == "" then
        return false
    end
    if type(definition.title) ~= "string" or type(definition.action) ~= "function" then
        return false
    end

    definition.description = tostring(definition.description or "")
    definition.source = tostring(definition.source or Hub.DEFAULT_SOURCE)
    if definition.source == "" then definition.source = Hub.DEFAULT_SOURCE end
    definition.surface = tostring(definition.surface or Hub.DEFAULT_SURFACE)
    if definition.surface == "" then definition.surface = Hub.DEFAULT_SURFACE end
    definition.order = tonumber(definition.order) or 1000
    definition.available = type(definition.available) == "function" and definition.available or function() return true end
    Store:Register(definition.id, definition, {
        owner = definition.source,
        replace = true,
    })

    if Hub.Window and Hub.Window.instance then
        Hub.Window.instance:rebuildCards()
    end
    return true
end

function Hub.UnregisterTool(id)
    Store:Unregister(tostring(id or ""))
    if Hub.Window and Hub.Window.instance then
        Hub.Window.instance:rebuildCards()
    end
end

function Hub.GetTools(filter)
    local result = {}
    local list = Store:List()
    for i = 1, #list do
        local definition = list[i]
        if Hub.MatchesSurface(definition, filter)
            and Hub.MatchesQuery(definition, filter) then
            result[#result + 1] = definition
        end
    end
    return result
end

function Hub.IsGroupExpanded(source)
    local key = tostring(source or Hub.DEFAULT_SOURCE)
    return Hub.groupExpanded[key] == true
end

function Hub.SetGroupExpanded(source, expanded)
    local key = tostring(source or Hub.DEFAULT_SOURCE)
    Hub.groupExpanded[key] = expanded == true
    if Hub.Window and Hub.Window.instance then
        Hub.Window.instance:rebuildCards()
    end
    return Hub.groupExpanded[key]
end

function Hub.GetToolGroups(filter)
    local groupsBySource = {}
    local groups = {}

    for _, definition in ipairs(Hub.GetTools(filter)) do
        local source = tostring(definition.source or Hub.DEFAULT_SOURCE)
        local group = groupsBySource[source]
        if not group then
            group = {
                source = source,
                order = definition.order,
                tools = {},
            }
            groupsBySource[source] = group
            groups[#groups + 1] = group
        end
        group.tools[#group.tools + 1] = definition
    end

    local hasQuery = requestedQuery(filter) ~= ""
    PC_Util.sort(groups, compareByOrderThenSource)
    for _, group in ipairs(groups) do
        group.expanded = hasQuery or Hub.IsGroupExpanded(group.source)
    end
    return groups
end

function Hub.Close(surface)
    local window = Hub.Window and Hub.Window.instance
    if window and surface
        and tostring(window.surface or Hub.DEFAULT_SURFACE)
            ~= tostring(surface) then
        return false
    end
    if window and type(window.close) == "function" then
        window:close()
        return true
    end
    return false
end

return Hub
