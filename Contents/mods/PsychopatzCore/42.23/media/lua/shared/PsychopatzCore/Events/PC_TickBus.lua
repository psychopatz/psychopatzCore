-- Single-authority event dispatchers for high-frequency PZ Lua events.
-- Consolidates multiple OnTick / OnPreUIDraw / OnZombieUpdate / LoadGridsquare
-- listeners into one Events.*.Add callback per bus, avoiding Event.java O(K^2)
-- scans and per-listener GameProfiler.profile("Lua - " + name) allocations.
PsychopatzCore = PsychopatzCore or {}

local Util = require "PsychopatzCore/Collections/PC_Util"

local function compareSubscriber(left, right)
    if left.priority ~= right.priority then
        return left.priority < right.priority
    end
    return left.id < right.id
end

local function createBus(eventName)
    local bus = {
        eventName = eventName,
        _byId = {},
        _order = {},
        _dirty = false,
        _attached = false,
        _attachedEvent = nil,
        _dispatcher = nil,
    }

    local function rebuildOrder()
        local order = bus._order
        local count = 0
        for _, entry in pairs(bus._byId) do
            count = count + 1
            order[count] = entry
        end
        Util.clearArray(order, count + 1)
        if count > 1 then
            Util.sort(order, compareSubscriber)
        end
        bus._dirty = false
        return order
    end

    local function dispatch(...)
        if bus._dirty then rebuildOrder() end
        local order = bus._order
        local count = #order
        if count == 0 then return 0 end
        local invoked = 0
        for i = 1, count do
            local entry = order[i]
            if entry and entry.removed ~= true then
                local active = true
                if entry.isActive then
                    active = entry.isActive() == true
                end
                if active then
                    if entry.safeBoundary == true then
                        Util.safeBoundary("TickBus." .. eventName .. ":" .. entry.id, entry.fn, ...)
                    else
                        entry.fn(...)
                    end
                    invoked = invoked + 1
                end
            end
        end
        return invoked
    end

    bus._dispatcher = dispatch

    local function ensureAttached()
        local ev = Events and Events[eventName] or nil
        if not ev or type(ev.Add) ~= "function" then return false end
        if bus._attached and bus._attachedEvent == ev then
            return true
        end
        if type(ev.Remove) == "function" then
            ev.Remove(dispatch)
        end
        ev.Add(dispatch)
        bus._attached = true
        bus._attachedEvent = ev
        return true
    end

    local function detachIfEmpty()
        for _ in pairs(bus._byId) do
            return false
        end
        local ev = bus._attachedEvent or (Events and Events[eventName] or nil)
        if bus._attached and ev and type(ev.Remove) == "function" then
            ev.Remove(dispatch)
        end
        bus._attached = false
        bus._attachedEvent = nil
        return true
    end

    function bus.Subscribe(id, fn, opts)
        id = tostring(id or "")
        if id == "" or type(fn) ~= "function" then return false end
        opts = type(opts) == "table" and opts or nil
        local existing = bus._byId[id]
        if existing then
            existing.fn = fn
            existing.priority = (opts and tonumber(opts.priority)) or existing.priority or 100
            existing.isActive = opts and type(opts.isActive) == "function" and opts.isActive or nil
            existing.safeBoundary = opts and opts.safeBoundary == true or false
            existing.removed = false
            bus._dirty = true
        else
            bus._byId[id] = {
                id = id,
                fn = fn,
                priority = (opts and tonumber(opts.priority)) or 100,
                isActive = opts and type(opts.isActive) == "function" and opts.isActive or nil,
                safeBoundary = opts and opts.safeBoundary == true or false,
                removed = false,
            }
            bus._dirty = true
        end
        ensureAttached()
        return true
    end

    function bus.Unsubscribe(id)
        id = tostring(id or "")
        local existing = bus._byId[id]
        if not existing then return false end
        existing.removed = true
        bus._byId[id] = nil
        bus._dirty = true
        detachIfEmpty()
        return true
    end

    function bus.Has(id)
        return bus._byId[tostring(id or "")] ~= nil
    end

    function bus.Count()
        local c = 0
        for _ in pairs(bus._byId) do c = c + 1 end
        return c
    end

    function bus.Pump(...)
        return dispatch(...)
    end

    function bus.Reset()
        for id, entry in pairs(bus._byId) do
            entry.removed = true
            bus._byId[id] = nil
        end
        Util.clearArray(bus._order, 1)
        bus._dirty = false
        detachIfEmpty()
    end

    return bus
end

PsychopatzCore.TickBus = PsychopatzCore.TickBus or createBus("OnTick")
PsychopatzCore.RenderBus = PsychopatzCore.RenderBus or createBus("OnPreUIDraw")
PsychopatzCore.ZombieUpdateBus = PsychopatzCore.ZombieUpdateBus or createBus("OnZombieUpdate")
PsychopatzCore.ChunkLoadBus = PsychopatzCore.ChunkLoadBus or createBus("LoadGridsquare")

return {
    TickBus = PsychopatzCore.TickBus,
    RenderBus = PsychopatzCore.RenderBus,
    ZombieUpdateBus = PsychopatzCore.ZombieUpdateBus,
    ChunkLoadBus = PsychopatzCore.ChunkLoadBus,
    CreateBus = createBus,
}
