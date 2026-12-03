-- MPCluster-backed simulated benchmark harness for PsychopatzCore, DynamicTrading,
-- and ProjectHoomans. Measures deterministic cost drivers (Java-boundary calls,
-- Lua memory allocations/retention, MP wire packets/bytes, p50/p95/p99/max tick
-- percentiles, O(N) vs O(N^2) scaling ratios, and optional PsychopatzProfiler
-- timer summaries) alongside calibrated B42 tick estimates.
-- Kahlua2-safe Lua 5.1 (explicit comparators on all table.sort calls, no next()).

local MPCluster = require("tools.test_kernel.lua.mp_cluster")

local Bench = {}

local DEFAULT_WEIGHTS = {
    luaCpu = 8.0,
    javaCall = 0.015,
    allocKb = 0.008,
    wireKb = 0.05,
}

local function round(value, digits)
    local mult = 10 ^ (digits or 3)
    if value ~= value or value == math.huge or value == -math.huge then
        return 0
    end
    return math.floor(value * mult + 0.5) / mult
end

local function isArray(tbl)
    local n = #tbl
    local count = 0
    for k, _ in pairs(tbl) do
        if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == n
end

local function escapeJsonString(str)
    str = tostring(str)
    str = string.gsub(str, "\\", "\\\\")
    str = string.gsub(str, '"', '\\"')
    str = string.gsub(str, "\b", "\\b")
    str = string.gsub(str, "\f", "\\f")
    str = string.gsub(str, "\n", "\\n")
    str = string.gsub(str, "\r", "\\r")
    str = string.gsub(str, "\t", "\\t")
    return '"' .. str .. '"'
end

function Bench.EncodeJson(value)
    local vt = type(value)
    if vt == "nil" then
        return "null"
    elseif vt == "boolean" then
        return value and "true" or "false"
    elseif vt == "number" then
        if value ~= value or value == math.huge or value == -math.huge then
            return "0"
        end
        return tostring(value)
    elseif vt == "string" then
        return escapeJsonString(value)
    elseif vt ~= "table" then
        return escapeJsonString(tostring(value))
    end

    if isArray(value) then
        local parts = {}
        for i = 1, #value do
            parts[i] = Bench.EncodeJson(value[i])
        end
        return "[" .. table.concat(parts, ",") .. "]"
    end

    local keys = {}
    for k, _ in pairs(value) do
        keys[#keys + 1] = tostring(k)
    end
    table.sort(keys, function(a, b) return a < b end)
    local parts = {}
    for i = 1, #keys do
        local key = keys[i]
        local rawVal = value[key]
        if rawVal ~= nil then
            parts[#parts + 1] = escapeJsonString(key) .. ":" .. Bench.EncodeJson(rawVal)
        end
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function percentile(sorted, p)
    local n = #sorted
    if n == 0 then return 0 end
    local idx = math.ceil((p / 100) * n)
    if idx < 1 then idx = 1 end
    if idx > n then idx = n end
    return sorted[idx]
end

local function extractProfilerTop(serverEnv, limit)
    local profiler = serverEnv and serverEnv.PsychopatzCore and serverEnv.PsychopatzCore.Profiler
    if not profiler or type(profiler.GetState) ~= "function" then
        return nil
    end
    local state = profiler.GetState()
    if type(state) ~= "table" or type(state.metrics) ~= "table" then
        pcall(profiler.Stop)
        return nil
    end
    local rows = {}
    for _, m in pairs(state.metrics) do
        if type(m) == "table" and m.kind == "timer" and (tonumber(m.calls) or 0) > 0 then
            rows[#rows + 1] = {
                name = tostring(m.name),
                count = tonumber(m.calls) or 0,
                totalMs = round(tonumber(m.totalMs) or 0, 4),
            }
        end
    end
    pcall(profiler.Stop)
    table.sort(rows, function(a, b)
        if a.totalMs ~= b.totalMs then
            return a.totalMs > b.totalMs
        end
        return a.name < b.name
    end)
    local cap = math.min(#rows, limit or 10)
    local out = {}
    for i = 1, cap do
        out[i] = rows[i]
    end
    return out
end

local function startProfilerIfEnabled(serverEnv)
    local pc = serverEnv and serverEnv.PsychopatzCore
    local profiler = pc and pc.Profiler
    if not profiler or type(profiler.Start) ~= "function" then
        return false
    end
    if type(profiler.IsRunning) == "function" and profiler.IsRunning() then
        return true
    end
    local adapter = {
        nowMs = function() return os.clock() * 1000 end,
        addSampleCallback = function() end,
        removeSampleCallback = function() end,
        sourceType = function() return "bench_harness" end,
    }
    local ok = pcall(profiler.Start, "DETAILED", adapter, { snapshotEnabled = false })
    return ok == true
end

local function enforceBudgets(name, result, budgets)
    if type(budgets) ~= "table" then return end
    if budgets.maxJavaCallsPerTick ~= nil and result.javaCalls.perTick > budgets.maxJavaCallsPerTick then
        error(string.format(
            "[BENCH BUDGET FAIL] %s javaCalls.perTick=%.2f > max=%.2f",
            name, result.javaCalls.perTick, budgets.maxJavaCallsPerTick
        ), 2)
    end
    if budgets.maxWireBytesPerTick ~= nil and result.wire.bytesPerTick > budgets.maxWireBytesPerTick then
        error(string.format(
            "[BENCH BUDGET FAIL] %s wire.bytesPerTick=%.2f > max=%.2f",
            name, result.wire.bytesPerTick, budgets.maxWireBytesPerTick
        ), 2)
    end
    if budgets.maxAllocKbPerTick ~= nil and result.memory.allocKbPerTick > budgets.maxAllocKbPerTick then
        error(string.format(
            "[BENCH BUDGET FAIL] %s memory.allocKbPerTick=%.2f > max=%.2f",
            name, result.memory.allocKbPerTick, budgets.maxAllocKbPerTick
        ), 2)
    end
    if budgets.maxPacketBytes ~= nil and result.wire.maxPacketBytes > budgets.maxPacketBytes then
        error(string.format(
            "[BENCH BUDGET FAIL] %s wire.maxPacketBytes=%d > max=%d",
            name, result.wire.maxPacketBytes, budgets.maxPacketBytes
        ), 2)
    end
    if budgets.maxModDataPctOfBlock ~= nil and result.wire.maxModDataPctOfBlock > budgets.maxModDataPctOfBlock then
        error(string.format(
            "[BENCH BUDGET FAIL] %s wire.maxModDataPctOfBlock=%.2f%% > max=%.2f%%",
            name, result.wire.maxModDataPctOfBlock, budgets.maxModDataPctOfBlock
        ), 2)
    end
    if budgets.maxLeakKb ~= nil and result.memory.leakKb > budgets.maxLeakKb then
        error(string.format(
            "[BENCH BUDGET FAIL] %s memory.leakKb=%.2f > max=%.2f",
            name, result.memory.leakKb, budgets.maxLeakKb
        ), 2)
    end
end

function Bench.RunScenario(spec)
    spec = spec or {}
    local name = tostring(spec.name or "scenario")
    local cluster = MPCluster.New({
        profile = spec.profile or "MP_DEDICATED",
        defaultMod = spec.defaultMod,
        chunkStreaming = spec.chunkStreaming ~= false,
        chunkSize = spec.chunkSize or 10,
        chunkRadius = spec.chunkRadius or 2,
        interestRadius = spec.interestRadius or 60,
        latencyTicks = spec.latencyTicks or 0,
        instrument = true,
        kahluaSandbox = spec.kahluaSandbox ~= false,
        strictEvents = spec.strictEvents ~= false,
    })

    if type(spec.setup) == "function" then
        spec.setup(cluster)
    end

    local clientCount = tonumber(spec.clients) or 0
    for i = 1, clientCount do
        local layout = type(spec.clientLayout) == "function" and spec.clientLayout(i) or nil
        local clientOpts = layout or {
            username = "BenchClient" .. tostring(i),
            x = 1000 + i * 25,
            y = 1000 + (i % 4) * 25,
            z = 0,
        }
        local client = cluster:connectClient(clientOpts)
        if type(spec.onClientConnected) == "function" then
            spec.onClientConnected(cluster, client, i)
        end
    end

    local warmupTicks = tonumber(spec.warmupTicks)
    if warmupTicks == nil then warmupTicks = 10 end
    for i = 1, warmupTicks do
        if type(spec.onTick) == "function" then
            spec.onTick(cluster, -i)
        end
        cluster:step(1)
    end

    collectgarbage("collect")
    cluster:resetMetrics()
    local startKb = collectgarbage("count")
    local peakKb = startKb
    local totalAllocKb = 0

    local profilerStarted = false
    if spec.enableProfiler == true then
        profilerStarted = startProfilerIfEnabled(cluster.server.env)
    end

    local ticks = math.max(1, tonumber(spec.ticks) or 120)
    local minuteEvery = tonumber(spec.minuteEvery) or 60
    local tenMinuteEvery = tonumber(spec.tenMinuteEvery) or 120
    local hourEvery = tonumber(spec.hourEvery) or 120

    local tickTimes = {}
    local totalCpuMs = 0

    for t = 1, ticks do
        local kbBefore = collectgarbage("count")
        local t0 = os.clock()
        if type(spec.onTick) == "function" then
            spec.onTick(cluster, t)
        end
        cluster:step(1)
        if minuteEvery > 0 and t % minuteEvery == 0 then
            cluster.server:fireEvent("EveryOneMinute")
        end
        if tenMinuteEvery > 0 and t % tenMinuteEvery == 0 then
            cluster.server:fireEvent("EveryTenMinutes")
        end
        if hourEvery > 0 and t % hourEvery == 0 then
            cluster.server:fireEvent("EveryHours")
        end
        local tickMs = (os.clock() - t0) * 1000
        local kbAfter = collectgarbage("count")
        if kbAfter > peakKb then peakKb = kbAfter end
        local allocDelta = kbAfter - kbBefore
        if allocDelta > 0 then totalAllocKb = totalAllocKb + allocDelta end
        tickTimes[t] = tickMs
        totalCpuMs = totalCpuMs + tickMs
    end

    local profilerTop
    if profilerStarted then
        profilerTop = extractProfilerTop(cluster.server.env, 10)
    end

    local custom
    if type(spec.onTeardown) == "function" then
        custom = spec.onTeardown(cluster)
    end

    local snap = cluster:getMetricsSnapshot()
    cluster:teardown()
    collectgarbage("collect")
    local endKb = collectgarbage("count")
    local leakKb = math.max(0, endKb - startKb)

    local sortedTimes = {}
    for i = 1, #tickTimes do sortedTimes[i] = tickTimes[i] end
    table.sort(sortedTimes, function(a, b) return a < b end)

    local meanMs = totalCpuMs / ticks
    local p95Ms = percentile(sortedTimes, 95)
    local javaPerTick = snap.javaCalls.total / ticks
    local allocPerTick = totalAllocKb / ticks
    local wireBytesPerTick = snap.wire.bytes / ticks
    local wirePacketsPerTick = snap.wire.packets / ticks

    local w = type(spec.b42Weights) == "table" and spec.b42Weights or DEFAULT_WEIGHTS
    local estB42 = meanMs * (tonumber(w.luaCpu) or DEFAULT_WEIGHTS.luaCpu)
        + javaPerTick * (tonumber(w.javaCall) or DEFAULT_WEIGHTS.javaCall)
        + allocPerTick * (tonumber(w.allocKb) or DEFAULT_WEIGHTS.allocKb)
        + (wireBytesPerTick / 1024) * (tonumber(w.wireKb) or DEFAULT_WEIGHTS.wireKb)

    local result = {
        name = name,
        profile = spec.profile or "MP_DEDICATED",
        ticks = ticks,
        clients = clientCount,
        cpu = {
            totalMs = round(totalCpuMs, 3),
            meanMs = round(meanMs, 4),
            p50Ms = round(percentile(sortedTimes, 50), 4),
            p95Ms = round(p95Ms, 4),
            p99Ms = round(percentile(sortedTimes, 99), 4),
            maxMs = round(sortedTimes[#sortedTimes] or 0, 4),
        },
        memory = {
            startKb = round(startKb, 2),
            endKb = round(endKb, 2),
            peakKb = round(peakKb, 2),
            leakKb = round(leakKb, 2),
            allocKbPerTick = round(allocPerTick, 3),
        },
        javaCalls = {
            total = snap.javaCalls.total,
            perTick = round(javaPerTick, 3),
            breakdown = snap.javaCalls,
        },
        wire = {
            packets = snap.wire.packets,
            packetsPerTick = round(wirePacketsPerTick, 3),
            bytes = snap.wire.bytes,
            bytesPerTick = round(wireBytesPerTick, 2),
            maxPacketBytes = snap.wire.maxPacketBytes,
            modDataBytes = snap.wire.modDataBytes,
            maxModDataBytes = snap.wire.maxModDataBytes,
            maxModDataPctOfBlock = round(snap.maxModDataPctOfBlock, 3),
            byDirection = snap.wire.byDirection,
        },
        estimatedB42TickMs = round(estB42, 4),
    }
    if profilerTop and #profilerTop > 0 then
        result.profilerTop = profilerTop
    end
    if custom ~= nil then
        result.custom = custom
    end

    enforceBudgets(name, result, spec.budgets)
    return result
end

function Bench.RunScaling(spec)
    spec = spec or {}
    local name = tostring(spec.name or "scaling")
    local scales = spec.scales or {}
    local runs = {}
    for i = 1, #scales do
        local scaleEntry = scales[i]
        local scenarioSpec = type(spec.makeSpec) == "function" and spec.makeSpec(scaleEntry, i) or {}
        if type(spec.base) == "table" then
            for k, v in pairs(spec.base) do
                if scenarioSpec[k] == nil then
                    scenarioSpec[k] = v
                end
            end
        end
        scenarioSpec.name = scenarioSpec.name or (name .. "_" .. tostring(scaleEntry.count or i))
        local run = Bench.RunScenario(scenarioSpec)
        run.scaleCount = tonumber(scaleEntry.count) or i
        runs[#runs + 1] = run
    end

    local first = runs[1]
    local last = runs[#runs]
    local scaleFactor = 1
    local javaRatio = 1
    local wireRatio = 1
    local allocRatio = 1
    local cpuRatio = 1
    if first and last and (first.scaleCount or 1) > 0 then
        scaleFactor = (last.scaleCount or 1) / (first.scaleCount or 1)
        javaRatio = first.javaCalls.perTick > 0 and (last.javaCalls.perTick / first.javaCalls.perTick) or 1
        wireRatio = first.wire.bytesPerTick > 0 and (last.wire.bytesPerTick / first.wire.bytesPerTick) or 1
        allocRatio = first.memory.allocKbPerTick > 0 and (last.memory.allocKbPerTick / first.memory.allocKbPerTick) or 1
        cpuRatio = first.cpu.meanMs > 0 and (last.cpu.meanMs / first.cpu.meanMs) or 1
    end

    if spec.maxLinearityFactor ~= nil and first and first.javaCalls.perTick > 0 then
        local ceiling = scaleFactor * tonumber(spec.maxLinearityFactor)
        if javaRatio > ceiling then
            error(string.format(
                "[BENCH SCALING FAIL] %s javaCallsRatio=%.2fx > limit=%.2fx (scaleFactor=%.2fx)",
                name, javaRatio, ceiling, scaleFactor
            ), 2)
        end
    end

    return {
        name = name,
        runs = runs,
        scaling = {
            scaleFactor = round(scaleFactor, 3),
            javaCallsRatio = round(javaRatio, 3),
            wireBytesRatio = round(wireRatio, 3),
            allocRatio = round(allocRatio, 3),
            cpuRatio = round(cpuRatio, 3),
        },
    }
end

function Bench.EmitReport(suiteName, scenarios, scaling)
    local scenarioList = scenarios or {}
    for i = 1, #scenarioList do
        local s = scenarioList[i]
        print(string.format(
            "[BENCH] %s | java=%.2f/t | alloc=%.2fKB/t | wire=%.1fB/t | p95=%.3fms | estB42=%.3fms",
            tostring(s.name),
            tonumber(s.javaCalls and s.javaCalls.perTick) or 0,
            tonumber(s.memory and s.memory.allocKbPerTick) or 0,
            tonumber(s.wire and s.wire.bytesPerTick) or 0,
            tonumber(s.cpu and s.cpu.p95Ms) or 0,
            tonumber(s.estimatedB42TickMs) or 0
        ))
    end
    local scalingList = type(scaling) == "table" and scaling or {}
    for i = 1, #scalingList do
        local sc = scalingList[i]
        if type(sc) == "table" and type(sc.scaling) == "table" then
            print(string.format(
                "[BENCH SCALE] %s | factor=%.2fx | java=%.2fx | wire=%.2fx | alloc=%.2fx",
                tostring(sc.name),
                tonumber(sc.scaling.scaleFactor) or 1,
                tonumber(sc.scaling.javaCallsRatio) or 1,
                tonumber(sc.scaling.wireBytesRatio) or 1,
                tonumber(sc.scaling.allocRatio) or 1
            ))
        end
    end
    print("@@BENCH_JSON@@" .. Bench.EncodeJson({
        suite = tostring(suiteName or "bench"),
        scenarios = scenarioList,
        scaling = scalingList,
    }))
end

return Bench
