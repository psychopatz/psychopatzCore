-- Pin normalization, ModData persistence, hydration, and expiration pruning for MapTracking.
-- Loaded by PsychopatzMapTracking.lua; attaches persistence APIs to PsychopatzCore.MapTracking.

PsychopatzCore = PsychopatzCore or {}
local Tracking = PsychopatzCore.MapTracking or {}
PsychopatzCore.MapTracking = Tracking
local I = Tracking.Internal

local trim = I.trim
local notifyChange = I.notifyChange

local function normalizePinSpec(specOrID, options)
    options = type(options) == "table" and options or {}
    local raw
    if type(specOrID) == "table" then
        raw = specOrID
    else
        local key = trim(specOrID)
        if key == "" then return nil end
        raw = {
            id = key,
            kind = options.kind or "actor",
            actorID = (options.kind == nil or options.kind == "actor") and key or options.actorID,
        }
    end
    local id = trim(raw.id or raw.actorID)
    if id == "" then return nil end
    local kind = string.lower(trim(raw.kind or options.kind or (raw.actorID and "actor" or "objective")))
    if kind ~= "actor" and kind ~= "objective" and kind ~= "waypoint" and kind ~= "event" then
        kind = "objective"
    end
    local actorID = kind == "actor" and trim(raw.actorID or id) or (raw.actorID and trim(raw.actorID) or nil)
    local category = string.lower(trim(raw.category or options.category or (kind == "actor" and "survivor" or kind)))
    if category == "" then category = (kind == "actor" and "survivor" or kind) end
    local pinnedBy = string.lower(trim(raw.pinnedBy or options.pinnedBy or "manual"))
    if pinnedBy == "" then pinnedBy = "manual" end
    return {
        id = id,
        kind = kind,
        actorID = actorID,
        category = category,
        label = raw.label or options.label or nil,
        subtitle = raw.subtitle or options.subtitle or nil,
        status = raw.status or options.status or nil,
        x = tonumber(raw.x ~= nil and raw.x or options.x),
        y = tonumber(raw.y ~= nil and raw.y or options.y),
        z = tonumber(raw.z ~= nil and raw.z or options.z) or 0,
        color = raw.color or options.color or nil,
        frequencyKhz = tonumber(raw.frequencyKhz ~= nil and raw.frequencyKhz or options.frequencyKhz),
        pinnedBy = pinnedBy,
        expiresAtHours = tonumber(raw.expiresAtHours ~= nil and raw.expiresAtHours or options.expiresAtHours),
        meta = type(raw.meta) == "table" and raw.meta or (type(options.meta) == "table" and options.meta or nil),
    }
end

local function currentWorldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        local ok, h = pcall(sig.GetWorldAgeHours)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    if type(getGameTime) == "function" then
        local okG, gt = pcall(getGameTime)
        if okG and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, h = pcall(gt.getWorldAgeHours, gt)
            if okH and tonumber(h) ~= nil then return tonumber(h) end
        end
    end
    return nil
end

local function localPlayer(override)
    if override then return override end
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function playerModData(player)
    local p = localPlayer(player)
    if not p or type(p.getModData) ~= "function" then return nil, nil end
    local ok, md = pcall(p.getModData, p)
    if ok and type(md) == "table" then return md, p end
    return nil, p
end

local function serializePin(pin)
    if type(pin) ~= "table" or not pin.id then return nil end
    local out = {
        id = tostring(pin.id),
        kind = tostring(pin.kind or "actor"),
        actorID = pin.actorID and tostring(pin.actorID) or nil,
        category = tostring(pin.category or "survivor"),
        label = pin.label and tostring(pin.label) or nil,
        subtitle = pin.subtitle and tostring(pin.subtitle) or nil,
        status = pin.status and tostring(pin.status) or nil,
        x = tonumber(pin.x),
        y = tonumber(pin.y),
        z = tonumber(pin.z) or 0,
        frequencyKhz = tonumber(pin.frequencyKhz),
        pinnedBy = tostring(pin.pinnedBy or "manual"),
        expiresAtHours = tonumber(pin.expiresAtHours),
    }
    if type(pin.color) == "table" then
        out.color = {
            r = tonumber(pin.color.r) or 0.45,
            g = tonumber(pin.color.g) or 1.0,
            b = tonumber(pin.color.b) or 0.55,
            a = tonumber(pin.color.a) or 1.0,
        }
    end
    if type(pin.meta) == "table" then
        local m = {}
        for k, v in pairs(pin.meta) do
            if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then
                m[k] = v
            end
        end
        out.meta = m
    end
    return out
end

function Tracking.SaveToPlayer(player)
    if Tracking._hydrating == true then return false end
    local md = playerModData(player)
    if not md then return false end
    local nowH = currentWorldAgeHours()
    local savedPins = {}
    for i = 1, #Tracking._order do
        local pin = Tracking._pins[Tracking._order[i]]
        if pin and not Tracking.IsAutoManaged(pin) then
            local expired = pin.expiresAtHours ~= nil and nowH ~= nil and nowH > 0 and nowH >= pin.expiresAtHours
                and pin.pinnedBy ~= "manual"
            if not expired then
                local copy = serializePin(pin)
                if copy then savedPins[#savedPins + 1] = copy end
            end
        end
    end
    md[Tracking.MODDATA_KEY] = {
        v = Tracking.SCHEMA_VERSION,
        focusID = Tracking._focusID,
        navPinID = Tracking._persistedNavPinID,
        pins = savedPins,
    }
    return true
end

function Tracking.HydrateFromPlayer(player, force)
    local md, p = playerModData(player)
    if not md or not p then return 0 end
    if force ~= true and Tracking._hydratedPlayer == p then return 0 end
    Tracking._hydratedPlayer = p
    local store = md[Tracking.MODDATA_KEY]
    if type(store) ~= "table" or type(store.pins) ~= "table" then return 0 end

    Tracking._hydrating = true
    local restored = 0
    local nowH = currentWorldAgeHours()
    for i = 1, #store.pins do
        local raw = store.pins[i]
        if type(raw) == "table" and raw.id then
            local exp = tonumber(raw.expiresAtHours)
            local expired = exp ~= nil and nowH ~= nil and nowH > 0 and nowH >= exp
                and tostring(raw.pinnedBy or "") ~= "manual"
            if not expired and not Tracking._pins[tostring(raw.id)] then
                local pin = normalizePinSpec(raw)
                if pin then
                    Tracking._pins[pin.id] = pin
                    Tracking._order[#Tracking._order + 1] = pin.id
                    restored = restored + 1
                end
            end
        end
    end
    if store.focusID and Tracking._pins[tostring(store.focusID)] then
        Tracking._focusID = tostring(store.focusID)
    end
    if store.navPinID and tostring(store.navPinID) ~= "" then
        Tracking._persistedNavPinID = tostring(store.navPinID)
    end
    Tracking._hydrating = false
    if restored > 0 then
        notifyChange("hydrated", nil)
    end
    return restored
end

function Tracking.SetPersistedNavPin(pinID, player)
    Tracking._persistedNavPinID = (pinID and tostring(pinID) ~= "") and tostring(pinID) or nil
    Tracking.SaveToPlayer(player)
    return true
end

function Tracking.GetPersistedNavPin(player)
    Tracking.HydrateFromPlayer(player, false)
    return Tracking._persistedNavPinID
end

local function ensureHydrated(player)
    if Tracking._hydrating == true then return end
    local p = localPlayer(player)
    if p and Tracking._hydratedPlayer ~= p then
        Tracking.HydrateFromPlayer(p, false)
    end
end

function Tracking.PruneExpired(nowHours)
    ensureHydrated()
    local nowH = tonumber(nowHours) or currentWorldAgeHours()
    if nowH == nil or nowH <= 0 then return 0 end
    local removed = 0
    for i = #Tracking._order, 1, -1 do
        local id = Tracking._order[i]
        local pin = Tracking._pins[id]
        if pin and pin.expiresAtHours ~= nil and nowH >= pin.expiresAtHours
            and pin.pinnedBy ~= "manual"
        then
            Tracking._pins[id] = nil
            table.remove(Tracking._order, i)
            if Tracking._focusID == id then Tracking._focusID = nil end
            removed = removed + 1
        end
    end
    if removed > 0 then
        if Tracking._focusID == nil then
            Tracking._focusID = Tracking._order[#Tracking._order] or nil
        end
        Tracking.SaveToPlayer()
        notifyChange("expired", nil)
    end
    return removed
end

I.normalizePinSpec = normalizePinSpec
I.currentWorldAgeHours = currentWorldAgeHours
I.localPlayer = localPlayer
I.ensureHydrated = ensureHydrated

return Tracking
