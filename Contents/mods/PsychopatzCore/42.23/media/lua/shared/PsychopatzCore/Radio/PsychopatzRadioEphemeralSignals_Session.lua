-- Interactive radio sessions, intercept listeners, and sync handlers for EphemeralSignals.
local Role = {}

function Role.attach(Ephemeral)
    local I = Ephemeral.Internal

    function Ephemeral.RegisterClientInterceptListener(id, fn)
        id = tostring(id or "")
        if id == "" or type(fn) ~= "function" then return false end
        Ephemeral._clientListeners[id] = fn
        Ephemeral.InstallClientHooks()
        return true
    end

    function Ephemeral.RegisterServerInterceptListener(id, fn)
        id = tostring(id or "")
        if id == "" or type(fn) ~= "function" then return false end
        Ephemeral._serverListeners[id] = fn
        Ephemeral.InstallServerHooks()
        return true
    end

    function Ephemeral.RegisterInteractiveHandler(id, fn)
        id = tostring(id or "")
        if id == "" or type(fn) ~= "function" then return false end
        Ephemeral._interactiveHandlers[id] = fn
        return true
    end

    function Ephemeral.UnregisterInteractiveHandler(id)
        id = tostring(id or "")
        if id == "" then return false end
        Ephemeral._interactiveHandlers[id] = nil
        return true
    end

    function Ephemeral.SendServerAction(entry, actionID, extra, player)
        if type(entry) ~= "table" then return false end
        local transport = I.transportModule()
        local targetPlayer = player or I.currentPlayer()
        if not transport or type(transport.SendToAuthority) ~= "function" or not targetPlayer then
            return false
        end
        return transport.SendToAuthority(I.commandModule(), Ephemeral.COMMAND_INTERCEPT, {
            signalID = entry.id,
            freqKhz = entry.freqKhz,
            category = entry.category,
            kind = entry.kind,
            actionID = tostring(actionID or "intercept"),
            extra = type(extra) == "table" and extra or nil,
        }, targetPlayer, { immediate = not transport.HasTickLoop() }) == true
    end

    function Ephemeral.OpenInteractiveSession(entry, context, radioWindow, sigMeta)
        if type(entry) ~= "table" then return nil, "entry_required" end
        local custom = nil
        for _, handler in pairs(Ephemeral._interactiveHandlers) do
            if type(handler) == "function" then
                local ok, res = pcall(handler, entry, context, radioWindow, sigMeta)
                if ok and type(res) == "table" then custom = res; break end
            end
        end
        if custom and custom.handledExternally == true then
            return custom.host, nil
        end
        local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
        if not conv or type(conv.OpenInline) ~= "function" then
            pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversation")
            conv = PsychopatzCore and PsychopatzCore.Conversation or nil
        end
        if not conv or type(conv.OpenInline) ~= "function" then
            return nil, "inline_unavailable"
        end
        if not custom then
            local okR, eventRadio = pcall(require, "PsychopatzCore/World/MapEvents/PsychopatzMapEventRadio")
            if okR and type(eventRadio) == "table" and type(eventRadio.BuildSessionSpec) == "function" then
                local okS, built = pcall(eventRadio.BuildSessionSpec, entry, context, radioWindow, sigMeta)
                if okS and type(built) == "table" then custom = built end
                pcall(eventRadio.MaybePinOnTrigger, "hail", entry, sigMeta, context)
            end
        end

        local lines = type(entry.lines) == "table" and entry.lines or {}
        local opening = {}
        for i = 1, #lines do
            local txt = type(lines[i]) == "table" and tostring(lines[i].text or "") or tostring(lines[i] or "")
            if txt ~= "" then opening[#opening + 1] = txt end
        end
        if #opening == 0 then opening[1] = tostring(entry.summary or "Static on the channel...") end

        local speakerLabel = (custom and custom.speakerName)
            or (entry.category == "ambient" and "Open Channel" or "Unknown Voice")
        local choices = (custom and type(custom.choices) == "table" and custom.choices) or {
            {
                id = "eph.break_in", text = "Break in: who's on this frequency?",
                utterance = "Break in - who's transmitting on this channel?",
                response = "...Wait, someone's listening! Switch channels, now! *click*",
                close = true, order = 10,
            },
            {
                id = "eph.leave", text = "Leave frequency",
                isFarewell = true, close = true, order = 99,
            },
        }

        local startNode = (custom and custom.start) or "landing"
        local nodes = nil
        if custom and type(custom.nodes) == "table" then
            nodes = custom.nodes
            if type(nodes[startNode]) == "table" and (nodes[startNode].text == nil or nodes[startNode].text == "") then
                nodes[startNode].text = opening[1]
            end
        else
            nodes = { landing = { text = opening[1], choices = choices } }
        end

        local player = (context and context.player) or I.currentPlayer()
        local spec = {
            namespace = tostring(entry.ownerModID or "PsychopatzCore") .. ".EphemeralRadio",
            npcID = tostring(entry.speakerNPCID or ("eph:" .. tostring(entry.id))),
            mode = "radio", surface = "inline_radio", surfaceProfile = "radio",
            channelFreqKhz = tonumber(entry.freqKhz), signalInfo = sigMeta,
            maxTranscriptLines = 5, draggable = false, persistHistory = false,
            context = {
                npcName = speakerLabel, channel = "radio", channelMedium = "radio",
                channelRemote = true, ephemeralSignalID = entry.id,
                ephemeralCategory = entry.category, signalInfo = sigMeta,
                resolveSpeakerName = function() return speakerLabel end,
            },
            start = startNode,
            nodes = nodes,
            onInlineSubmit = function(owner, value)
                local text = tostring(value or "")
                if text == "" then return false, "empty_text" end
                local replyText, shouldClose = "...*kssht*... copy that? Signal's breaking up.", false
                if custom and type(custom.onSubmit) == "function" then
                    local ok, rText, rClose = pcall(custom.onSubmit, text, owner, entry)
                    if ok and type(rText) == "string" and rText ~= "" then
                        replyText, shouldClose = rText, rClose == true
                    end
                end
                if owner and owner.session then
                    if type(owner.session.append) == "function" then owner.session:append("player", text) end
                    if type(owner.session.queueMessage) == "function" then
                        owner.session:queueMessage("npc", { text = replyText, fallback = replyText })
                    elseif type(owner.session.append) == "function" then
                        owner.session:append("npc", replyText)
                    end
                    if type(owner.markDirty) == "function" then owner:markDirty() end
                end
                if shouldClose and conv.Inline and type(conv.Inline.Close) == "function" then
                    conv.Inline.Close("ephemeral_ended")
                end
                return true
            end,
            onInlineClose = function(reason)
                if custom and type(custom.onClose) == "function" then pcall(custom.onClose, reason, entry) end
                Ephemeral.SendServerAction(entry, "close", { reason = reason }, player)
            end,
        }

        local host, openErr = conv.OpenInline(spec)
        if host and host.session and #opening > 1 then
            for i = 2, #opening do
                if type(host.session.queueMessage) == "function" then
                    host.session:queueMessage("npc", { text = opening[i], fallback = opening[i] })
                elseif type(host.session.append) == "function" then
                    host.session:append("npc", opening[i])
                end
            end
        end
        return host, openErr
    end

    function Ephemeral.NotifyIntercepted(entry, context, radioWindow, sigMeta)
        if type(entry) ~= "table" then return false end
        local okR, eventRadio = pcall(require, "PsychopatzCore/World/MapEvents/PsychopatzMapEventRadio")
        if okR and type(eventRadio) == "table" and type(eventRadio.MaybePinOnTrigger) == "function" then
            pcall(eventRadio.MaybePinOnTrigger, "intercept", entry, sigMeta, context)
        end
        local openedHost = Ephemeral.OpenInteractiveSession(entry, context, radioWindow, sigMeta)
        if not openedHost and radioWindow and type(radioWindow.emitRadioFlavor) == "function" then
            local lineText = entry.summary or (entry.lines and entry.lines[1] and entry.lines[1].text)
            if type(lineText) == "string" and lineText ~= "" then
                pcall(radioWindow.emitRadioFlavor, radioWindow, "intercept", lineText, 300)
            end
        end
        for _, fn in pairs(Ephemeral._clientListeners) do
            if type(fn) == "function" then pcall(fn, entry, context, radioWindow, sigMeta) end
        end
        Ephemeral.SendServerAction(entry, openedHost and "opened" or "intercept", nil, context and context.player)
        return true
    end

    function Ephemeral.HandleClientSync(args)
        if type(args) ~= "table" or type(args.signals) ~= "table" then return false end
        local role = I.runtimeRole()
        if role and type(role.IsPureClient) == "function" and role.IsPureClient() then
            local nextMap = {}
            for i = 1, #args.signals do
                local row = args.signals[i]
                if type(row) == "table" and row.id then nextMap[tostring(row.id)] = row end
            end
            Ephemeral._signals = nextMap
            Ephemeral._revision = tonumber(args.revision) or (Ephemeral._revision + 1)
        end
        return true
    end

    function Ephemeral.HandleServerIntercept(player, args)
        args = type(args) == "table" and args or {}
        local sigID = tostring(args.signalID or "")
        local entry = Ephemeral._signals[sigID]
        if not entry then return false, "ephemeral_not_found" end
        local actionID = tostring(args.actionID or "intercept")
        local okR, eventRadio = pcall(require, "PsychopatzCore/World/MapEvents/PsychopatzMapEventRadio")
        if okR and type(eventRadio) == "table" and type(eventRadio.DispatchServerAction) == "function" then
            pcall(eventRadio.DispatchServerAction, actionID, entry, args.extra, player)
        end
        for _, fn in pairs(Ephemeral._serverListeners) do
            if type(fn) == "function" then pcall(fn, player, entry, args) end
        end
        if entry.consumeOnLock == true and (actionID == "close" or actionID == "intercept") then
            Ephemeral.Remove(sigID)
        end
        return true, entry
    end
end

return Role
