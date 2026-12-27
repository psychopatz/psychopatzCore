-- Shared Core Spatial Candidate & Threat Perception Cache.
--
-- Single reusable perception cache mechanism shared by PsychopatzCore (SquadStage,
-- DangerGuard, Environment), ProjectHoomans (PNC_Perception, ConversationSafety),
-- DynamicTrading (DTAbstract + DTLive), and any future mod:
--   * Zero duplicated getCell():getZombieList() scans across mods
--   * Recycled caller-owned buffers (zero per-query Lua table churn)
--   * Pluggable CandidateProvider (e.g. PNC.SpatialIndex.QueryZombies reusing WorldCensus)
--   * Pluggable EntityClassifier ("zombie" | "friendly_npc" | "hostile_npc" | "ignore")
--   * Single 250ms cached ThreatSnapshot (nearestAny, approaching, panic, bearing, indoor wall-aware)
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PCUtil = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
local Cache = PsychopatzCore.PerceptionCache or {}
PsychopatzCore.PerceptionCache = Cache

Cache.DEFAULT_CANDIDATE_TTL_MS = 100
Cache.MAX_CANDIDATE_SCOPES = 128
Cache.DEFAULT_THREAT_TTL_MS = 250
Cache.DEFAULT_AMBIENT_RADIUS = 14.0
Cache.DEFAULT_DANGER_RADIUS = 10.0
Cache.DEFAULT_PANIC_RADIUS = 3.5
Cache.DEFAULT_BLINDSPOT_RADIUS = 5.0
Cache.DEFAULT_INDOOR_WALL_BYPASS_RADIUS = 4.5
Cache.MAX_FALLBACK_SCAN = 128
Cache.APPROACH_EPSILON = 0.10
Cache.MAX_TRACKED_APPROACH = 16

Cache._candidateProviders = Cache._candidateProviders or {}
Cache._candidateProviderOrder = Cache._candidateProviderOrder or {}
Cache._classifiers = Cache._classifiers or {}
Cache._classifierOrder = Cache._classifierOrder or {}

Cache._scopes = Cache._scopes or {}
Cache._scopeKeys = Cache._scopeKeys or {}

-- Reusable zero-alloc threat snapshot & distance history buffers
Cache._threatScratch = Cache._threatScratch or {}
Cache._threatSnapshot = Cache._threatSnapshot or {}
Cache._threatSnapshotAtMs = tonumber(Cache._threatSnapshotAtMs) or -1
Cache._threatSnapshotX = nil
Cache._threatSnapshotY = nil
Cache._threatSnapshotZ = nil
Cache._threatSnapshotRadius = nil
Cache._prevDist = Cache._prevDist or {}
Cache._prevDistKeys = Cache._prevDistKeys or {}
Cache._hooksInstalled = Cache._hooksInstalled == true

local function nowMs(override)
    if override ~= nil then return tonumber(override) or 0 end
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

local function readNum(obj, method)
    local v = safeCall(obj, method)
    return v ~= nil and tonumber(v) or nil
end

local function localPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function compareProviderPriorityDesc(a, b)
    local pa = Cache._candidateProviders[a] and tonumber(Cache._candidateProviders[a].priority) or 0
    local pb = Cache._candidateProviders[b] and tonumber(Cache._candidateProviders[b].priority) or 0
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

local function compareClassifierPriorityDesc(a, b)
    local pa = Cache._classifiers[a] and tonumber(Cache._classifiers[a].priority) or 0
    local pb = Cache._classifiers[b] and tonumber(Cache._classifiers[b].priority) or 0
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

local function rebuildProviderOrder()
    local order = {}
    for id in pairs(Cache._candidateProviders) do
        order[#order + 1] = id
    end
    if #order > 1 then PCUtil.sort(order, compareProviderPriorityDesc) end
    Cache._candidateProviderOrder = order
end

local function rebuildClassifierOrder()
    local order = {}
    for id in pairs(Cache._classifiers) do
        order[#order + 1] = id
    end
    if #order > 1 then PCUtil.sort(order, compareClassifierPriorityDesc) end
    Cache._classifierOrder = order
end

-- Register a spatial candidate provider: fn(x, y, radius, outBuffer) -> array|nil
function Cache.RegisterCandidateProvider(id, fn, priority)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Cache._candidateProviders[id] = { id = id, fn = fn, priority = tonumber(priority) or 100 }
    rebuildProviderOrder()
    return true
end

function Cache.UnregisterCandidateProvider(id)
    id = tostring(id or "")
    if id == "" or not Cache._candidateProviders[id] then return false end
    Cache._candidateProviders[id] = nil
    rebuildProviderOrder()
    return true
end

-- Register an entity classifier: fn(candidate, context) -> "zombie"|"friendly_npc"|"hostile_npc"|"ignore"|nil
function Cache.RegisterEntityClassifier(id, fn, priority)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Cache._classifiers[id] = { id = id, fn = fn, priority = tonumber(priority) or 100 }
    rebuildClassifierOrder()
    return true
end

function Cache.UnregisterEntityClassifier(id)
    id = tostring(id or "")
    if id == "" or not Cache._classifiers[id] then return false end
    Cache._classifiers[id] = nil
    rebuildClassifierOrder()
    return true
end

local function isAliveBody(body)
    if not body then return false end
    if type(body.isDead) == "function" then
        local ok, dead = pcall(body.isDead, body)
        if ok and dead == true then return false end
    end
    return true
end

function Cache.ClassifyCandidate(candidate, context)
    if not candidate or not isAliveBody(candidate) then return "ignore" end
    local speaker = type(context) == "table" and context.speakerNPC or nil
    if speaker ~= nil and candidate == speaker then return "ignore" end

    for i = 1, #Cache._classifierOrder do
        local entry = Cache._classifiers[Cache._classifierOrder[i]]
        if entry and type(entry.fn) == "function" then
            local ok, kind = pcall(entry.fn, candidate, context)
            if ok and type(kind) == "string" and kind ~= "" then
                return kind
            end
        end
    end

    -- Default Core heuristic when no domain classifier claims the body:
    -- Skip known managed NPC shells (PNC_Owner / PNC_NPC / PNC_PersistedShell).
    local md = safeCall(candidate, "getModData")
    if type(md) == "table" and (md.PNC_Owner == "ProjectHoomans"
        or md.PNC_NPC == true or md.PNC_PersistedShell == true)
    then
        return "friendly_npc"
    end
    return "zombie"
end

local function queryFallbackCellZombies(x, y, radius, outBuffer)
    local out = type(outBuffer) == "table" and outBuffer or {}
    local cell = type(getCell) == "function" and getCell() or nil
    local list = cell and safeCall(cell, "getZombieList") or nil
    if not list or type(list.size) ~= "function" then
        PCUtil.clearArray(out, 1)
        return out
    end
    local total = tonumber(safeCall(list, "size")) or 0
    local cap = math.min(total, Cache.MAX_FALLBACK_SCAN)
    local rSq = radius * radius
    local count = 0
    for i = 0, cap - 1 do
        local z = list:get(i)
        if z and isAliveBody(z) then
            local zx = readNum(z, "getX")
            local zy = readNum(z, "getY")
            if zx and zy then
                local dx = zx - x
                local dy = zy - y
                if (dx * dx + dy * dy) <= rSq then
                    count = count + 1
                    out[count] = z
                end
            end
        end
    end
    PCUtil.clearArray(out, count + 1)
    return out
end

function Cache.QueryRawCandidates(x, y, radius, outBuffer)
    local out = type(outBuffer) == "table" and outBuffer or {}
    for i = 1, #Cache._candidateProviderOrder do
        local prov = Cache._candidateProviders[Cache._candidateProviderOrder[i]]
        if prov and type(prov.fn) == "function" then
            local ok, res = pcall(prov.fn, x, y, radius, out)
            if ok and type(res) == "table" then
                return res
            end
        end
    end
    return queryFallbackCellZombies(x, y, radius, out)
end

-- Promoted zero-alloc 4x4 cell-bucketed candidate cache (shared by PNC_Perception,
-- SquadStage, DangerGuard, Environment, and any future mod).
function Cache.GetZombieCandidatesAt(x, y, z, radius, cacheKey, ttlMs, reuseDistance, nowOverride)
    local scopes = Cache._scopes
    local keys = Cache._scopeKeys
    local scope = tostring(cacheKey or "default")
    local bucket = scopes[scope]
    local nowVal = nowMs(nowOverride)
    x = tonumber(x) or 0
    y = tonumber(y) or 0
    z = tonumber(z) or 0
    radius = math.max(0, tonumber(radius) or 0)
    local ttl = math.max(0, tonumber(ttlMs) or Cache.DEFAULT_CANDIDATE_TTL_MS)
    local reuse = math.max(0, tonumber(reuseDistance) or 0)
    local reuseSq = reuse * reuse

    if bucket then
        for i = 1, #bucket do
            local entry = bucket[i]
            if entry
                and nowVal < (tonumber(entry.expiresAt) or 0)
                and (tonumber(entry.radius) or 0) >= radius
                and math.abs((tonumber(entry.z) or z) - z) < 1
            then
                local dx = (tonumber(entry.x) or x) - x
                local dy = (tonumber(entry.y) or y) - y
                if (dx * dx + dy * dy) <= reuseSq then
                    return entry.candidates, true
                end
            end
        end
    end

    if not bucket then
        if #keys >= Cache.MAX_CANDIDATE_SCOPES then
            local oldest = table.remove(keys, 1)
            if oldest then scopes[oldest] = nil end
        end
        bucket = {}
        scopes[scope] = bucket
        keys[#keys + 1] = scope
    end

    local queryRadius = radius + reuse
    local recycledEntry = nil
    local outBuf = nil
    if #bucket >= 2 then
        recycledEntry = bucket[1]
        bucket[1] = bucket[2]
        outBuf = type(recycledEntry) == "table" and type(recycledEntry.candidates) == "table"
            and recycledEntry.candidates or nil
    end

    local candidates = Cache.QueryRawCandidates(x, y, queryRadius, outBuf) or {}
    if recycledEntry then
        recycledEntry.x = x
        recycledEntry.y = y
        recycledEntry.z = z
        recycledEntry.radius = queryRadius
        recycledEntry.candidates = candidates
        recycledEntry.expiresAt = nowVal + ttl
        bucket[2] = recycledEntry
    else
        bucket[#bucket + 1] = {
            x = x,
            y = y,
            z = z,
            radius = queryRadius,
            candidates = candidates,
            expiresAt = nowVal + ttl,
        }
    end
    return candidates, false
end

local function cardinalBearing(dx, dy)
    if math.abs(dx) < 0.5 and math.abs(dy) < 0.5 then return "right beside you" end
    local angle = math.atan2(dy, dx) * 180 / math.pi
    if angle < 0 then angle = angle + 360 end
    if angle >= 337.5 or angle < 22.5 then return "the east" end
    if angle < 67.5 then return "the southeast" end
    if angle < 112.5 then return "the south" end
    if angle < 157.5 then return "the southwest" end
    if angle < 202.5 then return "the west" end
    if angle < 247.5 then return "the northwest" end
    if angle < 292.5 then return "the north" end
    return "the northeast"
end

local function isBlockedIndoors(player, candidate, dist, wallBypassRadius)
    if dist <= wallBypassRadius then return false end
    local pSq = safeCall(player, "getSquare")
    if not pSq then return false end
    local pRoom = safeCall(pSq, "getRoom")
    if pRoom == nil then return false end
    local cSq = safeCall(candidate, "getSquare")
    if not cSq then return false end
    if type(pSq.isSomethingTo) == "function" then
        local ok, blocked = pcall(pSq.isSomethingTo, pSq, cSq)
        if ok and blocked == true then return true end
    end
    return false
end

local function candidateTargetsPlayerOrSpeaker(candidate, player, speakerNPC)
    local target = safeCall(candidate, "getTarget")
    if not target then return false end
    if target == player then return true end
    if speakerNPC ~= nil and target == speakerNPC then return true end
    return false
end

local function recordDistanceAndCheckApproach(candidate, dist)
    local prev = Cache._prevDist[candidate]
    local approaching = (prev ~= nil and (prev - dist) >= Cache.APPROACH_EPSILON)
    if prev == nil then
        local keys = Cache._prevDistKeys
        keys[#keys + 1] = candidate
        while #keys > Cache.MAX_TRACKED_APPROACH do
            local oldest = table.remove(keys, 1)
            if oldest ~= nil then Cache._prevDist[oldest] = nil end
        end
    end
    Cache._prevDist[candidate] = dist
    return approaching
end

-- Single 250ms cached ThreatSnapshot shared across SquadStage, DangerGuard,
-- Environment, and ConversationSafety (zero duplicate scans, zero per-tick allocations).
function Cache.GetThreatSnapshot(player, options)
    options = type(options) == "table" and options or nil
    local actor = player or localPlayer()
    local snap = Cache._threatSnapshot
    if not actor then
        snap.hasAny = false
        snap.hasThreat = false
        snap.approaching = false
        snap.panic = false
        snap.nearestAnyDist = nil
        snap.nearestThreatDist = nil
        snap.threatActor = nil
        snap.threatKind = nil
        snap.threatBearing = nil
        snap.scanned = 0
        return snap
    end

    local px = readNum(actor, "getX")
    local py = readNum(actor, "getY")
    local pz = readNum(actor, "getZ") or 0
    if not px or not py then
        snap.hasAny = false
        snap.hasThreat = false
        snap.approaching = false
        snap.panic = false
        return snap
    end

    local ambientRadius = math.max(1, tonumber(options and options.ambientRadius) or Cache.DEFAULT_AMBIENT_RADIUS)
    local dangerRadius = math.max(1, tonumber(options and options.dangerRadius) or Cache.DEFAULT_DANGER_RADIUS)
    local panicRadius = math.max(0.5, tonumber(options and options.panicRadius) or Cache.DEFAULT_PANIC_RADIUS)
    local blindspotRadius = math.max(panicRadius, tonumber(options and options.blindspotRadius) or Cache.DEFAULT_BLINDSPOT_RADIUS)
    local wallBypassRadius = (options and options.wallBypassRadius ~= nil)
        and math.max(0, tonumber(options.wallBypassRadius) or 0)
        or math.max(panicRadius, Cache.DEFAULT_INDOOR_WALL_BYPASS_RADIUS)
    local queryRadius = math.max(ambientRadius, dangerRadius)
    local ttl = tonumber(options and options.ttlMs) or Cache.DEFAULT_THREAT_TTL_MS
    local force = options and options.force == true
    local now = nowMs(options and options.nowMs)

    if not force
        and Cache._threatSnapshotAtMs >= 0
        and Cache._threatSnapshotX ~= nil
        and Cache._threatSnapshotZ ~= nil
        and (Cache._threatSnapshotRadius or 0) >= queryRadius
        and math.abs(pz - Cache._threatSnapshotZ) < 1
        and (now == 0 or (now - Cache._threatSnapshotAtMs) < ttl)
    then
        local mdx = px - Cache._threatSnapshotX
        local mdy = py - Cache._threatSnapshotY
        if (mdx * mdx + mdy * mdy) <= 1.0 then
            -- Verify cached threat actor is still alive before returning cached threat
            if snap.threatActor ~= nil and not isAliveBody(snap.threatActor) then
                force = true
            else
                return snap
            end
        end
    end

    local cellX = math.floor(px / 4)
    local cellY = math.floor(py / 4)
    local cellZ = math.floor(pz)
    local cacheKey = "core_threat:" .. tostring(cellX) .. ":" .. tostring(cellY) .. ":" .. tostring(cellZ)
    local candidates = Cache.GetZombieCandidatesAt(
        px, py, pz, queryRadius, cacheKey, ttl, 1.5, now
    )

    local speakerNPC = options and options.speakerNPC or nil
    local classifyCtx = {
        player = actor,
        speakerNPC = speakerNPC,
        speakerID = options and options.speakerID or nil,
        speakerRecord = options and options.speakerRecord or nil,
        allowHostileParley = options and options.allowHostileParley == true,
    }

    local ambientSq = ambientRadius * ambientRadius
    local dangerSq = dangerRadius * dangerRadius
    local nearestAnySq = nil
    local nearestThreatSq = nil
    local threatActor = nil
    local threatKind = nil
    local threatDx, threatDy = 0, 0
    local isApproaching = false
    local isPanic = false

    local scanned = #(candidates or {})
    for i = 1, scanned do
        local cand = candidates[i]
        if cand then
            local kind = Cache.ClassifyCandidate(cand, classifyCtx)
            if kind == "zombie" or kind == "hostile_npc" then
                local cz = readNum(cand, "getZ") or pz
                if math.abs(cz - pz) < 1 then
                    local cx = readNum(cand, "getX")
                    local cy = readNum(cand, "getY")
                    if cx and cy then
                        local dx = cx - px
                        local dy = cy - py
                        local dSq = dx * dx + dy * dy
                        if dSq <= ambientSq then
                            local dist = math.sqrt(dSq)
                            if not isBlockedIndoors(actor, cand, dist, wallBypassRadius) then
                                if not nearestAnySq or dSq < nearestAnySq then
                                    nearestAnySq = dSq
                                end
                                if dSq <= dangerSq then
                                    local closing = recordDistanceAndCheckApproach(cand, dist)
                                    local targeting = candidateTargetsPlayerOrSpeaker(cand, actor, speakerNPC)
                                    local inBlindspot = dist <= blindspotRadius
                                    if targeting or closing or inBlindspot then
                                        if not nearestThreatSq or dSq < nearestThreatSq then
                                            nearestThreatSq = dSq
                                            threatActor = cand
                                            threatKind = kind
                                            threatDx, threatDy = dx, dy
                                        end
                                        isApproaching = true
                                        if dist <= panicRadius then
                                            isPanic = true
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    snap.hasAny = nearestAnySq ~= nil
    snap.nearestAnyDist = nearestAnySq and math.sqrt(nearestAnySq) or nil
    snap.hasThreat = nearestThreatSq ~= nil
    snap.nearestThreatDist = nearestThreatSq and math.sqrt(nearestThreatSq) or nil
    snap.approaching = isApproaching
    snap.panic = isPanic
    snap.threatActor = threatActor
    snap.threatKind = threatKind
    snap.threatBearing = threatActor and cardinalBearing(threatDx, threatDy) or nil
    snap.scanned = scanned
    snap.updatedAtMs = now

    Cache._threatSnapshotAtMs = now
    Cache._threatSnapshotX = px
    Cache._threatSnapshotY = py
    Cache._threatSnapshotZ = pz
    Cache._threatSnapshotRadius = queryRadius
    return snap
end

function Cache.InvalidateThreatSnapshot()
    Cache._threatSnapshotAtMs = -1
    return true
end

function Cache.Reset()
    Cache._scopes = {}
    Cache._scopeKeys = {}
    Cache._threatSnapshot = {}
    Cache._threatSnapshotAtMs = -1
    Cache._threatSnapshotX = nil
    Cache._threatSnapshotY = nil
    Cache._threatSnapshotZ = nil
    Cache._threatSnapshotRadius = nil
    Cache._prevDist = {}
    Cache._prevDistKeys = {}
    return true
end

if Events and not Cache._hooksInstalled then
    Cache._hooksInstalled = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(Cache.Reset)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(Cache.Reset)
    end
end

return Cache
