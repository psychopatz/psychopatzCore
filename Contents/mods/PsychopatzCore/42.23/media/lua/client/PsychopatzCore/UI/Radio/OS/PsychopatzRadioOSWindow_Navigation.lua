-- Page navigation, power state, flavor, and physical control dispatch for Radio OS.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window

local FREQ_STEP_KHZ = 200
local DEFAULT_MIN_KHZ = 88000
local DEFAULT_MAX_KHZ = 108000

local function safeDeviceCall(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, value = pcall(target[method], target, ...)
    return ok and value or nil
end

local function syncDeviceState(window, data)
    if not data then return end
    if type(data.transmitState) == "function" then
        pcall(data.transmitState, data)
    end
    if type(data.updateMediaPlaying) == "function" then
        pcall(data.updateMediaPlaying, data)
    end
    if window and window.context and PsychopatzCore.RadioDeviceState then
        local rds = PsychopatzCore.RadioDeviceState
        window.context.active = rds.IsActive(data) == true
        window.context.audible = rds.IsAudible(data) == true
    end
end

local function snapChannelKhz(freq, minFreq, maxFreq, stepKhz)
    local step = math.max(1, math.floor(tonumber(stepKhz) or FREQ_STEP_KHZ))
    local lo = math.floor(tonumber(minFreq) or DEFAULT_MIN_KHZ)
    local hi = math.floor(tonumber(maxFreq) or DEFAULT_MAX_KHZ)
    if hi < lo then hi = lo end
    local value = math.floor(tonumber(freq) or lo)
    if value > hi then
        value = lo
    elseif value < lo then
        value = hi
    end
    local offset = math.floor(((value - lo) / step) + 0.5) * step
    return math.max(lo, math.min(hi, lo + offset))
end

Window.NavInternal = {
    FREQ_STEP_KHZ = FREQ_STEP_KHZ,
    DEFAULT_MIN_KHZ = DEFAULT_MIN_KHZ,
    DEFAULT_MAX_KHZ = DEFAULT_MAX_KHZ,
    safeDeviceCall = safeDeviceCall,
    syncDeviceState = syncDeviceState,
    snapChannelKhz = snapChannelKhz,
}

function Window:beginPowerTransition(powered)
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    self._lastPoweredVisual = powered == true
    if not now then
        self._powerAnim = nil
        return
    end
    self._powerAnim = {
        mode = powered and "on" or "off",
        startMs = now,
        durationMs = powered and 240 or 220,
    }
end

function Window:isDeviceBroken()
    local device = self.context and (self.context.device or self.context.activatedDevice) or nil
    if not device then return false end
    local durability = PsychopatzCore and PsychopatzCore.ItemDurability or nil
    if not durability or type(durability.Get) ~= "function" then return false end
    local info = durability.Get(device)
    if not info then return false end
    self.context.conditionRatio = info.ratio
    self.context.condition = info.current
    self.context.conditionMax = info.max
    return info.broken == true or (tonumber(info.current) or 1) <= 0
end

function Window:enforceBrokenState(showToast)
    local data = self.context and self.context.deviceData or nil
    if data and type(data.setIsTurnedOn) == "function" then
        pcall(data.setIsTurnedOn, data, false)
        syncDeviceState(self, data)
    end
    if self._powerSwitchVisual == nil and self.context and self.context.powered == true then
        self._powerSwitchVisual = true
    end
    if self.context then self.context.powered = false end
    self._lastPoweredVisual = false
    self._powerAnim = nil
    self._pttPulseUntil = nil
    self._pttHeld = false
    if self.cancelAutoScan then self:cancelAutoScan() end
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    local inline = convo and convo.Inline or nil
    local active = inline and inline.GetActive and inline.GetActive() or nil
    if active and active.isRadio and inline.Close then
        inline.Close("radio_broken")
    end
    if showToast ~= false then self:showToast("RADIO BROKEN", 2000) end
    return true
end

function Window:refreshPowerState(force)
    local data = self.context and self.context.deviceData
    if not data or type(data.getIsTurnedOn) ~= "function" then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if not force and now and self._lastPowerPoll and now - self._lastPowerPoll < 250 then
        return false
    end
    if now then self._lastPowerPoll = now end
    if OS and type(OS.RefreshWindowCondition) == "function" then
        OS.RefreshWindowCondition(self)
    end
    if self:isDeviceBroken() then
        local wasPowered = self.context and self.context.powered == true
        local okA, actualA = pcall(data.getIsTurnedOn, data)
        if wasPowered or (okA and actualA == true) or self._powerAnim ~= nil then
            self:enforceBrokenState(wasPowered)
        else
            self.context.powered = false
            self._lastPoweredVisual = false
            self._powerAnim = nil
        end
        return true
    end
    local ok, actual = pcall(data.getIsTurnedOn, data)
    if not ok then return false end
    self._powerSwitchVisual = nil
    self._switchAnim = nil
    local powered = actual == true
    if self._lastPoweredVisual ~= nil and self._lastPoweredVisual ~= powered then
        self:beginPowerTransition(powered)
    else
        self._lastPoweredVisual = powered
    end
    self.context.powered = powered
    return true
end

function Window:showToast(message, durationMs)
    if not message or tostring(message) == "" then
        self._toastText = nil
        self._toastExpiresAt = nil
        return
    end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    self._toastText = tostring(message)
    self._toastExpiresAt = now + (tonumber(durationMs) or 1800)
end

function Window:activeToast()
    if not self._toastText then return nil end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if self._toastExpiresAt and now > 0 and now >= self._toastExpiresAt then
        self._toastText = nil
        self._toastExpiresAt = nil
        return nil
    end
    return self._toastText
end

local FLAVOR_LINES = {
    power_on = { "<bzzt> *click*", "<wzzt> *hiss*" },
    power_off = { "*click*" },
    tune = { "<wzzt>", "*crackle*", "<bzzt>...", "*static*" },
    scan = { "*scanning...*", "<wzzt> *crackle*", "<bzzt> *static*" },
    lock = { "<bzzt> Signal locked!", "<wzzt> Got a signal!" },
    intercept = { "<wzzt> Faint chatter...", "<bzzt> Picking something up..." },
    idle_static = { "<wzzt>", "*crackle*", "*soft static*", "<bzzt>..." },
}

function Window:emitRadioFlavor(kind, customText, minIntervalMs)
    if self._closed or self.presentationState == "hidden" then return false end
    local player = self.context and self.context.player
    if not player or type(player.Say) ~= "function" then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    local cooldown = tonumber(minIntervalMs) or 1400
    if now > 0 and self._lastFlavorAt and (now - self._lastFlavorAt) < cooldown then
        return false
    end
    local text = customText
    if not text then
        local pool = FLAVOR_LINES[kind]
        if not pool or #pool == 0 then return false end
        self._flavorIndex = ((tonumber(self._flavorIndex) or 0) % #pool) + 1
        text = pool[self._flavorIndex]
    end
    self._lastFlavorAt = now
    pcall(player.Say, player, tostring(text))
    return true
end

function Window:updateAmbientRadioFlavor()
    if self._closed or self.presentationState == "hidden" then return end
    if not (self.context and self.context.powered) then return end
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    if convo and (convo.instance ~= nil
        or (convo.Inline and type(convo.Inline.IsActive) == "function" and convo.Inline.IsActive()))
    then
        return
    end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now <= 0 then return end
    if self._scanState then
        self:emitRadioFlavor("scan", nil, 2400)
        return
    end
    if not self._nextIdleFlavorAt then
        self._nextIdleFlavorAt = now + 9000
        return
    end
    if now < self._nextIdleFlavorAt then return end
    self._nextIdleFlavorAt = now + 18000
    local sig = self.cachedChannelSignal and self:cachedChannelSignal() or nil
    if not sig or (tonumber(sig.bars) or 0) <= 1 then
        self:emitRadioFlavor("idle_static", nil, 6000)
    end
end

function Window:activeDiscoveryBanner()
    local b = self._discoveryBanner
    if not b then return nil end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if b.untilMs and now > 0 and now >= b.untilMs then
        self._discoveryBanner = nil
        return nil
    end
    return b.text
end

function Window:setPage(page)
    page = tostring(page or "home")
    if page ~= "home" and page ~= "contacts" and page ~= "contact_detail"
        and page ~= "settings" and page ~= "custom"
    then
        page = "home"
    end
    self.page = page
    self._pressedControl = nil
    self.statusText = nil
    self._faceplateEditing = nil
    if page == "home" then
        self.activeApp = nil
        self._faceplateFocus = math.max(1, tonumber(self.homeIndex) or 1)
    end
    if page == "settings" then
        self.settingsIndex = math.max(1, tonumber(self.settingsIndex) or 1)
    end
    if page == "contacts" then
        self:ensureContacts(true)
    elseif page == "contact_detail" then
        self.contactActionIndex = 1
        self:updatePortrait()
    elseif page ~= "custom" and self.portraitPanel then
        self.portraitPanel:setVisible(false)
    end
end

function Window:togglePower()
    local data = self.context and self.context.deviceData
    if not data or type(data.setIsTurnedOn) ~= "function"
        or type(data.getIsTurnedOn) ~= "function"
    then
        self.statusText = Text.Get("UI_PsychopatzCore_Radio_ActionUnavailable", "POWER UNAVAILABLE")
        return false
    end
    if self:isDeviceBroken() then
        self._powerSwitchVisual = not (self._powerSwitchVisual == true)
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
        if now then self._switchAnim = { startMs = now, durationMs = 130 } end
        local okState, currentState = pcall(data.getIsTurnedOn, data)
        if okState and currentState == true then
            self:enforceBrokenState(true)
        else
            if self.context then self.context.powered = false end
            self._lastPoweredVisual = false
            self._powerAnim = nil
            self._pttPulseUntil = nil
            self._pttHeld = false
            if self.cancelAutoScan then self:cancelAutoScan() end
            self:emitRadioFlavor("power_off", nil, 300)
            self:showToast("RADIO BROKEN", 2000)
        end
        return false
    end
    self._powerSwitchVisual = nil
    self._switchAnim = nil
    local ok, current = pcall(data.getIsTurnedOn, data)
    if not ok then return false end
    local target = current ~= true
    ok = pcall(data.setIsTurnedOn, data, target)
    if not ok then return false end
    local changed, actual = pcall(data.getIsTurnedOn, data)
    if not changed or actual ~= target then
        self.statusText = Text.Get("UI_PsychopatzCore_Radio_ActionUnavailable", "POWER UNAVAILABLE")
        return false
    end
    self.context.powered = actual == true
    if not self.context.powered then
        self:cancelAutoScan()
        self:emitRadioFlavor("power_off", nil, 300)
    else
        safeDeviceCall(data, "setMicIsMuted", false)
        self:emitRadioFlavor("power_on", nil, 300)
    end
    syncDeviceState(self, data)
    self:beginPowerTransition(self.context.powered)
    self._lastPowerPoll = getTimeInMillis and tonumber(getTimeInMillis()) or self._lastPowerPoll
    self.statusText = nil
    return true
end

function Window:activateControl(name)
    name = tostring(name or "")
    if self._scanState then
        self:cancelAutoScan("SCAN CANCELLED")
        if name == "back" then return true end
    end
    if name == "power" then return self:togglePower() end
    if not (self.context and self.context.powered) and name ~= "back" and name ~= "home" then
        return true
    end
    if name == "left" or name == "up" then
        self:moveSelection(-1)
    elseif name == "right" or name == "down" then
        self:moveSelection(1)
    elseif name == "back" then
        return self:back()
    elseif name == "home" then
        self._toastText = nil
        self._toastExpiresAt = nil
        self:setPage("home")
    elseif name == "ok" or name == "center" or name == "select" then
        self:select()
    elseif name == "ptt" then
        local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
        local inline = convo and convo.Inline or nil
        local active = inline and inline.GetActive and inline.GetActive() or nil
        if active and active.isRadio then
            self:pulseTransmit(380)
            if active.part and active.part.entry and type(active.part.entry.focus) == "function" then
                pcall(active.part.entry.focus, active.part.entry)
            end
            return true
        end
        if self.page == "contacts" then
            self:ensureContacts(false)
            local chosen = self.contacts and self.contacts[self.contactIndex] or nil
            if chosen and not chosen.isPreset and type(chosen.actions) == "table" and chosen.actions[1] then
                self.selectedContact = chosen
                self.contactActionIndex = 1
                self:pulseTransmit(420)
                return self:invokeSelectedContact()
            end
        end
        local ev = self.cachedChannelSignal and self:cachedChannelSignal() or nil
        if ev and ev.signal and type(ev.signal.onContact) == "function" then
            self:pulseTransmit(420)
            self:contactActiveSignal()
        end
    end
    return true
end

function Window:isTransmitActive()
    if self._pttHeld == true then return true end
    local untilMs = tonumber(self._pttPulseUntil) or 0
    if untilMs <= 0 then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now <= 0 then return false end
    if now < untilMs then return true end
    self._pttPulseUntil = nil
    return false
end

function Window:pulseTransmit(durationMs)
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now <= 0 then return false end
    local dur = math.max(120, tonumber(durationMs) or 420)
    local target = now + dur
    if target > (tonumber(self._pttPulseUntil) or 0) then
        self._pttPulseUntil = target
    end
    return true
end

function Window:componentByID(id)
    for _, comp in ipairs(self.skin and self.skin.components or {}) do
        if comp.id == id then return comp end
    end
    return nil
end

function Window:pressControl(name)
    name = tostring(name or "")
    if self._scanState then self:cancelAutoScan("SCAN CANCELLED") end
    self._pressedControl = name
    if name == "ptt" then self._pttHeld = true end
    return true
end

function Window:releaseControl(name)
    name = tostring(name or self._pressedControl or "")
    if self._pressedControl ~= name then return false end
    if name == "ptt" then self._pttHeld = false end
    self._pressedControl = nil
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if now then self._buttonAnim = { id = name, untilMs = now + 110 } end
    return self:activateControl(name)
end

function Window:triggerControl(name)
    self:pressControl(name)
    return self:releaseControl(name)
end

require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Navigation_Tuning"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Navigation_Scan"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Navigation_Selection"

return Window
