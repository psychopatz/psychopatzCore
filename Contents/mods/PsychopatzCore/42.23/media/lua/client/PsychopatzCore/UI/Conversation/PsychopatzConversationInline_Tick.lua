-- Tick lifecycle, radio transmit feedback, and MsgInput options builder for Conversation.Inline.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Inline = PsychopatzCore.Conversation.Inline
local I = Inline.Internal
local TICK_SUB_ID = "PsychopatzCore.Conversation.Inline"

function I.detachTickHook()
    local bus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if bus and type(bus.Unsubscribe) == "function" then
        bus.Unsubscribe(TICK_SUB_ID)
        Inline._tickRegistered = false
    end
end

local function tickRadioProfile(active)
    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    local win = radioOS and type(radioOS.GetOpenWindow) == "function" and radioOS.GetOpenWindow(0) or nil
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
    local channelFreq = active.host and active.host.channel
        and tonumber(active.host.channel.freqKhz) or nil
    if channelFreq and channelFreq > 0 and type(win.readRadioTelemetry) == "function" then
        local info = win:readRadioTelemetry()
        local curFreq = tonumber(info and info.freq)
        if curFreq and curFreq > 0 and math.abs(curFreq - channelFreq) >= 50 then
            I.speakOverhead(active, I.currentPlayer(), "npc", active.speakerName or "Signal", "...*kssht*")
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
        I.detachTickHook()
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
    if active.isRadio and not tickRadioProfile(active) then return end
    if active.dirty and active.part and type(active.part.refreshControls) == "function" then
        active.dirty = false
        active.part._refreshDirty = true
        pcall(active.part.refreshControls, active.part, true)
        I.positionPart(active.part, false, active)
    end
end

function I.ensureTickHook()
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

function I.emitRadioTransmit(isRadio, spec, value, state)
    if isRadio then
        local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
        local win = radioOS and type(radioOS.GetOpenWindow) == "function" and radioOS.GetOpenWindow(0) or nil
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

function I.buildWidgetOptions(spec, host, state, isRadio, titleVal, onExpand)
    return {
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
            if ok ~= false then I.emitRadioTransmit(isRadio, host.spec, value, state) end
            state.dirty = true
            return ok, err
        end,
        getState = function(owner)
            local liveSpec = host.spec or spec
            if type(liveSpec.getInlineState) == "function" then
                local custom = liveSpec.getInlineState(owner, state)
                if type(custom) == "table" then return custom end
            end
            local interactive = owner and type(owner.isConversationInteractive) == "function"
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
        onClose = spec.onInlineCloseButton or function() Inline.Close("user_closed") end,
        onQuickReply = function(_, choiceID)
            local liveSpec = host.spec or spec
            if type(liveSpec.onInlineQuickReply) == "function" then
                local handled = liveSpec.onInlineQuickReply(host, choiceID, state)
                if handled ~= false then I.emitRadioTransmit(isRadio, liveSpec, choiceID, state) end
                state.dirty = true
                if host.closed == true and Inline.active == state then Inline.Close("choice_closed") end
                return handled
            end
            if not host or host.closed == true or not host.session or not host:isConversationInteractive() then
                return false
            end
            local matched = nil
            for i = 1, #(state.quickReplies or {}) do
                local row = state.quickReplies[i]
                if tostring(row.id or "") == tostring(choiceID or "") then matched = row; break end
            end
            if not matched or matched.enabled == false or not matched._choice then return false end
            local selected = host.session:selectChoice(matched._choice)
            if selected ~= false then I.emitRadioTransmit(isRadio, liveSpec, choiceID, state) end
            state.dirty = true
            if host.closed == true and Inline.active == state then Inline.Close("choice_closed") end
            return selected ~= false
        end,
    }
end
