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
        deliverServerCommands = function()
            local delivered = 0
            while #env.serverCommands > 0 do
                local pkt = table.remove(env.serverCommands, 1)
                env.events.OnServerCommand.Fire(pkt.module, pkt.command, pkt.args)
                delivered = delivered + 1
            end
            return delivered
        end,
        deliverClientCommands = function()
            local delivered = 0
            while #env.clientCommands > 0 do
                local pkt = table.remove(env.clientCommands, 1)
                env.events.OnClientCommand.Fire(pkt.module, pkt.command, pkt.player or players[1], pkt.args)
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
