-- Core-owned unified headless inline conversation presentation shell.
--
-- Single reusable compact MsgInput surface for ALL mods (standalone radio
-- comms, DynamicTrading, and ProjectHoomans nearby/NPC chat). Delegates
-- session, active-host registry, event-driven dirty refresh, busy-safe choice
-- updates, and speaker-label resolution to PsychopatzConversationHost.
-- Zero hardcoded gameplay role strings; zero idle polling.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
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

local function resolveSurfaceProfile(spec, channel)
    local explicit = type(spec) == "table" and spec.surfaceProfile or nil
    if explicit == "radio" or explicit == "world" then
        return explicit
    end
    if channel and channel.isRemote == true then
        return "radio"
    end
    return "world"
end

local function formatTitle(spec, channel, speakerName, isRadio)
    if type(spec) == "table" and spec.inlineTitle ~= nil then
        if type(spec.inlineTitle) == "table" then
            return spec.inlineTitle
        end
        if tostring(spec.inlineTitle) ~= "" then
            return tostring(spec.inlineTitle)
        end
    end
    if not isRadio then
        return speakerName
    end
    local freqKhz = channel and channel.freqKhz or nil
    local tag = nil
    local sig = type(spec) == "table"
        and (spec.signalInfo or (spec.context and spec.context.signalInfo)) or nil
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
        if sig.quality and (string.upper(tostring(sig.quality)) == "WEAK" or string.upper(tostring(sig.quality)) == "DEGRADED") then
            parts[#parts + 1] = string.upper(tostring(sig.quality))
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

local function speakOverhead(state, player, speakerKind, speakerName, text)
    local spec = state and state.host and state.host.spec or (state and state.spec or nil)
    if spec and type(spec.onSpeakOverhead) == "function" then
        pcall(spec.onSpeakOverhead, player, speakerKind, speakerName, text, state.isRadio)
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
        local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
        local win = radioOS and type(radioOS.GetOpenWindow) == "function"
            and radioOS.GetOpenWindow(0) or nil
        local body = (win and not win._closed) and radioBodyRect(win) or nil
        if body then
            local x, y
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
                local lcd = type(win.screenRect) == "function" and win:screenRect() or nil
                if type(lcd) == "table" and tonumber(lcd.y) and tonumber(lcd.h) then
                    local winY = tonumber(win.getY and win:getY() or win.y) or body.y
                    local lcdCenterY = winY + lcd.y + lcd.h * 0.5
                    y = math.floor(lcdCenterY - actualH * 0.5)
                else
                    y = math.floor(body.y + (body.h - actualH) * 0.5)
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
    local spec = state and state.host and state.host.spec or nil
    if spec and type(spec.resolveInlinePosition) == "function" then
        local ok, px, py = pcall(spec.resolveInlinePosition, part, actualW, actualH, sw, sh, state)
        if ok and tonumber(px) and tonumber(py) then
            if type(part.setX) == "function" then part:setX(math.max(8, math.min(sw - actualW - 8, math.floor(px)))) end
            if type(part.setY) == "function" then part:setY(math.max(8, math.min(sh - actualH - 8, math.floor(py)))) end
            return
        end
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
    if not state or tostring(text or "") == "" then return false end
    local list = state.transcript or {}
    local last = list[#list]
    if last and last.speaker == kind and last.name == name and last.text == text then
        return false
    end
    list[#list + 1] = {
        speaker = kind,
        name = name,
        text = text,
    }
    while #list > MAX_TRANSCRIPT do
        table.remove(list, 1)
    end
    state.transcript = list
    if state.host then state.host._transcript = list end
    return true
end

local function detachTickHook()
    local bus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if bus and type(bus.Unsubscribe) == "function" then
        bus.Unsubscribe(TICK_SUB_ID)
        Inline._tickRegistered = false
    end
end

local function syncTitleForState(state)
    if not state or not state.part or not state.host then return false end
    state.speakerName = state.host:resolveSpeakerLabel()
    local titleVal = formatTitle(state.host.spec, state.host.channel, state.speakerName, state.isRadio)
    state.part.title = type(titleVal) == "table" and titleVal or { fallback = titleVal }
    state.part._refreshDirty = true
    state.dirty = true
    return true
end

function Inline.Close(reason)
    local active = Inline.active
    if not active then return false end
    Inline.active = nil
    detachTickHook()
    destroyPart(active.part)
    local spec = active.host and active.host.spec or active.spec
    if active.host and active.host.closed ~= true
        and type(active.host.close) == "function"
    then
        pcall(active.host.close, active.host, reason or "inline_closed")
    end
    if spec and type(spec.onInlineClose) == "function" then
        pcall(spec.onInlineClose, reason or "inline_closed", active)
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
    return syncTitleForState(active)
end

local function tickRadioProfile(active)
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
        return false
    end
    -- Auto-sign-off cleanly when the player twists the physical TUNE knob
    -- off the active channel frequency so chat never desyncs from the LCD.
    local channelFreq = active.host and active.host.channel
        and tonumber(active.host.channel.freqKhz) or nil
    if channelFreq and channelFreq > 0 and type(win.readRadioTelemetry) == "function" then
        local info = win:readRadioTelemetry()
        local curFreq = tonumber(info and info.freq)
        if curFreq and curFreq > 0 and math.abs(curFreq - channelFreq) >= 50 then
            speakOverhead(active, currentPlayer(), "npc", active.speakerName or "Signal", "...*kssht*")
            Inline.Close("radio_tuned_away")
            return false
        end
    end
    Inline.SyncToRadio(win)
    return true
end

local function onTick()
    local active = Inline.active
    if not active then
        detachTickHook()
        return
    end
    local host = active.host
    local spec = host and host.spec or active.spec
    if spec and type(spec.onInlineTick) == "function" then
        local ok, keepOpen = pcall(spec.onInlineTick, active)
        if ok and keepOpen == false then
            Inline.Close("adapter_closed")
            return
        end
    end
    if not host or host.closed == true then
        Inline.Close("session_closed")
        return
    end
    host:tick()
    if host.closed == true then
        Inline.Close("lifecycle_closed")
        return
    end
    if active.isRadio and not tickRadioProfile(active) then
        return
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

local function emitRadioTransmit(isRadio, spec, value, state)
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
    if spec and type(spec.onTransmit) == "function" then
        pcall(spec.onTransmit, value, state)
    end
end

function Inline.Open(spec)
    spec = type(spec) == "table" and spec or {}
    if not Conversation.Host or type(Conversation.Host.New) ~= "function" then
        pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversationHost")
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

    local resolvedChannel = Channel.Resolve(spec)
    local surfaceProfile = resolveSurfaceProfile(spec, resolvedChannel)
    local isRadio = (surfaceProfile == "radio")
    local surface = isRadio and "inline_radio" or "inline_world"

    local state = {
        host = nil,
        part = nil,
        spec = spec,
        surfaceProfile = surfaceProfile,
        isRadio = isRadio,
        speakerName = "Stranger",
        quickReplies = {},
        transcript = {},
        lastStatus = "",
        dirty = false,
    }

    local host = spec.existingHost or Conversation.Host.New(spec, {
        surface = surface,
        onEvent = function(eventName)
            if eventName == "spec_refreshed" or eventName == "snapshot_changed" then
                state.spec = state.host and state.host.spec or state.spec
                syncTitleForState(state)
            end
        end,
    })
    if not host or host.closed == true or not host.session then
        return nil, host and host.lifecycleError or "headless_host_failed"
    end
    state.host = host
    if spec.existingHost then
        host._onEvent = function(eventName)
            if eventName == "spec_refreshed" or eventName == "snapshot_changed" then
                state.spec = state.host and state.host.spec or state.spec
                syncTitleForState(state)
            end
        end
        host.surface = surface
        if host.channel then host.channel.surface = surface end
    end
    state.spec = host.spec
    state.speakerName = host:resolveSpeakerLabel()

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
            local currentLabel = host:resolveSpeakerLabel()
            state.speakerName = currentLabel
            local name
            if kind == "player" then
                name = tostring(message.speakerName or "You")
            else
                local primaryID = tostring(
                    (host.session and host.session.npcID)
                    or (host.spec and host.spec.npcID)
                    or ""
                )
                local msgID = tostring(message.speakerID or message.npcUUID or "")
                local isOtherSpeaker = msgID ~= "" and primaryID ~= "" and msgID ~= primaryID
                if (isOtherSpeaker or message.ambient == true)
                    and type(message.speakerName) == "string" and message.speakerName ~= ""
                then
                    name = message.speakerName
                else
                    name = currentLabel
                end
            end
            local added = appendTranscript(state, kind, name, text)
            if added then
                if kind ~= "player" then
                    state.lastStatus = name .. ": " .. text
                    host._statusText = state.lastStatus
                end
                local skipOverhead = type(message.presentationState) == "table"
                    and message.presentationState.skipInlineOverhead == true
                if not skipOverhead then
                    speakOverhead(state, currentPlayer(), kind, name, text)
                end
            end
            state.dirty = true
        end
    end

    local baseSetChoices = host.choicesPart and host.choicesPart.setChoices
    if host.choicesPart then
        function host.choicesPart:setChoices(choices)
            if type(baseSetChoices) == "function" then
                baseSetChoices(self, choices)
            end
            state.quickReplies = buildQuickReplies(choices, host.spec and host.spec.maxQuickReplies)
            host._quickReplies = state.quickReplies
            state.dirty = true
        end
    end

    local titleVal = formatTitle(host.spec, host.channel, state.speakerName, isRadio)
    local onExpand = nil
    if type(spec.onExpandFullView) == "function" then
        onExpand = function()
            local expandFn = host.spec and host.spec.onExpandFullView or spec.onExpandFullView
            Inline.Close("expanded_full_view")
            if type(expandFn) == "function" then expandFn() end
        end
    end

    local part = PsychopatzConversationMsgInput:new(
        0, 0,
        tonumber(spec.inlineWidth) or DEFAULT_WIDTH,
        tonumber(spec.inlineHeight) or DEFAULT_HEIGHT,
        {
            owner = host,
            partID = "msgInput",
            title = type(titleVal) == "table" and titleVal or { fallback = titleVal },
            quickReplyLayout = spec.quickReplyLayout or "pills",
            maxTranscriptLines = spec.maxTranscriptLines ~= nil and spec.maxTranscriptLines or 4,
            draggable = (not isRadio) and (spec.draggable ~= false),
            onDragged = (not isRadio) and function(_, nx, ny)
                if type(spec.onInlineDragged) == "function" then
                    pcall(spec.onInlineDragged, nx, ny, state)
                else
                    Inline._savedPosition = { x = nx, y = ny }
                end
            end or nil,
            submit = function(_, value, widget)
                local ok, err = host:submitText(value, widget)
                if ok ~= false then
                    emitRadioTransmit(isRadio, host.spec, value, state)
                end
                state.dirty = true
                return ok, err
            end,
            getState = function(owner)
                local liveSpec = host.spec or spec
                if type(liveSpec.getInlineState) == "function" then
                    local custom = liveSpec.getInlineState(owner, state)
                    if type(custom) == "table" then return custom end
                end
                local interactive = owner
                    and type(owner.isConversationInteractive) == "function"
                    and owner:isConversationInteractive() == true or false
                local replies = state.quickReplies
                if type(liveSpec.getInlineQuickReplies) == "function" then
                    local override = liveSpec.getInlineQuickReplies(owner, state)
                    if type(override) == "table" then replies = override end
                end
                return {
                    visible = owner ~= nil and owner.closed ~= true,
                    enabled = interactive,
                    statusText = state.lastStatus,
                    transcript = state.transcript,
                    quickReplies = replies,
                    sendKey = liveSpec.sendKey or "UI_PsychopatzConversation_LLM_Send",
                }
            end,
            resolveText = spec.resolveText or function(key, fallback)
                return Inline.ResolveText(key, fallback)
            end,
            tooltipKey = spec.tooltipKey,
            sendKey = spec.sendKey,
            sendTitle = spec.sendTitle,
            maxInputLength = tonumber(spec.maxInputLength) or 4000,
            submitOnEnter = true,
            maxInputLines = tonumber(spec.maxInputLines) or 4,
            maxInputHeight = tonumber(spec.maxInputHeight) or 96,
            modeButtons = spec.modeButtons,
            initialMode = spec.initialMode,
            onModeChanged = spec.onModeChanged,
            onModeCommitted = spec.onModeCommitted,
            onVisualRefresh = spec.onVisualRefresh,
            onNativeControlState = spec.onNativeControlState,
            toggleButton = spec.toggleButton,
            initialToggleValue = spec.initialToggleValue,
            onToggleChanged = spec.onToggleChanged,
            onPrevTarget = spec.onPrevTarget,
            onNextTarget = spec.onNextTarget,
            showClose = true,
            closeTitle = "X",
            onExpand = onExpand,
            onClose = spec.onInlineCloseButton or function()
                Inline.Close("user_closed")
            end,
            onQuickReply = function(_, choiceID)
                local liveSpec = host.spec or spec
                if type(liveSpec.onInlineQuickReply) == "function" then
                    local handled = liveSpec.onInlineQuickReply(host, choiceID, state)
                    if handled ~= false then
                        emitRadioTransmit(isRadio, liveSpec, choiceID, state)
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
                if not host:isConversationInteractive() then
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
                    emitRadioTransmit(isRadio, liveSpec, choiceID, state)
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

    if not spec.existingHost and type(host.start) == "function" then
        host:start()
    end
    -- Immediately mirror any authored choices into quick-reply pills so radio
    -- buttons never render blank while the opening line finishes typing.
    if #(state.quickReplies or {}) == 0 and host.choicesPart
        and type(host.choicesPart.choices) == "table" and #host.choicesPart.choices > 0
    then
        state.quickReplies = buildQuickReplies(host.choicesPart.choices, host.spec and host.spec.maxQuickReplies)
        host._quickReplies = state.quickReplies
    elseif #(state.quickReplies or {}) == 0 and host.session and host.session.currentNode
        and type(host.evaluateNodeChoices) == "function"
    then
        local initialChoices = host:evaluateNodeChoices(host.session.currentNode)
        if type(initialChoices) == "table" and #initialChoices > 0 then
            state.quickReplies = buildQuickReplies(initialChoices, host.spec and host.spec.maxQuickReplies)
            host._quickReplies = state.quickReplies
        end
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

    if spec.skipInlineTick ~= true then
        ensureTickHook()
    end
    return host
end

Conversation.OpenInline = Inline.Open
Conversation.CloseInline = Inline.Close
Conversation.GetInline = Inline.GetActive

return Inline
