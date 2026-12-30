-- PsychopatzConversationMsgInput_Autocomplete: mod-agnostic autocomplete chip
-- wiring for PsychopatzConversationMsgInput (zero direct PNC/adopter globals).
-- Kahlua2-safe Lua 5.1; <= 185 LOC.

local MsgInput = PsychopatzConversationMsgInput
local Internal = MsgInput.Internal
local UI = Internal.UI
local okChip, AutocompleteChip = pcall(require, "PsychopatzCore/UI/Components/PsychopatzAutocompleteChip")
if not okChip or type(AutocompleteChip) ~= "table" then
    AutocompleteChip = UI and UI.AutocompleteChip or nil
end

local function autocompleteParticipantsFor(component)
    local owner = component and component.owner or nil
    if type(owner) ~= "table" then return nil end
    local ctx = type(owner.spec) == "table" and owner.spec.context or nil
    if type(ctx) == "table" and type(ctx.groupParticipants) == "table" and #ctx.groupParticipants > 0 then
        return ctx.groupParticipants
    end
    local group = owner.groupConversation
    if type(group) == "table" and type(group.members) == "table" and #group.members > 0 then
        local out = {}
        for i = 1, #group.members do
            local m = group.members[i]
            if type(m) == "table" and m.id ~= nil then
                out[#out + 1] = { id = m.id, name = m.name, firstName = m.firstName }
            end
        end
        if #out > 0 then return out end
    end
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if ac and type(ac.CollectParticipants) == "function" then
        return ac.CollectParticipants(owner)
    end
    return nil
end

local function extractSpokenUtterance(choice)
    if type(choice) ~= "table" or choice.enabled == false then return nil end
    if choice.isBackout == true or choice.isNavigation == true then return nil end
    local src = type(choice.source) == "table" and choice.source or nil
    local frame = src and type(src.semanticFrame) == "table" and src.semanticFrame or nil
    if frame then
        local kind = tostring(frame.kind or "")
        if kind == "semantic_back_click_frame" or kind == "semantic_navigation_frame" or kind == "semantic_group_frame" then
            return nil
        end
        local spoken = frame.utterance or frame.utteranceFallback or frame.textFallback
        return (type(spoken) == "string" and spoken ~= "") and spoken or nil
    end
    local explicit = choice.utterance or choice.spokenText
    return (type(explicit) == "string" and explicit ~= "") and explicit or nil
end

local function autocompleteSuggestionsFor(component)
    local owner = component and component.owner or nil
    if type(owner) ~= "table" then return nil end
    local sources = {
        owner.semanticSuggestionRows,
        owner.choicesPart and owner.choicesPart.choices,
        owner.session and owner.session.presentedChoices,
    }
    local out, seen = {}, {}
    for s = 1, #sources do
        local list = sources[s]
        if type(list) == "table" then
            for i = 1, #list do
                local spoken = extractSpokenUtterance(list[i])
                if spoken then
                    local key = string.lower(spoken)
                    if not seen[key] then seen[key] = true; out[#out + 1] = spoken end
                end
            end
        end
    end
    return #out > 0 and out or nil
end

local function formatAutocompleteChipTitle(item, rawInput)
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if ac and type(ac.FormatChipTitle) == "function" then
        return ac.FormatChipTitle(item, rawInput)
    end
    return type(item) == "table" and tostring(item.label or "") or ""
end

function MsgInput:applyAutocompleteSuggestion(item)
    if type(item) ~= "table" or not self.entry then return false end
    local replacement = tostring(item.replacement or "")
    if replacement == "" then return false end
    local curText = (self.entry.getInternalText and self.entry:getInternalText())
        or (self.entry.getText and self.entry:getText()) or ""
    if item.fullType then
        self.lastSelectedItemFullType = tostring(item.fullType)
    end
    if string.lower(tostring(curText):gsub("^%s+", ""):gsub("%s+$", ""))
        == string.lower(replacement:gsub("^%s+", ""):gsub("%s+$", ""))
    then
        self:clearAutocomplete()
        self:focusInput(false)
        return true
    end
    if self.entry.setText then self.entry:setText(replacement) end
    if self.entry.setCursorPos then self.entry:setCursorPos(#replacement) end
    self:focusInput(false)
    self:onTextChanged()
    return true
end

function MsgInput:clearAutocomplete()
    self._autocompleteItems = {}
    local prev = tonumber(self._visibleAutocompleteCount) or 0
    self._visibleAutocompleteCount = 0
    for i = 1, #(self.autocompleteButtons or {}) do
        local btn = self.autocompleteButtons[i]
        if btn then btn:setVisible(false); btn:setEnable(false) end
    end
    if prev > 0 and type(self.onPartResize) == "function" then self:onPartResize() end
    return prev > 0
end

function MsgInput:refreshAutocomplete()
    if self.options and self.options.enableAutocomplete == false then
        return self:clearAutocomplete()
    end
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if not ac or type(ac.Suggest) ~= "function" or not self.entry then return false end
    local raw = (self.entry.getInternalText and self.entry:getInternalText())
        or (self.entry.getText and self.entry:getText()) or ""
    local owner = self.owner
    local spec = owner and owner.spec or nil
    local specCtx = spec and spec.context or nil
    -- External NLU autocomplete boundary: protect with pcall so suggestion errors
    -- can never interrupt typing or Enter/SEND submission.
    local okSuggest, items = pcall(ac.Suggest, raw, {
        limit = 6,
        groupParticipants = autocompleteParticipantsFor(self),
        activeSuggestions = autocompleteSuggestionsFor(self),
        context = specCtx,
        channel = (specCtx and specCtx.channel) or (spec and spec.channel) or nil,
        mode = (specCtx and (specCtx.channelMedium or specCtx.conversationMode or specCtx.mode))
            or (spec and (spec.mode or spec.medium)) or nil,
        capabilities = specCtx and specCtx.capabilities or nil,
        player = specCtx and specCtx.player or nil,
    })
    if not okSuggest or type(items) ~= "table" then
        return self:clearAutocomplete()
    end
    self._autocompleteItems = items
    self.autocompleteButtons = self.autocompleteButtons or {}
    local prevCount = tonumber(self._visibleAutocompleteCount) or 0
    local count = #items
    for i = 1, count do
        local item = items[i]
        local title = formatAutocompleteChipTitle(item, raw)
        local btn = self.autocompleteButtons[i]
        if not btn then
            btn = UI.CreateButton(self, {
                id = "autocomplete_" .. tostring(i), title = title, target = self,
                onclick = function()
                    local current = self._autocompleteItems and self._autocompleteItems[i]
                    if current then self:applyAutocompleteSuggestion(current) end
                end,
                variant = "quiet", width = 80, height = 20,
            })
            self.autocompleteButtons[i] = btn
        end
        if AutocompleteChip and type(AutocompleteChip.Configure) == "function" then
            AutocompleteChip.Configure(btn, item, title)
        else
            btn:setTitle(title)
            btn._fullAutocompleteTitle = title
            btn._autocompleteIconPad = 0
            local confPct = math.floor(((tonumber(item.confidence) or 0) * 100) + 0.5)
            local tag = item.action or item.intent or item.kind or ""
            btn.tooltip = confPct > 0
                and (tostring(item.replacement) .. " (" .. tostring(confPct) .. "% " .. tostring(tag) .. ")")
                or tostring(item.replacement)
        end
        btn:setVisible(true)
        btn:setEnable(true)
    end
    for i = count + 1, #self.autocompleteButtons do
        local btn = self.autocompleteButtons[i]
        if btn then
            if AutocompleteChip and type(AutocompleteChip.Clear) == "function" then
                AutocompleteChip.Clear(btn)
            end
            btn:setVisible(false); btn:setEnable(false)
        end
    end
    self._visibleAutocompleteCount = count
    if (count ~= prevCount or count > 0) and type(self.onPartResize) == "function" then
        self:onPartResize()
    end
    return count ~= prevCount
end

return Internal
