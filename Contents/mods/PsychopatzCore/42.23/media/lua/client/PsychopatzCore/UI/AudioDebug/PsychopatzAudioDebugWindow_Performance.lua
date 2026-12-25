-- Core Audio Debug: Performance & Portrait tab.
-- Live 3D PsychopatzPortraitPanel + Register/Channel/Style/VoiceType/Pitch controls
-- to test unified base-game voice cues, companion SFX, radio squelch, death cut-offs,
-- and all 20 portrait emote animations in real time.
-- Kahlua2-safe Lua 5.1.

pcall(require, "PsychopatzCore/UI/Components/PsychopatzPortraitPanel")

local AudioUI = PsychopatzCore.AudioDebugUI
local Internal = AudioUI.Internal
local TEXT = Internal.TEXT
local Model = Internal.Model
local UI = Internal.UI
local Theme = Internal.Theme
local Layout = Internal.Layout
local makeLabel = Internal.makeLabel
local setLabel = Internal.setLabel
local makeCombo = Internal.makeCombo
local selectedItem = Internal.selectedItem

ISPsychopatzAudioDebugPerformanceTab = ISPanel:derive("ISPsychopatzAudioDebugPerformanceTab")

local function drawPresetItem(list, y, row, alternate)
    local preset = row.item
    UI.DrawListSelection(list, y, list.itemheight, list.selected == row.index, alternate)
    local title = tostring(preset.label or preset.id or "")
    local detail = tostring(preset.category or "Cue")
        .. " | anim=" .. tostring(preset.anim or "none")
    if preset.voiceEvent then
        detail = detail .. " | " .. tostring(preset.voiceEvent)
    elseif preset.act then
        detail = detail .. " | act=" .. tostring(preset.act)
    end
    list:drawText(Layout.Ellipsize(title, UIFont.Small, list:getWidth() - 14), 8, y + 4,
        Theme.colors.text.r, Theme.colors.text.g, Theme.colors.text.b, Theme.colors.text.a, UIFont.Small)
    list:drawText(Layout.Ellipsize(detail, UIFont.Small, list:getWidth() - 14), 8, y + 22,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g, Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small)
    return y + list.itemheight
end

function ISPsychopatzAudioDebugPerformanceTab:initialise()
    ISPanel.initialise(self)
    self:noBackground()
end

function ISPsychopatzAudioDebugPerformanceTab:createChildren()
    ISPanel.createChildren(self)
    self.styles = Model.GetVoiceStyles()
    self.channels = Model.CHANNELS
    self.registers = Model.REGISTERS
    self.presets = Model.PERFORMANCE_PRESETS

    if PsychopatzPortraitPanel and type(PsychopatzPortraitPanel.new) == "function" then
        self.portrait = PsychopatzPortraitPanel:new(12, 12, 200, 320, {
            portraitAnimationEnabled = true,
            screenVariant = "subtle",
        })
        self.portrait:initialise()
        self.portrait:instantiate()
        self:addChild(self.portrait)
    end

    self.styleLabel = makeLabel(self, TEXT.style, "textMuted")
    self.styleBox = makeCombo(self, self, ISPsychopatzAudioDebugPerformanceTab.onStyleChanged)
    for _, style in ipairs(self.styles) do
        self.styleBox:addOptionWithData(tostring(style.name), style)
    end
    self.styleBox.selected = 1

    self.registerLabel = makeLabel(self, TEXT.register, "textMuted")
    self.registerBox = makeCombo(self, self, ISPsychopatzAudioDebugPerformanceTab.onControlChanged)
    for _, reg in ipairs(self.registers) do
        self.registerBox:addOptionWithData(reg, reg)
    end
    self.registerBox.selected = 1

    self.channelLabel = makeLabel(self, TEXT.channel, "textMuted")
    self.channelBox = makeCombo(self, self, ISPsychopatzAudioDebugPerformanceTab.onControlChanged)
    for _, ch in ipairs(self.channels) do
        self.channelBox:addOptionWithData(ch.label, ch)
    end
    self.channelBox.selected = 1

    self.pitchLabel = makeLabel(self, TEXT.pitch, "textMuted")
    self.pitch = UI.CreateSlider(self, {
        min = -18,
        max = 18,
        step = 1,
        value = 0,
        target = self,
        onChange = function(owner)
            if owner and owner.updatePitchLabel then owner:updatePitchLabel() end
        end,
    })
    self.pitchValue = makeLabel(self, "+0", "accent")

    self.search = UI.CreateSearchEntry(self, {
        clearButton = true,
        width = 220,
        height = 26,
        onTextChange = function() self:refreshList() end,
    })

    self.list = UI.CreateList(self, { itemHeight = 42, doDrawItem = drawPresetItem })
    self.status = makeLabel(self, "", "textMuted")

    self.playButton = UI.CreateButton(self, {
        id = "play", title = TEXT.play, target = self,
        onclick = ISPsychopatzAudioDebugPerformanceTab.onAction, variant = "primary",
    })
    self.stopButton = UI.CreateButton(self, {
        id = "stop", title = TEXT.stop, target = self,
        onclick = ISPsychopatzAudioDebugPerformanceTab.onAction, variant = "danger",
    })
    self.metricsButton = UI.CreateButton(self, {
        id = "metrics", title = TEXT.metrics, target = self,
        onclick = ISPsychopatzAudioDebugPerformanceTab.onAction, variant = "quiet",
    })
    self.buttons = { self.playButton, self.stopButton, self.metricsButton }

    self:updatePitchLabel()
    self:refreshPortrait()
    self:refreshList()
end

function ISPsychopatzAudioDebugPerformanceTab:getStyle()
    return self.styles[tonumber(self.styleBox and self.styleBox.selected) or 1]
end

function ISPsychopatzAudioDebugPerformanceTab:getRegister()
    return self.registers[tonumber(self.registerBox and self.registerBox.selected) or 1] or "warm"
end

function ISPsychopatzAudioDebugPerformanceTab:getChannel()
    return self.channels[tonumber(self.channelBox and self.channelBox.selected) or 1] or self.channels[1]
end

function ISPsychopatzAudioDebugPerformanceTab:getProfile()
    local style = self:getStyle()
    local pitch = self.pitch and self.pitch:getValue() or 0
    return Model.BuildVoiceProfile(style, style and style.voiceType or 0, pitch, self:getRegister())
end

function ISPsychopatzAudioDebugPerformanceTab:updatePitchLabel()
    if self.pitchValue then
        setLabel(self.pitchValue, string.format("%+.0f", self.pitch and self.pitch:getValue() or 0))
    end
end

function ISPsychopatzAudioDebugPerformanceTab:refreshPortrait()
    if not self.portrait or type(self.portrait.setTarget) ~= "function" then return end
    local profile = self:getProfile()
    self.portrait:setTarget(nil, {
        key = "pc_audio_debug_" .. (profile.isFemale and "f" or "m"),
        isFemale = profile.isFemale == true,
        preferDescriptor = true,
    }, true)
end

function ISPsychopatzAudioDebugPerformanceTab:refreshList()
    if not self.list then return end
    local previous = selectedItem(self.list)
    local prevID = previous and previous.id or nil
    local query = string.lower(tostring(self.search and self.search:getText() or ""))
    self.list:clear()
    for _, preset in ipairs(self.presets) do
        local hay = string.lower(tostring(preset.label or "") .. " " .. tostring(preset.category or "")
            .. " " .. tostring(preset.anim or "") .. " " .. tostring(preset.voiceEvent or ""))
        if query == "" or string.find(hay, query, 1, true) then
            self.list:addItem(preset.label, preset)
            if prevID and prevID == preset.id then
                self.list.selected = #self.list.items
            end
        end
    end
    if #self.list.items > 0 and (tonumber(self.list.selected) or 0) < 1 then
        self.list.selected = 1
    end
end

function ISPsychopatzAudioDebugPerformanceTab:onStyleChanged()
    self:refreshPortrait()
end

function ISPsychopatzAudioDebugPerformanceTab:onControlChanged()
end

function ISPsychopatzAudioDebugPerformanceTab:onAction(button)
    local id = button and button.internal or ""
    if id == "play" then
        local preset = selectedItem(self.list)
        if not preset then setLabel(self.status, TEXT.noSelection); return end
        local ok, info = Model.PlayPerformancePreset(preset, self:getProfile(), self:getChannel(), self.portrait)
        if ok then
            setLabel(self.status, "PLAYED: " .. tostring(info))
        else
            setLabel(self.status, TEXT.playFailed .. " | " .. tostring(info))
        end
    elseif id == "stop" then
        Model.StopPerformance()
        setLabel(self.status, TEXT.stopped)
    elseif id == "metrics" then
        local pipe = PsychopatzCore.Performance and PsychopatzCore.Performance.Pipeline
        local m = pipe and pipe.GetMetrics and pipe.GetMetrics() or {}
        local pb = m.playback or {}
        setLabel(self.status, string.format(
            "body=%d portrait=%d culled=%d ttsSkip=%d stealth=%d",
            tonumber(pb.playedBody) or 0,
            tonumber(pb.playedPortrait) or 0,
            tonumber(pb.culledDistance) or 0,
            tonumber(m.suppressedByTTS) or 0,
            tonumber(m.stealthDowngraded) or 0
        ))
    end
end

function ISPsychopatzAudioDebugPerformanceTab:onResponsiveLayout()
    local width, height = self:getWidth(), self:getHeight()
    local margin, gap = 12, 8
    local portraitW = math.max(160, math.min(230, math.floor(width * 0.28)))
    local buttonTop = math.max(0, height - 31)
    local statusTop = math.max(80, buttonTop - 24)

    if self.portrait then
        local portraitH = math.max(120, statusTop - margin - 6)
        if self.portrait.setPortraitBounds then
            self.portrait:setPortraitBounds(margin, margin, portraitW, portraitH)
        else
            Layout.SetBounds(self.portrait, margin, margin, portraitW, portraitH)
        end
    end

    local rx = margin + portraitW + 12
    local rw = math.max(200, width - rx - margin)
    local colW = math.floor((rw - gap) / 2)

    Layout.SetBounds(self.styleLabel, rx, 8, colW, 18)
    Layout.SetBounds(self.styleBox, rx, 26, colW, 26)
    Layout.SetBounds(self.registerLabel, rx + colW + gap, 8, colW, 18)
    Layout.SetBounds(self.registerBox, rx + colW + gap, 26, colW, 26)

    Layout.SetBounds(self.channelLabel, rx, 56, colW, 18)
    Layout.SetBounds(self.channelBox, rx, 74, colW, 26)
    local pitchValW = 40
    Layout.SetBounds(self.pitchLabel, rx + colW + gap, 56, colW, 18)
    Layout.SetBounds(self.pitch, rx + colW + gap, 74, math.max(60, colW - pitchValW - 4), 26)
    Layout.SetBounds(self.pitchValue, rx + colW + gap + math.max(60, colW - pitchValW - 4) + 4, 74, pitchValW, 26)

    Layout.SetBounds(self.search, rx, 108, rw, 26)
    local listTop = 140
    Layout.SetBounds(self.list, rx, listTop, rw, math.max(60, statusTop - listTop - 6))
    Layout.SetBounds(self.status, margin, statusTop, width - margin * 2, 20)

    local buttonWidth = math.max(90, math.floor((width - margin * 2 - gap * 2) / 3))
    local x = margin
    for _, button in ipairs(self.buttons) do
        Layout.SetBounds(button, x, buttonTop, buttonWidth, 27)
        x = x + buttonWidth + gap
    end
end

function ISPsychopatzAudioDebugPerformanceTab:new(x, y, width, height)
    local object = ISPanel:new(x, y, width, height)
    setmetatable(object, self)
    self.__index = self
    return object
end

return AudioUI
