-- Tier 3 MPCluster-backed full-stack benchmark for PsychopatzCore:
-- 1) core_mp16_survivorworld_soak: 16 moving clients on MP_DEDICATED with chunk streaming,
--    SurvivorWorld bootstrap & projection publish, TickBus ticks, and PsychopatzProfiler.
-- 2) core_mp_client_scaling: 1 -> 4 -> 16 clients scaling check.
local Bench = require("tools.test_kernel.lua.bench_harness")

local CORE_MODS = {
    "PsychopatzCore/00_PsychopatzCore_Init",
    "PsychopatzCore/Runtime/PC_RuntimeRole",
    "PsychopatzCore/Runtime/PC_Players",
    "PsychopatzCore/Runtime/PC_WorldReadiness",
    "PsychopatzCore/Runtime/PC_Transport",
    "PsychopatzCore/Events/PC_TickBus",
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld",
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer",
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldProjectionServer",
}

local function loadServerCore(cluster, enableProfiler)
    for _, m in ipairs(CORE_MODS) do
        cluster.server:require(m)
    end
    if enableProfiler then
        cluster.server:exec(function()
            PsychopatzCore.ProfilerBootstrap = PsychopatzCore.ProfilerBootstrap or {
                IsEnabled = function() return true end,
            }
            PsychopatzCore.ProfilerBootstrap.IsEnabled = function() return true end
        end)
        cluster.server:require("PsychopatzCore/Profiler/PsychopatzProfiler")
    end
    cluster:boot({ idleTicks = 0 })
    cluster.server:exec(function()
        PsychopatzCore.SurvivorWorldBootstrapServer.EnsureRuntime({
            anchor = { x = 1000, y = 1000, z = 0 },
            createdAt = 12,
        })
    end)
end

local function loadClientCore(client)
    client:require("PsychopatzCore/00_PsychopatzCore_Init")
    client:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    client:require("PsychopatzCore/Runtime/PC_Transport")
    client:require("PsychopatzCore/Actors/PsychopatzActorProjectionClient")
end

local soak = Bench.RunScenario({
    name = "core_mp16_survivorworld_soak",
    profile = "MP_DEDICATED",
    defaultMod = "PsychopatzCore",
    clients = 16,
    chunkStreaming = true,
    chunkSize = 10,
    chunkRadius = 2,
    interestRadius = 60,
    warmupTicks = 10,
    ticks = 120,
    minuteEvery = 60,
    tenMinuteEvery = 120,
    hourEvery = 120,
    enableProfiler = true,
    clientLayout = function(i)
        return {
            username = "CoreBench_" .. tostring(i),
            x = 1000 + (i - 1) * 35,
            y = 1000 + ((i - 1) % 4) * 35,
            z = 0,
        }
    end,
    setup = function(cluster)
        loadServerCore(cluster, true)
    end,
    onClientConnected = function(_, client)
        loadClientCore(client)
    end,
    onTick = function(cluster, tick)
        if tick > 0 and tick % 10 == 0 then
            for i = 1, #cluster.clients do
                local cli = cluster.clients[i]
                local sp = cluster.serverPlayersByID[cli.onlineID]
                local nx = 1000 + ((i - 1) * 35) + (tick % 40)
                local ny = 1000 + (((i - 1) % 4) * 35) + (tick % 20)
                cli.players[1]:setX(nx)
                cli.players[1]:setY(ny)
                if sp then
                    sp:setX(nx)
                    sp:setY(ny)
                end
            end
        end
        if tick > 0 and tick % 30 == 0 then
            cluster.server:exec(function()
                PsychopatzCore.SurvivorWorldProjectionServer.Publish()
            end)
        end
    end,
    budgets = {
        maxModDataPctOfBlock = 50.0,
        maxPacketBytes = 262144,
    },
})

local clientScaling = Bench.RunScaling({
    name = "core_mp_client_scaling",
    scales = { { count = 1 }, { count = 4 }, { count = 16 } },
    maxLinearityFactor = 2.0,
    base = {
        profile = "MP_DEDICATED",
        defaultMod = "PsychopatzCore",
        chunkStreaming = true,
        warmupTicks = 5,
        ticks = 40,
        setup = function(cluster)
            loadServerCore(cluster, false)
        end,
        onClientConnected = function(_, client)
            loadClientCore(client)
        end,
    },
    makeSpec = function(sc)
        return {
            clients = sc.count,
            onTick = function(cluster, tick)
                cluster.server:exec(function()
                    local _ = getOnlinePlayers()
                end)
                if tick > 0 and tick % 10 == 0 then
                    cluster.server:exec(function()
                        PsychopatzCore.SurvivorWorldProjectionServer.Publish()
                    end)
                end
            end,
        }
    end,
})

local scenarios = { soak }
for _, run in ipairs(clientScaling.runs) do
    scenarios[#scenarios + 1] = run
end

Bench.EmitReport("mp_cluster_core_soak", scenarios, {
    {
        name = clientScaling.name,
        scaling = clientScaling.scaling,
    },
})
