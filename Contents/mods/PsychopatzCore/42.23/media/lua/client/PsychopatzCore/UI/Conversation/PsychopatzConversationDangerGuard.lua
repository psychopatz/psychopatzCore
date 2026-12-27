-- Unified Core Conversation & Trade UI Danger Guard.
--
-- Single pluggable mechanism shared by Full Conversation, Squad View, TradeWindow,
-- Survivor Barter, DTAbstract, DTLive, ProjectHoomans, and any future modal UI:
--   * Zero idle overhead: ONE active-only TickBus subscription (0 CPU when closed)
--   * Reuses PsychopatzCore.PerceptionCache.GetThreatSnapshot (0 duplicate scans)
--   * 3-stage protection:
--       1. Approaching threat within dangerRadius (default 10t) -> NPC warning line +
--          alert stance + 3.0s readable countdown strip
--       2. Threat eliminated before 3.0s -> aborts countdown cleanly ("Looks clear.")
--       3. 3.0s elapsed OR panicRadius (<= 3.5t) OR OnPlayerGetDamage -> atomic
--          teardown of ALL open guarded surfaces (TradeWindow closes with
--          suppressResume=true so it NEVER bounces back into Squad Preview;
--          ConversationView destroys immediately with zero fade delay!)
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local PerceptionCache = require "PsychopatzCore/World/PsychopatzPerceptionCache"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Guard = PsychopatzCore.UI.DangerGuard or {}
PsychopatzCore.UI.DangerGuard = Guard
PsychopatzCore.Conversation.DangerGuard = Guard

Guard.POLL_INTERVAL_MS = 250
Guard.DEFAULT_DANGER_RADIUS = 10.0
Guard.DEFAULT_PANIC_RADIUS = 3.5
Guard.DEFAULT_WARN_SEC = 3.0
Guard.CLEAR_CONFIRM_MS = 450

Guard._surfaces = Guard._surfaces or {}
Guard._surfaceOrder = Guard._surfaceOrder or {}
Guard._lineProviders = Guard._lineProviders or {}
Guard._lineProviderOrder = Guard._lineProviderOrder or {}

Guard._state = Guard._state or {
    active = false,
    startedAtMs = 0,
    closeAtMs = 0,
    clearSinceMs = nil,
    lastPollAtMs = 0,
    warningText = nil,
    threatKind = nil,
    threatBearing = nil,
    threatDist = nil,
    warnedSeq = 0,
}

Guard._tickSubscribed = Guard._tickSubscribed == true
Guard._hooksInstalled = Guard._hooksInstalled == true

local DEFAULT_ZOMBIE_LINES = {
    "Watch out - zombie coming from %s!",
    "Heads up! Dead one heading right for us from %s!",
    "Cut it short - walker closing in from %s!",
    "Hold on, we've got company from %s! Get ready!",
}

local DEFAULT_HOSTILE_LINES = {
    "Watch out - hostile moving in from %s!",
    "Heads up! Armed trouble coming from %s!",
    "Wrap it up - enemy closing from %s!",
}

local DEFAULT_PANIC_LINES = {
    "Watch out! Right on top of us!",
    "Look out - behind you!",
    "Heads up! Too close - move!",
}

local DEFAULT_CLEAR_LINES = {
    "Never mind - looks clear now.",
    "Threat's down - we're good.",
}

local function nowMs(override)
    if override ~= nil then return tonumber(override) or 0 end
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function localPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function setting(key, fallback)
    local settings = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.Settings or nil
    if settings and type(settings.Get) == "function" then
        local v = settings.Get(key, fallback)
        if v ~= nil then return v end
    end
    return fallback
end

function Guard.IsEnabled()
    return setting("closeConversationOnDanger", true) ~= false
end

function Guard.GetDangerRadius()
    return math.max(3.0, tonumber(setting("conversationDangerRadius", Guard.DEFAULT_DANGER_RADIUS)) or Guard.DEFAULT_DANGER_RADIUS)
end

function Guard.GetPanicRadius()
    return math.max(1.5, tonumber(setting("conversationDangerPanicRadius", Guard.DEFAULT_PANIC_RADIUS)) or Guard.DEFAULT_PANIC_RADIUS)
end

function Guard.GetWarnDurationMs()
    local sec = tonumber(setting("conversationDangerWarnSec", Guard.DEFAULT_WARN_SEC)) or Guard.DEFAULT_WARN_SEC
    return math.max(500, math.min(6000, math.floor(sec * 1000 + 0.5)))
end

local function compareSurfacePriorityDesc(a, b)
    local pa = Guard._surfaces[a] and tonumber(Guard._surfaces[a].priority) or 0
    local pb = Guard._surfaces[b] and tonumber(Guard._surfaces[b].priority) or 0
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

local function compareLineProviderPriorityDesc(a, b)
    local pa = Guard._lineProviders[a] and tonumber(Guard._lineProviders[a].priority) or 0
    local pb = Guard._lineProviders[b] and tonumber(Guard._lineProviders[b].priority) or 0
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

local function rebuildSurfaceOrder()
    local order = {}
    for id in pairs(Guard._surfaces) do order[#order + 1] = id end
    if #order > 1 then PCUtil.sort(order, compareSurfacePriorityDesc) end
    Guard._surfaceOrder = order
end

local function rebuildLineProviderOrder()
    local order = {}
    for id in pairs(Guard._lineProviders) do order[#order + 1] = id end
    if #order > 1 then PCUtil.sort(order, compareLineProviderPriorityDesc) end
    Guard._lineProviderOrder = order
end

function Guard.RegisterGuardedSurface(id, handler)
    id = tostring(id or "")
    local isOpenFn = type(handler) == "table"
        and (type(handler.isOpen) == "function" and handler.isOpen
            or (type(handler.isActive) == "function" and handler.isActive or nil))
        or nil
    local closeFn = type(handler) == "table"
        and (type(handler.close) == "function" and handler.close
            or (type(handler.closeImmediate) == "function" and handler.closeImmediate or nil))
        or nil
    if id == "" or not isOpenFn or not closeFn then
        return false
    end
    Guard._surfaces[id] = {
        id = id,
        priority = tonumber(handler.priority) or 50,
        isOpen = isOpenFn,
        getContext = type(handler.getContext) == "function" and handler.getContext or nil,
        getPanicRadius = type(handler.getPanicRadius) == "function" and handler.getPanicRadius or nil,
        wallBypassRadius = handler.wallBypassRadius ~= nil and tonumber(handler.wallBypassRadius) or nil,
        warn = type(handler.warn) == "function" and handler.warn or nil,
        abortWarn = type(handler.abortWarn) == "function" and handler.abortWarn or nil,
        close = closeFn,
    }
    rebuildSurfaceOrder()
    return true
end

function Guard.UnregisterGuardedSurface(id)
    id = tostring(id or "")
    if id == "" or not Guard._surfaces[id] then return false end
    Guard._surfaces[id] = nil
    rebuildSurfaceOrder()
    return true
end

function Guard.RegisterWarningLineProvider(id, fn, priority)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Guard._lineProviders[id] = { id = id, fn = fn, priority = tonumber(priority) or 50 }
    rebuildLineProviderOrder()
    return true
end

function Guard.UnregisterWarningLineProvider(id)
    id = tostring(id or "")
    if id == "" or not Guard._lineProviders[id] then return false end
    Guard._lineProviders[id] = nil
    rebuildLineProviderOrder()
    return true
end

function Guard.HasOpenGuardedSurface()
    for i = 1, #Guard._surfaceOrder do
        local surf = Guard._surfaces[Guard._surfaceOrder[i]]
        if surf then
            local ok, open = pcall(surf.isOpen)
            if ok and open == true then return true end
        end
    end
    return false
end

local function collectOpenSurfaces()
    local openList = {}
    local mergedCtx = {
        player = nil,
        speakerNPC = nil,
        speakerID = nil,
        speakerName = nil,
        speakerRecord = nil,
        allowHostileParley = false,
        guardThreats = true,
        allRadio = true,
        hasAnyContext = false,
        panicRadiusOverride = nil,
        wallBypassRadius = nil,
    }
    for i = 1, #Guard._surfaceOrder do
        local surf = Guard._surfaces[Guard._surfaceOrder[i]]
        if surf then
            local ok, open = pcall(surf.isOpen)
            if ok and open == true then
                openList[#openList + 1] = surf
                if surf.getPanicRadius then
                    local okR, r = pcall(surf.getPanicRadius)
                    if okR and tonumber(r) then
                        local rv = tonumber(r)
                        if mergedCtx.panicRadiusOverride == nil or rv > mergedCtx.panicRadiusOverride then
                            mergedCtx.panicRadiusOverride = rv
                        end
                    end
                end
                if surf.wallBypassRadius ~= nil then
                    if mergedCtx.wallBypassRadius == nil or surf.wallBypassRadius < mergedCtx.wallBypassRadius then
                        mergedCtx.wallBypassRadius = surf.wallBypassRadius
                    end
                end
                if surf.getContext then
                    local okC, ctx = pcall(surf.getContext)
                    if okC and type(ctx) == "table" then
                        mergedCtx.hasAnyContext = true
                        if not mergedCtx.player and ctx.player then mergedCtx.player = ctx.player end
                        if not mergedCtx.speakerNPC and ctx.speakerNPC then mergedCtx.speakerNPC = ctx.speakerNPC end
                        if not mergedCtx.speakerID and ctx.speakerID then mergedCtx.speakerID = ctx.speakerID end
                        if not mergedCtx.speakerName and ctx.speakerName then mergedCtx.speakerName = ctx.speakerName end
                        if not mergedCtx.speakerRecord and ctx.speakerRecord then mergedCtx.speakerRecord = ctx.speakerRecord end
                        if ctx.allowHostileParley == true then mergedCtx.allowHostileParley = true end
                        if ctx.guardThreats == false then mergedCtx.guardThreats = false end
                        if ctx.isRadio ~= true then mergedCtx.allRadio = false end
                    else
                        mergedCtx.allRadio = false
                    end
                else
                    mergedCtx.allRadio = false
                end
            end
        end
    end
    if not mergedCtx.player then mergedCtx.player = localPlayer() end
    return openList, mergedCtx
end

local function resolveWarningLine(info, ctx)
    for i = 1, #Guard._lineProviderOrder do
        local prov = Guard._lineProviders[Guard._lineProviderOrder[i]]
        if prov and type(prov.fn) == "function" then
            local ok, line = pcall(prov.fn, info, ctx)
            if ok and type(line) == "string" and line ~= "" then
                return line
            end
        end
    end
    local seq = (tonumber(Guard._state.warnedSeq) or 0) + 1
    if info.panic == true then
        return DEFAULT_PANIC_LINES[((seq - 1) % #DEFAULT_PANIC_LINES) + 1]
    end
    local bearing = tostring(info.threatBearing or "nearby")
    local pool = (info.threatKind == "hostile_npc") and DEFAULT_HOSTILE_LINES or DEFAULT_ZOMBIE_LINES
    local template = pool[((seq - 1) % #pool) + 1]
    return string.format(template, bearing)
end

local function emitOverheadCue(player, speakerName, text)
    if not player or type(player.Say) ~= "function" or not text or text == "" then return end
    local label = (speakerName and speakerName ~= "") and (tostring(speakerName) .. ": ") or ""
    pcall(player.Say, player, "[" .. label .. tostring(text) .. "]")
end

local function resetState()
    local st = Guard._state
    st.active = false
    st.startedAtMs = 0
    st.closeAtMs = 0
    st.clearSinceMs = nil
    st.warningText = nil
    st.threatKind = nil
    st.threatBearing = nil
    st.threatDist = nil
end

function Guard.GetActiveAlert(nowOverride)
    local st = Guard._state
    if st.active ~= true then return nil end
    local t = nowMs(nowOverride)
    local remMs = math.max(0, (tonumber(st.closeAtMs) or 0) - t)
    local totalMs = math.max(1, (tonumber(st.closeAtMs) or 0) - (tonumber(st.startedAtMs) or 0))
    return {
        active = true,
        warningText = st.warningText,
        threatKind = st.threatKind,
        threatBearing = st.threatBearing,
        threatDist = st.threatDist,
        remainingMs = remMs,
        remainingSec = remMs / 1000.0,
        fraction = math.max(0, math.min(1, remMs / totalMs)),
    }
end

function Guard.ExecuteAtomicClose(reason, panicLine)
    local openList, ctx = collectOpenSurfaces()
    local st = Guard._state
    local alreadyWarned = st.active == true
    local speakerName = ctx.speakerName
    local player = ctx.player
    resetState()
    if #openList == 0 then return 0 end

    if (not alreadyWarned) and panicLine and panicLine ~= "" then
        emitOverheadCue(player, speakerName, panicLine)
    end

    local closeOpts = {
        suppressResume = true,
        immediate = true,
        dangerReason = tostring(reason or "danger"),
    }
    local closed = 0
    -- Descending priority guarantees TradeWindow (@100) closes BEFORE
    -- ConversationView (@50), and suppressResume prevents snapping back to Squad View.
    for i = 1, #openList do
        local surf = openList[i]
        if surf and type(surf.close) == "function" then
            local ok = pcall(surf.close, "danger", closeOpts)
            if ok then closed = closed + 1 end
        end
    end
    return closed
end

function Guard.Update(nowOverride, forcePoll)
    local openList, ctx = collectOpenSurfaces()
    local st = Guard._state
    if #openList == 0 then
        if st.active then resetState() end
        return false
    end

    if not Guard.IsEnabled() or ctx.guardThreats == false or ctx.allRadio == true then
        if st.active then resetState() end
        return false
    end

    local t = nowMs(nowOverride)
    if st.active == true and t > 0 and (tonumber(st.closeAtMs) or 0) > 0 and t >= st.closeAtMs then
        Guard.ExecuteAtomicClose("danger_countdown_elapsed")
        return true
    end

    if forcePoll ~= true and t > 0 and (tonumber(st.lastPollAtMs) or 0) > 0
        and (t - st.lastPollAtMs) < Guard.POLL_INTERVAL_MS
    then
        return st.active == true
    end
    st.lastPollAtMs = t

    local panicRadius = math.max(Guard.GetPanicRadius(), tonumber(ctx.panicRadiusOverride) or 0)
    local dangerRadius = math.max(Guard.GetDangerRadius(), panicRadius)
    local snap = PerceptionCache.GetThreatSnapshot(ctx.player, {
        dangerRadius = dangerRadius,
        panicRadius = panicRadius,
        wallBypassRadius = ctx.wallBypassRadius,
        speakerNPC = ctx.speakerNPC,
        speakerID = ctx.speakerID,
        speakerRecord = ctx.speakerRecord,
        allowHostileParley = ctx.allowHostileParley,
        nowMs = t,
        force = forcePoll == true,
    })

    -- Immediate panic close (Sprinter / doorway ambush <= 3.5 tiles)
    if snap and snap.panic == true then
        local panicText = resolveWarningLine({
            panic = true,
            threatKind = snap.threatKind or "zombie",
            threatBearing = snap.threatBearing,
            threatDist = snap.nearestThreatDist,
        }, ctx)
        Guard.ExecuteAtomicClose("danger_panic", panicText)
        return true
    end

    -- Approaching threat inside danger radius -> start or continue 3.0s heads-up countdown
    if snap and snap.approaching == true then
        st.clearSinceMs = nil
        st.threatKind = snap.threatKind or "zombie"
        st.threatBearing = snap.threatBearing
        st.threatDist = snap.nearestThreatDist
        if st.active ~= true then
            st.warnedSeq = (tonumber(st.warnedSeq) or 0) + 1
            local warnMs = Guard.GetWarnDurationMs()
            local line = resolveWarningLine({
                panic = false,
                threatKind = st.threatKind,
                threatBearing = st.threatBearing,
                threatDist = st.threatDist,
                warnSec = warnMs / 1000.0,
            }, ctx)
            st.active = true
            st.startedAtMs = t
            st.closeAtMs = t + warnMs
            st.warningText = line
            local info = {
                text = line,
                threatKind = st.threatKind,
                threatBearing = st.threatBearing,
                threatDist = st.threatDist,
                warnMs = warnMs,
            }
            for i = 1, #openList do
                if openList[i].warn then
                    pcall(openList[i].warn, info, ctx)
                end
            end
            -- Also emit overhead cue so the player sees/hears it even while eyes are on stock prices
            emitOverheadCue(ctx.player, ctx.speakerName, line)
        end
        return true
    end

    -- Threat eliminated or backed off during countdown -> abort cleanly after brief confirm!
    if st.active == true then
        if st.clearSinceMs == nil then
            st.clearSinceMs = t
        elseif (t - st.clearSinceMs) >= Guard.CLEAR_CONFIRM_MS then
            local clearLine = DEFAULT_CLEAR_LINES[((tonumber(st.warnedSeq) or 0) % #DEFAULT_CLEAR_LINES) + 1]
            resetState()
            for i = 1, #openList do
                if openList[i].abortWarn then
                    pcall(openList[i].abortWarn, { text = clearLine }, ctx)
                end
            end
        end
    end
    return st.active == true
end

-- Event-driven instant panic close when the local player takes damage while a guarded UI is open.
function Guard.OnPlayerDamaged(character)
    if not Guard.HasOpenGuardedSurface() then return false end
    local p = localPlayer()
    if character ~= nil and p ~= nil and character ~= p then return false end
    local panicText = resolveWarningLine({ panic = true, threatKind = "zombie" }, { player = p })
    Guard.ExecuteAtomicClose("danger_player_damaged", panicText)
    return true
end

-- Shared pulsing red countdown alert banner drawn at the top of any guarded UI panel.
function Guard.RenderAlertBanner(panel)
    if not panel or not panel.drawRect then return false end
    local alert = Guard.GetActiveAlert()
    if not alert then return false end
    local w = tonumber(panel.width) or 400
    local topY = (type(panel.titleBarHeight) == "function" and tonumber(panel:titleBarHeight())) or 8
    local pad = 10
    local barW = math.max(160, w - pad * 2)
    local barH = 26
    local t = nowMs()
    local pulse = 0.5 + 0.5 * math.sin((t % 550) / 550 * math.pi * 2)

    panel:drawRect(pad, topY + 2, barW, barH, 0.90, 0.36 + 0.14 * pulse, 0.05, 0.05)
    if panel.drawRectBorder then
        panel:drawRectBorder(pad, topY + 2, barW, barH, 0.98, 1.0, 0.34 + 0.20 * pulse, 0.24)
    end
    local fillW = math.max(0, math.floor((barW - 4) * alert.fraction))
    if fillW > 0 then
        panel:drawRect(pad + 2, topY + barH - 2, fillW, 3, 0.95, 1.0, 0.45, 0.25)
    end
    if panel.drawTextCentre then
        local kindLabel = (alert.threatKind == "hostile_npc") and "HOSTILE" or "ZOMBIE"
        local msg = string.format("! DANGER: %s APPROACHING - CLOSING IN %.1fs !",
            kindLabel, math.max(0, alert.remainingSec))
        panel:drawTextCentre(msg, pad + barW / 2, topY + 6, 1.0, 0.96, 0.90, 1.0, UIFont and UIFont.Small or nil)
    end
    return true
end

function Guard.ResetForTests()
    resetState()
    Guard._state.lastPollAtMs = 0
    Guard._state.warnedSeq = 0
    return true
end

local function resetSession()
    resetState()
    Guard._state.lastPollAtMs = 0
end

if not Guard._hooksInstalled then
    Guard._hooksInstalled = true
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("core.ui_danger_guard", function()
            Guard.Update()
        end, {
            priority = 60,
            isActive = Guard.HasOpenGuardedSurface,
            safeBoundary = true,
        })
        Guard._tickSubscribed = true
    elseif Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(function()
            if Guard.HasOpenGuardedSurface() then Guard.Update() end
        end)
        Guard._tickSubscribed = true
    end
    if Events then
        if Events.OnPlayerGetDamage and type(Events.OnPlayerGetDamage.Add) == "function" then
            Events.OnPlayerGetDamage.Add(Guard.OnPlayerDamaged)
        end
        if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
            Events.OnMainMenuEnter.Add(resetSession)
        end
        if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
            Events.OnResetLua.Add(resetSession)
        end
    end
end

return Guard
