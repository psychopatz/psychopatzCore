-- Left Trader Counter Sidebar for PsychopatzTradeWindow (~40% width).
-- Reuses Core's unified Conversation parts directly (zero duplicated widgets):
--   1. Top Row: 124x124 PsychopatzConversationPortrait (3D world backdrop +
--      weather + CRT/subtle + banner + nameplate + live gestures) side-by-side
--      with Name / Archetype / Wallet / Trader Cash / Pack Weight / Quota
--   2. Middle: Wide PsychopatzConversationChat (bubbles, markdown, typing dots)
--   3. Bottom: PsychopatzConversationMsgInput (enabled=true fixed, full Core
--      NLU autocomplete chips & Tab completion, zero cramped haggle clutter)
-- Kahlua2-safe Lua 5.1.

local okPortrait, ConvPortrait = pcall(require,
    "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait")
if not okPortrait or type(ConvPortrait) ~= "table" then ConvPortrait = nil end

local okChat, ConvChat = pcall(require,
    "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChat")
if not okChat or type(ConvChat) ~= "table" then ConvChat = nil end

local okInput, ConvMsgInput = pcall(require,
    "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput")
if not okInput or type(ConvMsgInput) ~= "table" then ConvMsgInput = nil end

local okBanner, BannerRenderer = pcall(require,
    "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer")
if not okBanner or type(BannerRenderer) ~= "table" then BannerRenderer = nil end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout
local I = UI.TradeWindow.Internal

local Sidebar = {}
I.Sidebar = Sidebar

local function ellipsize(str, maxW, font)
    str = tostring(str or "")
    if Layout and type(Layout.Ellipsize) == "function" then
        return Layout.Ellipsize(str, font or UIFont.Small, math.max(1, maxW))
    end
    return str
end

local function fontH(font)
    if Theme and type(Theme.FontHeight) == "function" then
        return Theme.FontHeight(font)
    end
    return font == UIFont.Large and 22 or (font == UIFont.Medium and 18 or 14)
end

local function ensureOwnerBridge(win)
    if win._convoOwnerBridge then return win._convoOwnerBridge end
    local bridge = {
        spec = nil,
        session = nil,
        choicesPart = nil,
        semanticSuggestionRows = nil,
        getPartOpacity = function(_, partID, role)
            if win and type(win.getPartOpacity) == "function" then
                return win:getPartOpacity(partID, role)
            end
            return 0.92
        end,
        getPartOpacitySignature = function()
            if win and type(win.getPartOpacitySignature) == "function" then
                return win:getPartOpacitySignature()
            end
            return "default"
        end,
        isConversationInteractive = function()
            if win and win._socialCloseAtMs ~= nil then return false end
            local host = win and win.conversationHost or nil
            if not host or host.closed == true then return false end
            local sess = host.session
            if sess and (sess.busy == true or sess.actorConversationPending == true) then
                return false
            end
            return true
        end,
        onMsgInputHeightChanged = function()
            if win and I.Sidebar and type(I.Sidebar.ReflowChatAndInput) == "function" then
                I.Sidebar.ReflowChatAndInput(win)
            end
        end,
        canUseDebug = function() return false end,
    }
    win._convoOwnerBridge = bridge
    return bridge
end

local function syncOwnerBridge(win)
    local bridge = ensureOwnerBridge(win)
    local host = win.conversationHost
    local hostSpec = host and host.spec or nil
    if hostSpec then
        bridge.spec = hostSpec
        bridge.session = host.session
        bridge.semanticSuggestionRows = host.semanticSuggestionRows
    else
        bridge.spec = {
            npcID = win.npcId,
            npcName = win.npcDisplayName or "Trader",
            context = {
                npcName = win.npcDisplayName or "Trader",
                factionRole = win.archetypeSubtitle,
            },
        }
        bridge.session = nil
        bridge.semanticSuggestionRows = nil
    end
    return bridge
end

function Sidebar.Create(win)
    local bridge = ensureOwnerBridge(win)

    -- 1. Unified Portrait UI (clean face-only frame; name & banner sit in Stats Card & Footer)
    if ConvPortrait and type(ConvPortrait.new) == "function" then
        local p = ConvPortrait:new(10, 32, 128, 128, {
            owner = bridge,
            showNameplate = false,
            minimumWidth = 104,
            minimumHeight = 104,
            title = { key = "UI_PsychopatzConversation_Portrait", fallback = "PORTRAIT" },
        })
        p:initialise()
        p:instantiate()
        p:setReveal(1)
        win:addChild(p)
        win.portraitPart = p
    end

    -- 2. Unified Conversation Chat Log (bubbles, markdown, typing indicator, scroll)
    if ConvChat and type(ConvChat.new) == "function" then
        local chat = ConvChat:new(10, 170, 360, 260, {
            owner = bridge,
            partID = "history",
            minimumWidth = 180,
            minimumHeight = 80,
            headerHeight = 20,
            title = { key = "UI_PsychopatzConversation_Panel_History", fallback = "CONVERSATION LOG" },
        })
        chat:initialise()
        chat:instantiate()
        chat:setReveal(1)
        win:addChild(chat)
        win.chatPart = chat
    end

    -- 3. Unified MsgInput (enabled=true fixed! Full Core NLU autocomplete & Tab accept)
    if ConvMsgInput and type(ConvMsgInput.new) == "function" then
        local msgIn = ConvMsgInput:new(10, 440, 360, 74, {
            owner = bridge,
            partID = "msgInput",
            minimumWidth = 180,
            minimumHeight = 64,
            headerHeight = 20,
            maxTranscriptLines = 0,
            enableAutocomplete = true,
            submitOnEnter = true,
            multiline = false,
            showClose = false,
            quickReplyLayout = "pills",
            title = { key = "UI_PsychopatzConversation_Panel_MsgInput", fallback = "TYPE TO TALK" },
            submit = function(_, text, entry)
                if win and type(win.onTradeChatSubmit) == "function" then
                    return win:onTradeChatSubmit(text, entry)
                end
                return false
            end,
            getState = function()
                local interactive = bridge.isConversationInteractive()
                local statusText = ""
                if not interactive then
                    local host = win and win.conversationHost or nil
                    if win and win._socialCloseAtMs ~= nil then
                        statusText = "Trader cut you off - closing..."
                    elseif not host or host.closed == true then
                        statusText = "Conversation ended."
                    elseif host.session and (host.session.busy == true or host.session.actorConversationPending == true) then
                        statusText = "Trader is replying..."
                    end
                end
                return {
                    enabled = interactive,
                    visible = true,
                    quickReplies = {},
                    statusText = statusText,
                }
            end,
        })
        msgIn:initialise()
        msgIn:instantiate()
        msgIn:setReveal(1)
        win:addChild(msgIn)
        win.msgInputPart = msgIn
        win.chatEntry = msgIn.entry
    end
end

function Sidebar.UnbindTarget(win)
    if not win then return end
    if type(win._unsubSocialClient) == "function" then
        pcall(win._unsubSocialClient)
        win._unsubSocialClient = nil
    end
    local prevHost = win._boundPortraitHost
    if prevHost and prevHost.activePortraitPart == win.portraitPart then
        prevHost.activePortraitPart = nil
    end
    win._boundPortraitHost = nil
end

local function matchesTradeActor(win, args)
    if not win or type(args) ~= "table" then return false end
    local aid = tostring(args.actorID or "")
    local sid = tostring(args.sourceActorID or "")
    if aid == "" and sid == "" then return false end
    local winID = tostring(win.npcId or "")
    local hostID = win.conversationHost and win.conversationHost.spec
        and tostring(win.conversationHost.spec.npcID or "") or ""
    return (winID ~= "" and (aid == winID or sid == winID))
        or (hostID ~= "" and (aid == hostID or sid == hostID))
end

local function applyLiveSocialState(win, args)
    if not win or type(args) ~= "table" then return end
    win._liveSocialState = {
        feeling = args.feeling,
        feelingFamily = args.feelingFamily,
        feelingIntensity = args.feelingIntensity,
        secondaryFeeling = args.secondaryFeeling,
        approval = tonumber(args.approval),
        respect = tonumber(args.respect),
        hostilityCount = tonumber(args.hostilityCount) or 0,
        annoyed = args.annoyed == true,
        fedUp = args.fedUp == true,
        aggro = args.aggro == true,
        escalationAction = args.escalationAction,
        lastActID = args.actID,
    }
    -- Sync live mood into haggle state & portrait reaction
    local actID = string.upper(tostring(args.actID or ""))
    local isNegative = (actID == "INSULT" or actID == "HOSTILE_REMARK" or actID == "MOCK" or actID == "THREATEN")
    if isNegative and type(win.haggleState) == "table" then
        if args.fedUp == true or args.aggro == true then
            win.haggleState.patience = 0
            win.haggleState.lockedOut = true
            win.haggleBarOpen = false
        else
            local curP = tonumber(win.haggleState.patience) or 3
            win.haggleState.patience = math.max(0, curP - 1)
            if win.haggleState.patience <= 0 then
                win.haggleState.lockedOut = true
                win.haggleBarOpen = false
            end
        end
        if type(win.syncHaggleControls) == "function" then
            win:syncHaggleControls()
        end
    end
    if args.isSnapshot ~= true then
        local anim = nil
        if args.aggro == true or args.fedUp == true or args.feeling == "angry" then
            anim = "thumbsdown"
        elseif isNegative or args.annoyed == true or args.feelingFamily == "aversive" then
            anim = "no"
        elseif args.feeling == "afraid" then
            anim = "shrug"
        elseif args.feelingFamily == "positive" then
            anim = "thumbsup"
        end
        if anim then
            Sidebar.PerformReaction(win, anim, tostring(args.responseText or ""), 1900)
        end
        -- Request fresh snapshot so live price surcharges / lockouts appear immediately!
        if win.transferEndpoint and type(win.transferEndpoint.requestSnapshot) == "function"
            and args.shouldClose ~= true and args.aggro ~= true
        then
            win.tradeInventoryDirty = true
            pcall(win.transferEndpoint.requestSnapshot, win.transferEndpoint)
        end
    end
    win.tradePresentationDirty = true
end

function Sidebar.HydrateFromSnapshot(win, snapshot)
    if not win or type(snapshot) ~= "table" then return false end
    local src = (type(snapshot.social) == "table" and snapshot.social)
        or (type(snapshot.demeanor) == "table" and snapshot.demeanor)
        or nil
    if type(src) ~= "table" then return false end
    local cur = type(win._liveSocialState) == "table" and win._liveSocialState or {}
    win._liveSocialState = {
        feeling = src.feeling or cur.feeling,
        feelingFamily = src.feelingFamily or cur.feelingFamily,
        feelingIntensity = src.feelingIntensity or cur.feelingIntensity,
        secondaryFeeling = src.secondaryFeeling or cur.secondaryFeeling,
        approval = tonumber(src.approval) ~= nil and tonumber(src.approval) or cur.approval,
        respect = tonumber(src.respect) ~= nil and tonumber(src.respect) or cur.respect,
        hostilityCount = tonumber(src.hostilityCount) ~= nil and tonumber(src.hostilityCount) or (cur.hostilityCount or 0),
        annoyed = src.annoyed == true,
        fedUp = src.fedUp == true,
        aggro = src.aggro == true,
        escalationAction = src.escalationAction or cur.escalationAction,
        lastActID = cur.lastActID,
    }
    win.tradePresentationDirty = true
    return true
end

function Sidebar.BindTarget(win, options)
    options = type(options) == "table" and options or {}
    Sidebar.UnbindTarget(win)
    win.conversationHost = options.conversationHost
    win.archetypeSubtitle = options.archetypeLabel
    win._lastChatMsgCount = -1
    win._lastChatTyping = nil
    win._lastInputBusy = nil
    win._lastInputPending = nil
    win._lastInputClosed = nil
    win._lastInputCutoff = nil
    win._liveSocialState = nil
    win._socialCloseAtMs = nil
    win._socialCloseReason = nil
    win._socialCloseLine = nil

    local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
    if socialClient then
        local initID = tostring(win.npcId or (win.conversationHost and win.conversationHost.spec and win.conversationHost.spec.npcID) or "")
        if initID ~= "" and type(socialClient.GetState) == "function" then
            local existing = socialClient.GetState(initID)
            if type(existing) == "table" then
                applyLiveSocialState(win, {
                    isSnapshot = true,
                    feeling = existing.feeling,
                    feelingFamily = existing.feelingFamily,
                    feelingIntensity = existing.feelingIntensity,
                    secondaryFeeling = existing.secondaryFeeling,
                    approval = existing.approval,
                    respect = existing.respect,
                    hostilityCount = existing.hostilityCount,
                    annoyed = existing.annoyed,
                    fedUp = existing.fedUp,
                    aggro = existing.aggro,
                    escalationAction = existing.escalationAction,
                    actID = existing.lastActID,
                })
            end
        end
        if type(socialClient.Subscribe) == "function" then
            win._unsubSocialClient = socialClient.Subscribe(function(args)
                if matchesTradeActor(win, args) then
                    applyLiveSocialState(win, args)
                end
            end)
        end
    end

    -- Hydrate frame-1 Mood from snapshot.social / snapshot.demeanor when available
    local initSnap = options.snapshot
        or (win.transferEndpoint and win.transferEndpoint.snapshot)
        or nil
    if type(initSnap) == "table" and not win._liveSocialState then
        Sidebar.HydrateFromSnapshot(win, initSnap)
    end

    local bridge = syncOwnerBridge(win)

    if win.portraitPart then
        local character = options.character
        local portraitSpec = options.portraitSpec
        if not portraitSpec and not character and bridge.spec then
            character = bridge.spec.character
            portraitSpec = bridge.spec.portrait
        end
        if character or portraitSpec then
            if type(win.portraitPart.setTarget) == "function" then
                pcall(win.portraitPart.setTarget, win.portraitPart, character, portraitSpec)
            end
            if type(win.portraitPart.setBackground) == "function" then
                pcall(win.portraitPart.setBackground, win.portraitPart,
                    (bridge.spec and bridge.spec.backgroundID) or "auto")
            end
            if win.portraitPart.setReveal then win.portraitPart:setReveal(1) end
            if win.portraitPart.setVisible then win.portraitPart:setVisible(true) end
            -- Register this reused portraitPart as the active portrait sink on the
            -- conversation host so PsychopatzPerformancePipeline drives reply
            -- animations through ONE single path with zero duplication.
            if win.conversationHost then
                win.conversationHost.activePortraitPart = win.portraitPart
                win._boundPortraitHost = win.conversationHost
            end
            Sidebar.PerformReaction(win, "comehere", "Open the packs.", 1800)
        elseif win.portraitPart.setVisible then
            win.portraitPart:setVisible(false)
        end
    end

    Sidebar.SyncChatFromHost(win, true)
    if win.msgInputPart then
        win.msgInputPart._refreshDirty = true
        if type(win.msgInputPart.refreshControls) == "function" then
            pcall(win.msgInputPart.refreshControls, win.msgInputPart, true)
        end
    end
end

function Sidebar.PerformReaction(win, gesture, text, durationMs)
    local panel = win and win.portraitPart and win.portraitPart.portrait or nil
    if not panel then return false end
    local played = false
    if type(panel.pulseSpeech) == "function" then
        pcall(panel.pulseSpeech, panel, tostring(text or ""), gesture)
        played = true
    end
    if gesture and gesture ~= "" and type(panel.playAnimation) == "function" then
        pcall(panel.playAnimation, panel, tostring(gesture), tonumber(durationMs) or 1900)
        played = true
    end
    return played
end

function Sidebar.PulseSpeech(win, text, gesture)
    return Sidebar.PerformReaction(win, gesture, text)
end

function Sidebar.SyncChatFromHost(win, force)
    local host = win and win.conversationHost or nil
    local chat = win and win.chatPart or nil
    if not chat then return end
    local msgs = host and host.historyPart and host.historyPart.messages or {}
    local count = type(msgs) == "table" and #msgs or 0
    local typing = host and host.historyPart and host.historyPart.typingSpeaker or nil
    if force or count ~= win._lastChatMsgCount then
        win._lastChatMsgCount = count
        if type(chat.setMessages) == "function" then
            chat:setMessages(msgs)
        end
    end
    if force or typing ~= win._lastChatTyping then
        win._lastChatTyping = typing
        if type(chat.setTyping) == "function" then
            chat:setTyping(typing)
        end
        if win.msgInputPart then
            win.msgInputPart._refreshDirty = true
        end
    end
end

function Sidebar.TickHost(win)
    local host = win and win.conversationHost or nil
    if host and host.closed ~= true then
        if host.session and type(host.session.update) == "function" then
            pcall(host.session.update, host.session)
        end
        syncOwnerBridge(win)
        Sidebar.SyncChatFromHost(win, false)
    end
    -- Clean 2.0s social cut-off countdown inside TradeWindow -> atomic close
    if win and win._socialCloseAtMs then
        local now = I.nowMs and I.nowMs() or 0
        if now == 0 or now >= win._socialCloseAtMs then
            local reason = win._socialCloseReason or "social_escalation"
            win._socialCloseAtMs = nil
            win._socialCloseReason = nil
            win._socialCloseLine = nil
            if type(win.finishSocialEscalationClose) == "function" then
                win:finishSocialEscalationClose(reason)
            end
        end
    end
    -- Keep MsgInput SEND/entry controls synchronized with host busy/pending/closed/cutoff
    -- transitions so SEND never stays stuck disabled after a trader bark or reply finishes.
    if win and win.msgInputPart and type(win.msgInputPart.refreshControls) == "function" then
        local liveHost = win.conversationHost
        local sess = liveHost and liveHost.session or nil
        local busy = sess ~= nil and sess.busy == true
        local pending = sess ~= nil and sess.actorConversationPending == true
        local closed = (liveHost == nil) or (liveHost.closed == true)
        local cutoff = win._socialCloseAtMs ~= nil
        if win._lastInputBusy ~= busy
            or win._lastInputPending ~= pending
            or win._lastInputClosed ~= closed
            or win._lastInputCutoff ~= cutoff
            or win.msgInputPart._refreshDirty == true
        then
            win._lastInputBusy = busy
            win._lastInputPending = pending
            win._lastInputClosed = closed
            win._lastInputCutoff = cutoff
            pcall(win.msgInputPart.refreshControls, win.msgInputPart, false)
        end
    end
end

function Sidebar.ReflowChatAndInput(win)
    local x = win.sidebarX
    local w = win.sidebarW
    local chatTop = win.sidebarChatTopY
    local bottomY = win.sidebarBottomY
    if not x or not w or not chatTop or not bottomY then return end

    local inputH = 0
    if win.msgInputPart then
        local curH = tonumber(win.msgInputPart.height) or tonumber(win.msgInputPart.minimumHeight) or 66
        local maxInputH = math.max(66, math.floor((bottomY - chatTop) * 0.48))
        inputH = math.max(64, math.min(maxInputH, curH))
        local inputY = bottomY - inputH
        Layout.SetBounds(win.msgInputPart, x, inputY, w, inputH)
        if type(win.msgInputPart.onPartResize) == "function" and not win._reflowingMsgInput then
            win._reflowingMsgInput = true
            pcall(win.msgInputPart.onPartResize, win.msgInputPart)
            win._reflowingMsgInput = false
            local afterH = tonumber(win.msgInputPart.height) or inputH
            if math.abs(afterH - inputH) > 1 then
                inputH = math.max(64, math.min(maxInputH, afterH))
                Layout.SetBounds(win.msgInputPart, x, bottomY - inputH, w, inputH)
            end
        end
    end

    if win.chatPart then
        local chatH = math.max(76, bottomY - inputH - 5 - chatTop)
        Layout.SetBounds(win.chatPart, x, chatTop, w, chatH)
        win.chatPart.layoutDirty = true
    end
end

function Sidebar.ResolveFactionBanner(win)
    if not BannerRenderer or type(BannerRenderer.ResolveBanner) ~= "function" then return nil end
    local bridge = win and win._convoOwnerBridge or nil
    local spec = bridge and bridge.spec or nil
    local ctx = spec and spec.context or nil
    local aid = (spec and spec.npcID) or (ctx and (ctx.actorID or ctx.npcID)) or (win and win.npcId) or nil
    local actorIDs = (aid and tostring(aid) ~= "") and { tostring(aid) } or nil
    return BannerRenderer.ResolveBanner({
        factionKnown = (spec and spec.factionKnown == true) or (ctx and ctx.factionKnown == true),
        factionName = (spec and spec.factionName) or (ctx and ctx.factionName),
        factionPresentation = (spec and spec.factionPresentation) or (ctx and ctx.factionPresentation),
        factionBanner = (spec and spec.factionBanner) or (ctx and ctx.factionBanner),
        factionColor = (spec and spec.factionColor) or (ctx and ctx.factionColor),
        actorIDs = actorIDs,
    })
end

function Sidebar.Layout(win, x, topY, width, bottomY)
    win.sidebarX = x
    win.sidebarY = topY
    win.sidebarW = width
    win.sidebarBottomY = bottomY

    local scale = tonumber(win.tradeUIScale) or 1.0
    local titleFont = (Theme and Theme.Font) and Theme.Font(scale, "title") or UIFont.Medium
    local statFont = (Theme and Theme.Font) and Theme.Font(scale, "body") or UIFont.Small
    local subFont = (Theme and Theme.Font) and Theme.Font(scale, "sub") or UIFont.Small
    local titleH = fontH(titleFont)
    local statH = fontH(statFont)
    local subH = fontH(subFont)
    local rowGap = math.max(3, math.floor(3 * scale + 0.5))
    local statsNeededH = 6 + titleH + rowGap + subH + rowGap + 6 + (statH + rowGap) * 4 + 6

    local hasPortrait = win.portraitPart ~= nil
        and (not win.portraitPart.getIsVisible or win.portraitPart:getIsVisible() ~= false)
    local maxPort = math.max(statsNeededH, math.min(math.floor(width * 0.42), math.floor(178 * scale)))
    local portraitSize = hasPortrait and math.max(statsNeededH, math.min(maxPort, math.floor(width * 0.38))) or 0
    if hasPortrait and portraitSize < statsNeededH then portraitSize = statsNeededH end

    if win.portraitPart and hasPortrait then
        Layout.SetBounds(win.portraitPart, x, topY, portraitSize, portraitSize)
        if type(win.portraitPart.onPartResize) == "function" then
            pcall(win.portraitPart.onPartResize, win.portraitPart)
        end
    end

    local gap = math.max(6, math.floor(6 * scale + 0.5))
    local statsX = hasPortrait and (x + portraitSize + gap) or x
    local statsW = hasPortrait and math.max(120, width - portraitSize - gap) or width
    local topBlockH = hasPortrait and portraitSize or statsNeededH
    win.sidebarStatsX = statsX
    win.sidebarStatsY = topY
    win.sidebarStatsW = statsW
    win.sidebarStatsH = topBlockH

    win.sidebarChatTopY = topY + topBlockH + gap
    Sidebar.ReflowChatAndInput(win)
end

local function resolveUnifiedMoodDisplay(win)
    local ls = type(win._liveSocialState) == "table" and win._liveSocialState or nil
    local hs = type(win.haggleState) == "table" and win.haggleState or nil
    local activeDisc = hs and tonumber(hs.activeDiscount) or 0

    -- 1. Escalated social hostility / cutoff always takes top visual priority
    if ls then
        if ls.aggro == true then
            return "Hostile!", 0.98, 0.24, 0.24
        elseif ls.fedUp == true then
            return "Fed Up", 0.94, 0.36, 0.34
        elseif ls.feeling == "angry" or ls.annoyed == true then
            return "Angry", 0.96, 0.48, 0.26
        elseif ls.feeling == "afraid" then
            return "Afraid", 0.96, 0.72, 0.30
        elseif ls.feeling == "annoyed" or (tonumber(ls.hostilityCount) or 0) >= 1 then
            return "Annoyed", 0.96, 0.70, 0.28
        elseif ls.feeling == "suspicious" or ls.feeling == "bitter" or ls.feeling == "disgusted" then
            return "Wary", 0.92, 0.72, 0.36
        end
    end

    -- 2. Locked haggle deal badge
    if activeDisc > 0 then
        return string.format("Deal: -%d%%", math.floor(activeDisc * 100 + 0.5)), 0.44, 0.94, 0.58
    end

    -- 3. Positive live Core feeling
    if ls and (ls.feelingFamily == "positive" or ls.feeling == "happy"
        or ls.feeling == "grateful" or ls.feeling == "flirty" or ls.feeling == "proud")
    then
        local label = (ls.feeling == "grateful" and "Grateful")
            or (ls.feeling == "flirty" and "Charmed")
            or "Warm"
        return label, 0.46, 0.94, 0.62
    end

    -- 4. Default haggle demeanor fallback
    if hs then
        local p = math.max(0, tonumber(hs.patience) or 0)
        local mp = math.max(1, tonumber(hs.maxPatience) or 3)
        local locked = hs.lockedOut == true or p <= 0
        if locked then return "Fed Up", 0.90, 0.44, 0.42 end
        if p == 1 then return "Guarded", 0.96, 0.74, 0.30 end
        if p < mp then return "Firm", 0.86, 0.84, 0.64 end
        if type(hs.demeanorLabel) == "string" and hs.demeanorLabel ~= "" then
            return hs.demeanorLabel, 0.72, 0.84, 0.88
        end
    end
    return "Receptive", 0.72, 0.84, 0.88
end

function Sidebar.Draw(win, cache)
    local x = win.sidebarStatsX or 140
    local y = win.sidebarStatsY or 32
    local w = win.sidebarStatsW or 200
    local h = win.sidebarStatsH or 124
    local scale = tonumber(win.tradeUIScale) or 1.0
    local titleFont = (Theme and Theme.Font) and Theme.Font(scale, "title") or UIFont.Medium
    local statFont = (Theme and Theme.Font) and Theme.Font(scale, "body") or UIFont.Small
    local subFont = (Theme and Theme.Font) and Theme.Font(scale, "sub") or UIFont.Small
    local titleH = fontH(titleFont)
    local statH = fontH(statFont)
    local subH = fontH(subFont)
    local rowGap = math.max(3, math.floor(3 * scale + 0.5))
    local baseAlpha = win.commandHubOpacity or 0.92

    win:drawRect(x, y, w, h, math.max(0.12, baseAlpha * 0.52), 0.04, 0.06, 0.08)
    win:drawRectBorder(x, y, w, h, math.min(1, baseAlpha * 0.72), 0.24, 0.44, 0.54)

    local padX = x + math.max(7, math.floor(8 * scale))
    local rightX = x + w - math.max(7, math.floor(8 * scale))
    local availW = math.max(40, rightX - padX)
    local rowY = y + 5

    -- Trader Name + Archetype (scaled cleanly so lines never overlap!)
    local nameStr = ellipsize(tostring(win.npcDisplayName or "Trader"), availW, titleFont)
    win:drawText(nameStr, padX, rowY, 0.98, 0.88, 0.60, 1, titleFont)
    rowY = rowY + titleH + rowGap

    local arch = tostring(win.archetypeSubtitle or (cache and cache.archetypeLabel) or "")
    if arch ~= "" then
        win:drawText(ellipsize(arch, availW, subFont), padX, rowY, 0.56, 0.80, 0.90, 1, subFont)
        rowY = rowY + subH + rowGap
    end

    win:drawRect(padX, rowY + 1, availW, 1, 0.35, 0.28, 0.44, 0.52)
    rowY = rowY + 5

    -- Wallet
    local wallet = cache and cache.playerWallet
    local walletStr = wallet ~= nil and ("$" .. tostring(wallet)) or "--"
    local walletShort = wallet ~= nil and cache and (cache.effectiveNetTotal or cache.netTotal or 0) > wallet
    win:drawText("Wallet", padX, rowY, 0.66, 0.74, 0.80, 1, statFont)
    win:drawTextRight(walletStr, rightX, rowY,
        walletShort and 0.98 or 0.46, walletShort and 0.36 or 0.94, walletShort and 0.36 or 0.58, 1, statFont)
    rowY = rowY + statH + rowGap

    -- Trader Cash
    local budgetStr = cache and cache.budgetText or "N/A"
    local effNet = cache and (cache.effectiveNetTotal or cache.netTotal or 0) or 0
    local traderShort = cache and cache.budget ~= nil and effNet < 0 and math.abs(effNet) > cache.budget
    win:drawText("Trader Cash", padX, rowY, 0.66, 0.74, 0.80, 1, statFont)
    win:drawTextRight(budgetStr, rightX, rowY,
        traderShort and 0.98 or 0.98, traderShort and 0.62 or 0.84, traderShort and 0.24 or 0.34, 1, statFont)
    rowY = rowY + statH + rowGap

    -- Pack Weight
    local used = tonumber(cache and cache.traderUsed) or 0
    local proj = tonumber(cache and cache.projectedTraderUsed) or used
    local maxW = tonumber(cache and cache.traderMax) or 0
    local overCap = maxW > 0 and proj > (maxW + 0.01)
    local packVal = (math.abs(proj - used) >= 0.05)
        and string.format("%.1f->%.1f/%.0f", used, proj, maxW)
        or string.format("%.1f / %.0f kg", used, maxW)
    win:drawText("Pack", padX, rowY, 0.66, 0.74, 0.80, 1, statFont)
    win:drawTextRight(packVal, rightX, rowY,
        overCap and 0.98 or 0.78, overCap and 0.38 or 0.84, overCap and 0.38 or 0.88, 1, statFont)
    rowY = rowY + statH + rowGap

    -- Optional Quota or Unified Live Social / Negotiation Mood summary
    if cache and cache.quotaText and cache.quotaText ~= "" then
        local qr, qg, qb = 0.98, 0.80, 0.34
        if cache.quotaMet then qr, qg, qb = 0.44, 0.94, 0.56 end
        win:drawText(ellipsize(cache.quotaText, availW, statFont), padX, rowY, qr, qg, qb, 1, statFont)
    elseif win.haggleHandler or win._liveSocialState then
        local mood, mr, mg, mb = resolveUnifiedMoodDisplay(win)
        win:drawText("Mood", padX, rowY, 0.66, 0.74, 0.80, 1, statFont)
        win:drawTextRight(mood, rightX, rowY, mr, mg, mb, 1, statFont)
    end
end

return Sidebar
