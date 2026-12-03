-- Multi-peer MP Cluster integration suite for PsychopatzCore RuntimeRole, WorldReadiness,
-- PC_Players, PC_TickBus, PC_Transport, and GlobalModData across SP / Listen-Host / Dedicated MP.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")
local MPCluster = require("tools.test_kernel.lua.mp_cluster")
local BootMatrix = require("tools.test_kernel.lua.boot_matrix")

local function loadCoreRuntime(peer)
    peer:require("PsychopatzCore/Collections/PC_Util")
    peer:require("PsychopatzCore/Events/PC_TickBus")
    peer:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    peer:require("PsychopatzCore/Runtime/PC_Players")
    peer:require("PsychopatzCore/Runtime/PC_WorldReadiness")
    peer:require("PsychopatzCore/Runtime/PC_Transport")
end

T.suite("mp_cluster.mp_cluster_transport_readiness", function()
    T.test("dedicated_mp_0_player_boot_delayed_join_and_targeted_transport", function()
        local cluster = MPCluster.New({ profile = "MP_DEDICATED" })
        loadCoreRuntime(cluster.server)

        cluster.server:exec(function()
            local readiness = PsychopatzCore.WorldReadiness
            local transport = PsychopatzCore.Transport
            _G.ReadinessTransitions = {}
            readiness.OnPersistenceLoaded("cluster.persist", function(ctx)
                _G.ReadinessTransitions[#_G.ReadinessTransitions + 1] = ctx.stage
            end)
            readiness.OnSimulationReady("cluster.active", function(ctx)
                _G.ReadinessTransitions[#_G.ReadinessTransitions + 1] = ctx.stage
            end)
            transport.RegisterServerHandler("ClusterTest", "Ping", function(player, payload)
                _G.ServerPings = _G.ServerPings or {}
                _G.ServerPings[#_G.ServerPings + 1] = {
                    who = player and player:getUsername() or "nil",
                    seq = payload and payload.seq,
                }
                transport.SendToClient(player, "ClusterTest", "Pong", {
                    seq = payload and payload.seq,
                    owner = player and player:getUsername(),
                })
            end)
        end)

        cluster:boot({ idleTicks = 5 })
        T.equal(
            cluster.server:exec(function() return PsychopatzCore.WorldReadiness.GetStage() end),
            "PERSISTENCE_LOADED",
            "0-player dedicated server holds at PERSISTENCE_LOADED until a player anchors the world"
        )

        local c1 = cluster:connectClient({ username = "Alice", x = 1200, y = 1400 })
        local c2 = cluster:connectClient({ username = "Bob", x = 1500, y = 1600 })
        loadCoreRuntime(c1)
        loadCoreRuntime(c2)

        c1:exec(function()
            _G.ClientPongs = {}
            PsychopatzCore.Transport.RegisterClientHandler("ClusterTest", "Pong", function(payload)
                _G.ClientPongs[#_G.ClientPongs + 1] = payload
            end)
            PsychopatzCore.Transport.SendToAuthority("ClusterTest", "Ping", { seq = 1 })
        end)
        c2:exec(function()
            _G.ClientPongs = {}
            PsychopatzCore.Transport.RegisterClientHandler("ClusterTest", "Pong", function(payload)
                _G.ClientPongs[#_G.ClientPongs + 1] = payload
            end)
        end)

        cluster:flush()
        T.equal(
            cluster.server:exec(function() return PsychopatzCore.WorldReadiness.IsSimulationActive() end),
            true,
            "OnClientCommand anchors dedicated server and activates SIMULATION_ACTIVE"
        )
        T.equal(c1:exec(function() return #_G.ClientPongs end), 1)
        T.equal(c1:exec(function() return _G.ClientPongs[1].owner end), "Alice")
        T.equal(c2:exec(function() return #_G.ClientPongs end), 0, "targeted reply must not reach Bob")

        -- Server broadcast reaches both connected clients
        cluster.server:exec(function()
            PsychopatzCore.Transport.BroadcastToPlayers(nil, "ClusterTest", "Pong", { broadcast = true, seq = 99 })
        end)
        cluster:flush()
        T.equal(c1:exec(function() return #_G.ClientPongs end), 2)
        T.equal(c2:exec(function() return #_G.ClientPongs end), 1)
        T.equal(c2:exec(function() return _G.ClientPongs[1].seq end), 99)

        -- Packet drop + GlobalModData reconnect recovery
        cluster.server:exec(function()
            local cat = ModData.getOrCreate("ClusterState")
            cat.rev = 7
            ModData.transmit("ClusterState")
        end)
        cluster:dropNext("c2s", "ClusterTest", "Ping", 1)
        c1:exec(function()
            PsychopatzCore.Transport.SendToAuthority("ClusterTest", "Ping", { seq = 2 })
        end)
        cluster:flush()
        T.equal(cluster.stats.dropped, 1)
        T.equal(cluster.server:exec(function() return #_G.ServerPings end), 1, "dropped Ping was not delivered")

        cluster:disconnectClient(c1.onlineID)
        local c1Re = cluster:reconnectClient(c1.onlineID, { x = 1200, y = 1400 })
        loadCoreRuntime(c1Re)
        c1Re:exec(function()
            _G.ModDataEvents = 0
            Events.OnReceiveGlobalModData.Add(function(tag)
                if tag == "ClusterState" then _G.ModDataEvents = _G.ModDataEvents + 1 end
            end)
            ModData.request("ClusterState")
        end)
        cluster:flush()
        T.equal(c1Re:exec(function() return _G.ModDataEvents end), 1)
        T.equal(c1Re:exec(function() return ModData.get("ClusterState").rev end), 7)
        cluster:teardown()
    end)

    T.test("sp_and_listen_host_readiness_and_loopback_parity", function()
        for _, profileName in ipairs({ "SP", "LISTEN_HOST" }) do
            local cluster = MPCluster.New({ profile = profileName })
            loadCoreRuntime(cluster.server)
            cluster.server:exec(function()
                _G.LoopbackReplies = {}
                PsychopatzCore.Transport.RegisterServerHandler("Parity", "Echo", function(player, payload)
                    PsychopatzCore.Transport.SendToClient(player, "Parity", "EchoAck", {
                        seq = payload and payload.seq,
                        who = player and player:getUsername(),
                    })
                end)
                PsychopatzCore.Transport.RegisterClientHandler("Parity", "EchoAck", function(payload)
                    _G.LoopbackReplies[#_G.LoopbackReplies + 1] = payload
                end)
            end)
            cluster:boot({ idleTicks = 1 })
            cluster.server:exec(function()
                PsychopatzCore.Transport.SendToAuthority("Parity", "Echo", { seq = 5 })
            end)
            cluster:step(2)
            T.equal(
                cluster.server:exec(function() return PsychopatzCore.WorldReadiness.IsSimulationActive() end),
                true,
                profileName .. " reaches SIMULATION_ACTIVE"
            )
            T.equal(
                cluster.server:exec(function() return #_G.LoopbackReplies end),
                1,
                profileName .. " local host receives loopback EchoAck"
            )
            T.equal(cluster.server:exec(function() return _G.LoopbackReplies[1].seq end), 5)

            if profileName == "LISTEN_HOST" then
                local remote = cluster:connectClient({ username = "RemoteGuest", x = 10020, y = 10020 })
                loadCoreRuntime(remote)
                remote:exec(function()
                    _G.RemoteReplies = {}
                    PsychopatzCore.Transport.RegisterClientHandler("Parity", "EchoAck", function(payload)
                        _G.RemoteReplies[#_G.RemoteReplies + 1] = payload
                    end)
                    PsychopatzCore.Transport.SendToAuthority("Parity", "Echo", { seq = 8 })
                end)
                cluster:flush()
                T.equal(remote:exec(function() return #_G.RemoteReplies end), 1)
                T.equal(remote:exec(function() return _G.RemoteReplies[1].who end), "RemoteGuest")
                T.equal(cluster.server:exec(function() return #_G.LoopbackReplies end), 1)
            end
            cluster:teardown()
        end
    end)

    T.test("pure_mp_client_loading_core_server_files_attaches_zero_server_hooks", function()
        local cluster = MPCluster.New({ profile = "MP_DEDICATED" })
        cluster:boot({ idleTicks = 1 })
        local c1 = cluster:connectClient({ username = "PureClient", x = 100, y = 100 })
        loadCoreRuntime(c1)

        local beforeCmd = c1.events.OnClientCommand.Count()
        c1:require("PsychopatzCore/Debug/PsychopatzDebugServer")
        c1:require("PsychopatzCore/World/PsychopatzTeleportServer")
        c1:require("PsychopatzCore/Actors/PsychopatzActorProjectionServer")
        c1:require("PsychopatzCore/Economy/PsychopatzMoneyBundlerServer")
        c1:require("PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiscoveryServer")
        local profilerServer = c1:require("PsychopatzCore/Profiler/PsychopatzProfilerServer")
        T.equal(profilerServer.Start(), false, "ProfilerServer.Start must refuse on pure MP client")
        T.equal(
            c1.events.OnClientCommand.Count(),
            beforeCmd,
            "pure MP client must attach zero OnClientCommand hooks when loading Core server modules"
        )
        cluster:teardown()
    end)

    T.test("boot_matrix_cold_reload_and_seeded_chaos_stability", function()
        T.truthy(BootMatrix.VerifyServerClientIsolation({
            profile = "MP_DEDICATED",
            modName = "PsychopatzCore",
            preludeModules = {
                "PsychopatzCore/00_PsychopatzCore_Init",
                "PsychopatzCore/Runtime/PC_RuntimeRole",
                "PsychopatzCore/Runtime/PC_Players",
                "PsychopatzCore/Runtime/PC_WorldReadiness",
                "PsychopatzCore/Runtime/PC_Transport",
            },
            serverFiles = {
                "PsychopatzCore/Debug/PsychopatzDebugServer.lua",
                "PsychopatzCore/World/PsychopatzTeleportServer.lua",
                "PsychopatzCore/Actors/PsychopatzActorProjectionServer.lua",
                "PsychopatzCore/Economy/PsychopatzMoneyBundlerServer.lua",
            },
        }))

        local cluster = MPCluster.New({ profile = "MP_DEDICATED" })
        loadCoreRuntime(cluster.server)
        cluster:boot({ idleTicks = 1 })
        local c1 = cluster:connectClient({ username = "ChaosAlice", x = 1000, y = 1000 })
        loadCoreRuntime(c1)

        cluster.server:exec(function()
            local md = ModData.getOrCreate("CoreReloadCheck")
            md.seq = 12
        end)
        local reconnected = cluster:saveAndReload(function(srv)
            loadCoreRuntime(srv)
        end, function(cli)
            loadCoreRuntime(cli)
        end)
        T.equal(#reconnected, 1)
        T.equal(cluster.server:exec(function() return ModData.get("CoreReloadCheck").seq end), 12)

        cluster.server:exec(function()
            PsychopatzCore.Transport.RegisterServerHandler("Chaos", "Beat", function(player, payload)
                PsychopatzCore.Transport.SendToClient(player, "Chaos", "BeatAck", { n = payload.n })
            end)
        end)
        reconnected[1]:exec(function()
            _G.BeatAcks = 0
            PsychopatzCore.Transport.RegisterClientHandler("Chaos", "BeatAck", function()
                _G.BeatAcks = _G.BeatAcks + 1
            end)
        end)
        cluster:runChaos({
            seed = 2026,
            ticks = 20,
            maxLatency = 2,
            onTick = function(cl, tick, rng)
                if rng.chance(40) then
                    cl.clients[1]:exec(function()
                        PsychopatzCore.Transport.SendToAuthority("Chaos", "Beat", { n = 1 })
                    end)
                end
            end,
            assertInvariants = function(cl)
                T.truthy(cl.server ~= nil)
            end,
        })
        T.truthy(reconnected[1]:exec(function() return _G.BeatAcks end) > 0)
        cluster:teardown()
    end)
end)

T.finish("mp_cluster.mp_cluster_transport_readiness")
