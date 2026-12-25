-- Mod-agnostic signal source registry, per-frequency RF range math, and
-- Tracking-skill scan planner for Core Radio OS.
--
-- Core never assumes what a signal represents (contacts, broadcasts, beacons,
-- ambient chatter, etc.). External mods register neutral SignalProviders with
-- persistence ("persistent" | "ephemeral"), priority, and optional callbacks.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RadioOS = PsychopatzCore.RadioOS or {}

local OS = PsychopatzCore.RadioOS
local Signals = OS.Signals or {}
OS.Signals = Signals

local DEFAULT_BASE_RANGE = 1500
local DEFAULT_FREQ_STEP = 200
local MAX_SIGNALS_PER_PROVIDER = 64
local MAX_EPHEMERAL_ACTIVE = 4
local MAX_DISCOVERED_HISTORY = 256
local MAX_HEARD_LOG = 12
local SpatialRelation = PsychopatzCore.SpatialRelation
    or require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local RadioDeviceState = require "PsychopatzCore/Radio/PC_RadioDeviceState"
local DIRECTION_ABBR = {
    SAME_AREA = "HERE",
    NORTH = "N",
    NORTHEAST = "NE",
    EAST = "E",
    SOUTHEAST = "SE",
    SOUTH = "S",
    SOUTHWEST = "SW",
    WEST = "W",
    NORTHWEST = "NW",
}

Signals._providers = Signals._providers or {}
Signals._providerOrder = Signals._providerOrder or {}

local function validID(value)
    return type(value) == "string" and value ~= ""
end

local function safeCall(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, result = pcall(target[method], target, ...)
    if ok then return result end
    return nil
end

local function clamp(value, lo, hi)
    value = tonumber(value) or lo
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function compareProviderOrder(a, b)
    local pa = Signals._providers[a]
    local pb = Signals._providers[b]
    local oa = tonumber(pa and pa.order) or 1000
    local ob = tonumber(pb and pb.order) or 1000
    if oa == ob then return tostring(a) < tostring(b) end
    return oa < ob
end

local function sortProviderOrder()
    PCUtil.sort(Signals._providerOrder, compareProviderOrder)
end

function OS.RegisterSignalProvider(definition)
    if type(definition) ~= "table" or not validID(definition.id)
        or not validID(definition.ownerModID)
        or type(definition.list) ~= "function"
    then
        return false, "invalid_definition"
    end
    local id = definition.id
    if not Signals._providers[id] then
        Signals._providerOrder[#Signals._providerOrder + 1] = id
    end
    local copy = {}
    for k, v in pairs(definition) do copy[k] = v end
    Signals._providers[id] = copy
    sortProviderOrder()
    if OS._registry then
        OS._registry.revision = (tonumber(OS._registry.revision) or 0) + 1
    end
    return true
end

function OS.UnregisterSignalProvider(id)
    if not Signals._providers[id] then return false end
    Signals._providers[id] = nil
    for i = #Signals._providerOrder, 1, -1 do
        if Signals._providerOrder[i] == id then
            table.remove(Signals._providerOrder, i)
        end
    end
    if OS._registry then
        OS._registry.revision = (tonumber(OS._registry.revision) or 0) + 1
    end
    return true
end

function Signals.GetTrackingLevel(player)
    if not player or not Perks or not Perks.Tracking then return 0 end
    local lvl = safeCall(player, "getPerkLevel", Perks.Tracking)
    return clamp(math.floor(tonumber(lvl) or 0), 0, 10)
end

function Signals.GetMaintenanceLevel(player)
    if not player or not Perks or not Perks.Maintenance then return 0 end
    local lvl = safeCall(player, "getPerkLevel", Perks.Maintenance)
    return clamp(math.floor(tonumber(lvl) or 0), 0, 10)
end

function Signals.GetBaseScanWearChance()
    local vars = SandboxVars and SandboxVars.PsychopatzCore or nil
    local raw = vars and tonumber(vars.RadioScanWearChance) or nil
    if raw == nil then raw = 3.0 end
    return clamp(raw, 0, 50)
end

function Signals.EffectiveScanWearChance(trackingLevel, maintenanceLevel, baseChancePct)
    local tLvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    local mLvl = clamp(math.floor(tonumber(maintenanceLevel) or 0), 0, 10)
    local basePct = baseChancePct ~= nil and clamp(tonumber(baseChancePct) or 0, 0, 50)
        or Signals.GetBaseScanWearChance()
    local maintMult = 1.0 - 0.05 * mLvl
    local trackMult = 1.0 - 0.02 * tLvl
    local effectivePct = clamp(basePct * maintMult * trackMult, 0, 100)
    return effectivePct, basePct, maintMult, trackMult
end

function Signals.ScanStepMs(trackingLevel)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    return math.max(50, 220 - 17 * lvl)
end

function Signals.ScanMaxSteps(trackingLevel)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    return math.max(8, 26 - 2 * lvl)
end

function Signals.FringeLockChance(trackingLevel)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    return math.min(1.0, 0.55 + 0.05 * lvl)
end

function Signals.BurstLockChance(trackingLevel)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    return math.min(0.95, 0.14 + 0.08 * lvl)
end

function Signals.SwirlStepMs(trackingLevel)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    return math.max(34, 72 - 3 * lvl)
end

function Signals.ListenPauseMs(trackingLevel)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    return math.max(70, 340 - 26 * lvl)
end

function Signals.ListProviders()
    local out = {}
    for _, id in ipairs(Signals._providerOrder) do
        local p = Signals._providers[id]
        if p then out[#out + 1] = p end
    end
    return out
end

local function sortQueryAllRows(a, b)
    if a.inRange ~= b.inRange then return a.inRange end
    if a.bars ~= b.bars then return a.bars > b.bars end
    return a.distance < b.distance
end

local function sortByStrength(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    if a.bars ~= b.bars then return a.bars > b.bars end
    return a.distance < b.distance
end

local _scanSortCurrentFreq = 88000
local function sortScanTarget(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    local da = (a.freqKhz - _scanSortCurrentFreq)
    if da <= 0 then da = da + 100000 end
    local db = (b.freqKhz - _scanSortCurrentFreq)
    if db <= 0 then db = db + 100000 end
    return da < db
end

function Signals.EffectiveRange(context, trackingLevel)
    local device = context and (context.device or context.activatedDevice) or nil
    local data = context and context.deviceData or nil
    local player = context and context.player or nil
    local lvl = trackingLevel
    if lvl == nil then
        lvl = Signals.GetTrackingLevel(player)
    end
    -- Delegate to the single authoritative RF range math in PC_RadioDeviceState
    -- when a real device or deviceData is present, honoring context overrides.
    if device and RadioDeviceState and type(RadioDeviceState.EffectiveRange) == "function"
        and context and context.conditionRatio == nil and context.condition == nil
    then
        return RadioDeviceState.EffectiveRange(device, player, lvl)
    end
    local baseRange = tonumber(safeCall(data, "getTransmitRange"))
        or DEFAULT_BASE_RANGE
    baseRange = math.max(100, baseRange)
    local condRatio = nil
    local durability = PsychopatzCore and PsychopatzCore.ItemDurability or nil
    if durability and type(durability.Get) == "function" and device then
        local dur = durability.Get(device)
        if dur and tonumber(dur.ratio) ~= nil then
            condRatio = clamp(tonumber(dur.ratio), 0, 1)
        end
    end
    if condRatio == nil then
        condRatio = tonumber(context and context.conditionRatio)
    end
    if condRatio == nil then
        local c = tonumber(context and context.condition)
        local cm = tonumber(context and context.conditionMax)
        if c ~= nil and cm ~= nil and cm > 0 then
            condRatio = clamp(c / cm, 0, 1)
        else
            condRatio = 1.0
        end
    else
        condRatio = clamp(condRatio, 0, 1)
    end
    lvl = clamp(math.floor(tonumber(lvl) or 0), 0, 10)
    local condMult = 0.70 + 0.30 * condRatio
    local skillMult = 1.0 + 0.025 * lvl
    return baseRange * condMult * skillMult
end

function Signals.SignalBars(distance, effectiveRange, isGlobal)
    if isGlobal == true then return 4 end
    local range = math.max(1, tonumber(effectiveRange) or DEFAULT_BASE_RANGE)
    local dist = math.max(0, tonumber(distance) or 0)
    if dist > range then return 0 end
    local ratio = dist / range
    if ratio <= 0.35 then return 4 end
    if ratio <= 0.65 then return 3 end
    if ratio <= 0.85 then return 2 end
    return 1
end

function Signals.DiscoveryXP(bars, persistence, customBaseXP)
    local base = tonumber(customBaseXP)
    if not base then
        base = (persistence == "ephemeral") and 6 or 15
    end
    local b = math.floor(tonumber(bars) or 4)
    local mult = 1.0
    if b <= 1 then
        mult = 2.0
    elseif b == 2 then
        mult = 1.5
    elseif b == 3 then
        mult = 1.25
    end
    return base * mult
end

local function playerCoords(context)
    local player = context and context.player
    if player then
        local x = tonumber(safeCall(player, "getX"))
        local y = tonumber(safeCall(player, "getY"))
        if x ~= nil and y ~= nil then return x, y end
    end
    local device = context and context.device
    local sq = device and safeCall(device, "getSquare") or nil
    if sq then
        local x = tonumber(safeCall(sq, "getX"))
        local y = tonumber(safeCall(sq, "getY"))
        if x ~= nil and y ~= nil then return x, y end
    end
    return 0, 0
end

local function currentTimeSeconds()
    if getGameTime then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, hrs = pcall(gt.getWorldAgeHours, gt)
            if okH and tonumber(hrs) then return tonumber(hrs) * 3600 end
        end
    end
    if getTimeInMillis then
        return (tonumber(getTimeInMillis()) or 0) / 1000
    end
    return 0
end

function Signals.BearingAndDistance(dx, dy)
    dx = tonumber(dx) or 0
    dy = tonumber(dy) or 0
    local rel = SpatialRelation.Between(
        { x = 0, y = 0, z = 0 },
        { x = dx, y = dy, z = 0 },
        { sameAreaThreshold = 1.0 }
    )
    if not rel then
        return "HERE", "0m", 0
    end
    local dist = tonumber(rel.horizontalDistance) or 0
    local bearing = DIRECTION_ABBR[rel.direction8] or "HERE"
    if rel.sameArea or dist < 1 then
        return "HERE", "0m", dist
    end
    local band
    if dist < 100 then
        band = string.format("~%dm", math.max(10, math.floor(dist / 10 + 0.5) * 10))
    elseif dist < 1000 then
        band = string.format("~%dm", math.floor(dist / 50 + 0.5) * 50)
    else
        band = string.format("~%.1fkm", dist / 1000)
    end
    return bearing, band, dist
end

function Signals.QualityLabel(bars, conditionRatio)
    local b = math.floor(tonumber(bars) or 4)
    local cond = tonumber(conditionRatio)
    if cond ~= nil and cond < 0.35 then
        return "DEGRADED"
    end
    if b <= 1 then return "WEAK" end
    if b == 2 then return "FAIR" end
    if b == 3 then return "GOOD" end
    return "CLEAR"
end

function Signals.EmitRadioNoise(context, kind)
    if type(addSound) ~= "function" then return false end
    local player = context and context.player
    local data = context and context.deviceData
    if not player or not data then return false end
    if safeCall(data, "getIsTurnedOn") == false then return false end
    if safeCall(data, "getMicIsMuted") == true and kind ~= "scan" then return false end
    -- Headsets/earpieces suppress external speaker noise.
    if safeCall(data, "getHeadphoneType") ~= nil then
        local hp = tonumber(safeCall(data, "getHeadphoneType")) or -1
        if hp >= 0 then return false end
    end
    local vol = clamp(tonumber(safeCall(data, "getDeviceVolume")) or 0.5, 0, 1)
    if vol <= 0.01 then return false end
    local baseRadius = 10
    if kind == "scan" then
        baseRadius = 6
    elseif kind == "hail" then
        baseRadius = 12
    elseif kind == "transmit" then
        baseRadius = 9
    end
    local isPortable = safeCall(data, "getIsPortable")
    if isPortable == false then
        baseRadius = baseRadius + 4
    end
    local radius = math.max(3, math.floor(baseRadius * (0.4 + 0.8 * vol) + 0.5))
    local soundVol = math.max(4, math.floor(radius * 1.2 + 0.5))
    local x = tonumber(safeCall(player, "getX"))
    local y = tonumber(safeCall(player, "getY"))
    local z = tonumber(safeCall(player, "getZ")) or 0
    if x == nil or y == nil then return false end
    pcall(addSound, player, math.floor(x), math.floor(y), math.floor(z), radius, soundVol)
    return true
end

function Signals.DrainBattery(context, amount)
    local data = context and context.deviceData
    if not data then return false end
    -- Only drain battery-backed portable devices (skip wired/grid-powered radios).
    if safeCall(data, "getIsBatteryPowered") == false then return false end
    if safeCall(data, "getHasBattery") == false then return false end
    local power = tonumber(safeCall(data, "getPower"))
    if power == nil or power <= 0 then return false end
    local drain = math.max(0, tonumber(amount) or 0.004)
    if drain <= 0 then return false end
    local nextPower = math.max(0, power - drain)
    if type(data.setPower) == "function" then
        pcall(data.setPower, data, nextPower)
        return true
    end
    return false
end

local function kahluaRandFloat()
    if type(ZombRand) == "function" then
        return ZombRand(10000) / 10000
    end
    if math and type(math.random) == "function" then
        return math.random()
    end
    return 0.5
end

function Signals.ApplyScanWear(context, opts)
    opts = type(opts) == "table" and opts or {}
    local target = (context and (context.device or context.activatedDevice)) or nil
    if not target then return false, "no_device" end
    local player = context and context.player or nil
    local tLvl = opts.trackingLevel ~= nil and opts.trackingLevel or Signals.GetTrackingLevel(player)
    local mLvl = opts.maintenanceLevel ~= nil and opts.maintenanceLevel or Signals.GetMaintenanceLevel(player)
    local effPct, basePct, maintMult, trackMult = Signals.EffectiveScanWearChance(
        tLvl, mLvl, opts.baseChancePct
    )
    if effPct <= 0 then
        return false, "disabled", { effectivePct = 0, basePct = basePct, maintMult = maintMult, trackMult = trackMult }
    end
    local rollPct = (type(opts.rollFn) == "function" and opts.rollFn() or kahluaRandFloat()) * 100
    if rollPct >= effPct then
        return false, "no_wear", { rollPct = rollPct, effectivePct = effPct, basePct = basePct, maintMult = maintMult, trackMult = trackMult }
    end
    local durability = (PsychopatzCore and PsychopatzCore.ItemDurability)
        or (pcall(require, "PsychopatzCore/Inventory/PsychopatzItemDurability")
            and PsychopatzCore.ItemDurability or nil)
    if not durability or type(durability.Mutate) ~= "function" then
        return false, "durability_unavailable"
    end
    local ok, status, result = durability.Mutate(target, -1, {
        player = player,
        minCondition = 0,
        allowBreak = false,
        silent = true,
        reason = "radio_scan",
    })
    return ok and (status == "applied" or status == "requested"), status, result, {
        rollPct = rollPct,
        effectivePct = effPct,
        basePct = basePct,
        maintMult = maintMult,
        trackMult = trackMult,
    }
end

local function heardLogStore(player)
    if not player then return nil end
    local modData = safeCall(player, "getModData")
    if type(modData) ~= "table" then return nil end
    if type(modData.pcRadioHeardLog) ~= "table" then
        modData.pcRadioHeardLog = {}
    end
    return modData.pcRadioHeardLog
end

function Signals.RecordHeard(player, signal)
    if type(signal) ~= "table" then return false end
    local store = heardLogStore(player)
    if not store then return false end
    local freq = math.floor(tonumber(signal.freqKhz) or 0)
    if freq <= 0 then return false end
    local entry = {
        freqKhz = freq,
        id = validID(signal.id) and signal.id or nil,
        title = Signals.PublicLabel(player, signal),
        bars = math.floor(tonumber(signal.bars) or 4),
        bearing = signal.bearing,
        distBand = signal.distBand,
        timeSec = currentTimeSeconds(),
    }
    -- Deduplicate by frequency and keep newest entry at index 1.
    for i = #store, 1, -1 do
        local row = store[i]
        if type(row) == "table" and math.abs((tonumber(row.freqKhz) or 0) - freq) < 50 then
            table.remove(store, i)
        end
    end
    table.insert(store, 1, entry)
    while #store > MAX_HEARD_LOG do
        table.remove(store)
    end
    return true
end

function Signals.ListHeard(player)
    local store = heardLogStore(player)
    if not store then return {} end
    local out = {}
    for i = 1, #store do
        if type(store[i]) == "table" and tonumber(store[i].freqKhz) then
            out[#out + 1] = store[i]
        end
    end
    return out
end

function Signals.GetDiscoveredSet(player)
    if not player then return {} end
    local modData = safeCall(player, "getModData")
    if type(modData) ~= "table" then return {} end
    if type(modData.pcRadioDiscovered) ~= "table" then
        modData.pcRadioDiscovered = {}
    end
    return modData.pcRadioDiscovered
end

function Signals.IsDiscovered(player, signalID)
    if not validID(signalID) then return false end
    local set = Signals.GetDiscoveredSet(player)
    return set[signalID] == true
end

function Signals.RecordDiscovery(player, signal)
    if not player or type(signal) ~= "table" or not validID(signal.id) then
        return false, 0
    end
    local set = Signals.GetDiscoveredSet(player)
    if set[signal.id] == true then
        return false, 0
    end
    set[signal.id] = true
    local xp = Signals.DiscoveryXP(signal.bars, signal.persistence, signal.xpBase)
    if Perks and Perks.Tracking and xp > 0 then
        local xpObj = safeCall(player, "getXp")
        if xpObj and type(xpObj.AddXP) == "function" then
            pcall(xpObj.AddXP, xpObj, Perks.Tracking, xp)
        end
    end
    return true, xp
end

local function normalizeSignal(providerID, raw, px, py, effRange, nowSec, includeOutOfRange)
    if type(raw) ~= "table" or not validID(raw.id) then return nil end
    local freq = math.floor(tonumber(raw.freqKhz or raw.frequency) or 0)
    if freq <= 0 then return nil end
    if raw.expiresAt ~= nil and tonumber(raw.expiresAt)
        and nowSec > tonumber(raw.expiresAt)
    then
        return nil
    end
    local isGlobal = raw.global == true or (raw.x == nil and raw.y == nil)
    local dist = 0
    local bearing, distBand = nil, nil
    if not isGlobal then
        local dx = (tonumber(raw.x) or 0) - px
        local dy = (tonumber(raw.y) or 0) - py
        local distSq = dx * dx + dy * dy
        if not includeOutOfRange and distSq > effRange * effRange then
            return nil
        end
        bearing, distBand, dist = Signals.BearingAndDistance(dx, dy)
    end
    local bars = Signals.SignalBars(dist, effRange, isGlobal)
    if not includeOutOfRange and bars <= 0 then return nil end
    local persistence = (raw.persistence == "ephemeral")
        and "ephemeral" or "persistent"
    return {
        id = tostring(raw.id),
        providerID = providerID,
        ownerModID = Signals._providers[providerID]
            and Signals._providers[providerID].ownerModID or providerID,
        freqKhz = freq,
        persistence = persistence,
        priority = tonumber(raw.priority)
            or (persistence == "persistent" and 100 or 30),
        category = tostring(raw.category or persistence),
        title = tostring(raw.title or raw.name or string.format("%.1f MHZ", freq / 1000)),
        subtitle = raw.subtitle and tostring(raw.subtitle) or nil,
        bars = bars,
        inRange = bars > 0,
        distance = dist,
        bearing = bearing,
        distBand = distBand,
        global = isGlobal,
        canSave = raw.canSave ~= false and persistence == "persistent",
        xpBase = tonumber(raw.xpBase),
        onLock = raw.onLock,
        onTune = raw.onTune,
        onContact = raw.onContact,
    }
end

function Signals.QueryAll(context, options)
    options = type(options) == "table" and options or {}
    local lvl = options.trackingLevel
    if lvl == nil then
        lvl = Signals.GetTrackingLevel(context and context.player)
    end
    local effRange = Signals.EffectiveRange(context, lvl)
    local px, py = playerCoords(context)
    local nowSec = tonumber(options.nowSec) or currentTimeSeconds()
    local results = {}
    for _, providerID in ipairs(Signals._providerOrder) do
        local provider = Signals._providers[providerID]
        if provider and type(provider.list) == "function" then
            local ok, rows = pcall(provider.list, context, {
                effectiveRange = effRange,
                trackingLevel = lvl,
                includeOutOfRange = true,
            })
            if ok and type(rows) == "table" then
                local count = 0
                for _, raw in ipairs(rows) do
                    count = count + 1
                    if count > MAX_SIGNALS_PER_PROVIDER then break end
                    local entry = normalizeSignal(providerID, raw, px, py, effRange, nowSec, true)
                    if entry then
                        results[#results + 1] = entry
                    end
                end
            end
        end
    end
    PCUtil.sort(results, sortQueryAllRows)
    return results, effRange, lvl
end

function Signals.QueryInRange(context, options)
    options = type(options) == "table" and options or {}
    local lvl = options.trackingLevel
    if lvl == nil then
        lvl = Signals.GetTrackingLevel(context and context.player)
    end
    local effRange = Signals.EffectiveRange(context, lvl)
    local px, py = playerCoords(context)
    local nowSec = tonumber(options.nowSec) or currentTimeSeconds()
    local categoryFilter = validID(options.category) and options.category or nil

    local persistent = {}
    local ephemeral = {}
    for _, providerID in ipairs(Signals._providerOrder) do
        local provider = Signals._providers[providerID]
        if provider and type(provider.list) == "function" then
            local ok, rows = pcall(provider.list, context, {
                effectiveRange = effRange,
                trackingLevel = lvl,
                category = categoryFilter,
            })
            if ok and type(rows) == "table" then
                local count = 0
                for _, raw in ipairs(rows) do
                    count = count + 1
                    if count > MAX_SIGNALS_PER_PROVIDER then break end
                    local entry = normalizeSignal(providerID, raw, px, py, effRange, nowSec)
                    if entry and (not categoryFilter or entry.category == categoryFilter) then
                        if entry.persistence == "ephemeral" then
                            ephemeral[#ephemeral + 1] = entry
                        else
                            persistent[#persistent + 1] = entry
                        end
                    end
                end
            end
        end
    end

    PCUtil.sort(persistent, sortByStrength)
    PCUtil.sort(ephemeral, sortByStrength)

    local results = {}
    for _, item in ipairs(persistent) do
        results[#results + 1] = item
    end
    local maxEph = math.min(#ephemeral, MAX_EPHEMERAL_ACTIVE)
    for i = 1, maxEph do
        results[#results + 1] = ephemeral[i]
    end
    return results, effRange, lvl
end

function Signals.EvaluateFrequency(context, freqKhz, presets)
    local freq = math.floor(tonumber(freqKhz) or 0)
    local best = nil
    local list = Signals.QueryInRange(context)
    for _, item in ipairs(list) do
        if math.abs(item.freqKhz - freq) < 50 then
            if not best or item.bars > best.bars or item.priority > best.priority then
                best = item
            end
        end
    end
    if best then
        return {
            bars = best.bars,
            signal = best,
            title = best.title,
            persistence = best.persistence,
        }
    end
    -- Fallback: vanilla saved presets (e.g. AEBS) always register clean signal
    if type(presets) == "table" then
        for _, preset in ipairs(presets) do
            if preset.freq and math.abs(preset.freq - freq) < 50 then
                return {
                    bars = 4,
                    signal = nil,
                    title = preset.name,
                    persistence = "preset",
                }
            end
        end
    end
    return { bars = 0, signal = nil, title = nil, persistence = "none" }
end

-- Detects an adjacent FM signal within ±maxDeltaKhz (default ±400 kHz = ±0.4 MHz)
-- for authentic 1993 analog near-carrier crackle when turning the physical TUNE knob.
function Signals.FindNearbyCarrier(context, freqKhz, maxDeltaKhz)
    local freq = math.floor(tonumber(freqKhz) or 0)
    local maxDelta = math.max(100, math.floor(tonumber(maxDeltaKhz) or 400))
    if freq <= 0 then return nil, nil end
    local list = Signals.QueryInRange(context)
    local best, bestDelta = nil, maxDelta + 1
    for _, item in ipairs(list) do
        local delta = math.abs((tonumber(item.freqKhz) or 0) - freq)
        if delta >= 50 and delta <= maxDelta and delta < bestDelta then
            best = item
            bestDelta = delta
        end
    end
    return best, best and bestDelta or nil
end

function Signals.SelectScanTarget(context, currentFreqKhz, options)
    options = type(options) == "table" and options or {}
    local player = context and context.player
    local list, effRange, lvl = Signals.QueryInRange(context, options)
    local current = math.floor(tonumber(currentFreqKhz) or 88000)
    local fringeChance = Signals.FringeLockChance(lvl)
    local rollFn = type(options.rollFn) == "function" and options.rollFn or kahluaRandFloat

    local persistentUndiscovered = {}
    local ephemeralUndiscovered = {}
    local knownOther = {}
    for _, item in ipairs(list) do
        local sameFreq = math.abs(item.freqKhz - current) < 50
        if not sameFreq then
            local canLock = item.bars >= 2 or (rollFn() <= fringeChance)
            if canLock then
                if not Signals.IsDiscovered(player, item.id) then
                    if item.persistence == "ephemeral" then
                        ephemeralUndiscovered[#ephemeralUndiscovered + 1] = item
                    else
                        persistentUndiscovered[#persistentUndiscovered + 1] = item
                    end
                else
                    knownOther[#knownOther + 1] = item
                end
            end
        end
    end

    local pool = persistentUndiscovered
    if #pool == 0 then
        pool = ephemeralUndiscovered
    elseif #ephemeralUndiscovered > 0 and rollFn() < 0.15 then
        pool = ephemeralUndiscovered
    end
    -- Fallback: allow Auto Scan to still locate already-discovered signals on other frequencies
    -- (no duplicate Tracking XP is awarded since RecordDiscovery deduplicates by signal.id).
    if #pool == 0 then
        pool = knownOther
    end

    if #pool == 0 then
        return nil, effRange, lvl
    end

    -- Prefer highest-priority signal; break ties by next frequency clockwise
    _scanSortCurrentFreq = current
    PCUtil.sort(pool, sortScanTarget)
    return pool[1], effRange, lvl
end

-- Per-device memory bank capacity by hardware tier (unified across all mods).
local MEMORY_CAPACITY_BY_ID = {
    walkie_1 = 4,
    walkie_makeshift = 4,
    walkie_2 = 6,
    walkie_3 = 8,
    walkie_4 = 8,
    ham_makeshift = 8,
    walkie_5 = 12,
    manpack = 12,
    ham_1 = 16,
    ham_2 = 20,
}

function Signals.MemoryCapacity(context)
    local skinID = context and context.skin and tostring(context.skin.id or "") or ""
    if MEMORY_CAPACITY_BY_ID[skinID] then
        return MEMORY_CAPACITY_BY_ID[skinID]
    end
    local fullType = context and tostring(context.fullType or "") or ""
    if string.find(fullType, "HamRadio2", 1, true) then return 20 end
    if string.find(fullType, "HamRadio1", 1, true) then return 16 end
    if string.find(fullType, "HamRadio", 1, true) then return 8 end
    if string.find(fullType, "WalkieTalkie5", 1, true) or string.find(fullType, "ManPack", 1, true) then
        return 12
    end
    return 6
end

local function deviceMemoryStore(device)
    if not device then return nil end
    local modData = safeCall(device, "getModData")
    if type(modData) ~= "table" then return nil end
    if type(modData.pcRadioMemory) ~= "table" then
        modData.pcRadioMemory = {}
    end
    return modData.pcRadioMemory
end

function Signals.ListMemorySlots(context)
    local device = context and context.device
    local store = deviceMemoryStore(device)
    if not store then return {}, Signals.MemoryCapacity(context) end
    local out = {}
    for _, entry in ipairs(store) do
        if type(entry) == "table" and tonumber(entry.freqKhz) then
            out[#out + 1] = entry
        end
    end
    return out, Signals.MemoryCapacity(context)
end

function Signals.FindMemorySlot(context, freqKhz)
    local freq = math.floor(tonumber(freqKhz) or 0)
    local slots = Signals.ListMemorySlots(context)
    for index, entry in ipairs(slots) do
        if math.abs((tonumber(entry.freqKhz) or 0) - freq) < 50 then
            return entry, index
        end
    end
    return nil, nil
end

function Signals.SaveMemorySlot(context, freqKhz, meta)
    local device = context and context.device
    local store = deviceMemoryStore(device)
    if not store then return false, "no_device_memory" end
    local freq = math.floor(tonumber(freqKhz) or 0)
    if freq <= 0 then return false, "invalid_frequency" end
    meta = type(meta) == "table" and meta or {}
    local cap = Signals.MemoryCapacity(context)
    local label = tostring(meta.label or "")
    if label == "" then
        label = string.format("CH %.1f", freq / 1000)
    end
    -- Update existing slot if frequency already saved on this device
    for _, entry in ipairs(store) do
        if type(entry) == "table" and math.abs((tonumber(entry.freqKhz) or 0) - freq) < 50 then
            entry.label = label
            if validID(meta.signalID) then entry.signalID = meta.signalID end
            if validID(meta.providerID) then entry.providerID = meta.providerID end
            return true, "updated", #store, cap
        end
    end
    if #store >= cap then
        return false, "memory_full", #store, cap
    end
    store[#store + 1] = {
        freqKhz = freq,
        label = label,
        signalID = validID(meta.signalID) and meta.signalID or nil,
        providerID = validID(meta.providerID) and meta.providerID or nil,
    }
    return true, "saved", #store, cap
end

function Signals.DeleteMemorySlot(context, freqKhz)
    local device = context and context.device
    local store = deviceMemoryStore(device)
    if not store then return false end
    local freq = math.floor(tonumber(freqKhz) or 0)
    for index = #store, 1, -1 do
        local entry = store[index]
        if type(entry) == "table" and math.abs((tonumber(entry.freqKhz) or 0) - freq) < 50 then
            table.remove(store, index)
            return true
        end
    end
    return false
end

function Signals.IsIdentified(player, signal)
    if type(signal) ~= "table" then return false end
    if signal.identified == true then return true end
    if not player or not validID(signal.id) then return false end
    local modData = safeCall(player, "getModData")
    local idMap = type(modData) == "table" and modData.pcRadioIdentified or nil
    return type(idMap) == "table" and idMap[signal.id] == true
end

function Signals.MarkIdentified(player, signalID)
    if not player or not validID(signalID) then return false end
    local modData = safeCall(player, "getModData")
    if type(modData) ~= "table" then return false end
    if type(modData.pcRadioIdentified) ~= "table" then
        modData.pcRadioIdentified = {}
    end
    modData.pcRadioIdentified[signalID] = true
    return true
end

function Signals.PublicLabel(player, signal)
    if type(signal) ~= "table" then return "SIGNAL" end
    if Signals.IsIdentified(player, signal) and validID(signal.title) then
        return signal.title
    end
    local freq = tonumber(signal.freqKhz) or 0
    if signal.persistence == "ephemeral" then
        return string.format("CHATTER %.1f", freq / 1000)
    end
    return string.format("SIGNAL %.1f", freq / 1000)
end

return Signals
