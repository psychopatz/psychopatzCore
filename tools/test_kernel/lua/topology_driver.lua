-- Unified SP / Listen-Host / Dedicated MP / DT Standalone / DT Expanded boot driver.

local Kernel = require("tools.test_kernel.lua.kernel")
local Fakes = require("tools.test_kernel.lua.pz_boundary_fakes")

local Topology = {}

local PROFILES = {
    SP = {
        isServer = false,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = true,
        activatedMods = { "PsychopatzCore", "ProjectHoomans" },
    },
    LISTEN_HOST = {
        isServer = true,
        isClient = false,
        isCoopHost = true,
        hasLocalPlayer = true,
        activatedMods = { "PsychopatzCore", "ProjectHoomans" },
    },
    MP_DEDICATED = {
        isServer = true,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = false,
        activatedMods = { "PsychopatzCore", "ProjectHoomans" },
    },
    MP_CLIENT = {
        isServer = false,
        isClient = true,
        isCoopHost = false,
        hasLocalPlayer = true,
        activatedMods = { "PsychopatzCore", "ProjectHoomans" },
    },
    DT_STANDALONE = {
        isServer = false,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = true,
        activatedMods = { "PsychopatzCore", "DTCommon", "DTAbstract" },
        forbidPNC = true,
    },
    DT_STANDALONE_MP = {
        isServer = true,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = false,
        activatedMods = { "PsychopatzCore", "DTCommon", "DTAbstract" },
        forbidPNC = true,
    },
    DT_EXPANDED = {
        isServer = false,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = true,
        activatedMods = { "PsychopatzCore", "ProjectHoomans", "DTCommon", "DTHoomans" },
    },
    DT_EXPANDED_MP = {
        isServer = true,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = false,
        activatedMods = { "PsychopatzCore", "ProjectHoomans", "DTCommon", "DTHoomans" },
    },
}

function Topology.ListProfiles()
    local names = {}
    for k in pairs(PROFILES) do
        names[#names + 1] = k
    end
    table.sort(names, function(a, b) return a < b end)
    return names
end

function Topology.SerializePacket(value, path, seen)
    path = path or "args"
    local vt = type(value)
    if vt == "nil" or vt == "boolean" or vt == "number" or vt == "string" then
        return value
    end
    if vt ~= "table" then
        error("MP wire serialization rejected " .. vt .. " at " .. tostring(path), 2)
    end
    if getmetatable(value) ~= nil then
        error("MP wire serialization rejected metatable at " .. tostring(path), 2)
    end
    seen = seen or {}
    if seen[value] then
        error("MP wire serialization rejected circular reference at " .. tostring(path), 2)
    end
    seen[value] = true
    local copy = {}
    for k, v in pairs(value) do
        local kt = type(k)
        if kt ~= "string" and kt ~= "number" then
            error("MP wire serialization rejected " .. kt .. " key at " .. tostring(path), 2)
        end
        copy[k] = Topology.SerializePacket(v, tostring(path) .. "." .. tostring(k), seen)
    end
    seen[value] = nil
    return copy
end

function Topology.Boot(profileName, opts)
    opts = opts or {}
    local spec = PROFILES[profileName]
    if not spec then
        error("unknown Topology profile: " .. tostring(profileName), 2)
    end

    if opts.reset ~= false then
        Kernel.Reset()
    end

    local players = opts.players
    if not players then
        if spec.hasLocalPlayer then
            players = { Fakes.NewPlayer({ username = "LocalSurvivor", onlineID = 0 }) }
        else
            players = {}
        end
    end

    local env = Fakes.Install({
        isServer = opts.isServer ~= nil and opts.isServer or spec.isServer,
        isClient = opts.isClient ~= nil and opts.isClient or spec.isClient,
        isCoopHost = opts.isCoopHost ~= nil and opts.isCoopHost or spec.isCoopHost,
        players = players,
        activatedMods = opts.activatedMods or spec.activatedMods,
        gameTime = opts.gameTime,
        sandboxVars = opts.sandboxVars,
    })

    if spec.forbidPNC then
        _G.PNC = nil
        Kernel.AddPackagePaths({ "PsychopatzCore", "DTCommon", "DTAbstract" })
    else
        Kernel.AddPackagePaths()
    end

    local strictWire = opts.strictWire ~= false
    local isServerProfile = opts.isServer ~= nil and opts.isServer or spec.isServer
    if strictWire then
        local rawSendServer = _G.sendServerCommand
        _G.sendServerCommand = function(a, b, c, d)
            if type(a) == "string" then
                return rawSendServer(a, b, Topology.SerializePacket(c, "serverCommand.args"))
            end
            return rawSendServer(a, b, c, Topology.SerializePacket(d, "serverCommand.args"))
        end
        local rawSendClient = _G.sendClientCommand
        _G.sendClientCommand = function(a, b, c, d)
            if type(a) == "string" then
                return rawSendClient(a, b, Topology.SerializePacket(c, "clientCommand.args"))
            end
            return rawSendClient(a, b, c, Topology.SerializePacket(d, "clientCommand.args"))
        end
    end
    local world = {
        profile = profileName,
        fakes = env,
        events = env.events,
        modData = env.modData,
        serverCommands = env.serverCommands,
        clientCommands = env.clientCommands,
        advanceHours = function(dh)
            env.gameTime._advanceHours(dh)
        end,
        fireEvent = function(eventName, ...)
            env.events[eventName].Fire(...)
        end,
        connectRemotePlayer = function(playerOpts)
            local player = Fakes.NewPlayer(playerOpts)
            env.players[#env.players + 1] = player
            return player
        end,
        simulateBoot = function(bootOpts)
            bootOpts = bootOpts or {}
            if isServerProfile and not spec.hasLocalPlayer then
                assert(getOnlinePlayers():size() == 0, "MP dedicated boot must start with 0 online players")
                assert(getSpecificPlayer(0) == nil, "MP dedicated boot must have getSpecificPlayer(0) == nil")
                env.events.OnServerStarted.Fire()
                local idleTicks = tonumber(bootOpts.idleTicks) or 0
                for tick = 1, idleTicks do
                    env.events.OnTick.Fire(tick)
                end
            else
                local player = env.players[1]
                if player then
                    env.events.OnCreatePlayer.Fire(0, player)
                end
                env.events.OnGameStart.Fire()
            end
        end,
        emitWorldAlarm = function(x, y, z, radius)
            local ax, ay, az = x or 0, y or 0, z or 0
            if not isServerProfile then
                env.events.OnWorldSound.Fire(ax, ay, az, radius or 100, 100, Fakes.NewAlarm({ x = ax, y = ay, z = az }))
            else
                env.events.OnAmbientSound.Fire("burglar2", ax, ay)
            end
        end,
        deliverServerCommands = function()
            local delivered = 0
            while #env.serverCommands > 0 do
                local pkt = table.remove(env.serverCommands, 1)
                local args = strictWire and Topology.SerializePacket(pkt.args, "serverCommand.args") or pkt.args
                env.events.OnServerCommand.Fire(pkt.module, pkt.command, args)
                delivered = delivered + 1
            end
            return delivered
        end,
        deliverClientCommands = function()
            local delivered = 0
            while #env.clientCommands > 0 do
                local pkt = table.remove(env.clientCommands, 1)
                local args = strictWire and Topology.SerializePacket(pkt.args, "clientCommand.args") or pkt.args
                env.events.OnClientCommand.Fire(pkt.module, pkt.command, pkt.player or players[1], args)
                delivered = delivered + 1
            end
            return delivered
        end,
        teardown = function()
            Kernel.Reset()
        end,
    }

    return world
end

return Topology
