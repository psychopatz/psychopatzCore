-- Unified Scannable Ephemeral Radio Signal Bus for PsychopatzCore.
--
-- Single cross-mod mechanism for temporary, scannable FM radio intercepts
-- (SOS distress calls, off-camera skirmishes, caravan/looter sightings,
-- unlocated settlement chatter, ambient static filler, market alerts, etc.).
--
-- Design contract:
--   * No permanent "Open World Band" preset needed: ephemeral signals sit on
--     non-colliding FM frequencies (88.4–107.8 MHz) so Radio OS Auto Scan and
--     manual VFO tuning reward Tracking skill with live intel & atmosphere.
--   * SP loopback & Dedicated MP share ONE PC_Transport sync/intercept path.
--   * Core owns only the bounded bus, frequency allocation, TTL pruning, and
--     Radio OS SignalProvider bridge; gameplay mods supply all content & policy.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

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

local function commandModule()
    return (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
end

local function transportModule()
    local t = PsychopatzCore and PsychopatzCore.Transport or nil
    if t then return t end
    local ok, loaded = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function runtimeRole()
    local r = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if r then return r end
    local ok, loaded = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
    return (ok and type(loaded) == "table") and loaded or nil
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

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function sortOldestFirst(a, b)
    local pa = tonumber(a.priority) or 30
    local pb = tonumber(b.priority) or 30
    if pa ~= pb then return pa < pb end
    local ca = tonumber(a.createdAtHours) or 0
    local cb = tonumber(b.createdAtHours) or 0
    if ca ~= cb then return ca < cb end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function sortPriorityDesc(a, b)
    local pa = tonumber(a.priority) or 30
    local pb = tonumber(b.priority) or 30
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
                if clean ~= "" then
                    out[#out + 1] = { text = clean, speakerRole = "primary" }
                end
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
        if clean ~= "" then
            out[1] = { text = clean, speakerRole = "primary" }
        end
    end
    if #out == 0 and type(fallbackText) == "string" then
        local clean = stripStaticTags(fallbackText)
        if clean ~= "" then
            out[1] = { text = clean, speakerRole = "primary" }
        end
    end
    return out
end

local function allocateFrequencyKhz(sigID)
    local existing = Ephemeral._freqCache[sigID]
    if tonumber(existing) then
        return math.floor(tonumber(existing) * 1000 + 0.5)
    end
    -- Allocate in 88.4–107.8 MHz (200 kHz step) with distinct ephemeral namespace
    -- so scannable bursts distribute naturally across the FM band.
    local keys = {}
    for k in pairs(Ephemeral._signals) do keys[#keys + 1] = k end
    keys[#keys + 1] = sigID
    local alloc = Frequencies and type(Frequencies.AllocateUnique) == "function"
        and Frequencies.AllocateUnique(keys, {
            minimum = 88.4,
            maximum = 107.8,
            step = 0.2,
            namespace = "psychopatzcore:ephemeral_signals",
            existing = Ephemeral._freqCache,
        }) or {}
    for k, mhz in pairs(alloc) do
        if tonumber(mhz) then Ephemeral._freqCache[k] = tonumber(mhz) end
    end
    local mhz = tonumber(Ephemeral._freqCache[sigID]) or 91.6
    return math.floor(mhz * 1000 + 0.5)
end

function Ephemeral.ExportSnapshot(nowHours)
    Ephemeral.PruneExpired(nowHours)
    local list = {}
    for _, entry in pairs(Ephemeral._signals) do
        list[#list + 1] = entry
    end
    PCUtil.sort(list, sortPriorityDesc)
    return {
        schemaVersion = Ephemeral.SCHEMA_VERSION,
        revision = Ephemeral._revision,
        signals = list,
    }
end

function Ephemeral.BroadcastSync(targetPlayer)
    local role = runtimeRole()
    if role and type(role.AllowsServerCode) == "function" and not role.AllowsServerCode() then
        return false
    end
    local transport = transportModule()
    if not transport or type(transport.SendToClient) ~= "function" then
        return false
    end
    local payload = Ephemeral.ExportSnapshot()
    return transport.SendToClient(targetPlayer, commandModule(), Ephemeral.COMMAND_SYNC, payload, {
        immediate = not transport.HasTickLoop(),
    }) == true
end

function Ephemeral.PruneExpired(nowHours)
    local now = worldAgeHours(nowHours)
    local removed = 0
    for id, entry in pairs(Ephemeral._signals) do
        local exp = tonumber(entry and entry.expiresAtHours)
        if exp and exp > 0 and now >= exp then
            Ephemeral._signals[id] = nil
            Ephemeral._freqCache[id] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then
        Ephemeral._revision = Ephemeral._revision + 1
    end
    return removed
end

-- Server-authoritative publication of one scannable ephemeral FM signal.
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
            Ephemeral._signals[existing[1].id] = nil
            Ephemeral._freqCache[existing[1].id] = nil
        end
    end

    local lines = normalizeLines(spec.lines, spec.text or spec.summary)
    if #lines == 0 then return nil, "ephemeral_lines_required" end

    local ttl = math.max(0.25, tonumber(spec.ttlHours) or Ephemeral.DEFAULT_TTL_HOURS)
    local freqKhz = tonumber(spec.freqKhz) or allocateFrequencyKhz(id)
    local x = tonumber(spec.x)
    local y = tonumber(spec.y)
    local isGlobal = spec.global == true or (x == nil or y == nil)

    local cleanSummary = stripStaticTags(spec.summary)
    if cleanSummary == "" then cleanSummary = lines[1].text end

    local entry = {
        id = id,
        ownerModID = tostring(spec.ownerModID or "PsychopatzCore"),
        category = tostring(spec.category or "chatter"),
        kind = tostring(spec.kind or spec.category or "chatter"),
        title = tostring(spec.title or cleanSummary),
        summary = cleanSummary,
        lines = lines,
        freqKhz = math.floor(freqKhz),
        x = x,
        y = y,
        z = tonumber(spec.z) or 0,
        global = isGlobal,
        priority = math.floor(tonumber(spec.priority) or 30),
        xpBase = tonumber(spec.xpBase) or 6,
        createdAtHours = now,
        expiresAtHours = now + ttl,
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
    Ephemeral._signals[id] = nil
    Ephemeral._freqCache[id] = nil
    Ephemeral._revision = Ephemeral._revision + 1
    Ephemeral.BroadcastSync(nil)
    return true
end

function Ephemeral.Get(id)
    return Ephemeral._signals[tostring(id or "")]
end

function Ephemeral.List(nowHours)
    Ephemeral.PruneExpired(nowHours)
    local out = {}
    for _, entry in pairs(Ephemeral._signals) do
        out[#out + 1] = entry
    end
    PCUtil.sort(out, sortPriorityDesc)
    return out
end

function Ephemeral.RegisterClientInterceptListener(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Ephemeral._clientListeners[id] = fn
    Ephemeral.InstallClientHooks()
    return true
end

function Ephemeral.RegisterServerInterceptListener(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Ephemeral._serverListeners[id] = fn
    Ephemeral.InstallServerHooks()
    return true
end

-- Registers a mod-owned interactive builder for ephemeral signals:
--   handler(entry, context, radioWindow, sigMeta) -> {
--     speakerName?, choices = { { id, text, utterance?, response?, action?, close? } },
--     onSubmit = function(text, host) -> replyText, shouldClose?,
--     onClose = function(reason)
--   }
function Ephemeral.RegisterInteractiveHandler(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Ephemeral._interactiveHandlers[id] = fn
    return true
end

function Ephemeral.SendServerAction(entry, actionID, extra, player)
    if type(entry) ~= "table" then return false end
    local transport = transportModule()
    local targetPlayer = player or currentPlayer()
    if not transport or type(transport.SendToAuthority) ~= "function" or not targetPlayer then
        return false
    end
    return transport.SendToAuthority(commandModule(), Ephemeral.COMMAND_INTERCEPT, {
        signalID = entry.id,
        freqKhz = entry.freqKhz,
        category = entry.category,
        kind = entry.kind,
        actionID = tostring(actionID or "intercept"),
        extra = type(extra) == "table" and extra or nil,
    }, targetPlayer, { immediate = not transport.HasTickLoop() }) == true
end

-- Opens the unified device-anchored PsychopatzCore.Conversation.Inline shell
-- immediately for an ephemeral broadcast so players can read the multi-line
-- transmission AND answer via quick-reply pills or free-text SEND.
function Ephemeral.OpenInteractiveSession(entry, context, radioWindow, sigMeta)
    if type(entry) ~= "table" then return nil, "entry_required" end
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if not conv or type(conv.OpenInline) ~= "function" then
        pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversation")
        conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    end
    if not conv or type(conv.OpenInline) ~= "function" then
        return nil, "inline_unavailable"
    end

    local custom = nil
    for _, handler in pairs(Ephemeral._interactiveHandlers) do
        if type(handler) == "function" then
            local ok, res = pcall(handler, entry, context, radioWindow, sigMeta)
            if ok and type(res) == "table" then
                custom = res
                break
            end
        end
    end

    local lines = type(entry.lines) == "table" and entry.lines or {}
    local opening = {}
    for i = 1, #lines do
        local txt = type(lines[i]) == "table" and tostring(lines[i].text or "") or tostring(lines[i] or "")
        if txt ~= "" then opening[#opening + 1] = txt end
    end
    if #opening == 0 then
        opening[1] = tostring(entry.summary or "Static on the channel...")
    end

    local speakerLabel = (custom and custom.speakerName)
        or (entry.category == "ambient" and "Open Channel" or "Unknown Voice")
    local choices = (custom and type(custom.choices) == "table" and custom.choices) or {
        {
            id = "eph.break_in",
            text = "Break in: who's on this frequency?",
            utterance = "Break in - who's transmitting on this channel?",
            response = "...Wait, someone's listening! Switch channels, now! *click*",
            close = true,
            order = 10,
        },
        {
            id = "eph.leave",
            text = "Leave frequency",
            isFarewell = true,
            close = true,
            order = 99,
        },
    }

    local player = (context and context.player) or currentPlayer()
    local spec = {
        namespace = tostring(entry.ownerModID or "PsychopatzCore") .. ".EphemeralRadio",
        npcID = tostring(entry.speakerNPCID or ("eph:" .. tostring(entry.id))),
        mode = "radio",
        surface = "inline_radio",
        surfaceProfile = "radio",
        channelFreqKhz = tonumber(entry.freqKhz),
        signalInfo = sigMeta,
        maxTranscriptLines = 5,
        draggable = false,
        persistHistory = false,
        context = {
            npcName = speakerLabel,
            channel = "radio",
            channelMedium = "radio",
            channelRemote = true,
            ephemeralSignalID = entry.id,
            ephemeralCategory = entry.category,
            signalInfo = sigMeta,
            resolveSpeakerName = function() return speakerLabel end,
        },
        start = "landing",
        nodes = {
            landing = {
                text = opening[1],
                choices = choices,
            },
        },
        onInlineSubmit = function(owner, value)
            local text = tostring(value or "")
            if text == "" then return false, "empty_text" end
            local replyText = "...*kssht*... copy that? Signal's breaking up."
            local shouldClose = false
            if custom and type(custom.onSubmit) == "function" then
                local ok, rText, rClose = pcall(custom.onSubmit, text, owner, entry)
                if ok and type(rText) == "string" and rText ~= "" then
                    replyText = rText
                    shouldClose = rClose == true
                end
            end
            if owner and owner.session then
                if type(owner.session.append) == "function" then
                    owner.session:append("player", text)
                end
                if type(owner.session.queueMessage) == "function" then
                    owner.session:queueMessage("npc", { text = replyText, fallback = replyText })
                elseif type(owner.session.append) == "function" then
                    owner.session:append("npc", replyText)
                end
                if type(owner.markDirty) == "function" then owner:markDirty() end
            end
            if shouldClose and conv.Inline and type(conv.Inline.Close) == "function" then
                conv.Inline.Close("ephemeral_ended")
            end
            return true
        end,
        onInlineClose = function(reason)
            if custom and type(custom.onClose) == "function" then
                pcall(custom.onClose, reason, entry)
            end
            Ephemeral.SendServerAction(entry, "close", { reason = reason }, player)
        end,
    }

    local host, openErr = conv.OpenInline(spec)
    if host and host.session and #opening > 1 then
        for i = 2, #opening do
            if type(host.session.queueMessage) == "function" then
                host.session:queueMessage("npc", { text = opening[i], fallback = opening[i] })
            elseif type(host.session.append) == "function" then
                host.session:append("npc", opening[i])
            end
        end
    end
    return host, openErr
end

-- Client intercept flow: immediately opens the unified radio inline box
-- (so rumors/SOS/traps/chatter are interactive), invokes mod listeners
-- (TTS + WorldKnowledge + bystander awareness), and notifies server.
function Ephemeral.NotifyIntercepted(entry, context, radioWindow, sigMeta)
    if type(entry) ~= "table" then return false end
    -- 1. Open interactive radio inline UI immediately on lock (falls back to flavor if headless)
    local openedHost = Ephemeral.OpenInteractiveSession(entry, context, radioWindow, sigMeta)
    if not openedHost and radioWindow and type(radioWindow.emitRadioFlavor) == "function" then
        local lineText = entry.summary or (entry.lines and entry.lines[1] and entry.lines[1].text)
        if type(lineText) == "string" and lineText ~= "" then
            pcall(radioWindow.emitRadioFlavor, radioWindow, "intercept", lineText, 300)
        end
    end
    -- 2. Invoke client listeners (e.g., ProjectHoomans voiced TTS + WorldKnowledge + squad reactions)
    for _, fn in pairs(Ephemeral._clientListeners) do
        if type(fn) == "function" then
            pcall(fn, entry, context, radioWindow, sigMeta)
        end
    end
    -- 3. Notify server authority (deferred consumption until close when interactive box opened)
    Ephemeral.SendServerAction(entry, openedHost and "opened" or "intercept", nil, context and context.player)
    return true
end

function Ephemeral.HandleClientSync(args)
    if type(args) ~= "table" or type(args.signals) ~= "table" then return false end
    local role = runtimeRole()
    -- In SP/Host loopback the server already owns Ephemeral._signals in-memory;
    -- apply cleanly without breaking pure-client replication.
    if role and type(role.IsPureClient) == "function" and role.IsPureClient() then
        local nextMap = {}
        for i = 1, #args.signals do
            local row = args.signals[i]
            if type(row) == "table" and row.id then
                nextMap[tostring(row.id)] = row
            end
        end
        Ephemeral._signals = nextMap
        Ephemeral._revision = tonumber(args.revision) or (Ephemeral._revision + 1)
    end
    return true
end

function Ephemeral.HandleServerIntercept(player, args)
    args = type(args) == "table" and args or {}
    local sigID = tostring(args.signalID or "")
    local entry = Ephemeral._signals[sigID]
    if not entry then return false, "ephemeral_not_found" end
    local actionID = tostring(args.actionID or "intercept")
    for _, fn in pairs(Ephemeral._serverListeners) do
        if type(fn) == "function" then
            pcall(fn, player, entry, args)
        end
    end
    -- Hold the ephemeral signal alive on the frequency while the player is
    -- actively talking in the interactive box; consume cleanly on close or
    -- headless one-shot intercept.
    if entry.consumeOnLock == true and (actionID == "close" or actionID == "intercept") then
        Ephemeral.Remove(sigID)
    end
    return true, entry
end

function Ephemeral.RegisterRadioOSSignalProvider()
    local OS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    if not OS or type(OS.RegisterSignalProvider) ~= "function" then
        return false
    end
    if Ephemeral._signalProviderRegistered then return true end
    Ephemeral._signalProviderRegistered = true
    OS.RegisterSignalProvider({
        id = Ephemeral.PROVIDER_ID,
        ownerModID = "PsychopatzCore",
        order = 60,
        list = function()
            local list = Ephemeral.List()
            local out = {}
            for i = 1, #list do
                local entry = list[i]
                out[#out + 1] = {
                    id = entry.id,
                    freqKhz = entry.freqKhz,
                    persistence = "ephemeral",
                    priority = entry.priority,
                    category = entry.category,
                    title = entry.title,
                    subtitle = entry.summary,
                    x = entry.x,
                    y = entry.y,
                    global = entry.global == true,
                    canSave = false,
                    xpBase = entry.xpBase,
                    onLock = function(ctx, win, sig)
                        Ephemeral.NotifyIntercepted(entry, ctx, win, sig)
                    end,
                    onContact = function(ctx, win, sig)
                        return Ephemeral.NotifyIntercepted(entry, ctx, win, sig)
                    end,
                }
            end
            return out
        end,
    })
    return true
end

function Ephemeral.InstallServerHooks()
    if Ephemeral._serverHooksInstalled then return true end
    local role = runtimeRole()
    if role and type(role.AllowsServerCode) == "function" and not role.AllowsServerCode() then
        return false
    end
    local transport = transportModule()
    if not transport or type(transport.RegisterServerHandler) ~= "function" then
        return false
    end
    transport.RegisterServerHandler(commandModule(), Ephemeral.COMMAND_REQUEST, function(player)
        Ephemeral.BroadcastSync(player)
    end)
    transport.RegisterServerHandler(commandModule(), Ephemeral.COMMAND_INTERCEPT, function(player, args)
        Ephemeral.HandleServerIntercept(player, args)
    end)
    Ephemeral._serverHooksInstalled = true
    return true
end

function Ephemeral.InstallClientHooks()
    if Ephemeral._clientHooksInstalled then return true end
    local role = runtimeRole()
    if role and type(role.AllowsClientCode) == "function" and not role.AllowsClientCode() then
        return false
    end
    local transport = transportModule()
    if not transport or type(transport.RegisterClientHandler) ~= "function" then
        return false
    end
    transport.RegisterClientHandler(commandModule(), Ephemeral.COMMAND_SYNC, function(args)
        Ephemeral.HandleClientSync(args)
    end)
    Ephemeral._clientHooksInstalled = true
    return true
end

function Ephemeral.ResetSession()
    Ephemeral._signals = {}
    Ephemeral._freqCache = {}
    Ephemeral._revision = 0
    return true
end

function Ephemeral.ResetForTests()
    Ephemeral.ResetSession()
    Ephemeral._clientListeners = {}
    Ephemeral._serverListeners = {}
    Ephemeral._interactiveHandlers = {}
    Ephemeral._serial = 0
    Ephemeral._serverHooksInstalled = false
    Ephemeral._clientHooksInstalled = false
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
            local role = runtimeRole()
            if role and type(role.IsPureClient) == "function" and role.IsPureClient() then
                Ephemeral.InstallClientHooks()
                local transport = transportModule()
                if transport and type(transport.SendToAuthority) == "function" and player then
                    transport.SendToAuthority(commandModule(), Ephemeral.COMMAND_REQUEST, {}, player)
                end
            end
        end)
    end
end

return Ephemeral
