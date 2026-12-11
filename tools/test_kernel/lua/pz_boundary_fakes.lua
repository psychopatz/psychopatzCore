-- Single canonical Project Zomboid Build 42 engine boundary fake layer.
-- Every Java-shaped fake factory is annotated with `@b42-class <JavaPath(s)>`
-- so `py/b42_signature_guard.py` verifies method names against decompiled Build 42 Java.

local Fakes = {}
local okExposed, ExposedClasses = pcall(require, "tools.test_kernel.lua.b42_exposed_classes")
if not okExposed or type(ExposedClasses) ~= "table" then
    ExposedClasses = nil
end
local okEvents, B42Events = pcall(require, "tools.test_kernel.lua.b42_events")
if not okEvents or type(B42Events) ~= "table" then
    B42Events = nil
end

-- Opt-in strict boundary trap: errors if mod code accesses an unmocked/non-B42 field or method.
function Fakes.Strict(obj, className)
    if type(obj) ~= "table" then return obj end
    local label = tostring(className or obj._class or "JavaObject")
    return setmetatable(obj, {
        __index = function(_, key)
            if type(key) == "string" and key:sub(1, 1) == "_" then
                return nil
            end
            error("B42 strict fake: unknown method or field '" .. tostring(key) .. "' on " .. label, 2)
        end,
    })
end

-- Java ArrayList adapter (0-indexed get/size/add/contains/isEmpty)
function Fakes.ArrayList(initial)
    local data = {}
    if type(initial) == "table" then
        for i = 1, #initial do
            data[i] = initial[i]
        end
    end
    return {
        size = function() return #data end,
        get = function(_, idx) return data[idx + 1] end,
        add = function(_, val) data[#data + 1] = val; return true end,
        remove = function(_, val)
            for i = 1, #data do
                if data[i] == val then
                    table.remove(data, i)
                    return true
                end
            end
            return false
        end,
        contains = function(_, val)
            for i = 1, #data do
                if data[i] == val then return true end
            end
            return false
        end,
        isEmpty = function() return #data == 0 end,
        clear = function()
            for i = #data, 1, -1 do data[i] = nil end
        end,
    }
end

-- Events bus factory (strict B42 LuaEventManager parity by default)
function Fakes.NewEvents(opts)
    opts = opts or {}
    local registry = {}
    local function makeEvent(name)
        local listeners = {}
        local ev = {
            _name = name,
            _listeners = listeners,
            Add = function(fn)
                if type(fn) ~= "function" then return end
                for i = 1, #listeners do
                    if listeners[i] == fn then return end
                end
                listeners[#listeners + 1] = fn
            end,
            Remove = function(fn)
                for i = #listeners, 1, -1 do
                    if listeners[i] == fn then
                        table.remove(listeners, i)
                    end
                end
            end,
            Fire = function(...)
                local snapshot = {}
                for i = 1, #listeners do snapshot[i] = listeners[i] end
                for i = 1, #snapshot do
                    snapshot[i](...)
                end
            end,
            Clear = function()
                for i = #listeners, 1, -1 do listeners[i] = nil end
            end,
            Count = function()
                return #listeners
            end,
        }
        return ev
    end

    registry._addEvent = function(name)
        local ev = rawget(registry, name)
        if ev then return ev end
        ev = makeEvent(name)
        rawset(registry, name, ev)
        return ev
    end

    if opts.strict == false or type(B42Events) ~= "table" then
        return setmetatable(registry, {
            __index = function(self, key)
                local ev = makeEvent(key)
                rawset(self, key, ev)
                return ev
            end,
        })
    end

    for evName in pairs(B42Events) do
        registry[evName] = makeEvent(evName)
    end
    return registry
end

-- @b42-class world/moddata/GlobalModData.java
function Fakes.NewGlobalModData()
    local store = {}
    local transmitted = {}
    local requested = {}
    local saveCount = 0
    return {
        _store = store, -- @lua-helper
        _transmitted = transmitted, -- @lua-helper
        _requested = requested, -- @lua-helper
        _saveCount = function() return saveCount end, -- @lua-helper
        getOrCreate = function(key)
            if store[key] == nil then store[key] = {} end
            return store[key]
        end,
        get = function(key)
            return store[key]
        end,
        exists = function(key)
            return store[key] ~= nil
        end,
        remove = function(key)
            store[key] = nil
        end,
        add = function(key, tbl)
            store[key] = tbl
        end,
        transmit = function(key)
            transmitted[#transmitted + 1] = key
        end,
        request = function(key)
            requested[#requested + 1] = key
        end,
        save = function()
            saveCount = saveCount + 1
        end,
    }
end

-- @b42-class GameTime.java
function Fakes.NewGameTime(opts)
    opts = opts or {}
    local worldAgeHours = opts.worldAgeHours or 24.0
    local timeDelta = opts.timeDelta or 0.016
    local day = opts.day or 1
    local hour = opts.hour or 9
    local minutesPerDay = opts.minutesPerDay or 60
    local nightsSurvived = opts.nightsSurvived or 1
    return {
        _setWorldAgeHours = function(h) worldAgeHours = h end, -- @lua-helper
        _advanceHours = function(dh) worldAgeHours = worldAgeHours + dh end, -- @lua-helper
        getWorldAgeHours = function() return worldAgeHours end,
        getTimeDelta = function() return timeDelta end,
        getDay = function() return day end,
        getHour = function() return hour end,
        getMinutesPerDay = function() return minutesPerDay end,
        getNightsSurvived = function() return nightsSurvived end,
    }
end

-- @b42-class inventory/InventoryItem.java
function Fakes.NewInventoryItem(opts)
    opts = opts or {}
    local fullType = opts.fullType or "Base.Apple"
    local shortType = opts.type or fullType:match("%.([^%.]+)$") or fullType
    local displayName = opts.displayName or shortType
    local modData = opts.modData or {}
    local weight = opts.weight or 0.2
    local condition = opts.condition or 10
    local conditionMax = opts.conditionMax or 10
    local favorite = opts.favorite == true
    local onSyncItemFields = opts.onSyncItemFields
    local syncCount = 0
    local obj = {
        _class = "InventoryItem", -- @lua-helper
        _syncCount = function() return syncCount end, -- @lua-helper
        _setOnSyncItemFields = function(fn) onSyncItemFields = fn end, -- @lua-helper
        getFullType = function() return fullType end,
        getType = function() return shortType end,
        getDisplayName = function() return displayName end,
        getModData = function() return modData end,
        getWeight = function() return weight end,
        getActualWeight = function() return weight end,
        getCondition = function() return condition end,
        getConditionMax = function() return conditionMax end,
        setCondition = function(_, v) condition = v end,
        isFavorite = function() return favorite end,
        setFavorite = function(_, v) favorite = v == true end,
        syncItemFields = function(self)
            syncCount = syncCount + 1
            if type(onSyncItemFields) == "function" then
                onSyncItemFields(self)
            end
        end,
    }
    if opts.strict then return Fakes.Strict(obj, "InventoryItem") end
    return obj
end

-- @b42-class inventory/ItemContainer.java
function Fakes.NewItemContainer(opts)
    opts = opts or {}
    local items = Fakes.ArrayList(opts.items or {})
    local capacity = opts.capacity or 50
    local obj = {
        _class = "ItemContainer", -- @lua-helper
        getItems = function() return items end,
        AddItem = function(_, itemOrType)
            local item = type(itemOrType) == "string"
                and Fakes.NewInventoryItem({ fullType = itemOrType, strict = opts.strict })
                or itemOrType
            items:add(item)
            return item
        end,
        Remove = function(_, item) return items:remove(item) end,
        DoRemoveItem = function(_, item) return items:remove(item) end,
        contains = function(_, itemOrType)
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it == itemOrType or (type(itemOrType) == "string" and (it:getFullType() == itemOrType or it:getType() == itemOrType)) then
                    return true
                end
            end
            return false
        end,
        getCapacity = function() return capacity end,
        getCapacityWeight = function()
            local total = 0
            for i = 0, items:size() - 1 do
                total = total + (items:get(i):getActualWeight() or 0)
            end
            return total
        end,
        isEmpty = function() return items:isEmpty() end,
    }
    if opts.strict then return Fakes.Strict(obj, "ItemContainer") end
    return obj
end

-- @b42-class iso/IsoGridSquare.java
function Fakes.NewGridSquare(x, y, z, opts)
    opts = opts or {}
    local objects = Fakes.ArrayList(opts.objects or {})
    local deadBodys = Fakes.ArrayList(opts.deadBodys or {})
    local movingObjects = Fakes.ArrayList(opts.movingObjects or {})
    local outside = opts.outside ~= false
    local solidFloor = opts.solidFloor ~= false
    local room = opts.room
    local obj = {
        _class = "IsoGridSquare", -- @lua-helper
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z or 0 end,
        getObjects = function() return objects end,
        getDeadBodys = function() return deadBodys end,
        getMovingObjects = function() return movingObjects end,
        isOutside = function() return outside end,
        isSolidFloor = function() return solidFloor end,
        getRoom = function() return room end,
        AddWorldInventoryItem = function(_, itemOrType)
            local item = type(itemOrType) == "string"
                and Fakes.NewInventoryItem({ fullType = itemOrType, strict = opts.strict })
                or itemOrType
            objects:add(item)
            return item
        end,
    }
    if opts.strict then return Fakes.Strict(obj, "IsoGridSquare") end
    return obj
end

-- @b42-class characters/IsoPlayer.java, characters/IsoGameCharacter.java, iso/IsoMovingObject.java, iso/IsoObject.java
function Fakes.NewPlayer(opts)
    opts = opts or {}
    local username = opts.username or "Player1"
    local displayName = opts.displayName or username
    local onlineID = opts.onlineID or 0
    local x, y, z = opts.x or 10000, opts.y or 10000, opts.z or 0
    local square = opts.square or Fakes.NewGridSquare(x, y, z, { strict = opts.strict })
    local inventory = opts.inventory or Fakes.NewItemContainer({ strict = opts.strict })
    local modData = opts.modData or {}
    local dead = opts.dead == true
    local accessLevel = opts.accessLevel or "None"
    local localPlayer = opts.isLocalPlayer ~= false
    local onTransmitModData = opts.onTransmitModData
    local modDataTransmitCount = 0
    local said = {}
    local obj = {
        _class = "IsoPlayer", -- @lua-helper
        _said = said, -- @lua-helper
        _modDataTransmitCount = function() return modDataTransmitCount end, -- @lua-helper
        _setOnTransmitModData = function(fn) onTransmitModData = fn end, -- @lua-helper
        getUsername = function() return username end,
        getDisplayName = function() return displayName end,
        getOnlineID = function() return onlineID end,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        setX = function(_, v) x = v end,
        setY = function(_, v) y = v end,
        setZ = function(_, v) z = v end,
        getCurrentSquare = function() return square end,
        getSquare = function() return square end,
        getInventory = function() return inventory end,
        getModData = function() return modData end,
        transmitModData = function(self)
            modDataTransmitCount = modDataTransmitCount + 1
            if type(onTransmitModData) == "function" then
                onTransmitModData(self, modData)
            end
        end,
        isDead = function() return dead end,
        isAlive = function() return not dead end,
        isLocalPlayer = function() return localPlayer end,
        getAccessLevel = function() return accessLevel end,
        Say = function(_, text) said[#said + 1] = tostring(text) end,
    }
    if opts.strict then return Fakes.Strict(obj, "IsoPlayer") end
    return obj
end

-- @b42-class characters/IsoZombie.java, characters/IsoGameCharacter.java, iso/IsoMovingObject.java, iso/IsoObject.java, core/skinnedmodel/advancedanimation/IAnimationVariableSource.java
function Fakes.NewZombie(opts)
    opts = opts or {}
    local x, y, z = opts.x or 10005, opts.y or 10005, opts.z or 0
    local square = opts.square or Fakes.NewGridSquare(x, y, z, { strict = opts.strict })
    local modData = opts.modData or {}
    local dead = opts.dead == true
    local health = opts.health or 1.0
    local onlineID = opts.onlineID or 100
    local persistentOutfitID = opts.persistentOutfitID or 1001
    local useless = opts.useless == true
    local vars = {}
    local actionState = opts.actionState or "idle"
    local onTransmitModData = opts.onTransmitModData
    local modDataTransmitCount = 0
    local hitCount = 0
    local obj = {
        _class = "IsoZombie", -- @lua-helper
        _hitCount = function() return hitCount end, -- @lua-helper
        _modDataTransmitCount = function() return modDataTransmitCount end, -- @lua-helper
        _setOnTransmitModData = function(fn) onTransmitModData = fn end, -- @lua-helper
        _setActionStateName = function(name) actionState = name end, -- @lua-helper
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        setX = function(_, v) x = v end,
        setY = function(_, v) y = v end,
        setZ = function(_, v) z = v end,
        getCurrentSquare = function() return square end,
        getSquare = function() return square end,
        getModData = function() return modData end,
        transmitModData = function(self)
            modDataTransmitCount = modDataTransmitCount + 1
            if type(onTransmitModData) == "function" then
                onTransmitModData(self, modData)
            end
        end,
        isDead = function() return dead end,
        isAlive = function() return not dead end,
        getHealth = function() return health end,
        setHealth = function(_, v) health = v; if v <= 0 then dead = true end end,
        getOnlineID = function() return onlineID end,
        getPersistentOutfitID = function() return persistentOutfitID end,
        isUseless = function() return useless end,
        setUseless = function(_, v) useless = v == true end,
        getVariableString = function(_, k) return vars[k] or "" end,
        setVariable = function(_, k, v) vars[k] = v end,
        clearVariable = function(_, k) vars[k] = nil end,
        getActionStateName = function() return actionState end,
        Hit = function(_, weapon, wielder, damageSplit, bIgnoreDamage, modDelta)
            hitCount = hitCount + 1
            return damageSplit or 0
        end,
    }
    if opts.strict then return Fakes.Strict(obj, "IsoZombie") end
    return obj
end

-- @b42-class iso/objects/IsoDeadBody.java, iso/IsoMovingObject.java, iso/IsoObject.java
function Fakes.NewDeadBody(opts)
    opts = opts or {}
    local x, y, z = opts.x or 10002, opts.y or 10002, opts.z or 0
    local square = opts.square or Fakes.NewGridSquare(x, y, z)
    local modData = opts.modData or {}
    local container = opts.container or Fakes.NewItemContainer()
    local isZed = opts.isZombie ~= false
    local reanimated = false
    local modDataTransmitCount = 0
    return {
        _class = "IsoDeadBody", -- @lua-helper
        _isReanimated = function() return reanimated end, -- @lua-helper
        _modDataTransmitCount = function() return modDataTransmitCount end, -- @lua-helper
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        getSquare = function() return square end,
        getModData = function() return modData end,
        transmitModData = function() modDataTransmitCount = modDataTransmitCount + 1 end,
        getContainer = function() return container end,
        isZombie = function() return isZed end,
        reanimate = function() reanimated = true end,
    }
end

-- @b42-class iso/IsoCell.java
function Fakes.NewCell(opts)
    opts = opts or {}
    local squares = {}
    local zombieList = Fakes.ArrayList(opts.zombies or {})
    local function key(x, y, z)
        return math.floor(x) .. ":" .. math.floor(y) .. ":" .. math.floor(z or 0)
    end
    return {
        _setSquare = function(x, y, z, sq) squares[key(x, y, z)] = sq end, -- @lua-helper
        getGridSquare = function(_, x, y, z)
            return squares[key(x, y, z)]
        end,
        getZombieList = function() return zombieList end,
    }
end

-- @b42-class iso/IsoWorld.java
function Fakes.NewWorld(opts)
    opts = opts or {}
    local cell = opts.cell or Fakes.NewCell()
    local gameMode = opts.gameMode or "Sandbox"
    local worldName = opts.world or "TestWorld"
    return {
        getCell = function() return cell end,
        getGameMode = function() return gameMode end,
        getWorld = function() return worldName end,
    }
end

local function _modStorageOpenWriter(files, name, append)
    local chunks = (append and files[name] ~= nil) and { tostring(files[name]) } or {}
    return {
        write = function(_, s) chunks[#chunks + 1] = tostring(s or "") end,
        writeln = function(_, s) chunks[#chunks + 1] = tostring(s or "") .. "\n" end,
        close = function() files[name] = table.concat(chunks) end,
    }
end

local function _modStorageOpenReader(files, name)
    local raw = files[name]
    if raw == nil then return nil end
    local lines, idx, pos, len = {}, 1, 1, #raw
    while pos <= len do
        local nl = string.find(raw, "\n", pos, true)
        local line = nl and string.sub(raw, pos, nl - 1) or string.sub(raw, pos, len)
        lines[#lines + 1] = line
        if not nl then break end
        pos = nl + 1
    end
    return {
        readLine = function() local l = lines[idx]; if l == nil then return nil end; idx = idx + 1; return l end,
        close = function() idx = #lines + 1 end,
    }
end

local function _modStorageOpenDataOutput(files, name)
    local chunks = {}
    return {
        writeInt = function(_, v) chunks[#chunks + 1] = tostring(v) end,
        flush = function() files[name] = table.concat(chunks) end,
        close = function() files[name] = table.concat(chunks) end,
    }
end

local function _modStorageOpenDataInput(files, name)
    local raw = files[name]
    if raw == nil then return nil end
    return {
        available = function() return #raw end,
        close = function() end,
    }
end

local function _modStorageListDir(files, directory)
    if type(directory) ~= "string" or directory == "" then
        error("Invalid storage file name: " .. tostring(directory))
    end
    local prefix = string.gsub(directory, "/+$", "") .. "/"
    local out, seen = {}, {}
    for path in pairs(files) do
        if string.sub(path, 1, #prefix) == prefix then
            local rest = string.sub(path, #prefix + 1)
            if rest ~= "" and not string.find(rest, "/", 1, true) and not seen[rest] then
                seen[rest] = true
                out[#out + 1] = rest
            end
        end
    end
    table.sort(out, function(a, b) return a < b end)
    return Fakes.ArrayList(out)
end

-- @b42-class Lua/ModStorage.java
function Fakes.NewModStorage(opts)
    opts = opts or {}
    local files = opts.files or {}
    local obj = {
        _class = "ModStorage", -- @lua-helper
        _files = files, -- @lua-helper
        writer = function(_, name) return _modStorageOpenWriter(files, name, false) end,
        appender = function(_, name) return _modStorageOpenWriter(files, name, true) end,
        reader = function(_, name) return _modStorageOpenReader(files, name) end,
        dataOutput = function(_, name) return _modStorageOpenDataOutput(files, name) end,
        dataInput = function(_, name) return _modStorageOpenDataInput(files, name) end,
        exists = function(_, name) return files[name] ~= nil end,
        delete = function(_, name)
            if files[name] == nil then return false end
            files[name] = nil
            return true
        end,
        list = function(_, directory) return _modStorageListDir(files, directory) end,
    }
    if opts.strict then return Fakes.Strict(obj, "ModStorage") end
    return obj
end

-- Unexposed B42 Java Alarm sound source (instanceof(alarm, "Alarm") == false in B42).
function Fakes.NewAlarm(opts)
    opts = opts or {}
    return {
        _class = "Alarm",
        _exposedToInstanceof = false,
        x = opts.x or 0,
        y = opts.y or 0,
        z = opts.z or 0,
    }
end

-- Install full PZ engine global boundary into _G.
function Fakes.Install(opts)
    opts = opts or {}
    local events = Fakes.NewEvents()
    local modData = Fakes.NewGlobalModData()
    local gameTime = Fakes.NewGameTime(opts.gameTime)
    local cell = Fakes.NewCell(opts.cell)
    local world = Fakes.NewWorld({ cell = cell, gameMode = opts.gameMode, world = opts.world })
    local players = opts.players or {}
    local activatedMods = Fakes.ArrayList(opts.activatedMods or { "PsychopatzCore" })
    local serverCommands = {}
    local clientCommands = {}
    local timestampMs = opts.timestampMs or 1000
    local serverFlag = opts.isServer == true
    local clientFlag = opts.isClient == true
    local coopHostFlag = opts.isCoopHost == true

    _G.Events = events
    _G.LuaEventManager = {
        AddEvent = function(name)
            return events._addEvent(name)
        end,
    }
    _G.ModData = modData
    _G.GlobalModData = modData
    _G.SandboxVars = opts.sandboxVars or {}
    _G.isServer = function() return serverFlag end
    _G.isClient = function() return clientFlag end
    _G.isCoopHost = function() return coopHostFlag end
    _G.getGameTime = function() return gameTime end
    _G.getWorld = function() return world end
    _G.getCell = function() return cell end
    _G.getSquare = function(x, y, z) return cell:getGridSquare(x, y, z) end
    _G.getActivatedMods = function() return activatedMods end
    _G.getPlayer = function() return players[1] end
    _G.getSpecificPlayer = function(idx) return players[(idx or 0) + 1] end
    _G.getOnlinePlayers = function() return Fakes.ArrayList(players) end
    _G.getTimestampMs = function() return timestampMs end
    _G.getText = function(k) return tostring(k) end
    _G.getTextOrNull = function(k) return nil end
    _G.ZombRand = function(a, b)
        if b ~= nil then return a end
        return 0
    end
    _G.getClassSimpleName = function(obj)
        return type(obj) == "table" and obj._class or type(obj)
    end
    _G.instanceof = function(obj, cls)
        if type(obj) ~= "table" or obj._exposedToInstanceof == false then
            return false
        end
        if obj._exposedToInstanceof ~= true and type(ExposedClasses) == "table" and obj._class and not ExposedClasses[obj._class] then
            return false
        end
        return obj._class == cls
    end
    _G.triggerEvent = function(eventName, ...)
        local ev = rawget(events, eventName)
        if ev then ev.Fire(...) end
    end
    _G.sendServerCommand = function(a, b, c, d)
        if type(a) == "string" then
            serverCommands[#serverCommands + 1] = { player = nil, module = a, command = b, args = c }
        else
            serverCommands[#serverCommands + 1] = { player = a, module = b, command = c, args = d }
        end
    end
    _G.sendClientCommand = function(a, b, c, d)
        if type(a) == "string" then
            clientCommands[#clientCommands + 1] = { player = nil, module = a, command = b, args = c }
        else
            clientCommands[#clientCommands + 1] = { player = a, module = b, command = c, args = d }
        end
    end

    return {
        events = events,
        modData = modData,
        gameTime = gameTime,
        cell = cell,
        world = world,
        players = players,
        activatedMods = activatedMods,
        serverCommands = serverCommands,
        clientCommands = clientCommands,
        setTimestampMs = function(ms) timestampMs = ms end,
        advanceMs = function(dt) timestampMs = timestampMs + dt end,
        setServerClient = function(srv, cli, coop)
            serverFlag = srv == true
            clientFlag = cli == true
            coopHostFlag = coop == true
        end,
    }
end

return Fakes
