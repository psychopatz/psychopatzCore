-- Domain test suite: Core Pluggable Incoming NPC Radio Call / Ringing System
-- (RegisterCallType, SP/MP PC_Transport loopback DispatchToPlayer, strict radio/battery/
-- HAM-repeater discipline, priority preemption, dedupe, timeout missed-call logging,
-- Answer -> conversation handoff, and non-blocking Incoming Call Toast).

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeMockDevice(opts)
    opts = opts or {}
    local dev = {
        _powered = opts.powered ~= false,
        _power = opts.power ~= nil and opts.power or (opts.powered ~= false and 0.8 or 0),
        _range = opts.range or 800,
        _portable = opts.portable ~= false,
        _micMuted = opts.micMuted == true,
        _fullType = opts.fullType or (opts.portable == false and "Base.HamRadio2" or "Base.WalkieTalkie2"),
        _receiveCount = 0,
        getFullType = function(self) return self._fullType end,
        getCondition = function() return 10 end,
        getConditionMax = function() return 10 end,
        getX = function() return opts.x or 0 end,
        getY = function() return opts.y or 0 end,
        getZ = function() return 0 end,
    }
    dev.getDeviceData = function(self)
        return {
            getIsPortable = function() return self._portable end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            getIsTurnedOn = function() return self._powered end,
            getPower = function() return self._powered and self._power or 0 end,
            getDeviceVolume = function() return 0.6 end,
            getMicIsMuted = function() return self._micMuted end,
            getHeadphoneType = function() return opts.headphones and 1 or -1 end,
            getTransmitRange = function() return self._range end,
            doReceiveSignal = function() dev._receiveCount = dev._receiveCount + 1 end,
        }
    end
    return dev
end

local function makeMockPlayer(x, y, handheld, extra)
    extra = extra or {}
    local pModData = {}
    local spoken, sounds = {}, {}
    return {
        _spoken = spoken,
        _sounds = sounds,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return 0 end,
        getUsername = function() return "Psycho" end,
        isLocalPlayer = function() return true end,
        getModData = function() return pModData end,
        getEquipedRadio = function() return handheld end,
        getAttachedItems = function() return extra.attached end,
        getInventory = function() return extra.inventory end,
        getPerkLevel = function() return 0 end,
        Say = function(_, msg) spoken[#spoken + 1] = tostring(msg) end,
        playSoundLocal = function(_, s) sounds[#sounds + 1] = tostring(s) end,
    }
end

T.suite("world_survivors.radio_incoming_call", function()
    T.test("pluggable_incoming_call_rf_gate_ham_relay_priority_dedupe_timeout_and_answer", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local prevPlayer = _G.getSpecificPlayer
        local prevIsClient, prevIsServer = _G.isClient, _G.isServer
        local prevMs = _G.getTimeInMillis
        local clockMs = 10000
        _G.getTimeInMillis = function() return clockMs end
        _G.isClient = function() return false end
        _G.isServer = function() return false end

        local Transport = require "PsychopatzCore/Runtime/PC_Transport"
        local RadioState = require "PsychopatzCore/Radio/PC_RadioDeviceState"
        local Incoming = require "PsychopatzCore/Radio/PsychopatzRadioIncomingCall"
        local Toast = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioIncomingToast_UI"

        RadioState.ClearRepeaters()
        Incoming.ResetForTests()
        Toast.Hide()

        local walkie = makeMockDevice({ portable = true, range = 800 })
        local ham = makeMockDevice({ portable = false, range = 9000, x = 100, y = 100 })
        local player = makeMockPlayer(200, 200, walkie)
        _G.getSpecificPlayer = function() return player end

        local answeredLog, declinedLog, missedLog = {}, {}, {}
        Incoming.RegisterCallType("test.routine_call", {
            priority = 50,
            ringDurationSec = 10,
            ringIntervalMs = 2000,
            requireRFLink = true,
            resolveCallerLabel = function() return "Anna | Merchant" end,
            resolveFrequencyKhz = function() return 98400 end,
            buildConversation = function(call)
                answeredLog[#answeredLog + 1] = call.callID
                return true
            end,
            onDecline = function(call, reason)
                declinedLog[#declinedLog + 1] = tostring(call.callID) .. ":" .. tostring(reason)
            end,
            onMissed = function(call, reason)
                missedLog[#missedLog + 1] = tostring(call.callID) .. ":" .. tostring(reason)
            end,
        })
        Incoming.RegisterCallType("test.sos_call", {
            priority = 100,
            ringDurationSec = 15,
            requireRFLink = true,
            buildConversation = function(call)
                answeredLog[#answeredLog + 1] = "SOS:" .. tostring(call.callID)
                return true
            end,
        })

        -- 1. Radio OFF -> NEVER rings; logs cleanly as missed call
        walkie._powered = false
        local okOff = Incoming.DispatchToPlayer(player, {
            callType = "test.routine_call",
            dedupeKey = "k:off",
            actorID = "npc_anna",
            callerPos = { x = 300, y = 200 },
        })
        Transport.FlushLoopback()
        T.equal(okOff, true, "server dispatch accepted")
        T.equal(Incoming.IsRinging(), false, "radio OFF must never ring")
        T.equal(#Incoming.ListMissed(), 1, "radio OFF logs missed call")
        T.equal(#missedLog, 1, "onMissed callback invoked")

        -- 2. Radio ON, out of handheld range (3000 tiles), then enabled by Base HAM Repeater!
        walkie._powered = true
        clockMs = 30000
        Incoming.DispatchToPlayer(player, {
            callType = "test.routine_call",
            dedupeKey = "k:oor",
            actorID = "npc_anna",
            callerPos = { x = 3200, y = 200 },
        })
        Transport.FlushLoopback()
        T.equal(Incoming.IsRinging(), false, "out-of-range caller does not ring without HAM repeater")

        RadioState.RegisterBaseRepeater(ham, 100, 100, 0, player)
        clockMs = 50000
        Incoming.DispatchToPlayer(player, {
            callType = "test.routine_call",
            dedupeKey = "k:ham_ok",
            actorID = "npc_anna",
            callerPos = { x = 3200, y = 200 },
        })
        Transport.FlushLoopback()
        T.equal(Incoming.IsRinging(), true, "powered Base HAM Repeater lets distant call ring on handheld")
        local active = Incoming.GetActive()
        T.equal(active.callerLabel, "Anna | Merchant", "resolveCallerLabel applies knowledge-gated label")
        T.equal(active.freqKhz, 98400, "resolveFrequencyKhz resolves frequency automatically")
        T.equal(active.viaRepeater, true, "viaRepeater flag set on HAM relayed call")
        T.truthy(Toast.instance ~= nil, "non-blocking incoming toast shown automatically while Radio OS closed")
        T.truthy(#player._sounds >= 1, "local ring chirp played")

        -- 3. Dedupe key prevents double-ringing
        local dupOk, dupReason = Incoming.DispatchToPlayer(player, {
            callType = "test.routine_call",
            dedupeKey = "k:ham_ok",
            actorID = "npc_anna",
            callerPos = { x = 3200, y = 200 },
        })
        T.equal(dupOk, false, "duplicate dedupeKey rejected")
        T.equal(dupReason, "deduped", "dedupe reason reported")

        -- 4. Priority preemption: SOS (100) preempts routine (50) and re-queues routine call
        Incoming.DispatchToPlayer(player, {
            callType = "test.sos_call",
            dedupeKey = "k:sos",
            actorID = "npc_buddy",
            callerLabel = "Buddy",
            freqKhz = 101200,
            callerPos = { x = 300, y = 200 },
        })
        Transport.FlushLoopback()
        T.equal(Incoming.GetActive().callType, "test.sos_call", "SOS preempts lower-priority ringing call")

        -- Answer SOS -> clears SOS, hides toast, invokes buildConversation
        local ansOk, opened = Incoming.Answer()
        T.equal(ansOk, true, "Answer succeeds")
        T.equal(opened, true, "buildConversation returned true")
        T.equal(Toast.instance, nil, "toast hides cleanly on Answer")
        T.truthy(string.find(answeredLog[#answeredLog], "SOS:", 1, true) ~= nil, "SOS conversation opened")

        -- 5. Timeout auto-declines ringing call into missed log and promotes any queued call
        Incoming.ResetForTests()
        clockMs = 80000
        Incoming.DispatchToPlayer(player, {
            callType = "test.routine_call",
            dedupeKey = "k:timeout",
            actorID = "npc_timeout",
            callerPos = { x = 300, y = 200 },
            ringDurationSec = 10,
        })
        Transport.FlushLoopback()
        T.equal(Incoming.IsRinging(), true, "new call ringing")
        clockMs = 95000 -- 15s elapsed > 10s ringDurationSec
        Incoming.Update(clockMs)
        T.equal(Incoming.IsRinging(), false, "timed-out call stops ringing")
        T.truthy(#declinedLog >= 1 and string.find(declinedLog[#declinedLog], "timeout", 1, true) ~= nil,
            "timeout decline callback fired")

        -- 6. Alarm-like ringing when holstered OR nested inside a backpack (even with mic muted!)
        Incoming.ResetForTests()
        RadioState.ClearRepeaters()
        local bagWalkie = makeMockDevice({ portable = true, range = 900, micMuted = true })
        local backpack = {
            getInventory = function()
                return { getItems = function() return { bagWalkie } end }
            end,
        }
        local bagPlayer = makeMockPlayer(200, 200, nil, {
            inventory = { getItems = function() return { backpack } end },
        })
        _G.getSpecificPlayer = function() return bagPlayer end
        clockMs = 120000
        local bagOk = Incoming.DispatchToPlayer(bagPlayer, {
            callType = "core.debug_incoming_call",
            dedupeKey = "k:bag_alarm",
            actorID = "debug:caller",
            callerLabel = "Test Caller",
            freqKhz = 98400,
            callerPos = { x = 350, y = 200 },
        })
        Transport.FlushLoopback()
        T.equal(bagOk, true, "dispatch to player with walkie in backpack succeeds")
        T.equal(Incoming.IsRinging(), true, "powered walkie inside backpack rings like an alarm even with mic muted")
        T.equal(Incoming.GetActive().devicePlacement, "bag", "device placement detects 'bag'")
        T.truthy(#bagPlayer._spoken >= 1 and string.find(bagPlayer._spoken[1], "BAG", 1, true) ~= nil,
            "alarm overhead cue indicates [BAG] placement: " .. tostring(bagPlayer._spoken[1]))
        Incoming.Decline(nil, "test_done")

        -- Belt-holstered walkie check
        local beltWalkie = makeMockDevice({ portable = true, range = 900, micMuted = true })
        local beltPlayer = makeMockPlayer(200, 200, nil, {
            attached = {
                size = function() return 1 end,
                get = function() return { getItem = function() return beltWalkie end } end,
            },
        })
        _G.getSpecificPlayer = function() return beltPlayer end
        clockMs = 140000
        Incoming.DispatchToPlayer(beltPlayer, {
            callType = "core.debug_incoming_call",
            dedupeKey = "k:belt_alarm",
            actorID = "debug:belt",
            callerLabel = "Belt Caller",
            freqKhz = 98400,
            callerPos = { x = 320, y = 200 },
        })
        Transport.FlushLoopback()
        T.equal(Incoming.IsRinging(), true, "holstered walkie on belt rings like an alarm")
        T.equal(Incoming.GetActive().devicePlacement, "belt", "device placement detects 'belt'")
        Incoming.Decline(nil, "test_done")

        Incoming.UnregisterCallType("test.routine_call")
        Incoming.UnregisterCallType("test.sos_call")
        Incoming.ResetForTests()
        RadioState.ClearRepeaters()
        Toast.Hide()
        _G.getSpecificPlayer = prevPlayer
        _G.isClient, _G.isServer = prevIsClient, prevIsServer
        _G.getTimeInMillis = prevMs
    end)
end)

T.finish()
