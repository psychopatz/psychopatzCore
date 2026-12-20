-- Contacts-provider page rendering for the Core Radio OS window.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Model = OS.Model or require
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSModel"
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function tr(key, fallback)
    return Text.Get(key, fallback)
end

local MAX_PROVIDER_PAGES = math.ceil(Model.MAX_CONTACTS
    / Model.MAX_PAGE_SIZE) + 1

function Window:ensureContacts(force)
    local revision = OS.GetRegistryRevision()
    if not force and self.contacts and self.contactsRevision == revision then
        return
    end
    local contacts = {}
    local seen = {}
    local selectedKey = self.selectedContact
        and Model.ContactKey(self.selectedContact) or nil
    local failed = false
    for _, provider in ipairs(OS.ListContactProviders(self.context)) do
        if #contacts >= Model.MAX_CONTACTS then break end
        local offset = 0
        for _ = 1, MAX_PROVIDER_PAGES do
            if #contacts >= Model.MAX_CONTACTS then break end
            local ok, page = OS.ListContacts(provider.id, self.context, {
                offset = offset, limit = Model.MAX_PAGE_SIZE, sort = "title",
            })
            if not ok or not page then
                failed = true
                break
            end
            local rows = page.contacts or {}
            for _, entry in ipairs(rows) do
                if #contacts >= Model.MAX_CONTACTS then break end
                local key = Model.ContactKey(entry)
                if not seen[key] then
                    seen[key] = true
                    contacts[#contacts + 1] = entry
                end
            end
            local nextOffset = tonumber(page.nextOffset)
            if #rows == 0 or not nextOffset or nextOffset <= offset then
                break
            end
            offset = math.floor(nextOffset)
        end
    end
    -- 1. Saved per-device memory slots (capacity depends on radio tier)
    local Signals = OS and OS.Signals
    local memSlots, memCap = {}, 6
    if Signals and type(Signals.ListMemorySlots) == "function" then
        memSlots, memCap = Signals.ListMemorySlots(self.context)
    end
    self._memoryUsed = #memSlots
    self._memoryCap = memCap

    local savedFreqs = {}
    for _, slot in ipairs(memSlots) do
        if #contacts >= Model.MAX_CONTACTS then break end
        local freq = math.floor(tonumber(slot.freqKhz) or 0)
        if freq > 0 then
            savedFreqs[freq] = true
            local id = "mem_" .. tostring(freq)
            local key = "device_memory:" .. id
            if not seen[key] then
                seen[key] = true
                local lbl = tostring(slot.label or "")
                if lbl == "" then lbl = string.format("%.1f MHz", freq / 1000) end
                contacts[#contacts + 1] = {
                    id = id,
                    providerID = "device_memory",
                    title = string.format("[M] %.1f %s", freq / 1000, lbl),
                    presetName = lbl,
                    freqKhz = freq,
                    isMemory = true,
                    isPreset = true,
                    status = "memory",
                    actions = {},
                }
            end
        end
    end

    -- 2. Saved vanilla DevicePresets (cleanly formatted; never bare "104.0" or "Unknown")
    local currentFreq = 0
    if self.readRadioTelemetry then
        local info = self:readRadioTelemetry()
        currentFreq = math.floor(tonumber(info and info.freq) or 0)
        if info and info.data and not self._customPresetsEnsured
            and PsychopatzCore.CustomRadio
            and type(PsychopatzCore.CustomRadio.EnsureDevicePresets) == "function"
        then
            self._customPresetsEnsured = true
            pcall(PsychopatzCore.CustomRadio.EnsureDevicePresets, info.data)
            info = self:readRadioTelemetry()
        end
        for _, preset in ipairs((info and info.presets) or {}) do
            if #contacts >= Model.MAX_CONTACTS then break end
            local freq = math.floor(tonumber(preset.freq) or 0)
            if freq > 0 and not savedFreqs[freq] then
                local id = "preset_" .. tostring(freq)
                local key = "device_preset:" .. id
                if not seen[key] then
                    seen[key] = true
                    local rawName = tostring(preset.name or "")
                    local cleanName = (rawName ~= "" and string.lower(rawName) ~= "unknown")
                        and rawName or "MHz"
                    local label = cleanName == "MHz"
                        and string.format("[CH] %.1f MHz", freq / 1000)
                        or string.format("[CH] %.1f %s", freq / 1000, cleanName)
                    contacts[#contacts + 1] = {
                        id = id,
                        providerID = "device_preset",
                        title = label,
                        presetName = cleanName ~= "MHz" and cleanName or "",
                        freqKhz = freq,
                        isPreset = true,
                        status = "preset",
                        actions = {},
                    }
                end
            end
        end
    end
    -- Keep clear separation: 1) Device Memory [M], 2) Contacts, 3) Vanilla Presets [CH]
    local sorter = (PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort) or table.sort
    sorter(contacts, function(left, right)
        local rank = function(e)
            if e.isMemory then return 1 end
            if not e.isPreset then return 2 end
            return 3
        end
        local rl, rr = rank(left), rank(right)
        if rl ~= rr then return rl < rr end
        local tl = string.lower(tostring(left.title or ""))
        local trTitle = string.lower(tostring(right.title or ""))
        if tl == trTitle then
            return Model.ContactKey(left) < Model.ContactKey(right)
        end
        return tl < trTitle
    end)
    self.contacts = contacts
    self.contactsRevision = revision
    self.contactStatus = failed
        and tr("UI_PsychopatzCore_Radio_ContactError", "CONTACT ERROR")
        or (#contacts == 0
            and tr("UI_PsychopatzCore_Radio_NoContacts", "NO CONTACTS")
            or nil)
    local selectedIndex
    if selectedKey then
        for index, entry in ipairs(contacts) do
            if Model.ContactKey(entry) == selectedKey then
                selectedIndex = index
                break
            end
        end
    end
    self.contactIndex = selectedIndex or clamp(self.contactIndex, 1,
        math.max(1, #contacts))
    self.selectedContact = selectedIndex and contacts[selectedIndex] or nil
end

function Window:drawContacts()
    self:ensureContacts(false)
    local color = self:screenColors()
    local title = string.format("SAVED %d/%d",
        tonumber(self._memoryUsed) or 0,
        tonumber(self._memoryCap) or 6)
    local header = self:drawScreenHeader(title, self.contactStatus or self:statusLine())
    if #self.contacts == 0 then
        self:drawTextClipped(
            tr("UI_PsychopatzCore_Radio_NoContacts", "NO CONTACTS"),
            header.metrics.x, header.contentY, header.metrics.width, color)
        return
    end
    self.contactIndex = clamp(self.contactIndex, 1, #self.contacts)
    local layout = self:screenListLayout(#self.contacts, 2,
        self.contactIndex, header)
    local first = layout.first
    for row = 0, layout.visible - 1 do
        local entry = self.contacts[first + row]
        local rect = self:screenRowRect(layout, row)
        if not entry or not rect then break end
        local selected = first + row == self.contactIndex
        self:drawListRow(rect, entry.title, "icon_radio_call",
            selected, layout.metrics)
    end
end

function Window:contactRowAt(x, y)
    self:ensureContacts(false)
    if #self.contacts == 0 then return nil end
    self.contactIndex = clamp(self.contactIndex, 1, #self.contacts)
    local header = self:headerLayout(self.contactStatus or self:statusLine())
    local layout = self:screenListLayout(#self.contacts, 2,
        self.contactIndex, header)
    for offset = 0, layout.visible - 1 do
        local rect = self:screenRowRect(layout, offset)
        if self:isInside(rect, x, y) then
            return { kind = "contact", index = layout.first + offset }
        end
    end
    return nil
end

require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_ContactDetail"

return Window
