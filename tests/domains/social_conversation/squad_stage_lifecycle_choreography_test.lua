-- Phase 4A regression suite for SquadStage Unified Lifecycle posture state
-- machine, DangerGuard OutQuick threat scramble, en_route/rain standing guard,
-- posture continuity across Talk -> Return to Squad, and bounded AmbientCircleRunner chatter.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeMockPanel(hasWeapon)
    local p = {
        portraitAnimationEnabled = true,
        animations = {},
        postureState = nil,
        weaponStance = "idle",
        tempProp = nil,
        tempPropCleared = 0,
        walking = false,
        facialFeeling = nil,
        speechPulses = {},
    }
    function p:hasArmedPreviewWeapon() return hasWeapon == true end
    function p:playAnimation(id, dur) self.animations[#self.animations + 1] = { id = id, dur = dur }; return true end
    function p:setPostureState(st) self.postureState = st; return st end
    function p:setWeaponStance(st) self.weaponStance = st; return true end
    function p:setTemporaryProp(ft, opts) self.tempProp = { ft = ft, opts = opts }; return true end
    function p:clearTemporaryProp() self.tempProp = nil; self.tempPropCleared = self.tempPropCleared + 1; return true end
    function p:setWalking(w) self.walking = w == true; return true end
    function p:setFacialFeeling(f) self.facialFeeling = f end
    function p:setPortraitBounds(x, y, w, h) self._bounds = { x = x, y = y, w = w, h = h } end
    function p:applyCameraState() end
    function p:pulseSpeech(text, gesture) self.speechPulses[#self.speechPulses + 1] = { text = text, gesture = gesture } end
    return p
end

T.suite("social_conversation.squad_stage_lifecycle_choreography", function()
    T.test("posture_state_machine_outquick_scramble_en_route_rain_continuity_and_banter", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local now = 10000
        getTimeInMillis = function() return now end
        IsoDirections = { S = "S", SE = "SE", SW = "SW" }

        -- Load SquadStage Lifecycle & Banter directly against a minimal Stage harness
        local Clock = require("PsychopatzCore/Runtime/PC_WorldClock")
        local Ambient = require("PsychopatzCore/ConvoEngine/AmbientCircleRunner")
        Clock.SetTestWorldAgeHours(24 + 13.0) -- lunch window
        Ambient.Reset()

        PsychopatzConversationSquadStage = {
            GLIDE_MS = 480,
            ENTRANCE_MS = 520,
            Internal = {
                nowMillis = function() return now end,
                applyMemberStance = function(slot, alert)
                    if alert and slot.panel and slot.panel:hasArmedPreviewWeapon() then
                        slot.panel:setWeaponStance("aim")
                    end
                end,
            },
        }
        local Stage = PsychopatzConversationSquadStage
        require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Lifecycle")
        require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage_Banter")

        local mirrored = {}
        local function makeStage(opts)
            opts = opts or {}
            local st = setmetatable({
                travelState = opts.travelState or "parked",
                departureStage = opts.departureStage or "settled",
                _env = opts.env or { indoors = false, raining = false, cold = false },
                _alertActive = false,
                _animationsPaused = false,
                owner = {
                    closing = false, paused = false, suspended = false,
                    session = { busy = false },
                    host = {
                        mirrorAmbientLine = function(_, spID, spName, text)
                            mirrored[#mirrored + 1] = { speakerID = spID, speakerName = spName, text = text }
                            return true
                        end,
                    },
                },
                members = {
                    { actorID = "m_lead", internalRole = "merchant", isLeader = true, displayName = "Clara", quirk = "smoker", foodProp = "Base.Peaches" },
                    { actorID = "g_watch", internalRole = "guard", displayName = "Hector", personality = { bravery = 20, loyalty = 85 } },
                    { actorID = "g_rest", internalRole = "guard", displayName = "Mina", personality = { bravery = 85, loyalty = 40 } },
                },
                slots = {},
            }, { __index = Stage })
            st.slots[1] = { actorID = "m_lead", displayName = "Clara", member = st.members[1], panel = makeMockPanel(false), isFront = true, mood = "friendly", bounds = { x = 0, y = 0, w = 160, h = 220 } }
            st.slots[2] = { actorID = "g_watch", displayName = "Hector", member = st.members[2], panel = makeMockPanel(true), isFront = false, mood = "cautious", bounds = { x = 160, y = 0, w = 160, h = 220 } }
            st.slots[3] = { actorID = "g_rest", displayName = "Mina", member = st.members[3], panel = makeMockPanel(true), isFront = false, mood = "neutral", bounds = { x = 320, y = 0, w = 160, h = 220 } }
            function st:pulseSpeech(actorID, text, gesture)
                for i = 1, #self.slots do
                    if self.slots[i].actorID == actorID then
                        self.slots[i].lastSpokenAt = now
                        self.slots[i].panel:pulseSpeech(text, gesture)
                        return true
                    end
                end
                return false
            end
            function st:pushAmbientLine(spID, spName, text)
                self.owner.host:mirrorAmbientLine(spID, spName, text)
                self:pulseSpeech(spID, text)
                return true
            end
            return st
        end

        -- 1. Campfire inward facing: left=SE, center=S, right=SW, front=S
        T.equal(Stage.Internal.campfireDirForIndex(1, 3, false), "SE")
        T.equal(Stage.Internal.campfireDirForIndex(2, 3, false), "S")
        T.equal(Stage.Internal.campfireDirForIndex(3, 3, false), "SW")
        T.equal(Stage.Internal.campfireDirForIndex(1, 3, true), "S")

        -- 2. En-route & outdoor rain NEVER allow sitting
        local enRouteStage = makeStage({ travelState = "en_route" })
        enRouteStage:initializeSlotPostures()
        T.equal(enRouteStage.slots[2].postureState, "standing_idle")
        T.equal(enRouteStage.slots[3].postureState, "standing_idle")

        local rainStage = makeStage({ travelState = "parked", env = { raining = true, indoors = false } })
        rainStage:initializeSlotPostures()
        T.equal(rainStage.slots[2].postureState, "standing_idle")
        T.equal(rainStage.slots[3].postureState, "standing_idle")

        -- 3. Parked dry camp: off-duty guard sits, selection holds glide through stand_up -> walking_forward -> front_ready
        Clock.SetTestWorldAgeHours(24 + 16.5) -- dry afternoon downtime
        local camp = makeStage({ travelState = "parked", env = { indoors = false, raining = false, cold = true } })
        camp:initializeSlotPostures()
        local seatedSlot = camp.slots[3]
        seatedSlot.postureState = "seated"
        seatedSlot.lifecycle = { activity = "eating", canSit = true, posture = "seated_ground" }
        camp:applySlotPostureVisual(seatedSlot, seatedSlot.lifecycle, now)
        T.truthy(seatedSlot.panel.tempProp ~= nil and seatedSlot.panel.tempProp.opts.hand == "secondary", "seated eating attaches secondary prop")

        -- Snapshot postures for Talk -> Return to Squad continuity
        local saved = camp:getSlotPostures()
        T.equal(saved.g_rest.isSeated, true, "getSlotPostures captures seated background member")

        -- Selecting seated eating member stamps interruptedActivity, clears prop, holds glide until sit_out completes
        camp:beginSlotTransition(seatedSlot, true, now)
        T.equal(seatedSlot.interruptedActivity, "eating", "interruptedActivity stamped on mid-meal selection")
        T.equal(seatedSlot.panel.tempProp, nil, "temp prop cleared immediately on selection")
        T.equal(seatedSlot.postureState, "standing_up")
        T.truthy(seatedSlot.glideHoldUntil == now + Stage.STAND_UP_MS, "bounds glide held during stand-up")

        now = now + Stage.STAND_UP_MS + 10
        camp:stepSlotPostureTransitions(now)
        T.equal(seatedSlot.postureState, "walking_forward", "transitions to walking_forward after sit_out")
        T.equal(seatedSlot.panel.walking, true)
        seatedSlot.isFront = true
        camp:onSlotWalkCompleted(seatedSlot, now)
        T.equal(seatedSlot.postureState, "front_ready")

        -- 4. Returning from Talk restores saved postures directly
        local restored = makeStage({ travelState = "parked", env = { indoors = false, raining = false, cold = false } })
        restored:initializeSlotPostures(saved)
        T.equal(restored.slots[3].postureState, "seated", "saved seated posture restored cleanly on return")

        -- 5. DangerGuard OutQuick threat scramble drops prop, plays sit_out_quick, aims weapon, delivers watch guard warning
        restored.slots[2].lifecycle = { activity = "watch_standing", onWatch = true, canSit = false }
        restored:applyAlertStance(true, { text = "Heads up - walkers past the fence!" })
        T.equal(restored.slots[3].postureState, "alert_scramble", "seated slot scrambles via sit_out_quick")
        T.equal(restored.slots[3].panel.animations[#restored.slots[3].panel.animations].id, "posture.sit_out_quick")
        T.truthy(#restored.slots[2].panel.speechPulses == 1, "on-watch guard delivers DangerGuard warning")
        T.equal(restored.slots[2].lastSpokenAt, now, "speaker glow timestamp stamped on watch guard")
        now = now + Stage.OUT_QUICK_MS + 10
        restored:stepSlotPostureTransitions(now)
        T.equal(restored.slots[3].postureState, "alert")
        T.equal(restored.slots[3].panel.weaponStance, "aim")
        restored:applyAlertStance(false)

        -- 6. Bounded AmbientCircleRunner chatter pauses on busy, emits mirrored lines, stamps 60s topic TTL, and yields on click
        restored.owner.session.busy = true
        now = now + 25000
        T.equal(restored:stepAmbientBanter(now), false, "ambient banter pauses while session.busy")
        restored.owner.session.busy = false
        restored._nextBanterAt = now - 100
        local ran = restored:stepAmbientBanter(now)
        T.equal(ran, true, "ambient banter opens & delivers turn when idle")
        T.truthy(#mirrored >= 1, "SquadStage ambient line mirrored to Host")
        local topicFound = false
        for i = 1, #restored.slots do
            if restored:getSlotAmbientTopic(restored.slots[i], now) ~= nil then topicFound = true end
        end
        T.truthy(topicFound, "lastAmbientTopic stamped with 60s TTL")
        restored:yieldAmbientBanter()
        T.equal(restored._ambientCircle, nil, "ambient banter yields immediately on player action")

        Clock.Reset()
    end)
end)

T.finish("social_conversation.squad_stage_lifecycle_choreography")
