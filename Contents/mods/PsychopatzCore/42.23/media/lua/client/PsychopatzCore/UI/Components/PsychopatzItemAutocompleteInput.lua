-- Reusable Icon-Bearing Item Autocomplete Attachment for PsychopatzCore UI.
-- Attaches inline icon-ready item search & selection (display name, typo
-- autocorrect, short script ID, or Module.Item fullType) to any ISTextEntryBox
-- using PsychopatzItemAutocomplete and PsychopatzAutocompleteChip.
-- Kahlua2-safe Lua 5.1; zero per-frame lookups.

require "ISUI/ISButton"
require "PsychopatzCore/UI/Components/PsychopatzAutocompleteChip"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}

local UI = PsychopatzCore.UI
local Component = UI.ItemAutocompleteInput or {}
UI.ItemAutocompleteInput = Component

local okItemAC, ItemAC = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete")
if not okItemAC or type(ItemAC) ~= "table" then
    ItemAC = PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.ItemAutocomplete or nil
end

local okChip, Chip = pcall(require, "PsychopatzCore/UI/Components/PsychopatzAutocompleteChip")
if not okChip or type(Chip) ~= "table" then
    Chip = UI.AutocompleteChip
end

local KEY_ESCAPE = (Keyboard and Keyboard.KEY_ESCAPE) or 1
local KEY_TAB = (Keyboard and Keyboard.KEY_TAB) or 15
local KEY_UP = (Keyboard and Keyboard.KEY_UP) or 200
local KEY_DOWN = (Keyboard and Keyboard.KEY_DOWN) or 208

local function readEntryText(entry)
    if not entry then return "" end
    local raw = (type(entry.getInternalText) == "function" and entry:getInternalText())
        or (type(entry.getText) == "function" and entry:getText())
        or ""
    return tostring(raw or "")
end

local function trim(s)
    local t = tostring(s or "")
    t = string.gsub(t, "^%s+", "")
    t = string.gsub(t, "%s+$", "")
    return t
end

local function ellipsize(text, maxWidth)
    local Layout = UI and UI.Layout
    local font = UIFont and UIFont.Small or nil
    if Layout and type(Layout.Ellipsize) == "function" then
        return Layout.Ellipsize(text, font, maxWidth)
    end
    local maxChars = math.max(6, math.floor((tonumber(maxWidth) or 160) / 7))
    if #text <= maxChars then return text end
    return string.sub(text, 1, maxChars - 3) .. "..."
end

local function formatItemTitle(item, showFullType)
    if type(item) ~= "table" then return "" end
    local label = tostring(item.label or item.fullType or "")
    local ft = tostring(item.fullType or "")
    if not showFullType or ft == "" then return label end
    if item.isModded == true and type(item.sourceModId) == "string" and item.sourceModId ~= "" then
        return label .. " [" .. item.sourceModId .. "]"
    end
    local shortName = string.gsub(ft, "^[^%.]+%.", "")
    if string.lower(label) == string.lower(shortName) then
        return label .. " (" .. ft .. ")"
    end
    return label .. " (" .. shortName .. ")"
end

local function isExactFullTypeText(raw, item)
    if type(item) ~= "table" or type(item.fullType) ~= "string" then return false end
    return string.lower(trim(raw)) == string.lower(item.fullType)
end

local function resolveItemAC()
    if ItemAC and type(ItemAC.Query) == "function" then return ItemAC end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete")
    if ok and type(mod) == "table" then
        ItemAC = mod
        return ItemAC
    end
    return PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.ItemAutocomplete or nil
end

local function createSuggestionButton(parent, controller, index)
    local btn
    if UI and type(UI.CreateButton) == "function" then
        btn = UI.CreateButton(parent, {
            id = "item_ac_" .. tostring(index),
            title = "",
            target = controller,
            onclick = function()
                controller:selectIndex(index)
            end,
            variant = "quiet",
            width = controller.width,
        })
    else
        btn = ISButton:new(0, 0, controller.width, controller.rowHeight, "", controller, function()
            controller:selectIndex(index)
        end)
        btn:initialise()
        if btn.instantiate then btn:instantiate() end
        if parent and parent.addChild then parent:addChild(btn) end
    end
    btn:setVisible(false)
    if btn.setEnable then btn:setEnable(false) end
    return btn
end

local Controller = {}
Controller.__index = Controller

function Controller:getHeight()
    local count = tonumber(self.visibleCount) or 0
    if count <= 0 then return 0 end
    return count * self.rowHeight + (count - 1) * self.rowGap
end

function Controller:setBounds(x, y, width)
    if x ~= nil then self.x = tonumber(x) or self.x end
    if y ~= nil then self.y = tonumber(y) or self.y end
    if width ~= nil then self.width = math.max(60, tonumber(width) or self.width) end
    self:layoutButtons()
end

function Controller:layoutButtons()
    local count = tonumber(self.visibleCount) or 0
    for i = 1, #self.buttons do
        local btn = self.buttons[i]
        if btn then
            if i <= count and self.items[i] then
                local rowY = self.y + (i - 1) * (self.rowHeight + self.rowGap)
                if btn.setX then btn:setX(self.x) else btn.x = self.x end
                if btn.setY then btn:setY(rowY) else btn.y = rowY end
                if btn.setWidth then btn:setWidth(self.width) else btn.width = self.width end
                if btn.setHeight then btn:setHeight(self.rowHeight) else btn.height = self.rowHeight end
                local iconPad = tonumber(btn._autocompleteIconPad) or 0
                local fitted = ellipsize(btn._fullAutocompleteTitle or btn.title or "", math.max(24, self.width - iconPad - 10))
                if btn.setTitle then btn:setTitle(fitted) else btn.title = fitted end
                btn:setVisible(true)
                if btn.setEnable then btn:setEnable(true) end
            else
                btn:setVisible(false)
                if btn.setEnable then btn:setEnable(false) end
            end
        end
    end
end

function Controller:updateHighlightStyles()
    local count = tonumber(self.visibleCount) or 0
    for i = 1, count do
        local btn = self.buttons[i]
        local item = self.items[i]
        if btn and item then
            local variant = (i == self.selectedIndex) and "primary" or "quiet"
            if UI and type(UI.StyleButton) == "function" then
                UI.StyleButton(btn, variant)
            end
            local fullTitle = formatItemTitle(item, self.showFullType)
            if Chip and type(Chip.Configure) == "function" then
                Chip.Configure(btn, item, fullTitle)
            else
                btn._fullAutocompleteTitle = fullTitle
                if btn.setTitle then btn:setTitle(fullTitle) else btn.title = fullTitle end
            end
        end
    end
    self:layoutButtons()
end

function Controller:notifyChanged(prevCount, prevHeight)
    local curCount = tonumber(self.visibleCount) or 0
    local curHeight = self:getHeight()
    if (curCount ~= prevCount or curHeight ~= prevHeight)
        and type(self.onSuggestionsChanged) == "function"
    then
        self.onSuggestionsChanged(curCount, curHeight, self)
    end
end

function Controller:clear()
    local prevCount = tonumber(self.visibleCount) or 0
    local prevHeight = self:getHeight()
    self.items = {}
    self.visibleCount = 0
    self.selectedIndex = 1
    self.userNavigated = false
    for i = 1, #self.buttons do
        local btn = self.buttons[i]
        if btn then
            if Chip and type(Chip.Clear) == "function" then Chip.Clear(btn) end
            btn:setVisible(false)
            if btn.setEnable then btn:setEnable(false) end
        end
    end
    self:notifyChanged(prevCount, prevHeight)
    return prevCount > 0
end

function Controller:resolveCurrent(rawOverride)
    local raw = rawOverride ~= nil and tostring(rawOverride) or readEntryText(self.entry)
    local trimmed = trim(raw)
    if self._lastResolvedQuery == trimmed then
        return self._lastResolvedFullType, self._lastResolvedItem
    end
    self._lastResolvedQuery = trimmed
    self._lastResolvedFullType = nil
    self._lastResolvedItem = nil
    if trimmed == "" then return nil, nil end
    local ac = resolveItemAC()
    if not ac or type(ac.ResolveItemID) ~= "function" then return nil, nil end
    local ok, ft, item = pcall(ac.ResolveItemID, trimmed, {
        includeAllScripts = self.includeAllScripts,
    })
    if ok and ft then
        self._lastResolvedFullType = ft
        self._lastResolvedItem = item
        return ft, item
    end
    return nil, nil
end

function Controller:refresh(rawOverride)
    local raw = rawOverride ~= nil and tostring(rawOverride) or readEntryText(self.entry)
    local trimmed = trim(raw)
    self._lastResolvedQuery = nil

    if trimmed == "" then
        return self:clear()
    end

    local ac = resolveItemAC()
    if not ac or type(ac.Query) ~= "function" then
        return self:clear()
    end

    local ok, rows = pcall(ac.Query, trimmed, {
        limit = self.maxRows,
        includeAllScripts = self.includeAllScripts,
        matchFullType = self.matchFullType,
        includeSlots = self.includeSlots,
        allowExact = true,
    })
    if not ok or type(rows) ~= "table" or #rows == 0 then
        return self:clear()
    end

    -- If the user already has the sole exact fullType typed (no other candidates),
    -- keep the dropdown closed so it doesn't clutter the panel.
    if #rows == 1 and isExactFullTypeText(trimmed, rows[1]) then
        return self:clear()
    end

    local prevCount = tonumber(self.visibleCount) or 0
    local prevHeight = self:getHeight()
    self.items = rows
    self.visibleCount = math.min(self.maxRows, #rows)
    self.selectedIndex = 1
    self.userNavigated = false

    for i = 1, self.visibleCount do
        if not self.buttons[i] then
            self.buttons[i] = createSuggestionButton(self.parent, self, i)
        end
    end
    for i = self.visibleCount + 1, #self.buttons do
        local btn = self.buttons[i]
        if btn then
            if Chip and type(Chip.Clear) == "function" then Chip.Clear(btn) end
            btn:setVisible(false)
            if btn.setEnable then btn:setEnable(false) end
        end
    end

    self:updateHighlightStyles()
    self:notifyChanged(prevCount, prevHeight)
    return true
end

function Controller:moveSelection(delta)
    local count = tonumber(self.visibleCount) or 0
    if count <= 0 then return false end
    local nextIdx = ((self.selectedIndex - 1 + delta) % count) + 1
    self.selectedIndex = nextIdx
    self.userNavigated = true
    self:updateHighlightStyles()
    return true
end

function Controller:selectIndex(index)
    local idx = tonumber(index) or self.selectedIndex or 1
    local item = self.items and self.items[idx] or nil
    if type(item) ~= "table" then return false end
    local fill = (self.fillMode == "label")
        and tostring(item.label or item.fullType or "")
        or tostring(item.fullType or item.label or "")
    if fill == "" then return false end

    self._suppressText = fill
    self._lastResolvedQuery = trim(fill)
    self._lastResolvedFullType = item.fullType
    self._lastResolvedItem = item
    if self.entry and type(self.entry.setText) == "function" then
        self.entry:setText(fill)
    end
    if self.entry and type(self.entry.setCursorPos) == "function" then
        self.entry:setCursorPos(#fill)
    end
    self:clear()
    if type(self.onSelect) == "function" then
        self.onSelect(item, self)
    end
    return true
end

function Controller:handleKey(key)
    if key == KEY_DOWN then
        return self:moveSelection(1)
    elseif key == KEY_UP then
        return self:moveSelection(-1)
    elseif key == KEY_TAB then
        if (tonumber(self.visibleCount) or 0) > 0 then
            return self:selectIndex(self.selectedIndex)
        end
        return false
    elseif key == KEY_ESCAPE then
        if (tonumber(self.visibleCount) or 0) > 0 then
            self:clear()
            return true
        end
        return false
    end
    return false
end

function Controller:handleCommandEntered()
    local raw = readEntryText(self.entry)
    local count = tonumber(self.visibleCount) or 0
    if count > 0 and self.acceptOnEnter then
        local current = self.items[self.selectedIndex] or self.items[1]
        if self.userNavigated or not isExactFullTypeText(raw, current) then
            return self:selectIndex(self.selectedIndex)
        end
    end
    self:clear()
    if type(self.onCommandEntered) == "function" then
        return self.onCommandEntered(raw, self)
    end
    return false
end

function UI.AttachItemAutocomplete(parent, entry, options)
    if type(parent) ~= "table" or type(entry) ~= "table" then return nil end
    options = type(options) == "table" and options or {}

    local entryX = (type(entry.getX) == "function" and entry:getX()) or entry.x or 0
    local entryY = (type(entry.getY) == "function" and entry:getY()) or entry.y or 0
    local entryW = (type(entry.getWidth) == "function" and entry:getWidth()) or entry.width or 180
    local entryH = (type(entry.getHeight) == "function" and entry:getHeight()) or entry.height or 20

    local controller = setmetatable({
        parent = parent,
        entry = entry,
        x = tonumber(options.x) or entryX,
        y = tonumber(options.y) or (entryY + entryH + 2),
        width = math.max(60, tonumber(options.width) or entryW),
        maxRows = math.max(1, math.min(12, math.floor(tonumber(options.maxRows) or 6))),
        rowHeight = math.max(16, math.floor(tonumber(options.rowHeight) or 20)),
        rowGap = math.max(0, math.floor(tonumber(options.rowGap) or 2)),
        includeAllScripts = options.includeAllScripts ~= false,
        matchFullType = options.matchFullType ~= false,
        includeSlots = options.includeSlots == true,
        showFullType = options.showFullType ~= false,
        fillMode = options.fillMode or "fullType",
        acceptOnEnter = options.acceptOnEnter ~= false,
        onSelect = options.onSelect,
        onSuggestionsChanged = options.onSuggestionsChanged,
        onTextChange = options.onTextChange,
        onCommandEntered = options.onCommandEntered,
        buttons = {},
        items = {},
        visibleCount = 0,
        selectedIndex = 1,
        userNavigated = false,
        _suppressText = nil,
        _lastResolvedQuery = nil,
        _lastResolvedFullType = nil,
        _lastResolvedItem = nil,
    }, Controller)

    local prevTextChange = entry.onTextChange
    entry.onTextChange = function(box, ...)
        if type(prevTextChange) == "function" then
            prevTextChange(box, ...)
        end
        local raw = readEntryText(entry)
        if controller._suppressText ~= nil and raw == controller._suppressText then
            controller._suppressText = nil
            if type(controller.onTextChange) == "function" then
                controller.onTextChange(raw, controller)
            end
            return
        end
        controller._suppressText = nil
        controller:refresh(raw)
        if type(controller.onTextChange) == "function" then
            controller.onTextChange(raw, controller)
        end
    end

    local prevOtherKey = entry.onOtherKey
    entry.onOtherKey = function(arg1, arg2)
        local key = type(arg1) == "number" and arg1 or arg2
        if controller:handleKey(key) then
            return
        end
        if type(prevOtherKey) == "function" then
            return prevOtherKey(arg1, arg2)
        end
    end

    entry.onCommandEntered = function()
        controller:handleCommandEntered()
    end

    if options.clearToEmpty ~= false then
        entry.clear = function(box)
            controller._suppressText = nil
            if type(box.setText) == "function" then box:setText("") end
            controller._lastResolvedQuery = ""
            controller._lastResolvedFullType = nil
            controller._lastResolvedItem = nil
            controller:clear()
            if type(controller.onTextChange) == "function" then
                controller.onTextChange("", controller)
            end
        end
    end

    entry.psychopatzItemAutocomplete = controller
    return controller
end

return Component
