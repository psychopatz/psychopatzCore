local Profiler = PsychopatzCore and PsychopatzCore.Profiler
if not Profiler then return nil end
local Internal = Profiler.Internal

function Profiler.BuildSnapshot()
    local state = Internal.GetState()
    if not state then return nil end
    local snapshot = {
        profilerVersion = Profiler.VERSION, timestamp = Internal.NowMs(), mode = state.mode,
        source = { type = state.sourceType }, namespaces = {}, warnings = {},
        runtime = {
            id = state.runtime.id,
            configFingerprint = state.runtime.configFingerprint,
            capture = state.runtime.capture or state.capture,
            instrumentation = {
                performanceDepth = state.performanceDepth or Profiler.DEPTH_OFF,
                deepInstrumented = state.performanceDepth == Profiler.DEPTH_DEEP,
                deepDurationMs = state.deepDurationMs,
                deepExpiresAtMs = state.deepExpiresAtMs,
                deepExpired = state.deepExpired == true,
                timingLabel = state.performanceDepth == Profiler.DEPTH_DEEP
                    and "deep_instrumented_diagnostic_only"
                    or (state.capture.performance and "coarse_sampled" or "no_performance_timers"),
            },
        },
    }
    for name, metadata in pairs(state.namespaces) do
        snapshot.namespaces[name] = {
            displayName = metadata.displayName, timers = {}, counters = {}, gauges = {}, rates = {},
        }
    end
    for index = 1, #state.metricOrder do
        local metric = state.metrics[state.metricOrder[index]]
        local namespace = snapshot.namespaces[metric.namespace]
        if not namespace then
            namespace = { displayName = metric.namespace, timers = {}, counters = {}, gauges = {}, rates = {} }
            snapshot.namespaces[metric.namespace] = namespace
        end
        if metric.kind == "timer" then
            namespace.timers[metric.path] = {
                calls = metric.calls, callsPerSec = metric.callsPerSec,
                lastMs = metric.lastMs, averageMs = metric.averageMs,
                movingAverageMs = metric.movingAverageMs, peakMs = metric.peakMs,
                totalMs = metric.totalMs, msPerSec = metric.msPerSec, spikeCount = metric.spikeCount,
                lastSelfMs = metric.lastSelfMs, averageSelfMs = metric.averageSelfMs,
                movingAverageSelfMs = metric.movingAverageSelfMs, selfPeakMs = metric.selfPeakMs,
                selfTotalMs = metric.selfTotalMs, selfMsPerSec = metric.selfMsPerSec,
            }
        elseif metric.kind == "rate" then
            namespace.rates[metric.path] = { perSec = metric.perSec, total = metric.total, peak = metric.peak }
        else
            namespace[metric.kind .. "s"][metric.path] = { value = metric.value, peak = metric.peak }
        end
    end
    for index = 1, #state.warnings do
        local warning = state.warnings[index]
        snapshot.warnings[index] = {
            message = warning.message, metric = warning.metric, value = warning.value, count = warning.count,
        }
    end
    local now = Internal.NowMs()
    for id, provider in pairs(state.snapshotProviders or {}) do
        if provider.lastAt == nil or provider.intervalMs == 0
            or now - provider.lastAt >= provider.intervalMs
        then
            local ok, value = pcall(provider.callback)
            provider.lastAt = now
            if ok and type(value) == "table" then provider.lastValue = value end
        end
        if type(provider.lastValue) == "table" then
            snapshot.diagnostics = snapshot.diagnostics or {}
            snapshot.diagnostics[id] = provider.lastValue
        end
    end
    return snapshot
end

local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

function Profiler.EncodeSnapshot(snapshot)
    return Json.Encode(snapshot)
end

function Profiler.ExportSnapshot()
    local state = Internal.GetState()
    if not state or not state.adapter.writeSnapshot then return false end
    return state.adapter.writeSnapshot(Profiler.EncodeSnapshot(Profiler.BuildSnapshot())) ~= false
end

return Profiler
