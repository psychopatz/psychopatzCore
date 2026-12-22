-- Sleek, compact, stackable floating HUD cards for actor notifications.
-- Provider-neutral: replaces the heavy UI.Window dialog chrome with matching
-- tactical dark-slate cards, live mini-portrait, accent bar, inline pills,
-- and a clean vertical stack (up to MAX_VISIBLE simultaneous groups).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorNotifications =
    PsychopatzCore.ActorNotifications or {}

local Notifications = PsychopatzCore.ActorNotifications
Notifications.MAX_QUEUE = tonumber(Notifications.MAX_QUEUE) or 12
Notifications.MAX_VISIBLE = tonumber(Notifications.MAX_VISIBLE) or 3
Notifications.DISPLAY_MS = tonumber(Notifications.DISPLAY_MS) or 6500
Notifications.CARD_W = 324
Notifications.CARD_H = 68
Notifications.CARD_GAP = 8
Notifications.STACK_TOP_Y = 18
Notifications.Queue = Notifications.Queue or {}
Notifications.QueuedIDs = Notifications.QueuedIDs or {}
Notifications.ActiveCards = Notifications.ActiveCards or {}
Notifications.Stored = Notifications.Stored or {}
Notifications.MutedIDs = Notifications.MutedIDs or {}
Notifications.Hidden = Notifications.Hidden == true
Notifications.Suppressed = Notifications.Suppressed == true
Notifications.PersistenceKey = "PsychopatzCore.ActorNotificationStack"
Notifications.AnchorPos = Notifications.AnchorPos or nil
Notifications.instance = Notifications.instance or nil

local ACCENT = { r = 0.20, g = 0.80, b = 0.72 }
local WARN_ACCENT = { r = 0.92, g = 0.70, b = 0.22 }

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    if type(getTimeInMillis) == "function" then
        local ok, value = pcall(getTimeInMillis)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return 0
end

local function boundedText(value, limit, fallback)
    value = tostring(value or fallback or "")
    if #value > limit then value = string.sub(value, 1, limit) end
    return value
end

local function resolvePortrait(spec)
    if type(spec) == "table" then return spec end
    local ok, Client = pcall(
        require,
        "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
    )
    if ok and Client and type(Client.GetPortraitSpec) == "function" then
        return Client.GetPortraitSpec(spec)
    end
    return nil
end

local function screenSize()
    local core = getCore and getCore() or nil
    local w = core and core.getScreenWidth and tonumber(core:getScreenWidth()) or 1280
    local h = core and core.getScreenHeight and tonumber(core:getScreenHeight()) or 720
    return w, h
end

local function layoutAPI()
    return PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.Layout or nil
end

local function loadSavedAnchor()
    if Notifications.AnchorPos then return Notifications.AnchorPos end
    local layout = layoutAPI()
    if layout and type(layout.Load) == "function" then
        local ok, saved = pcall(layout.Load, Notifications.PersistenceKey)
        if ok and type(saved) == "table" and tonumber(saved.x) and tonumber(saved.y) then
            local sw, sh = screenSize()
            local cx = math.max(0, math.min(sw - Notifications.CARD_W, tonumber(saved.x)))
            local cy = math.max(0, math.min(sh - Notifications.CARD_H, tonumber(saved.y)))
            Notifications.AnchorPos = { x = math.floor(cx), y = math.floor(cy) }
            return Notifications.AnchorPos
        end
    end
    return nil
end

local function saveAnchor(x, y)
    local sw, sh = screenSize()
    local cx = math.floor(math.max(0, math.min(sw - Notifications.CARD_W, tonumber(x) or 0)))
    local cy = math.floor(math.max(0, math.min(sh - Notifications.CARD_H, tonumber(y) or 0)))
    Notifications.AnchorPos = { x = cx, y = cy }
    local layout = layoutAPI()
    if layout and type(layout.Save) == "function" then
        pcall(layout.Save, Notifications.PersistenceKey, {
            x = cx, y = cy, width = Notifications.CARD_W, height = Notifications.CARD_H,
        }, sw, sh, true)
    end
end

local function cardPosition(slotIndex)
    local sw, sh = screenSize()
    local anchor = loadSavedAnchor()
    local baseX = anchor and anchor.x or math.floor((sw - Notifications.CARD_W) * 0.5)
    local baseY = anchor and anchor.y or Notifications.STACK_TOP_Y
    local y = baseY + (slotIndex - 1) * (Notifications.CARD_H + Notifications.CARD_GAP)
    if y + Notifications.CARD_H > sh - 6 then
        y = math.max(6, baseY - (slotIndex - 1) * (Notifications.CARD_H + Notifications.CARD_GAP))
    end
    return baseX, y
end

local function destroyCard(card)
    if not card then return end
    if card.setVisible then card:setVisible(false) end
    if card.removeFromUIManager then card:removeFromUIManager() end
end

local function reflowStack()
    local list = Notifications.ActiveCards
    for i = 1, #list do
        local card = list[i]
        local x, y = cardPosition(i)
        card.slotIndex = i
        if card.setX then card:setX(x) end
        if card.setY then card:setY(y) end
    end
    Notifications.instance = list[1]
end

local function findCardByID(id)
    for i = 1, #Notifications.ActiveCards do
        local card = Notifications.ActiveCards[i]
        if card and card.notification and tostring(card.notification.id or "") == id then
            return card, i
        end
    end
    return nil, nil
end

local function createCardSupport()
    if Notifications._cardSupport then
        return Notifications._cardSupport
    end
    if type(ISPanel) ~= "table" and type(ISPanel) ~= "function" then
        return nil
    end
    local portraitOK, PortraitPanel = pcall(
        require,
        "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
    )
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
            faceOnly = true,
            showBackground = true,
            showBorder = false,
            animate = false,
            animSetName = false,
            includeCurrentClothing = true,
            clothingMode = "current",
            zoom = 16,
            yOffset = -0.88,
            screenVariant = "none",
            padding = 0,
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
        if not isSameCard or not self.startedAt then
            self.startedAt = nowMs()
        end
        if definition.persistent == true then
            self.expiresAt = 0
        elseif not isSameCard or self.expiresAt == 0 then
            local duration = math.max(0, tonumber(definition.durationMs) or Notifications.DISPLAY_MS)
            self.expiresAt = self.startedAt > 0 and (self.startedAt + duration) or 0
        end
        self.actionHitboxes = {}
        local actions = definition.actions or {}
        local pillX = 68
        local pillY = 44
        for index = 1, math.min(#actions, 2) do
            local label = string.upper(tostring(actions[index].label or "OK"))
            local w = math.max(58, math.min(92, #label * 8 + 22))
            self.actionHitboxes[index] = { x = pillX, y = pillY, w = w, h = 18, label = label }
            pillX = pillX + w + 6
        end
    end

    function Card:onMouseMove(dx, dy)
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
        local mx = self:getMouseX()
        local my = self:getMouseY()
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
            self:onMouseMove(0, 0)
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
        -- Drag anywhere on the card body to reposition the stack (persisted via UI.Layout).
        self.dragging = true
        self.dragMoved = false
        local screenX = getMouseX and getMouseX() or (self:getX() + mx)
        local screenY = getMouseY and getMouseY() or (self:getY() + my)
        self.dragStartX = self:getX()
        self.dragStartY = self:getY()
        self.dragOffsetX = screenX - self:getX()
        self.dragOffsetY = screenY - self:getY()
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

        -- Translucent dark-slate HUD card with hairline border & glowing left bar
        self:drawRect(0, 0, self.width, self.height, alpha * 0.90, 0.03, 0.055, 0.068)
        self:drawRectBorder(0, 0, self.width, self.height, alpha * 0.65, accent.r, accent.g, accent.b)
        self:drawRect(0, 0, 3, self.height, alpha * 0.95, accent.r, accent.g, accent.b)
        -- Portrait frame outline
        self:drawRectBorder(9, 9, 50, 50, alpha * 0.72, accent.r, accent.g, accent.b)

        -- Subtle corner ticks (matches Conversation UI aesthetic)
        local tick = 7
        self:drawRect(self.width - tick, 0, tick, 1, alpha * 0.9, accent.r, accent.g, accent.b)
        self:drawRect(self.width - 1, 0, 1, tick, alpha * 0.9, accent.r, accent.g, accent.b)

        -- Title & concise subtitle
        local title = string.upper(boundedText(def.name, 26, "UNKNOWN"))
        self:drawText(title, 68, 7, 0.96, 0.98, 0.96, alpha, UIFont.Small)
        local msg = boundedText(def.message, 40, "")
        self:drawText(msg, 68, 24, 0.70, 0.80, 0.82, alpha * 0.92, UIFont.Tiny or UIFont.Small)

        -- Tiny ASCII dismiss X button (PZ bitmap fonts lack Unicode ×)
        local cx, cy = self.closeHitbox.x, self.closeHitbox.y
        self:drawTextCentre("X", cx + 9, cy + 1,
            self.hoveredClose and 1.0 or 0.65,
            self.hoveredClose and 0.45 or 0.74,
            self.hoveredClose and 0.40 or 0.76,
            alpha, UIFont.Small)

        -- Inline pill buttons
        for i = 1, #self.actionHitboxes do
            local b = self.actionHitboxes[i]
            local primary = (i == 1)
            local hovered = (self.hoveredAction == i)
            if primary then
                self:drawRect(b.x, b.y, b.w, b.h, alpha * (hovered and 0.95 or 0.78), accent.r * 0.45, accent.g * 0.45, accent.b * 0.45)
                self:drawRectBorder(b.x, b.y, b.w, b.h, alpha * 0.95, accent.r, accent.g, accent.b)
            else
                self:drawRect(b.x, b.y, b.w, b.h, alpha * (hovered and 0.34 or 0.16), accent.r, accent.g, accent.b)
                self:drawRectBorder(b.x, b.y, b.w, b.h, alpha * (hovered and 0.85 or 0.45), accent.r, accent.g, accent.b)
            end
            self:drawTextCentre(b.label, b.x + math.floor(b.w * 0.5), b.y + 2,
                0.96, 0.98, 0.97, alpha, UIFont.Tiny or UIFont.Small)
        end

        -- Show queued count badge on bottom card if more groups are waiting
        local queuedCount = #Notifications.Queue
        local hasMoreBadge = queuedCount > 0 and self.slotIndex == #Notifications.ActiveCards
        if hasMoreBadge then
            local badge = "+" .. tostring(queuedCount) .. " MORE"
            self:drawTextRight(badge, self.width - 10, 47, accent.r, accent.g, accent.b, alpha * 0.90, UIFont.Tiny or UIFont.Small)
        end
        -- Optional secondary readout (e.g. proximity in feet) on the right side of the pill row
        if def.secondary and def.secondary ~= "" then
            local sc = type(def.secondaryColor) == "table" and def.secondaryColor or nil
            local sr = sc and tonumber(sc.r) or 0.72
            local sg = sc and tonumber(sc.g) or 0.84
            local sb = sc and tonumber(sc.b) or 0.86
            local secX = hasMoreBadge and (self.width - 66) or (self.width - 10)
            self:drawTextRight(boundedText(def.secondary, 18, ""), secX, 47, sr, sg, sb, alpha * 0.94, UIFont.Tiny or UIFont.Small)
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

local function notificationID(definition, fallback)
    definition = type(definition) == "table" and definition or {}
    return boundedText(
        definition.id or definition.notificationID,
        192,
        fallback or ("actor-toast:" .. tostring(nowMs()))
    )
end

local function buildItem(definition, id)
    definition = type(definition) == "table" and definition or {}
    local item = {
        id = id,
        actorID = boundedText(definition.actorID or definition.actorId, 192, nil),
        name = boundedText(definition.name or definition.title, 96, definition.actorID or "Actor"),
        message = boundedText(definition.message, 180, ""),
        secondary = boundedText(definition.secondary, 96, nil),
        secondaryColor = type(definition.secondaryColor) == "table" and definition.secondaryColor or nil,
        portraitSpec = resolvePortrait(definition.portraitSpec or definition.actorID),
        factionBadge = type(definition.factionBadge) == "table" and definition.factionBadge or nil,
        persistent = definition.persistent == true,
        durationMs = math.max(0, tonumber(definition.durationMs) or Notifications.DISPLAY_MS),
        actions = {},
        createdAt = nowMs(),
    }
    for index = 1, math.min(#(definition.actions or {}), 2) do
        local action = definition.actions[index]
        if type(action) == "table"
            and tostring(action.label or "") ~= ""
            and type(action.callback or action.onSelect) == "function"
        then
            item.actions[#item.actions + 1] = {
                id = boundedText(action.id, 64, "action:" .. tostring(index)),
                label = boundedText(action.label, 32, "Action"),
                callback = action.callback or action.onSelect,
            }
        end
    end
    return item
end

function Notifications.InvokeAction(definition, index)
    definition = type(definition) == "table" and definition or {}
    index = tonumber(index)
    local action = index and definition.actions and definition.actions[index] or nil
    if type(action) ~= "table" or type(action.callback) ~= "function" then
        return false, "notification_action_unavailable"
    end
    local ok, accepted, reason = pcall(action.callback, definition)
    if not ok then
        print("[PsychopatzCore][WARN] actor_notification_action_failed id="
            .. tostring(definition.id or "") .. " error=" .. tostring(accepted))
        return false, "notification_action_callback_error"
    end
    if accepted == false then
        print("[PsychopatzCore][WARN] actor_notification_action_rejected id="
            .. tostring(definition.id or "") .. " reason=" .. tostring(reason or "rejected"))
        return false, reason or "notification_action_rejected"
    end
    return true, reason
end

function Notifications.Show(definition)
    definition = type(definition) == "table" and definition or {}
    local id = notificationID(definition)
    if Notifications.QueuedIDs[id] then
        return false, "duplicate"
    end
    local item = buildItem(definition, id)
    if item.persistent then
        Notifications.Stored[id] = item
    end
    if Notifications.Hidden or Notifications.MutedIDs[id] then
        return true, item
    end
    while #Notifications.Queue >= Notifications.MAX_QUEUE do
        local removed = table.remove(Notifications.Queue, 1)
        if removed and removed.id then
            Notifications.QueuedIDs[removed.id] = nil
        end
    end
    Notifications.Queue[#Notifications.Queue + 1] = item
    Notifications.QueuedIDs[id] = true
    Notifications.ShowNext()
    return true, item
end

function Notifications.Update(id, definition)
    id = notificationID({ id = id }, "")
    if id == "" then return false, "notification_id_required" end
    definition = type(definition) == "table" and definition or {}
    local item = buildItem(definition, id)
    if item.persistent then
        Notifications.Stored[id] = item
    end
    for index = 1, #Notifications.Queue do
        if tostring(Notifications.Queue[index].id or "") == id then
            Notifications.Queue[index] = item
            Notifications.QueuedIDs[id] = true
            Notifications.ShowNext()
            return true, item
        end
    end
    local card = findCardByID(id)
    if card then
        card:applyNotification(item)
        return true, item
    end
    return false, "notification_not_found"
end

function Notifications.UpdateSecondary(id, secondary, secondaryColor)
    id = notificationID({ id = id }, "")
    if id == "" then return false, "notification_id_required" end
    local text = boundedText(secondary, 96, nil)
    local color = type(secondaryColor) == "table" and secondaryColor or nil
    local updated = false
    local stored = Notifications.Stored[id]
    if stored then
        stored.secondary = text
        stored.secondaryColor = color
        updated = true
    end
    for index = 1, #Notifications.Queue do
        local q = Notifications.Queue[index]
        if tostring(q.id or "") == id then
            q.secondary = text
            q.secondaryColor = color
            updated = true
            break
        end
    end
    local card = findCardByID(id)
    if card and card.notification then
        card.notification.secondary = text
        card.notification.secondaryColor = color
        updated = true
    end
    return updated
end

function Notifications.ShowNext()
    if Notifications.Hidden or Notifications.Suppressed then return false end
    while #Notifications.ActiveCards < Notifications.MAX_VISIBLE and #Notifications.Queue >= 1 do
        local support = createCardSupport()
        if not support then return false, "ui_unavailable" end
        local definition = table.remove(Notifications.Queue, 1)
        local slotIndex = #Notifications.ActiveCards + 1
        local x, y = cardPosition(slotIndex)
        local card = support.Card:new(x, y, Notifications.CARD_W, Notifications.CARD_H)
        card.slotIndex = slotIndex
        card:initialise()
        card:instantiate()
        card:applyNotification(definition)
        card:addToUIManager()
        if card.setAlwaysOnTop then card:setAlwaysOnTop(true) end
        if card.bringToTop then card:bringToTop() end
        Notifications.ActiveCards[#Notifications.ActiveCards + 1] = card
    end
    reflowStack()
    return #Notifications.ActiveCards > 0
end

function Notifications.Dismiss(id, targetCard, permanent)
    id = tostring(id or "")
    if id == "" then return false end
    local found = false
    for index = #Notifications.Queue, 1, -1 do
        if tostring(Notifications.Queue[index].id or "") == id then
            table.remove(Notifications.Queue, index)
            found = true
        end
    end
    local card, cardIndex = findCardByID(id)
    if card then
        destroyCard(card)
        table.remove(Notifications.ActiveCards, cardIndex)
        found = true
    elseif targetCard then
        for i = #Notifications.ActiveCards, 1, -1 do
            if Notifications.ActiveCards[i] == targetCard then
                destroyCard(targetCard)
                table.remove(Notifications.ActiveCards, i)
                found = true
                break
            end
        end
    end
    if Notifications.QueuedIDs[id] then
        Notifications.QueuedIDs[id] = nil
        found = true
    end
    if permanent == true then
        if Notifications.Stored[id] ~= nil then found = true end
        Notifications.Stored[id] = nil
        Notifications.MutedIDs[id] = nil
    elseif Notifications.Stored[id] ~= nil then
        -- Keep persistent alerts in Stored so the player can reopen them on
        -- demand from the Command Hub instead of losing them forever.
        Notifications.MutedIDs[id] = true
    end
    reflowStack()
    if found then Notifications.ShowNext() end
    return found
end

function Notifications.Remove(id)
    return Notifications.Dismiss(id, nil, true)
end

function Notifications.GetPersistentCount()
    local count = 0
    for _ in pairs(Notifications.Stored) do
        count = count + 1
    end
    return count
end

function Notifications.IsStored(id)
    return Notifications.Stored[tostring(id or "")] ~= nil
end

function Notifications.IsMuted(id)
    return Notifications.MutedIDs[tostring(id or "")] == true
end

function Notifications.IsShown(id)
    local card = findCardByID(tostring(id or ""))
    return card ~= nil
end

function Notifications.SetSuppressed(suppressed)
    suppressed = suppressed == true
    if Notifications.Suppressed == suppressed then return true end
    Notifications.Suppressed = suppressed
    for i = 1, #Notifications.ActiveCards do
        local card = Notifications.ActiveCards[i]
        if card and card.setVisible then
            card:setVisible(not suppressed)
        end
    end
    if not suppressed and not Notifications.Hidden then
        Notifications.ShowNext()
    end
    return true
end

function Notifications.SetHidden(hidden)
    hidden = hidden == true
    Notifications.Hidden = hidden
    if hidden then
        for i = #Notifications.ActiveCards, 1, -1 do
            local card = Notifications.ActiveCards[i]
            local cid = card and card.notification and tostring(card.notification.id or "") or ""
            if cid ~= "" and Notifications.Stored[cid] then
                -- Re-queue persistent card on restore; don't drop it.
                Notifications.QueuedIDs[cid] = nil
            end
            destroyCard(card)
            Notifications.ActiveCards[i] = nil
        end
        Notifications.instance = nil
        return true
    end
    Notifications.RestoreAll()
    return true
end

function Notifications.RestoreAll()
    Notifications.Hidden = false
    Notifications.MutedIDs = {}
    for id, item in pairs(Notifications.Stored) do
        if not findCardByID(id) and not Notifications.QueuedIDs[id] then
            Notifications.Queue[#Notifications.Queue + 1] = item
            Notifications.QueuedIDs[id] = true
        end
    end
    Notifications.ShowNext()
    return #Notifications.ActiveCards
end

function Notifications.ToggleTray()
    local hasVisible = #Notifications.ActiveCards > 0
    local storedCount = Notifications.GetPersistentCount()
    if hasVisible and not Notifications.Hidden and storedCount <= #Notifications.ActiveCards then
        Notifications.SetHidden(true)
        return false
    end
    local anyMuted = false
    for id in pairs(Notifications.Stored) do
        if Notifications.MutedIDs[id] or not findCardByID(id) then
            anyMuted = true
            break
        end
    end
    if hasVisible and not Notifications.Hidden and not anyMuted then
        Notifications.SetHidden(true)
        return false
    end
    Notifications.RestoreAll()
    return true
end

function Notifications.Clear()
    Notifications.Queue = {}
    Notifications.QueuedIDs = {}
    Notifications.Stored = {}
    Notifications.MutedIDs = {}
    Notifications.Hidden = false
    for i = #Notifications.ActiveCards, 1, -1 do
        destroyCard(Notifications.ActiveCards[i])
        Notifications.ActiveCards[i] = nil
    end
    Notifications.instance = nil
    return true
end

-- Register a single toggle entry in the shared Core Command Hub so players
-- can hide/restore persistent nearby encounter cards on demand (works in
-- DTAbstract standalone AND alongside ProjectHoomans with zero duplication).
local function registerCommandHubToggle()
    local hub = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.CommandHub or nil
    if not hub or type(hub.RegisterButton) ~= "function" then return end
    if Notifications._hubButtonRegistered then return end
    Notifications._hubButtonRegistered = true
    hub.RegisterButton({
        id = "PsychopatzCore.nearby_notifications",
        source = "PsychopatzCore",
        order = 45,
        title = function()
            local count = Notifications.GetPersistentCount()
            local showing = #Notifications.ActiveCards > 0 and not Notifications.Hidden
            if count > 0 then
                return (showing and "Hide Nearby (" or "Show Nearby (") .. tostring(count) .. ")"
            end
            return showing and "Hide Alerts" or "Show Alerts"
        end,
        tooltip = "Toggle persistent nearby encounter cards on screen.",
        visible = function()
            return Notifications.GetPersistentCount() > 0 or #Notifications.ActiveCards > 0
        end,
        closeHub = false,
        onClick = function()
            Notifications.ToggleTray()
            if hub.Sync then hub.Sync() end
            return true
        end,
    })
end

registerCommandHubToggle()

return Notifications
