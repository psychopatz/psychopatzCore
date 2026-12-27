-- Physical component state, animation polling, and shell drawing for Radio OS.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Window = OS.Window

local function isTextureReady(texture)
    if not texture then return false end
    if type(texture.isReady) == "function" then
        local ok, ready = pcall(texture.isReady, texture)
        if ok then return ready == true end
    end
    return true
end

function Window:isButtonAnimActive(id)
    local anim = self._buttonAnim
    if not anim or anim.id ~= id then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if not now or now >= (tonumber(anim.untilMs) or 0) then
        self._buttonAnim = nil
        return false
    end
    return true
end

function Window:hasActiveAnimations()
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if self._powerAnim or self._scanState then return true end
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if incoming and type(incoming.IsRinging) == "function" and incoming.IsRinging() then
        return true
    end
    if self._switchAnim then
        local started = tonumber(self._switchAnim.startMs) or 0
        local duration = math.max(1, tonumber(self._switchAnim.durationMs) or 130)
        if now and now < (started + duration) then return true end
        self._switchAnim = nil
    end
    if self.activeDiscoveryBanner and self:activeDiscoveryBanner() then return true end
    if self.activeToast and self:activeToast() then return true end
    if self._buttonAnim then
        if now and now < (tonumber(self._buttonAnim.untilMs) or 0) then return true end
        self._buttonAnim = nil
    end
    for id, anim in pairs(self._knobAnim or {}) do
        if now and now < (tonumber(anim.untilMs) or 0) then return true end
        self._knobAnim[id] = nil
    end
    return false
end

function Window:componentState(component)
    if type(component) ~= "table" then return "idle" end
    local states = component.states or {}
    local id = tostring(component.id or "")
    local kind = tostring(component.kind or "")
    if kind == "rotary" or kind == "knob" then
        local detents = math.max(1, tonumber(component.detents) or 8)
        local isVol = (id == "volume" or component.action == "volume")
        local pos
        local anim = (self._knobAnim or {})[id]
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
        if anim and now and anim.startMs and anim.durationMs and now < (tonumber(anim.untilMs) or 0) then
            local t = math.max(0, math.min(1, (now - anim.startMs) / math.max(1, anim.durationMs)))
            local ease = 1 - (1 - t) * (1 - t) * (1 - t)
            pos = (tonumber(anim.from) or 0) + ((tonumber(anim.to) or 0) - (tonumber(anim.from) or 0)) * ease
        elseif isVol and ((self.context and self.context.powered)
            or (self._knobDetents or {})[id] == nil)
        then
            local info = self.readRadioTelemetry and self:readRadioTelemetry() or nil
            local vol = math.max(0, math.min(1, tonumber(info and info.volume) or 0.5))
            pos = vol * (detents - 1)
        else
            pos = tonumber((self._knobDetents or {})[id]) or 0
        end
        local idx
        if isVol then
            idx = math.max(0, math.min(detents - 1, math.floor(pos + 0.5)))
        else
            idx = math.floor(pos + 0.5) % detents
            if idx < 0 then idx = idx + detents end
        end
        local detentKey = "detent_" .. tostring(idx)
        if states[detentKey] then return detentKey end
        if states.idle then return "idle" end
    end
    if kind == "switch" or id == "power" then
        local pAnim = self._powerAnim or self._switchAnim
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
        if pAnim and now and states.mid then
            local started = tonumber(pAnim.startMs) or tonumber(pAnim.startedAt) or now
            local elapsed = now - started
            if elapsed >= 10 and elapsed <= 115 then return "mid" end
        end
        local switchOn = self._powerSwitchVisual
        if switchOn == nil then switchOn = self.context and self.context.powered == true end
        local stateName = switchOn and "on" or "off"
        if states[stateName] then return stateName end
    end
    if (self._pressedControl == id or self:isButtonAnimActive(id)) and states.pressed then
        return "pressed"
    end
    if kind == "led" then
        local lower = string.lower(id)
        if string.find(lower, "pwr", 1, true) or string.find(lower, "power", 1, true) then
            return self.context and self.context.powered and "on" or "off"
        end
        if string.find(lower, "rx", 1, true) then
            if not (self.context and self.context.powered) then return "off" end
            local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
            if incoming and type(incoming.IsRinging) == "function" and incoming.IsRinging() then
                local t = (getTimeInMillis and tonumber(getTimeInMillis())) or 0
                return (math.floor(t / 260) % 2) == 0 and "on" or "off"
            end
            if self._scanState then
                local rem = tonumber(self._scanState.burstRemaining or self._scanState.homingSteps) or 0
                return (rem % 2) == 0 and "on" or "off"
            end
            if self.activeDiscoveryBanner and self:activeDiscoveryBanner() then return "on" end
            local sig = self.cachedChannelSignal and self:cachedChannelSignal() or nil
            if sig and (tonumber(sig.bars) or 0) > 0 then return "on" end
            return self.context.audible and "on" or "off"
        end
        if string.find(lower, "tx", 1, true) then
            local txActive = (self.isTransmitActive and self:isTransmitActive()) or self._pttHeld
            return txActive and self.context and self.context.powered and "on" or "off"
        end
        return "off"
    end
    if kind == "hold" or kind == "ptt" then
        local txActive = (self.isTransmitActive and self:isTransmitActive()) or self._pttHeld
        return txActive and "held" or "idle"
    end
    if states.idle then return "idle" end
    for stateName, _ in pairs(states) do return stateName end
    return "idle"
end

function Window:resolveWornComponentState(component, baseState)
    local states = component and component.states or {}
    local slots = self.wearState and self.wearState.slots or nil
    if not slots then return baseState end
    local kind = tostring(component.kind or "")
    local slot = (kind == "rotary" or kind == "knob") and "knobs" or "buttons"
    if slots[slot] and states["worn_" .. tostring(baseState)] then
        return "worn_" .. tostring(baseState)
    end
    return baseState
end

function Window:drawComponents()
    self:preloadComponentTextures()
    self._lastReadyAsset = self._lastReadyAsset or {}
    for _, component in ipairs(self.skin and self.skin.components or {}) do
        if component.visible ~= false then
            local stateName = self:resolveWornComponentState(
                component, self:componentState(component))
            local state = (component.states or {})[stateName]
            if not state then
                for _, candidate in pairs(component.states or {}) do
                    state = candidate
                    break
                end
            end
            local compID = tostring(component.id or "")
            local tex = type(state) == "table" and state.image
                and self:atlasTexture(state.image) or nil
            if isTextureReady(tex) then
                self._lastReadyAsset[compID] = state
                self:drawAsset(state, 1)
            elseif self._lastReadyAsset[compID] then
                self:drawAsset(self._lastReadyAsset[compID], 1)
            else
                self:drawAsset(state, 1)
            end
        end
    end
end

function Window:hasStaticShell()
    local skin = self.skin
    if not skin then return false end
    local variant = self.variant or skin.defaultVariant or "pristine"
    return type(skin.shell) == "table"
        and type(skin.shell[variant]) == "table"
        and type(skin.shell[variant].image) == "string"
end

function Window:drawConditionOverlays(layerFilter)
    for _, overlay in ipairs(self.conditionOverlays or {}) do
        local layer = overlay.layer or "shell"
        if layer == layerFilter then
            self:drawAsset(overlay, 1)
        end
    end
end

function Window:drawShell()
    local skin = self.skin
    if not skin then return end
    local variant = self.variant or skin.defaultVariant or "pristine"
    if self:hasStaticShell() then
        self:drawAsset(skin.shell[variant], 1)
    else
        self:drawAsset((skin.chassis or {})[variant], 1)
        self:drawAsset((skin.lcd_layers or {}).matte, 1)
    end
    self:drawComponents()
    self:drawConditionOverlays("shell")
end

function Window:drawLCDOverlays()
    if not self:hasStaticShell() then
        local layers = self.skin and self.skin.lcd_layers or {}
        self:drawAsset(layers.glass, 1)
        self:drawAsset(layers.bezel_overlay, 1)
    end
    self:drawConditionOverlays("lcd")
end
