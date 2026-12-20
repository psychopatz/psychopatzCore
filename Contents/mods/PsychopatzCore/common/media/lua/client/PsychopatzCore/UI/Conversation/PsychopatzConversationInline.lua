-- Core-owned headless inline conversation bar.
--
-- Reuses PsychopatzCore.Conversation.CreateHeadless + PsychopatzConversationLLMInput
-- + PsychopatzCore.Conversation.ActorInput so any mod (including standalone
-- radio conversations without ProjectHoomans) can launch a lightweight
-- floating inputbox with quick-reply suggestion pills and overhead speech.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Inline = Conversation.Inline or {}
Conversation.Inline = Inline

local DEFAULT_WIDTH = 460
local DEFAULT_HEIGHT = 112
local MAX_QUICK_REPLIES = 6

Inline.active = Inline.active or nil
Inline._tickRegistered = Inline._tickRegistered or false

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

local function resolveText(value, fallback)
    local Text = Conversation.Text
    if Text and type(Text.Resolve) == "function" then
        local out = Text.Resolve(value, fallback)
        if out ~= nil and tostring(out) ~= "" then
            return tostring(out)
        end
    end
    if type(value) == "table" then
        return tostring(value.fallback or value.text or value.key or fallback or "")
    end
    if value ~= nil and tostring(value) ~= "" then
        return tostring(value)
    end
    return tostring(fallback or "")
end

local function speakOverhead(player, speakerKind, speakerName, text, isRadio)
    if not player or type(player.Say) ~= "function" then return end
    text = tostring(text or "")
    if text == "" then return end
    if speakerKind == "player" then
        pcall(player.Say, player, text)
        return
    end
    local prefix = isRadio
        and ("[Radio - " .. tostring(speakerName or "Signal") .. "] ")
        or ("[" .. tostring(speakerName or "Contact") .. "] ")
    pcall(player.Say, player, prefix .. text)
end

local function buildQuickReplies(choices)
    local rows = {}
    for i = 1, #(choices or {}) do
        if #rows >= MAX_QUICK_REPLIES then break end
        local choice = choices[i]
        if type(choice) == "table" then
            local id = tostring(choice.id or tostring(i))
            local label = resolveText(choice.text, id)
            local src = type(choice.source) == "table" and choice.source or choice
            rows[#rows + 1] = {
                id = id,
                label = label,
                enabled = choice.enabled ~= false,
                tooltip = choice.tooltip,
                semanticRole = src.semanticRole,
                isFarewell = src.isFarewell == true or choice.close == true,
                variant = src.variant,
                _choice = choice,
            }
        end
    end
    return rows
end

local function positionPart(part)
    if not part then return end
    local sw, sh = screenBounds()
    local w = tonumber(part.width) or DEFAULT_WIDTH
    local h = tonumber(part.height) or DEFAULT_HEIGHT
    local x = math.max(16, math.floor((sw - w) * 0.5))
    local y = math.max(24, math.floor(sh - h - 104))
    if type(part.setX) == "function" then part:setX(x) end
    if type(part.setY) == "function" then part:setY(y) end
end

local function destroyPart(part)
    if not part then return end
    if type(part.setVisible) == "function" then
        pcall(part.setVisible, part, false)
    end
    if type(part.removeFromUIManager) == "function" then
        pcall(part.removeFromUIManager, part)
    end
end

function Inline.Close(reason)
    local active = Inline.active
    if not active then return false end
    Inline.active = nil
    destroyPart(active.part)
    if active.host and active.host.closed ~= true
        and type(active.host.close) == "function"
    then
        pcall(active.host.close, active.host, reason or "inline_closed")
    end
    return true
end

function Inline.GetActive()
    return Inline.active
end

local function onTick()
    local active = Inline.active
    if not active then return end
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
    if active.dirty and active.part
        and type(active.part.refreshControls) == "function"
    then
        active.dirty = false
        pcall(active.part.refreshControls, active.part)
        positionPart(active.part)
    end
end

local function ensureTickHook()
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
    if type(PsychopatzConversationLLMInput) ~= "table" then
        pcall(require, "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationLLMInput")
    end
    if not Conversation.ActorInput then
        pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput")
    end
    if type(PsychopatzConversationLLMInput) ~= "table"
        or type(PsychopatzConversationLLMInput.new) ~= "function"
    then
        return nil, "inline_input_widget_unavailable"
    end

    Inline.Close("replaced")

    local host = Conversation.CreateHeadless(spec)
    if not host or host.closed == true or not host.session then
        return nil, host and host.lifecycleError or "headless_host_failed"
    end

    local isRadio = tostring(
        (type(spec.context) == "table" and spec.context.mode)
        or spec.mode or ""
    ) == "radio"
    local speakerName = tostring(
        spec.npcName
        or (type(spec.context) == "table" and spec.context.npcName)
        or (isRadio and "Radio Contact" or "Contact")
    )
    local state = {
        host = host,
        part = nil,
        spec = spec,
        isRadio = isRadio,
        speakerName = speakerName,
        quickReplies = {},
        lastStatus = "",
        dirty = false,
    }

    local baseAddMessage = host.historyPart.addMessage
    function host.historyPart:addMessage(message)
        if type(baseAddMessage) == "function" then
            baseAddMessage(self, message)
        end
        if type(message) ~= "table" then return end
        local text = tostring(message.text or resolveText(message.payload, ""))
        if text == "" then return end
        local kind = tostring(message.speaker or "npc")
        local name = tostring(message.speakerName or state.speakerName)
        if kind ~= "player" then
            state.lastStatus = name .. ": " .. text
        end
        speakOverhead(currentPlayer(), kind, name, text, state.isRadio)
        state.dirty = true
    end

    local baseSetChoices = host.choicesPart.setChoices
    function host.choicesPart:setChoices(choices)
        if type(baseSetChoices) == "function" then
            baseSetChoices(self, choices)
        end
        state.quickReplies = buildQuickReplies(choices)
        state.dirty = true
    end

    local titleText = tostring(spec.inlineTitle or (
        isRadio and ("RADIO - " .. speakerName) or speakerName
    ))

    local part = PsychopatzConversationLLMInput:new(
        0, 0, DEFAULT_WIDTH, DEFAULT_HEIGHT,
        {
            owner = host,
            partID = "coreInlineInput",
            title = { fallback = titleText },
            submit = function(owner, value, widget)
                local Input = Conversation.ActorInput
                if not Input or type(Input.Submit) ~= "function" then
                    return false, "actor_input_unavailable"
                end
                local ok, err = Input.Submit(owner, value, widget)
                state.dirty = true
                return ok, err
            end,
            getState = function(owner)
                local interactive = owner
                    and type(owner.isConversationInteractive) == "function"
                    and owner:isConversationInteractive() == true or false
                return {
                    visible = owner ~= nil and owner.closed ~= true,
                    enabled = interactive,
                    statusText = state.lastStatus,
                    quickReplies = state.quickReplies,
                    sendKey = "UI_PsychopatzConversation_LLM_Send",
                }
            end,
            resolveText = function(key, fallback)
                return resolveText({ key = key, fallback = fallback }, fallback)
            end,
            maxInputLength = 4000,
            submitOnEnter = true,
            maxInputLines = 4,
            maxInputHeight = 96,
            showClose = true,
            closeTitle = "X",
            onClose = function()
                Inline.Close("user_closed")
            end,
            onQuickReply = function(_, choiceID)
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
                state.dirty = true
                if host.closed == true then
                    Inline.Close("choice_closed")
                end
                return selected ~= false
            end,
        }
    )

    if not part then
        host:close("widget_create_failed")
        return nil, "inline_input_widget_unavailable"
    end

    state.part = part
    Inline.active = state

    if type(part.initialise) == "function" then part:initialise() end
    if type(part.instantiate) == "function" then part:instantiate() end
    if type(part.addToUIManager) == "function" then part:addToUIManager() end
    if type(part.setReveal) == "function" then part:setReveal(1) end
    if type(part.setAlwaysOnTop) == "function" then part:setAlwaysOnTop(true) end
    positionPart(part)

    -- Start the headless session (loads history, enters start node, queues greeting,
    -- and populates quick-reply suggestion pills).
    if type(host.session.start) == "function" then
        host.session:start()
    end

    if type(part.refreshControls) == "function" then
        part:refreshControls()
    end
    positionPart(part)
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
