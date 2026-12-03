-- Isolated multi-peer Build 42 Multiplayer Cluster simulator (1 Server + N Clients).
-- Each peer executes in its own Lua 5.1 setfenv environment with separate _G,
-- package.loaded, Events, GlobalModData, Cell/entities, and strict wire boundaries.

local Kernel = require("tools.test_kernel.lua.kernel")
local Fakes = require("tools.test_kernel.lua.pz_boundary_fakes")
local Topology = require("tools.test_kernel.lua.topology_driver")

local okExposed, ExposedClasses = pcall(require, "tools.test_kernel.lua.b42_exposed_classes")
if not okExposed or type(ExposedClasses) ~= "table" then
    ExposedClasses = nil
end

local MPCluster = {}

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
        isClient = true,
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
    DT_STANDALONE_MP = {
        isServer = true,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = false,
        activatedMods = { "PsychopatzCore", "DTCommon", "DTAbstract" },
        forbidPNC = true,
    },
    DT_EXPANDED_MP = {
        isServer = true,
        isClient = false,
        isCoopHost = false,
        hasLocalPlayer = false,
        activatedMods = { "PsychopatzCore", "ProjectHoomans", "DTCommon", "DTHoomans" },
    },
}

local function shallowCopyTable(src)
    local out = {}
    for k, v in pairs(src) do
        out[k] = v
    end
    return out
end

local function buildPeerPackagePath(mods)
    local list = mods or { "PsychopatzCore", "ProjectHoomans", "DTCommon", "DTAbstract", "DTHoomans" }
    local layers = { "common_shared", "common_client", "common_server", "shared", "client", "server" }
    local parts = {}
    local seen = {}
    local function addPart(entry)
        if not seen[entry] then
            seen[entry] = true
            parts[#parts + 1] = entry
        end
    end
    addPart(Kernel.Repo("PsychopatzCore") .. "/?.lua")
    for i = 1, #list do
        local modName = list[i]
        if Kernel.ModExists(modName) then
            for j = 1, #layers do
                addPart(Kernel.LayerRoot(modName, layers[j]) .. "?.lua")
            end
        end
    end
    return table.concat(parts, ";")
end

local function estimatePacketBytes(value, seen)
    local vt = type(value)
    if vt == "nil" then return 1 end
    if vt == "boolean" then return 2 end
    if vt == "number" then return 9 end
    if vt == "string" then return 4 + #value end
    if vt ~= "table" then return 8 end
    seen = seen or {}
    if seen[value] then return 0 end
    seen[value] = true
    local total = 4
    for k, v in pairs(value) do
        total = total + estimatePacketBytes(k, seen) + estimatePacketBytes(v, seen)
    end
    seen[value] = nil
    return total
end

local function resolveModuleFile(searchPath, modName)
    local rel = tostring(modName):gsub("%.", "/")
    for pattern in string.gmatch(searchPath, "[^;]+") do
        local candidate = pattern:gsub("%?", rel)
        local fh = io.open(candidate, "rb")
        if fh then
            fh:close()
            return candidate
        end
    end
    return nil
end

local function createPeerEnv(peerOpts)
    local hostIoOpen = io.open
    local hostLoadfile = loadfile
    local hostSetfenv = setfenv
    local hostGetfenv = getfenv

    local env = {
        _VERSION = _VERSION,
        assert = assert,
        error = error,
        ipairs = ipairs,
        pairs = pairs,
        pcall = pcall,
        xpcall = xpcall,
        print = print,
        select = select,
        tonumber = tonumber,
        tostring = tostring,
        type = type,
        unpack = unpack,
        getmetatable = getmetatable,
        setmetatable = setmetatable,
        rawget = rawget,
        rawset = rawset,
        rawequal = rawequal,
        math = shallowCopyTable(math),
        string = shallowCopyTable(string),
        table = shallowCopyTable(table),
    }
    if peerOpts.kahluaSandbox == false then
        env.next = next
        env.getfenv = getfenv
        env.setfenv = setfenv
        env.loadstring = loadstring
        env.loadfile = function(filepath)
            local chunk, err = hostLoadfile(filepath)
            if not chunk then return nil, err end
            hostSetfenv(chunk, env)
            return chunk
        end
        env.dofile = function(filepath)
            local chunk, err = hostLoadfile(filepath)
            if not chunk then error(err, 2) end
            hostSetfenv(chunk, env)
            return chunk()
        end
        env.os = {
            getenv = os.getenv,
            clock = os.clock,
            time = os.time,
            date = os.date,
            difftime = os.difftime,
        }
        env.io = io
        env.debug = debug
    end
    env._G = env

    local pkg = {
        loaded = {},
        preload = {},
        path = peerOpts.packagePath,
        cpath = "",
    }
    env.package = pkg

    local function resolveWithHost(searchPath, modName)
        local rel = tostring(modName):gsub("%.", "/")
        for pattern in string.gmatch(searchPath, "[^;]+") do
            local candidate = pattern:gsub("%?", rel)
            local fh = hostIoOpen(candidate, "rb")
            if fh then
                fh:close()
                return candidate
            end
        end
        return nil
    end

    env.require = function(modName)
        local cached = pkg.loaded[modName]
        if cached ~= nil then
            return cached
        end
        local preloadFn = pkg.preload[modName]
        if type(preloadFn) == "function" then
            local origEnv = hostGetfenv(preloadFn)
            hostSetfenv(preloadFn, env)
            local ok, res = pcall(preloadFn, modName)
            hostSetfenv(preloadFn, origEnv)
            if not ok then error(res, 2) end
            pkg.loaded[modName] = res ~= nil and res or true
            return pkg.loaded[modName]
        end
        local filepath = resolveWithHost(pkg.path, modName)
        if not filepath then
            error("module '" .. tostring(modName) .. "' not found in peer package.path", 2)
        end
        local chunk, err = hostLoadfile(filepath)
        if not chunk then error(err, 2) end
        hostSetfenv(chunk, env)
        local res = chunk(modName)
        if res ~= nil then
            pkg.loaded[modName] = res
        elseif pkg.loaded[modName] == nil then
            pkg.loaded[modName] = true
        end
        return pkg.loaded[modName]
    end

    env.PZ_TEST_REPOSITORY = peerOpts.repoRoot
    env.PZ_TEST_PROFILE = peerOpts.profileName
    return env
end

local function attachPeerMethods(peer, cluster)
    function peer:exec(fnOrCode, ...)
        local fn
        local origEnv
        local restore = false
        if type(fnOrCode) == "string" then
            local chunk, err = loadstring(fnOrCode)
            if not chunk then error(err, 2) end
            setfenv(chunk, self.env)
            fn = chunk
        elseif type(fnOrCode) == "function" then
            fn = fnOrCode
            origEnv = getfenv(fn)
            setfenv(fn, self.env)
            restore = true
        else
            error("peer:exec expected string or function, got " .. type(fnOrCode), 2)
        end
        local args = { ... }
        local nArgs = select("#", ...)
        local results = { xpcall(function()
            return fn(unpack(args, 1, nArgs))
        end, debug.traceback) }
        if restore then
            setfenv(fn, origEnv)
        end
        if not results[1] then
            error(results[2], 2)
        end
        return unpack(results, 2, table.maxn(results))
    end

    function peer:require(modName)
        return self.env.require(modName)
    end

    function peer:load(modName, layer, relative)
        local target
        if layer == nil and relative == nil then
            target = modName
        elseif relative == nil then
            target = Kernel.Path(cluster.defaultMod, modName, layer)
        else
            target = Kernel.Path(modName, layer, relative)
        end
        local chunk, err = loadfile(target)
        if not chunk then error(err, 2) end
        setfenv(chunk, self.env)
        return chunk()
    end

    function peer:fireEvent(eventName, ...)
        local ev = rawget(self.events, eventName)
        if not ev then
            error("unregistered B42 event: " .. tostring(eventName), 2)
        end
        ev.Fire(...)
    end

    return peer
end

local function installPeerGlobals(peer, cluster)
    local env = peer.env
    local events = Fakes.NewEvents({ strict = cluster.strictEvents ~= false })
    local modData = Fakes.NewGlobalModData()
    local cell = Fakes.NewCell()
    local world = Fakes.NewWorld({ cell = cell, gameMode = cluster.gameMode, world = cluster.worldName })
    local activatedMods = Fakes.ArrayList(peer.activatedMods)
    local players = peer.players
    peer.loadedChunks = peer.loadedChunks or {}

    local rawGetGridSquare = cell.getGridSquare
    local function resolveChunkAwareSquare(x, y, z)
        if x == nil or y == nil then return nil end
        local ix, iy, iz = math.floor(x), math.floor(y), math.floor(z or 0)
        if not cluster.chunkStreaming then
            return rawGetGridSquare(cell, ix, iy, iz)
        end
        local cx = math.floor(ix / cluster.chunkSize)
        local cy = math.floor(iy / cluster.chunkSize)
        if not peer.loadedChunks[tostring(cx) .. ":" .. tostring(cy)] then
            return nil
        end
        local sq = rawGetGridSquare(cell, ix, iy, iz)
        if not sq then
            sq = Fakes.NewGridSquare(ix, iy, iz)
            cell._setSquare(ix, iy, iz, sq)
        end
        return sq
    end
    local function getChunkAwareSquare(x, y, z)
        if cluster.instrument then cluster:_recordJavaCall("getSquare") end
        return resolveChunkAwareSquare(x, y, z)
    end
    cell._getChunkSquareRaw = resolveChunkAwareSquare
    cell.getGridSquare = function(_, x, y, z)
        return getChunkAwareSquare(x, y, z)
    end

    -- Override ModData.transmit / request with real cluster wire semantics & 524,288-byte limit.
    modData.transmit = function(tag)
        if cluster.instrument then cluster:_recordJavaCall("modDataTransmit") end
        local tbl = modData.get(tag)
        if tbl == nil then return end
        local copy = Topology.SerializePacket(tbl, "GlobalModData." .. tostring(tag))
        local byteSize = estimatePacketBytes(copy)
        if byteSize > cluster.blockSizeLimit then
            error(
                "GlobalModData transmit exceeded BLOCK_SIZE ("
                    .. tostring(byteSize) .. " > " .. tostring(cluster.blockSizeLimit)
                    .. ") for tag '" .. tostring(tag) .. "'",
                2
            )
        end
        if peer.isServer then
            cluster:_queuePacket({
                direction = "moddata_s2c",
                tag = tostring(tag),
                payload = copy,
                byteSize = byteSize,
                deliverAtTick = cluster.currentTick + cluster.latencyTicks,
            })
        elseif peer.isClient then
            cluster:_queuePacket({
                direction = "moddata_c2s",
                tag = tostring(tag),
                payload = copy,
                byteSize = byteSize,
                senderOnlineID = peer.onlineID,
                deliverAtTick = cluster.currentTick + cluster.latencyTicks,
            })
        end
    end

    modData.request = function(tag)
        if not peer.isClient then
            return
        end
        cluster:_queuePacket({
            direction = "moddata_req",
            tag = tostring(tag),
            senderOnlineID = peer.onlineID,
            deliverAtTick = cluster.currentTick + cluster.latencyTicks,
        })
    end

    env.Events = events
    env.LuaEventManager = {
        AddEvent = function(name)
            return events._addEvent(name)
        end,
    }
    env.ModData = modData
    env.GlobalModData = modData
    env.SandboxVars = peer.sandboxVars or {}
    env.isServer = function() return peer.isServer end
    env.isClient = function() return peer.isClient end
    env.isCoopHost = function() return peer.isCoopHost end
    env.getGameTime = function()
        if cluster.instrument then cluster:_recordJavaCall("getGameTime") end
        return cluster.gameTime
    end
    env.getWorld = function() return world end
    env.getCell = function()
        if cluster.instrument then cluster:_recordJavaCall("getCell") end
        return cell
    end
    env.getSquare = function(x, y, z) return getChunkAwareSquare(x, y, z) end
    env.getActivatedMods = function() return activatedMods end
    env.getPlayer = function()
        if cluster.instrument then cluster:_recordJavaCall("getPlayer") end
        return players[1]
    end
    env.getSpecificPlayer = function(idx)
        if cluster.instrument then cluster:_recordJavaCall("getSpecificPlayer") end
        return players[(idx or 0) + 1]
    end
    env.getOnlinePlayers = function()
        if cluster.instrument then cluster:_recordJavaCall("getOnlinePlayers") end
        return Fakes.ArrayList(peer.onlinePlayers or players)
    end
    env.getTimestampMs = function() return cluster.timestampMs end
    env.getTimeInMillis = function() return cluster.timestampMs end
    env.getText = function(k) return tostring(k) end
    env.getTextOrNull = function(_) return nil end
    env.ZombRand = function(a, b)
        if b ~= nil then return a end
        return 0
    end
    env.typeof = function(obj)
        return type(obj) == "table" and obj._class or type(obj)
    end
    env.getClassSimpleName = function(obj)
        return type(obj) == "table" and obj._class or type(obj)
    end
    env.instanceof = function(obj, cls)
        if cluster.instrument then cluster:_recordJavaCall("instanceof") end
        if type(obj) ~= "table" or obj._exposedToInstanceof == false then
            return false
        end
        if obj._exposedToInstanceof ~= true and type(ExposedClasses) == "table" and obj._class and not ExposedClasses[obj._class] then
            return false
        end
        return obj._class == cls
    end
    env.triggerEvent = function(eventName, ...)
        local ev = rawget(events, eventName)
        if ev then ev.Fire(...) end
    end
    env.addVariableToSyncList = function(key)
        if key ~= nil then
            cluster.syncedVariables[tostring(key)] = true
        end
    end

    env.sendClientCommand = function(a, b, c, d)
        if cluster.instrument then cluster:_recordJavaCall("sendClientCommand") end
        local playerObj, modId, cmd, args
        if type(a) == "string" then
            if peer.isServer and not (peer.isClient and peer.ingame) then
                error("IllegalStateException: can't call this function on the server", 2)
            end
            modId, cmd, args = a, b, c
            playerObj = players[1]
        else
            playerObj, modId, cmd, args = a, b, c, d
            if peer.isServer and not (peer.isClient and playerObj and playerObj.isLocalPlayer and playerObj:isLocalPlayer()) then
                local wireArgs = Topology.SerializePacket(args, "clientCommand.args")
                events.OnClientCommand.Fire(modId, cmd, playerObj, wireArgs)
                return
            end
            if not playerObj or not playerObj.isLocalPlayer or not playerObj:isLocalPlayer() then
                return
            end
        end

        if peer.isClient and not peer.ingame then
            return
        end

        local wireArgs = Topology.SerializePacket(args, "clientCommand.args")
        if (not peer.isServer and not peer.isClient) or (peer.isServer and peer.isClient) then
            -- Singleplayer or Listen-Host local loop
            cluster:_queuePacket({
                direction = "sp_c2s",
                module = modId,
                command = cmd,
                args = wireArgs,
                player = playerObj,
                deliverAtTick = cluster.currentTick + cluster.latencyTicks,
            })
            return
        end

        cluster:_queuePacket({
            direction = "c2s",
            module = modId,
            command = cmd,
            args = wireArgs,
            senderOnlineID = peer.onlineID,
            deliverAtTick = cluster.currentTick + cluster.latencyTicks,
        })
    end

    env.sendServerCommand = function(a, b, c, d)
        if cluster.instrument then cluster:_recordJavaCall("sendServerCommand") end
        if not peer.isServer then
            return
        end
        local targetPlayer, modId, cmd, args
        if type(a) == "string" then
            modId, cmd, args = a, b, c
        else
            targetPlayer, modId, cmd, args = a, b, c, d
        end
        local wireArgs = Topology.SerializePacket(args, "serverCommand.args")
        local targetOnlineID = targetPlayer and targetPlayer.getOnlineID and targetPlayer:getOnlineID() or nil
        cluster:_queuePacket({
            direction = "s2c",
            module = modId,
            command = cmd,
            args = wireArgs,
            targetOnlineID = targetOnlineID,
            deliverAtTick = cluster.currentTick + cluster.latencyTicks,
        })
    end

    peer.events = events
    peer.modData = modData
    peer.cell = cell
    peer.world = world
    return peer
end

function MPCluster.New(opts)
    opts = opts or {}
    local profileName = opts.profile or "MP_DEDICATED"
    local spec = PROFILES[profileName]
    if not spec then
        error("unknown MPCluster profile: " .. tostring(profileName), 2)
    end

    local activatedMods = opts.activatedMods or spec.activatedMods
    local packagePath = buildPeerPackagePath(spec.forbidPNC and { "PsychopatzCore", "DTCommon", "DTAbstract" } or nil)
    local gameTime = Fakes.NewGameTime(opts.gameTime)

    local function newMetricsTable()
        return {
            javaCalls = {
                total = 0,
                getSquare = 0,
                getCell = 0,
                getOnlinePlayers = 0,
                getPlayer = 0,
                getSpecificPlayer = 0,
                getGameTime = 0,
                instanceof = 0,
                modDataTransmit = 0,
                sendClientCommand = 0,
                sendServerCommand = 0,
            },
            wire = {
                packets = 0,
                bytes = 0,
                maxPacketBytes = 0,
                modDataBytes = 0,
                maxModDataBytes = 0,
                byDirection = {
                    c2s = 0,
                    s2c = 0,
                    sp_c2s = 0,
                    moddata_s2c = 0,
                    moddata_c2s = 0,
                    moddata_req = 0,
                },
            },
        }
    end

    local cluster = {
        profile = profileName,
        defaultMod = opts.defaultMod or "ProjectHoomans",
        gameMode = opts.gameMode or "Multiplayer",
        worldName = opts.world or "ClusterWorld",
        activatedMods = activatedMods,
        packagePath = packagePath,
        gameTime = gameTime,
        timestampMs = opts.timestampMs or 1000,
        currentTick = 0,
        latencyTicks = opts.latencyTicks or 0,
        blockSizeLimit = opts.blockSizeLimit or 524288,
        interestRadius = opts.interestRadius or 60,
        strictEvents = opts.strictEvents ~= false,
        kahluaSandbox = opts.kahluaSandbox ~= false,
        chunkStreaming = opts.chunkStreaming == true,
        chunkSize = opts.chunkSize or 10,
        chunkRadius = opts.chunkRadius or 3,
        instrument = opts.instrument == true,
        metrics = newMetricsTable(),
        syncedVariables = {},
        nextOnlineID = 1,
        nextZombieID = 1,
        nextContainerID = 1,
        queue = {},
        dropRules = {},
        clients = {},
        clientsByID = {},
        serverPlayersByID = {},
        serverZombies = {},
        dirtyZombieModData = {},
        serverContainers = {},
        dirtyContainerItems = {},
        stats = {
            sent = 0,
            delivered = 0,
            dropped = 0,
        },
    }

    function cluster:_recordJavaCall(kind)
        if not self.instrument then return end
        local jc = self.metrics.javaCalls
        jc.total = jc.total + 1
        jc[kind] = (jc[kind] or 0) + 1
    end

    function cluster:resetMetrics()
        self.metrics = newMetricsTable()
    end

    function cluster:getMetricsSnapshot()
        local out = newMetricsTable()
        for k, v in pairs(self.metrics.javaCalls) do
            out.javaCalls[k] = v
        end
        for k, v in pairs(self.metrics.wire) do
            if type(v) == "table" then
                for dk, dv in pairs(v) do
                    out.wire[k][dk] = dv
                end
            else
                out.wire[k] = v
            end
        end
        out.blockSizeLimit = self.blockSizeLimit
        out.maxModDataPctOfBlock = self.blockSizeLimit > 0
            and (out.wire.maxModDataBytes * 100 / self.blockSizeLimit) or 0
        return out
    end

    function cluster:_queuePacket(pkt)
        self.stats.sent = self.stats.sent + 1
        self.queue[#self.queue + 1] = pkt
        if self.instrument then
            local wire = self.metrics.wire
            local bytes = pkt.byteSize or (
                estimatePacketBytes(pkt.args or pkt.payload)
                + 24
                + #(tostring(pkt.module or pkt.tag or ""))
                + #(tostring(pkt.command or ""))
            )
            wire.packets = wire.packets + 1
            wire.bytes = wire.bytes + bytes
            if bytes > wire.maxPacketBytes then
                wire.maxPacketBytes = bytes
            end
            local dir = tostring(pkt.direction or "unknown")
            wire.byDirection[dir] = (wire.byDirection[dir] or 0) + 1
            if dir == "moddata_s2c" or dir == "moddata_c2s" then
                wire.modDataBytes = wire.modDataBytes + bytes
                if bytes > wire.maxModDataBytes then
                    wire.maxModDataBytes = bytes
                end
            end
        end
    end

    function cluster:_shouldDrop(pkt)
        for i = 1, #self.dropRules do
            local rule = self.dropRules[i]
            if rule.remaining > 0 and rule.direction == pkt.direction then
                local modOk = (not rule.module) or rule.module == pkt.module
                local cmdOk = (not rule.command) or rule.command == pkt.command
                if modOk and cmdOk then
                    rule.remaining = rule.remaining - 1
                    self.stats.dropped = self.stats.dropped + 1
                    return true
                end
            end
        end
        return false
    end

    function cluster:dropNext(direction, moduleId, command, count)
        self.dropRules[#self.dropRules + 1] = {
            direction = direction,
            module = moduleId,
            command = command,
            remaining = count or 1,
        }
    end

    function cluster:setLatency(ticks)
        self.latencyTicks = math.max(0, tonumber(ticks) or 0)
    end

    -- Build authoritative server (or SP host) peer.
    local function createServerPeer()
        local serverPlayers = {}
        cluster.serverPlayersByID = {}
        if spec.hasLocalPlayer then
            local hostPlayer = Fakes.NewPlayer({
                username = opts.hostUsername or "HostSurvivor",
                onlineID = 0,
                x = opts.hostX or 10000,
                y = opts.hostY or 10000,
                z = opts.hostZ or 0,
                isLocalPlayer = true,
            })
            serverPlayers[1] = hostPlayer
            cluster.serverPlayersByID[0] = hostPlayer
        end

        local peer = attachPeerMethods({
            id = "server",
            onlineID = 0,
            isServer = spec.isServer,
            isClient = spec.isClient,
            isCoopHost = spec.isCoopHost,
            ingame = true,
            activatedMods = activatedMods,
            players = serverPlayers,
            onlinePlayers = {},
            sandboxVars = opts.sandboxVars or {},
            env = createPeerEnv({
                repoRoot = Kernel.Repo("PsychopatzCore"),
                profileName = profileName,
                packagePath = packagePath,
                kahluaSandbox = cluster.kahluaSandbox,
            }),
        }, cluster)
        if spec.hasLocalPlayer then
            peer.onlinePlayers[1] = serverPlayers[1]
        end
        installPeerGlobals(peer, cluster)
        cluster.server = peer
        return peer
    end
    createServerPeer()

    local function syncZombieToClient(zEntry, clientPeer, forceModData)
        local sz = zEntry.server
        local id = zEntry.id
        local mirror = clientPeer.mirrors[id]
        local sx, sy, szCoord = sz:getX(), sz:getY(), sz:getZ()
        if not mirror then
            local initModData = Topology.SerializePacket(sz:getModData(), "zombie.modData")
            mirror = Fakes.NewZombie({
                x = sx,
                y = sy,
                z = szCoord,
                health = sz:getHealth(),
                dead = sz:isDead(),
                onlineID = id,
                persistentOutfitID = sz:getPersistentOutfitID(),
                modData = initModData,
            })
            clientPeer.mirrors[id] = mirror
            clientPeer.mirrorsByID[id] = mirror
            clientPeer.cell:getZombieList():add(mirror)
        else
            mirror:setX(sx)
            mirror:setY(sy)
            mirror:setZ(szCoord)
            mirror:setHealth(sz:getHealth())
            if forceModData then
                local mdCopy = Topology.SerializePacket(sz:getModData(), "zombie.modData")
                local targetMd = mirror:getModData()
                for k in pairs(targetMd) do targetMd[k] = nil end
                for k, v in pairs(mdCopy) do targetMd[k] = v end
            end
        end
        for varKey in pairs(cluster.syncedVariables) do
            local val = sz:getVariableString(varKey)
            if val ~= "" then
                mirror:setVariable(varKey, val)
            else
                mirror:clearVariable(varKey)
            end
        end
    end

    local function removeMirrorFromClient(id, clientPeer)
        local mirror = clientPeer.mirrors[id]
        if not mirror then return end
        clientPeer.cell:getZombieList():remove(mirror)
        clientPeer.mirrors[id] = nil
        clientPeer.mirrorsByID[id] = nil
    end

    function cluster:spawnZombie(zOpts)
        zOpts = shallowCopyTable(zOpts or {})
        local id = self.nextZombieID
        self.nextZombieID = id + 1
        zOpts.onlineID = zOpts.onlineID or id
        zOpts.onTransmitModData = function()
            self.dirtyZombieModData[id] = true
        end
        local sz = Fakes.NewZombie(zOpts)
        self.serverZombies[id] = { id = id, server = sz }
        self.server.cell:getZombieList():add(sz)
        return sz, id
    end

    local function updatePeerChunks(peer, centers)
        local newlyLoaded = {}
        local nextSet = {}
        local cSize = cluster.chunkSize
        local rad = cluster.chunkRadius
        for i = 1, #centers do
            local p = centers[i]
            local baseX = math.floor(math.floor(p:getX()) / cSize)
            local baseY = math.floor(math.floor(p:getY()) / cSize)
            for dx = -rad, rad do
                for dy = -rad, rad do
                    local cx = baseX + dx
                    local cy = baseY + dy
                    local key = tostring(cx) .. ":" .. tostring(cy)
                    nextSet[key] = true
                    if not peer.loadedChunks[key] then
                        newlyLoaded[#newlyLoaded + 1] = { cx = cx, cy = cy }
                    end
                end
            end
        end
        peer.loadedChunks = nextSet
        for i = 1, #newlyLoaded do
            local ax = newlyLoaded[i].cx * cSize
            local ay = newlyLoaded[i].cy * cSize
            local sq = peer.cell._getChunkSquareRaw and peer.cell._getChunkSquareRaw(ax, ay, 0)
                or peer.cell:getGridSquare(ax, ay, 0)
            if sq then
                local ev = rawget(peer.events, "LoadGridsquare")
                if ev then ev.Fire(sq) end
            end
        end
    end

    function cluster:updateLoadedChunks()
        if not self.chunkStreaming then return end
        local serverCenters = {}
        for i = 1, #self.server.players do
            serverCenters[#serverCenters + 1] = self.server.players[i]
        end
        for i = 1, #self.server.onlinePlayers do
            serverCenters[#serverCenters + 1] = self.server.onlinePlayers[i]
        end
        updatePeerChunks(self.server, serverCenters)
        for cIdx = 1, #self.clients do
            local client = self.clients[cIdx]
            if client.connected then
                updatePeerChunks(client, client.players)
            end
        end
    end

    local function syncContainerToClient(cEntry, clientPeer, forceSync)
        local sc = cEntry.server
        local cid = cEntry.id
        local mirror = clientPeer.containerMirrors[cid]
        if not mirror or forceSync then
            local mirroredItems = {}
            local srcItems = sc:getItems()
            for i = 0, srcItems:size() - 1 do
                local it = srcItems:get(i)
                mirroredItems[#mirroredItems + 1] = Fakes.NewInventoryItem({
                    fullType = it:getFullType(),
                    type = it:getType(),
                    displayName = it:getDisplayName(),
                    weight = it:getWeight(),
                    condition = it:getCondition(),
                    conditionMax = it:getConditionMax(),
                    favorite = it:isFavorite(),
                    modData = Topology.SerializePacket(it:getModData(), "item.modData"),
                })
            end
            mirror = Fakes.NewItemContainer({ items = mirroredItems, capacity = sc:getCapacity() })
            clientPeer.containerMirrors[cid] = mirror
        end
    end

    function cluster:spawnContainer(cOpts)
        cOpts = shallowCopyTable(cOpts or {})
        local cid = self.nextContainerID
        self.nextContainerID = cid + 1
        local items = {}
        for i = 1, #(cOpts.items or {}) do
            local raw = cOpts.items[i]
            local item
            if type(raw) == "string" then
                item = Fakes.NewInventoryItem({ fullType = raw })
            elseif type(raw) == "table" and type(raw.getFullType) ~= "function" then
                item = Fakes.NewInventoryItem(raw)
            else
                item = raw
            end
            if item._setOnSyncItemFields then
                item._setOnSyncItemFields(function()
                    self.dirtyContainerItems[cid] = true
                end)
            end
            items[#items + 1] = item
        end
        local container = Fakes.NewItemContainer({ items = items, capacity = cOpts.capacity })
        self.serverContainers[cid] = {
            id = cid,
            x = cOpts.x or 10000,
            y = cOpts.y or 10000,
            z = cOpts.z or 0,
            server = container,
        }
        return container, cid
    end

    function cluster:getClientContainer(onlineID, containerID)
        local client = self.clientsByID[onlineID]
        return client and client.containerMirrors and client.containerMirrors[containerID] or nil
    end

    function cluster:recycleZombie(id, newOpts)
        local zEntry = self.serverZombies[id]
        if not zEntry then return nil end
        newOpts = newOpts or {}
        local sz = zEntry.server
        if newOpts.x ~= nil then sz:setX(newOpts.x) end
        if newOpts.y ~= nil then sz:setY(newOpts.y) end
        if newOpts.z ~= nil then sz:setZ(newOpts.z) end
        if newOpts.health ~= nil then sz:setHealth(newOpts.health) end
        if not newOpts.preserveStaleModData then
            local md = sz:getModData()
            for k in pairs(md) do md[k] = nil end
            if type(newOpts.modData) == "table" then
                for k, v in pairs(newOpts.modData) do md[k] = v end
            end
        end
        self.dirtyZombieModData[id] = true
        self:syncEntities()
        return sz
    end

    function cluster:emitWorldAlarm(x, y, z, radius)
        local ax, ay, az = x or 0, y or 0, z or 0
        if not spec.isServer then
            self.server:fireEvent("OnWorldSound", ax, ay, az, radius or 100, 100, Fakes.NewAlarm({ x = ax, y = ay, z = az }))
        else
            self.server:fireEvent("OnAmbientSound", "burglar2", ax, ay)
        end
    end

    function cluster:emitZombieHit(attacker, zombieID, damage)
        local zEntry = self.serverZombies[zombieID]
        if not zEntry then return false end
        local sz = zEntry.server
        local dmg = tonumber(damage) or 0.5
        sz:Hit(nil, attacker, dmg)
        local nextHp = math.max(0, (sz:getHealth() or 1) - dmg)
        sz:setHealth(nextHp)
        self.server:fireEvent("OnWeaponHitCharacter", attacker, sz, nil, dmg)
        if nextHp <= 0 then
            self.server:fireEvent("OnZombieDead", sz)
        end
        self:syncEntities()
        return true
    end

    function cluster:killZombie(zombieID, killer)
        local zEntry = self.serverZombies[zombieID]
        if not zEntry then return false end
        return self:emitZombieHit(killer, zombieID, (zEntry.server:getHealth() or 1) + 1)
    end

    function cluster:syncEntities()
        self:updateLoadedChunks()
        for cIdx = 1, #self.clients do
            local client = self.clients[cIdx]
            if client.connected then
                local cp = client.players[1]
                local px, py = cp:getX(), cp:getY()
                for id, zEntry in pairs(self.serverZombies) do
                    local sz = zEntry.server
                    local dx = sz:getX() - px
                    local dy = sz:getY() - py
                    local inRange = (dx * dx + dy * dy) <= (self.interestRadius * self.interestRadius)
                    if inRange then
                        syncZombieToClient(zEntry, client, self.dirtyZombieModData[id] == true)
                    else
                        removeMirrorFromClient(id, client)
                    end
                end
                for cid, cEntry in pairs(self.serverContainers) do
                    local dx = cEntry.x - px
                    local dy = cEntry.y - py
                    if (dx * dx + dy * dy) <= (self.interestRadius * self.interestRadius) then
                        syncContainerToClient(cEntry, client, self.dirtyContainerItems[cid] == true)
                    else
                        client.containerMirrors[cid] = nil
                    end
                end
            end
        end
        for id in pairs(self.dirtyZombieModData) do
            self.dirtyZombieModData[id] = nil
        end
        for cid in pairs(self.dirtyContainerItems) do
            self.dirtyContainerItems[cid] = nil
        end
    end

    function cluster:connectClient(clientOpts)
        clientOpts = clientOpts or {}
        local onlineID = clientOpts.onlineID
        if onlineID == nil then
            onlineID = self.nextOnlineID
            self.nextOnlineID = self.nextOnlineID + 1
        end
        local username = clientOpts.username or ("Survivor" .. tostring(onlineID))
        local x, y, z = clientOpts.x or 10000, clientOpts.y or 10000, clientOpts.z or 0

        local serverPlayer = self.serverPlayersByID[onlineID]
        if not serverPlayer then
            serverPlayer = Fakes.NewPlayer({
                username = username,
                onlineID = onlineID,
                x = x,
                y = y,
                z = z,
                isLocalPlayer = false,
            })
            self.serverPlayersByID[onlineID] = serverPlayer
            self.server.onlinePlayers[#self.server.onlinePlayers + 1] = serverPlayer
        end

        local clientPlayer = Fakes.NewPlayer({
            username = username,
            onlineID = onlineID,
            x = x,
            y = y,
            z = z,
            isLocalPlayer = true,
        })

        local clientPeer = attachPeerMethods({
            id = "client_" .. tostring(onlineID),
            onlineID = onlineID,
            username = username,
            isServer = false,
            isClient = true,
            isCoopHost = false,
            ingame = true,
            connected = true,
            activatedMods = activatedMods,
            players = { clientPlayer },
            onlinePlayers = self.server.onlinePlayers,
            mirrors = {},
            mirrorsByID = {},
            containerMirrors = {},
            sandboxVars = opts.sandboxVars or {},
            env = createPeerEnv({
                repoRoot = Kernel.Repo("PsychopatzCore"),
                profileName = profileName,
                packagePath = packagePath,
                kahluaSandbox = self.kahluaSandbox,
            }),
        }, self)
        installPeerGlobals(clientPeer, self)
        clientPeer.getMirror = function(_, zombieID)
            return clientPeer.mirrorsByID[zombieID]
        end

        self.clients[#self.clients + 1] = clientPeer
        self.clientsByID[onlineID] = clientPeer

        if clientOpts.fireJoinEvents ~= false then
            clientPeer:fireEvent("OnConnected")
            clientPeer:fireEvent("OnCreatePlayer", 0, clientPlayer)
            clientPeer:fireEvent("OnGameStart")
        end
        self:syncEntities()
        return clientPeer
    end

    function cluster:disconnectClient(onlineID)
        local client = self.clientsByID[onlineID]
        if not client then return false end
        client.connected = false
        client.ingame = false
        local sp = self.serverPlayersByID[onlineID]
        if sp then
            for i = #self.server.onlinePlayers, 1, -1 do
                if self.server.onlinePlayers[i] == sp then
                    table.remove(self.server.onlinePlayers, i)
                end
            end
        end
        return true
    end

    function cluster:reconnectClient(onlineID, clientOpts)
        local old = self.clientsByID[onlineID]
        local username = (clientOpts and clientOpts.username) or (old and old.username) or ("Survivor" .. tostring(onlineID))
        local x = (clientOpts and clientOpts.x) or (old and old.players[1]:getX()) or 10000
        local y = (clientOpts and clientOpts.y) or (old and old.players[1]:getY()) or 10000
        local z = (clientOpts and clientOpts.z) or (old and old.players[1]:getZ()) or 0

        if old then
            for i = #self.clients, 1, -1 do
                if self.clients[i] == old then
                    table.remove(self.clients, i)
                end
            end
            self.clientsByID[onlineID] = nil
        end
        self.serverPlayersByID[onlineID] = nil
        return self:connectClient({
            onlineID = onlineID,
            username = username,
            x = x,
            y = y,
            z = z,
            fireJoinEvents = not clientOpts or clientOpts.fireJoinEvents ~= false,
        })
    end

    function cluster:boot(bootOpts)
        bootOpts = bootOpts or {}
        if spec.isServer and not spec.hasLocalPlayer then
            self.server:fireEvent("OnServerStarted")
        elseif spec.hasLocalPlayer then
            self.server:fireEvent("OnCreatePlayer", 0, self.server.players[1])
            self.server:fireEvent("OnGameStart")
        end
        local initialClients = tonumber(bootOpts.clients or opts.clients) or 0
        for _ = 1, initialClients do
            self:connectClient()
        end
        local idleTicks = tonumber(bootOpts.idleTicks) or 0
        if idleTicks > 0 then
            self:step(idleTicks)
        end
        return self
    end

    function cluster:_deliverDue()
        local delivered = 0
        local batch = self.queue
        self.queue = {}
        local remaining = {}
        for i = 1, #batch do
            local pkt = batch[i]
            if pkt.deliverAtTick <= self.currentTick then
                if not self:_shouldDrop(pkt) then
                    delivered = delivered + 1
                    self.stats.delivered = self.stats.delivered + 1
                    if pkt.direction == "c2s" then
                        local sp = self.serverPlayersByID[pkt.senderOnlineID]
                        if sp then
                            self.server:fireEvent("OnClientCommand", pkt.module, pkt.command, sp, Topology.SerializePacket(pkt.args))
                        end
                    elseif pkt.direction == "sp_c2s" then
                        self.server:fireEvent("OnClientCommand", pkt.module, pkt.command, pkt.player, Topology.SerializePacket(pkt.args))
                    elseif pkt.direction == "s2c" then
                        if pkt.targetOnlineID ~= nil then
                            local target = self.clientsByID[pkt.targetOnlineID]
                            if target and target.connected then
                                target:fireEvent("OnServerCommand", pkt.module, pkt.command, Topology.SerializePacket(pkt.args))
                            elseif self.server.isCoopHost and pkt.targetOnlineID == 0 then
                                self.server:fireEvent("OnServerCommand", pkt.module, pkt.command, Topology.SerializePacket(pkt.args))
                            end
                        else
                            if self.server.isCoopHost then
                                self.server:fireEvent("OnServerCommand", pkt.module, pkt.command, Topology.SerializePacket(pkt.args))
                            end
                            for cIdx = 1, #self.clients do
                                local c = self.clients[cIdx]
                                if c.connected then
                                    c:fireEvent("OnServerCommand", pkt.module, pkt.command, Topology.SerializePacket(pkt.args))
                                end
                            end
                        end
                    elseif pkt.direction == "moddata_s2c" then
                        local targets = {}
                        if pkt.targetOnlineID ~= nil then
                            local t = self.clientsByID[pkt.targetOnlineID]
                            if t and t.connected then targets[1] = t end
                        else
                            for cIdx = 1, #self.clients do
                                if self.clients[cIdx].connected then
                                    targets[#targets + 1] = self.clients[cIdx]
                                end
                            end
                        end
                        for tIdx = 1, #targets do
                            local c = targets[tIdx]
                            local copy = Topology.SerializePacket(pkt.payload)
                            c.modData.add(pkt.tag, copy)
                            c:fireEvent("OnReceiveGlobalModData", pkt.tag, copy)
                        end
                    elseif pkt.direction == "moddata_c2s" then
                        local copy = Topology.SerializePacket(pkt.payload)
                        self.server.modData.add(pkt.tag, copy)
                        self.server:fireEvent("OnReceiveGlobalModData", pkt.tag, copy)
                    elseif pkt.direction == "moddata_req" then
                        local existing = self.server.modData.get(pkt.tag)
                        if existing ~= nil then
                            self:_queuePacket({
                                direction = "moddata_s2c",
                                tag = pkt.tag,
                                payload = Topology.SerializePacket(existing),
                                targetOnlineID = pkt.senderOnlineID,
                                deliverAtTick = self.currentTick + self.latencyTicks,
                            })
                        end
                    end
                end
            else
                remaining[#remaining + 1] = pkt
            end
        end
        for i = 1, #self.queue do
            remaining[#remaining + 1] = self.queue[i]
        end
        self.queue = remaining
        return delivered
    end

    function cluster:step(ticks)
        local count = math.max(1, tonumber(ticks) or 1)
        local totalDelivered = 0
        for _ = 1, count do
            self.currentTick = self.currentTick + 1
            self.timestampMs = self.timestampMs + 16
            self.gameTime._advanceHours(16 / 3600000)
            totalDelivered = totalDelivered + self:_deliverDue()
            self:syncEntities()
            self.server:fireEvent("OnTick", self.currentTick)
            for cIdx = 1, #self.clients do
                local c = self.clients[cIdx]
                if c.connected then
                    c:fireEvent("OnTick", self.currentTick)
                end
            end
            totalDelivered = totalDelivered + self:_deliverDue()
        end
        return totalDelivered
    end

    function cluster:flush()
        local safety = 0
        local total = 0
        while #self.queue > 0 and safety < 64 do
            safety = safety + 1
            total = total + self:step(1)
        end
        return total
    end

    function cluster:saveAndReload(onServerBootFn, onClientBootFn)
        -- Persist GlobalModData and zombie snapshots through wire serialization, then cold-restart VMs.
        local savedModData = Topology.SerializePacket(self.server.modData._store, "save.GlobalModData")
        local savedZombies = {}
        for id, zEntry in pairs(self.serverZombies) do
            local sz = zEntry.server
            savedZombies[#savedZombies + 1] = {
                id = id,
                x = sz:getX(),
                y = sz:getY(),
                z = sz:getZ(),
                health = sz:getHealth(),
                dead = sz:isDead(),
                persistentOutfitID = sz:getPersistentOutfitID(),
                modData = Topology.SerializePacket(sz:getModData(), "save.zombie.modData"),
            }
        end
        local savedClients = {}
        for i = 1, #self.clients do
            local c = self.clients[i]
            if c.connected then
                local cp = c.players[1]
                savedClients[#savedClients + 1] = {
                    onlineID = c.onlineID,
                    username = c.username,
                    x = cp:getX(),
                    y = cp:getY(),
                    z = cp:getZ(),
                }
            end
        end

        self.queue = {}
        self.clients = {}
        self.clientsByID = {}
        self.serverZombies = {}
        self.dirtyZombieModData = {}

        createServerPeer()
        for tag, tbl in pairs(savedModData) do
            self.server.modData.add(tag, Topology.SerializePacket(tbl, "reload.GlobalModData"))
        end
        self.server:fireEvent("OnInitGlobalModData", false)
        if type(onServerBootFn) == "function" then
            onServerBootFn(self.server)
        end
        if spec.isServer and not spec.hasLocalPlayer then
            self.server:fireEvent("OnServerStarted")
        elseif spec.hasLocalPlayer then
            self.server:fireEvent("OnCreatePlayer", 0, self.server.players[1])
            self.server:fireEvent("OnGameStart")
        end

        for i = 1, #savedZombies do
            local zSnap = savedZombies[i]
            local sz = Fakes.NewZombie({
                x = zSnap.x,
                y = zSnap.y,
                z = zSnap.z,
                health = zSnap.health,
                dead = zSnap.dead,
                onlineID = zSnap.id,
                persistentOutfitID = zSnap.persistentOutfitID,
                modData = zSnap.modData,
                onTransmitModData = function()
                    self.dirtyZombieModData[zSnap.id] = true
                end,
            })
            self.serverZombies[zSnap.id] = { id = zSnap.id, server = sz }
            self.server.cell:getZombieList():add(sz)
        end

        local reconnected = {}
        for i = 1, #savedClients do
            local sc = savedClients[i]
            local client = self:connectClient({
                onlineID = sc.onlineID,
                username = sc.username,
                x = sc.x,
                y = sc.y,
                z = sc.z,
                fireJoinEvents = false,
            })
            if type(onClientBootFn) == "function" then
                onClientBootFn(client)
            end
            client:fireEvent("OnConnected")
            client:fireEvent("OnCreatePlayer", 0, client.players[1])
            client:fireEvent("OnGameStart")
            reconnected[#reconnected + 1] = client
        end
        self:syncEntities()
        return reconnected
    end

    function cluster:runChaos(chaosOpts)
        chaosOpts = chaosOpts or {}
        local seed = tonumber(chaosOpts.seed) or 1337
        local ticks = tonumber(chaosOpts.ticks) or 60
        local maxLatency = tonumber(chaosOpts.maxLatency) or 3
        local state = math.floor(math.abs(seed)) % 2147483647
        if state == 0 then state = 1 end
        local rng = {}
        function rng.nextInt(maxVal)
            state = (state * 48271) % 2147483647
            if not maxVal or maxVal <= 1 then return 0 end
            return (state % maxVal)
        end
        function rng.chance(pct)
            return rng.nextInt(100) < (pct or 50)
        end

        for tick = 1, ticks do
            if maxLatency > 0 then
                self:setLatency(rng.nextInt(maxLatency + 1))
            end
            if type(chaosOpts.dropProbabilityPct) == "number" and rng.chance(chaosOpts.dropProbabilityPct) then
                self:dropNext(rng.chance(50) and "c2s" or "s2c", chaosOpts.dropModule, chaosOpts.dropCommand, 1)
            end
            local ok, err = xpcall(function()
                if type(chaosOpts.onTick) == "function" then
                    chaosOpts.onTick(self, tick, rng)
                end
                self:step(1)
                if type(chaosOpts.assertInvariants) == "function" then
                    chaosOpts.assertInvariants(self, tick)
                end
            end, debug.traceback)
            if not ok then
                error("[chaos seed=" .. tostring(seed) .. " tick=" .. tostring(tick) .. "] " .. tostring(err), 2)
            end
        end
        self:setLatency(0)
        self:flush()
        return true
    end

    function cluster:teardown()
        self.queue = {}
        self.clients = {}
        self.clientsByID = {}
        self.serverPlayersByID = {}
        self.serverZombies = {}
        self.serverContainers = {}
    end

    return cluster
end

MPCluster.EstimatePacketBytes = estimatePacketBytes

return MPCluster
