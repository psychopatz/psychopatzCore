-- Floating HUD card widget for PsychopatzCore.ActorNotifications.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorNotifications = PsychopatzCore.ActorNotifications or {}

local Notifications = PsychopatzCore.ActorNotifications
local I = Notifications.Internal
local nowMs, boundedText, saveAnchor, reflowStack = I.nowMs, I.boundedText, I.saveAnchor, I.reflowStack

local ACCENT = { r = 0.20, g = 0.80, b = 0.72 }
local WARN_ACCENT = { r = 0.92, g = 0.70, b = 0.22 }

function I.createCardSupport()
    if Notifications._cardSupport then return Notifications._cardSupport end
    if type(ISPanel) ~= "table" and type(ISPanel) ~= "function" then return nil end
    local portraitOK, PortraitPanel = pcall(require, "PsychopatzCore/UI/Components/PsychopatzPortraitPanel")
    if not portraitOK or not PortraitPanel then return nil end

    local Card = ISPanel:derive("PsychopatzActorNotificationCard")

    function Card:new(x, y, width, height)
        local o = ISPanel:new(x, y, width, height)
        setmetatable(o, self)
        self.__index = self
        o.background = false
        o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
        o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        o.actionHitboxes = {}
        o.closeHitbox = { x = width - 22, y = 4, w = 18, h = 18 }
        o.createdAt = nowMs()
        o.expiresAt = 0
        o.hoveredAction = nil
        o.hoveredClose = false
        o.dragging = false
        o.dragOffsetX = 0
        o.dragOffsetY = 0
        o.dragMoved = false
        return o
    end

    function Card:createChildren()
        ISPanel.createChildren(self)
        self.portrait = PortraitPanel:new(10, 10, 48, 48, {
            faceOnly = true, showBackground = true, showBorder = false,
            animate = false, animSetName = false,
            includeCurrentClothing = true, clothingMode = "current",
            zoom = 16, yOffset = -0.88, screenVariant = "none", padding = 0,
        })
        if self.portrait.initialise then self.portrait:initialise() end
        if self.portrait.instantiate then self.portrait:instantiate() end
        self:addChild(self.portrait)
    end

    function Card:applyNotification(definition)
        local previousID = self.notification and tostring(self.notification.id or "") or ""
        local nextID = tostring(definition and definition.id or "")
        local isSameCard = previousID ~= "" and previousID == nextID
        self.notification = definition
        local spec = definition.portraitSpec
        local key = spec and tostring(spec.key or spec.actorID or "") or ""
        if self.portrait and self.portrait.setTarget and key ~= self._portraitKey then
            self._portraitKey = key
            self.portrait:setTarget(nil, spec, true)
        end
        if not isSameCard or not self.startedAt then self.startedAt = nowMs() end
        if definition.persistent == true then
            self.expiresAt = 0
        elseif not isSameCard or self.expiresAt == 0 then
            local duration = math.max(0, tonumber(definition.durationMs) or Notifications.DISPLAY_MS)
            self.expiresAt = self.startedAt > 0 and (self.startedAt + duration) or 0
        end
        self.actionHitboxes = {}
        local actions = definition.actions or {}
        local pillX, pillY = 68, 44
        for index = 1, math.min(#actions, 2) do
            local label = string.upper(tostring(actions[index].label or "OK"))
            local w = math.max(58, math.min(92, #label * 8 + 22))
            self.actionHitboxes[index] = { x = pillX, y = pillY, w = w, h = 18, label = label }
            pillX = pillX + w + 6
        end
    end

    function Card:onMouseMove()
        if self.dragging and isMouseButtonDown and isMouseButtonDown(0) then
            local screenX = getMouseX and getMouseX() or (self:getX() + self:getMouseX())
            local screenY = getMouseY and getMouseY() or (self:getY() + self:getMouseY())
            local newX = screenX - self.dragOffsetX
            local newY = screenY - self.dragOffsetY
            if math.abs(newX - (self.dragStartX or newX)) > 2
                or math.abs(newY - (self.dragStartY or newY)) > 2
            then
                self.dragMoved = true
            end
            local baseY = newY - ((self.slotIndex or 1) - 1) * (Notifications.CARD_H + Notifications.CARD_GAP)
            Notifications.AnchorPos = { x = math.floor(newX), y = math.floor(baseY) }
            reflowStack()
            return true
        elseif self.dragging then
            self.dragging = false
            if self.dragMoved and Notifications.AnchorPos then
                saveAnchor(Notifications.AnchorPos.x, Notifications.AnchorPos.y)
            end
        end
        local mx, my = self:getMouseX(), self:getMouseY()
        self.hoveredAction = nil
        for i = 1, #self.actionHitboxes do
            local b = self.actionHitboxes[i]
            if mx >= b.x and mx <= b.x + b.w and my >= b.y and my <= b.y + b.h then
                self.hoveredAction = i
                break
            end
        end
        local c = self.closeHitbox
        self.hoveredClose = (mx >= c.x and mx <= c.x + c.w and my >= c.y and my <= c.y + c.h)
        return true
    end

    function Card:onMouseMoveOutside()
        if self.dragging and isMouseButtonDown and isMouseButtonDown(0) then
            self:onMouseMove()
            return
        end
        if self.dragging then
            self.dragging = false
            if self.dragMoved and Notifications.AnchorPos then
                saveAnchor(Notifications.AnchorPos.x, Notifications.AnchorPos.y)
            end
        end
        self.hoveredAction = nil
        self.hoveredClose = false
    end

    function Card:onMouseUp()
        if self.dragging then
            self.dragging = false
            if self.dragMoved and Notifications.AnchorPos then
                saveAnchor(Notifications.AnchorPos.x, Notifications.AnchorPos.y)
            end
        end
        return true
    end

    function Card:onMouseDown(mx, my)
        local c = self.closeHitbox
        if mx >= c.x and mx <= c.x + c.w and my >= c.y and my <= c.y + c.h then
            Notifications.Dismiss(self.notification and self.notification.id, self)
            return true
        end
        for i = 1, #self.actionHitboxes do
            local b = self.actionHitboxes[i]
            if mx >= b.x and mx <= b.x + b.w and my >= b.y and my <= b.y + b.h then
                Notifications.InvokeAction(self.notification, i)
                if not (self.notification and self.notification.persistent == true) then
                    Notifications.Dismiss(self.notification and self.notification.id, self)
                end
                return true
            end
        end
        self.dragging = true
        self.dragMoved = false
        local screenX = getMouseX and getMouseX() or (self:getX() + mx)
        local screenY = getMouseY and getMouseY() or (self:getY() + my)
        self.dragStartX, self.dragStartY = self:getX(), self:getY()
        self.dragOffsetX, self.dragOffsetY = screenX - self:getX(), screenY - self:getY()
        return true
    end

    function Card:prerender()
        local now = nowMs()
        if self.expiresAt > 0 and now >= self.expiresAt then
            Notifications.Dismiss(self.notification and self.notification.id, self)
            return
        end
        local age = self.startedAt and math.max(0, now - self.startedAt) or 200
        local alpha = math.min(1, age / 180)
        local def = self.notification or {}
        local accent = def.persistent and WARN_ACCENT or ACCENT

        self:drawRect(0, 0, self.width, self.height, alpha * 0.90, 0.03, 0.055, 0.068)
        self:drawRectBorder(0, 0, self.width, self.height, alpha * 0.65, accent.r, accent.g, accent.b)
        self:drawRect(0, 0, 3, self.height, alpha * 0.95, accent.r, accent.g, accent.b)
        self:drawRectBorder(9, 9, 50, 50, alpha * 0.72, accent.r, accent.g, accent.b)
        self:drawRect(self.width - 7, 0, 7, 1, alpha * 0.9, accent.r, accent.g, accent.b)
        self:drawRect(self.width - 1, 0, 1, 7, alpha * 0.9, accent.r, accent.g, accent.b)

        local title = string.upper(boundedText(def.name, 26, "UNKNOWN"))
        self:drawText(title, 68, 7, 0.96, 0.98, 0.96, alpha, UIFont.Small)
        self:drawText(boundedText(def.message, 40, ""), 68, 24, 0.70, 0.80, 0.82, alpha * 0.92, UIFont.Tiny or UIFont.Small)

        local cx, cy = self.closeHitbox.x, self.closeHitbox.y
        self:drawTextCentre("X", cx + 9, cy + 1,
            self.hoveredClose and 1.0 or 0.65, self.hoveredClose and 0.45 or 0.74,
            self.hoveredClose and 0.40 or 0.76, alpha, UIFont.Small)

        for i = 1, #self.actionHitboxes do
            local b = self.actionHitboxes[i]
            local hovered = (self.hoveredAction == i)
            if i == 1 then
                self:drawRect(b.x, b.y, b.w, b.h, alpha * (hovered and 0.95 or 0.78), accent.r * 0.45, accent.g * 0.45, accent.b * 0.45)
                self:drawRectBorder(b.x, b.y, b.w, b.h, alpha * 0.95, accent.r, accent.g, accent.b)
            else
                self:drawRect(b.x, b.y, b.w, b.h, alpha * (hovered and 0.34 or 0.16), accent.r, accent.g, accent.b)
                self:drawRectBorder(b.x, b.y, b.w, b.h, alpha * (hovered and 0.85 or 0.45), accent.r, accent.g, accent.b)
            end
            self:drawTextCentre(b.label, b.x + math.floor(b.w * 0.5), b.y + 2,
                0.96, 0.98, 0.97, alpha, UIFont.Tiny or UIFont.Small)
        end

        local queuedCount = #Notifications.Queue
        local hasMoreBadge = queuedCount > 0 and self.slotIndex == #Notifications.ActiveCards
        if hasMoreBadge then
            self:drawTextRight("+" .. tostring(queuedCount) .. " MORE", self.width - 10, 47,
                accent.r, accent.g, accent.b, alpha * 0.90, UIFont.Tiny or UIFont.Small)
        end
        if def.secondary and def.secondary ~= "" then
            local sc = type(def.secondaryColor) == "table" and def.secondaryColor or nil
            local secX = hasMoreBadge and (self.width - 66) or (self.width - 10)
            self:drawTextRight(boundedText(def.secondary, 18, ""), secX, 47,
                sc and tonumber(sc.r) or 0.72, sc and tonumber(sc.g) or 0.84,
                sc and tonumber(sc.b) or 0.86, alpha * 0.94, UIFont.Tiny or UIFont.Small)
        end
    end

    function Card:render()
        ISPanel.render(self)
        local def = self.notification or {}
        if def.factionBadge and def.factionBadge.glyph then
            local badge = def.factionBadge
            local bc = badge.color or ACCENT
            self:drawRect(44, 44, 15, 15, 0.92, 0.02, 0.04, 0.05)
            self:drawRectBorder(44, 44, 15, 15, 0.92, bc.r or ACCENT.r, bc.g or ACCENT.g, bc.b or ACCENT.b)
            self:drawTextCentre(tostring(badge.glyph), 51, 44, 0.96, 0.98, 0.96, 1, UIFont.Tiny or UIFont.Small)
        end
    end

    Notifications._cardSupport = { Card = Card }
    return Notifications._cardSupport
end
