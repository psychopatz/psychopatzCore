-- Unified DailyLifecycle posture state machine, DangerGuard OutQuick scramble,
-- campfire facing, and posture continuity for PsychopatzConversationSquadStage.
-- Voice reflexes, micro-idles, and bounded AmbientCircleRunner chatter live in
-- PsychopatzConversationSquadStage_Banter.lua. Kahlua2-safe Lua 5.1.

local Stage = PsychopatzConversationSquadStage
local Internal = Stage.Internal
local nowMillis = Internal.nowMillis
local WorldClock = require "PsychopatzCore/Runtime/PC_WorldClock"
local DailyLifecycle = require "PsychopatzCore/Actors/PsychopatzActorDailyLifecycle"

Stage.STAND_UP_MS = 800
Stage.SIT_DOWN_MS = 850
Stage.OUT_QUICK_MS = 420
Stage.AMBIENT_TOPIC_TTL_MS = 60000

local PROP_BY_ACTIVITY = {
    eating = { defaultItem = "Base.TinnedBeans", stateSeated = "eat_seated_box", stateStand = "eat_box", facial = "eat" },
    drinking = { defaultItem = "Base.WaterBottle", stateSeated = "drink_bottle", stateStand = "drink_bottle", facial = "drink" },
    smoking = { defaultItem = "Base.Cigarettes", stateSeated = "smoke", stateStand = "smoke", facial = "smoke" },
    reading = { defaultItem = "Base.Book", stateSeated = "read_book", stateStand = "read_book", facial = nil },
}

local function campfireDirForIndex(idx, count, isFront)
    if isFront or count <= 1 then return "S" end
    local mid = (count + 1) * 0.5
    if idx < mid - 0.25 then return "SE" end
    if idx > mid + 0.25 then return "SW" end
    return "S"
end

Internal.campfireDirForIndex = campfireDirForIndex

function Stage:resolveSlotLifecycle(slot, worldAgeHours)
    if not slot then return nil end
    local member = type(slot.member) == "table" and slot.member or {}
    local hours = tonumber(worldAgeHours)
    if hours == nil then
        local h = WorldClock.GetWorldAgeHours()
        hours = tonumber(h) or 0
    end
    local snap = DailyLifecycle.Resolve(member, {
        worldAgeHours = hours,
        travelState = member.travelState or self.travelState or "parked",
        departureStage = member.departureStage or self.departureStage or "settled",
        alertActive = self._alertActive == true,
        env = self._env,
        groupMembers = self.members,
    })
    slot.lifecycle = snap
    return snap
end

function Stage:applySlotPostureVisual(slot, snap, now)
    local p = slot and slot.panel or nil
    if not p or not snap then return end
    local member = slot.member or {}
    local isSeated = (slot.postureState == "seated")
    local act = snap.activity
    local propDef = PROP_BY_ACTIVITY[act]

    if self._alertActive == true then
        if p.clearTemporaryProp then p:clearTemporaryProp() end
        if p.setPostureState then p:setPostureState(nil) end
        if p.hasArmedPreviewWeapon and p:hasArmedPreviewWeapon() and p.setWeaponStance then
            p:setWeaponStance("aim")
        end
        slot.activePropHint = nil
        return
    end

    if slot.isFront == true then
        if p.clearTemporaryProp then p:clearTemporaryProp() end
        if p.setPostureState then p:setPostureState(nil) end
        if p.hasArmedPreviewWeapon and p:hasArmedPreviewWeapon() and p.setWeaponStance then
            p:setWeaponStance(slot.mood == "hostile" and "aim" or "idle")
        end
        slot.activePropHint = nil
        return
    end

    if propDef then
        local itemType = (act == "eating" and member.foodProp)
            or (act == "drinking" and member.drinkProp)
            or propDef.defaultItem
        if p.setTemporaryProp then
            p:setTemporaryProp(itemType, {
                hand = "secondary",
                stowWeapon = true,
                facialActivity = propDef.facial,
            })
        end
        local stateName = isSeated and propDef.stateSeated or propDef.stateStand
        if p.setPostureState then p:setPostureState(stateName) end
        slot.activePropHint = snap.propHint or act
        if act == "smoking" and type(self.tryPlayAmbientVoice) == "function" then
            self:tryPlayAmbientVoice(slot, "action.smoke", now)
        end
        return
    end

    if isSeated and (act == "warming_hands" or snap.preferWarmHands == true) then
        if p.setTemporaryProp then p:setTemporaryProp(nil, { stowWeapon = true }) end
        if p.setPostureState then p:setPostureState("sit_warm_hands") end
        slot.activePropHint = "warm_hands"
        return
    end

    if p.clearTemporaryProp then p:clearTemporaryProp() end
    slot.activePropHint = nil
    if isSeated then
        if p.setPostureState then p:setPostureState("sit_ground") end
    else
        if p.setPostureState then p:setPostureState(nil) end
        if p.hasArmedPreviewWeapon and p:hasArmedPreviewWeapon() and p.setWeaponStance then
            p:setWeaponStance(slot.mood == "hostile" and "aim" or "idle")
        end
    end
end

function Stage:initializeSlotPostures(savedPostures)
    local now = nowMillis()
    local h = WorldClock.GetWorldAgeHours()
    local hours = tonumber(h) or 0
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot then
            local snap = self:resolveSlotLifecycle(slot, hours)
            local saved = type(savedPostures) == "table" and savedPostures[slot.actorID] or nil
            if self._alertActive == true then
                slot.postureState = "alert"
            elseif slot.isFront == true then
                slot.postureState = "front_ready"
            elseif saved and saved.isSeated == true and snap and snap.canSit == true then
                slot.postureState = "seated"
            elseif saved and saved.isSeated == false then
                slot.postureState = "standing_idle"
            elseif snap and snap.canSit == true and (snap.posture == "seated_ground" or snap.posture == "seated_chair") then
                slot.postureState = "seated"
            else
                slot.postureState = "standing_idle"
            end
            self:applySlotPostureVisual(slot, snap, now)
        end
    end
end

function Stage:getSlotPostures()
    local out = {}
    for i = 1, #(self.slots or {}) do
        local s = self.slots[i]
        if s and s.actorID ~= "" then
            out[s.actorID] = {
                postureState = s.postureState or "standing_idle",
                isSeated = (s.postureState == "seated" or s.postureState == "sitting_down"),
                isFront = s.isFront == true,
                activity = s.lifecycle and s.lifecycle.activity or nil,
                propHint = s.activePropHint,
            }
        end
    end
    return out
end

function Stage:getSlotAmbientTopic(slot, now)
    local info = slot and slot.lastAmbientTopic or nil
    if type(info) ~= "table" then return nil end
    now = tonumber(now) or nowMillis()
    if (now - (tonumber(info.at) or 0)) > Stage.AMBIENT_TOPIC_TTL_MS then
        slot.lastAmbientTopic = nil
        return nil
    end
    return info
end

function Stage:beginSlotTransition(slot, becomingFront, now)
    local p = slot and slot.panel or nil
    if not p then return end
    now = tonumber(now) or nowMillis()
    if becomingFront then
        local act = slot.lifecycle and slot.lifecycle.activity or nil
        if act == "eating" or act == "drinking" or act == "smoking" or act == "reading" then
            slot.interruptedActivity = act
        else
            slot.interruptedActivity = nil
        end
        if p.clearTemporaryProp then p:clearTemporaryProp() end
        slot.activePropHint = nil
        if slot.postureState == "seated" or slot.postureState == "sitting_down" then
            slot.postureState = "standing_up"
            slot.standUpUntil = now + Stage.STAND_UP_MS
            slot.glideHoldUntil = slot.standUpUntil
            slot.glideStartAt = nil
            if p.setPostureState then p:setPostureState(nil) end
            p:playAnimation("posture.sit_out", Stage.STAND_UP_MS)
        else
            slot.postureState = "walking_forward"
            slot.walkingUntil = now + Stage.GLIDE_MS
            if p.setPostureState then p:setPostureState(nil) end
            if p.setWalking then p:setWalking(true, Stage.GLIDE_MS + 60) end
        end
    else
        slot.interruptedActivity = nil
        slot.postureState = "walking_back"
        slot.walkingUntil = now + Stage.GLIDE_MS
        if p.setWalking then p:setWalking(true, Stage.GLIDE_MS + 60) end
    end
end

function Stage:stepSlotPostureTransitions(now)
    now = tonumber(now) or nowMillis()
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local p = slot and slot.panel or nil
        if slot and p then
            if slot.postureState == "standing_up" and slot.standUpUntil and now >= slot.standUpUntil then
                slot.standUpUntil = nil
                slot.glideHoldUntil = nil
                slot.postureState = "walking_forward"
                slot.glideStartAt = now
                slot.walkingUntil = now + Stage.GLIDE_MS
                if p.setWalking then p:setWalking(true, Stage.GLIDE_MS + 60) end
            elseif slot.postureState == "sitting_down" and slot.sitDownUntil and now >= slot.sitDownUntil then
                slot.sitDownUntil = nil
                slot.postureState = "seated"
                local snap = self:resolveSlotLifecycle(slot)
                self:applySlotPostureVisual(slot, snap, now)
            elseif slot.postureState == "alert_scramble" and slot.scrambleUntil and now >= slot.scrambleUntil then
                slot.scrambleUntil = nil
                slot.postureState = "alert"
                self:applySlotPostureVisual(slot, slot.lifecycle or { activity = "alert", canSit = false }, now)
            end
        end
    end
end

function Stage:onSlotWalkCompleted(slot, now)
    if not slot then return end
    now = tonumber(now) or nowMillis()
    if self._alertActive == true then
        slot.postureState = "alert"
        self:applySlotPostureVisual(slot, self:resolveSlotLifecycle(slot), now)
        return
    end
    if slot.isFront == true then
        slot.postureState = "front_ready"
        Internal.applyMemberStance(slot, false, true)
    else
        local snap = self:resolveSlotLifecycle(slot)
        if snap and snap.canSit == true and (snap.posture == "seated_ground" or snap.posture == "seated_chair") then
            slot.postureState = "sitting_down"
            slot.sitDownUntil = now + Stage.SIT_DOWN_MS
            if slot.panel and slot.panel.playAnimation then
                slot.panel:playAnimation("posture.sit_in", Stage.SIT_DOWN_MS)
            end
        else
            slot.postureState = "standing_idle"
            self:applySlotPostureVisual(slot, snap, now)
        end
    end
end

function Stage:applyAlertStance(alertActive, info)
    alertActive = alertActive == true
    local now = nowMillis()
    self._alertActive = alertActive
    if alertActive and type(self.yieldAmbientBanter) == "function" then
        self:yieldAmbientBanter()
    end
    local watchSlot = nil
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local p = slot and slot.panel or nil
        if slot and p then
            if alertActive then
                if not watchSlot and (slot.lifecycle and slot.lifecycle.onWatch == true) then
                    watchSlot = slot
                end
                local wasSeated = (slot.postureState == "seated" or slot.postureState == "sitting_down")
                if p.clearTemporaryProp then p:clearTemporaryProp() end
                slot.activePropHint = nil
                if p.setPostureState then p:setPostureState(nil) end
                if wasSeated then
                    slot.postureState = "alert_scramble"
                    slot.scrambleUntil = now + Stage.OUT_QUICK_MS
                    p:playAnimation("posture.sit_out_quick", Stage.OUT_QUICK_MS)
                else
                    slot.postureState = "alert"
                    Internal.applyMemberStance(slot, true, false)
                end
            else
                slot.scrambleUntil = nil
                local snap = self:resolveSlotLifecycle(slot)
                slot.postureState = slot.isFront and "front_ready"
                    or ((snap and snap.canSit and (snap.posture == "seated_ground" or snap.posture == "seated_chair")) and "seated" or "standing_idle")
                self:applySlotPostureVisual(slot, snap, now)
                Internal.applyMemberStance(slot, false, false)
            end
        end
    end
    if alertActive then
        watchSlot = watchSlot or self.slots[2] or self.slots[1]
        if watchSlot then
            if type(self.tryPlayAmbientVoice) == "function" then
                self:tryPlayAmbientVoice(watchSlot, "combat.startle", now)
            end
            if type(info) == "table" and type(info.text) == "string" and info.text ~= "" then
                self:pulseSpeech(watchSlot.actorID, info.text, "reaction.freeze")
            end
        end
    end
end

return Stage
