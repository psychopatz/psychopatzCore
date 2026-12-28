require "PsychopatzCore/UI/PsychopatzDebugHubRegistry"
require "PsychopatzCore/UI/PsychopatzUI"

local Hub = PsychopatzCore.DebugHub
local Renderer = require "PsychopatzCore/UI/PsychopatzDebugHubWindow_Renderer"
local Cards = require "PsychopatzCore/UI/PsychopatzDebugHubWindow_Cards"
local UI = PsychopatzCore.UI
local Layout = UI.Layout
local tr = Renderer.Translate

local function surfaceOf(options)
    if type(options) ~= "table" then return nil end
    local surface = tostring(options.surface or "")
    return surface ~= "" and surface or nil
end

local function titleFor(options)
    if surfaceOf(options) == "map" then
        return tr("UI_PsychopatzMapTools_DebugWindow_Title", "Map Debug Tools")
    end
    return tr("UI_PsychopatzDebugHub_Title", "Psychopatz Debug Hub")
end

PsychopatzDebugHubWindow = PsychopatzWindow:derive("PsychopatzDebugHubWindow")
Hub.Window = PsychopatzDebugHubWindow

require "PsychopatzCore/UI/PsychopatzDebugHubWindow_Interaction"

function PsychopatzDebugHubWindow:rebuildCards()
    Cards.Rebuild(self)
end

function PsychopatzDebugHubWindow:refreshAvailability()
    Cards.RefreshAvailability(self)
end

function PsychopatzDebugHubWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function PsychopatzDebugHubWindow:applyOpenOptions(options)
    self.surface = surfaceOf(options)
    local title = titleFor(options)
    if self.setTitle then self:setTitle(title) end
    self.title = title
end

function PsychopatzDebugHubWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.search = UI.CreateSearchEntry(self, {
        width = 120,
        height = Layout.Pixels(28, self.uiScale),
        clearButton = true,
        onTextChange = function() self:rebuildCards() end,
    })
    self.toolList = UI.CreateList(self, { itemHeight = Layout.Pixels(58, self.uiScale), doDrawItem = Renderer.DrawItem })
    self.toolList.onMouseDown = function(list, x, y)
        return self:onToolListMouseDown(list, x, y)
    end
    self.toolList.onMouseDoubleClick = function(list, x, y)
        return self:onToolListMouseDoubleClick(list, x, y)
    end
    self.launchButton = UI.CreateButton(self, {
        id = "launch",
        title = tr("UI_PsychopatzDebugHub_Launch", "Launch selected tool"),
        target = self,
        onclick = PsychopatzDebugHubWindow.onLaunchSelected,
        variant = "primary",
    })
    self.hubCloseButton = UI.CreateButton(self, {
        id = "close",
        title = tr("UI_PsychopatzDebugHub_Close", "Close"),
        target = self,
        onclick = PsychopatzDebugHubWindow.onCloseClick,
        variant = "quiet",
    })
    self:rebuildCards()
    self:requestResponsiveLayout(true)
end

function PsychopatzDebugHubWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 55, bottom = 48 })
    local gap = Layout.Pixels(8, self.uiScale)
    local searchH = Layout.Pixels(28, self.uiScale)
    if self.search then
        Layout.SetBounds(self.search, rect.x, rect.y, rect.width, searchH)
    end
    local listY = self.search and (rect.y + searchH + gap) or rect.y
    local listH = self.search and math.max(1, rect.height - searchH - gap) or rect.height
    Layout.SetBounds(self.toolList, rect.x, listY, rect.width, listH)
    local buttons = { self.launchButton, self.hubCloseButton }
    local buttonWidth = math.min(Layout.Pixels(180, self.uiScale), math.floor((rect.width - gap) / 2))
    for _, button in ipairs(buttons) do button.psychopatzPreferredWidth = buttonWidth end
    Layout.Flow(buttons, { x = rect.x, y = rect.y + rect.height + gap, width = rect.width }, { scale = self.uiScale })
end

function PsychopatzDebugHubWindow:onCloseClick()
    self:close()
end

function PsychopatzDebugHubWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    PsychopatzDebugHubWindow.instance = nil
end

function PsychopatzDebugHubWindow:render()
    PsychopatzWindow.render(self)
    local rect = self:getContentRect({ top = 55, bottom = 48 })
    local section = self.surface == "map"
        and tr("UI_PsychopatzMapTools_DebugSection", "Map debug tools")
        or tr("UI_PsychopatzDebugHub_Section", "Development tools")
    UI.DrawSectionTitle(self, section, rect.x,
        rect.y - Layout.Pixels(22, self.uiScale),
        rect.width, tostring(#(self.definitions or {})))
end

function PsychopatzDebugHubWindow:prerender()
    PsychopatzWindow.prerender(self)
    self:refreshAvailability()
end

function PsychopatzDebugHubWindow.Open(options)
    options = options or {}
    if PsychopatzDebugHubWindow.instance then
        PsychopatzDebugHubWindow.instance:applyOpenOptions(options)
        PsychopatzDebugHubWindow.instance:setVisible(true)
        PsychopatzDebugHubWindow.instance:bringToTop()
        PsychopatzDebugHubWindow.instance:rebuildCards()
        return PsychopatzDebugHubWindow.instance
    end

    local window = UI.NewWindow(PsychopatzDebugHubWindow, {
        title = titleFor(options),
        resizable = true,
        responsiveSpec = {
            width = 720,
            height = 520,
            minWidth = 460,
            minHeight = 350,
            maxWidth = 920,
            maxHeight = 760,
        },
    })
    window:applyOpenOptions(options)
    window:initialise()
    window:instantiate()
    window:addToUIManager()
    PsychopatzDebugHubWindow.instance = window
    return window
end

function PsychopatzDebugHubWindow:new(x, y, width, height, options)
    local o = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    return o
end

function Hub.Open(options)
    return PsychopatzDebugHubWindow.Open(options)
end

return Hub
