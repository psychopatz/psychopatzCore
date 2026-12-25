-- Sleek, compact, stackable floating HUD cards for actor notifications.
-- Provider-neutral vertical stack (up to MAX_VISIBLE simultaneous groups).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorNotifications = PsychopatzCore.ActorNotifications or {}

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
    local ok, Client = pcall(require, "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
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

Notifications.Internal = {
    nowMs = nowMs,
    boundedText = boundedText,
    saveAnchor = saveAnchor,
    reflowStack = reflowStack,
}

require "PsychopatzCore/UI/PsychopatzActorNotificationToast_Card"

local function notificationID(definition, fallback)
    definition = type(definition) == "table" and definition or {}
    return boundedText(definition.id or definition.notificationID, 192,
        fallback or ("actor-toast:" .. tostring(nowMs())))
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
        actions = {}, createdAt = nowMs(),
    }
    for index = 1, math.min(#(definition.actions or {}), 2) do
        local action = definition.actions[index]
        if type(action) == "table" and tostring(action.label or "") ~= ""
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
    if Notifications.QueuedIDs[id] then return false, "duplicate" end
    local item = buildItem(definition, id)
    if item.persistent then Notifications.Stored[id] = item end
    if Notifications.Hidden or Notifications.MutedIDs[id] then return true, item end
    while #Notifications.Queue >= Notifications.MAX_QUEUE do
        local removed = table.remove(Notifications.Queue, 1)
        if removed and removed.id then Notifications.QueuedIDs[removed.id] = nil end
    end
    Notifications.Queue[#Notifications.Queue + 1] = item
    Notifications.QueuedIDs[id] = true
    Notifications.ShowNext()
    return true, item
end

function Notifications.Update(id, definition)
    id = notificationID({ id = id }, "")
    if id == "" then return false, "notification_id_required" end
    local item = buildItem(type(definition) == "table" and definition or {}, id)
    if item.persistent then Notifications.Stored[id] = item end
    for index = 1, #Notifications.Queue do
        if tostring(Notifications.Queue[index].id or "") == id then
            Notifications.Queue[index] = item
            Notifications.QueuedIDs[id] = true
            Notifications.ShowNext()
            return true, item
        end
    end
    local card = findCardByID(id)
    if card then card:applyNotification(item); return true, item end
    return false, "notification_not_found"
end

function Notifications.UpdateSecondary(id, secondary, secondaryColor)
    id = notificationID({ id = id }, "")
    if id == "" then return false, "notification_id_required" end
    local text = boundedText(secondary, 96, nil)
    local color = type(secondaryColor) == "table" and secondaryColor or nil
    local updated = false
    local stored = Notifications.Stored[id]
    if stored then stored.secondary, stored.secondaryColor, updated = text, color, true end
    for index = 1, #Notifications.Queue do
        local q = Notifications.Queue[index]
        if tostring(q.id or "") == id then q.secondary, q.secondaryColor, updated = text, color, true; break end
    end
    local card = findCardByID(id)
    if card and card.notification then
        card.notification.secondary, card.notification.secondaryColor, updated = text, color, true
    end
    return updated
end

function Notifications.ShowNext()
    if Notifications.Hidden or Notifications.Suppressed then return false end
    while #Notifications.ActiveCards < Notifications.MAX_VISIBLE and #Notifications.Queue >= 1 do
        local support = Notifications.Internal.createCardSupport()
        if not support then return false, "ui_unavailable" end
        local definition = table.remove(Notifications.Queue, 1)
        local slotIndex = #Notifications.ActiveCards + 1
        local x, y = cardPosition(slotIndex)
        local card = support.Card:new(x, y, Notifications.CARD_W, Notifications.CARD_H)
        card.slotIndex = slotIndex
        card:initialise(); card:instantiate()
        card:applyNotification(definition); card:addToUIManager()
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
            table.remove(Notifications.Queue, index); found = true
        end
    end
    local card, cardIndex = findCardByID(id)
    if card then
        destroyCard(card); table.remove(Notifications.ActiveCards, cardIndex); found = true
    elseif targetCard then
        for i = #Notifications.ActiveCards, 1, -1 do
            if Notifications.ActiveCards[i] == targetCard then
                destroyCard(targetCard); table.remove(Notifications.ActiveCards, i); found = true; break
            end
        end
    end
    if Notifications.QueuedIDs[id] then Notifications.QueuedIDs[id] = nil; found = true end
    if permanent == true then
        if Notifications.Stored[id] ~= nil then found = true end
        Notifications.Stored[id] = nil
        Notifications.MutedIDs[id] = nil
    elseif Notifications.Stored[id] ~= nil then
        Notifications.MutedIDs[id] = true
    end
    reflowStack()
    if found then Notifications.ShowNext() end
    return found
end

function Notifications.Remove(id) return Notifications.Dismiss(id, nil, true) end
function Notifications.GetPersistentCount() local c = 0; for _ in pairs(Notifications.Stored) do c = c + 1 end; return c end
function Notifications.IsStored(id) return Notifications.Stored[tostring(id or "")] ~= nil end
function Notifications.IsMuted(id) return Notifications.MutedIDs[tostring(id or "")] == true end
function Notifications.IsShown(id) return findCardByID(tostring(id or "")) ~= nil end

function Notifications.SetSuppressed(suppressed)
    suppressed = suppressed == true
    if Notifications.Suppressed == suppressed then return true end
    Notifications.Suppressed = suppressed
    for i = 1, #Notifications.ActiveCards do
        local card = Notifications.ActiveCards[i]
        if card and card.setVisible then card:setVisible(not suppressed) end
    end
    if not suppressed and not Notifications.Hidden then Notifications.ShowNext() end
    return true
end

function Notifications.SetHidden(hidden)
    hidden = hidden == true
    Notifications.Hidden = hidden
    if hidden then
        for i = #Notifications.ActiveCards, 1, -1 do
            local card = Notifications.ActiveCards[i]
            local cid = card and card.notification and tostring(card.notification.id or "") or ""
            if cid ~= "" and Notifications.Stored[cid] then Notifications.QueuedIDs[cid] = nil end
            destroyCard(card); Notifications.ActiveCards[i] = nil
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
        Notifications.SetHidden(true); return false
    end
    local anyMuted = false
    for id in pairs(Notifications.Stored) do
        if Notifications.MutedIDs[id] or not findCardByID(id) then anyMuted = true; break end
    end
    if hasVisible and not Notifications.Hidden and not anyMuted then
        Notifications.SetHidden(true); return false
    end
    Notifications.RestoreAll()
    return true
end

function Notifications.Clear()
    Notifications.Queue, Notifications.QueuedIDs = {}, {}
    Notifications.Stored, Notifications.MutedIDs = {}, {}
    Notifications.Hidden = false
    for i = #Notifications.ActiveCards, 1, -1 do
        destroyCard(Notifications.ActiveCards[i]); Notifications.ActiveCards[i] = nil
    end
    Notifications.instance = nil
    return true
end

local function registerCommandHubToggle()
    local hub = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.CommandHub or nil
    if not hub or type(hub.RegisterButton) ~= "function" or Notifications._hubButtonRegistered then return end
    Notifications._hubButtonRegistered = true
    hub.RegisterButton({
        id = "PsychopatzCore.nearby_notifications", source = "PsychopatzCore", order = 45,
        title = function()
            local count = Notifications.GetPersistentCount()
            local showing = #Notifications.ActiveCards > 0 and not Notifications.Hidden
            if count > 0 then
                return (showing and "Hide Nearby (" or "Show Nearby (") .. tostring(count) .. ")"
            end
            return showing and "Hide Alerts" or "Show Alerts"
        end,
        tooltip = "Toggle persistent nearby encounter cards on screen.",
        visible = function() return Notifications.GetPersistentCount() > 0 or #Notifications.ActiveCards > 0 end,
        closeHub = false,
        onClick = function() Notifications.ToggleTray(); if hub.Sync then hub.Sync() end; return true end,
    })
end

registerCommandHubToggle()

return Notifications
