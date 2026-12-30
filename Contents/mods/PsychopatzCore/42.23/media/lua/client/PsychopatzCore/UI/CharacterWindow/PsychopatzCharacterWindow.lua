-- Unified Core Character Window ("View Character") shell.
-- Works in BOTH standalone DynamicTrading (with PH-required disclaimer tabs)
-- and ProjectHoomans-expanded games (PH overrides tabs via RegisterTab).
-- Event-driven refresh (zero idle polling); Kahlua2-safe Lua 5.1; zero bare table.sort.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.CharacterWindow = PsychopatzCore.CharacterWindow or {}

local CW = PsychopatzCore.CharacterWindow
local Util = require "PsychopatzCore/Collections/PC_Util"

CW._tabs = CW._tabs or {}
CW._dataProviders = CW._dataProviders or {}
CW._actorHooks = CW._actorHooks or {}
CW._signatureProviders = CW._signatureProviders or {}

local function clamp(value, minimum, maximum)
    value = tonumber(value) or 0
    return (value < minimum and minimum) or (value > maximum and maximum) or value
end

local function resolveTabLabel(def)
    if type(def) ~= "table" then return "" end
    local key = def.labelKey
    if type(getText) == "function" and type(key) == "string" and key ~= "" then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= "" and value ~= key then return tostring(value) end
    end
    return tostring(def.label or def.id or "")
end

local function compareTabDefs(a, b)
    local oa, ob = tonumber(a.order) or 100, tonumber(b.order) or 100
    if oa ~= ob then return oa < ob end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function sortTabs(list)
    if Util and type(Util.sort) == "function" then return Util.sort(list, compareTabDefs) end
    for i = 2, #list do
        local item, j = list[i], i - 1
        while j >= 1 and compareTabDefs(item, list[j]) do list[j + 1] = list[j]; j = j - 1 end
        list[j + 1] = item
    end
    return list
end

function CW.RegisterTab(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or def.id == "" then return false, "invalid_tab_def" end
    def.order, def.label = tonumber(def.order) or 100, tostring(def.label or def.id)
    CW._tabs[def.id] = def
    if CW.instance and type(CW.instance.rebuildTabs) == "function" then CW.instance:rebuildTabs() end
    return true
end

function CW.UnregisterTab(id)
    id = tostring(id or "")
    if not CW._tabs[id] then return false end
    CW._tabs[id] = nil
    if CW.instance and type(CW.instance.rebuildTabs) == "function" then CW.instance:rebuildTabs() end
    return true
end

function CW.GetTab(id) return CW._tabs[tostring(id or "")] end

function CW.GetTabs()
    local out = {}
    for _, def in pairs(CW._tabs) do out[#out + 1] = def end
    return sortTabs(out)
end

local function registerHook(map, id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    map[id] = fn
    return true
end

function CW.RegisterDataProvider(id, fn) return registerHook(CW._dataProviders, id, fn) end
function CW.RegisterActorHook(id, fn) return registerHook(CW._actorHooks, id, fn) end
function CW.RegisterSignatureProvider(id, fn) return registerHook(CW._signatureProviders, id, fn) end

function CW.BuildContext(actorID, seed)
    local ctx = {}
    if type(seed) == "table" then
        for k, v in pairs(seed) do ctx[k] = v end
    end
    ctx.actorID = tostring(actorID or ctx.actorID or "")
    for _, fn in pairs(CW._dataProviders) do
        local ok, patch = pcall(fn, ctx.actorID, ctx)
        if ok and type(patch) == "table" then
            for k, v in pairs(patch) do
                if ctx[k] == nil then ctx[k] = v end
            end
        end
    end
    return ctx
end

require "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow_CoreTabs"
if type(CW.RegisterCoreTabs) == "function" then CW.RegisterCoreTabs() end

local function computeWindowSignature(actorID, context)
    local parts = { tostring(actorID or "") }
    for id, fn in pairs(CW._signatureProviders) do
        local ok, sig = pcall(fn, actorID, context)
        if ok and sig ~= nil then parts[#parts + 1] = tostring(id) .. "=" .. tostring(sig) end
    end
    return table.concat(parts, "|")
end

local function ensureWindowClass()
    if CW._WindowClass then return CW._WindowClass end
    pcall(require, "ISUI/ISPanel")
    pcall(require, "ISUI/ISTabPanel")
    pcall(require, "PsychopatzCore/UI/PsychopatzUI")
    if type(ISPanel) ~= "table" or type(ISTabPanel) ~= "table" then return nil end
    local UI = PsychopatzCore and PsychopatzCore.UI or nil
    if not UI or not UI.Window then return nil end

    local TabPanel = ISPanel:derive("ISPCCharacterTab")
    function TabPanel:initialise() ISPanel.initialise(self); self:noBackground() end
    function TabPanel:createChildren()
        ISPanel.createChildren(self)
        if self.setScrollChildren then self:setScrollChildren(true) end
        if self.addScrollBars then self:addScrollBars() end
        local def = CW.GetTab(self.tabId)
        if def and type(def.create) == "function" then def.create(self) end
    end
    function TabPanel:setContext(actorID, context)
        self.actorID, self.npcId, self.context = actorID, actorID, context or {}
        local def = CW.GetTab(self.tabId)
        if def and type(def.setContext) == "function" then def.setContext(self, self.context) end
    end
    function TabPanel:onResize()
        if self.vscroll then
            local sw = self.vscroll.getWidth and self.vscroll:getWidth() or self.vscroll.width or 13
            if self.vscroll.setX then self.vscroll:setX(math.max(0, (self.width or 0) - sw)) end
            if self.vscroll.setHeight then self.vscroll:setHeight(self.height or 0) end
        end
        local def = CW.GetTab(self.tabId)
        if def and type(def.layout) == "function" then def.layout(self) end
    end
    function TabPanel:prerender()
        ISPanel.prerender(self)
        if self.setStencilRect then self:setStencilRect(0, 0, self.width, self.height) end
        local def = CW.GetTab(self.tabId)
        if def and type(def.layout) == "function" then def.layout(self) end
    end
    function TabPanel:render()
        ISPanel.render(self)
        local def = CW.GetTab(self.tabId)
        local nativeScroll = self.getYScroll and (tonumber(self:getYScroll()) or 0) or 0
        local top = 12 + nativeScroll
        local bottom = top
        if def and type(def.render) == "function" then
            bottom = def.render(self, self.context or {}, top) or top
        elseif def and type(CW.RenderDisclaimer) == "function" then
            bottom = CW.RenderDisclaimer(def, self, self.context or {}, nil, top) or top
        end
        local h = tonumber(self.height) or 0
        self.contentHeight = math.max(h, (tonumber(bottom) or top) - nativeScroll + 12)
        if self.setScrollHeight then self:setScrollHeight(self.contentHeight) end
        self.maxScroll = math.max(0, self.contentHeight - h)
        if self.setYScroll then self:setYScroll(clamp(nativeScroll, -self.maxScroll, 0)) end
        if self.clearStencilRect then self:clearStencilRect() end
    end
    function TabPanel:onMouseWheel(del)
        local current = self.getYScroll and (tonumber(self:getYScroll()) or 0) or 0
        if self.setYScroll then
            self:setYScroll(clamp(current + ((tonumber(del) or 0) * 30), -(self.maxScroll or 0), 0))
        end
        return true
    end
    function TabPanel:onMouseMove(x, y)
        local def = CW.GetTab(self.tabId)
        if def and type(def.onMouseMove) == "function" then def.onMouseMove(self, x, y) end
        return true
    end
    function TabPanel:onMouseMoveOutside(x, y)
        local def = CW.GetTab(self.tabId)
        if def and type(def.onMouseMoveOutside) == "function" then def.onMouseMoveOutside(self, x, y) end
    end
    function TabPanel:onRightMouseUp(x, y)
        local def = CW.GetTab(self.tabId)
        if def and type(def.onRightMouseUp) == "function" then return def.onRightMouseUp(self, x, y) == true end
        return false
    end
    function TabPanel:new(x, y, width, height, tabId)
        local o = ISPanel:new(x, y, width, height)
        setmetatable(o, self); self.__index = self
        o.tabId, o.maxScroll = tabId, 0
        return o
    end

    local Window = UI.Window:derive("ISPCCharacterWindow")
    function Window:createChildren()
        UI.Window.createChildren(self)
        local top, bottom = self:titleBarHeight(), self:resizeWidgetHeight()
        self.tabPanel = ISTabPanel:new(0, top, self.width, self.height - top - bottom)
        self.tabPanel:initialise(); self.tabPanel:instantiate()
        self.tabPanel.equalTabWidth = false
        self.tabPanel.allowDraggingTabs = false
        self.tabPanel.allowTornOffTabs = false
        self:addChild(self.tabPanel)
        self:rebuildTabs()
    end
    function Window:onResponsiveLayout()
        if not self.tabPanel then return end
        local Layout = UI and UI.Layout or nil
        local top, bottom = self:titleBarHeight(), self:resizeWidgetHeight()
        local panelH = math.max(1, (self.height or 0) - top - bottom)
        if Layout and type(Layout.SetBounds) == "function" then
            Layout.SetBounds(self.tabPanel, 0, top, self.width, panelH)
            self.tabPanel.tabPadX = Layout.Pixels(10, self.uiScale)
        end
        local tabH = tonumber(self.tabPanel.tabHeight) or 24
        for _, view in pairs(self.tabViews or {}) do
            if Layout and type(Layout.SetBounds) == "function" then
                Layout.SetBounds(view, 0, tabH, self.tabPanel.width, math.max(1, panelH - tabH))
            end
            if type(view.onResize) == "function" then view:onResize() end
        end
    end
    function Window:rebuildTabs()
        if not self.tabPanel then return end
        if type(self.tabPanel.viewList) == "table" and type(self.tabPanel.removeView) == "function" then
            for i = #self.tabPanel.viewList, 1, -1 do
                local entry = self.tabPanel.viewList[i]
                if entry and entry.view then self.tabPanel:removeView(entry.view) end
            end
        end
        self.tabViews, self.tabLabels = {}, {}
        local tabs = CW.GetTabs()
        for i = 1, #tabs do
            local def = tabs[i]
            local label = resolveTabLabel(def)
            local view = TabPanel:new(0, self.tabPanel.tabHeight, self.tabPanel.width,
                math.max(1, self.tabPanel.height - self.tabPanel.tabHeight), def.id)
            view:initialise(); view:instantiate()
            self.tabPanel:addView(label, view)
            self.tabViews[def.id], self.tabLabels[def.id] = view, label
        end
        self:onResponsiveLayout()
        self:refreshViews()
    end
    function Window:refreshViews()
        local ctx = CW.BuildContext(self.actorID, self.seedContext)
        self.context = ctx
        local title = tostring(ctx.windowTitle or ctx.displayName or ctx.name or self.actorID or "Character")
        if self.setTitle then self:setTitle(title) else self.title = title end
        for _, view in pairs(self.tabViews or {}) do view:setContext(self.actorID, ctx) end
    end
    function Window:setActor(actorID, seedContext)
        self.actorID = tostring(actorID or "")
        self.npcId, self.seedContext, self.contextSignature = self.actorID, seedContext, nil
        self:refreshViews()
        local knowledge = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if knowledge and type(knowledge.RequestKnowledge) == "function" and self.actorID ~= "" then
            pcall(knowledge.RequestKnowledge, self.actorID)
        end
        local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
        if socialClient and type(socialClient.RequestSnapshot) == "function" and self.actorID ~= "" then
            pcall(socialClient.RequestSnapshot, self.actorID)
        end
        for _, fn in pairs(CW._actorHooks) do pcall(fn, self.actorID, self.context) end
    end
    function Window:prerender()
        if self.actorID and self.actorID ~= "" then
            local sig = computeWindowSignature(self.actorID, self.context)
            if sig ~= self.contextSignature then self.contextSignature = sig; self:refreshViews() end
        end
        UI.Window.prerender(self)
    end
    function Window:close()
        if self._unsubSocial then self._unsubSocial(); self._unsubSocial = nil end
        CW.instance = nil
        UI.Window.close(self)
    end
    function Window:new(x, y, width, height, options)
        local o = UI.Window.new(self, x, y, width, height, options or {})
        o.resizable = true
        return o
    end

    CW._WindowClass = Window
    return Window
end

function CW.Open(actorID, tabID, seedContext)
    local Window = ensureWindowClass()
    if not Window then return nil, "ui_unavailable" end
    local win = CW.instance
    if not win then
        local UI = PsychopatzCore.UI
        local spec = { width = 620, height = 540, minWidth = 470, minHeight = 390,
            maxWidth = 840, maxHeight = 760, anchor = "center" }
        local bounds = UI and UI.Layout and UI.Layout.ResolveWindow(spec)
            or { x = 160, y = 120, width = 620, height = 540 }
        win = Window:new(bounds.x, bounds.y, bounds.width, bounds.height, {
            title = "Character", responsiveSpec = spec,
            persistenceKey = "PsychopatzCore:CharacterWindow", resizable = true,
        })
        win:initialise(); win:instantiate(); win:addToUIManager()
        local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
        if socialClient and type(socialClient.Subscribe) == "function" then
            win._unsubSocial = socialClient.Subscribe(function(ev)
                if CW.instance and ev and tostring(ev.actorID or "") == tostring(CW.instance.actorID or "") then
                    CW.instance:refreshViews()
                end
            end)
        end
        CW.instance = win
    end
    win:setVisible(true); win:setActor(actorID, seedContext)
    if tabID and win.tabPanel then
        local label = (win.tabLabels and win.tabLabels[tabID]) or resolveTabLabel(CW.GetTab(tabID))
        if win.tabPanel.activateViewById then win.tabPanel:activateViewById(tabID)
        elseif label ~= "" and win.tabPanel.activateView then win.tabPanel:activateView(label) end
    end
    if win.setAlwaysOnTop then win:setAlwaysOnTop(true) end
    if win.bringToTop then win:bringToTop() end
    return win
end

function CW.Toggle(actorID, seedContext)
    if CW.instance and tostring(CW.instance.actorID or "") == tostring(actorID or "") then
        CW.Reset(); return nil
    end
    return CW.Open(actorID, nil, seedContext)
end

function CW.Reset()
    if CW.instance then
        if CW.instance._unsubSocial then CW.instance._unsubSocial(); CW.instance._unsubSocial = nil end
        if CW.instance.removeFromUIManager then CW.instance:removeFromUIManager() end
        CW.instance = nil
    end
end

if Events and Events.OnResetLua and Events.OnResetLua.Add and not CW._resetHook then
    CW._resetHook = true
    Events.OnResetLua.Add(CW.Reset)
end

return CW
