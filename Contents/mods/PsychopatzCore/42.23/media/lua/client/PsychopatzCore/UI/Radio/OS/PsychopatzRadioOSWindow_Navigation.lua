-- Page navigation and app/contact actions for the Radio OS window.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window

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

function Window:refreshPowerState(force)
    local data = self.context and self.context.deviceData
    if not data or type(data.getIsTurnedOn) ~= "function" then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if not force and now and self._lastPowerPoll
        and now - self._lastPowerPoll < 250
    then
        return false
    end
    if now then self._lastPowerPoll = now end
    local ok, actual = pcall(data.getIsTurnedOn, data)
    if not ok then return false end
    local powered = actual == true
    if self._lastPoweredVisual ~= nil and self._lastPoweredVisual ~= powered then
        self:beginPowerTransition(powered)
    else
        self._lastPoweredVisual = powered
    end
    self.context.powered = powered
    return true
end

local FREQ_STEP_KHZ = 200
local DEFAULT_MIN_KHZ = 88000
local DEFAULT_MAX_KHZ = 108000

local function safeDeviceCall(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, value = pcall(target[method], target, ...)
    return ok and value or nil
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

function Window:readRadioTelemetry()
    local data = self.context and self.context.deviceData or nil
    local freq = tonumber(safeDeviceCall(data, "getChannel")) or DEFAULT_MIN_KHZ
    local minFreq = tonumber(safeDeviceCall(data, "getMinChannelRange")) or DEFAULT_MIN_KHZ
    local maxFreq = tonumber(safeDeviceCall(data, "getMaxChannelRange")) or DEFAULT_MAX_KHZ
    local volume = tonumber(safeDeviceCall(data, "getDeviceVolume")) or 0.5
    local power = tonumber(safeDeviceCall(data, "getPower")) or 1.0
    local micMuted = safeDeviceCall(data, "getMicIsMuted") == true
    local presetName = nil
    local presets = {}
    local presetObj = safeDeviceCall(data, "getDevicePresets")
    local list = safeDeviceCall(presetObj, "getPresets")
    local count = tonumber(safeDeviceCall(list, "size")) or 0
    for index = 0, count - 1 do
        local entry = safeDeviceCall(list, "get", index)
        local pFreq = tonumber(safeDeviceCall(entry, "getFrequency"))
        local pName = safeDeviceCall(entry, "getName")
        if pFreq then
            presets[#presets + 1] = { freq = pFreq, name = tostring(pName or "") }
            if math.abs(pFreq - freq) < 50 then
                presetName = tostring(pName or "")
            end
        end
    end
    return {
        data = data,
        freq = freq,
        minFreq = minFreq,
        maxFreq = maxFreq,
        volume = math.max(0, math.min(1, volume)),
        power = math.max(0, math.min(1, power)),
        micMuted = micMuted,
        presets = presets,
        presetName = presetName,
    }
end

function Window:tuneFrequency(deltaKhz)
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local nextFreq = info.freq + (tonumber(deltaKhz) or FREQ_STEP_KHZ)
    if nextFreq > info.maxFreq then
        nextFreq = info.minFreq
    elseif nextFreq < info.minFreq then
        nextFreq = info.maxFreq
    end
    safeDeviceCall(info.data, "setChannel", math.floor(nextFreq))
    return true
end

function Window:cyclePreset()
    local info = self:readRadioTelemetry()
    if not info.data or #info.presets == 0 then return false end
    local currentIdx = 0
    for index, preset in ipairs(info.presets) do
        if math.abs(preset.freq - info.freq) < 50 then
            currentIdx = index
            break
        end
    end
    local nextPreset = info.presets[(currentIdx % #info.presets) + 1]
    safeDeviceCall(info.data, "setChannel", math.floor(nextPreset.freq))
    self:showToast(string.upper(nextPreset.name ~= "" and nextPreset.name
        or string.format("%.1f MHZ", nextPreset.freq / 1000)))
    return true
end

function Window:stepVolume(deltaStep)
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local current = math.floor(info.volume * 10 + 0.5)
    local nextStep = deltaStep and math.max(0, math.min(10, current + deltaStep))
        or ((current + 1) % 11)
    safeDeviceCall(info.data, "setDeviceVolume", nextStep / 10)
    self:showToast(string.format("VOL %d%%", nextStep * 10))
    return true
end

function Window:toggleMicMute()
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local nextMuted = not info.micMuted
    safeDeviceCall(info.data, "setMicIsMuted", nextMuted)
    self:showToast(nextMuted and "MIC MUTED" or "MIC LIVE")
    return true
end

function Window:setPage(page)
    page = tostring(page or "home")
    if page ~= "home" and page ~= "contacts"
        and page ~= "contact_detail" and page ~= "settings"
        and page ~= "custom"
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

function Window:faceplateFocusItems()
    local apps = OS.ListApps(self.context)
    local items = {}
    for index, app in ipairs(apps) do
        items[#items + 1] = { kind = "tab", index = index, app = app }
    end
    items[#items + 1] = { kind = "freq" }
    items[#items + 1] = { kind = "vol" }
    items[#items + 1] = { kind = "mic" }
    return items
end

function Window:currentFaceplateFocus()
    local items = self:faceplateFocusItems()
    local count = #items
    if count == 0 then return nil, 1, items end
    local idx = tonumber(self._faceplateFocus)
    if not idx or idx < 1 or idx > count then
        idx = math.max(1, math.min(count, tonumber(self.homeIndex) or 1))
        self._faceplateFocus = idx
    end
    return items[idx], idx, items
end

function Window:moveSelection(delta)
    if self.page == "home" then
        if self._faceplateEditing == "freq" then
            self:tuneFrequency((tonumber(delta) or 0) * FREQ_STEP_KHZ)
            return
        elseif self._faceplateEditing == "vol" then
            self:stepVolume(tonumber(delta) or 0)
            return
        end
        local _, idx, items = self:currentFaceplateFocus()
        local count = #items
        if count > 0 then
            local nextIdx = ((idx - 1 + delta) % count) + 1
            self._faceplateFocus = nextIdx
            local item = items[nextIdx]
            if item and item.kind == "tab" then
                self.homeIndex = item.index
            end
        end
    elseif self.page == "contacts" then
        self:ensureContacts(false)
        if #self.contacts > 0 then
            self.contactIndex = ((self.contactIndex - 1 + delta)
                % #self.contacts) + 1
        end
    elseif self.page == "settings" then
        local count = #(self:settingsActions())
        if count > 0 then
            self.settingsIndex = ((self.settingsIndex - 1 + delta)
                % count) + 1
        end
    elseif self.page == "contact_detail" then
        local actions = self.selectedContact
            and self.selectedContact.actions or {}
        if #actions > 0 then
            self.contactActionIndex = ((self.contactActionIndex - 1 + delta)
                % #actions) + 1
        end
    elseif self.page == "custom" and self.activeApp
        and type(self.activeApp.onMove) == "function"
    then
        local ok, result = pcall(self.activeApp.onMove,
            self.context, self, delta, self.activeApp)
        if not ok then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app move failed: "
                .. tostring(result))
        end
    end
end

function Window:openSelectedApp()
    local apps = OS.ListApps(self.context)
    local app = apps[self.homeIndex]
    if not app then return false end
    self.activeApp = app
    if type(app.open) == "function" then
        local ok, result = pcall(app.open, self.context, self, app)
        if not ok or result == false then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppUnavailable", "APP UNAVAILABLE")
            if not ok then
                print("[PsychopatzCore][RadioOS] app open failed: "
                    .. tostring(result))
            end
            return false
        end
        if type(result) == "string" then
            self:setPage(result)
        elseif app.page then
            self:setPage(app.page)
        end
        return true
    end
    if app.page then
        self:setPage(app.page)
        return true
    end
    self.statusText = Text.Get(
        "UI_PsychopatzCore_Radio_AppUnavailable", "APP UNAVAILABLE")
    return false
end

function Window:invokeSelectedContact()
    local entry = self.selectedContact
    local actions = entry and entry.actions or {}
    local actionIndex = math.max(1, tonumber(self.contactActionIndex) or 1)
    local action = actions[actionIndex]
    if not entry or not action then
        self.statusText = Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "ACTION UNAVAILABLE")
        return false
    end
    local ok, reason = OS.InvokeContact(entry.providerID, self.context,
        entry.id, action.id, entry)
    self.statusText = ok
        and Text.Get("UI_PsychopatzCore_Radio_RequestSent", "REQUEST SENT")
        or Text.Format("UI_PsychopatzCore_Radio_Denied", "DENIED: %s",
            tostring(reason))
    return ok
end

function Window:activateSettingsAction(action)
    local id = type(action) == "table" and action.id or action
    if id == "volume" then
        return self:stepVolume()
    elseif id == "mic" then
        return self:toggleMicMute()
    elseif id == "preset" then
        if not self:cyclePreset() then
            self:showToast("NO PRESETS")
            return false
        end
        return true
    end
    local changed
    if id == "zoom_in" then
        changed = self:zoomBy(1)
    elseif id == "zoom_out" then
        changed = self:zoomBy(-1)
    elseif id == "reset" then
        changed = self:resetScale()
    elseif id == "fit" then
        changed = self:fitToScreen()
    elseif id == "show_more" then
        changed = self:adjustVisibleFraction(0.05)
    elseif id == "show_less" then
        changed = self:adjustVisibleFraction(-0.05)
    elseif id == "layout" then
        if self.openLayoutEditor and self:openLayoutEditor() then
            self:showToast(Text.Get(
                "UI_PsychopatzCore_Radio_LayoutEditing", "LAYOUT EDITING"))
            return true
        end
        self:showToast(Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "ACTION UNAVAILABLE"))
        return false
    else
        return false
    end
    self:saveGeometry(true)
    if id == "show_more" or id == "show_less" then
        self:showToast(Text.Format(
            "UI_PsychopatzCore_Radio_BodyVisible", "BODY %.0f%%",
            (tonumber(changed) or 0) * 100))
    else
        self:showToast(Text.Format("UI_PsychopatzCore_Radio_Scale",
            "SCALE %.1f", changed))
    end
    return true
end

function Window:select()
    if self.page == "home" then
        if self._faceplateEditing then
            self._faceplateEditing = nil
            return true
        end
        local focused = self:currentFaceplateFocus()
        if focused and focused.kind == "freq" then
            self._faceplateEditing = "freq"
            return true
        elseif focused and focused.kind == "vol" then
            self._faceplateEditing = "vol"
            return true
        elseif focused and focused.kind == "mic" then
            return self:toggleMicMute()
        end
        return self:openSelectedApp()
    end
    if self.page == "contacts" then
        self:ensureContacts(false)
        self.selectedContact = self.contacts[self.contactIndex]
        self:setPage(self.selectedContact and "contact_detail" or "contacts")
        return self.selectedContact ~= nil
    end
    if self.page == "contact_detail" then return self:invokeSelectedContact() end
    if self.page == "settings" then
        local actions = self:settingsActions()
        local action = actions[self.settingsIndex or 1]
        return self:activateSettingsAction(action)
    end
    if self.page == "custom" and self.activeApp
        and type(self.activeApp.onSelect) == "function"
    then
        local ok, result = pcall(self.activeApp.onSelect,
            self.context, self, self.activeApp)
        if not ok then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app select failed: "
                .. tostring(result))
            return false
        end
        return result ~= false
    end
    return false
end

function Window:back()
    if self.page == "home" then
        if self._faceplateEditing then
            self._faceplateEditing = nil
            return true
        end
        -- The device has no close button.  On the home page Back is a
        -- consumed no-op; the downward presentation swipe is the only user
        -- dismissal gesture.
        return false
    elseif self.page == "contact_detail" then
        self:setPage("contacts")
    elseif self.page == "custom" and self.activeApp
        and type(self.activeApp.onBack) == "function"
    then
        local ok, result = pcall(self.activeApp.onBack,
            self.context, self, self.activeApp)
        if not ok then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app back failed: "
                .. tostring(result))
            self:setPage("home")
        elseif result ~= true then
            self:setPage("home")
        end
    else
        self:setPage("home")
    end
end

function Window:togglePower()
    local data = self.context and self.context.deviceData
    if not data or type(data.setIsTurnedOn) ~= "function"
        or type(data.getIsTurnedOn) ~= "function"
    then
        self.statusText = Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "POWER UNAVAILABLE")
        return false
    end
    local ok, current = pcall(data.getIsTurnedOn, data)
    if not ok then return false end
    local target = current ~= true
    ok = pcall(data.setIsTurnedOn, data, target)
    if not ok then return false end
    local changed, actual = pcall(data.getIsTurnedOn, data)
    if not changed or actual ~= target then
        self.statusText = Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "POWER UNAVAILABLE")
        return false
    end
    self.context.powered = actual == true
    self:beginPowerTransition(self.context.powered)
    self._lastPowerPoll = getTimeInMillis
        and tonumber(getTimeInMillis()) or self._lastPowerPoll
    self.context.active = PsychopatzCore.RadioDeviceState
        and PsychopatzCore.RadioDeviceState.IsActive(data) == true
        or false
    self.context.audible = PsychopatzCore.RadioDeviceState
        and PsychopatzCore.RadioDeviceState.IsAudible(data) == true
        or false
    self.statusText = nil
    return true
end

function Window:activateControl(name)
    name = tostring(name or "")
    if name == "power" then return self:togglePower() end
    if not (self.context and self.context.powered)
        and name ~= "back" and name ~= "home"
    then
        return true
    end
    if name == "left" then
        if self.page == "home" or self.page == "contacts" then
            self:moveSelection(-1)
        elseif self.page == "custom" and self.activeApp
            and type(self.activeApp.onMove) == "function"
        then
            self:moveSelection(-1)
        else
            self:back()
        end
    elseif name == "right" then
        if self.page == "home" or self.page == "contacts" then
            self:moveSelection(1)
        elseif self.page == "settings" then
            self:moveSelection(1)
        elseif self.page == "custom" and self.activeApp
            and type(self.activeApp.onMove) == "function"
        then
            self:moveSelection(1)
        else
            self:select()
        end
    elseif name == "up" then
        if self.page == "home" then
            self:tuneFrequency(FREQ_STEP_KHZ)
        else
            self:moveSelection(-1)
        end
    elseif name == "down" then
        if self.page == "home" then
            self:tuneFrequency(-FREQ_STEP_KHZ)
        else
            self:moveSelection(1)
        end
    elseif name == "back" then
        return self:back()
    elseif name == "home" then
        self._toastText = nil
        self._toastExpiresAt = nil
        self:setPage("home")
    elseif name == "ok" or name == "center" or name == "select" then
        self:select()
    end
    return true
end

function Window:componentByID(id)
    for _, comp in ipairs(self.skin and self.skin.components or {}) do
        if comp.id == id then return comp end
    end
    return nil
end

function Window:turnRotaryControl(id, delta)
    local comp = self:componentByID(id)
    if not comp then return false end
    local steps = math.floor(tonumber(delta) or 0)
    if steps == 0 then return false end
    local detents = math.max(1, tonumber(comp.detents) or 8)
    self._knobDetents = self._knobDetents or {}
    local current = tonumber(self._knobDetents[id]) or 0
    self._knobDetents[id] = (current + steps) % detents
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if now then
        self._knobAnim = self._knobAnim or {}
        self._knobAnim[id] = { untilMs = now + 120, dir = steps > 0 and 1 or -1 }
    end
    if not (self.context and self.context.powered) then return true end
    local action = string.lower(tostring(comp.action or comp.id or ""))
    if action == "channel" or action == "tune" or action == "freq" then
        return self:tuneFrequency(steps * FREQ_STEP_KHZ)
    elseif action == "volume" or action == "vol" then
        return self:stepVolume(steps)
    elseif action == "preset" then
        return self:cyclePreset()
    end
    return true
end

function Window:pressControl(name)
    name = tostring(name or "")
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
    if now then
        self._buttonAnim = { id = name, untilMs = now + 110 }
    end
    return self:activateControl(name)
end

function Window:triggerControl(name)
    self:pressControl(name)
    return self:releaseControl(name)
end

return Window
