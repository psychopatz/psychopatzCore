-- Unified Core Radio OS Actor Channel Bridge.
--
-- Lets any mod (DynamicTrading, ProjectHoomans, or future addons) register ONE
-- neutral actor channel source (`OS.RegisterActorChannelSource(id, spec)`) and
-- automatically receive:
--   1. Deterministic 200 kHz channel allocation (PsychopatzRadioFrequencies)
--   2. Unified coordinate resolution (live body OR abstract SurvivorWorld actor)
--   3. Real RF EffectiveRange & signal-bar evaluation (RadioOSSignals / PC_RadioDeviceState)
--   4. Both a SignalProvider (dial tuning / Auto Scan / CAL) AND a ContactProvider
--      (Contacts / TRD / device memory)
--   5. Unified hail dispatch through PsychopatzCore.ActorInteraction (or custom callback)
--
-- Zero split systems, zero duplicated frequency/coordinate boilerplate across mods.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RadioOS = PsychopatzCore.RadioOS or {}

local OS = PsychopatzCore.RadioOS
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Interaction = require "PsychopatzCore/Actors/PsychopatzActorInteraction"

local freqOk, Frequencies = pcall(require,
    "PsychopatzCore/Radio/RadioFrequencies/PsychopatzRadioFrequencies")
if not freqOk or type(Frequencies) ~= "table" then
    Frequencies = PsychopatzCore and PsychopatzCore.RadioFrequencies or nil
end

local coreClientOk, CoreClient = pcall(require,
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
if not coreClientOk or type(CoreClient) ~= "table" then
    CoreClient = nil
end

local Bridge = OS.ActorBridge or {}
OS.ActorBridge = Bridge

Bridge.MAX_ENTRIES = 64
Bridge.MAX_PAGE_SIZE = 12
Bridge.sources = Bridge.sources or {}
Bridge.freqCaches = Bridge.freqCaches or {}

local function sortEntryTitleAsc(a, b)
    local ta = string.lower(tostring(a.title or a.id or ""))
    local tb = string.lower(tostring(b.title or b.id or ""))
    if ta ~= tb then return ta < tb end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function validID(value)
    return type(value) == "string" and value ~= "" and #value <= 128
end

function Bridge.ResolveActorCoords(entry)
    if type(entry) ~= "table" then return nil, nil end
    if tonumber(entry.x) ~= nil and tonumber(entry.y) ~= nil then
        return tonumber(entry.x), tonumber(entry.y)
    end
    local actorID = entry.actorID and tostring(entry.actorID) or nil
    if actorID and CoreClient and type(CoreClient.GetActor) == "function" then
        local ok, actor = pcall(CoreClient.GetActor, actorID)
        local pos = ok and type(actor) == "table" and type(actor.position) == "table"
            and actor.position or nil
        if pos and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
            return tonumber(pos.x), tonumber(pos.y)
        end
    end
    return nil, nil
end

function Bridge.GetFrequencyKhz(sourceID, entryID)
    local cache = Bridge.freqCaches[tostring(sourceID or "")]
    local mhz = cache and tonumber(cache[tostring(entryID or "")]) or nil
    if not mhz then return nil end
    return math.floor(mhz * 1000 + 0.5)
end

local function allocateFrequencies(sourceID, spec, entries)
    local cache = Bridge.freqCaches[sourceID]
    if not cache then
        cache = {}
        Bridge.freqCaches[sourceID] = cache
    end
    local ids = {}
    for i = 1, #entries do
        local key = tostring(entries[i].id or "")
        if key ~= "" then ids[#ids + 1] = key end
    end
    if #ids == 0 then return cache end
    if Frequencies and type(Frequencies.AllocateUnique) == "function" then
        local allocated = Frequencies.AllocateUnique(ids, {
            minimum = tonumber(spec.minMhz) or 88.4,
            maximum = tonumber(spec.maxMhz) or 107.8,
            step = tonumber(spec.stepMhz) or 0.2,
            namespace = tostring(spec.freqNamespace or sourceID),
            existing = cache,
        }) or {}
        for key, mhz in pairs(allocated) do
            if tonumber(mhz) then cache[key] = tonumber(mhz) end
        end
    end
    return cache
end

local function evaluateSignalMeta(context, x, y, isGlobal)
    local Signals = OS and OS.Signals or nil
    if not Signals or not context then
        return { inRange = true, bars = 4, bearing = nil, distBand = nil }
    end
    if isGlobal == true or x == nil or y == nil then
        return { inRange = true, bars = 4, bearing = nil, distBand = nil }
    end
    local effRange = Signals.EffectiveRange and Signals.EffectiveRange(context) or 1500
    local p = context.player
    local px = p and type(p.getX) == "function" and tonumber(p:getX()) or 0
    local py = p and type(p.getY) == "function" and tonumber(p:getY()) or 0
    local dx, dy = x - px, y - py
    local bearing, distBand, dist = Signals.BearingAndDistance(dx, dy)
    local bars = Signals.SignalBars(dist, effRange, false)
    local condRatio = tonumber(context.conditionRatio)
    return {
        inRange = bars > 0,
        bars = bars,
        distance = dist,
        effectiveRange = effRange,
        bearing = bearing,
        distBand = distBand,
        quality = Signals.QualityLabel and Signals.QualityLabel(bars, condRatio) or nil,
    }
end

local function defaultHail(spec, entry, freqKhz, sigMeta, context)
    local MapTracking = PsychopatzCore and PsychopatzCore.MapTracking or nil
    local actorKey = tostring(entry.actorID or entry.id or "")
    if actorKey ~= "" and MapTracking and type(MapTracking.IsPinned) == "function"
        and MapTracking.IsPinned(actorKey) and type(MapTracking.RefreshExpiry) == "function"
    then
        local Signals = OS and OS.Signals or nil
        local isHam = Signals and type(Signals.IsHamContext) == "function" and Signals.IsHamContext(context) == true
        MapTracking.RefreshExpiry(actorKey, MapTracking.GetRadioTrackingDurationHours(isHam))
    end
    if type(spec.onHail) == "function" then
        return spec.onHail(entry, freqKhz, sigMeta, context)
    end
    if type(entry.onHail) == "function" then
        return entry.onHail(entry, freqKhz, sigMeta, context)
    end
    return Interaction.Request({
        domain = spec.domain or spec.id,
        targetID = entry.targetID or entry.id,
        traderID = entry.traderID,
        actorID = entry.actorID or entry.id,
        npcID = entry.npcID or entry.actorID,
        action = entry.defaultAction or "talk",
        medium = "radio",
        mode = "radio",
        displayName = entry.title,
        channelFreqKhz = freqKhz,
        signalInfo = sigMeta,
        options = entry.interactionOptions,
    })
end

Bridge._squadCheckInHandlers = Bridge._squadCheckInHandlers or {}

function OS.RegisterSquadCheckInHandler(id, fn)
    if not validID(id) or type(fn) ~= "function" then return false end
    Bridge._squadCheckInHandlers[id] = fn
    return true
end

function OS.HasSquadCheckInHandler()
    for _, fn in pairs(Bridge._squadCheckInHandlers) do
        if type(fn) == "function" then return true end
    end
    return false
end

function OS.TriggerSquadCheckIn(context, window)
    local total = 0
    local lastMsg = nil
    for _, fn in pairs(Bridge._squadCheckInHandlers) do
        if type(fn) == "function" then
            local ok, count, msg = pcall(fn, context, window)
            if ok then
                total = total + (tonumber(count) or 0)
                if type(msg) == "string" and msg ~= "" then lastMsg = msg end
            end
        end
    end
    return total, lastMsg
end

function OS.RegisterActorChannelSource(id, spec)
    if not validID(id) or type(spec) ~= "table"
        or not validID(spec.ownerModID)
        or type(spec.listActors) ~= "function"
    then
        return false, "invalid_actor_channel_source"
    end
    spec.id = id
    Bridge.sources[id] = spec

    local signalPrefix = tostring(spec.signalPrefix or (id .. ":"))
    local defaultActionID = tostring(spec.hailActionID or (id .. ":hail"))
    local defaultActionLabel = tostring(spec.hailActionLabel or "Hail")

    if spec.registerSignals ~= false and type(OS.RegisterSignalProvider) == "function" then
        if OS.UnregisterSignalProvider then OS.UnregisterSignalProvider(id) end
        OS.RegisterSignalProvider({
            id = id,
            ownerModID = spec.ownerModID,
            order = tonumber(spec.signalOrder or spec.order) or 35,
            list = function(context)
                if type(spec.isAvailable) == "function" then
                    local okA, avail = pcall(spec.isAvailable, context)
                    if not okA or avail == false then return {} end
                end
                local okL, entries = pcall(spec.listActors, context, { purpose = "signals" })
                if not okL or type(entries) ~= "table" or #entries == 0 then return {} end
                local capped = {}
                for i = 1, math.min(#entries, Bridge.MAX_ENTRIES) do
                    if type(entries[i]) == "table" and entries[i].id ~= nil then
                        capped[#capped + 1] = entries[i]
                    end
                end
                local cache = allocateFrequencies(id, spec, capped)
                local signals = {}
                for i = 1, #capped do
                    local entry = capped[i]
                    local key = tostring(entry.id)
                    local mhz = tonumber(entry.freqMhz) or tonumber(cache[key])
                    local freqKhz = tonumber(entry.freqKhz) or (mhz and math.floor(mhz * 1000 + 0.5))
                    if freqKhz and freqKhz > 0 then
                        local x, y = Bridge.ResolveActorCoords(entry)
                        local isGlobal = entry.global == true or (x == nil or y == nil)
                        signals[#signals + 1] = {
                            id = signalPrefix .. key,
                            freqKhz = freqKhz,
                            persistence = tostring(entry.persistence or "persistent"),
                            priority = tonumber(entry.priority or spec.signalPriority) or 95,
                            category = tostring(entry.category or spec.category or "actor"),
                            title = tostring(entry.title or key),
                            subtitle = entry.subtitle and tostring(entry.subtitle) or nil,
                            x = x,
                            y = y,
                            global = isGlobal,
                            identified = entry.identified == true,
                            canSave = entry.canSave ~= false,
                            onSaveCheck = entry.onSaveCheck or spec.onSaveCheck,
                            onLock = entry.onLock or spec.onLock,
                            onContact = function(ctx, _win, sig)
                                return defaultHail(spec, entry, freqKhz, sig, ctx)
                            end,
                        }
                    end
                end
                return signals
            end,
        })
    end

    if spec.registerContacts ~= false and type(OS.RegisterContactProvider) == "function" then
        if OS.UnregisterContactProvider then OS.UnregisterContactProvider(id) end
        OS.RegisterContactProvider({
            id = id,
            ownerModID = spec.ownerModID,
            order = tonumber(spec.contactOrder or spec.order) or 35,
            isAvailable = function(context)
                if type(spec.isAvailable) == "function" then
                    local okA, avail = pcall(spec.isAvailable, context)
                    return okA and avail ~= false
                end
                return true
            end,
            list = function(_, page, context)
                local okL, entries = pcall(spec.listActors, context, { purpose = "contacts" })
                if not okL or type(entries) ~= "table" then
                    return { contacts = {}, total = 0 }
                end
                local rows = {}
                local capped = {}
                for i = 1, math.min(#entries, Bridge.MAX_ENTRIES) do
                    if type(entries[i]) == "table" and entries[i].id ~= nil then
                        capped[#capped + 1] = entries[i]
                    end
                end
                local cache = allocateFrequencies(id, spec, capped)
                for i = 1, #capped do
                    local entry = capped[i]
                    local key = tostring(entry.id)
                    local mhz = tonumber(entry.freqMhz) or tonumber(cache[key])
                    local freqKhz = tonumber(entry.freqKhz) or (mhz and math.floor(mhz * 1000 + 0.5))
                    local x, y = Bridge.ResolveActorCoords(entry)
                    local sigMeta = evaluateSignalMeta(context, x, y, entry.global == true)
                    local statusText = tostring(entry.status or "READY")
                    if spec.enforceRangeInContacts == true and not sigMeta.inRange then
                        statusText = "OUT OF RANGE"
                    elseif sigMeta.bearing and sigMeta.bearing ~= "HERE" and sigMeta.distBand then
                        statusText = statusText .. " (" .. tostring(sigMeta.bearing) .. " " .. tostring(sigMeta.distBand) .. ")"
                    end
                    local actions = entry.actions
                    if type(actions) ~= "table" or #actions == 0 then
                        actions = {
                            {
                                id = defaultActionID,
                                label = defaultActionLabel,
                            },
                        }
                    end
                    rows[#rows + 1] = {
                        id = key,
                        title = tostring(entry.title or key),
                        status = statusText,
                        freqKhz = freqKhz,
                        inRange = sigMeta.inRange,
                        bars = sigMeta.bars,
                        bearing = sigMeta.bearing,
                        distBand = sigMeta.distBand,
                        category = tostring(entry.category or spec.category or "contact"),
                        marketEvents = entry.marketEvents,
                        portraitDescriptor = entry.portraitDescriptor,
                        actions = actions,
                        capabilities = entry.capabilities or {
                            remote = true,
                            talk = true,
                            actorID = entry.actorID,
                            inRange = sigMeta.inRange,
                        },
                        providerData = entry.providerData,
                    }
                end
                PCUtil.sort(rows, sortEntryTitleAsc)
                page = type(page) == "table" and page or {}
                local offset = math.max(0, math.floor(tonumber(page.offset) or 0))
                local limit = math.max(1, math.min(Bridge.MAX_PAGE_SIZE,
                    math.floor(tonumber(page.limit) or Bridge.MAX_PAGE_SIZE)))
                local out = {}
                for idx = offset + 1, math.min(#rows, offset + limit) do
                    out[#out + 1] = rows[idx]
                end
                return {
                    contacts = out,
                    total = #rows,
                    nextOffset = (offset + #out < #rows) and (offset + #out) or nil,
                }
            end,
            invoke = function(_, contactID, actionID, snapshot, context)
                local okL, entries = pcall(spec.listActors, context, { purpose = "invoke", contactID = contactID })
                local target = nil
                if okL and type(entries) == "table" then
                    for i = 1, #entries do
                        if type(entries[i]) == "table" and tostring(entries[i].id) == tostring(contactID) then
                            target = entries[i]
                            break
                        end
                    end
                end
                if not target then return false, "contact_unavailable" end
                local freqKhz = tonumber(target.freqKhz) or Bridge.GetFrequencyKhz(id, contactID)
                local x, y = Bridge.ResolveActorCoords(target)
                local sigMeta = evaluateSignalMeta(context, x, y, target.global == true)
                sigMeta.freqKhz = freqKhz
                if spec.enforceRangeInContacts == true and not sigMeta.inRange then
                    return false, "radio_out_of_range"
                end
                if type(spec.onInvoke) == "function" then
                    return spec.onInvoke(target, actionID, freqKhz, sigMeta, snapshot, context)
                end
                return defaultHail(spec, target, freqKhz, sigMeta, context)
            end,
            onRefresh = spec.onRefresh,
        })
    end

    return true
end

function OS.UnregisterActorChannelSource(id)
    id = tostring(id or "")
    Bridge.sources[id] = nil
    Bridge.freqCaches[id] = nil
    if OS.UnregisterSignalProvider then OS.UnregisterSignalProvider(id) end
    if OS.UnregisterContactProvider then OS.UnregisterContactProvider(id) end
    return true
end

return Bridge
