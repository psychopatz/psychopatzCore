-- Direct LCD hit-testing and app action dispatch for the Radio OS window.
-- Physical softkeys and keyboard/joypad navigation remain in Navigation/Input;
-- this module only maps visible screen rows to the same commands.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window

function Window:hitScreenAction(x, y)
    -- Always allow direct clicking on the Radio LCD's [ ANSWER ] / [ IGNORE ]
    -- buttons when an incoming NPC call is ringing so players can accept immediately.
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if incoming and type(incoming.IsRinging) == "function" and incoming.IsRinging() then
        local btns = self._incomingButtons
            or (self.incomingCallButtonRects and self:incomingCallButtonRects(self._headerLayout))
        if type(btns) == "table" then
            if self:isInside(btns.answer, x, y) then
                return { kind = "incoming_answer" }
            end
            if self:isInside(btns.ignore, x, y) then
                return { kind = "incoming_ignore" }
            end
        end
        return nil
    end
    -- 1993 radios are operated exclusively through physical hardware controls.
    -- Direct LCD touch input is opt-in (reserved for future PDA devices).
    if self.touchscreen ~= true then return nil end
    if self.page == "home" and self.homeRowAt then
        return self:homeRowAt(x, y)
    elseif self.page == "contacts" and self.contactRowAt then
        return self:contactRowAt(x, y)
    elseif self.page == "contact_detail" and self.contactDetailActionAt then
        return self:contactDetailActionAt(x, y)
    elseif self.page == "settings" and self.settingsRowAt then
        return self:settingsRowAt(x, y)
    elseif self.page == "logs" and self.logsRowAt then
        return self:logsRowAt(x, y)
    elseif self.page == "custom" and self.activeApp
        and type(self.activeApp.hitTest) == "function"
    then
        local ok, result = pcall(self.activeApp.hitTest,
            self.context, self, x, y, self:screenRect(), self.activeApp)
        if not ok then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app hit-test failed: "
                .. tostring(result))
            return nil
        end
        if result then return { kind = "custom", value = result } end
    end
    return nil
end

function Window:activateScreenAction(action)
    if type(action) ~= "table" then return false end
    if action.kind == "incoming_answer" then
        local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
        if incoming and type(incoming.Answer) == "function" then
            return incoming.Answer() == true
        end
        return false
    elseif action.kind == "incoming_ignore" then
        local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
        if incoming and type(incoming.Decline) == "function" then
            incoming.Decline(nil, "ignored")
            if self.showToast then self:showToast("CALL IGNORED", 1400) end
            return true
        end
        return false
    elseif action.kind == "home" then
        self.homeIndex = tonumber(action.index) or self.homeIndex
        return self:openSelectedApp()
    elseif action.kind == "freq_up" then
        return self.tuneFrequency and self:tuneFrequency(200) or false
    elseif action.kind == "freq_down" then
        return self.tuneFrequency and self:tuneFrequency(-200) or false
    elseif action.kind == "volume_step" then
        return self.stepVolume and self:stepVolume() or false
    elseif action.kind == "mic_toggle" then
        return self.toggleMicMute and self:toggleMicMute() or false
    elseif action.kind == "contact" then
        self.contactIndex = tonumber(action.index) or self.contactIndex
        self:ensureContacts(false)
        self.selectedContact = self.contacts[self.contactIndex]
        self:setPage(self.selectedContact and "contact_detail" or "contacts")
        return self.selectedContact ~= nil
    elseif action.kind == "contact_action" then
        return self:invokeSelectedContact()
    elseif action.kind == "settings" then
        self.settingsIndex = tonumber(action.index) or self.settingsIndex
        return self:activateSettingsAction(action)
    elseif action.kind == "log_entry" then
        self.logsIndex = tonumber(action.index) or self.logsIndex
        return self.selectLogEntry and self:selectLogEntry() or false
    elseif action.kind == "custom" and self.activeApp then
        local value = action.value
        if type(self.activeApp.onScreenClick) == "function" then
            local ok, result = pcall(self.activeApp.onScreenClick,
                self.context, self, value, self.activeApp)
            if not ok then
                self.statusText = Text.Get(
                    "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
                print("[PsychopatzCore][RadioOS] app screen click failed: "
                    .. tostring(result))
                return false
            end
            return result ~= false
        end
        return self:select()
    end
    return false
end

return Window
