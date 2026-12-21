-- Core-owned unified headless inline conversation host.
--
-- Single reusable inline comms surface for ALL mods (standalone radio comms,
-- DynamicTrading, and ProjectHoomans nearby/NPC chat). Reuses
-- PsychopatzCore.Conversation.CreateHeadless + PsychopatzConversationMsgInput
-- + PsychopatzCore.Conversation.ActorInput + PsychopatzCore.TickBus.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Inline = Conversation.Inline or {}
Conversation.Inline = Inline

local DEFAULT_WIDTH = 460
local DEFAULT_HEIGHT = 120
local MAX_QUICK_REPLIES = 6
local MAX_TRANSCRIPT = 8
local TICK_SUB_ID = "PsychopatzCore.Conversation.Inline"

Inline.active = Inline.active or nil
Inline._tickRegistered = Inline._tickRegistered or false
Inline._savedPosition = Inline._savedPosition or nil
Inline._radioRelativeOffsets = Inline._radioRelativeOffsets or {}

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then
        return getPlayer()
    end
    return nil
end

local function screenBounds()
    local core = type(getCore) == "function" and getCore() or nil
    local w = core and type(core.getScreenWidth) == "function"
        and tonumber(core:getScreenWidth()) or 1280
    local h = core and type(core.getScreenHeight) == "function"
        and tonumber(core:getScreenHeight()) or 720
    return w, h
end

-- Safe display-text resolver shared by all inline consumers.
-- Plain literal strings are preserved verbatim when no translation key matches,
-- so fallback IDs (e.g. "stock_query", "DT.trade") are only used when the value
-- itself is nil or empty.
function Inline.ResolveText(value, fallback)
    local Text = Conversation.Text
    if type(value) == "table" then
        local fb = value.fallback or value.text or fallback or ""
        if Text and type(Text.Resolve) == "function" then
            local out = Text.Resolve(value, fb)
            if out ~= nil and tostring(out) ~= "" then
                return tostring(out)
            end
        end
        return tostring(fb)
    end
    if value ~= nil then
        local str = tostring(value)
        if str ~= "" then
            if Text and type(Text.Resolve) == "function" then
                local out = Text.Resolve(str, str)
                if out ~= nil and tostring(out) ~= "" then
                    return tostring(out)
                end
            end
            return str
        end
    end
    return tostring(fallback or "")
end

local function normalizeMode(spec)
    local ctx = type(spec) == "table" and type(spec.context) == "table"
        and spec.context or nil
    return tostring(
        (type(spec) == "table" and spec.mode)
        or (ctx and (ctx.mode or ctx.conversationMode))
        or ""
    )
end

local function resolveChannelFreqKhz(spec)
    local ctx = type(spec) == "table" and type(spec.context) == "table"
        and spec.context or nil
    local raw = (type(spec) == "table" and spec.channelFreqKhz)
        or (ctx and ctx.channelFreqKhz)
    local num = tonumber(raw)
    if num and num > 0 then
        -- Accept either kHz (e.g. 94200) or MHz (e.g. 94.2)
        if num < 1000 then return math.floor(num * 1000 + 0.5) end
        return math.floor(num + 0.5)
    end
    return nil
end

local function formatTitle(spec, speakerName, isRadio)
    if type(spec) == "table" and spec.inlineTitle and tostring(spec.inlineTitle) ~= "" then
        return tostring(spec.inlineTitle)
    end
    if isRadio then
        local freqKhz = resolveChannelFreqKhz(spec)
        local tag = nil
        local sig = type(spec) == "table" and (spec.signalInfo or (spec.context and spec.context.signalInfo)) or nil
        if type(sig) == "table" then
            local parts = {}
            if tonumber(sig.bars) then
                parts[#parts + 1] = tostring(math.floor(tonumber(sig.bars))) .. "/4"
            end
            if sig.bearing and tostring(sig.bearing) ~= "" and tostring(sig.bearing) ~= "HERE" then
                parts[#parts + 1] = tostring(sig.bearing)
            end
            if sig.distBand and tostring(sig.distBand) ~= "" then
                parts[#parts + 1] = tostring(sig.distBand)
            end
            if sig.quality and (tostring(sig.quality) == "WEAK" or tostring(sig.quality) == "DEGRADED") then
                parts[#parts + 1] = tostring(sig.quality)
            end
            if #parts > 0 then
                tag = "[" .. table.concat(parts, " ") .. "]"
            end
        end
        if freqKhz then
            if tag then
                return string.format("CH %.1f %s  %s", freqKhz / 1000, tag, speakerName)
            end
            return string.format("CH %.1f  %s", freqKhz / 1000, speakerName)
        end
        if tag then
            return "RADIO " .. tag .. "  " .. speakerName
        end
        return "RADIO  " .. speakerName
    end
    return speakerName
end

local function speakOverhead(state, player, speakerKind, speakerName, text)
    if state and state.spec and type(state.spec.onSpeakOverhead) == "function" then
        pcall(state.spec.onSpeakOverhead, player, speakerKind, speakerName, text, state.isRadio)
        return
    end
    if not player or type(player.Say) ~= "function" then return end
    text = tostring(text or "")
    if text == "" then return end
    if speakerKind == "player" then
        pcall(player.Say, player, text)
        return
    end
    local prefix = state and state.isRadio
        and ("[Radio - " .. tostring(speakerName or "Signal") .. "] ")
        or ("[" .. tostring(speakerName or "Contact") .. "] ")
    pcall(player.Say, player, prefix .. text)
end

local function isFarewellChoice(id, choice, src)
    return src.semanticRole == "farewell"
        or src.isFarewell == true
        or src.variant == "danger"
        or choice.close == true
        or tostring(id or "") == "goodbye"
end

local function buildQuickReplies(choices, maxReplies)
    local limit = math.max(1, tonumber(maxReplies) or MAX_QUICK_REPLIES)
    local regular = {}
    local farewell = nil
    for i = 1, #(choices or {}) do
        local choice = choices[i]
        if type(choice) == "table" then
            local id = tostring(choice.id or tostring(i))
            local label = Inline.ResolveText(choice.text, id)
            local src = type(choice.source) == "table" and choice.source or choice
            local row = {
                id = id,
                label = label,
                enabled = choice.enabled ~= false,
                tooltip = choice.tooltip,
                semanticRole = src.semanticRole,
                isFarewell = isFarewellChoice(id, choice, src),
                variant = src.variant,
                _choice = choice,
            }
            if row.isFarewell and not farewell then
                farewell = row
            elseif #regular < (farewell and (limit - 1) or limit) then
                regular[#regular + 1] = row
            end
        end
    end
    -- Always keep farewell / hang-up visible so players are never trapped
    -- without an exit pill even when many topic choices exist.
    local rows = {}
    local regLimit = farewell and math.max(0, limit - 1) or limit
    for i = 1, math.min(#regular, regLimit) do
        rows[#rows + 1] = regular[i]
    end
    if farewell then
        rows[#rows + 1] = farewell
    end
    return rows
end

local function resolveSpeakerLabel(spec, isRadio)
    if type(spec) == "table" then
        local ctx = type(spec.context) == "table" and spec.context or nil
        local know = type(spec.knowledge) == "table" and spec.knowledge or nil
        if know and know.nameKnown ~= true then
            local role = tostring(spec.role or (ctx and ctx.role) or "")
            local roleLabel = (role == "guard" or role == "caravan_guard") and "Guard"
                or (role == "merchant" and "Merchant") or nil
            if (know.roleKnown == true or (ctx and ctx.roleKnown == true)) and roleLabel then
                return "Stranger | " .. roleLabel
            end
            return "Stranger"
        end
        if know and know.nameKnown == true and know.knownName and tostring(know.knownName) ~= "" then
            return tostring(know.knownName)
        end
        if spec.publicName and tostring(spec.publicName) ~= "" then
            return tostring(spec.publicName)
        end
        if ctx and ctx.publicName and tostring(ctx.publicName) ~= "" then
            return tostring(ctx.publicName)
        end
        if spec.npcName and tostring(spec.npcName) ~= "" then
            return tostring(spec.npcName)
        end
        if ctx and ctx.npcName and tostring(ctx.npcName) ~= "" then
            return tostring(ctx.npcName)
        end
    end
    return isRadio and "Radio Contact" or "Contact"
end

local function radioSkinKey(win)
    if win and win.skin and win.skin.id and tostring(win.skin.id) ~= "" then
        return tostring(win.skin.id)
    end
    if win and win.context and win.context.fullType and tostring(win.context.fullType) ~= "" then
        return tostring(win.context.fullType)
    end
    return "default"
end

local function radioBodyRect(win)
    if not win then return nil end
    if type(win.visibleBodyRect) == "function" then
        local r = win:visibleBodyRect()
        if type(r) == "table" and tonumber(r.x) and tonumber(r.y) then
            return r
        end
    end
    if win.getX and win.getY then
        return {
            x = tonumber(win:getX()) or 0,
            y = tonumber(win:getY()) or 0,
            w = tonumber(win.getWidth and win:getWidth() or win.width) or 300,
            h = tonumber(win.getHeight and win:getHeight() or win.height) or 420,
        }
    end
    return nil
end

local function positionPart(part, forceAnchor, state)
    if not part then return end
    local sw, sh = screenBounds()
    local w = tonumber(part.width) or DEFAULT_WIDTH
    local h = tonumber(part.height) or DEFAULT_HEIGHT
    local actualW = math.max(w, tonumber(part.getWidth and part:getWidth()) or w)
    local actualH = math.max(h, tonumber(part.getHeight and part:getHeight()) or h)
    if state and state.isRadio then
        -- Always keep radio inline comms anchored relative to the visible
        -- radio body so dragging the radio carries the box on the same frame
        -- and user repositioning persists as a relative offset per device skin.
        local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
        local win = radioOS and type(radioOS.GetOpenWindow) == "function"
            and radioOS.GetOpenWindow(0) or nil
        local body = (win and not win._closed) and radioBodyRect(win) or nil
        if body then
            local key = radioSkinKey(win)
            local offset = Inline._radioRelativeOffsets
                and Inline._radioRelativeOffsets[key] or nil
            local x, y
            if offset and tonumber(offset.dx) and tonumber(offset.dy) then
                x = body.x + math.floor(tonumber(offset.dx) + 0.5)
                y = body.y + math.floor(tonumber(offset.dy) + 0.5)
            else
                local gap = 6
                if (body.x + body.w + gap + actualW + 8) <= sw then
                    x = body.x + body.w + gap
                elseif (body.x - gap - actualW) >= 8 then
                    x = body.x - gap - actualW
                else
                    x = math.floor(body.x + (body.w - actualW) * 0.5)
                    y = math.max(12, body.y - actualH - gap)
                end
                if not y then
                    -- Align vertical center with the radio LCD when available so
                    -- walkies with tall antennas dock cleanly beside the screen.
                    local lcd = type(win.screenRect) == "function" and win:screenRect() or nil
                    if type(lcd) == "table" and tonumber(lcd.y) and tonumber(lcd.h) then
                        local winY = tonumber(win.getY and win:getY() or win.y) or body.y
                        local lcdCenterY = winY + lcd.y + lcd.h * 0.5
                        y = math.floor(lcdCenterY - actualH * 0.5)
                    else
                        y = math.floor(body.y + (body.h - actualH) * 0.5)
                    end
                end
            end
            x = math.max(8, math.min(sw - actualW - 8, x))
            y = math.max(8, math.min(sh - actualH - 8, y))
            state._lastRadioRect = {
                x = body.x, y = body.y, w = body.w, h = body.h,
                pw = actualW, ph = actualH,
            }
            if type(part.setX) == "function" then part:setX(x) end
            if type(part.setY) == "function" then part:setY(y) end
            return
        end
    end
    if part.userMoved == true and not forceAnchor then
        local x = math.max(8, math.min(sw - actualW - 8, tonumber(part.getX and part:getX() or part.x) or 0))
        local y = math.max(8, math.min(sh - actualH - 8, tonumber(part.getY and part:getY() or part.y) or 0))
        if type(part.setX) == "function" then part:setX(x) end
        if type(part.setY) == "function" then part:setY(y) end
        return
    end
    local saved = Inline._savedPosition
    local x, y
    if saved and tonumber(saved.x) and tonumber(saved.y) then
        x = math.max(8, math.min(sw - actualW - 8, math.floor(tonumber(saved.x))))
        y = math.max(8, math.min(sh - actualH - 8, math.floor(tonumber(saved.y))))
    end
    if not x or not y then
        x = math.max(16, math.floor((sw - actualW) * 0.5))
        y = math.max(24, math.floor(sh - actualH - 104))
    end
    if type(part.setX) == "function" then part:setX(x) end
    if type(part.setY) == "function" then part:setY(y) end
end

function Inline.SyncToRadio(win)
    local active = Inline.active
    if not active or not active.isRadio or not active.part then return false end
    if active.part._headerDragging or active.part.dragging then return false end
    local body = (win and not win._closed) and radioBodyRect(win) or nil
    if not body then return false end
    local pw = tonumber(active.part.getWidth and active.part:getWidth() or active.part.width) or DEFAULT_WIDTH
    local ph = tonumber(active.part.getHeight and active.part:getHeight() or active.part.height) or DEFAULT_HEIGHT
    local prev = active._lastRadioRect
    if prev and prev.x == body.x and prev.y == body.y
        and prev.w == body.w and prev.h == body.h
        and prev.pw == pw and prev.ph == ph
    then
        return false
    end
    positionPart(active.part, false, active)
    return true
end

local function destroyPart(part)
    if not part then return end
    if type(part.blurInput) == "function" then
        pcall(part.blurInput, part)
    elseif part.entry and type(part.entry.unfocus) == "function" then
        pcall(part.entry.unfocus, part.entry)
    end
    if type(part.setVisible) == "function" then
        pcall(part.setVisible, part, false)
    end
    if type(part.removeFromUIManager) == "function" then
        pcall(part.removeFromUIManager, part)
    end
end

local function appendTranscript(state, kind, name, text)
    if not state or tostring(text or "") == "" then return end
    local list = state.transcript or {}
    list[#list + 1] = {
        speaker = kind,
        name = name,
        text = text,
    }
    while #list > MAX_TRANSCRIPT do
        table.remove(list, 1)
    end
    state.transcript = list
end

local function detachTickHook()
    local bus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if bus and type(bus.Unsubscribe) == "function" then
        bus.Unsubscribe(TICK_SUB_ID)
        Inline._tickRegistered = false
    end
end

function Inline.Close(reason)
    local active = Inline.active
    if not active then return false end
    Inline.active = nil
    detachTickHook()
    destroyPart(active.part)
    if active.host and active.host.closed ~= true
        and type(active.host.close) == "function"
    then
        pcall(active.host.close, active.host, reason or "inline_closed")
    end
    if active.spec and type(active.spec.onInlineClose) == "function" then
        pcall(active.spec.onInlineClose, reason or "inline_closed", active)
    end
    return true
end

function Inline.GetActive()
    return Inline.active
end

function Inline.IsActive()
    return Inline.active ~= nil and Inline.active.part ~= nil
end

function Inline.RefreshTitle()
    local active = Inline.active
    if not active or not active.part then return false end
    active.speakerName = resolveSpeakerLabel(active.spec, active.isRadio)
    local titleText = formatTitle(active.spec, active.speakerName, active.isRadio)
    active.part.title = { fallback = titleText }
    active.part._refreshDirty = true
    active.dirty = true
    return true
end

local function onTick()
    local active = Inline.active
    if not active then
        detachTickHook()
        return
    end
    if active.spec and type(active.spec.onInlineTick) == "function" then
        local ok, keepOpen = pcall(active.spec.onInlineTick, active)
        if ok and keepOpen == false then
            Inline.Close("adapter_closed")
            return
        end
    end
    local host = active.host
    if not host or host.closed == true then
        Inline.Close("session_closed")
        return
    end
    if type(host.updateLifecycle) == "function" then
        pcall(host.updateLifecycle, host)
    end
    if host.closed == true then
        Inline.Close("lifecycle_closed")
        return
    end
    if host.session and type(host.session.update) == "function" then
        pcall(host.session.update, host.session)
    end
    if active.isRadio then
        -- Parity with Radio OS close: hiding, closing, or breaking the radio
        -- immediately dismisses the inline radio conversation, and dragging
        -- the radio carries the docked chat box along with it.
        local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
        local win = radioOS and type(radioOS.GetOpenWindow) == "function"
            and radioOS.GetOpenWindow(0) or nil
        local hidden = (not win)
            or win._closed == true
            or win.presentationState == "hidden"
            or win.presentationState == "hiding"
            or (win.isVisible and win:isVisible() == false)
            or (win.context and win.context.powered == false)
        if hidden then
            Inline.Close("radio_hidden")
            return
        end
        Inline.SyncToRadio(win)
    end
    if active.spec and type(active.spec.refreshPresentation) == "function" then
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
        if now == 0 or (now - (active._lastPresRefreshAt or 0)) >= 500 then
            active._lastPresRefreshAt = now
            local okP, refreshed = pcall(active.spec.refreshPresentation, active.host)
            if okP and type(refreshed) == "table" then
                active.spec.knowledge = refreshed.knowledge or active.spec.knowledge
                active.spec.knowledgeKey = refreshed.knowledgeKey or active.spec.knowledgeKey
                active.spec.publicName = refreshed.publicName or active.spec.publicName
                Inline.RefreshTitle()
                if active.host and active.host.session
                    and active.host.session.busy ~= true
                    and type(active.host.session.setChoices) == "function"
                then
                    local curNodeID = active.host.session.currentNodeID or "landing"
                    local nextNode = type(refreshed.nodes) == "table" and refreshed.nodes[curNodeID] or nil
                    if nextNode and nextNode.choices then
                        active.host.session.currentNode = nextNode
                        pcall(active.host.session.setChoices, active.host.session, nextNode.choices)
                    end
                end
            end
        end
    end
    if active.dirty and active.part
        and type(active.part.refreshControls) == "function"
    then
        active.dirty = false
        active.part._refreshDirty = true
        pcall(active.part.refreshControls, active.part, true)
        positionPart(active.part, false, active)
    end
end

local function ensureTickHook()
    local bus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if bus and type(bus.Subscribe) == "function" then
        bus.Subscribe(TICK_SUB_ID, onTick, {
            isActive = function() return Inline.active ~= nil end,
            safeBoundary = true,
            priority = 120,
        })
        Inline._tickRegistered = true
        return
    end
    if Inline._tickRegistered then return end
    if Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(onTick)
        Inline._tickRegistered = true
    end
end

function Inline.Open(spec)
    spec = type(spec) == "table" and spec or {}
    if type(Conversation.CreateHeadless) ~= "function" then
        return nil, "headless_conversation_unavailable"
    end
    if type(PsychopatzConversationMsgInput) ~= "table" then
        pcall(require, "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput")
    end
    if not Conversation.ActorInput then
        pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput")
    end
    if type(PsychopatzConversationMsgInput) ~= "table"
        or type(PsychopatzConversationMsgInput.new) ~= "function"
    then
        return nil, "inline_input_widget_unavailable"
    end

    -- Mutual exclusion: never allow full conversation and inline bar at once.
    if Conversation.instance and type(Conversation.instance.close) == "function" then
        pcall(Conversation.instance.close, Conversation.instance, "inline_opened")
    end
    Inline.Close("replaced")

    local host = spec.existingHost or Conversation.CreateHeadless(spec)
    if not host or host.closed == true or not host.session then
        return nil, host and host.lifecycleError or "headless_host_failed"
    end

    local mode = normalizeMode(spec)
    local isRadio = (mode == "radio")
    local speakerName = resolveSpeakerLabel(spec, isRadio)
    local state = {
        host = host,
        part = nil,
        spec = spec,
        mode = mode,
        isRadio = isRadio,
        speakerName = speakerName,
        quickReplies = {},
        transcript = {},
        lastStatus = "",
        dirty = false,
    }

    local baseAddMessage = host.historyPart and host.historyPart.addMessage
    if host.historyPart then
        function host.historyPart:addMessage(message)
            if type(baseAddMessage) == "function" then
                baseAddMessage(self, message)
            end
            if type(message) ~= "table" then return end
            local text = tostring(message.text or Inline.ResolveText(message.payload, ""))
            if text == "" then return end
            local kind = tostring(message.speaker or "npc")
            local currentLabel = resolveSpeakerLabel(state.spec, state.isRadio)
            state.speakerName = currentLabel
            local name = (kind == "player")
                and tostring(message.speakerName or "You")
                or currentLabel
            appendTranscript(state, kind, name, text)
            if kind ~= "player" then
                state.lastStatus = name .. ": " .. text
            end
            speakOverhead(state, currentPlayer(), kind, name, text)
            state.dirty = true
        end
    end

    local baseSetChoices = host.choicesPart and host.choicesPart.setChoices
    if host.choicesPart then
        function host.choicesPart:setChoices(choices)
            if type(baseSetChoices) == "function" then
                baseSetChoices(self, choices)
            end
            state.quickReplies = buildQuickReplies(choices, spec.maxQuickReplies)
            state.dirty = true
        end
    end

    local titleText = formatTitle(spec, speakerName, isRadio)
    local onExpand = nil
    if type(spec.onExpandFullView) == "function" then
        onExpand = function()
            local expandFn = spec.onExpandFullView
            Inline.Close("expanded_full_view")
            expandFn()
        end
    end

    local function emitRadioTransmit(value)
        if isRadio then
            local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
            local win = radioOS and type(radioOS.GetOpenWindow) == "function"
                and radioOS.GetOpenWindow(0) or nil
            if win and type(win.pulseTransmit) == "function" then
                pcall(win.pulseTransmit, win, 450)
            end
            local signals = radioOS and radioOS.Signals or nil
            local ctx = win and win.context or nil
            if ctx and signals then
                if type(signals.EmitRadioNoise) == "function" then
                    pcall(signals.EmitRadioNoise, ctx, "transmit")
                end
                if type(signals.DrainBattery) == "function" then
                    pcall(signals.DrainBattery, ctx, 0.004)
                end
            end
        end
        if type(spec.onTransmit) == "function" then
            pcall(spec.onTransmit, value, state)
        end
    end

    local part = PsychopatzConversationMsgInput:new(
        0, 0,
        tonumber(spec.inlineWidth) or DEFAULT_WIDTH,
        tonumber(spec.inlineHeight) or DEFAULT_HEIGHT,
        {
            owner = host,
            partID = "msgInput",
            title = { fallback = titleText },
            quickReplyLayout = spec.quickReplyLayout or "pills",
            maxTranscriptLines = spec.maxTranscriptLines or 4,
            draggable = spec.draggable ~= false,
            onDragged = function(dragPart, nx, ny)
                if state.isRadio then
                    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
                    local win = radioOS and type(radioOS.GetOpenWindow) == "function"
                        and radioOS.GetOpenWindow(0) or nil
                    local body = (win and not win._closed) and radioBodyRect(win) or nil
                    if body then
                        dragPart.userMoved = false
                        Inline._radioRelativeOffsets[radioSkinKey(win)] = {
                            dx = (tonumber(nx) or 0) - body.x,
                            dy = (tonumber(ny) or 0) - body.y,
                        }
                        local pw = tonumber(dragPart.getWidth and dragPart:getWidth() or dragPart.width) or DEFAULT_WIDTH
                        local ph = tonumber(dragPart.getHeight and dragPart:getHeight() or dragPart.height) or DEFAULT_HEIGHT
                        state._lastRadioRect = {
                            x = body.x, y = body.y, w = body.w, h = body.h,
                            pw = pw, ph = ph,
                        }
                        return
                    end
                end
                Inline._savedPosition = { x = nx, y = ny }
            end,
            submit = function(owner, value, widget)
                if type(spec.onInlineSubmit) == "function" then
                    local ok, err = spec.onInlineSubmit(owner, value, widget, state)
                    if ok ~= false then
                        emitRadioTransmit(value)
                    end
                    state.dirty = true
                    return ok, err
                end
                local Input = Conversation.ActorInput
                if not Input or type(Input.Submit) ~= "function" then
                    return false, "actor_input_unavailable"
                end
                local ok, err = Input.Submit(owner, value, widget)
                if ok ~= false then
                    emitRadioTransmit(value)
                end
                state.dirty = true
                return ok, err
            end,
            getState = function(owner)
                local interactive = owner
                    and type(owner.isConversationInteractive) == "function"
                    and owner:isConversationInteractive() == true or false
                local replies = state.quickReplies
                if type(spec.getInlineQuickReplies) == "function" then
                    local override = spec.getInlineQuickReplies(owner, state)
                    if type(override) == "table" then replies = override end
                end
                return {
                    visible = owner ~= nil and owner.closed ~= true,
                    enabled = interactive,
                    statusText = state.lastStatus,
                    transcript = state.transcript,
                    quickReplies = replies,
                    sendKey = "UI_PsychopatzConversation_LLM_Send",
                }
            end,
            resolveText = function(key, fallback)
                return Inline.ResolveText(key, fallback)
            end,
            maxInputLength = tonumber(spec.maxInputLength) or 4000,
            submitOnEnter = true,
            maxInputLines = 4,
            maxInputHeight = 96,
            modeButtons = spec.modeButtons,
            initialMode = spec.initialMode,
            onModeChanged = spec.onModeChanged,
            toggleButton = spec.toggleButton,
            initialToggleValue = spec.initialToggleValue,
            onToggleChanged = spec.onToggleChanged,
            onPrevTarget = spec.onPrevTarget,
            onNextTarget = spec.onNextTarget,
            showClose = true,
            closeTitle = "X",
            onExpand = onExpand,
            onClose = function()
                Inline.Close("user_closed")
            end,
            onQuickReply = function(_, choiceID)
                if type(spec.onInlineQuickReply) == "function" then
                    local handled = spec.onInlineQuickReply(host, choiceID, state)
                    if handled ~= false then
                        emitRadioTransmit(choiceID)
                    end
                    state.dirty = true
                    if host.closed == true and Inline.active == state then
                        Inline.Close("choice_closed")
                    end
                    return handled
                end
                if not host or host.closed == true or not host.session then
                    return false
                end
                if type(host.isConversationInteractive) == "function"
                    and not host:isConversationInteractive()
                then
                    return false
                end
                local matched = nil
                for i = 1, #(state.quickReplies or {}) do
                    local row = state.quickReplies[i]
                    if tostring(row.id or "") == tostring(choiceID or "") then
                        matched = row
                        break
                    end
                end
                if not matched or matched.enabled == false or not matched._choice then
                    return false
                end
                local selected = host.session:selectChoice(matched._choice)
                if selected ~= false then
                    emitRadioTransmit(choiceID)
                end
                state.dirty = true
                if host.closed == true and Inline.active == state then
                    Inline.Close("choice_closed")
                end
                return selected ~= false
            end,
        }
    )

    if not part then
        if not spec.existingHost then host:close("widget_create_failed") end
        return nil, "inline_input_widget_unavailable"
    end

    state.part = part
    Inline.active = state

    if type(part.initialise) == "function" then part:initialise() end
    if type(part.instantiate) == "function" then part:instantiate() end
    if type(part.addToUIManager) == "function" then part:addToUIManager() end
    if type(part.setReveal) == "function" then part:setReveal(1) end
    if type(part.setAlwaysOnTop) == "function" then part:setAlwaysOnTop(true) end
    positionPart(part, true, state)

    if not spec.existingHost and type(host.session.start) == "function" then
        host.session:start()
    end

    if type(part.refreshControls) == "function" then
        part._refreshDirty = true
        part:refreshControls(true)
    end
    positionPart(part, false, state)
    if type(part.bringToTop) == "function" then part:bringToTop() end
    if part.entry and type(part.entry.focus) == "function" then
        pcall(part.entry.focus, part.entry)
    end

    ensureTickHook()
    return host
end

Conversation.OpenInline = Inline.Open
Conversation.CloseInline = Inline.Close
Conversation.GetInline = Inline.GetActive

return Inline
