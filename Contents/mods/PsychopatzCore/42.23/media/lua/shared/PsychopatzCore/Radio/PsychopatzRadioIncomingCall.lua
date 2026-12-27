-- Pluggable Core Incoming NPC Radio Call / Ringing System.
--
-- Shared mechanism for DynamicTrading, ProjectHoomans, and any future mod:
--   1. RegisterCallType(callTypeID, spec) — plug-in handler registration
--   2. DispatchToPlayer(playerOrKey, payload) — authoritative SP/MP push via PC_Transport
--   3. Strict RF / battery / HAM repeater gating via PC_RadioDeviceState.ResolveRadioLink
--      (radio OFF, dead battery, or out of range NEVER magically rings; logs missed call)
--   4. Headphone-aware native radio ring noise (DeviceData:doReceiveSignal)
--   5. Bounded priority queue (1 active + up to 4 queued), dedupe ring, per-actor cooldown
--   6. Clean Answer -> tune Radio OS + open PsychopatzCore.Conversation.Inline handoff
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local Players = require "PsychopatzCore/Runtime/PC_Players"
local RadioDeviceState = require "PsychopatzCore/Radio/PC_RadioDeviceState"

PsychopatzCore = PsychopatzCore or {}
local Incoming = PsychopatzCore.RadioIncomingCall or {}
PsychopatzCore.RadioIncomingCall = Incoming

Incoming.COMMAND_DISPATCH = "RadioIncomingCall"
Incoming.MAX_QUEUE = 4
Incoming.MAX_DEDUPE_KEYS = 64
Incoming.ACTOR_COOLDOWN_MS = 15000
Incoming.DEFAULT_RING_DURATION_SEC = 25
Incoming.DEFAULT_RING_INTERVAL_MS = 2600

Incoming._callTypes = Incoming._callTypes or {}
Incoming._queue = Incoming._queue or {}
Incoming._active = Incoming._active or nil
Incoming._dedupeSet = Incoming._dedupeSet or {}
Incoming._dedupeOrder = Incoming._dedupeOrder or {}
Incoming._actorLastDispatchMs = Incoming._actorLastDispatchMs or {}
Incoming._missedLog = Incoming._missedLog or {}
Incoming._listeners = Incoming._listeners or {}
Incoming._serial = tonumber(Incoming._serial) or 0
Incoming._hooksInstalled = Incoming._hooksInstalled == true
Incoming._tickSubscribed = Incoming._tickSubscribed == true

local function nowMs()
    if type(getTimestampMs) == "function" then
        local v = tonumber(getTimestampMs())
        if v then return v end
    end
    if type(getTimeInMillis) == "function" then
        local v = tonumber(getTimeInMillis())
        if v then return v end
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

local function compareQueuePriority(a, b)
    local pa = tonumber(a and a.priority) or 50
    local pb = tonumber(b and b.priority) or 50
    if pa ~= pb then return pa > pb end
    return (tonumber(a and a.receivedAtMs) or 0) < (tonumber(b and b.receivedAtMs) or 0)
end

local function notifyListeners(eventKind, call, extra)
    for _, fn in pairs(Incoming._listeners) do
        if type(fn) == "function" then
            pcall(fn, eventKind, call, extra)
        end
    end
end

function Incoming.Subscribe(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Incoming._listeners[id] = fn
    return true
end

function Incoming.Unsubscribe(id)
    id = tostring(id or "")
    if id == "" then return false end
    Incoming._listeners[id] = nil
    return true
end

function Incoming.RegisterCallType(callTypeID, spec)
    callTypeID = tostring(callTypeID or "")
    if callTypeID == "" or type(spec) ~= "table" then
        return false, "invalid_call_type"
    end
    Incoming._callTypes[callTypeID] = {
        id = callTypeID,
        priority = tonumber(spec.priority) or 50,
        ringDurationSec = math.max(5, tonumber(spec.ringDurationSec) or Incoming.DEFAULT_RING_DURATION_SEC),
        ringIntervalMs = math.max(800, tonumber(spec.ringIntervalMs) or Incoming.DEFAULT_RING_INTERVAL_MS),
        requireRFLink = spec.requireRFLink ~= false,
        soundName = tostring(spec.soundName or "WalkieTalkieClick"),
        resolveCallerLabel = type(spec.resolveCallerLabel) == "function" and spec.resolveCallerLabel or nil,
        resolveFrequencyKhz = type(spec.resolveFrequencyKhz) == "function" and spec.resolveFrequencyKhz or nil,
        buildConversation = type(spec.buildConversation) == "function" and spec.buildConversation or nil,
        onAnswer = type(spec.onAnswer) == "function" and spec.onAnswer or nil,
        onDecline = type(spec.onDecline) == "function" and spec.onDecline or nil,
        onMissed = type(spec.onMissed) == "function" and spec.onMissed or nil,
    }
    return true, callTypeID
end

function Incoming.UnregisterCallType(callTypeID)
    callTypeID = tostring(callTypeID or "")
    if callTypeID == "" or Incoming._callTypes[callTypeID] == nil then return false end
    Incoming._callTypes[callTypeID] = nil
    return true
end

function Incoming.GetCallType(callTypeID)
    return Incoming._callTypes[tostring(callTypeID or "")]
end

local function recordDedupe(key)
    key = tostring(key or "")
    if key == "" then return true end
    if Incoming._dedupeSet[key] == true then return false end
    Incoming._dedupeSet[key] = true
    Incoming._dedupeOrder[#Incoming._dedupeOrder + 1] = key
    while #Incoming._dedupeOrder > Incoming.MAX_DEDUPE_KEYS do
        local oldest = table.remove(Incoming._dedupeOrder, 1)
        if oldest then Incoming._dedupeSet[oldest] = nil end
    end
    return true
end

local function resolveTargetPlayer(playerOrKey)
    if type(playerOrKey) == "userdata" or (type(playerOrKey) == "table" and type(playerOrKey.getX) == "function") then
        return playerOrKey
    end
    local key = tostring(playerOrKey or "")
    if key == "" or key == "player:local" then
        local lp = localPlayer()
        if lp then return lp end
    end
    local found = nil
    if Players and type(Players.ForEachAuthorityPlayer) == "function" then
        Players.ForEachAuthorityPlayer(function(p)
            if found or not p then return end
            local uname = type(p.getUsername) == "function" and tostring(p:getUsername() or "") or ""
            if key == "" or key == "player:local" or uname == key
                or ("user:" .. uname) == key or ("player:" .. uname) == key
            then
                found = p
            end
        end)
    end
    return found or localPlayer()
end

local function sanitizeFlatMeta(meta)
    if type(meta) ~= "table" then return {} end
    local out = {}
    for k, v in pairs(meta) do
        local kt = type(k)
        local vt = type(v)
        if (kt == "string" or kt == "number")
            and (vt == "string" or vt == "number" or vt == "boolean")
        then
            out[k] = v
        end
    end
    return out
end

-- Authoritative server-side push to a specific player (SP loopback & MP socket identical).
function Incoming.DispatchToPlayer(playerOrKey, payload)
    if type(payload) ~= "table" then return false, "payload_required" end
    local callType = tostring(payload.callType or "")
    if callType == "" then return false, "call_type_required" end

    local dedupeKey = tostring(payload.dedupeKey or "")
    if dedupeKey ~= "" and Incoming._dedupeSet[dedupeKey] == true then
        return false, "deduped"
    end

    local actorID = tostring(payload.actorID or payload.targetID or "")
    local t = nowMs()
    if payload.bypassCooldown ~= true and actorID ~= "" and t > 0 then
        local prev = tonumber(Incoming._actorLastDispatchMs[actorID]) or 0
        if prev > 0 and (t - prev) < Incoming.ACTOR_COOLDOWN_MS then
            return false, "actor_cooldown"
        end
    end

    local targetPlayer = resolveTargetPlayer(playerOrKey)
    if not targetPlayer then
        return false, "target_player_not_found"
    end

    if dedupeKey ~= "" then recordDedupe(dedupeKey) end
    if actorID ~= "" and t > 0 then Incoming._actorLastDispatchMs[actorID] = t end

    Incoming._serial = (tonumber(Incoming._serial) or 0) + 1
    local spec = Incoming.GetCallType(callType)
    local pos = type(payload.callerPos) == "table" and payload.callerPos or nil
    local flat = {
        callID = tostring(payload.callID or ("call:" .. tostring(Incoming._serial))),
        callType = callType,
        dedupeKey = dedupeKey ~= "" and dedupeKey or nil,
        actorID = actorID ~= "" and actorID or nil,
        targetID = tostring(payload.targetID or actorID),
        callerLabel = tostring(payload.callerLabel or "Unknown Caller"),
        subtitle = payload.subtitle and tostring(payload.subtitle) or nil,
        freqKhz = tonumber(payload.freqKhz) or 0,
        callerX = pos and tonumber(pos.x) or tonumber(payload.callerX),
        callerY = pos and tonumber(pos.y) or tonumber(payload.callerY),
        priority = tonumber(payload.priority) or (spec and spec.priority) or 50,
        ringDurationSec = tonumber(payload.ringDurationSec) or (spec and spec.ringDurationSec) or Incoming.DEFAULT_RING_DURATION_SEC,
        meta = sanitizeFlatMeta(payload.meta),
    }

    local ok = Transport.SendToClient(targetPlayer, PsychopatzCore.COMMAND_MODULE or "PsychopatzCore",
        Incoming.COMMAND_DISPATCH, flat, { immediate = not Transport.HasTickLoop() })
    return ok == true, flat.callID
end

local function logMissedCall(player, call, reason)
    if not call then return end
    Incoming._missedLog[#Incoming._missedLog + 1] = {
        callID = call.callID,
        callType = call.callType,
        callerLabel = call.callerLabel,
        freqKhz = call.freqKhz,
        reason = tostring(reason or "missed"),
        atMs = nowMs(),
    }
    while #Incoming._missedLog > 12 do
        table.remove(Incoming._missedLog, 1)
    end
    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    local signals = radioOS and radioOS.Signals or nil
    if signals and type(signals.RecordHeard) == "function" and player and (tonumber(call.freqKhz) or 0) > 0 then
        pcall(signals.RecordHeard, player, {
            id = "missed:" .. tostring(call.callID),
            freqKhz = call.freqKhz,
            title = "MISSED: " .. tostring(call.callerLabel or "Caller"),
            identified = true,
            bars = 2,
        })
    end
end

local PLACEMENT_TAGS = {
    held = "HAND",
    belt = "BELT",
    inventory = "INV",
    bag = "BAG",
    ham = "HAM",
}

local function playRingChirp(player, device, call, spec)
    if not player or not device then return end
    local data = RadioDeviceState.GetDeviceData(device)
    -- 1. Headphone-aware zombie attraction via PZ's native DeviceData:doReceiveSignal(0)
    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    local signals = radioOS and radioOS.Signals or nil
    if signals and type(signals.EmitRadioNoise) == "function" and data then
        pcall(signals.EmitRadioNoise, { device = device, deviceData = data, player = player }, "ring")
    end
    -- 2. Audible player-local alarm / chirp feedback (works when held, holstered, in inventory, or in a bag)
    local soundName = (spec and spec.soundName) or "WalkieTalkieClick"
    local played = false
    if type(player.playSoundLocal) == "function" then
        local ok = pcall(player.playSoundLocal, player, soundName)
        if ok then played = true end
    end
    if not played and type(getSoundManager) == "function" then
        local sm = getSoundManager()
        if sm and type(sm.playUISound) == "function" then
            pcall(sm.playUISound, sm, soundName)
        elseif sm and type(sm.PlayUISound) == "function" then
            pcall(sm.PlayUISound, sm, soundName)
        end
    end
    -- 3. Alarm-like overhead cue when Radio OS is closed (holstered / inventory / bag)
    if call and type(player.Say) == "function" then
        local openWin = radioOS and type(radioOS.GetOpenWindow) == "function" and radioOS.GetOpenWindow(0) or nil
        local isOpen = openWin and not openWin._closed and openWin.presentationState ~= "hidden"
        if not isOpen then
            local placeTag = PLACEMENT_TAGS[tostring(call.devicePlacement or "")] or "RADIO"
            local freqStr = (tonumber(call.freqKhz) or 0) > 0
                and string.format(" %.1f", tonumber(call.freqKhz) / 1000) or ""
            if call._ringCount == 1 then
                pcall(player.Say, player, string.format("*BEEP-BEEP!* [%s%s] %s is calling...",
                    placeTag, freqStr, tostring(call.callerLabel or "Someone")))
            elseif (tonumber(call._ringCount) or 0) % 3 == 0 then
                pcall(player.Say, player, string.format("*beep-beep* [%s%s]", placeTag, freqStr))
            end
        end
    end
end

local function evaluateCallRadioLink(player, call, spec)
    -- Receiving an incoming call acts like an alarm: any turned-on, powered, audible
    -- walkie (held, holstered, inventory, or bag) or nearby HAM rings even if mic is muted.
    if spec and spec.requireRFLink == false then
        local dev = RadioDeviceState.FindActivePlayerDevice(player)
            or RadioDeviceState.FindAudiblePlayerDevice(player)
        return { active = dev ~= nil, inRange = dev ~= nil, device = dev, reason = dev and nil or "turned_off" }
    end
    return RadioDeviceState.ResolveRadioLink(player, call.callerX, call.callerY, nil, nil, { allowMutedMic = true })
end

local function promoteNextQueued(player)
    if Incoming._active ~= nil or #Incoming._queue == 0 then return nil end
    local p = player or localPlayer()
    while #Incoming._queue > 0 do
        local nextCall = table.remove(Incoming._queue, 1)
        local spec = Incoming.GetCallType(nextCall.callType)
        local link = evaluateCallRadioLink(p, nextCall, spec)
        if link and link.active == true and link.inRange == true then
            local t = nowMs()
            nextCall.startedRingAtMs = t
            nextCall.expiresAtMs = t + math.floor((tonumber(nextCall.ringDurationSec) or Incoming.DEFAULT_RING_DURATION_SEC) * 1000)
            nextCall.lastChirpAtMs = 0
            nextCall._ringCount = 0
            nextCall.device = link.device
            nextCall.devicePlacement = type(RadioDeviceState.DescribeDevicePlacement) == "function"
                and RadioDeviceState.DescribeDevicePlacement(p, link.device) or "inventory"
            nextCall.viaRepeater = link.viaRepeater == true
            Incoming._active = nextCall
            nextCall._ringCount = 1
            nextCall.lastChirpAtMs = t
            playRingChirp(p, link.device, nextCall, spec)
            notifyListeners("ringing", nextCall)
            return nextCall
        else
            local reason = (link and link.reason) or "radio_off"
            logMissedCall(p, nextCall, reason)
            if spec and spec.onMissed then pcall(spec.onMissed, nextCall, reason) end
            notifyListeners("missed", nextCall, reason)
        end
    end
    return nil
end

function Incoming.ReceiveClientCall(payload)
    if type(payload) ~= "table" or not payload.callType then return false, "invalid_payload" end
    local p = localPlayer()
    local spec = Incoming.GetCallType(payload.callType)
    local link = evaluateCallRadioLink(p, payload, spec)

    local call = {
        callID = tostring(payload.callID or ("call:" .. tostring(nowMs()))),
        callType = tostring(payload.callType),
        dedupeKey = payload.dedupeKey,
        actorID = payload.actorID,
        targetID = payload.targetID or payload.actorID,
        callerLabel = tostring(payload.callerLabel or "Unknown Caller"),
        subtitle = payload.subtitle,
        freqKhz = tonumber(payload.freqKhz) or 0,
        callerX = tonumber(payload.callerX),
        callerY = tonumber(payload.callerY),
        priority = tonumber(payload.priority) or (spec and spec.priority) or 50,
        ringDurationSec = tonumber(payload.ringDurationSec) or (spec and spec.ringDurationSec) or Incoming.DEFAULT_RING_DURATION_SEC,
        meta = type(payload.meta) == "table" and payload.meta or {},
        receivedAtMs = nowMs(),
    }
    if spec then
        if type(spec.resolveCallerLabel) == "function" then
            local okL, resolvedLbl = pcall(spec.resolveCallerLabel, call, p)
            if okL and type(resolvedLbl) == "string" and resolvedLbl ~= "" then
                call.callerLabel = resolvedLbl
            end
        end
        if (tonumber(call.freqKhz) or 0) <= 0 and type(spec.resolveFrequencyKhz) == "function" then
            local okF, resolvedFreq = pcall(spec.resolveFrequencyKhz, call, p)
            if okF and tonumber(resolvedFreq) and tonumber(resolvedFreq) > 0 then
                call.freqKhz = math.floor(tonumber(resolvedFreq))
            end
        end
    end

    -- Strict radio discipline: radio OFF, dead battery, or out of range NEVER rings!
    if not (link and link.active == true and link.inRange == true) then
        local reason = (link and link.reason) or "radio_off"
        logMissedCall(p, call, reason)
        if spec and spec.onMissed then pcall(spec.onMissed, call, reason) end
        notifyListeners("missed", call, reason)
        return false, reason
    end

    -- Higher-priority call preempts a lower-priority ringing call (re-queueing it)
    if Incoming._active ~= nil and call.priority > (tonumber(Incoming._active.priority) or 0) then
        local displaced = Incoming._active
        Incoming._active = nil
        Incoming._queue[#Incoming._queue + 1] = displaced
    end

    Incoming._queue[#Incoming._queue + 1] = call
    if #Incoming._queue > 1 then
        PCUtil.sort(Incoming._queue, compareQueuePriority)
    end
    while #Incoming._queue > Incoming.MAX_QUEUE do
        local dropped = table.remove(Incoming._queue)
        if dropped then logMissedCall(p, dropped, "queue_full") end
    end

    if Incoming._active == nil then
        promoteNextQueued(p)
    end
    return true, call.callID
end

function Incoming.GetActive()
    return Incoming._active
end

function Incoming.IsRinging()
    return Incoming._active ~= nil
end

function Incoming.GetRemainingFraction(atMs)
    local call = Incoming._active
    if not call then return 0 end
    local t = tonumber(atMs) or nowMs()
    local total = math.max(1, (tonumber(call.expiresAtMs) or 0) - (tonumber(call.startedRingAtMs) or 0))
    local rem = math.max(0, (tonumber(call.expiresAtMs) or 0) - t)
    return math.max(0, math.min(1, rem / total))
end

function Incoming.ListMissed()
    local out = {}
    for i = #Incoming._missedLog, 1, -1 do
        out[#out + 1] = Incoming._missedLog[i]
    end
    return out
end

local function ensureRadioWindowForCall(player, call)
    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    if not radioOS then return nil end
    local win = type(radioOS.GetOpenWindow) == "function" and radioOS.GetOpenWindow(0) or nil
    if (not win or win._closed or win.presentationState == "hidden")
        and type(radioOS.Open) == "function"
    then
        local dev = (call and call.device)
            or RadioDeviceState.FindActivePlayerDevice(player)
            or RadioDeviceState.FindAudiblePlayerDevice(player)
        if dev then
            local ok, opened = pcall(radioOS.Open, 0, dev, {
                owner = "incoming_call",
                source = "incoming_call",
                immersive = true,
                animate = true,
            })
            if ok and opened then win = opened end
        end
    end
    if win and not win._closed and (tonumber(call and call.freqKhz) or 0) > 0
        and type(win.tuneToFrequency) == "function"
    then
        pcall(win.tuneToFrequency, win, tonumber(call.freqKhz))
    end
    return win
end

function Incoming.Answer(callID)
    local call = Incoming._active
    if not call then return false, "no_active_call" end
    if callID ~= nil and tostring(callID) ~= tostring(call.callID) then
        return false, "call_id_mismatch"
    end
    Incoming._active = nil
    local p = localPlayer()
    local spec = Incoming.GetCallType(call.callType)
    local radioWin = ensureRadioWindowForCall(p, call)
    notifyListeners("answered", call, radioWin)

    local openedConvo = false
    if spec and type(spec.buildConversation) == "function" then
        local okB, convoSpec = pcall(spec.buildConversation, call, p, {
            radioWindow = radioWin,
            device = call.device,
        })
        if okB and type(convoSpec) == "table" then
            local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
            if convo and type(convo.OpenInline) == "function" then
                local okO, res = pcall(convo.OpenInline, convoSpec)
                openedConvo = okO and res ~= nil
            end
        elseif okB and convoSpec == true then
            openedConvo = true
        end
    end
    if spec and type(spec.onAnswer) == "function" then
        pcall(spec.onAnswer, call, p, { radioWindow = radioWin, openedConvo = openedConvo })
    end
    return true, openedConvo
end

function Incoming.Decline(callID, reason)
    local call = Incoming._active
    if not call then return false, "no_active_call" end
    if callID ~= nil and tostring(callID) ~= tostring(call.callID) then
        return false, "call_id_mismatch"
    end
    Incoming._active = nil
    local p = localPlayer()
    local spec = Incoming.GetCallType(call.callType)
    local why = tostring(reason or "ignored")
    logMissedCall(p, call, why)
    if spec and type(spec.onDecline) == "function" then
        pcall(spec.onDecline, call, why)
    end
    notifyListeners("declined", call, why)
    promoteNextQueued(p)
    return true, why
end

function Incoming.Update(atMs)
    local call = Incoming._active
    if not call then return false end
    local p = localPlayer()
    local spec = Incoming.GetCallType(call.callType)
    local t = tonumber(atMs) or nowMs()

    if t > 0 and (tonumber(call.expiresAtMs) or 0) > 0 and t >= call.expiresAtMs then
        Incoming.Decline(call.callID, "timeout")
        return false
    end

    local interval = (spec and spec.ringIntervalMs) or Incoming.DEFAULT_RING_INTERVAL_MS
    if t > 0 and (t - (tonumber(call.lastChirpAtMs) or 0)) >= interval then
        local link = evaluateCallRadioLink(p, call, spec)
        if not (link and link.active == true and link.inRange == true) then
            Incoming.Decline(call.callID, (link and link.reason) or "radio_off")
            return false
        end
        call.device = link.device or call.device
        call.lastChirpAtMs = t
        call._ringCount = (tonumber(call._ringCount) or 0) + 1
        playRingChirp(p, call.device, call, spec)
    end
    return true
end

function Incoming.ResetForTests()
    Incoming._queue = {}
    Incoming._active = nil
    Incoming._dedupeSet = {}
    Incoming._dedupeOrder = {}
    Incoming._actorLastDispatchMs = {}
    Incoming._missedLog = {}
    Incoming._serial = 0
    return true
end

local function resetSession()
    Incoming._queue = {}
    Incoming._active = nil
    Incoming._dedupeSet = {}
    Incoming._dedupeOrder = {}
    Incoming._actorLastDispatchMs = {}
    Incoming._missedLog = {}
    notifyListeners("reset", nil)
end

if not Incoming._hooksInstalled then
    Incoming._hooksInstalled = true
    Transport.RegisterClientHandler(PsychopatzCore.COMMAND_MODULE or "PsychopatzCore", Incoming.COMMAND_DISPATCH,
        function(payload)
            Incoming.ReceiveClientCall(payload)
        end)
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("core.radio_incoming_call", function()
            Incoming.Update()
        end, {
            priority = 75,
            isActive = Incoming.IsRinging,
        })
        Incoming._tickSubscribed = true
    elseif Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(function()
            if Incoming._active ~= nil then Incoming.Update() end
        end)
        Incoming._tickSubscribed = true
    end
    if Events then
        if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
            Events.OnMainMenuEnter.Add(resetSession)
        end
        if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
            Events.OnResetLua.Add(resetSession)
        end
    end
end

-- Built-in generic test call type used by Signal Debug when no domain-specific
-- trader/companion call type is selected, so debug ringing always works standalone.
if not Incoming.GetCallType("core.debug_incoming_call") then
    Incoming.RegisterCallType("core.debug_incoming_call", {
        priority = 60,
        ringDurationSec = 25,
        ringIntervalMs = 2200,
        requireRFLink = true,
        soundName = "WalkieTalkieClick",
        buildConversation = function(call)
            local label = tostring(call.callerLabel or "Radio Test")
            local freq = tonumber(call.freqKhz) or 98400
            return {
                mode = "radio",
                surfaceProfile = "radio",
                channelFreqKhz = freq,
                actorID = tostring(call.actorID or "debug:radio_caller"),
                publicName = label,
                speakerName = label,
                startNode = "landing",
                nodes = {
                    landing = {
                        npc = "Radio check loud and clear! Your incoming call alarm and accept UI are working.",
                        choices = {
                            {
                                id = "debug_copy",
                                text = "Copy that - loud and clear.",
                                utterance = "Copy that - reading you five by five.",
                                response = "Good deal. Catch you on the band.",
                            },
                            {
                                id = "debug_bye",
                                text = "Over and out.",
                                utterance = "Over and out.",
                                isFarewell = true,
                            },
                        },
                    },
                },
            }
        end,
    })
end

return Incoming
