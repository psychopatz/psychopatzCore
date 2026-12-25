-- Deterministic, bounded 3-tier map-agnostic corridor graph facade.
-- Tier 1: Registered settlement hubs. Tier 2: MetaGrid Nav + POI clusters.
-- Tier 3: Deterministic wilderness fallback. Zero chunk loading.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Hazards = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldHazards"
local ScavengeLedger = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"

local Graph = {}

Graph.SCHEMA_VERSION = 3
Graph.SECTOR_SIZE = 256
Graph.MAX_SECTORS = 32
Graph.MAX_NAV_NODES_PER_SECTOR = 16
Graph.MAX_POI_NODES_PER_SECTOR = 8
Graph.MAX_WILDERNESS_NODES_PER_SECTOR = 6
Graph.MAX_NODES_PER_SECTOR = 24
Graph.MAX_EDGE_DISTANCE = 190
Graph.MAX_NEIGHBORS = 4
Graph.MIN_NODE_SPACING = 24
Graph.POI_CLUSTER_SIZE = 40
Graph.SETTLEMENT_GRID_SIZE = 400
Graph.MIN_SETTLEMENT_SPACING = 400
Graph.PREFERRED_SETTLEMENT_SPACING = 800
Graph.ZONE_INSPECTION_CAP = 96
Graph.BUILDING_INSPECTION_CAP = 128
Graph.HEAT_CELL_SIZE = 150
Graph.HEAT_DECAY_HOURS = 48
Graph.MAX_HEAT_ENTRIES = 64
Graph.MAX_DYNAMIC_STAMPS = 64

local COORD_OFFSET, COORD_STRIDE = 32768, 65536

Graph.State = Graph.State or {
    worldSeed = 0, sectors = {}, sectorOrder = {}, anchors = {},
    settlementGrid = {}, trafficHeat = {}, trafficHeatCount = 0,
    dynamicStamps = {}, hazardRevision = 1, revision = 1,
}

Graph.Internal = Graph.Internal or {}
local I = Graph.Internal
I.PCUtil = PCUtil
I.Hazards = Hazards
I.ScavengeLedger = ScavengeLedger

function I.finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge or value == -math.huge then
        return tonumber(fallback) or 0
    end
    return value
end

function Graph.PackCoords(cx, cy)
    return (math.floor(I.finite(cx, 0)) + COORD_OFFSET) * COORD_STRIDE
        + (math.floor(I.finite(cy, 0)) + COORD_OFFSET)
end

function Graph.MixSeed(worldSeed, ...)
    local parts = { tostring(worldSeed or Graph.State.worldSeed or 0) }
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
    return Util.hash(table.concat(parts, "|"))
end

function Graph.GetWorldSeed() return tonumber(Graph.State.worldSeed) or 0 end
function Graph.GetTopologyRevision() return tonumber(Graph.State.revision) or 1 end
function Graph.GetHazardRevision() return tonumber(Graph.State.hazardRevision) or 1 end

function Graph.SetWorldSeed(seed)
    local normalized = tonumber(seed) or Util.hash(tostring(seed or "default"))
    if Graph.State.worldSeed ~= normalized then
        Graph.State.worldSeed = normalized
        Graph.ClearCache()
    end
    return Graph.State.worldSeed
end

function Graph.ClearCache()
    Graph.State.sectors, Graph.State.sectorOrder = {}, {}
    Graph.State.revision = (tonumber(Graph.State.revision) or 0) + 1
    return true
end

function Graph.Reset()
    Graph.State.sectors, Graph.State.sectorOrder = {}, {}
    Graph.State.anchors, Graph.State.settlementGrid = {}, {}
    Graph.State.trafficHeat, Graph.State.trafficHeatCount = {}, 0
    Graph.State.dynamicStamps = {}
    Graph.State.hazardRevision = (tonumber(Graph.State.hazardRevision) or 0) + 1
    Graph.State.revision = (tonumber(Graph.State.revision) or 0) + 1
    return true
end

function Graph.SectorCoords(x, y)
    local size = Graph.SECTOR_SIZE
    return math.floor(I.finite(x, 0) / size), math.floor(I.finite(y, 0) / size)
end

function I.sectorKey(sx, sy) return Graph.PackCoords(sx, sy) end

function I.settlementGridCoords(x, y)
    local size = Graph.SETTLEMENT_GRID_SIZE
    return math.floor(I.finite(x, 0) / size), math.floor(I.finite(y, 0) / size)
end

local function touchSector(key)
    local order = Graph.State.sectorOrder
    for i = #order, 1, -1 do
        if order[i] == key then table.remove(order, i); break end
    end
    order[#order + 1] = key
    while #order > Graph.MAX_SECTORS do
        local evicted = table.remove(order, 1)
        if evicted ~= nil then Graph.State.sectors[evicted] = nil end
    end
end

function I.distSq(ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    return dx * dx + dy * dy
end

function I.addNodeIfSpaced(nodes, candidate, minSpacingSq)
    for i = 1, #nodes do
        if I.distSq(nodes[i].x, nodes[i].y, candidate.x, candidate.y) < minSpacingSq then
            return false
        end
    end
    nodes[#nodes + 1] = candidate
    return true
end

do local _m = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph_Extract"; _m.attach(Graph) end
do local _m = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph_Dynamics"; _m.attach(Graph) end

function Graph.EnsureSector(sx, sy, options)
    options = type(options) == "table" and options or {}
    local key = I.sectorKey(sx, sy)
    local existing = Graph.State.sectors[key]
    if existing and options.force ~= true then touchSector(key); return existing end
    local seed = tonumber(options.seed) or Graph.State.worldSeed or 0
    local nodes, waterZones = I.extractSectorNodes(sx, sy, seed, options)
    for _, anchor in pairs(Graph.State.anchors) do
        if anchor.sectorKey == key then
            nodes[#nodes + 1] = {
                id = anchor.id, anchorId = anchor.anchorId, x = anchor.x, y = anchor.y, z = anchor.z,
                kind = anchor.kind, owner = anchor.owner, label = anchor.label, sectorKey = key,
            }
        end
    end
    local edges, adj = I.buildSectorEdges(nodes, waterZones)
    local nodesByID = {}
    for i = 1, #nodes do nodesByID[nodes[i].id] = nodes[i] end
    local sector = {
        key = key, sx = sx, sy = sy, nodes = nodes, nodesByID = nodesByID,
        edges = edges, adj = adj, waterZones = waterZones,
    }
    Graph.State.sectors[key] = sector
    touchSector(key)
    return sector
end

function Graph.GetDebugSnapshot(bounds)
    bounds = type(bounds) == "table" and bounds or nil
    local nodes, edges, sectorCount = {}, {}, 0
    for _, sector in pairs(Graph.State.sectors) do
        sectorCount = sectorCount + 1
        for i = 1, #sector.nodes do
            local n = sector.nodes[i]
            if not bounds or (n.x >= (tonumber(bounds.minX) or -math.huge)
                and n.x <= (tonumber(bounds.maxX) or math.huge)
                and n.y >= (tonumber(bounds.minY) or -math.huge)
                and n.y <= (tonumber(bounds.maxY) or math.huge))
            then nodes[#nodes + 1] = n end
        end
        for i = 1, #sector.edges do edges[#edges + 1] = sector.edges[i] end
    end
    return { revision = Graph.State.revision, sectorCount = sectorCount, nodes = nodes, edges = edges }
end

return Graph
