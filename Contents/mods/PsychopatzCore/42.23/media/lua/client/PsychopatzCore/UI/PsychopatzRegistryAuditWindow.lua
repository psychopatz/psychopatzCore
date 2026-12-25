-- Live Debug Hub inspector for PsychopatzCore.Registry (PC_Registry) and
-- boundary fault statuses (PC_Util.GetAllBoundaryStatuses).
-- Loaded lazily when opened from PsychopatzDebugHub.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local UI = PsychopatzCore and PsychopatzCore.UI or nil
local Theme = UI and UI.Theme or nil
local Layout = UI and UI.Layout or nil
local Translation = PsychopatzCore and PsychopatzCore.Translation or nil

local function tr(key, fallback)
    return Translation and Translation.GetKey
        and Translation.GetKey(key, fallback)
        or fallback or key
end

local function compareRowByStatusThenName(a, b)
    if a.severity ~= b.severity then return a.severity > b.severity end
    return tostring(a.name or "") < tostring(b.name or "")
end

local function buildSnapshot(filterText)
    local query = string.lower(tostring(filterText or ""))
    local auditMap = PC_Registry.AuditAll()
    local boundaries = PC_Util.GetAllBoundaryStatuses()
    local degradedByReg = {}
    local totalDegraded = 0
    for bId, rec in pairs(boundaries) do
        if type(rec) == "table" and rec.status == "DEGRADED" then
            totalDegraded = totalDegraded + 1
            local regName = string.match(tostring(bId), "^registry:([^:]+):")
            if regName then
                local list = degradedByReg[regName] or {}
                list[#list + 1] = rec
                degradedByReg[regName] = list
            end
        end
    end

    local rows = {}
    local totalEntries = 0
    local totalRejected = 0
    local totalPending = 0
    local names = PC_Util.sortedKeys(auditMap, nil, PC_Util.compareStringAsc)
    for i = 1, #names do
        local name = names[i]
        local audit = auditMap[name]
        local rejectedCount = type(audit.rejected) == "table" and #audit.rejected or 0
        local replacedCount = type(audit.replaced) == "table" and #audit.replaced or 0
        local pendingCount = 0
        for _, c in pairs(audit.pendingExtensions or {}) do
            pendingCount = pendingCount + (tonumber(c) or 0)
        end
        local degradedList = degradedByReg[name] or {}
        local owners = PC_Util.sortedKeys(audit.owners or {}, nil, PC_Util.compareStringAsc)
        totalEntries = totalEntries + (tonumber(audit.count) or 0)
        totalRejected = totalRejected + rejectedCount
        totalPending = totalPending + pendingCount

        local severity = 0
        local status = "OK"
        if #degradedList > 0 then
            severity = 2
            status = "DEGRADED"
        elseif rejectedCount > 0 or pendingCount > 0 then
            severity = 1
            status = "WARN"
        end

        local matches = (query == "")
            or (string.find(string.lower(name), query, 1, true) ~= nil)
        if not matches then
            for oi = 1, #owners do
                if string.find(string.lower(owners[oi]), query, 1, true) ~= nil then
                    matches = true
                    break
                end
            end
        end
        if matches then
            rows[#rows + 1] = {
                name = name,
                count = tonumber(audit.count) or 0,
                owners = owners,
                ownerCounts = audit.owners or {},
                pendingExtensions = audit.pendingExtensions or {},
                pendingCount = pendingCount,
                rejected = audit.rejected or {},
                rejectedCount = rejectedCount,
                replaced = audit.replaced or {},
                replacedCount = replacedCount,
                degraded = degradedList,
                degradedCount = #degradedList,
                severity = severity,
                status = status,
            }
        end
    end
    PC_Util.sort(rows, compareRowByStatusThenName)
    return {
        rows = rows,
        registryCount = #names,
        totalEntries = totalEntries,
        totalRejected = totalRejected,
        totalPending = totalPending,
        totalDegraded = totalDegraded,
    }
end

local function buildDetailLines(row)
    local lines = {}
    if type(row) ~= "table" then return lines end
    lines[#lines + 1] = { kind = "header", text = row.name .. " (" .. tostring(row.count) .. ")" }
    if #row.owners > 0 then
        lines[#lines + 1] = { kind = "section", text = tr("UI_PsychopatzRegistryAudit_Owners", "Owners:") }
        for i = 1, #row.owners do
            local owner = row.owners[i]
            lines[#lines + 1] = { kind = "info", text = "  " .. owner .. " (" .. tostring(row.ownerCounts[owner] or 0) .. ")" }
        end
    end
    if row.degradedCount > 0 then
        lines[#lines + 1] = { kind = "section", text = tr("UI_PsychopatzRegistryAudit_Degraded", "Degraded Callbacks:") }
        for i = 1, #row.degraded do
            local rec = row.degraded[i]
            lines[#lines + 1] = {
                kind = "danger",
                text = "  " .. tostring(rec.id) .. " x" .. tostring(rec.errorCount) .. " - " .. tostring(rec.lastError),
            }
        end
    end
    if row.rejectedCount > 0 then
        lines[#lines + 1] = { kind = "section", text = tr("UI_PsychopatzRegistryAudit_Rejected", "Rejected Registrations:") }
        for i = 1, #row.rejected do
            local rec = row.rejected[i]
            lines[#lines + 1] = {
                kind = "warning",
                text = "  id=" .. tostring(rec.id) .. " owner=" .. tostring(rec.owner) .. " reason=" .. tostring(rec.reason),
            }
        end
    end
    if row.pendingCount > 0 then
        lines[#lines + 1] = { kind = "section", text = tr("UI_PsychopatzRegistryAudit_Pending", "Pending Extensions:") }
        local pKeys = PC_Util.sortedKeys(row.pendingExtensions, nil, PC_Util.compareStringAsc)
        for i = 1, #pKeys do
            local k = pKeys[i]
            lines[#lines + 1] = { kind = "warning", text = "  " .. k .. " (" .. tostring(row.pendingExtensions[k]) .. " queued)" }
        end
    end
    if row.replacedCount > 0 then
        lines[#lines + 1] = { kind = "section", text = tr("UI_PsychopatzRegistryAudit_Replaced", "Overridden Entries:") }
        for i = 1, #row.replaced do
            local rec = row.replaced[i]
            lines[#lines + 1] = {
                kind = "muted",
                text = "  " .. tostring(rec.id) .. ": " .. tostring(rec.previousOwner) .. " -> " .. tostring(rec.newOwner),
            }
        end
    end
    return lines
end

local Module = {}
Module.BuildSnapshot = buildSnapshot
Module.BuildDetailLines = buildDetailLines

if PsychopatzWindow and UI then
    PsychopatzRegistryAuditWindow = PsychopatzWindow:derive("PsychopatzRegistryAuditWindow")
    PsychopatzRegistryAuditWindow.BuildSnapshot = buildSnapshot
    PsychopatzRegistryAuditWindow.BuildDetailLines = buildDetailLines

    local function drawRegistryRow(list, y, entry, alternate)
        local row = entry.item or {}
        UI.DrawListSelection(list, y, list.itemheight, list.selected == entry.index, alternate)
        local text = Theme.colors.text
        local muted = Theme.colors.textMuted
        local badgeColor = row.status == "DEGRADED" and "danger"
            or row.status == "WARN" and "warning" or "success"
        list:drawText(Layout.Ellipsize(row.name or "", UIFont.Small, math.max(80, list:getWidth() - 130)),
            10, y + 4, text.r, text.g, text.b, text.a, UIFont.Small)
        list:drawText(tostring(row.count or 0) .. " | " .. table.concat(row.owners or {}, ", "),
            10, y + 20, muted.r, muted.g, muted.b, muted.a, UIFont.Small)
        UI.DrawBadge(list, row.status or "OK", list:getWidth() - 10, y + 6, badgeColor)
        return y + list.itemheight
    end

    local function drawDetailRow(list, y, entry)
        local item = entry.item or {}
        local col = Theme.colors.text
        if item.kind == "danger" then col = Theme.colors.danger or col
        elseif item.kind == "warning" then col = Theme.colors.warning or col
        elseif item.kind == "muted" then col = Theme.colors.textMuted or col end
        list:drawText(Layout.Ellipsize(item.text or "", UIFont.Small, math.max(80, list:getWidth() - 16)),
            8, y + 3, col.r, col.g, col.b, col.a, UIFont.Small)
        return y + list.itemheight
    end

    function PsychopatzRegistryAuditWindow:initialise()
        PsychopatzWindow.initialise(self)
    end

    function PsychopatzRegistryAuditWindow:createChildren()
        PsychopatzWindow.createChildren(self)
        self.search = UI.CreateSearchEntry(self, {
            width = 120, height = 28, clearButton = true,
            onTextChange = function() self:rebuildView() end,
        })
        self.refreshButton = UI.CreateButton(self, {
            id = "refresh",
            title = tr("UI_PsychopatzRegistryAudit_Refresh", "Refresh"),
            target = self,
            onclick = PsychopatzRegistryAuditWindow.onRefresh,
            variant = "quiet",
        })
        self.regList = UI.CreateListBox(self, {
            itemheight = 38,
            doDrawItem = drawRegistryRow,
            onmousedown = function(_, item) self:selectRow(item) end,
        })
        self.detailList = UI.CreateListBox(self, {
            itemheight = 22,
            doDrawItem = drawDetailRow,
        })
        self:onResponsiveLayout()
        self:rebuildView()
    end

    function PsychopatzRegistryAuditWindow:onRefresh()
        self:rebuildView()
    end

    function PsychopatzRegistryAuditWindow:selectRow(row)
        self.selectedName = row and row.name or nil
        self.detailList:clear()
        for _, line in ipairs(buildDetailLines(row)) do
            self.detailList:addItem(line.text, line)
        end
    end

    function PsychopatzRegistryAuditWindow:rebuildView()
        local query = self.search and self.search.getText and self.search:getText() or ""
        local snap = buildSnapshot(query)
        self.snapshot = snap
        self.regList:clear()
        local chosen = nil
        for i = 1, #snap.rows do
            local row = snap.rows[i]
            self.regList:addItem(row.name, row)
            if row.name == self.selectedName then chosen = row end
        end
        self:selectRow(chosen or snap.rows[1])
    end

    function PsychopatzRegistryAuditWindow:onResponsiveLayout()
        local content = self:getContentRect()
        local pad = 10
        local topY = content.y + pad
        local btnW = 92
        local searchW = math.max(120, content.w - pad * 3 - btnW)
        Layout.SetBounds(self.search, content.x + pad, topY, searchW, 28)
        Layout.SetBounds(self.refreshButton, content.x + pad * 2 + searchW, topY, btnW, 28)
        local listY = topY + 38
        local listH = math.max(100, content.h - (listY - content.y) - pad)
        local leftW = math.floor((content.w - pad * 3) * 0.46)
        local rightW = math.max(120, content.w - pad * 3 - leftW)
        Layout.SetBounds(self.regList, content.x + pad, listY, leftW, listH)
        Layout.SetBounds(self.detailList, content.x + pad * 2 + leftW, listY, rightW, listH)
    end

    function PsychopatzRegistryAuditWindow:close()
        self:setVisible(false)
        self:removeFromUIManager()
        PsychopatzRegistryAuditWindow.instance = nil
    end

    function PsychopatzRegistryAuditWindow.Open()
        if PsychopatzRegistryAuditWindow.instance then
            local w = PsychopatzRegistryAuditWindow.instance
            w:setVisible(true)
            w:bringToTop()
            w:rebuildView()
            return w
        end
        local w = UI.NewWindow(PsychopatzRegistryAuditWindow, {
            title = tr("UI_PsychopatzRegistryAudit_Title", "Registries & Addons Audit"),
            persistenceKey = "PsychopatzCore.RegistryAudit",
            resizable = true,
            responsiveSpec = {
                width = 960, height = 620,
                minWidth = 640, minHeight = 420,
                maxWidth = 1360, maxHeight = 880,
            },
        })
        w:initialise()
        w:instantiate()
        w:addToUIManager()
        PsychopatzRegistryAuditWindow.instance = w
        return w
    end

    return PsychopatzRegistryAuditWindow
end

return Module
