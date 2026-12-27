-- Non-blocking Core Incoming Radio Call Toast UI.
-- Shown automatically when a powered walkie-talkie or nearby HAM receives an
-- incoming NPC call while the Radio OS faceplate is closed (never hijacks
-- keyboard/mouse input during combat or driving). Automatically hides when the
-- Radio OS window is open (where the native INCOMING CALL LCD renders instead).
-- Kahlua2-safe Lua 5.1.

pcall(require, "ISUI/ISPanel")
pcall(require, "ISUI/ISButton")

local Incoming = require "PsychopatzCore/Radio/PsychopatzRadioIncomingCall"

PsychopatzCore = PsychopatzCore or {}
local Toast = PsychopatzCore.RadioIncomingToast or {}
PsychopatzCore.RadioIncomingToast = Toast

Toast.WIDTH = 340
Toast.HEIGHT = 66
Toast.PORTRAIT_SIZE = 44

local function isRadioOSVisible()
    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    if not radioOS or type(radioOS.GetOpenWindow) ~= "function" then return false end
    local win = radioOS.GetOpenWindow(0)
    if not win or win._closed then return false end
    return win.presentationState ~= "hidden" and win.presentationState ~= "hiding"
end

local function nowMs()
    if type(getTimeInMillis) == "function" then
        local v = tonumber(getTimeInMillis())
        if v then return v end
    end
    return 0
end

local function resolvePortraitPanelClass()
    local ui = PsychopatzCore and PsychopatzCore.UI or nil
    if ui and type(ui.PortraitPanel) == "table" and type(ui.PortraitPanel.new) == "function" then
        return ui.PortraitPanel
    end
    local ok, loaded = pcall(require, "PsychopatzCore/UI/Components/PsychopatzPortraitPanel")
    if ok and type(loaded) == "table" and type(loaded.new) == "function" then
        return loaded
    end
    return nil
end

local function resolveCallerPortraitSpec(call)
    if type(call) ~= "table" or not call.actorID then return nil end
    local mt = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if mt and type(mt.ResolvePortraitSpec) == "function" then
        local spec = mt.ResolvePortraitSpec({
            kind = "actor",
            actorID = call.actorID,
            id = call.actorID,
        })
        if type(spec) == "table" then return spec end
    end
    return nil
end

local BasePanel = ISPanel or {
    derive = function(_, name)
        local c = { Type = name }
        c.__index = c
        return c
    end,
}

PsychopatzRadioIncomingToastWindow = BasePanel:derive("PsychopatzRadioIncomingToastWindow")
local Window = PsychopatzRadioIncomingToastWindow

function Window:initialise()
    if ISPanel and ISPanel.initialise then ISPanel.initialise(self) end
    self.bConsumeMouseEvents = false
end

function Window:createChildren()
    if ISPanel and ISPanel.createChildren then ISPanel.createChildren(self) end
    if ISButton and type(ISButton.new) == "function" then
        self.answerBtn = ISButton:new(self.width - 134, 18, 66, 26, "Answer", self, Window.onAnswerClicked)
        self.answerBtn:initialise()
        self.answerBtn:instantiate()
        self.answerBtn.backgroundColor = { r = 0.08, g = 0.36, b = 0.20, a = 0.96 }
        self.answerBtn.backgroundColorMouseOver = { r = 0.14, g = 0.50, b = 0.28, a = 1.0 }
        self.answerBtn.borderColor = { r = 0.34, g = 0.95, b = 0.54, a = 0.96 }
        self:addChild(self.answerBtn)

        self.ignoreBtn = ISButton:new(self.width - 62, 18, 52, 26, "Ignore", self, Window.onIgnoreClicked)
        self.ignoreBtn:initialise()
        self.ignoreBtn:instantiate()
        self.ignoreBtn.backgroundColor = { r = 0.24, g = 0.08, b = 0.08, a = 0.94 }
        self.ignoreBtn.backgroundColorMouseOver = { r = 0.38, g = 0.12, b = 0.12, a = 1.0 }
        self.ignoreBtn.borderColor = { r = 0.85, g = 0.30, b = 0.30, a = 0.92 }
        self:addChild(self.ignoreBtn)
    end
end

function Window:onAnswerClicked()
    local call = self._call or Incoming.GetActive()
    Toast.Hide()
    if call then
        Incoming.Answer(call.callID)
    else
        Incoming.Answer()
    end
    return true
end

function Window:onIgnoreClicked()
    local call = self._call or Incoming.GetActive()
    Toast.Hide()
    if call then
        Incoming.Decline(call.callID, "ignored")
    else
        Incoming.Decline(nil, "ignored")
    end
    return true
end

function Window:bindCall(call)
    self._call = call
    local spec = resolveCallerPortraitSpec(call)
    if type(spec) == "table" then
        local PortraitPanel = resolvePortraitPanelClass()
        if PortraitPanel and not self.portraitPanel then
            local p = PortraitPanel:new(10, 10, Toast.PORTRAIT_SIZE, Toast.PORTRAIT_SIZE, {
                zoom = 18,
                xOffset = 0,
                yOffset = -0.85,
                direction = IsoDirections and IsoDirections.S,
                animSetName = false,
                stateName = "idle",
                animate = false,
                faceOnly = true,
                includeCurrentClothing = true,
                clothingMode = "current",
                showBackground = false,
                showBorder = false,
                screenVariant = "none",
                padding = 0,
            })
            p.bConsumeMouseEvents = false
            if p.initialise then p:initialise() end
            if p.instantiate then p:instantiate() end
            if p.modelView then p.modelView.bConsumeMouseEvents = false end
            if self.addChild then self:addChild(p) end
            self.portraitPanel = p
        end
        if self.portraitPanel and type(self.portraitPanel.setTarget) == "function" then
            local ok = pcall(self.portraitPanel.setTarget, self.portraitPanel, nil, spec, true)
            self._hasPortrait = ok == true
            if self.portraitPanel.setVisible then self.portraitPanel:setVisible(self._hasPortrait) end
            return
        end
    end
    self._hasPortrait = false
    if self.portraitPanel and self.portraitPanel.setVisible then
        self.portraitPanel:setVisible(false)
    end
end

function Window:prerender()
    local active = Incoming.GetActive()
    if not active then
        Toast.Hide()
        return
    end
    if isRadioOSVisible() then
        if self.setVisible then self:setVisible(false) else self.visible = false end
        return
    end
    if self._call ~= active then
        self:bindCall(active)
    end
    if ISPanel and ISPanel.prerender then ISPanel.prerender(self) end

    local t = nowMs()
    local pulse = 0.5 + 0.5 * math.sin((t % 900) / 900 * math.pi * 2)
    local borderR = 0.18 + 0.18 * pulse
    local borderG = 0.80 + 0.18 * pulse
    local borderB = 0.96

    self:drawRect(0, 0, self.width, self.height, 0.94, 0.03, 0.05, 0.07)
    self:drawRectBorder(0, 0, self.width, self.height, 0.96, borderR, borderG, borderB)

    -- Left portrait / pulsing radio badge
    local px, py, ps = 10, 10, Toast.PORTRAIT_SIZE
    self:drawRect(px, py, ps, ps, 0.85, 0.06, 0.10, 0.13)
    self:drawRectBorder(px, py, ps, ps, 0.90, borderR, borderG, borderB)
    if not self._hasPortrait then
        self:drawTextCentre("RX", px + ps / 2, py + 14, borderR, borderG, borderB, 0.75 + 0.25 * pulse, UIFont.Medium)
    end

    local tx = px + ps + 10
    local freqStr = (tonumber(active.freqKhz) or 0) > 0
        and string.format("%.1f MHz", tonumber(active.freqKhz) / 1000) or "RADIO"
    local placeTag = active.devicePlacement and string.upper(tostring(active.devicePlacement)) or nil
    local suffix = active.viaRepeater and " [HAM]" or (placeTag and (" [" .. placeTag .. "]") or "")
    self:drawText("INCOMING " .. freqStr .. suffix, tx, 10, borderR, borderG, borderB, 1.0, UIFont.Small)
    self:drawText(tostring(active.callerLabel or "Unknown Caller"), tx, 27, 0.96, 0.98, 1.0, 1.0, UIFont.Small)
    if active.subtitle and tostring(active.subtitle) ~= "" then
        self:drawText(tostring(active.subtitle), tx, 42, 0.72, 0.82, 0.90, 0.95, UIFont.Small)
    end

    -- Bottom countdown progress bar
    local frac = Incoming.GetRemainingFraction(t)
    local barW = math.floor((self.width - 4) * frac)
    self:drawRect(2, self.height - 4, self.width - 4, 2, 0.30, 0.10, 0.25, 0.30)
    if barW > 0 then
        self:drawRect(2, self.height - 4, barW, 2, 0.95, borderR, borderG, borderB)
    end
end

function Window:close()
    if self.setVisible then self:setVisible(false) end
    if self.removeFromUIManager then self:removeFromUIManager() end
    if Toast.instance == self then Toast.instance = nil end
end

function Window:new(x, y, w, h)
    local o = ISPanel and ISPanel.new and ISPanel:new(x, y, w, h)
        or { x = x, y = y, width = w, height = h }
    setmetatable(o, self)
    self.__index = self
    o.moveWithMouse = true
    o.keepOnScreen = true
    return o
end

function Toast.Show(call)
    if not call then return nil end
    if isRadioOSVisible() then return nil end
    if Toast.instance then
        Toast.instance:bindCall(call)
        if Toast.instance.setVisible then Toast.instance:setVisible(true) end
        if Toast.instance.bringToTop then Toast.instance:bringToTop() end
        return Toast.instance
    end
    local core = type(getCore) == "function" and getCore() or nil
    local sw = core and type(core.getScreenWidth) == "function" and tonumber(core:getScreenWidth()) or 1280
    local sh = core and type(core.getScreenHeight) == "function" and tonumber(core:getScreenHeight()) or 720
    local x = math.floor((sw - Toast.WIDTH) / 2)
    local y = math.max(48, sh - Toast.HEIGHT - 96)
    local win = Window:new(x, y, Toast.WIDTH, Toast.HEIGHT)
    if win.initialise then win:initialise() end
    if win.instantiate then win:instantiate() end
    win:bindCall(call)
    if win.addToUIManager then win:addToUIManager() end
    if win.setAlwaysOnTop then win:setAlwaysOnTop(true) end
    if win.bringToTop then win:bringToTop() end
    Toast.instance = win
    return win
end

function Toast.Hide()
    if Toast.instance and type(Toast.instance.close) == "function" then
        Toast.instance:close()
    end
    Toast.instance = nil
    return true
end

if not Toast._subscribed then
    Toast._subscribed = true
    Incoming.Subscribe("core.radio_incoming_toast", function(eventKind, call)
        if eventKind == "ringing" and call then
            Toast.Show(call)
        elseif eventKind == "answered" or eventKind == "declined" or eventKind == "reset" then
            Toast.Hide()
        end
    end)
end

return Toast
