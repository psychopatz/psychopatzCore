-- Compact 1-click Debug Hub window for triggering detected Build 42 world events
-- right near the player (without needing to open the World Map).
-- Reads dynamically from PsychopatzCore.WorldEventDebugTriggers so any mod's
-- registered debug trigger appears automatically. Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/PsychopatzUI"

local Hub = require "PsychopatzCore/UI/PsychopatzDebugHubRegistry"
local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldEventDebugUI = PsychopatzCore.WorldEventDebugUI or {}

local DebugUI = PsychopatzCore.WorldEventDebugUI
local UI = PsychopatzCore.UI
local Layout = UI.Layout

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function canUseDebug()
    local dbg = PsychopatzCore and PsychopatzCore.Debug or nil
    if not dbg or type(dbg.CanUse) ~= "function" then return false end
    local p = currentPlayer()
    return p ~= nil and dbg.CanUse(p) == true
end

local function playerOffsetCoords(offsetX, offsetY)
    local p = currentPlayer()
    if not p then return 0, 0, 0 end
    local px = type(p.getX) == "function" and tonumber(p:getX()) or 0
    local py = type(p.getY) == "function" and tonumber(p:getY()) or 0
    local pz = type(p.getZ) == "function" and tonumber(p:getZ()) or 0
    return math.floor(px + (offsetX or 0)), math.floor(py + (offsetY or 0)), math.floor(pz)
end

ISPsychopatzWorldEventDebugWindow = PsychopatzWindow:derive("ISPsychopatzWorldEventDebugWindow")

function ISPsychopatzWorldEventDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPsychopatzWorldEventDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.statusText = "Click any event to fire it ~10 tiles from you (or right-click anywhere on the World Map)."
    self.sectionButtons = {}
    self.sectionHeaders = {}

    local categories = Triggers.CATEGORIES or {}
    for cIdx = 1, #categories do
        local cat = categories[cIdx]
        local items = Triggers.List(cat.id)
        if #items > 0 then
            local btns = {}
            for i = 1, #items do
                local trig = items[i]
                local btn = UI.CreateButton(self, {
                    id = trig.id,
                    title = trig.label,
                    tooltip = trig.description,
                    target = self,
                    onclick = ISPsychopatzWorldEventDebugWindow.onTriggerClick,
                    variant = trig.variant or "quiet",
                })
                btns[#btns + 1] = btn
            end
            self.sectionButtons[#self.sectionButtons + 1] = {
                id = cat.id,
                label = string.upper(tostring(cat.label or cat.id)),
                buttons = btns,
            }
        end
    end

    self:requestResponsiveLayout(true)
end

function ISPsychopatzWorldEventDebugWindow:onTriggerClick(button)
    local id = button and button.internal or ""
    if id == "" then return end
    local trig = Triggers.Get(id)
    local ox = (trig and trig.usesCoords ~= false) and 10 or 0
    local oy = (trig and trig.usesCoords ~= false) and 6 or 0
    local x, y, z = playerOffsetCoords(ox, oy)
    local ok = Triggers.RequestFromClient(id, x, y, z)
    self.statusText = (ok ~= false and "Triggered: " or "Failed: ")
        .. tostring(trig and trig.label or id)
        .. " at (" .. tostring(x) .. ", " .. tostring(y) .. ")"
end

function ISPsychopatzWorldEventDebugWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 36, bottom = 30 })
    local y = rect.y
    self.sectionHeaders = {}
    for i = 1, #self.sectionButtons do
        local sec = self.sectionButtons[i]
        self.sectionHeaders[#self.sectionHeaders + 1] = {
            label = sec.label,
            x = rect.x,
            y = y,
            width = rect.width,
        }
        y = y + 22
        local flow = Layout.Flow(
            sec.buttons,
            { x = rect.x, y = y, width = rect.width },
            { scale = self.uiScale, minWidth = 156 }
        )
        y = flow.bottom + 14
    end
    self.statusY = rect.y + rect.height + 6
    self.statusX = rect.x
end

function ISPsychopatzWorldEventDebugWindow:render()
    PsychopatzWindow.render(self)
    for i = 1, #(self.sectionHeaders or {}) do
        local h = self.sectionHeaders[i]
        UI.DrawSectionTitle(self, h.label, h.x, h.y, h.width)
    end
    if self.statusText and self.statusY then
        self:drawText(
            tostring(self.statusText),
            self.statusX or 12,
            self.statusY,
            0.78, 0.90, 0.96, 0.95,
            UIFont.Small
        )
    end
end

function ISPsychopatzWorldEventDebugWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    DebugUI.instance = nil
end

function ISPsychopatzWorldEventDebugWindow:new(x, y, width, height, options)
    local o = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    return o
end

function DebugUI.Open()
    if not canUseDebug() then return nil end
    local win = DebugUI.instance
    if not win then
        win = UI.NewWindow(ISPsychopatzWorldEventDebugWindow, {
            title = "WORLD EVENT & SIGNAL TRIGGERS",
            resizable = true,
            persistenceKey = "PsychopatzCore.WorldEventDebug",
            responsiveSpec = {
                width = 620,
                height = 440,
                minWidth = 460,
                minHeight = 320,
                maxWidth = 900,
                maxHeight = 680,
            },
        })
        win:initialise()
        win:instantiate()
        DebugUI.instance = win
    end
    win:addToUIManager()
    win:setVisible(true)
    win:bringToTop()
    return win
end

function DebugUI.Toggle()
    if DebugUI.instance and DebugUI.instance.getIsVisible and DebugUI.instance:getIsVisible() == true then
        DebugUI.instance:close()
        return false
    end
    return DebugUI.Open() ~= nil
end

Hub.RegisterTool({
    id = "psychopatz.world_event_triggers",
    source = "Psychopatz Core",
    surface = "global",
    order = 45,
    title = "World Event & Signal Triggers",
    description = "1-click debug triggers for House Alarms, Helicopter, Gunfire, Thunder, Weather, Power Shutoff, and Gossip (also available via right-click on the World Map).",
    available = canUseDebug,
    action = function()
        return DebugUI.Toggle()
    end,
})

return DebugUI
