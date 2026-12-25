-- Unified Scannable Ephemeral Radio Signal Bus for PsychopatzCore.
-- Manages bounded FM intercepts (88.4-107.8 MHz), TTL pruning, sync, and
-- Radio OS SignalProvider registration. Kahlua2-safe Lua 5.1.

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Frequencies = require "PsychopatzCore/Radio/RadioFrequencies/PsychopatzRadioFrequencies"

PsychopatzCore = PsychopatzCore or {}
local Ephemeral = PsychopatzCore.RadioEphemeralSignals or {}
PsychopatzCore.RadioEphemeralSignals = Ephemeral

Ephemeral.SCHEMA_VERSION = 1
Ephemeral.PROVIDER_ID = "psychopatzcore:ephemeral_signals"
Ephemeral.COMMAND_SYNC = "RadioEphemeralSync"
Ephemeral.COMMAND_REQUEST = "RadioEphemeralRequest"
Ephemeral.COMMAND_INTERCEPT = "RadioEphemeralIntercept"
Ephemeral.MAX_ACTIVE = 12
Ephemeral.DEFAULT_TTL_HOURS = 3.0

Ephemeral._signals = Ephemeral._signals or {}
Ephemeral._freqCache = Ephemeral._freqCache or {}
Ephemeral._clientListeners = Ephemeral._clientListeners or {}
Ephemeral._serverListeners = Ephemeral._serverListeners or {}
Ephemeral._interactiveHandlers = Ephemeral._interactiveHandlers or {}
Ephemeral._serial = tonumber(Ephemeral._serial) or 0
Ephemeral._revision = tonumber(Ephemeral._revision) or 0
Ephemeral._serverHooksInstalled = Ephemeral._serverHooksInstalled == true
Ephemeral._clientHooksInstalled = Ephemeral._clientHooksInstalled == true
Ephemeral._signalProviderRegistered = Ephemeral._signalProviderRegistered == true

Ephemeral.Internal = Ephemeral.Internal or {}
local I = Ephemeral.Internal

function I.commandModule()
    return (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
end

function I.transportModule()
    local t = PsychopatzCore and PsychopatzCore.Transport or nil
    if t then return t end
    local ok, loaded = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
    return (ok and type(loaded) == "table") and loaded or nil
end

function I.runtimeRole()
    local r = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if r then return r end
    local ok, loaded = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
    return (ok and type(loaded) == "table") and loaded or nil
end

function I.currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function worldAgeHours(override)
    if tonumber(override) ~= nil then return math.max(0, tonumber(override)) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return math.max(0, tonumber(sig.GetWorldAgeHours()) or 0)
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        local ok, hrs = pcall(gt.getWorldAgeHours, gt)
        if ok and tonumber(hrs) ~= nil then return math.max(0, tonumber(hrs)) end
    end
    return 0
end

local function sortOldestFirst(a, b)
    local pa, pb = tonumber(a.priority) or 30, tonumber(b.priority) or 30
    if pa ~= pb then return pa < pb end
    local ca, cb = tonumber(a.createdAtHours) or 0, tonumber(b.createdAtHours) or 0
    if ca ~= cb then return ca < cb end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function sortPriorityDesc(a, b)
    local pa, pb = tonumber(a.priority) or 30, tonumber(b.priority) or 30
    if pa ~= pb then return pa > pb end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function stripStaticTags(raw)
    local txt = tostring(raw or "")
    txt = string.gsub(txt, "<[^>]+>", "")
    txt = string.gsub(txt, "^%s+", "")
    txt = string.gsub(txt, "%s+$", "")
    return txt
end

local function normalizeLines(rawLines, fallbackText)
    local out = {}
    if type(rawLines) == "table" then
        for i = 1, math.min(#rawLines, 8) do
            local item = rawLines[i]
            if type(item) == "string" then
                local clean = stripStaticTags(item)
                if clean ~= "" then out[#out + 1] = { text = clean, speakerRole = "primary" } end
            elseif type(item) == "table" then
                local clean = stripStaticTags(item.text)
                if clean ~= "" then
                    out[#out + 1] = {
                        text = clean,
                        speakerRole = item.speakerRole and tostring(item.speakerRole) or "primary",
                        speakerNPCID = item.speakerNPCID and tostring(item.speakerNPCID) or nil,
                    }
                end
            end
        end
    elseif type(rawLines) == "string" then
        local clean = stripStaticTags(rawLines)
        if clean ~= "" then out[1] = { text = clean, speakerRole = "primary" } end
    end
    if #out == 0 and type(fallbackText) == "string" then
        local clean = stripStaticTags(fallbackText)
        if clean ~= "" then out[1] = { text = clean, speakerRole = "primary" } end
    end
    return out
end

local function allocateFrequencyKhz(sigID)
    local existing = Ephemeral._freqCache[sigID]
    if tonumber(existing) then return math.floor(tonumber(existing) * 1000 + 0.5) end
    local keys = {}
    for k in pairs(Ephemeral._signals) do keys[#keys + 1] = k end
    keys[#keys + 1] = sigID
    local alloc = Frequencies and type(Frequencies.AllocateUnique) == "function"
        and Frequencies.AllocateUnique(keys, {
            minimum = 88.4, maximum = 107.8, step = 0.2,
            namespace = "psychopatzcore:ephemeral_signals", existing = Ephemeral._freqCache,
        }) or {}
    for k, mhz in pairs(alloc) do
        if tonumber(mhz) then Ephemeral._freqCache[k] = tonumber(mhz) end
    end
    local mhz = tonumber(Ephemeral._freqCache[sigID]) or 91.6
    return math.floor(mhz * 1000 + 0.5)
end

do local _m = require "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals_Session"; _m.attach(Ephemeral) end

function Ephemeral.ExportSnapshot(nowHours)
    Ephemeral.PruneExpired(nowHours)
    local list = {}
    for _, entry in pairs(Ephemeral._signals) do list[#list + 1] = entry end
    PCUtil.sort(list, sortPriorityDesc)
    return { schemaVersion = Ephemeral.SCHEMA_VERSION, revision = Ephemeral._revision, signals = list }
end

function Ephemeral.BroadcastSync(targetPlayer)
    local role = I.runtimeRole()
    if role and type(role.AllowsServerCode) == "function" and not role.AllowsServerCode() then return false end
    local transport = I.transportModule()
    if not transport or type(transport.SendToClient) ~= "function" then return false end
    return transport.SendToClient(targetPlayer, I.commandModule(), Ephemeral.COMMAND_SYNC, Ephemeral.ExportSnapshot(), {
        immediate = not transport.HasTickLoop(),
    }) == true
end

function Ephemeral.PruneExpired(nowHours)
    local now, removed = worldAgeHours(nowHours), 0
    for id, entry in pairs(Ephemeral._signals) do
        local exp = tonumber(entry and entry.expiresAtHours)
        if exp and exp > 0 and now >= exp then
            Ephemeral._signals[id], Ephemeral._freqCache[id] = nil, nil
            removed = removed + 1
        end
    end
    if removed > 0 then Ephemeral._revision = Ephemeral._revision + 1 end
    return removed
end

function Ephemeral.Publish(spec, nowHours)
    if type(spec) ~= "table" then return nil, "ephemeral_spec_required" end
    Ephemeral.InstallServerHooks()
    local now = worldAgeHours(nowHours)
    Ephemeral.PruneExpired(now)

    Ephemeral._serial = (tonumber(Ephemeral._serial) or 0) + 1
    local id = tostring(spec.id or ("eph:" .. tostring(spec.ownerModID or "core") .. ":" .. tostring(Ephemeral._serial)))
    if not Ephemeral._signals[id] and countMap(Ephemeral._signals) >= Ephemeral.MAX_ACTIVE then
        local existing = {}
        for _, row in pairs(Ephemeral._signals) do existing[#existing + 1] = row end
        PCUtil.sort(existing, sortOldestFirst)
        if existing[1] then
            Ephemeral._signals[existing[1].id], Ephemeral._freqCache[existing[1].id] = nil, nil
        end
    end

    local lines = normalizeLines(spec.lines, spec.text or spec.summary)
    if #lines == 0 then return nil, "ephemeral_lines_required" end
    local ttl = math.max(0.25, tonumber(spec.ttlHours) or Ephemeral.DEFAULT_TTL_HOURS)
    local freqKhz = tonumber(spec.freqKhz) or allocateFrequencyKhz(id)
    local x, y = tonumber(spec.x), tonumber(spec.y)
    local cleanSummary = stripStaticTags(spec.summary)
    if cleanSummary == "" then cleanSummary = lines[1].text end

    local entry = {
        id = id, ownerModID = tostring(spec.ownerModID or "PsychopatzCore"),
        category = tostring(spec.category or "chatter"),
        kind = tostring(spec.kind or spec.category or "chatter"),
        title = tostring(spec.title or cleanSummary), summary = cleanSummary,
        lines = lines, freqKhz = math.floor(freqKhz),
        x = x, y = y, z = tonumber(spec.z) or 0,
        global = spec.global == true or (x == nil or y == nil),
        priority = math.floor(tonumber(spec.priority) or 30),
        xpBase = tonumber(spec.xpBase) or 6,
        createdAtHours = now, expiresAtHours = now + ttl,
        consumeOnLock = spec.consumeOnLock == true,
        speakerNPCID = spec.speakerNPCID and tostring(spec.speakerNPCID) or nil,
        secondarySpeakerNPCID = spec.secondarySpeakerNPCID and tostring(spec.secondarySpeakerNPCID) or nil,
        payload = type(spec.payload) == "table" and spec.payload or nil,
    }
    Ephemeral._signals[id] = entry
    Ephemeral._revision = Ephemeral._revision + 1
    Ephemeral.BroadcastSync(nil)
    return entry
end

function Ephemeral.Remove(id)
    id = tostring(id or "")
    if not Ephemeral._signals[id] then return false end
    Ephemeral._signals[id], Ephemeral._freqCache[id] = nil, nil
    Ephemeral._revision = Ephemeral._revision + 1
    Ephemeral.BroadcastSync(nil)
    return true
end

function Ephemeral.Get(id) return Ephemeral._signals[tostring(id or "")] end

function Ephemeral.List(nowHours)
    Ephemeral.PruneExpired(nowHours)
    local out = {}
    for _, entry in pairs(Ephemeral._signals) do out[#out + 1] = entry end
    PCUtil.sort(out, sortPriorityDesc)
    return out
end

function Ephemeral.RegisterRadioOSSignalProvider()
    local OS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    if not OS or type(OS.RegisterSignalProvider) ~= "function" then return false end
    if Ephemeral._signalProviderRegistered then return true end
    Ephemeral._signalProviderRegistered = true
    OS.RegisterSignalProvider({
        id = Ephemeral.PROVIDER_ID, ownerModID = "PsychopatzCore", order = 60,
        list = function()
            local list, out = Ephemeral.List(), {}
            for i = 1, #list do
                local entry = list[i]
                out[#out + 1] = {
                    id = entry.id, freqKhz = entry.freqKhz, persistence = "ephemeral",
                    priority = entry.priority, category = entry.category,
                    title = entry.title, subtitle = entry.summary,
                    x = entry.x, y = entry.y, global = entry.global == true,
                    canSave = false, xpBase = entry.xpBase,
                    onLock = function(ctx, win, sig) Ephemeral.NotifyIntercepted(entry, ctx, win, sig) end,
                    onContact = function(ctx, win, sig) return Ephemeral.NotifyIntercepted(entry, ctx, win, sig) end,
                }
            end
            return out
        end,
    })
    return true
end

function Ephemeral.InstallServerHooks()
    if Ephemeral._serverHooksInstalled then return true end
    local role = I.runtimeRole()
    if role and type(role.AllowsServerCode) == "function" and not role.AllowsServerCode() then return false end
    local transport = I.transportModule()
    if not transport or type(transport.RegisterServerHandler) ~= "function" then return false end
    transport.RegisterServerHandler(I.commandModule(), Ephemeral.COMMAND_REQUEST, function(player)
        Ephemeral.BroadcastSync(player)
    end)
    transport.RegisterServerHandler(I.commandModule(), Ephemeral.COMMAND_INTERCEPT, function(player, args)
        Ephemeral.HandleServerIntercept(player, args)
    end)
    Ephemeral._serverHooksInstalled = true
    return true
end

function Ephemeral.InstallClientHooks()
    if Ephemeral._clientHooksInstalled then return true end
    local role = I.runtimeRole()
    if role and type(role.AllowsClientCode) == "function" and not role.AllowsClientCode() then return false end
    local transport = I.transportModule()
    if not transport or type(transport.RegisterClientHandler) ~= "function" then return false end
    transport.RegisterClientHandler(I.commandModule(), Ephemeral.COMMAND_SYNC, function(args)
        Ephemeral.HandleClientSync(args)
    end)
    Ephemeral._clientHooksInstalled = true
    return true
end

function Ephemeral.ResetSession()
    Ephemeral._signals, Ephemeral._freqCache, Ephemeral._revision = {}, {}, 0
    return true
end

function Ephemeral.ResetForTests()
    Ephemeral.ResetSession()
    Ephemeral._clientListeners, Ephemeral._serverListeners, Ephemeral._interactiveHandlers = {}, {}, {}
    Ephemeral._serial = 0
    Ephemeral._serverHooksInstalled, Ephemeral._clientHooksInstalled = false, false
    Ephemeral._signalProviderRegistered = false
    return true
end

if Events and not Ephemeral._lifecycleHooked then
    Ephemeral._lifecycleHooked = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(Ephemeral.ResetSession)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(Ephemeral.ResetSession)
    end
    if Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
        Events.OnCreatePlayer.Add(function(_, player)
            local role = I.runtimeRole()
            if role and type(role.IsPureClient) == "function" and role.IsPureClient() then
                Ephemeral.InstallClientHooks()
                local transport = I.transportModule()
                if transport and type(transport.SendToAuthority) == "function" and player then
                    transport.SendToAuthority(I.commandModule(), Ephemeral.COMMAND_REQUEST, {}, player)
                end
            end
        end)
    end
end

return Ephemeral
