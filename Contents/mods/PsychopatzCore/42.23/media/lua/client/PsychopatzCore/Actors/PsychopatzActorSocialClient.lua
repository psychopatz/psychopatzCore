-- Client transport and state cache for portable social acts & gift offers.
-- Mirrors PsychopatzActorKnowledgeClient over PsychopatzCore.Transport.
-- Shared by ProjectHoomans and DynamicTrading (DTAbstract & DTLive).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

PsychopatzCore.ActorSocialClient = PsychopatzCore.ActorSocialClient or {}
local Client = PsychopatzCore.ActorSocialClient

Client.COMMAND_SOCIAL_ACT = "ActorSocialActRequest"
Client.COMMAND_SOCIAL_RESULT = "ActorSocialActResult"
Client.COMMAND_GIFT_OFFER = "ActorGiftOfferRequest"
Client.COMMAND_GIFT_RESULT = "ActorGiftOfferResult"
Client.COMMAND_SOCIAL_SNAPSHOT = "ActorSocialSnapshotRequest"
Client.COMMAND_SOCIAL_SNAPSHOT_RESULT = "ActorSocialSnapshotResult"

Client.State = Client.State or {}
Client.Diary = Client.Diary or {}
Client.MAX_DIARY_ENTRIES = 32
Client.Listeners = Client.Listeners or {}
Client._reqSeq = Client._reqSeq or 0

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function localPlayer()
    return (getSpecificPlayer and getSpecificPlayer(0))
        or (getPlayer and getPlayer()) or nil
end

local function nextRequestID(prefix)
    Client._reqSeq = (tonumber(Client._reqSeq) or 0) + 1
    return tostring(prefix or "soc") .. ":" .. tostring(Client._reqSeq)
end

local function dispatchToServer(command, args, serverMethodName)
    local player = localPlayer()
    local isRemoteClient = not RuntimeRole.HasServerAuthority()
    if not isRemoteClient then
        local server = PsychopatzCore and PsychopatzCore.ActorSocialServer or nil
        if server and type(server[serverMethodName]) == "function" then
            local ok, accepted, res = pcall(server[serverMethodName], player, args)
            if ok then return accepted == true, res end
            return false, "social_server_dispatch_error"
        end
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if transport and type(transport.SendToAuthority) == "function" then
        transport.SendToAuthority(commandModule(), command, args)
        return true, "dispatched"
    end
    if player and type(sendClientCommand) == "function" then
        sendClientCommand(player, commandModule(), command, args)
        return true, "dispatched"
    end
    return false, "client_transport_unavailable"
end

local function notifyListeners(args)
    for i = 1, #Client.Listeners do
        local fn = Client.Listeners[i]
        if type(fn) == "function" then
            pcall(fn, args)
        end
    end
end

function Client.Subscribe(listener)
    if type(listener) ~= "function" then return function() end end
    Client.Listeners[#Client.Listeners + 1] = listener
    return function()
        for i = #Client.Listeners, 1, -1 do
            if Client.Listeners[i] == listener then
                table.remove(Client.Listeners, i)
            end
        end
    end
end

function Client.GetState(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil end
    return Client.State[actorID]
end

function Client.GetHostilityCount(actorID)
    local st = Client.GetState(actorID)
    return st and (tonumber(st.hostilityCount) or 0) or 0
end

function Client.GetDiary(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return {} end
    return Client.Diary[actorID] or {}
end

function Client.ClearDiary(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return false end
    Client.Diary[actorID] = {}
    return true
end

function Client.SubmitSocialAct(actorID, actID, options)
    actorID = tostring(actorID or "")
    actID = string.upper(tostring(actID or ""))
    if actorID == "" or actID == "" then return false, "invalid_social_act" end
    options = type(options) == "table" and options or {}
    local args = {
        requestID = options.requestID or nextRequestID("core_soc"),
        actorID = actorID,
        sourceActorID = options.sourceActorID,
        actID = actID,
        mode = options.mode or options.medium or "in_person",
        medium = options.medium or options.mode or "in_person",
        signalQuality = options.signalQuality,
        actorRole = options.actorRole,
        voiceRegister = options.voiceRegister,
        apologyTopic = options.apologyTopic,
        rawText = options.rawText,
        fedUp = options.fedUp,
    }
    return dispatchToServer(Client.COMMAND_SOCIAL_ACT, args, "HandleSocialAct")
end

function Client.SubmitGiftOffer(actorID, itemType, options)
    actorID = tostring(actorID or "")
    itemType = tostring(itemType or "")
    options = type(options) == "table" and options or {}
    if actorID == "" or (itemType == "" and options.itemID == nil) then
        return false, "invalid_gift_offer"
    end
    local args = {
        requestID = options.requestID or nextRequestID("core_gift"),
        actorID = actorID,
        sourceActorID = options.sourceActorID,
        itemType = itemType,
        itemID = options.itemID,
        quantity = options.quantity,
        isPeaceOffering = options.isPeaceOffering == true,
        apologyTopic = options.apologyTopic,
        mode = options.mode or options.medium or "in_person",
        medium = options.medium or options.mode or "in_person",
        signalQuality = options.signalQuality,
        actorRole = options.actorRole,
        actorProfile = options.actorProfile,
        fedUp = options.fedUp,
    }
    return dispatchToServer(Client.COMMAND_GIFT_OFFER, args, "HandleGiftOffer")
end

function Client.RequestSnapshot(actorID, options)
    actorID = tostring(actorID or "")
    if actorID == "" then return false, "actor_id_required" end
    options = type(options) == "table" and options or {}
    local args = {
        requestID = options.requestID or nextRequestID("core_snap"),
        actorID = actorID,
        sourceActorID = options.sourceActorID,
    }
    return dispatchToServer(Client.COMMAND_SOCIAL_SNAPSHOT, args, "HandleSocialSnapshot")
end

function Client.ApplyResult(args)
    if type(args) ~= "table" then return end
    local actorID = tostring(args.actorID or "")
    local isSnapshot = args.isSnapshot == true
    if actorID ~= "" then
        local prev = Client.State[actorID]
        Client.State[actorID] = {
            lastActID = args.actID or (prev and prev.lastActID or nil),
            lastOutcome = isSnapshot and (prev and prev.lastOutcome or "snapshot")
                or (args.status or (args.accepted and "applied" or args.reason)),
            approval = tonumber(args.approval) ~= nil and tonumber(args.approval) or (prev and prev.approval or 0),
            respect = tonumber(args.respect) ~= nil and tonumber(args.respect) or (prev and prev.respect or 0),
            familiarity = tonumber(args.familiarity) ~= nil and tonumber(args.familiarity) or (prev and prev.familiarity or 0),
            state = args.state or (prev and prev.state or "unknown"),
            bond = args.bond ~= nil and args.bond or (prev and prev.bond or nil),
            topAnchorType = args.topAnchorType or (prev and prev.topAnchorType or nil),
            topAnchorTarget = args.topAnchorTarget or (prev and prev.topAnchorTarget or nil),
            memories = type(args.memories) == "table" and args.memories or (prev and prev.memories or nil),
            socialCircle = type(args.socialCircle) == "table" and args.socialCircle or (prev and prev.socialCircle or nil),
            revision = tonumber(args.revision) or (prev and tonumber(prev.revision) or 0),
            hostilityCount = tonumber(args.hostilityCount) or (prev and tonumber(prev.hostilityCount) or 0),
            fedUp = isSnapshot and (prev and prev.fedUp == true or false) or (args.fedUp == true),
            annoyed = isSnapshot and (prev and prev.annoyed == true or false) or (args.annoyed == true),
            aggro = isSnapshot and (prev and prev.aggro == true or false) or (args.aggro == true),
            reconciled = args.reconciled == true,
            apologyOutcome = args.apologyOutcome,
            topGrievance = args.topGrievance,
            escalationAction = args.escalationAction or (prev and prev.escalationAction or nil),
            escalationExit = args.escalationExit or (prev and prev.escalationExit or nil),
            feeling = args.feeling or (prev and prev.feeling or nil),
            feelingFamily = args.feelingFamily or (prev and prev.feelingFamily or nil),
            feelingIntensity = args.feelingIntensity or (prev and prev.feelingIntensity or nil),
            secondaryFeeling = args.secondaryFeeling or (prev and prev.secondaryFeeling or nil),
        }
        if not isSnapshot then
            local diary = Client.Diary[actorID]
            if type(diary) ~= "table" then
                diary = {}
                Client.Diary[actorID] = diary
            end
            diary[#diary + 1] = {
                kind = "social_act",
                actID = args.actID,
                outcome = Client.State[actorID].lastOutcome,
                approval = Client.State[actorID].approval,
                respect = Client.State[actorID].respect,
                familiarity = Client.State[actorID].familiarity,
                appliedDelta = args.appliedDelta,
                responseText = args.responseText,
                hostilityCount = Client.State[actorID].hostilityCount,
            }
            while #diary > Client.MAX_DIARY_ENTRIES do
                table.remove(diary, 1)
            end
        end
    end
    if not isSnapshot then
        local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
        local host = conv and type(conv.GetActiveHost) == "function"
            and conv.GetActiveHost(args.actorID, args.sourceActorID) or nil
        if host then
            host._lastSocialAct = args.actID
            host._hostilityCount = tonumber(args.hostilityCount) or host._hostilityCount or 0
            host._lastSocialState = Client.State[actorID]
            if type(args.responseText) == "string" and args.responseText ~= "" and host.session then
                if type(host.session.queueMessage) == "function" then
                    host.session:queueMessage("npc", { text = args.responseText, fallback = args.responseText })
                elseif type(host.session.append) == "function" then
                    host.session:append("npc", { text = args.responseText, fallback = args.responseText })
                end
            end
            local tradeWinAPI = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.TradeWindow or nil
            local tradeWin = tradeWinAPI and tradeWinAPI.instance or nil
            local tradeOpenForHost = tradeWin ~= nil
                and (not tradeWin.getIsVisible or tradeWin:getIsVisible() ~= false)
                and (tradeWin.conversationHost == host
                    or (actorID ~= "" and tostring(tradeWin.npcId or "") == actorID))
            if args.shouldClose == true or args.aggro == true then
                if tradeOpenForHost and type(tradeWin.onSocialEscalationClose) == "function" then
                    -- Let TradeWindow coordinate a clean 2s read beat (or 0ms aggro teardown)
                    -- without triggering a suspended ConversationView fade over the trade UI!
                    tradeWin:onSocialEscalationClose(args)
                elseif args.aggro == true and conv and conv.instance and type(conv.instance.close) == "function" then
                    conv.instance:close("social_aggro", { immediate = true })
                elseif host.session then
                    host.session.pendingClose = true
                    host.session.pendingCloseReason = args.escalationExit or "social_escalation"
                end
            end
            if args.reconciled == true then
                local view = conv and conv.instance or nil
                local stage = (view and view.squadStage) or host.squadStage or nil
                if stage then
                    if type(stage.applyAlertStance) == "function" then
                        pcall(stage.applyAlertStance, stage, false)
                    end
                    if type(stage.slots) == "table" then
                        for i = 1, #stage.slots do
                            local slot = stage.slots[i]
                            if type(slot) == "table" then
                                slot.previewWeaponStance = false
                                if slot.panel and type(slot.panel.setWeaponPreviewAttacking) == "function" then
                                    pcall(slot.panel.setWeaponPreviewAttacking, slot.panel, false)
                                end
                            end
                        end
                    end
                end
            end
            if type(host.markDirty) == "function" then
                host:markDirty(actorID)
            end
            local perfPipe = PsychopatzCore and PsychopatzCore.Performance and PsychopatzCore.Performance.Pipeline or nil
            if not (perfPipe and type(perfPipe.SyncRestingMood) == "function") then
                pcall(require, "PsychopatzCore/Performance/PsychopatzPerformancePipeline_MoodSync")
                perfPipe = PsychopatzCore and PsychopatzCore.Performance and PsychopatzCore.Performance.Pipeline or nil
            end
            if perfPipe and type(perfPipe.SyncRestingMood) == "function" then
                perfPipe.SyncRestingMood(host, actorID, Client.State[actorID] or args)
            end
        end
    end
    notifyListeners(args)
end

local function onServerCommand(module, command, args)
    if module ~= commandModule() then return end
    if command == Client.COMMAND_SOCIAL_RESULT
        or command == Client.COMMAND_GIFT_RESULT
        or command == Client.COMMAND_SOCIAL_SNAPSHOT_RESULT
    then
        Client.ApplyResult(args)
    end
end

if Events and Events.OnServerCommand and Events.OnServerCommand.Add and not Client._serverHook then
    Client._serverHook = true
    Events.OnServerCommand.Add(onServerCommand)
end

return Client
