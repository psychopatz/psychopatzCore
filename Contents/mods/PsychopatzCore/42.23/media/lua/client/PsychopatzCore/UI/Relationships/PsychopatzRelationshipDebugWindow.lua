-- Unified Core Relationship Inspector window (works in DT_STANDALONE and
-- ProjectHoomans-expanded games). Registered in PsychopatzCore.DebugHub.
-- Supports pluggable sections, actions, and an optional graph slot so PH can
-- attach its 2D scatter plot & Conduct controls without duplicating windows.
-- Event-driven refresh (zero polling); Kahlua2-safe; zero bare table.sort.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RelationshipDebugUI = PsychopatzCore.RelationshipDebugUI or {}

local RUI = PsychopatzCore.RelationshipDebugUI
local Util = require "PsychopatzCore/Collections/PC_Util"

RUI._sections = RUI._sections or {}
RUI._actions = RUI._actions or {}
RUI._graphSlotFactory = RUI._graphSlotFactory or nil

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

local function debugClient()
    return (PsychopatzCore and PsychopatzCore.ActorDebugClient)
        or require "PsychopatzCore/Actors/PsychopatzActorDebugClient"
end

function RUI.RegisterSection(id, label, order, rowBuilderFn)
    if type(id) ~= "string" or id == "" or type(rowBuilderFn) ~= "function" then return false end
    RUI._sections[id] = { id = id, label = tostring(label or id), order = tonumber(order) or 100, build = rowBuilderFn }
    return true
end

function RUI.RegisterAction(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or type(def.action) ~= "function" then return false end
    RUI._actions[def.id] = def
    return true
end

function RUI.RegisterGraphSlot(factoryFn)
    RUI._graphSlotFactory = type(factoryFn) == "function" and factoryFn or nil
    return true
end

function RUI.BuildRows(snapshot)
    local rows = {}
    if type(snapshot) ~= "table" then
        rows[#rows + 1] = { label = "Status", value = "Select an actor to inspect" }
        return rows
    end
    if snapshot.authorized == false then
        rows[#rows + 1] = { label = "Access", value = "Debug/Admin required" }
        return rows
    end
    local rel = type(snapshot.relationship) == "table" and snapshot.relationship or {}
    rows[#rows + 1] = { label = "Actor", value = tostring(snapshot.actorName or snapshot.actorID or "-") }
    rows[#rows + 1] = { label = "Actor ID", value = tostring(snapshot.actorID or "-") }
    rows[#rows + 1] = { label = "Target", value = tostring(snapshot.targetKey or "player:local") }
    rows[#rows + 1] = { label = "State", value = tostring(rel.state or "neutral") }
    rows[#rows + 1] = { label = "Approval", value = string.format("%+.1f", tonumber(rel.approval) or 0) }
    rows[#rows + 1] = { label = "Respect", value = string.format("%+.1f", tonumber(rel.respect) or 0) }
    rows[#rows + 1] = { label = "Familiarity", value = string.format("%+.1f", tonumber(rel.familiarity) or 0) }
    rows[#rows + 1] = { label = "Hostility Count", value = tostring(tonumber(rel.hostilityCount) or 0) }
    rows[#rows + 1] = { label = "Morale", value = string.format("%+.1f", tonumber(snapshot.morale) or 0) }
    rows[#rows + 1] = { label = "Recent Events", value = tostring(tonumber(snapshot.recentEventCount) or 0) }

    if type(snapshot.personality) == "table" then
        rows[#rows + 1] = { label = "Personality", value = "---" }
        local keys = {}
        for k in pairs(snapshot.personality) do keys[#keys + 1] = tostring(k) end
        if Util and type(Util.sort) == "function" then Util.sort(keys) end
        for i = 1, #keys do
            rows[#rows + 1] = { label = "  " .. keys[i], value = tostring(snapshot.personality[keys[i]]) }
        end
    end
    if type(snapshot.providerRows) == "table" then
        for i = 1, #snapshot.providerRows do
            local r = snapshot.providerRows[i]
            if type(r) == "table" then
                rows[#rows + 1] = { label = tostring(r.label or ""), value = tostring(r.value or "") }
            end
        end
    end

    local sections = {}
    for _, sec in pairs(RUI._sections) do sections[#sections + 1] = sec end
    sortByOrder(sections)
    for i = 1, #sections do
        local ok, extra = pcall(sections[i].build, snapshot)
        if ok and type(extra) == "table" and #extra > 0 then
            rows[#rows + 1] = { label = sections[i].label, value = "---" }
            for j = 1, #extra do
                local r = extra[j]
                if type(r) == "table" then
                    rows[#rows + 1] = { label = tostring(r.label or ""), value = tostring(r.value or "") }
                end
            end
        end
    end
    return rows
end

local function ensureWindowClass()
    if RUI._WindowClass then return RUI._WindowClass end
    local okUI, UI = pcall(require, "PsychopatzCore/UI/PsychopatzUI")
    UI = (okUI and UI) or (PsychopatzCore and PsychopatzCore.UI) or nil
    if not UI or not UI.Window then return nil end

    local Window = UI.Window:derive("ISPCRelationshipDebugWindow")
    function Window:createChildren()
        UI.Window.createChildren(self)
        local client = debugClient()
        self.buttons = {}
        local addBtn = function(id, title, fn, variant)
            local b = UI.CreateButton(self, {
                id = id, title = title, target = self, onclick = fn, variant = variant or "quiet",
            })
            self.buttons[#self.buttons + 1] = b
            return b
        end
        addBtn("refresh", "Refresh", function(w) client.RequestRoster(); if w.selectedActorID then client.RequestRelationship(w.selectedActorID) end end)
        addBtn("view_char", "View Character", function(w)
            local cw = PsychopatzCore.CharacterWindow or require "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow"
            if cw and w.selectedActorID then cw.Open(w.selectedActorID, "Interactions") end
        end)
        addBtn("app_plus", "App +10", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "apply_delta", { approvalDelta = 10 }) end end, "success")
        addBtn("app_minus", "App -10", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "apply_delta", { approvalDelta = -10 }) end end, "danger")
        addBtn("res_plus", "Res +10", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "apply_delta", { respectDelta = 10 }) end end, "success")
        addBtn("res_minus", "Res -10", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "apply_delta", { respectDelta = -10 }) end end, "danger")
        addBtn("act_insult", "Test Insult", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "fire_social_act", { actID = "INSULT" }) end end, "danger")
        addBtn("act_apologize", "Test Apologize", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "fire_social_act", { actID = "APOLOGIZE" }) end end, "success")
        addBtn("act_compliment", "Test Compliment", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "fire_social_act", { actID = "COMPLIMENT" }) end end)
        addBtn("reset", "Reset Edge", function(w) if w.selectedActorID then client.MutateRelationship(w.selectedActorID, "reset_edge", {}) end end, "quiet")

        local extras = {}
        for _, def in pairs(RUI._actions) do extras[#extras + 1] = def end
        sortByOrder(extras)
        for i = 1, #extras do
            local def = extras[i]
            addBtn(def.id, def.title or def.id, function(w) def.action(w.selectedActorID, w) end, def.variant)
        end

        self.rosterList = UI.CreateList(self, {
            itemHeight = 36,
            doDrawItem = function(list, y, entry, alt)
                UI.DrawListSelection(list, y, list.itemheight, list.selected == entry.index, alt)
                local item = entry.item
                list:drawText(tostring(item.name or item.id), 8, y + 4, 0.92, 0.94, 0.96, 1, UIFont.Small)
                list:drawText(string.format("%s | app %+.0f | host %d",
                    tostring(item.state or "neutral"), tonumber(item.approval) or 0, tonumber(item.hostilityCount) or 0),
                    8, y + 18, 0.65, 0.72, 0.78, 1, UIFont.Small)
                return y + list.itemheight
            end,
        })
        self.detailList = UI.CreateKeyValueList(self, { itemHeight = 24, labelWidth = 150 })
        if RUI._graphSlotFactory then
            local ok, graph = pcall(RUI._graphSlotFactory, self)
            if ok and graph then
                self.graphPanel = graph
                self:addChild(graph)
            end
        end
        self:onResponsiveLayout()
        self:refreshRoster()
        client.RequestRoster()
    end
    function Window:onResponsiveLayout()
        local rect = self:getContentRect({ top = 28, bottom = 12 })
        local flow = UI.Layout.Flow(self.buttons or {}, { x = rect.x, y = rect.y, width = rect.width }, { scale = self.uiScale, minWidth = 74 })
        local top = flow.bottom + 8
        local h = math.max(120, rect.y + rect.height - top)
        local leftW = math.max(210, math.floor(rect.width * 0.30))
        UI.Layout.SetBounds(self.rosterList, rect.x, top, leftW, h)
        local rightX = rect.x + leftW + 8
        local rightW = math.max(200, rect.width - leftW - 8)
        if self.graphPanel then
            local gW = math.floor(rightW * 0.45)
            UI.Layout.SetBounds(self.graphPanel, rightX, top, gW, h)
            UI.Layout.SetBounds(self.detailList, rightX + gW + 8, top, math.max(160, rightW - gW - 8), h)
        else
            UI.Layout.SetBounds(self.detailList, rightX, top, rightW, h)
        end
    end
    function Window:refreshRoster()
        if not self.rosterList then return end
        local rows = debugClient().GetRoster()
        self.rosterList:clear()
        for i = 1, #rows do
            local r = rows[i]
            self.rosterList:addItem(r.name or r.id, r)
            if self.selectedActorID and tostring(r.id) == tostring(self.selectedActorID) then
                self.rosterList.selected = i
            end
        end
        if #rows > 0 and (tonumber(self.rosterList.selected) or 0) < 1 then
            self.rosterList.selected = 1
            self.selectedActorID = rows[1].id
        end
        self:refreshDetails()
    end
    function Window:refreshDetails()
        if not self.detailList then return end
        local snap = self.selectedActorID and debugClient().GetRelationship(self.selectedActorID) or nil
        local rows = RUI.BuildRows(snap)
        self.detailList:clear()
        for i = 1, #rows do
            self.detailList:addItem(rows[i].label, rows[i])
        end
    end
    function Window:prerender()
        local entry = self.rosterList and self.rosterList:getItem() or nil
        local id = entry and entry.item and entry.item.id or nil
        if id and tostring(id) ~= tostring(self.selectedActorID or "") then
            self.selectedActorID = tostring(id)
            debugClient().RequestRelationship(self.selectedActorID)
            self:refreshDetails()
        end
        UI.Window.prerender(self)
    end
    function Window:close()
        if self._unsubDebug then self._unsubDebug(); self._unsubDebug = nil end
        if self._unsubSocial then self._unsubSocial(); self._unsubSocial = nil end
        RUI.instance = nil
        UI.Window.close(self)
    end
    function Window:new(x, y, w, h, opts)
        local o = UI.Window.new(self, x, y, w, h, opts or {})
        o.resizable = true
        return o
    end
    RUI._WindowClass = Window
    return Window
end

function RUI.Open(actorID)
    local client = debugClient()
    if not client.CanUseDebug() then return nil, "not_authorized" end
    local Window = ensureWindowClass()
    if not Window then return nil, "ui_unavailable" end
    if not RUI.instance then
        local UI = PsychopatzCore.UI
        local bounds = UI.Layout.ResolveWindow({ width = 920, height = 560, minWidth = 680, minHeight = 420, anchor = "center" })
        local win = Window:new(bounds.x, bounds.y, bounds.width, bounds.height, {
            title = "Actor Relationship Inspector",
            persistenceKey = "PsychopatzCore:RelationshipDebug",
            resizable = true,
        })
        win.selectedActorID = actorID and tostring(actorID) or nil
        win:initialise()
        win:instantiate()
        win:addToUIManager()
        win._unsubDebug = client.Subscribe(function(kind)
            if not RUI.instance then return end
            if kind == "roster" then RUI.instance:refreshRoster()
            else RUI.instance:refreshDetails() end
        end)
        local socialClient = PsychopatzCore.ActorSocialClient
        if socialClient and type(socialClient.Subscribe) == "function" then
            win._unsubSocial = socialClient.Subscribe(function()
                if RUI.instance and RUI.instance.selectedActorID then
                    client.RequestRelationship(RUI.instance.selectedActorID)
                end
            end)
        end
        RUI.instance = win
    end
    if actorID then
        RUI.instance.selectedActorID = tostring(actorID)
        client.RequestRelationship(tostring(actorID))
    end
    RUI.instance:setVisible(true)
    RUI.instance:bringToTop()
    return RUI.instance
end

function RUI.Toggle(actorID)
    if RUI.instance then RUI.instance:close(); return nil end
    return RUI.Open(actorID)
end

local Hub = PsychopatzCore and PsychopatzCore.DebugHub or nil
if Hub and type(Hub.RegisterTool) == "function" and not RUI._hubRegistered then
    RUI._hubRegistered = true
    Hub.RegisterTool({
        id = "core.relationships",
        source = "Psychopatz Core",
        order = 120,
        title = "Actor Relationship Inspector",
        description = "Inspect and test actor relationship points, hostility escalation, personality, and social acts.",
        available = function() return debugClient().CanUseDebug() end,
        action = function() RUI.Toggle() end,
    })
end

return RUI
