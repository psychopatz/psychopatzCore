-- Unified Core Actor Monitor window (works in DT_STANDALONE and ProjectHoomans).
-- Displays all Core actors with filters, quick relationship/hostility stats,
-- View Character & Inspect Relationships actions, and pluggable domain actions
-- via ActorMonitorUI.RegisterAction(def).
-- Registered in PsychopatzCore.DebugHub. Kahlua2-safe; zero bare table.sort.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorMonitorUI = PsychopatzCore.ActorMonitorUI or {}

local MUI = PsychopatzCore.ActorMonitorUI
local Util = require "PsychopatzCore/Collections/PC_Util"

MUI.Filters = { "All", "Live", "Abstract", "Hostile" }
MUI._actions = MUI._actions or {}

local function debugClient()
    return (PsychopatzCore and PsychopatzCore.ActorDebugClient)
        or require "PsychopatzCore/Actors/PsychopatzActorDebugClient"
end

local function sortByOrder(list)
    local cmp = function(a, b)
        local oa, ob = tonumber(a.order) or 100, tonumber(b.order) or 100
        if oa ~= ob then return oa < ob end
        return tostring(a.id or "") < tostring(b.id or "")
    end
    if Util and type(Util.sort) == "function" then return Util.sort(list, cmp) end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and cmp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

function MUI.RegisterAction(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or type(def.action) ~= "function" then return false end
    MUI._actions[def.id] = def
    return true
end

function MUI.FilterRows(rows, filter)
    filter = tostring(filter or "All")
    if filter == "All" then return rows or {} end
    local out = {}
    for i = 1, #(rows or {}) do
        local r = rows[i]
        local state = string.lower(tostring(r.presenceState or "abstract"))
        if (filter == "Live" and state == "live")
            or (filter == "Abstract" and state ~= "live")
            or (filter == "Hostile" and (tonumber(r.approval) or 0) <= -10)
        then
            out[#out + 1] = r
        end
    end
    return out
end

local function ensureWindowClass()
    if MUI._WindowClass then return MUI._WindowClass end
    local okUI, UI = pcall(require, "PsychopatzCore/UI/PsychopatzUI")
    UI = (okUI and UI) or (PsychopatzCore and PsychopatzCore.UI) or nil
    if not UI or not UI.Window then return nil end

    local Window = UI.Window:derive("ISPCActorMonitorWindow")
    function Window:createChildren()
        UI.Window.createChildren(self)
        local client = debugClient()
        self.filter = "All"
        self.filterButtons = {}
        self.topControls = {}
        self.actionControls = {}

        for i = 1, #MUI.Filters do
            local fid = MUI.Filters[i]
            local btn = UI.CreateButton(self, {
                id = "filter_" .. fid,
                title = fid,
                target = self,
                variant = fid == self.filter and "selected" or "quiet",
                onclick = function(w)
                    w.filter = fid
                    for k, b in pairs(w.filterButtons) do
                        UI.SetButtonVariant(b, k == fid and "selected" or "quiet")
                    end
                    w:refreshList()
                end,
            })
            self.filterButtons[fid] = btn
            self.topControls[#self.topControls + 1] = btn
        end
        self.topControls[#self.topControls + 1] = UI.CreateButton(self, {
            id = "refresh", title = "Refresh", target = self, variant = "quiet",
            onclick = function() client.RequestRoster() end,
        })

        self.actionControls[#self.actionControls + 1] = UI.CreateButton(self, {
            id = "view_char", title = "View Character", target = self,
            onclick = function(w)
                local item = w:getSelected()
                if not item then return end
                local cw = PsychopatzCore.CharacterWindow or require "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow"
                if cw then cw.Open(item.id, "Info", { displayName = item.name, role = item.role, provider = item.provider, presenceState = item.presenceState }) end
            end,
        })
        self.actionControls[#self.actionControls + 1] = UI.CreateButton(self, {
            id = "relationships", title = "Relationships", target = self,
            onclick = function(w)
                local item = w:getSelected()
                local rui = PsychopatzCore.RelationshipDebugUI or require "PsychopatzCore/UI/Relationships/PsychopatzRelationshipDebugWindow"
                if rui then rui.Open(item and item.id or nil) end
            end,
        })
        local extras = {}
        for _, def in pairs(MUI._actions) do extras[#extras + 1] = def end
        sortByOrder(extras)
        for i = 1, #extras do
            local def = extras[i]
            self.actionControls[#self.actionControls + 1] = UI.CreateButton(self, {
                id = def.id, title = def.title or def.id, target = self, variant = def.variant or "quiet",
                onclick = function(w) def.action(w:getSelected(), w) end,
            })
        end

        self.list = UI.CreateList(self, {
            itemHeight = 46,
            doDrawItem = function(list, y, entry, alt)
                UI.DrawListSelection(list, y, list.itemheight, list.selected == entry.index, alt)
                local item = entry.item
                list:drawText(tostring(item.name or item.id), 10, y + 5, 0.92, 0.94, 0.96, 1, UIFont.Medium)
                local summary = string.format("%s | %s | %s | app %+.0f | res %+.0f | host %d",
                    tostring(item.presenceState or "abstract"),
                    tostring(item.role ~= "" and item.role or "-"),
                    tostring(item.provider ~= "" and item.provider or "-"),
                    tonumber(item.approval) or 0,
                    tonumber(item.respect) or 0,
                    tonumber(item.hostilityCount) or 0)
                list:drawText(summary, 10, y + 25, 0.65, 0.72, 0.78, 1, UIFont.Small)
                return y + list.itemheight
            end,
        })
        self:onResponsiveLayout()
        self:refreshList()
        client.RequestRoster()
    end
    function Window:getSelected()
        local entry = self.list and self.list:getItem() or nil
        return entry and entry.item or nil
    end
    function Window:onResponsiveLayout()
        local rect = self:getContentRect({ top = 28, bottom = 12 })
        local topFlow = UI.Layout.Flow(self.topControls, { x = rect.x, y = rect.y, width = rect.width }, { scale = self.uiScale, minWidth = 68 })
        local actFlow = UI.Layout.Flow(self.actionControls, { x = rect.x, y = topFlow.bottom + 6, width = rect.width }, { scale = self.uiScale, minWidth = 84 })
        local listTop = actFlow.bottom + 8
        UI.Layout.SetBounds(self.list, rect.x, listTop, rect.width, math.max(100, rect.y + rect.height - listTop))
    end
    function Window:refreshList()
        if not self.list then return end
        local rows = MUI.FilterRows(debugClient().GetRoster(), self.filter)
        self.list:clear()
        for i = 1, #rows do
            self.list:addItem(rows[i].name or rows[i].id, rows[i])
        end
    end
    function Window:close()
        if self._unsub then self._unsub(); self._unsub = nil end
        MUI.instance = nil
        UI.Window.close(self)
    end
    function Window:new(x, y, w, h, opts)
        local o = UI.Window.new(self, x, y, w, h, opts or {})
        o.resizable = true
        return o
    end
    MUI._WindowClass = Window
    return Window
end

function MUI.Open()
    local client = debugClient()
    if not client.CanUseDebug() then return nil, "not_authorized" end
    local Window = ensureWindowClass()
    if not Window then return nil, "ui_unavailable" end
    if not MUI.instance then
        local UI = PsychopatzCore.UI
        local bounds = UI.Layout.ResolveWindow({ width = 760, height = 520, minWidth = 560, minHeight = 360, anchor = "center" })
        local win = Window:new(bounds.x, bounds.y, bounds.width, bounds.height, {
            title = "Actor Runtime Monitor",
            persistenceKey = "PsychopatzCore:ActorMonitor",
            resizable = true,
        })
        win:initialise()
        win:instantiate()
        win:addToUIManager()
        win._unsub = client.Subscribe(function()
            if MUI.instance then MUI.instance:refreshList() end
        end)
        MUI.instance = win
    end
    MUI.instance:setVisible(true)
    MUI.instance:bringToTop()
    return MUI.instance
end

function MUI.Toggle()
    if MUI.instance then MUI.instance:close(); return nil end
    return MUI.Open()
end

local Hub = PsychopatzCore and PsychopatzCore.DebugHub or nil
if Hub and type(Hub.RegisterTool) == "function" and not MUI._hubRegistered then
    MUI._hubRegistered = true
    Hub.RegisterTool({
        id = "core.actorMonitor",
        source = "Psychopatz Core",
        order = 115,
        title = "Actor Runtime Monitor",
        description = "Inspect all Core actors, relationship points, hostility state, and open Character Window.",
        available = function() return debugClient().CanUseDebug() end,
        action = function() MUI.Toggle() end,
    })
end

return MUI
