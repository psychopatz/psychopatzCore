-- Signal normalization, RF queries, frequency evaluation, and scan target selection.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RadioOS = PsychopatzCore.RadioOS or {}

local OS = PsychopatzCore.RadioOS
local Signals = OS.Signals
local Internal = Signals.Internal
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

local MAX_SIGNALS_PER_PROVIDER = 64
local MAX_EPHEMERAL_ACTIVE = 4

local validID = Internal.validID
local playerCoords = Internal.playerCoords
local currentTimeSeconds = Internal.currentTimeSeconds
local kahluaRandFloat = Internal.kahluaRandFloat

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

local function normalizeSignal(providerID, raw, px, py, effRange, nowSec, includeOutOfRange)
    if type(raw) ~= "table" or not validID(raw.id) then return nil end
    local freq = math.floor(tonumber(raw.freqKhz or raw.frequency) or 0)
    if freq <= 0 then return nil end
    if raw.expiresAt ~= nil and tonumber(raw.expiresAt) and nowSec > tonumber(raw.expiresAt) then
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
    local persistence = (raw.persistence == "ephemeral") and "ephemeral" or "persistent"
    return {
        id = tostring(raw.id),
        providerID = providerID,
        ownerModID = Signals._providers[providerID]
            and Signals._providers[providerID].ownerModID or providerID,
        freqKhz = freq,
        persistence = persistence,
        priority = tonumber(raw.priority) or (persistence == "persistent" and 100 or 30),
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
    if lvl == nil then lvl = Signals.GetTrackingLevel(context and context.player) end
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
                    if entry then results[#results + 1] = entry end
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
    if lvl == nil then lvl = Signals.GetTrackingLevel(context and context.player) end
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
    if #pool == 0 then pool = knownOther end
    if #pool == 0 then return nil, effRange, lvl end

    _scanSortCurrentFreq = current
    PCUtil.sort(pool, sortScanTarget)
    return pool[1], effRange, lvl
end
