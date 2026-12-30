-- Revision-cached World Events UI Snapshot Projection & Pluggable Detail Providers.
-- Keeps Core 100% decoupled from PH/DT while allowing any adopter mod to contribute
-- event detail sections and settlement pulse rows. O(1) revision-cached, SP/MP safe.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero OnTick polling).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local Bridge = require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"
local EntityWealth = require "PsychopatzCore/World/SurvivorWorld/PsychopatzEntityWealth"

PsychopatzCore = PsychopatzCore or {}
local Sync = rawget(PsychopatzCore, "WorldEventsSync") or {}
PsychopatzCore.WorldEventsSync = Sync

Sync.VERSION = 1
Sync.SNAPSHOT_REQUEST = "WorldEventsSnapshotRequest"
Sync.SNAPSHOT_PUSH = "WorldEventsSnapshot"
Sync.VISIBILITY = { KNOWN_REGIONAL = 1, DISCOVERED_ONLY = 2, ALL = 3 }

local _detailProviders = {}
local _detailOrder = {}
local _pulseProviders = {}
local _pulseOrder = {}
local _providerRev = 0
local _cacheKey = nil
local _cachedSnapshot = nil
local _lastReceivedSnapshot = nil
local _transportInstalled = false

local function callReg(reg, method, ...)
    local fn = reg and reg[method]
    if type(fn) ~= "function" then return nil end
    if reg == ScopedWorldEvents then return fn(...) end
    return fn(reg, ...)
end

local function getNowHours(override)
    if tonumber(override) ~= nil then return tonumber(override) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return tonumber(sig.GetWorldAgeHours()) or 0
    end
    return 0
end

function Sync.GetVisibilityMode(override)
    if override ~= nil then
        return math.max(1, math.min(3, math.floor(tonumber(override) or 1)))
    end
    local sv = rawget(_G, "SandboxVars")
    local raw = type(sv) == "table" and type(sv.PsychopatzCore) == "table"
        and tonumber(sv.PsychopatzCore.WorldEventVisibility) or nil
    if not raw or raw ~= raw then return Sync.VISIBILITY.KNOWN_REGIONAL end
    return math.max(1, math.min(3, math.floor(raw)))
end

function Sync.BumpProviderRevision()
    _providerRev = _providerRev + 1
    _cacheKey = nil
    _cachedSnapshot = nil
end

local function registerOrdered(map, order, id, fn)
    local key = tostring(id or "")
    if key == "" or type(fn) ~= "function" then return false end
    if not map[key] then
        order[#order + 1] = key
        PC_Util.sort(order, PC_Util.compareStringAsc)
    end
    map[key] = fn
    Sync.BumpProviderRevision()
    return true
end

local function unregisterOrdered(map, order, id)
    local key = tostring(id or "")
    if not map[key] then return false end
    map[key] = nil
    for i = #order, 1, -1 do
        if order[i] == key then table.remove(order, i); break end
    end
    Sync.BumpProviderRevision()
    return true
end

function Sync.RegisterDetailProvider(id, fn) return registerOrdered(_detailProviders, _detailOrder, id, fn) end
function Sync.UnregisterDetailProvider(id) return unregisterOrdered(_detailProviders, _detailOrder, id) end
function Sync.RegisterSettlementPulseProvider(id, fn) return registerOrdered(_pulseProviders, _pulseOrder, id, fn) end
function Sync.UnregisterSettlementPulseProvider(id) return unregisterOrdered(_pulseProviders, _pulseOrder, id) end

local function isEventVisible(ev, def, visMode, discoveredSet)
    if visMode == Sync.VISIBILITY.ALL then return true end
    if ev.scope == "global" or ev.scope == "region" then
        if visMode == Sync.VISIBILITY.KNOWN_REGIONAL then return true end
        return ev.scope == "global" or (discoveredSet and discoveredSet[ev.scopeID] == true)
    end
    if discoveredSet and discoveredSet[ev.scopeID] == true then return true end
    if visMode == Sync.VISIBILITY.KNOWN_REGIONAL then
        local imp = def and def.presentation and tonumber(def.presentation.importance) or 2
        return imp >= 3 or discoveredSet == nil
    end
    return false
end

local function formatEffectsLines(effects)
    local lines, keys = {}, {}
    for k in pairs(effects or {}) do keys[#keys + 1] = k end
    PC_Util.sort(keys, PC_Util.compareStringAsc)
    for i = 1, #keys do
        local k = keys[i]
        local v = tonumber(effects[k])
        local spec = ScopedWorldEvents.EFFECT_SPECS[k]
        if v and spec then
            if spec.mode == "multiplier" then
                local pct = math.floor((v - 1.0) * 100 + 0.5)
                if pct ~= 0 then
                    lines[#lines + 1] = string.format("%s: %s%d%%", k, pct > 0 and "+" or "", pct)
                end
            elseif v ~= 0 then
                lines[#lines + 1] = string.format("%s: %s%.2f", k, v > 0 and "+" or "", v)
            end
        end
    end
    return lines
end

local function buildProgressList(ev, def)
    local out = {}
    local goals = def and type(def.resolution) == "table" and def.resolution.progressGoals or nil
    if type(goals) ~= "table" then return out end
    local prog = type(ev.metadata) == "table" and type(ev.metadata.progress) == "table"
        and ev.metadata.progress or {}
    for i = 1, #goals do
        local g = goals[i]
        local mk = tostring(g.metric or "")
        local target = math.max(1, tonumber(g.target) or 1)
        local cur = math.min(target, math.max(0, tonumber(prog[mk]) or 0))
        out[#out + 1] = {
            metric = mk,
            label = tostring(g.label or mk),
            current = cur,
            target = target,
            pct = math.floor((cur / target) * 100 + 0.5),
        }
    end
    return out
end

local function buildEventRow(ev, nowHours, providerCtx)
    local meta = type(ev.metadata) == "table" and ev.metadata or {}
    local archID = meta.archetypeID or ev.eventType
    local def = Archetypes.Get(archID)
    local scopeLabel = tostring(meta.scopeLabel or ev.scopeID or "Knox Country")
    local pres = Archetypes.ResolvePresentation(def or archID, { scopeLabel = scopeLabel })
    local endsAt = tonumber(ev.endsAt)
    local rem = endsAt and math.max(0, math.floor(endsAt - nowHours + 0.5)) or nil

    local sections = {}
    for i = 1, #_detailOrder do
        local pid = _detailOrder[i]
        local ok, sec = pcall(_detailProviders[pid], ev, def, providerCtx)
        if ok and type(sec) == "table" and type(sec.lines) == "table" and #sec.lines > 0 then
            sections[#sections + 1] = {
                providerID = pid,
                title = tostring(sec.title or pid),
                lines = sec.lines,
            }
        end
    end

    local defRewards = def and type(def.resolution) == "table" and type(def.resolution.rewards) == "table"
        and def.resolution.rewards or nil
    return {
        eventID = ev.eventID, archetypeID = tostring(archID),
        category = tostring(meta.category or (def and def.category) or "resource"),
        headline = pres.headline, summary = pres.summary,
        scope = ev.scope, scopeID = ev.scopeID, scopeLabel = scopeLabel,
        stage = math.floor(tonumber(meta.stage) or 1), maxStages = math.floor(tonumber(meta.maxStages) or 1),
        stageLabel = tostring(meta.stageLabel or (def and def.label) or ev.eventType),
        severity = tonumber(ev.severity) or 0.5, startsAt = tonumber(ev.startsAt) or 0,
        endsAt = endsAt, remainingHours = rem,
        boundLabel = meta.boundLabel, boundMemberCount = tonumber(meta.boundMemberCount),
        boundEntityID = meta.boundEntityID, boundEntityKind = meta.boundEntityKind,
        rewards = defRewards,
        progress = buildProgressList(ev, def), effectsLines = formatEffectsLines(ev.effects),
        sections = sections, x = tonumber(meta.x), y = tonumber(meta.y),
        hasCoords = tonumber(meta.x) ~= nil and tonumber(meta.y) ~= nil,
        mapEventType = def and type(def.spatial) == "table" and def.spatial.mapEventType or "event",
        archiveReason = ev.archiveReason,
    }
end

local function buildSettlementPulse(communities, activeBySettlement, providerCtx)
    local out = {}
    if type(communities) ~= "table" then return out end
    local ids = {}
    for id in pairs(communities) do ids[#ids + 1] = tostring(id) end
    PC_Util.sort(ids, PC_Util.compareStringAsc)
    for i = 1, #ids do
        local id = ids[i]
        local comm = communities[id]
        if type(comm) == "table" then
            local snap = EntityWealth.EvaluateSnapshot("community", comm, { isCommunity = true, notify = false })
            local lines = {}
            for p = 1, #_pulseOrder do
                local pid = _pulseOrder[p]
                local ok, res = pcall(_pulseProviders[pid], comm, providerCtx)
                if ok and type(res) == "table" and type(res.lines) == "table" then
                    for li = 1, #res.lines do lines[#lines + 1] = tostring(res.lines[li]) end
                end
            end
            out[#out + 1] = {
                id = id,
                name = tostring(comm.name or id),
                band = snap and snap.band or "struggling",
                wealthPoints = snap and math.floor(tonumber(snap.totalWP) or 0) or 0,
                pressureTags = snap and snap.pressureTags or {},
                activeEventCount = tonumber(activeBySettlement[id]) or 0,
                pulseLines = lines,
            }
        end
    end
    return out
end

function Sync.BuildSnapshot(options)
    options = type(options) == "table" and options or {}
    local reg = options.registry or ScopedWorldEvents
    local nowHours = getNowHours(options.nowHours)
    local visMode = Sync.GetVisibilityMode(options.visibilityMode)
    local regRev = tonumber(callReg(reg, "GetRevision")) or 0
    local cacheKey = tostring(regRev) .. ":" .. tostring(Archetypes.GetRevision()) .. ":"
        .. tostring(_providerRev) .. ":" .. tostring(visMode) .. ":" .. tostring(math.floor(nowHours))
    if not options.registry and options.bypassCache ~= true and _cacheKey == cacheKey and _cachedSnapshot then
        return _cachedSnapshot
    end

    local providerCtx = { nowHours = nowHours, visibilityMode = visMode, registry = reg }
    local activeRaw = callReg(reg, "QueryActive", {}, nowHours) or {}
    local activeRows, activeBySettlement = {}, {}
    for i = 1, #activeRaw do
        local ev = activeRaw[i]
        local def = Archetypes.Get((type(ev.metadata) == "table" and ev.metadata.archetypeID) or ev.eventType)
        if isEventVisible(ev, def, visMode, options.discoveredSet) then
            activeRows[#activeRows + 1] = buildEventRow(ev, nowHours, providerCtx)
            if ev.scope == "settlement" then
                activeBySettlement[ev.scopeID] = (activeBySettlement[ev.scopeID] or 0) + 1
            end
        end
    end

    local communities = options.communities
    if communities == nil then
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        local world = sw and type(sw.GetRuntimeRegistry) == "function" and sw.GetRuntimeRegistry() or nil
        communities = (world and type(world.snapshot) == "table" and world.snapshot.communities)
            or (world and world.communities) or nil
    end

    local histRaw = callReg(reg, "GetHistory", 24) or {}
    local histRows = {}
    for i = #histRaw, 1, -1 do
        histRows[#histRows + 1] = buildEventRow(histRaw[i], nowHours, providerCtx)
    end

    local snap = {
        revision = regRev,
        visibilityMode = visMode,
        nowHours = nowHours,
        activeCount = #activeRows,
        active = activeRows,
        settlements = buildSettlementPulse(communities, activeBySettlement, providerCtx),
        history = histRows,
    }
    if not options.registry and options.bypassCache ~= true then
        _cacheKey = cacheKey
        _cachedSnapshot = snap
    end
    return snap
end

function Sync.GetActiveCount(options)
    if _lastReceivedSnapshot and (not options or not options.registry) then
        local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
        if role and type(role.IsPureClient) == "function" and role.IsPureClient() then
            return tonumber(_lastReceivedSnapshot.activeCount) or #(_lastReceivedSnapshot.active or {})
        end
    end
    return #(Sync.BuildSnapshot(options).active or {})
end

function Sync.RequestSnapshot()
    Sync.InstallTransportHandlers()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if role and type(role.IsPureClient) == "function" and role.IsPureClient()
        and transport and type(transport.SendToAuthority) == "function"
    then
        local modID = (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
        transport.SendToAuthority(modID, Sync.SNAPSHOT_REQUEST, {})
        return _lastReceivedSnapshot or { activeCount = 0, active = {}, settlements = {}, history = {} }
    end
    local snap = Sync.BuildSnapshot()
    _lastReceivedSnapshot = snap
    return snap
end

function Sync.InstallTransportHandlers()
    if _transportInstalled then return true end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not transport then return false end
    _transportInstalled = true
    local modID = (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
    if type(transport.RegisterServerHandler) == "function" then
        transport.RegisterServerHandler(modID, Sync.SNAPSHOT_REQUEST, function(player)
            local snap = Sync.BuildSnapshot()
            if type(transport.SendToClient) == "function" then
                transport.SendToClient(player, modID, Sync.SNAPSHOT_PUSH, snap)
            end
        end)
    end
    if type(transport.RegisterClientHandler) == "function" then
        transport.RegisterClientHandler(modID, Sync.SNAPSHOT_PUSH, function(snap)
            if type(snap) == "table" then
                _lastReceivedSnapshot = snap
                local ui = PsychopatzCore and PsychopatzCore.WorldEventsUI or nil
                if ui and type(ui.ApplySnapshot) == "function" then ui.ApplySnapshot(snap) end
            end
        end)
    end
    return true
end

function Sync.ResetCache()
    _cacheKey = nil
    _cachedSnapshot = nil
    _lastReceivedSnapshot = nil
end

Bridge.RegisterResetCallback("world_events_sync", Sync.ResetCache)

return Sync
