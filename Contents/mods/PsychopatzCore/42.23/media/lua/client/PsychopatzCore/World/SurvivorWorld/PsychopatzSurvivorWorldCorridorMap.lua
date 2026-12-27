-- Debug world-map overlay for PsychopatzCore's dynamic MetaGrid street &
-- settlement corridor graph. Shared by DynamicTrading (DTAbstract) and
-- Project Hoomans; renders only when Core debug presentation is enabled.

local Client = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local CorridorGraph = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local ScavengeLedger = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local WorldEvents = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SurvivorWorldCorridorMap =
    PsychopatzCore.SurvivorWorldCorridorMap or {}

local CorridorMap = PsychopatzCore.SurvivorWorldCorridorMap
-- Opt-in via Map Tools ("CORRIDOR GRAPH") so the MetaGrid node web never
-- clutters normal debug actor/route inspection unless explicitly toggled ON.
CorridorMap.Enabled = CorridorMap.Enabled == true
CorridorMap.ResourcesEnabled = CorridorMap.ResourcesEnabled == true

function CorridorMap.IsEnabled()
    return CorridorMap.Enabled == true
end

function CorridorMap.SetEnabled(enabled)
    CorridorMap.Enabled = enabled == true
    return CorridorMap.Enabled
end

function CorridorMap.IsResourcesEnabled()
    return CorridorMap.ResourcesEnabled == true
end

function CorridorMap.SetResourcesEnabled(enabled)
    CorridorMap.ResourcesEnabled = enabled == true
    return CorridorMap.ResourcesEnabled
end

local function canUseDebug()
    if Client and type(Client.CanUseDebugPresentation) == "function" then
        return Client.CanUseDebugPresentation() == true
    end
    if Client and type(Client.IsDebugPresentationEnabled) == "function" then
        return Client.IsDebugPresentationEnabled() == true
    end
    return false
end

local function isDebugVisible()
    return CorridorMap.Enabled == true and canUseDebug()
end

local function isResourcesVisible()
    return CorridorMap.ResourcesEnabled == true and canUseDebug()
end

CorridorMap._lastEnsureAtMs = tonumber(CorridorMap._lastEnsureAtMs) or 0
CorridorMap._lastEnsureSector = CorridorMap._lastEnsureSector or nil

local function nowMs()
    if type(getTimestampMs) == "function" then
        local v = tonumber(getTimestampMs())
        if v then return v end
    end
    if type(getTimeInMillis) == "function" then
        local v = tonumber(getTimeInMillis())
        if v then return v end
    end
    return 0
end

local function ensureViewportSectors()
    if type(CorridorGraph.EnsureSector) ~= "function" or type(CorridorGraph.SectorCoords) ~= "function" then
        return
    end
    local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer()) or nil
    if not p or type(p.getX) ~= "function" or type(p.getY) ~= "function" then return end
    local okX, px = pcall(p.getX, p)
    local okY, py = pcall(p.getY, p)
    if not (okX and okY and tonumber(px) and tonumber(py)) then return end
    local sx, sy = CorridorGraph.SectorCoords(tonumber(px), tonumber(py))
    local secKey = tostring(sx) .. ":" .. tostring(sy)
    local t = nowMs()
    if CorridorMap._lastEnsureSector == secKey and t > 0 and CorridorMap._lastEnsureAtMs > 0
        and (t - CorridorMap._lastEnsureAtMs) < 1500
    then
        return
    end
    CorridorMap._lastEnsureSector = secKey
    CorridorMap._lastEnsureAtMs = t
    for dx = -2, 2 do
        for dy = -2, 2 do
            pcall(CorridorGraph.EnsureSector, sx + dx, sy + dy)
        end
    end
end

function CorridorMap.ListDiagnostics()
    local rows = {}
    local snapshot = CorridorGraph.GetDebugSnapshot()
    if type(snapshot) == "table" then
        local nodes = snapshot.nodes or {}
        for i = 1, #nodes do
            local n = nodes[i]
            if n.kind == "settlement" then
                rows[#rows + 1] = {
                    id = tostring(n.id),
                    label = tostring(n.label or n.id),
                    kind = "corridor_settlement",
                    x = n.x,
                    y = n.y,
                    detail = "owner=" .. tostring(n.owner or "ai")
                        .. " demand=" .. tostring(n.demandLevel or "normal")
                        .. " food=" .. string.format("%.0f%%", (tonumber(n.foodRatio) or 1) * 100)
                        .. " nodes=" .. tostring(#nodes)
                        .. " edges=" .. tostring(#(snapshot.edges or {})),
                }
            end
        end
    end
    local events = WorldEvents and type(WorldEvents.List) == "function"
        and WorldEvents.List() or {}
    for i = 1, #events do
        local ev = events[i]
        rows[#rows + 1] = {
            id = tostring(ev.id),
            label = tostring(ev.kind) .. " (" .. tostring(ev.ownerMod or "Core") .. ")",
            kind = "world_event_" .. string.lower(tostring(ev.kind or "event")),
            x = ev.x,
            y = ev.y,
            detail = tostring(ev.summary or ""),
        }
    end
    return rows
end

function CorridorMap.Render(map)
    if not isDebugVisible() or not map or not map.mapAPI then
        return
    end
    ensureViewportSectors()
    local snapshot = CorridorGraph.GetDebugSnapshot()
    if type(snapshot) ~= "table" then return end
    local width = tonumber(map.width) or 0
    local height = tonumber(map.height) or 0

    local edges = snapshot.edges or {}
    if map.javaObject and map.javaObject.DrawLine then
        for i = 1, #edges do
            local e = edges[i]
            local x1 = map.mapAPI:worldToUIX(e.fromX, e.fromY)
            local y1 = map.mapAPI:worldToUIY(e.fromX, e.fromY)
            local x2 = map.mapAPI:worldToUIX(e.toX, e.toY)
            local y2 = map.mapAPI:worldToUIY(e.toX, e.toY)
            if (x1 >= -32 and x1 <= width + 32 and y1 >= -32 and y1 <= height + 32)
                or (x2 >= -32 and x2 <= width + 32 and y2 >= -32 and y2 <= height + 32)
            then
                map.javaObject:DrawLine(nil, x1, y1, x2, y2, 1, 0.25, 0.85, 0.95, 0.45)
            end
        end
        -- Also visualize inter-sector bridge connections so the road corridor web is continuous
        local allNodes = snapshot.nodes or {}
        local bridgeMaxSq = (CorridorGraph.MAX_EDGE_DISTANCE or 190) * (CorridorGraph.MAX_EDGE_DISTANCE or 190)
        local cap = math.min(#allNodes, 240)
        for i = 1, cap do
            local a = allNodes[i]
            for j = i + 1, cap do
                local b = allNodes[j]
                if a.sectorKey ~= b.sectorKey then
                    local dx, dy = b.x - a.x, b.y - a.y
                    if (dx * dx + dy * dy) <= bridgeMaxSq then
                        local x1 = map.mapAPI:worldToUIX(a.x, a.y)
                        local y1 = map.mapAPI:worldToUIY(a.x, a.y)
                        local x2 = map.mapAPI:worldToUIX(b.x, b.y)
                        local y2 = map.mapAPI:worldToUIY(b.x, b.y)
                        if (x1 >= -32 and x1 <= width + 32 and y1 >= -32 and y1 <= height + 32)
                            or (x2 >= -32 and x2 <= width + 32 and y2 >= -32 and y2 <= height + 32)
                        then
                            map.javaObject:DrawLine(nil, x1, y1, x2, y2, 1, 0.42, 0.95, 0.80, 0.35)
                        end
                    end
                end
            end
        end
    end

    local nodes = snapshot.nodes or {}
    for i = 1, #nodes do
        local n = nodes[i]
        local sx = map.mapAPI:worldToUIX(n.x, n.y)
        local sy = map.mapAPI:worldToUIY(n.x, n.y)
        if sx >= -16 and sy >= -16 and sx <= width + 16 and sy <= height + 16 then
            local isSettlement = n.kind == "settlement"
            local isPlayerHub = isSettlement and n.owner == "player"
            local isPOI = n.kind == "poi"
            local isWild = n.kind == "wilderness"
            local size = isSettlement and 7 or (isPOI and 5 or 4)
            local half = size / 2
            local r, g, b
            if isPlayerHub then
                r, g, b = 0.25, 0.95, 0.45 -- emerald: player settlement hub
            elseif isSettlement then
                r, g, b = 1.0, 0.82, 0.20 -- gold: AI settlement hub
            elseif isPOI then
                r, g, b = 0.98, 0.56, 0.22 -- warm amber: building/POI cluster
            elseif isWild then
                r, g, b = 0.35, 0.80, 0.40 -- forest green: wilderness clearing
            else
                r, g, b = 0.30, 0.90, 1.0 -- cyan: Nav street node
            end
            if map.drawRect then
                map:drawRect(sx - half, sy - half, size, size, 0.9, r, g, b)
            end
            if map.drawRectBorder then
                map:drawRectBorder(sx - half - 1, sy - half - 1, size + 2, size + 2, 0.9, 0.05, 0.05, 0.05)
            end
        end
    end

    -- Render canonical Core SurvivorWorld Events (aftermath, SOS, and any future
    -- Events Mod world events) strictly gated behind debug presentation.
    local events = WorldEvents and type(WorldEvents.List) == "function"
        and WorldEvents.List() or {}
    for i = 1, #events do
        local ev = events[i]
        local sx = map.mapAPI:worldToUIX(ev.x, ev.y)
        local sy = map.mapAPI:worldToUIY(ev.x, ev.y)
        if sx >= -16 and sy >= -16 and sx <= width + 16 and sy <= height + 16 then
            local isSOS = ev.kind == "COLONIST_SOS"
            local isDead = ev.kind == "COLONIST_DEAD" or ev.kind == "HAZARD_OVERWHELMED"
            local r = isSOS and 1.0 or (isDead and 0.95 or 0.35)
            local g = isSOS and 0.58 or (isDead and 0.15 or 0.95)
            local b = isSOS and 0.10 or (isDead and 0.15 or 0.45)
            if map.drawRect then
                map:drawRect(sx - 4, sy - 4, 8, 8, 0.95, r, g, b)
            end
            if map.drawRectBorder then
                map:drawRectBorder(sx - 5, sy - 5, 10, 10, 0.95, 0.05, 0.05, 0.05)
            end
        end
    end
end

Host.Overlays.Register("PsychopatzCore:SurvivorWorldCorridors", {
    order = 82,
    render = CorridorMap.Render,
    enabled = isDebugVisible,
    owner = "PsychopatzCore",
})

function CorridorMap.RenderBuildingResources(map)
    if not isResourcesVisible() or not map or not map.mapAPI then
        return
    end
    ensureViewportSectors()
    local snapshot = CorridorGraph.GetDebugSnapshot()
    if type(snapshot) ~= "table" then return end
    local width = tonumber(map.width) or 0
    local height = tonumber(map.height) or 0
    local nodes = snapshot.nodes or {}

    for i = 1, #nodes do
        local n = nodes[i]
        if n.kind == "poi" or n.kind == "wilderness" or n.kind == "settlement" then
            local sx = map.mapAPI:worldToUIX(n.x, n.y)
            local sy = map.mapAPI:worldToUIY(n.x, n.y)
            if sx >= -24 and sy >= -24 and sx <= width + 24 and sy <= height + 24 then
                if n.kind == "settlement" then
                    local foodPct = math.floor(((tonumber(n.foodRatio) or 1) * 100) + 0.5)
                    local demand = tostring(n.demandLevel or "normal")
                    local r, g, b = 0.25, 0.92, 0.45
                    if demand == "critical" then
                        r, g, b = 0.96, 0.20, 0.20
                    elseif demand == "shortage" then
                        r, g, b = 1.0, 0.65, 0.15
                    end
                    if map.drawRect then
                        map:drawRect(sx - 5, sy - 5, 10, 10, 0.92, r, g, b)
                    end
                    if map.drawText then
                        local tag = demand == "normal"
                            and ("F:" .. tostring(foodPct) .. "%")
                            or (string.upper(demand) .. " " .. tostring(foodPct) .. "%")
                        map:drawText(tag, sx + 7, sy - 6, r, g, b, 0.95, UIFont.Small)
                    end
                else
                    local dep = (n.poiKey and ScavengeLedger and ScavengeLedger.GetDepletionByKey)
                        and ScavengeLedger.GetDepletionByKey(n.poiKey) or 0
                    local remPct = math.max(0, math.min(100, math.floor((1 - dep) * 100 + 0.5)))
                    local r, g, b = 0.28, 0.92, 0.42 -- fresh >= 70%
                    if dep >= ScavengeLedger.EXHAUSTED_THRESHOLD then
                        r, g, b = 0.95, 0.22, 0.22 -- exhausted
                    elseif remPct < 70 then
                        r, g, b = 1.0, 0.72, 0.20 -- partially looted
                    end
                    if map.drawRect then
                        map:drawRect(sx - 3, sy - 3, 6, 6, 0.92, r, g, b)
                    end
                    if map.drawRectBorder then
                        map:drawRectBorder(sx - 4, sy - 4, 8, 8, 0.9, 0.05, 0.05, 0.05)
                    end
                    if map.drawText and (dep > 0.01 or n.kind == "poi") then
                        local label = dep >= ScavengeLedger.EXHAUSTED_THRESHOLD
                            and "EMPTY"
                            or (tostring(remPct) .. "%")
                        map:drawText(label, sx + 5, sy - 6, r, g, b, 0.92, UIFont.Small)
                    end
                end
            end
        end
    end
end

Host.Overlays.Register("PsychopatzCore:SurvivorWorldBuildingResources", {
    order = 83,
    render = CorridorMap.RenderBuildingResources,
    enabled = isResourcesVisible,
    owner = "PsychopatzCore",
})

return CorridorMap
