-- Domain test suite: Core Shared PerceptionCache & Unified UI DangerGuard
-- Verifies zero-alloc candidate caching, pluggable candidate providers & entity
-- classifiers, indoor wall-aware filtering, 3-second NPC heads-up countdown,
-- threat-cleared countdown abort, <= 3.5t panic override, OnPlayerDamaged instant
-- close, and atomic TradeWindow + ConversationView teardown (suppressResume=true).

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeMockBody(opts)
    opts = opts or {}
    local body = {
        _x = opts.x or 0,
        _y = opts.y or 0,
        _z = opts.z or 0,
        _dead = opts.dead == true,
        _target = opts.target,
        _modData = opts.modData or {},
        _sq = opts.square,
    }
    function body:getX() return self._x end
    function body:getY() return self._y end
    function body:getZ() return self._z end
    function body:isDead() return self._dead == true end
    function body:getTarget() return self._target end
    function body:getModData() return self._modData end
    function body:getSquare() return self._sq end
    return body
end

local function makeMockPlayer(x, y, z, square)
    local spoken = {}
    local p = {
        _x = x or 100,
        _y = y or 100,
        _z = z or 0,
        _sq = square,
        _spoken = spoken,
    }
    function p:getX() return self._x end
    function p:getY() return self._y end
    function p:getZ() return self._z end
    function p:getSquare() return self._sq end
    function p:Say(msg) spoken[#spoken + 1] = tostring(msg) end
    return p
end

T.suite("world_survivors.perception_cache_and_danger_guard", function()
    T.test("shared_cache_wall_filter_3s_warning_abort_atomic_teardown_and_panic", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })

        local prevPlayer = _G.getSpecificPlayer
        local prevMs = _G.getTimeInMillis
        local clockMs = 10000
        _G.getTimeInMillis = function() return clockMs end

        local Cache = require "PsychopatzCore/World/PsychopatzPerceptionCache"
        local Env = require "PsychopatzCore/World/PsychopatzEnvironment"
        local Guard = require "PsychopatzCore/UI/Conversation/PsychopatzConversationDangerGuard"

        Cache.Reset()
        Guard.ResetForTests()

        local roomObj = { name = "shop" }
        local blockedSq = { id = "outside_sq" }
        local openSq = { id = "inside_sq" }
        local playerSq = {
            getRoom = function() return roomObj end,
            isSomethingTo = function(_, otherSq) return otherSq == blockedSq end,
        }
        local player = makeMockPlayer(100, 100, 0, playerSq)
        _G.getSpecificPlayer = function() return player end

        local worldCandidates = {}
        local providerCalls = 0
        Cache.RegisterCandidateProvider("test.spatial", function(_x, _y, _r, outBuf)
            providerCalls = providerCalls + 1
            local buf = type(outBuf) == "table" and outBuf or {}
            for i = 1, #worldCandidates do buf[i] = worldCandidates[i] end
            for i = #worldCandidates + 1, #buf do buf[i] = nil end
            return buf
        end, 200)

        -- 1. Friendly managed NPC + zombie behind solid indoor wall (> 4.5t) -> NO danger!
        local friendlyNPC = makeMockBody({ x = 102, y = 100, z = 0, modData = { PNC_NPC = true }, square = openSq })
        local walledZed = makeMockBody({ x = 107, y = 100, z = 0, target = player, square = blockedSq })
        worldCandidates = { friendlyNPC, walledZed }

        local snap0 = Cache.GetThreatSnapshot(player, { nowMs = clockMs, force = true })
        T.equal(snap0.approaching, false, "friendly NPC and walled-off indoor zombie do not trigger danger")
        T.equal(providerCalls, 1, "exactly 1 provider query executed")

        -- Second consumer (Environment.GetNearbyThreat) within 250ms reuses the EXACT same cache!
        clockMs = 10100
        local envThreat = Env.GetNearbyThreat(player, { radius = 14 })
        T.equal(envThreat, false, "Environment.GetNearbyThreat reuses Core PerceptionCache")
        T.equal(providerCalls, 1, "zero extra scans when second consumer queries within TTL")

        -- 2. Register mock TradeWindow (@100) and ConversationView (@50) surfaces
        local events = {}
        local tradeOpen, convoOpen = true, true
        local tradeSuppressResume = nil
        local convoImmediate = nil

        Guard.RegisterGuardedSurface("test:trade", {
            priority = 100,
            isOpen = function() return tradeOpen end,
            getContext = function()
                return { player = player, speakerName = "Anna", isTradeWindow = true }
            end,
            warn = function(info) events[#events + 1] = "trade_warn:" .. tostring(info.text) end,
            abortWarn = function() events[#events + 1] = "trade_abort" end,
            close = function(_reason, opts)
                tradeOpen = false
                tradeSuppressResume = opts and opts.suppressResume == true
                events[#events + 1] = "trade_close"
            end,
        })
        Guard.RegisterGuardedSurface("test:convo", {
            priority = 50,
            isOpen = function() return convoOpen end,
            getContext = function()
                return { player = player, speakerName = "Anna", isRadio = false }
            end,
            warn = function(info) events[#events + 1] = "convo_warn:" .. tostring(info.text) end,
            abortWarn = function() events[#events + 1] = "convo_abort" end,
            close = function(_reason, opts)
                convoOpen = false
                convoImmediate = opts and opts.immediate == true
                events[#events + 1] = "convo_close"
            end,
        })

        -- 3. Approaching zombie at 8 tiles east -> triggers 3.0s warning countdown (does NOT instant-close!)
        local approachingZed = makeMockBody({ x = 108, y = 100, z = 0, target = player, square = openSq })
        worldCandidates = { friendlyNPC, approachingZed }
        clockMs = 11000
        Guard.Update(clockMs, true)
        local alert = Guard.GetActiveAlert(clockMs)
        T.truthy(alert ~= nil and alert.active == true, "approaching zombie at 8t starts 3s heads-up countdown")
        T.equal(alert.threatBearing, "the east", "threat bearing identifies east")
        T.equal(tradeOpen, true, "trade stays open during 3s reading window")
        T.equal(convoOpen, true, "conversation stays open during 3s reading window")
        T.truthy(#player._spoken >= 1, "NPC emits heads-up overhead warning")

        -- 4. Companion kills the zombie before 3s completes -> countdown aborts cleanly!
        approachingZed._dead = true
        clockMs = 11600
        Guard.Update(clockMs, true)
        clockMs = 12200 -- past CLEAR_CONFIRM_MS
        Guard.Update(clockMs, true)
        T.equal(Guard.GetActiveAlert(clockMs), nil, "killing threat before 3s cancels danger countdown")
        T.equal(tradeOpen, true, "trade remains open when companion eliminates threat")

        -- 5. New approaching zombie persists for full 3.0s -> atomic teardown (Trade FIRST w/ suppressResume, then Convo!)
        local zed2 = makeMockBody({ x = 107, y = 100, z = 0, target = player, square = openSq })
        worldCandidates = { zed2 }
        events = {}
        clockMs = 15000
        Guard.Update(clockMs, true)
        T.truthy(Guard.GetActiveAlert(clockMs) ~= nil, "second threat starts 3s countdown")
        clockMs = 18050 -- > 3.0s elapsed
        Guard.Update(clockMs, false)
        T.equal(tradeOpen, false, "trade window auto-closed after 3s warning")
        T.equal(convoOpen, false, "suspended conversation/squad view auto-closed atomically")
        T.equal(tradeSuppressResume, true, "TradeWindow closed with suppressResume=true (never returns to Squad View)")
        T.equal(convoImmediate, true, "ConversationView closed with immediate=true (no fade lock)")
        local tradeCloseIdx, convoCloseIdx = 0, 0
        for i = 1, #events do
            if events[i] == "trade_close" then tradeCloseIdx = i end
            if events[i] == "convo_close" then convoCloseIdx = i end
        end
        T.truthy(tradeCloseIdx > 0 and convoCloseIdx > tradeCloseIdx,
            "TradeWindow (@100) closes strictly before ConversationView (@50)")

        -- 6. Immediate panic override at <= 3.5 tiles (Sprinter / doorway ambush)
        tradeOpen, convoOpen = true, true
        local sprinter = makeMockBody({ x = 102.5, y = 100, z = 0, target = player, square = openSq })
        worldCandidates = { sprinter }
        clockMs = 22000
        Guard.Update(clockMs, true)
        T.equal(tradeOpen, false, "panic threat at 2.5t closes TradeWindow immediately (skips 3s wait)")
        T.equal(convoOpen, false, "panic threat at 2.5t closes ConversationView immediately")

        -- 7. Event-driven OnPlayerDamaged instant close
        tradeOpen, convoOpen = true, true
        worldCandidates = {}
        Guard.OnPlayerDamaged(player)
        T.equal(tradeOpen, false, "OnPlayerDamaged immediately closes TradeWindow")
        T.equal(convoOpen, false, "OnPlayerDamaged immediately closes ConversationView")

        Guard.UnregisterGuardedSurface("test:trade")
        Guard.UnregisterGuardedSurface("test:convo")
        Cache.UnregisterCandidateProvider("test.spatial")
        Cache.Reset()
        Guard.ResetForTests()
        _G.getSpecificPlayer = prevPlayer
        _G.getTimeInMillis = prevMs
    end)
end)

T.finish()
