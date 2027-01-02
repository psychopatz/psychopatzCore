local Core = PsychopatzCore
local Debug = Core.Debug
local UI = Core.UI
local Translation = Core.Translation

local okItemAC, ItemAC = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete")
if not okItemAC or type(ItemAC) ~= "table" then
    ItemAC = Core.ConvoEngine and Core.ConvoEngine.NLU
        and Core.ConvoEngine.NLU.ItemAutocomplete or nil
end

pcall(require, "PsychopatzCore/UI/Components/PsychopatzItemAutocompleteInput")

local function tr(key, fallback)
    return Translation and Translation.GetKey
        and Translation.GetKey(key, fallback)
        or fallback or key
end

PsychopatzDebugWindow = PsychopatzWindow:derive("PsychopatzDebugWindow")
PsychopatzDebugWindow.instance = nil

function PsychopatzDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
    self.title = tr("UI_PsychopatzDebug_Admin_Title", "Psychopatz Admin Control")
    self:setResizable(false)
end

function PsychopatzDebugWindow:close()
    if self.itemAutocomplete and type(self.itemAutocomplete.clear) == "function" then
        self.itemAutocomplete:clear()
    end
    self:setVisible(false)
    self:removeFromUIManager()
    if PsychopatzDebugWindow.instance == self then
        PsychopatzDebugWindow.instance = nil
    end
end

local function addQuantityEntry(window, y, defaultValue)
    local entry = ISTextEntryBox:new(tostring(defaultValue), 170, y, 50, 20)
    entry:initialise()
    entry:instantiate()
    entry:setOnlyNumbers(true)
    window:addChild(entry)
    return entry
end

local function addToggleButton(window, y, offTitle, onTitle, selected,
    onChange)
    local button = UI.CreateToggleButton(window, {
        id = "debug_access",
        offTitle = offTitle,
        onTitle = onTitle,
        target = window,
        value = selected == true,
        autoToggle = true,
        onChange = onChange,
        offVariant = "quiet",
        onVariant = "success",
    })
    button:setX(10)
    button:setY(y)
    button:setWidth(230)
    button:setHeight(20)
    return button
end

local function debugAccessState(window)
    local control = window.debugAccessButton or window.chkDebugAccess
    if control and control.getToggleState then
        return control:getToggleState() == true
    end
    return control and control.isSelected
        and control:isSelected(1) == true or false
end

local function applyDebugAccess(enabled, player)
    Debug.SetLocalOverride(enabled, player)
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if player and transport and type(transport.SendToAuthority) == "function" then
        transport.SendToAuthority(Core.COMMAND_MODULE, Debug.COMMAND, { enabled = enabled }, player)
    end
end

local function resolveItemIconTexture(fullType)
    if type(fullType) ~= "string" or fullType == "" then return nil end
    local resolver = UI and UI.ImageResolver
    if resolver and type(resolver.ResolveItemTexture) == "function" then
        local ok, tex = pcall(resolver.ResolveItemTexture, fullType)
        if ok and tex then return tex end
    end
    return nil
end

function PsychopatzDebugWindow:syncResolvedItemPreview(rawOverride)
    local raw = rawOverride
    if raw == nil and self.itemEntry then
        raw = (type(self.itemEntry.getInternalText) == "function" and self.itemEntry:getInternalText())
            or (type(self.itemEntry.getText) == "function" and self.itemEntry:getText())
            or ""
    end
    local trimmed = tostring(raw or ""):gsub("^%s+", ""):gsub("%s+$", "")
    self._resolvedRaw = trimmed
    local ft, item = nil, nil
    if self.itemAutocomplete and type(self.itemAutocomplete.resolveCurrent) == "function" then
        ft, item = self.itemAutocomplete:resolveCurrent(trimmed)
    elseif ItemAC and type(ItemAC.ResolveItemID) == "function" and trimmed ~= "" then
        local ok, resolvedFT, resolvedItem = pcall(ItemAC.ResolveItemID, trimmed, { includeAllScripts = true })
        if ok then ft, item = resolvedFT, resolvedItem end
    end
    if ft ~= self._resolvedItemFullType then
        self._resolvedItemFullType = ft
        self._resolvedItemTex = ft and resolveItemIconTexture(ft) or nil
    end
    self._resolvedItem = item
end

function PsychopatzDebugWindow:reflowBottomControls(suggestionHeight)
    local extra = tonumber(suggestionHeight) or 0
    local gap = extra > 0 and 6 or 0
    local baseY = self._executeBaseY or 0
    local execY = baseY + extra + gap
    if self.executeBtn then
        if self.executeBtn.setY then self.executeBtn:setY(execY) else self.executeBtn.y = execY end
    end
    local hubY = execY + 30
    if self.debugHubBtn then
        if self.debugHubBtn.setY then self.debugHubBtn:setY(hubY) else self.debugHubBtn.y = hubY end
    end
    if self.setHeight then
        self:setHeight(hubY + 35)
    end
end

function PsychopatzDebugWindow:resolveSpawnItemID(rawText)
    local trimmed = tostring(rawText or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed == "" then return "" end
    local ft = nil
    if self.itemAutocomplete and type(self.itemAutocomplete.resolveCurrent) == "function" then
        ft = self.itemAutocomplete:resolveCurrent(trimmed)
    elseif ItemAC and type(ItemAC.ResolveItemID) == "function" then
        local ok, resolvedFT = pcall(ItemAC.ResolveItemID, trimmed, { includeAllScripts = true })
        if ok then ft = resolvedFT end
    end
    return ft or trimmed
end

function PsychopatzDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)

    local y = self:titleBarHeight() + 10
    self.chkHeal = UI.CreateCheckbox(self, {
        id = "heal_wounds", label = tr("UI_PsychopatzDebug_Action_HealWounds", "Heal Wounds"), value = true,
        x = 10, y = y, target = self, font = UIFont.Small,
    }); y = y + 25
    self.chkStats = UI.CreateCheckbox(self, {
        id = "reset_stats", label = tr("UI_PsychopatzDebug_Action_ResetStats", "Reset Stats"), value = true,
        x = 10, y = y, target = self, font = UIFont.Small,
    }); y = y + 30
    self.chkSpawn = UI.CreateCheckbox(self, {
        id = "spawn_item", label = tr("UI_PsychopatzDebug_Action_SpawnItem", "Spawn Item"), value = false,
        x = 10, y = y, target = self, font = UIFont.Small,
    }); y = y + 25
    self.chkMoney = UI.CreateCheckbox(self, {
        id = "add_money", label = tr("UI_PsychopatzDebug_Action_AddMoney", "Add Money"), value = false,
        x = 10, y = y, width = 150, target = self, font = UIFont.Small,
    })
    self.qtyMoney = addQuantityEntry(self, y, 100); y = y + 25
    self.chkWalkie = UI.CreateCheckbox(self, {
        id = "add_walkie", label = tr("UI_PsychopatzDebug_Action_AddWalkieTalkie", "Add Walkie Talkie"), value = false,
        x = 10, y = y, width = 150, target = self, font = UIFont.Small,
    })
    self.qtyWalkie = addQuantityEntry(self, y, 1); y = y + 25
    self.chkNight = UI.CreateCheckbox(self, {
        id = "night_vision", label = tr("UI_PsychopatzDebug_Action_NightVision", "Night Vision"),
        value = _G.PsychopatzNightVisionActive == true,
        x = 10, y = y, target = self, font = UIFont.Small,
    }); y = y + 25
    self.debugAccessButton = addToggleButton(self, y,
        tr("UI_PsychopatzDebug_Access_Off", "Debug Access: OFF"),
        tr("UI_PsychopatzDebug_Access_On", "Debug Access: ON"),
        Debug.IsLocalOverrideEnabled(getPlayer and getPlayer() or nil),
        function(_, _, enabled)
            applyDebugAccess(enabled == true,
                getPlayer and getPlayer() or nil)
        end)
    self.chkDebugAccess = self.debugAccessButton
    y = y + 25

    self._itemLabelY = y
    self:addChild(ISLabel:new(10, y, 20,
        tr("UI_PsychopatzDebug_ItemID", "Item ID"), 1, 1, 1, 1, UIFont.Small, true))
    self:addChild(ISLabel:new(200, y, 20,
        tr("UI_PsychopatzDebug_Quantity", "Qty"), 1, 1, 1, 1, UIFont.Small, true))
    y = y + 18

    local itemEntryY = y
    self.itemEntry = ISTextEntryBox:new("Base.Katana", 10, itemEntryY, 180, 20)
    self.itemEntry:initialise()
    self.itemEntry:instantiate()
    self.itemEntry:setClearButton(true)
    self.itemEntry.tooltip = tr("UI_PsychopatzDebug_ItemID_Tooltip",
        "Type an item name (e.g. Katana, Walkie) or script ID (e.g. Base.Katana, Brita.). Tab/Enter to pick.")
    function self.itemEntry:clear() self:setText("") end
    self:addChild(self.itemEntry)

    self.qtyEntry = ISTextEntryBox:new("1", 200, itemEntryY, 40, 20)
    self.qtyEntry:initialise()
    self.qtyEntry:instantiate()
    self.qtyEntry:setOnlyNumbers(true)
    self:addChild(self.qtyEntry)
    y = itemEntryY + 30

    self._executeBaseY = y
    self.executeBtn = ISButton:new(10, y, 230, 25,
        tr("UI_PsychopatzDebug_Execute", "EXECUTE"), self,
        PsychopatzDebugWindow.onExecute)
    self.executeBtn:initialise()
    self:addChild(self.executeBtn)
    y = y + 30

    self.debugHubBtn = ISButton:new(10, y, 230, 25,
        tr("UI_PsychopatzDebug_OpenHub", "OPEN DEBUG HUB"), self,
        PsychopatzDebugWindow.onOpenDebugHub)
    self.debugHubBtn:initialise()
    self.debugHubBtn.backgroundColor = { r = 0.28, g = 0.18, b = 0.46, a = 1 }
    self:addChild(self.debugHubBtn)
    self:setHeight(y + 35)

    if UI and type(UI.AttachItemAutocomplete) == "function" then
        self.itemAutocomplete = UI.AttachItemAutocomplete(self, self.itemEntry, {
            x = 10,
            y = itemEntryY + 24,
            width = 230,
            maxRows = 6,
            rowHeight = 20,
            rowGap = 2,
            includeAllScripts = true,
            matchFullType = true,
            includeSlots = false,
            showFullType = true,
            fillMode = "fullType",
            clearToEmpty = true,
            onSelect = function()
                if self.chkSpawn then
                    if type(self.chkSpawn.setChecked) == "function" then
                        self.chkSpawn:setChecked(true)
                    elseif type(self.chkSpawn.setSelected) == "function" then
                        self.chkSpawn:setSelected(1, true)
                    end
                end
                self:syncResolvedItemPreview()
            end,
            onTextChange = function(raw)
                self:syncResolvedItemPreview(raw)
            end,
            onSuggestionsChanged = function(_, totalHeight)
                self:reflowBottomControls(totalHeight)
            end,
            onCommandEntered = function()
                self:onExecute()
            end,
        })
    end
    self:syncResolvedItemPreview()
end

function PsychopatzDebugWindow:render()
    PsychopatzWindow.render(self)
    if self.isCollapsed or not self._itemLabelY then return end
    local previewX = 62
    local maxW = 132
    local labelY = self._itemLabelY
    local font = UIFont and UIFont.Small or nil
    local item = self._resolvedItem
    if item and self._resolvedItemFullType then
        local textX = previewX
        if self._resolvedItemTex and type(self.drawTextureScaledAspect) == "function" then
            self:drawTextureScaledAspect(self._resolvedItemTex, previewX, labelY + 2, 14, 14, 1, 1, 1, 1)
            textX = previewX + 18
        end
        local name = tostring(item.label or self._resolvedItemFullType)
        local Layout = UI and UI.Layout
        local clipped = (Layout and type(Layout.Ellipsize) == "function")
            and Layout.Ellipsize(name, font, math.max(16, previewX + maxW - textX))
            or name
        if type(self.drawText) == "function" then
            self:drawText(clipped, textX, labelY + 2, 0.52, 0.90, 0.62, 1, font)
        end
    elseif self._resolvedRaw and self._resolvedRaw ~= "" and type(self.drawText) == "function" then
        self:drawText(tr("UI_PsychopatzDebug_ItemNotFound", "No match"),
            previewX, labelY + 2, 0.94, 0.68, 0.30, 0.9, font)
    end
end

function PsychopatzDebugWindow:onExecute()
    local player = getPlayer()
    if player then
        local debugAccess = debugAccessState(self)
        applyDebugAccess(debugAccess, player)
        local rawItem = self.itemEntry and self.itemEntry:getText() or ""
        local resolvedItemID = self:resolveSpawnItemID(rawItem)
        if resolvedItemID ~= "" and resolvedItemID ~= rawItem
            and self.itemEntry and type(self.itemEntry.setText) == "function"
        then
            if self.itemAutocomplete then
                self.itemAutocomplete._suppressText = resolvedItemID
            end
            self.itemEntry:setText(resolvedItemID)
            self:syncResolvedItemPreview(resolvedItemID)
        end
        if self.itemAutocomplete and type(self.itemAutocomplete.clear) == "function" then
            self.itemAutocomplete:clear()
        end
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        transport.SendToAuthority(Core.COMMAND_MODULE, "GrantPowers", {
            itemID = resolvedItemID,
            quantity = tonumber(self.qtyEntry:getText()) or 1,
            doSpawn = self.chkSpawn:isSelected(1),
            doHeal = self.chkHeal:isSelected(1),
            doStats = self.chkStats:isSelected(1),
            doMoney = self.chkMoney:isSelected(1),
            qtyMoney = tonumber(self.qtyMoney:getText()) or 100,
            doWalkie = self.chkWalkie:isSelected(1),
            qtyWalkie = tonumber(self.qtyWalkie:getText()) or 1,
        }, player)
        _G.PsychopatzNightVisionActive = self.chkNight:isSelected(1)
        if HaloTextHelper then
            HaloTextHelper.addTextWithArrow(player,
                tr("UI_PsychopatzDebug_CommandSent", "COMMAND SENT"), true,
                HaloTextHelper.getColorGreen())
        end
    end
end

function PsychopatzDebugWindow:onOpenDebugHub()
    local player = getPlayer and getPlayer() or nil
    applyDebugAccess(debugAccessState(self), player)
    Core.DebugHub.Open()
end

return Core
