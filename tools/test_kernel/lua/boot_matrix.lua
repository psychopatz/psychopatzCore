-- Automated mod boot & role-isolation verifier across Dedicated MP server and Pure MP client.
local MPCluster = require("tools.test_kernel.lua.mp_cluster")

local BootMatrix = {}

local function loadList(peer, modName, layer, files)
    if type(files) ~= "table" then return end
    for i = 1, #files do
        local entry = files[i]
        if type(entry) == "table" then
            peer:load(entry[1] or modName, entry[2] or layer, entry[3])
        elseif type(entry) == "string" then
            if entry:find("%.lua$") then
                peer:load(modName, layer, entry)
            else
                peer:require(entry)
            end
        end
    end
end

function BootMatrix.VerifyServerClientIsolation(opts)
    opts = opts or {}
    local profile = opts.profile or "MP_DEDICATED"
    local modName = opts.modName or "ProjectHoomans"

    local cluster = MPCluster.New({
        profile = profile,
        defaultMod = modName,
        chunkStreaming = opts.chunkStreaming == true,
    })

    loadList(cluster.server, modName, "shared", opts.preludeModules)
    loadList(cluster.server, modName, "server", opts.serverFiles)
    if opts.forbidPNC then
        assert(cluster.server:exec(function() return PNC end) == nil, "forbidPNC server leaked PNC")
    end
    assert(cluster.server:exec(function() return getPlayer() end) == nil, "Dedicated MP server has non-nil getPlayer()")
    assert(cluster.server:exec(function() return ISUIElement end) == nil, "Dedicated MP server has non-nil ISUIElement")

    cluster:boot({ idleTicks = opts.idleTicks or 1 })

    local client = cluster:connectClient({ username = opts.clientUsername or "BootMatrixClient", x = 1000, y = 1000 })
    loadList(client, modName, "shared", opts.preludeModules)

    local beforeCmd = client.events.OnClientCommand.Count()
    local beforeTick = client.events.OnTick.Count()
    loadList(client, modName, "server", opts.serverFiles)

    assert(
        client.events.OnClientCommand.Count() == beforeCmd,
        "pure MP client attached server OnClientCommand hook(s) while loading serverFiles"
    )
    assert(
        client.events.OnTick.Count() == beforeTick,
        "pure MP client attached server OnTick hook(s) while loading serverFiles"
    )

    loadList(client, modName, "client", opts.clientFiles)
    if opts.forbidPNC then
        assert(client:exec(function() return PNC end) == nil, "forbidPNC client leaked PNC")
    end

    cluster:teardown()
    return true
end

return BootMatrix
