-- Mod-agnostic signal source registry, per-frequency RF range math, and
-- Tracking-skill scan tuning for Core Radio OS.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RadioOS = PsychopatzCore.RadioOS or {}

local OS = PsychopatzCore.RadioOS
local Signals = OS.Signals or {}
OS.Signals = Signals

local DEFAULT_BASE_RANGE = 1500
local SpatialRelation = rawget(PsychopatzCore, "SpatialRelation")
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

local clamp = PCUtil.clamp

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

local function kahluaRandFloat()
    if type(ZombRand) == "function" then
        return ZombRand(10000) / 10000
    end
    if math and type(math.random) == "function" then
        return math.random()
    end
    return 0.5
end

Signals.Internal = {
    validID = validID,
    safeCall = safeCall,
    clamp = clamp,
    playerCoords = playerCoords,
    currentTimeSeconds = currentTimeSeconds,
    kahluaRandFloat = kahluaRandFloat,
}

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
    if raw == nil then raw = 0.4 end
    return clamp(raw, 0, 50)
end

function Signals.IsHamContext(context)
    if type(context) ~= "table" then return false end
    local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
    if rds and type(rds.IsStationaryHam) == "function" then
        if rds.IsStationaryHam(context.device or context.deviceData) then
            return true
        end
    end
    local skinID = context.skin and tostring(context.skin.id or "") or ""
    if string.find(skinID, "ham", 1, true) ~= nil then return true end
    local ft = tostring(context.fullType or "")
    return string.find(ft, "HamRadio", 1, true) ~= nil
end

function Signals.EffectiveScanWearChance(trackingLevel, maintenanceLevel, baseChancePct, isHam)
    local tLvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    local mLvl = clamp(math.floor(tonumber(maintenanceLevel) or 0), 0, 10)
    local basePct = baseChancePct ~= nil and clamp(tonumber(baseChancePct) or 0, 0, 50)
        or Signals.GetBaseScanWearChance()
    local maintMult = 1.0 - 0.05 * mLvl
    local trackMult = 1.0 - 0.02 * tLvl
    local hamMult = (isHam == true) and 0.50 or 1.0
    local effectivePct = clamp(basePct * maintMult * trackMult * hamMult, 0, 100)
    return effectivePct, basePct, maintMult, trackMult
end

function Signals.ScanStepMs(trackingLevel, isHam)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    local base = math.max(50, 220 - 17 * lvl)
    return (isHam == true) and math.max(40, math.floor(base * 0.75)) or base
end

function Signals.ScanMaxSteps(trackingLevel)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    return math.max(8, 26 - 2 * lvl)
end

function Signals.FringeLockChance(trackingLevel, isHam)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    local bonus = (isHam == true) and 0.15 or 0.0
    return math.min(1.0, 0.55 + 0.05 * lvl + bonus)
end

function Signals.BurstLockChance(trackingLevel, isHam)
    local lvl = clamp(math.floor(tonumber(trackingLevel) or 0), 0, 10)
    local bonus = (isHam == true) and 0.15 or 0.0
    return math.min(0.95, 0.14 + 0.08 * lvl + bonus)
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

function Signals.EffectiveRange(context, trackingLevel)
    local device = context and (context.device or context.activatedDevice) or nil
    local data = context and context.deviceData or nil
    local player = context and context.player or nil
    local lvl = trackingLevel
    if lvl == nil then lvl = Signals.GetTrackingLevel(player) end
    if device and RadioDeviceState and type(RadioDeviceState.EffectiveRange) == "function"
        and context and context.conditionRatio == nil and context.condition == nil
    then
        return RadioDeviceState.EffectiveRange(device, player, lvl)
    end
    local baseRange = math.max(100, tonumber(safeCall(data, "getTransmitRange")) or DEFAULT_BASE_RANGE)
    local condRatio = nil
    local durability = PsychopatzCore and PsychopatzCore.ItemDurability or nil
    if durability and type(durability.Get) == "function" and device then
        local dur = durability.Get(device)
        if dur and tonumber(dur.ratio) ~= nil then
            condRatio = clamp(tonumber(dur.ratio), 0, 1)
        end
    end
    if condRatio == nil then condRatio = tonumber(context and context.conditionRatio) end
    if condRatio == nil then
        local c = tonumber(context and context.condition)
        local cm = tonumber(context and context.conditionMax)
        condRatio = (c ~= nil and cm ~= nil and cm > 0) and clamp(c / cm, 0, 1) or 1.0
    else
        condRatio = clamp(condRatio, 0, 1)
    end
    lvl = clamp(math.floor(tonumber(lvl) or 0), 0, 10)
    return baseRange * (0.70 + 0.30 * condRatio) * (1.0 + 0.025 * lvl)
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
    if not base then base = (persistence == "ephemeral") and 6 or 15 end
    local b = math.floor(tonumber(bars) or 4)
    local mult = 1.0
    if b <= 1 then mult = 2.0
    elseif b == 2 then mult = 1.5
    elseif b == 3 then mult = 1.25 end
    return base * mult
end

function Signals.BearingAndDistance(dx, dy)
    local rel = SpatialRelation.Between(
        { x = 0, y = 0, z = 0 },
        { x = tonumber(dx) or 0, y = tonumber(dy) or 0, z = 0 },
        { sameAreaThreshold = 1.0 }
    )
    if not rel then return "HERE", "0m", 0 end
    local dist = tonumber(rel.horizontalDistance) or 0
    local bearing = DIRECTION_ABBR[rel.direction8] or "HERE"
    if rel.sameArea or dist < 1 then return "HERE", "0m", dist end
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
    if cond ~= nil and cond < 0.35 then return "DEGRADED" end
    if b <= 1 then return "WEAK" end
    if b == 2 then return "FAIR" end
    if b == 3 then return "GOOD" end
    return "CLEAR"
end

-- Delegates radio zombie noise directly to Project Zomboid's native
-- DeviceData volume, indoor-room attenuation, headphone mute, and soundCounter
-- throttling rather than injecting custom addSound pings.
function Signals.EmitRadioNoise(context, kind)
    if kind == "scan" then return false end
    local data = context and context.deviceData
    if not data then return false end
    if safeCall(data, "getIsTurnedOn") == false then return false end
    if safeCall(data, "getMicIsMuted") == true then return false end
    if safeCall(data, "getHeadphoneType") ~= nil then
        local hp = tonumber(safeCall(data, "getHeadphoneType")) or -1
        if hp >= 0 then return false end
    end
    local vol = clamp(tonumber(safeCall(data, "getDeviceVolume")) or 0, 0, 1)
    if vol <= 0.01 then return false end
    if type(data.doReceiveSignal) == "function" then
        local ok = pcall(data.doReceiveSignal, data, 0)
        return ok == true
    end
    return false
end

function Signals.DrainBattery(context, amount)
    local data = context and context.deviceData
    if not data then return false end
    if safeCall(data, "getIsBatteryPowered") == false then return false end
    if safeCall(data, "getHasBattery") == false then return false end
    local power = tonumber(safeCall(data, "getPower"))
    if power == nil or power <= 0 then return false end
    local drain = math.max(0, tonumber(amount) or 0.004)
    if drain <= 0 then return false end
    if type(data.setPower) == "function" then
        pcall(data.setPower, data, math.max(0, power - drain))
        return true
    end
    return false
end

function Signals.ApplyScanWear(context, opts)
    opts = type(opts) == "table" and opts or {}
    local target = (context and (context.device or context.activatedDevice)) or nil
    if not target then return false, "no_device" end
    local player = context and context.player or nil
    local tLvl = opts.trackingLevel ~= nil and opts.trackingLevel or Signals.GetTrackingLevel(player)
    local mLvl = opts.maintenanceLevel ~= nil and opts.maintenanceLevel or Signals.GetMaintenanceLevel(player)
    local isHam = opts.isHam ~= nil and (opts.isHam == true) or Signals.IsHamContext(context)
    local effPct, basePct, maintMult, trackMult = Signals.EffectiveScanWearChance(
        tLvl, mLvl, opts.baseChancePct, isHam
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

require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSSignals_Query"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSSignals_Storage"

return Signals
