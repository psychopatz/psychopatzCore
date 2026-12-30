-- Reusable Icon-Bearing Autocomplete Chip Helper for PsychopatzCore UI.
-- Attaches a cached PsychopatzImageResolver item texture (vanilla OR MarketSense
-- auto-registered modded items) to any Core ISButton chip cleanly, with zero
-- per-frame texture lookups and proper layout padding so icons never overlap text.
-- Usable by PsychopatzConversationMsgInput, TradeWindow, RadioOS, ProjectHoomans,
-- and any third-party mod UI. Kahlua2-safe Lua 5.1; <= 130 LOC.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}

local UI = PsychopatzCore.UI
local Chip = UI.AutocompleteChip or {}
UI.AutocompleteChip = Chip

Chip.ICON_SIZE = 14
Chip.ICON_LEFT_PAD = 4
Chip.ICON_TEXT_GAP = 4
Chip.TOTAL_ICON_PAD = Chip.ICON_LEFT_PAD + Chip.ICON_SIZE + Chip.ICON_TEXT_GAP

local function resolveItemTexture(item)
    if type(item) ~= "table" then return nil end
    local resolver = UI.ImageResolver
    if not resolver then return nil end
    local ft = item.iconFullType or item.fullType
    if type(ft) == "string" and ft ~= "" and type(resolver.ResolveItemTexture) == "function" then
        local ok, tex = pcall(resolver.ResolveItemTexture, ft)
        if ok and tex then return tex end
    end
    if item.iconPath and type(resolver.Resolve) == "function" then
        local ok, tex = pcall(resolver.Resolve, item.iconPath)
        if ok and tex then return tex end
    end
    return nil
end

local function renderIconButton(self)
    local tex = self._autocompleteIconTex
    if not tex then
        if type(self._baseAutocompleteRender) == "function" then
            return self._baseAutocompleteRender(self)
        end
        return
    end
    local savedTitle = self.title
    self.title = ""
    if type(self._baseAutocompleteRender) == "function" then
        self._baseAutocompleteRender(self)
    end
    self.title = savedTitle

    local alpha = (self.textColor and tonumber(self.textColor.a)) or 1
    local iconSz = Chip.ICON_SIZE
    local iconY = math.floor(((self.height or 20) - iconSz) / 2)
    if type(self.drawTextureScaledAspect) == "function" then
        self:drawTextureScaledAspect(tex, Chip.ICON_LEFT_PAD, iconY, iconSz, iconSz, alpha, 1, 1, 1)
    elseif type(self.drawTextureScaled) == "function" then
        self:drawTextureScaled(tex, Chip.ICON_LEFT_PAD, iconY, iconSz, iconSz, alpha, 1, 1, 1)
    end

    local text = tostring(savedTitle or "")
    if text ~= "" and type(self.drawText) == "function" then
        local font = self.font or (UIFont and UIFont.Small)
        local tm = type(getTextManager) == "function" and getTextManager() or nil
        local textH = 14
        if tm and font and type(tm.MeasureStringY) == "function" then
            local okH, measured = pcall(tm.MeasureStringY, tm, font, text)
            if okH and tonumber(measured) and tonumber(measured) > 0 then textH = tonumber(measured) end
        end
        local textY = math.floor(((self.height or 20) - textH) / 2)
        local tc = self.textColor or { r = 0.9, g = 0.9, b = 0.9, a = 1 }
        self:drawText(text, Chip.TOTAL_ICON_PAD, textY, tc.r or 0.9, tc.g or 0.9, tc.b or 0.9, tc.a or alpha, font)
    end
end

function Chip.AttachIconSupport(button)
    if type(button) ~= "table" or button._autocompleteIconHooked == true then return button end
    button._baseAutocompleteRender = button.render
    button.render = renderIconButton
    button._autocompleteIconHooked = true
    return button
end

function Chip.BuildTooltip(item)
    if type(item) ~= "table" then return "" end
    local parts = { tostring(item.replacement or item.label or "") }
    local meta = {}
    if type(item.fullType) == "string" and item.fullType ~= "" then
        meta[#meta + 1] = item.fullType
    end
    if item.kind == "npc_inventory" then
        local price = tonumber(item.price)
        local qty = tonumber(item.qty)
        if price and price > 0 and qty and qty > 0 then
            meta[#meta + 1] = string.format("In Stock: $%d x%d", math.floor(price + 0.5), math.floor(qty))
        elseif price and price > 0 then
            meta[#meta + 1] = string.format("In Stock: $%d", math.floor(price + 0.5))
        else
            meta[#meta + 1] = "In Stock"
        end
    end
    if item.isModded == true and type(item.sourceModId) == "string" and item.sourceModId ~= "" then
        meta[#meta + 1] = "Mod: " .. item.sourceModId
    elseif type(item.category) == "string" and item.category ~= "" then
        meta[#meta + 1] = item.category
    end
    local confPct = math.floor(((tonumber(item.confidence) or 0) * 100) + 0.5)
    local tag = item.action or item.intent or item.kind or ""
    if confPct > 0 and tag ~= "" then
        meta[#meta + 1] = tostring(confPct) .. "% " .. tostring(tag)
    elseif tag ~= "" then
        meta[#meta + 1] = tostring(tag)
    end
    if #meta > 0 then
        parts[#parts + 1] = "(" .. table.concat(meta, " | ") .. ")"
    end
    return table.concat(parts, " ")
end

function Chip.Configure(button, item, displayTitle)
    if type(button) ~= "table" then return false end
    Chip.AttachIconSupport(button)
    local tex = resolveItemTexture(item)
    button._autocompleteIconTex = tex
    button._autocompleteIconFullType = type(item) == "table" and (item.iconFullType or item.fullType) or nil
    button._autocompleteIconPad = tex and Chip.TOTAL_ICON_PAD or 0
    local isStock = type(item) == "table" and item.kind == "npc_inventory"
    button._autocompleteInStock = isStock
    if type(button.textColor) == "table" then
        if isStock then
            if not button._autocompleteBaseTextColor then
                button._autocompleteBaseTextColor = {
                    r = button.textColor.r, g = button.textColor.g,
                    b = button.textColor.b, a = button.textColor.a,
                }
            end
            button.textColor = { r = 0.68, g = 0.96, b = 0.72, a = 1 }
        elseif button._autocompleteBaseTextColor then
            button.textColor = button._autocompleteBaseTextColor
        end
    end
    button._fullAutocompleteTitle = tostring(displayTitle or (type(item) == "table" and item.label) or "")
    if type(button.setTitle) == "function" then
        button:setTitle(button._fullAutocompleteTitle)
    else
        button.title = button._fullAutocompleteTitle
    end
    button.tooltip = Chip.BuildTooltip(item)
    return tex ~= nil
end

function Chip.Clear(button)
    if type(button) ~= "table" then return end
    button._autocompleteIconTex = nil
    button._autocompleteIconFullType = nil
    button._autocompleteIconPad = 0
    button._autocompleteInStock = false
    if button._autocompleteBaseTextColor then
        button.textColor = button._autocompleteBaseTextColor
    end
end

return Chip
