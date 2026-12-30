-- Generic profiler entry point. PZ-specific clocks, events, files, UI, and
-- networking are supplied by versioned adapters.
PsychopatzCore = PsychopatzCore or {}

local Bootstrap = PsychopatzCore.ProfilerBootstrap
if not Bootstrap or not Bootstrap.IsEnabled() then return nil end

local Profiler = rawget(PsychopatzCore, "Profiler") or {}
PsychopatzCore.Profiler = Profiler
Profiler.Internal = Profiler.Internal or {}

local Internal = Profiler.Internal
local state = nil

Profiler.VERSION = 1
Profiler.MODE_BASIC = "BASIC"
Profiler.MODE_DETAILED = "DETAILED"
Profiler.DEPTH_OFF = "off"
Profiler.DEPTH_COARSE = "coarse"
Profiler.DEPTH_DEEP = "deep"

function Internal.GetState()
    return state
end

function Internal.NowMs()
    return state.adapter.nowMs()
end

function Internal.SplitName(name)
    name = tostring(name or "")
    local separator = string.find(name, ".", 1, true)
    if not separator or separator == 1 or separator == #name then return nil, nil end
    return string.sub(name, 1, separator - 1), string.sub(name, separator + 1)
end

function Internal.GetMetric(name, kind)
    if not state then return nil end
    if not state.capture.performance then return nil end
    local metric = state.metrics[name]
    if metric then return metric.kind == kind and metric or nil end
    local namespace, path = Internal.SplitName(name)
    if not namespace then return nil end
    metric = { name = name, namespace = namespace, path = path, kind = kind }
    if kind == "timer" then
        metric.calls, metric.totalMs, metric.lastMs, metric.averageMs = 0, 0, 0, 0
        metric.peakMs, metric.spikeCount = 0, 0
        metric.intervalCalls, metric.intervalMs = 0, 0
        metric.callsPerSec, metric.msPerSec, metric.movingAverageMs = 0, 0, 0
        metric.selfTotalMs, metric.lastSelfMs, metric.averageSelfMs = 0, 0, 0
        metric.selfPeakMs, metric.intervalSelfMs = 0, 0
        metric.selfMsPerSec, metric.movingAverageSelfMs = 0, 0
        metric.stack, metric.stackDepth = {}, 0
    elseif kind == "counter" or kind == "gauge" then
        metric.value, metric.peak = 0, 0
    elseif kind == "rate" then
        metric.intervalValue, metric.perSec, metric.total, metric.peak = 0, 0, 0, 0
    end
    if state.mode == Profiler.MODE_DETAILED then metric.history = Internal.NewRing(state.historyCapacity) end
    state.metrics[name] = metric
    state.metricOrder[#state.metricOrder + 1] = name
    return metric
end

function Profiler.IsRunning()
    return state ~= nil
end

function Profiler.GetMode()
    return state and state.mode or "OFF"
end

function Profiler.GetState()
    return state
end

function Profiler.IsSectionEnabled(section)
    return state ~= nil and state.capture[tostring(section or "")] == true
end

function Profiler.GetPerformanceDepth()
    return state and state.performanceDepth or Profiler.DEPTH_OFF
end

function Profiler.IsDeepPerformanceEnabled()
    return state ~= nil
        and state.capture.performance == true
        and state.performanceDepth == Profiler.DEPTH_DEEP
end

function Profiler.CheckDeepExpiry(nowMs)
    if not state or state.performanceDepth ~= Profiler.DEPTH_DEEP
        or not state.deepExpiresAtMs
    then
        return false
    end
    local now = tonumber(nowMs) or Internal.NowMs()
    if now < state.deepExpiresAtMs then return false end
    local currentState = state
    local hooks = currentState.deepStopHooks
    local onExpired = currentState.onDeepExpired
    currentState.performanceDepth = Profiler.DEPTH_COARSE
    currentState.deepExpired = true
    currentState.deepExpiresAtMs = nil
    currentState.deepStopHooks = {}
    currentState.deepToken = {}
    for _, callback in pairs(hooks or {}) do
        if type(callback) == "function" then callback() end
    end
    if onExpired then onExpired(currentState) end
    return true
end

function Profiler.Start(mode, adapter, options)
    if state then return Profiler end
    options = options or {}
    mode = mode == Profiler.MODE_DETAILED and Profiler.MODE_DETAILED or Profiler.MODE_BASIC
    assert(adapter and type(adapter.nowMs) == "function", "profiler adapter requires nowMs")
    local capture = {
        performance = options.capture == nil or options.capture.performance == true,
        moddata = options.capture and options.capture.moddata == true or false,
        npc = options.capture and options.capture.npc == true or false,
    }
    local performanceDepth = Profiler.DEPTH_OFF
    if capture.performance then
        performanceDepth = options.performanceDepth == Profiler.DEPTH_DEEP
            and Profiler.DEPTH_DEEP or Profiler.DEPTH_COARSE
    end
    local startedAtMs = adapter.nowMs()
    local deepDurationMs = nil
    local deepExpiresAtMs = nil
    local onDeepExpired = nil
    if performanceDepth == Profiler.DEPTH_DEEP then
        deepDurationMs = math.max(5000, math.min(300000,
            math.floor(tonumber(options.deepDurationMs) or 60000)))
        deepExpiresAtMs = startedAtMs + deepDurationMs
        onDeepExpired = type(options.onDeepExpired) == "function"
            and options.onDeepExpired or nil
    end
    state = {
        mode = mode, adapter = adapter, metrics = {}, metricOrder = {}, namespaces = {},
        samplers = {}, snapshotProviders = {}, stopHooks = {}, warnings = {}, warningByKey = {},
        token = {},
        performanceDepth = performanceDepth,
        deepDurationMs = deepDurationMs,
        deepStartedAtMs = performanceDepth == Profiler.DEPTH_DEEP and startedAtMs or nil,
        deepExpiresAtMs = deepExpiresAtMs,
        deepExpired = false,
        deepStopHooks = {},
        deepToken = {},
        onDeepExpired = onDeepExpired,
        callStackNames = {}, callStackStartedAt = {}, callStackChildMs = {},
        callStackDepth = 0,
        maxWarnings = math.max(1, math.floor(tonumber(options.maxWarnings) or 100)),
        historyCapacity = math.max(2, math.floor(tonumber(options.historyCapacity) or 300)),
        sampleIntervalMs = math.max(100, math.floor(tonumber(options.sampleIntervalMs) or 1000)),
        lastSampleAt = startedAtMs,
        snapshotEnabled = mode == Profiler.MODE_DETAILED and options.snapshotEnabled ~= false,
        sourceType = adapter.sourceType and adapter.sourceType() or "unknown",
        capture = capture,
        runtime = options.runtime or {},
    }
    state.sampleCallback = function() Profiler.Sample() end
    if adapter.addSampleCallback then
        adapter.addSampleCallback(state.sampleCallback, state.sampleIntervalMs)
    end
    return Profiler
end

function Profiler.Stop()
    if not state then return false end
    local old = state
    state = nil
    for _, callback in pairs(old.deepStopHooks or {}) do callback() end
    for _, callback in pairs(old.stopHooks) do callback() end
    if old.adapter.removeSampleCallback and old.sampleCallback then old.adapter.removeSampleCallback(old.sampleCallback) end
    if old.adapter.onStop then old.adapter.onStop() end
    return true
end

function Profiler.RegisterNamespace(name, metadata)
    if not state then return false end
    name = tostring(name or "")
    if name == "" or string.find(name, ".", 1, true) then return false end
    state.namespaces[name] = { displayName = tostring(metadata and metadata.displayName or name) }
    return true
end

function Profiler.ConfigureMetric(name, options)
    if not state then return false end
    local metric = state.metrics[tostring(name or "")]
    if not metric then return false end
    options = options or {}
    metric.warningRate, metric.warningValue = tonumber(options.warningRate), tonumber(options.warningValue)
    metric.spikeMs, metric.growthThreshold = tonumber(options.spikeMs), tonumber(options.growthThreshold)
    return true
end

function Profiler.Begin(name)
    local currentState = state
    if not currentState then return nil end
    local now = Internal.NowMs()
    if currentState.deepExpiresAtMs and now >= currentState.deepExpiresAtMs then
        Profiler.CheckDeepExpiry(now)
        currentState = state
        if not currentState or not currentState.capture.performance then return nil end
    end
    local metric = Internal.GetMetric(name, "timer")
    if not metric then return nil end
    local depth = currentState.callStackDepth + 1
    currentState.callStackDepth = depth
    currentState.callStackNames[depth] = name
    currentState.callStackStartedAt[depth] = now
    currentState.callStackChildMs[depth] = 0
    metric.stackDepth = metric.stackDepth + 1
    metric.stack[metric.stackDepth] = depth
    return metric.stackDepth
end

function Profiler.Finish(name)
    if not state then return nil end
    local metric = state.metrics[name]
    local depth = state.callStackDepth
    if not metric or metric.kind ~= "timer" or metric.stackDepth == 0
        or depth == 0 or state.callStackNames[depth] ~= name
    then return nil end
    local startedAt = state.callStackStartedAt[depth]
    local childMs = state.callStackChildMs[depth] or 0
    state.callStackNames[depth] = nil
    state.callStackStartedAt[depth], state.callStackChildMs[depth] = nil, nil
    state.callStackDepth = depth - 1
    metric.stack[metric.stackDepth], metric.stackDepth = nil, metric.stackDepth - 1
    local elapsed = math.max(0, Internal.NowMs() - startedAt)
    local selfMs = math.max(0, elapsed - childMs)
    if depth > 1 then
        state.callStackChildMs[depth - 1] =
            (state.callStackChildMs[depth - 1] or 0) + elapsed
    end
    metric.calls, metric.totalMs, metric.lastMs = metric.calls + 1, metric.totalMs + elapsed, elapsed
    metric.averageMs = metric.totalMs / metric.calls
    metric.selfTotalMs, metric.lastSelfMs = metric.selfTotalMs + selfMs, selfMs
    metric.averageSelfMs = metric.selfTotalMs / metric.calls
    metric.intervalCalls = metric.intervalCalls + 1
    metric.intervalMs, metric.intervalSelfMs =
        metric.intervalMs + elapsed, metric.intervalSelfMs + selfMs
    if elapsed > metric.peakMs then metric.peakMs = elapsed end
    if selfMs > metric.selfPeakMs then metric.selfPeakMs = selfMs end
    local spikeLimit = metric.spikeMs or math.max(5, metric.movingAverageMs * 4)
    if metric.calls > 5 and elapsed > spikeLimit then metric.spikeCount = metric.spikeCount + 1 end
    return elapsed
end

function Profiler.Wrap(name, callback, options)
    if not state then return callback end
    assert(type(callback) == "function", "profiler wrap requires a function")
    Internal.GetMetric(name, "timer")
    local token = state.token
    local isDeep = options and options.depth == Profiler.DEPTH_DEEP
    local deepToken = isDeep and state.deepToken or nil
    local protectErrors = options and options.protectErrors == true
    return function(...)
        if not state or state.token ~= token then return callback(...) end
        if isDeep then
            if state.deepToken ~= deepToken then return callback(...) end
            if state.deepExpiresAtMs and Internal.NowMs() >= state.deepExpiresAtMs then
                Profiler.CheckDeepExpiry()
                return callback(...)
            end
        end
        if not Profiler.Begin(name) then return callback(...) end
        if protectErrors then
            local ok, a, b, c, d, e, f, g, h = pcall(callback, ...)
            Profiler.Finish(name)
            if not ok then error(a) end
            return a, b, c, d, e, f, g, h
        end
        local a, b, c, d, e, f, g, h = callback(...)
        Profiler.Finish(name)
        return a, b, c, d, e, f, g, h
    end
end


function Profiler.Increment(name, amount)
    local metric = Internal.GetMetric(name, "counter")
    if not metric then return nil end
    metric.value = metric.value + (tonumber(amount) or 1)
    if metric.value > metric.peak then metric.peak = metric.value end
    return metric.value
end

function Profiler.Decrement(name, amount)
    return Profiler.Increment(name, -(tonumber(amount) or 1))
end

function Profiler.SetGauge(name, value)
    local metric = Internal.GetMetric(name, "gauge")
    if not metric then return nil end
    metric.value = tonumber(value) or 0
    if metric.value > metric.peak then metric.peak = metric.value end
    return metric.value
end

function Profiler.RecordRate(name, amount)
    local metric = Internal.GetMetric(name, "rate")
    if not metric then return nil end
    amount = tonumber(amount) or 1
    metric.intervalValue, metric.total = metric.intervalValue + amount, metric.total + amount
    return metric.total
end

function Profiler.RegisterSampler(id, callback, options)
    if not state or type(callback) ~= "function" then return false end
    options = options or {}
    local section = tostring(options.section or "performance")
    if not state.capture[section] then return false end
    state.samplers[tostring(id or callback)] = { callback = callback, section = section }
    return true
end

function Profiler.UnregisterSampler(id)
    if not state then return false end
    state.samplers[tostring(id or "")] = nil
    return true
end

function Profiler.RegisterSnapshotProvider(id, callback, options)
    if not state or type(callback) ~= "function" then return false end
    options = options or {}
    local section = tostring(options.section or "performance")
    if not state.capture[section] then return false end
    state.snapshotProviders[tostring(id or callback)] = {
        callback = callback, section = section,
        intervalMs = math.max(0, math.floor(tonumber(options.intervalMs) or 0)),
        lastAt = nil, lastValue = nil,
    }
    return true
end

function Profiler.UnregisterSnapshotProvider(id)
    if not state then return false end
    state.snapshotProviders[tostring(id or "")] = nil
    return true
end

function Profiler.RegisterStopHook(id, callback)
    if not state or type(callback) ~= "function" then return false end
    state.stopHooks[tostring(id or callback)] = callback
    return true
end

function Profiler.RegisterDeepStopHook(id, callback)
    if not state or type(callback) ~= "function" then return false end
    state.deepStopHooks[tostring(id or callback)] = callback
    return true
end
-- Inlined from PsychopatzProfiler_History.lua
do
local Profiler = PsychopatzCore and PsychopatzCore.Profiler
if not Profiler then return nil end
local Internal = Profiler.Internal

function Internal.NewRing(capacity)
    return { capacity = capacity, count = 0, next = 1, values = {} }
end

function Internal.RingPush(ring, value)
    ring.values[ring.next] = value
    ring.next = ring.next % ring.capacity + 1
    if ring.count < ring.capacity then ring.count = ring.count + 1 end
end

function Internal.RingGetAgo(ring, samplesAgo)
    if not ring or ring.count == 0 then return nil end
    samplesAgo = math.max(0, math.floor(tonumber(samplesAgo) or 0))
    if samplesAgo >= ring.count then return nil end
    local newest = (ring.next - 2) % ring.capacity + 1
    local index = (newest - samplesAgo - 1) % ring.capacity + 1
    return ring.values[index]
end

end
require "PsychopatzCore/Profiler/PsychopatzProfiler_Analysis"
require "PsychopatzCore/Profiler/PsychopatzProfiler_Snapshot"

Profiler.SplitName = Internal.SplitName
Profiler.NewRing = Internal.NewRing
Profiler.RingPush = Internal.RingPush
Profiler.RingGetAgo = Internal.RingGetAgo

return Profiler
