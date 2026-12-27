-- Menu selection, app dispatch, contact actions, and settings handling for Radio OS.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window
local Nav = Window.NavInternal
local safeDeviceCall = Nav.safeDeviceCall
local syncDeviceState = Nav.syncDeviceState
local FREQ_STEP_KHZ = Nav.FREQ_STEP_KHZ

function Window:faceplateFocusItems()
    if self.homeBottomButtons then
        return self:homeBottomButtons()
    end
    local apps = OS.ListApps(self.context)
    local items = {}
    for index, app in ipairs(apps) do
        items[#items + 1] = { kind = "tab", index = index, app = app }
    end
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
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if incoming and type(incoming.IsRinging) == "function" and incoming.IsRinging() then
        local cur = (tonumber(self._incomingActionIndex) or 1) == 2 and 2 or 1
        self._incomingActionIndex = ((cur - 1 + (tonumber(delta) or 1)) % 2) + 1
        return
    end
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
    elseif self.page == "logs" then
        local Signals = OS and OS.Signals
        local entries = (Signals and type(Signals.ListHeard) == "function")
            and Signals.ListHeard(self.context and self.context.player) or {}
        if #entries > 0 then
            self.logsIndex = (((self.logsIndex or 1) - 1 + delta) % #entries) + 1
        end
    elseif self.page == "contact_detail" then
        local actions = self.contactDetailActions and self:contactDetailActions(self.selectedContact)
            or (self.selectedContact and self.selectedContact.actions or {})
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
    local actions = self.contactDetailActions and self:contactDetailActions(entry)
        or (entry and entry.actions or {})
    local actionIndex = math.max(1, tonumber(self.contactActionIndex) or 1)
    local action = actions[actionIndex]
    if not entry or not action then
        self.statusText = Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "ACTION UNAVAILABLE")
        return false
    end
    if action.id == "core:tune_contact" and tonumber(entry.freqKhz) then
        local freq = tonumber(entry.freqKhz)
        self:tuneToFrequency(freq, string.format("TUNED %.1f", freq / 1000))
        self:setPage("home")
        return true
    end
    if action.id == "core:delete_memory" and tonumber(entry.freqKhz) then
        local Signals = OS and OS.Signals or nil
        if Signals and type(Signals.DeleteMemorySlot) == "function" then
            Signals.DeleteMemorySlot(self.context, tonumber(entry.freqKhz))
            self:showToast("SLOT FREED", 1600)
            if self.ensureContacts then self:ensureContacts(true) end
            self:setPage("contacts")
            return true
        end
        return false
    end
    if tonumber(entry.freqKhz) and tonumber(entry.freqKhz) > 0 then
        self:tuneToFrequency(tonumber(entry.freqKhz))
    end
    local ok, reason = OS.InvokeContact(entry.providerID, self.context,
        entry.id, action.id, entry)
    self.statusText = ok
        and Text.Get("UI_PsychopatzCore_Radio_RequestSent", "HAILING...")
        or Text.Format("UI_PsychopatzCore_Radio_Denied", "DENIED: %s",
            tostring(reason))
    return ok
end

function Window:activateSettingsAction(action)
    local id = type(action) == "table" and action.id or action
    if id == "squad_checkin" then
        if type(OS.TriggerSquadCheckIn) == "function" then
            local count, msg = OS.TriggerSquadCheckIn(self.context, self)
            self:showToast(msg or string.format("CHECK-IN: %d", count or 0), 2400)
            return true
        end
        self:showToast("NO SQUAD ONLINE", 1800)
        return false
    elseif id == "sync_ham" then
        local Signals = OS and OS.Signals or nil
        local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
        local player = self.context and self.context.player
        local curDev = self.context and self.context.device
        if Signals and type(Signals.SyncDeviceMemories) == "function" and rds and player and curDev then
            local isHam = Signals.IsHamContext and Signals.IsHamContext(self.context) == true
            local peerDev = isHam and rds.FindPlayerDevice(player) or rds.FindNearbyStationaryHam(player)
            if peerDev and peerDev ~= curDev then
                local addCur, addPeer = Signals.SyncDeviceMemories(curDev, peerDev, self.context, nil)
                if self.ensureContacts then self:ensureContacts(true) end
                self:showToast(string.format("SYNCED +%d / +%d", addCur or 0, addPeer or 0), 2200)
                return true
            end
        end
        self:showToast("NO HAM NEARBY", 1800)
        return false
    elseif id == "logs" then
        self.logsIndex = 1
        self:setPage("logs")
        return true
    elseif id == "scan" then
        return self:startAutoScan()
    elseif id == "volume" then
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
    elseif id == "vanilla_ui" then
        local bridge = OS and OS.VanillaBridge
        local player = self.context and self.context.player
        local device = self.context and self.context.device
        if bridge and type(bridge.OpenVanillaDeviceOptions) == "function"
            and player and device
        then
            bridge.OpenVanillaDeviceOptions(player, device)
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
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if incoming and type(incoming.IsRinging) == "function" and incoming.IsRinging() then
        if (tonumber(self._incomingActionIndex) or 1) == 2 then
            incoming.Decline(nil, "ignored")
            self._incomingActionIndex = 1
            self:showToast("CALL IGNORED", 1400)
            return true
        end
        self._incomingActionIndex = 1
        return incoming.Answer() == true
    end
    if self.page == "home" then
        if self._faceplateEditing then
            self._faceplateEditing = nil
            return true
        end
        local focused = self:currentFaceplateFocus()
        if focused and focused.kind == "signal_call" then
            return self:contactActiveSignal()
        elseif focused and focused.kind == "signal_save" then
            return self:saveCurrentFrequency()
        elseif focused and focused.kind == "signal_del" then
            local Signals = OS and OS.Signals
            if Signals and Signals.DeleteMemorySlot and focused.freqKhz then
                Signals.DeleteMemorySlot(self.context, focused.freqKhz)
                self:showToast("REMOVED", 1400)
                if self.ensureContacts then self:ensureContacts(true) end
                return true
            end
            return false
        elseif focused and focused.kind == "tab" and focused.index then
            self.homeIndex = focused.index
            return self:openSelectedApp()
        end
        return self:openSelectedApp()
    end
    if self.page == "contacts" then
        self:ensureContacts(false)
        local chosen = self.contacts[self.contactIndex]
        if chosen and chosen.isSaveAction then
            return self:saveCurrentFrequency()
        end
        if chosen and chosen.isPreset and chosen.freqKhz then
            local info = self:readRadioTelemetry()
            if info and info.data then
                safeDeviceCall(info.data, "setChannel", math.floor(chosen.freqKhz))
                syncDeviceState(self, info.data)
                self._signalCache = nil
                self._knobDetents = self._knobDetents or {}
                self._knobDetents["tune"] = (tonumber(self._knobDetents["tune"]) or 0) + 1
                self:setPage("home")
                local label = chosen.presetName and chosen.presetName ~= ""
                    and string.upper(chosen.presetName)
                    or string.format("%.1f MHZ", chosen.freqKhz / 1000)
                self:showToast(label, 1800)
                self:emitRadioFlavor("tune", nil, 800)
                return true
            end
            return false
        end
        self.selectedContact = chosen
        self:setPage(self.selectedContact and "contact_detail" or "contacts")
        return self.selectedContact ~= nil
    end
    if self.page == "contact_detail" then return self:invokeSelectedContact() end
    if self.page == "settings" then
        local actions = self:settingsActions()
        local action = actions[self.settingsIndex or 1]
        return self:activateSettingsAction(action)
    end
    if self.page == "logs" then
        return self:selectLogEntry()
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

function Window:selectLogEntry()
    local Signals = OS and OS.Signals
    local entries = (Signals and type(Signals.ListHeard) == "function")
        and Signals.ListHeard(self.context and self.context.player) or {}
    local entry = entries[self.logsIndex or 1]
    if not entry or not entry.freqKhz then return false end
    local mhz = (tonumber(entry.freqKhz) or 0) / 1000
    local tuned = self:tuneToFrequency(entry.freqKhz, string.format("TUNED %.1f", mhz))
    if tuned then
        self:setPage("home")
        self:emitRadioFlavor("tune", nil, 600)
    end
    return tuned
end

function Window:back()
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if incoming and type(incoming.IsRinging) == "function" and incoming.IsRinging() then
        incoming.Decline(nil, "ignored")
        self:showToast("CALL IGNORED", 1400)
        return true
    end
    if self._scanState then
        self:cancelAutoScan("SCAN CANCELLED")
        return true
    end
    if self.page == "logs" then
        self:setPage("settings")
        return true
    end
    if self.page == "home" then
        if self._faceplateEditing then
            self._faceplateEditing = nil
            return true
        end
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
