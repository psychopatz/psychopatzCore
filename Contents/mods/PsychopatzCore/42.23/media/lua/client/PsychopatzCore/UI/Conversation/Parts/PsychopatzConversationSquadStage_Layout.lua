-- Slot layout, pagination, camera glide, and avatar lifecycle for SquadStage.

local Stage = PsychopatzConversationSquadStage
local Internal = Stage.Internal
local nowMillis = Internal.nowMillis
local cloneSpecAsFullBody = Internal.cloneSpecAsFullBody
local easeOutCubic = Internal.easeOutCubic
local classifyRelationshipMood = Internal.classifyRelationshipMood
local applyMemberStance = Internal.applyMemberStance

local function homeSlotNorm(i, count)
    if count <= 1 then return 0.50, 0.28 end
    local span = math.min(0.76, 0.22 * (count - 1))
    local leftEdge = 0.50 - span * 0.5
    local cx = leftEdge + (span * (i - 1) / (count - 1))
    local wFrac = math.max(0.15, math.min(0.24, 0.90 / count))
    return cx, wFrac
end

local function applySlotCamera(panel, targetZoom, targetYOffset, dirName, animate)
    if not panel then return end
    local dir = (IsoDirections and dirName and IsoDirections[dirName])
        or (IsoDirections and IsoDirections.S)
        or panel.direction
    local now = nowMillis()
    if animate and panel.getRenderedCamera then
        local from = panel:getRenderedCamera(now)
        if from then
            panel.cameraTransition = {
                startedAt = now,
                from = {
                    zoom = tonumber(from.zoom) or targetZoom,
                    xOffset = tonumber(from.xOffset) or 0,
                    yOffset = tonumber(from.yOffset) or targetYOffset,
                },
            }
        end
    else
        panel.cameraTransition = nil
    end
    panel.zoom = targetZoom
    panel.xOffset = 0
    panel.yOffset = targetYOffset
    panel.direction = dir
    if type(panel.applyCameraState) == "function" then
        pcall(panel.applyCameraState, panel, now)
    end
end

local function computeSlotCamera(slotW, slotH, isActive)
    slotW = math.max(64, tonumber(slotW) or 160)
    slotH = math.max(64, tonumber(slotH) or 200)
    local targetSizeV = isActive and 23.4 or 31.2
    local xScale = slotW / slotH
    local minAspect = isActive and 0.62 or 0.56
    if xScale < minAspect then
        targetSizeV = targetSizeV * (minAspect / math.max(0.25, xScale))
    end
    local zoom = math.max(-22, math.min(6, 25 - targetSizeV))
    local yOffset = isActive and -0.49 or -0.43
    return zoom, yOffset
end

local function installClickBridge(stageSelf, target, slotIndex)
    if not target then return end
    local baseMouseDown = target.onMouseDown
    function target:onMouseDown(mx, my)
        if stageSelf.editMode == true then return false end
        if stageSelf:onAvatarClicked(slotIndex) then return true end
        if type(baseMouseDown) == "function" then
            return baseMouseDown(self, mx, my)
        end
        return false
    end
end

function Stage:pageCount()
    local total = #(self.members or {})
    return math.max(1, math.ceil(total / Stage.MAX_AVATARS))
end

function Stage:visibleSlice()
    local total = #(self.members or {})
    local pages = self:pageCount()
    self.pageIndex = math.max(1, math.min(pages, tonumber(self.pageIndex) or 1))
    local startIdx = (self.pageIndex - 1) * Stage.MAX_AVATARS + 1
    local endIdx = math.min(total, startIdx + Stage.MAX_AVATARS - 1)
    local slice = {}
    for i = startIdx, endIdx do
        slice[#slice + 1] = self.members[i]
    end
    return slice
end

function Stage:shiftPage(delta)
    local pages = self:pageCount()
    if pages <= 1 then return false end
    local nextPage = ((self.pageIndex - 1 + delta) % pages) + 1
    if nextPage == self.pageIndex then return false end
    self.pageIndex = nextPage
    self:closeActionMenu(true)
    self:buildSlots()
    return true
end

function Stage:computeSlotTargets()
    local count = #self.slots
    if count == 0 then return end
    local headerH = self.headerHeight or 24
    local innerTop = headerH + 2
    local innerH = math.max(80, self.height - innerTop - Stage.PLATE_RESERVE)
    local activeID = tostring(self.activeActorID or "")
    local now = nowMillis()

    local activeHomeCx = 0.50
    for i = 1, count do
        local slot = self.slots[i]
        local homeCx, wFrac = homeSlotNorm(i, count)
        local isActive = (slot.actorID == activeID) or (activeID == "" and i == 1)
        if isActive then activeHomeCx = homeCx end

        local w = math.max(96, math.floor(self.width * (isActive and math.max(wFrac, 0.24) or wFrac)))
        local h = innerH
        local cx = math.floor(self.width * homeCx)
        local tx = math.floor(cx - w * 0.5)
        local ty = innerTop

        local wasFront = slot.isFront == true
        slot.homeCx = homeCx
        slot.cx = cx
        slot.isFront = isActive
        slot.targetBounds = { x = tx, y = ty, w = w, h = h }
        if not slot.bounds then
            slot.bounds = { x = tx, y = ty, w = w, h = h }
        end
        slot.fromBounds = { x = slot.bounds.x, y = slot.bounds.y, w = slot.bounds.w, h = slot.bounds.h }
        slot.glideStartAt = now

        if slot.panel then
            -- Active front speaker runs full 50ms facial cadence; background members throttle cleanly.
            slot.panel._facialStepIntervalMs = isActive and 50 or 140
            local zoom, yOffset = computeSlotCamera(w, h, isActive)
            local dirName = Internal.campfireDirForIndex
                and Internal.campfireDirForIndex(i, count, isActive) or "S"
            applySlotCamera(slot.panel, zoom, yOffset, dirName, self._animateNextLayout == true)
            if self._animateNextLayout == true and wasFront ~= isActive then
                if type(self.beginSlotTransition) == "function" then
                    self:beginSlotTransition(slot, isActive, now)
                elseif type(slot.panel.setWalking) == "function" then
                    slot.walkingUntil = now + Stage.GLIDE_MS
                    pcall(slot.panel.setWalking, slot.panel, true, Stage.GLIDE_MS + 60)
                end
            end
        end
    end

    self._bgPanFrom = tonumber(self._bgPanCurrent) or 0
    self._bgPanTarget = (0.50 - activeHomeCx) * 0.045
    self._bgPanStartAt = now
end

function Stage:layoutSlots(animate)
    self._animateNextLayout = animate == true
    self:computeSlotTargets()
    if animate ~= true then
        for i = 1, #self.slots do
            local slot = self.slots[i]
            slot.bounds = {
                x = slot.targetBounds.x,
                y = slot.targetBounds.y,
                w = slot.targetBounds.w,
                h = slot.targetBounds.h,
            }
            slot.glideStartAt = nil
            if slot.panel then
                slot.panel:setPortraitBounds(slot.bounds.x, slot.bounds.y, slot.bounds.w, slot.bounds.h)
                if type(slot.panel.applyCameraState) == "function" then
                    pcall(slot.panel.applyCameraState, slot.panel, nowMillis())
                end
            end
        end
        self._bgPanCurrent = self._bgPanTarget or 0
    end
    if self.nameplateLayer then
        local headerH = tonumber(self.headerHeight) or 24
        local innerTop = headerH + 2
        local innerH = math.max(80, self.height - innerTop - Stage.PLATE_RESERVE)
        self.nameplateLayer:setX(0)
        self.nameplateLayer:setY(innerTop)
        self.nameplateLayer:setWidth(self.width)
        self.nameplateLayer:setHeight(innerH)
    end
end

function Stage:entranceProgress(now)
    if not self._entranceStartAt then return 1 end
    local elapsed = (now or nowMillis()) - self._entranceStartAt
    if elapsed >= Stage.ENTRANCE_MS then
        self._entranceStartAt = nil
        return 1
    end
    return easeOutCubic(elapsed / Stage.ENTRANCE_MS)
end

function Stage:stepGlide()
    local now = nowMillis()
    local ep = self:entranceProgress(now)
    local introActive = ep < 1
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot and slot.targetBounds then
            local bx, by, bw, bh
            if slot.glideHoldUntil and now < slot.glideHoldUntil then
                bx, by, bw, bh = slot.bounds.x, slot.bounds.y, slot.bounds.w, slot.bounds.h
            elseif slot.glideStartAt and slot.fromBounds then
                local p = easeOutCubic((now - slot.glideStartAt) / Stage.GLIDE_MS)
                bx = math.floor(slot.fromBounds.x + (slot.targetBounds.x - slot.fromBounds.x) * p)
                by = math.floor(slot.fromBounds.y + (slot.targetBounds.y - slot.fromBounds.y) * p)
                bw = math.floor(slot.fromBounds.w + (slot.targetBounds.w - slot.fromBounds.w) * p)
                bh = math.floor(slot.fromBounds.h + (slot.targetBounds.h - slot.fromBounds.h) * p)
                if p >= 1 then slot.glideStartAt = nil end
            else
                bx, by, bw, bh = slot.targetBounds.x, slot.targetBounds.y, slot.targetBounds.w, slot.targetBounds.h
            end
            if introActive then
                local drift = 1 - ep
                bx = bx + math.floor(((slot.homeCx or 0.5) - 0.5) * 44 * drift)
                by = by + math.floor(20 * drift)
            end
            if slot.walkingUntil and now < slot.walkingUntil then
                by = by - math.floor(math.abs(math.sin(now / 95)) * 4)
            end
            slot.bounds = { x = bx, y = by, w = bw, h = bh }
            if slot.panel then
                slot.panel:setPortraitBounds(bx, by, bw, bh)
                if slot.walkingUntil and now >= slot.walkingUntil then
                    slot.walkingUntil = nil
                    if type(slot.panel.setWalking) == "function" then
                        pcall(slot.panel.setWalking, slot.panel, false)
                    end
                    if type(self.onSlotWalkCompleted) == "function" then
                        self:onSlotWalkCompleted(slot, now)
                    else
                        applyMemberStance(slot, self._alertActive == true, slot.isFront == true)
                    end
                end
            end
        end
    end
    if self._bgPanStartAt then
        local p = easeOutCubic((now - self._bgPanStartAt) / Stage.GLIDE_MS)
        self._bgPanCurrent = (self._bgPanFrom or 0) + ((self._bgPanTarget or 0) - (self._bgPanFrom or 0)) * p
        if p >= 1 then self._bgPanStartAt = nil end
    end
end

function Stage:createAvatarSlot(member, index)
    local panel = PsychopatzPortraitPanel:new(0, 0, 160, 220, {
        showBackground = false,
        showBorder = false,
        faceOnly = false,
        animate = true,
        portraitAnimation = true,
        animSetName = "zombie",
        stateName = "idle",
        zoom = -5.8,
        xOffset = 0,
        yOffset = -0.44,
        padding = 0,
        screenVariant = "none",
    })
    panel:initialise()
    panel:instantiate()
    local spec = cloneSpecAsFullBody(member.portraitSpec)
    local mood = classifyRelationshipMood(member)
    if spec.previewWeaponPose and spec.previewWeaponStance == nil then
        spec.previewWeaponStance = (mood == "hostile" or self._alertActive == true)
            and "aim" or "idle"
    end
    local bound = panel:setTarget(member.character, spec, true)
    if bound == false then
        if panel.modelView and panel.modelView.setVisible then
            panel.modelView:setVisible(false)
        end
        if panel.setVisible then panel:setVisible(false) end
    end
    installClickBridge(self, panel, index)
    installClickBridge(self, panel.modelView, index)
    self:addChild(panel)
    local slot = {
        member = member,
        actorID = tostring(member.actorID or ""),
        role = tostring(member.role or ""),
        mood = mood,
        displayName = tostring(member.displayName or member.name or "Stranger"),
        panel = panel,
        bounds = { x = 0, y = 0, w = 160, h = 220 },
        cx = 80,
        isFront = false,
        idleTick = 0,
    }
    applyMemberStance(slot, self._alertActive == true, false)
    return slot
end

function Stage:disposeSlots()
    for i = 1, #(self.slots or {}) do
        local old = self.slots[i]
        if old and old.panel then
            if type(old.panel.disposeFacial) == "function" then
                pcall(old.panel.disposeFacial, old.panel)
            end
            if old.panel.modelView then
                if old.panel.modelView.javaObject
                    and type(old.panel.modelView.javaObject.setAnimate) == "function"
                then
                    pcall(old.panel.modelView.javaObject.setAnimate, old.panel.modelView.javaObject, false)
                end
                if old.panel.modelView.setVisible then
                    old.panel.modelView:setVisible(false)
                end
            end
            if old.panel.setVisible then old.panel:setVisible(false) end
            self:removeChild(old.panel)
        end
    end
    self.slots = {}
end

function Stage:buildSlots()
    self:disposeSlots()
    local visible = self:visibleSlice()
    for i = 1, #visible do
        self.slots[i] = self:createAvatarSlot(visible[i], i)
    end
    self:ensureNameplateLayer()
    local returning = self.returningFromMember == true
    self._entranceStartAt = returning and nil or nowMillis()
    self:layoutSlots(false)
    if type(self.initializeSlotPostures) == "function" then
        self:initializeSlotPostures(self.savedSlotPostures)
    end
    self:stepGlide()
    local activeSlot = self:getActiveSlot()
    if not returning and activeSlot and activeSlot.panel and type(activeSlot.panel.setWalking) == "function" then
        activeSlot.postureState = "walking_forward"
        activeSlot.walkingUntil = nowMillis() + Stage.ENTRANCE_MS
        pcall(activeSlot.panel.setWalking, activeSlot.panel, true, Stage.ENTRANCE_MS + 60)
        if type(self.triggerArrivalReactions) == "function" then
            self:triggerArrivalReactions(nowMillis())
        end
    elseif activeSlot then
        activeSlot.postureState = "front_ready"
        applyMemberStance(activeSlot, self._alertActive == true, not returning)
    end
end
