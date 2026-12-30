-- Client cache and command transport for PsychopatzCore actor knowledge.
-- Shared by ProjectHoomans and DynamicTrading (DTAbstract & DTLive).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

PsychopatzCore.ActorKnowledgeClient = PsychopatzCore.ActorKnowledgeClient or {}
local Client = PsychopatzCore.ActorKnowledgeClient

Client.COMMAND_REQUEST = "ActorKnowledgeRequest"
Client.COMMAND_SNAPSHOT = "ActorKnowledgeSnapshot"
Client.COMMAND_IDENTITY_CLAIM = "ActorIdentityClaimRequest"
Client.COMMAND_IDENTITY_RESULT = "ActorIdentityClaimResult"
Client.COMMAND_DISCLOSE = "ActorKnowledgeDiscloseRequest"
Client.COMMAND_DISCLOSE_RESULT = "ActorKnowledgeDisclosureResult"
Client.COMMAND_REFERRAL = "ActorKnowledgeReferralRequest"
Client.COMMAND_SOCIAL_INQUIRY = "ActorSocialInquiryRequest"
Client.COMMAND_SOCIAL_INQUIRY_RESULT = "ActorSocialInquiryResult"

Client.Store = Client.Store or {}
Client.Listeners = Client.Listeners or {}
Client._reqSeq = Client._reqSeq or 0

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function localPlayer()
    return (getSpecificPlayer and getSpecificPlayer(0))
        or (getPlayer and getPlayer())
        or nil
end

local function nextRequestID(prefix)
    Client._reqSeq = (tonumber(Client._reqSeq) or 0) + 1
    return tostring(prefix or "ak") .. ":" .. tostring(Client._reqSeq)
end

local function notifyListeners(actorID, snapshot, sourceActorID)
    for i = 1, #Client.Listeners do
        local fn = Client.Listeners[i]
        if type(fn) == "function" then
            pcall(fn, actorID, snapshot, sourceActorID)
        end
    end
end

local function activeHostFor(actorID, sourceActorID)
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.GetActiveHost) == "function" then
        return conv.GetActiveHost(actorID, sourceActorID)
    end
    return nil
end

local function formatStageLabel(snapshot)
    if type(snapshot) ~= "table" then return nil end
    local base = nil
    if snapshot.nameKnown == true and snapshot.knownName and snapshot.knownName ~= "" then
        base = tostring(snapshot.knownName)
    elseif snapshot.nicknameKnown == true and snapshot.knownNickname and snapshot.knownNickname ~= "" then
        base = tostring(snapshot.knownNickname)
    end
    local role = (snapshot.roleKnown == true and snapshot.knownRoleLabel
        and tostring(snapshot.knownRoleLabel) ~= "")
        and tostring(snapshot.knownRoleLabel) or nil
    if base and role then
        return base .. " | " .. role
    elseif base then
        return base
    elseif role then
        return "Stranger | " .. role
    end
    return nil
end

local function syncHostContext(host, snapshot)
    if not host or not host.spec or type(snapshot) ~= "table" then return end
    local ctx = type(host.spec.context) == "table" and host.spec.context or nil
    if not ctx then return end
    local displayName = nil
    if snapshot.nameKnown == true and snapshot.knownName then
        ctx.npcName = snapshot.knownName
        ctx.knownName = snapshot.knownName
        ctx.identityState = "known"
        ctx.identityNameKnown = true
        displayName = snapshot.knownName
    elseif snapshot.nicknameKnown == true and snapshot.knownNickname then
        displayName = snapshot.knownNickname
    end
    if snapshot.nicknameKnown == true and snapshot.knownNickname then
        ctx.nicknameKnown = true
        ctx.knownNickname = snapshot.knownNickname
    end
    if snapshot.surnameKnown == true and snapshot.knownSurname then
        ctx.surnameKnown = true
        ctx.knownSurname = snapshot.knownSurname
    end
    if snapshot.factionKnown == true and (snapshot.factionName or type(snapshot.factionBanner) == "table") then
        ctx.factionKnown = true
        ctx.factionID = snapshot.factionID or ctx.factionID
        if snapshot.factionName then ctx.factionName = snapshot.factionName end
        if type(snapshot.factionPresentation) == "table" then
            ctx.factionPresentation = snapshot.factionPresentation
        end
        if type(snapshot.factionBanner) == "table" then
            ctx.factionBanner = snapshot.factionBanner
        end
        if type(snapshot.factionColor) == "table" then
            ctx.factionColor = snapshot.factionColor
        end
    end
    if snapshot.roleKnown == true and snapshot.knownRoleID then
        ctx.roleKnown = true
        ctx.knownRoleID = snapshot.knownRoleID
        ctx.knownRoleLabel = snapshot.knownRoleLabel
    end
    if type(ctx.knowledge) == "table" then
        for k, v in pairs(snapshot) do
            ctx.knowledge[k] = v
        end
    end
    if type(host.spec.knowledge) == "table" and host.spec.knowledge ~= ctx.knowledge then
        for k, v in pairs(snapshot) do
            host.spec.knowledge[k] = v
        end
    end
    local stageLabel = nil
    if type(host.resolveSpeakerLabel) == "function" then
        stageLabel = host:resolveSpeakerLabel()
    end
    if (not stageLabel or stageLabel == "") then
        stageLabel = formatStageLabel(snapshot)
    end
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    local inline = conv and conv.Inline and conv.Inline.active or nil
    if inline and inline.host == host then
        if stageLabel and stageLabel ~= "" then
            inline.speakerName = displayName or stageLabel
            host.spec.npcName = displayName or stageLabel
        end
        if type(conv.Inline.RefreshTitle) == "function" then
            conv.Inline.RefreshTitle()
        end
    end
    local squadStage = (host.view and host.view.squadStage) or host.squadStage
    if squadStage and stageLabel and stageLabel ~= ""
        and type(squadStage.updateMemberDisplayName) == "function"
    then
        host.spec.npcName = stageLabel
        squadStage:updateMemberDisplayName(snapshot.actorID or host.spec.npcID, stageLabel)
    end
end

local function syncSquadMemberIfPresent(actorID, snapshot)
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    local view = conv and conv.instance or nil
    if not view or not view.squadStage or type(view.spec) ~= "table" then return end
    local members = view.spec.squadMembers
    if type(members) ~= "table" then return end
    local aKey = tostring(actorID or "")
    if aKey == "" then return end
    for i = 1, #members do
        local m = members[i]
        if type(m) == "table" and tostring(m.actorID or "") == aKey then
            local ctx = type(view.spec.context) == "table" and view.spec.context or nil
            local label = nil
            if ctx and type(ctx.resolveSpeakerName) == "function" then
                local ok, resolved = pcall(ctx.resolveSpeakerName, aKey)
                if ok and type(resolved) == "string" and resolved ~= "" then
                    label = resolved
                end
            end
            if not label then
                label = formatStageLabel(snapshot) or "Stranger"
            end
            m.displayName = label
            if type(view.squadStage.updateMemberDisplayName) == "function" then
                view.squadStage:updateMemberDisplayName(aKey, label)
            end
            return
        end
    end
end

local function dispatchToServer(command, args, serverMethodName)
    local player = localPlayer()
    local isRemoteClient = RuntimeRole.IsClient()
    if not isRemoteClient then
        local server = PsychopatzCore and PsychopatzCore.ActorKnowledgeServer or nil
        if server and type(server[serverMethodName]) == "function" then
            local ok, accepted, res = pcall(server[serverMethodName], player, args)
            if ok then return accepted == true, res end
            return false, "server_dispatch_error"
        end
    end
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if player and transport and type(transport.SendToAuthority) == "function" then
        local ok, reason = transport.SendToAuthority(commandModule(), command, args, player)
        if ok then return true, "dispatched" end
        return false, reason or "client_transport_unavailable"
    end
    return false, "client_transport_unavailable"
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

function Client.Get(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil end
    return Client.Store[actorID]
end

local function nonPlaceholderString(value)
    if type(value) ~= "string" then return nil end
    local trimmed = string.gsub(value, "^%s*(.-)%s*$", "%1")
    if trimmed == "" then return nil end
    local lower = string.lower(trimmed)
    if lower == "stranger" or lower == "unknown" or lower == "unknown survivor" then
        return nil
    end
    return trimmed
end

-- Mirror canonical identity fields from a domain mod's knowledge snapshot
-- (e.g. ProjectHoomans npcKnowledge) into PsychopatzCore.ActorKnowledgeClient
-- so Core ConversationHost, Radio, Map, Foundation, and DynamicTrading share
-- one consistent Named/Unnamed truth.
function Client.ProjectFromExternal(actorID, externalSnapshot)
    actorID = tostring(actorID or "")
    if actorID == "" or type(externalSnapshot) ~= "table" then return nil end
    local existing = type(Client.Store[actorID]) == "table" and Client.Store[actorID] or {}
    local merged = {}
    for k, v in pairs(existing) do merged[k] = v end
    merged.actorID = actorID

    local identity = type(externalSnapshot.identity) == "table"
        and externalSnapshot.identity or {}
    local knownName = nonPlaceholderString(externalSnapshot.knownName)
        or nonPlaceholderString(identity.displayName)
        or nonPlaceholderString(identity.firstName)
        or nonPlaceholderString(identity.forename)
    if externalSnapshot.nameKnown == true or knownName ~= nil then
        merged.nameKnown = true
        if knownName ~= nil then merged.knownName = knownName end
    elseif merged.nameKnown == nil and externalSnapshot.nameKnown == false then
        merged.nameKnown = false
    end

    local nick = nonPlaceholderString(externalSnapshot.knownNickname)
        or nonPlaceholderString(identity.nickname)
    if externalSnapshot.nicknameKnown == true or nick ~= nil then
        merged.nicknameKnown = true
        if nick ~= nil then merged.knownNickname = nick end
    end

    local surname = nonPlaceholderString(externalSnapshot.knownSurname)
        or nonPlaceholderString(identity.surname)
    if externalSnapshot.surnameKnown == true or surname ~= nil then
        merged.surnameKnown = true
        if surname ~= nil then merged.knownSurname = surname end
    end

    local factionName = nonPlaceholderString(externalSnapshot.factionName)
        or nonPlaceholderString(identity.factionName)
    if externalSnapshot.factionKnown == true or factionName ~= nil then
        merged.factionKnown = true
        if factionName ~= nil then merged.factionName = factionName end
    end

    local roleLabel = nonPlaceholderString(externalSnapshot.knownRoleLabel)
        or nonPlaceholderString(identity.occupation)
    if externalSnapshot.roleKnown == true or roleLabel ~= nil then
        merged.roleKnown = true
        if roleLabel ~= nil then merged.knownRoleLabel = roleLabel end
    end

    if externalSnapshot.revision ~= nil then
        merged.revision = tonumber(externalSnapshot.revision) or merged.revision
    end

    Client.Store[actorID] = merged
    return merged
end

function Client.ApplySnapshot(payload)
    if type(payload) ~= "table" or type(payload.knowledge) ~= "table" then
        return false
    end
    local actorID = tostring(payload.actorID or payload.knowledge.actorID or "")
    if actorID == "" then return false end
    local prev = Client.Store[actorID]
    local same = type(prev) == "table"
        and tonumber(prev.revision) == tonumber(payload.knowledge.revision)
        and prev.knownName == payload.knowledge.knownName
        and prev.factionName == payload.knowledge.factionName
        and prev.roleKnown == payload.knowledge.roleKnown
        and prev.knownRoleID == payload.knowledge.knownRoleID
        and prev.knownRoleLabel == payload.knowledge.knownRoleLabel
    Client.Store[actorID] = payload.knowledge
    local srcID = payload.sourceActorID and tostring(payload.sourceActorID) or nil
    if srcID and srcID ~= "" and srcID ~= actorID then
        Client.Store[srcID] = payload.knowledge
    end
    local host = activeHostFor(actorID, srcID)
    if host then
        syncHostContext(host, payload.knowledge)
    else
        syncSquadMemberIfPresent(actorID, payload.knowledge)
    end
    if not same then
        local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
        if conv and type(conv.MarkActorDirty) == "function" then
            conv.MarkActorDirty(actorID, srcID)
        end
        notifyListeners(actorID, payload.knowledge, srcID)
    end
    return true
end

function Client.Request(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return false, "actor_required" end
    return dispatchToServer(Client.COMMAND_REQUEST, {
        actorID = actorID,
    }, "HandleKnowledgeRequest")
end

function Client.SubmitIdentityClaim(actorID, options)
    actorID = tostring(actorID or "")
    options = type(options) == "table" and options or {}
    if actorID == "" then return false, "actor_required" end
    local reqID = options.requestID or nextRequestID("core_id")
    local args = {
        requestID = reqID,
        actorID = actorID,
        sourceActorID = options.sourceActorID,
        provider = options.provider,
        kind = options.kind or Exchange.EVENT_CLAIM,
        claimMode = options.claimMode,
        claimedName = options.claimedName,
        responseStyle = options.responseStyle,
        origin = options.origin or "trader_conversation",
        trust = tonumber(options.trust),
        approval = tonumber(options.approval),
        socialStyle = options.socialStyle,
        channelMedium = options.channelMedium,
        signalQuality = options.signalQuality,
        turnIndex = tonumber(options.turnIndex),
        foggy = options.foggy,
        raining = options.raining,
        cold = options.cold,
        isNightOrDusk = options.isNightOrDusk,
        injured = options.injured,
        tired = options.tired,
    }
    return dispatchToServer(Client.COMMAND_IDENTITY_CLAIM, args, "HandleIdentityClaim")
end

function Client.RequestDisclosure(actorID, topicID, options)
    actorID = tostring(actorID or "")
    topicID = tostring(topicID or "")
    options = type(options) == "table" and options or {}
    if actorID == "" or topicID == "" then
        return false, "invalid_disclosure_request"
    end
    local reqID = options.requestID or nextRequestID("core_disc")
    local args = {
        requestID = reqID,
        actorID = actorID,
        sourceActorID = options.sourceActorID,
        provider = options.provider,
        topicID = topicID,
        origin = options.origin or "trader_conversation",
        suppressReply = options.suppressReply == true,
        trust = tonumber(options.trust),
        approval = tonumber(options.approval),
        socialStyle = options.socialStyle,
        channelMedium = options.channelMedium,
        signalQuality = options.signalQuality,
        turnIndex = tonumber(options.turnIndex),
        foggy = options.foggy,
        raining = options.raining,
        cold = options.cold,
        isNightOrDusk = options.isNightOrDusk,
        injured = options.injured,
        tired = options.tired,
    }
    return dispatchToServer(Client.COMMAND_DISCLOSE, args, "HandleDiscloseTopic")
end

-- Submits a third-party referral / introduction (e.g., guard introducing
-- merchant, merchant introducing guard, or friends/refugees introducing each
-- other) through the single authoritative Core knowledge store.
function Client.SubmitReferral(sourceActorID, subjectActorID, facts, options)
    subjectActorID = tostring(subjectActorID or "")
    if subjectActorID == "" or type(facts) ~= "table" then
        return false, "invalid_referral"
    end
    options = type(options) == "table" and options or {}
    local reqID = options.requestID or nextRequestID("core_ref")
    local args = {
        requestID = reqID,
        sourceActorID = sourceActorID and tostring(sourceActorID) or nil,
        subjectActorID = subjectActorID,
        subjectSourceActorID = options.subjectSourceActorID,
        facts = facts,
        provider = options.provider,
        sourceType = options.sourceType or "referral",
        revealNameFromAuthority = options.revealNameFromAuthority == true,
    }
    return dispatchToServer(Client.COMMAND_REFERRAL, args, "HandleReferral")
end

local function deliverResponse(args)
    if type(args) ~= "table" then return end
    if type(args.knowledge) == "table" then
        Client.ApplySnapshot({
            actorID = args.actorID,
            sourceActorID = args.sourceActorID,
            knowledge = args.knowledge,
        })
    end
    if args.suppressReply == true then return end
    local text = args.responseText
    if type(text) ~= "string" or text == "" then return end
    local host = activeHostFor(args.actorID, args.sourceActorID)
    if host and host.session then
        if type(host.markDirty) == "function" then
            host:markDirty(args.actorID or args.sourceActorID)
        end
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text })
        elseif type(host.session.append) == "function" then
            host.session:append("npc", { text = text, fallback = text })
        end
    end
end

-- Requests a server-authoritative third-party social inquiry (roster, role,
-- personality, opinion, whereabouts) through PsychopatzSocialInquiry.
function Client.RequestSocialInquiry(speakerActorID, aspect, options)
    speakerActorID = tostring(speakerActorID or "")
    if speakerActorID == "" then return false, "actor_required" end
    options = type(options) == "table" and options or {}
    local reqID = options.requestID or nextRequestID("core_socinq")
    local args = {
        requestID = reqID,
        actorID = speakerActorID,
        sourceActorID = options.sourceActorID or speakerActorID,
        provider = options.provider,
        aspect = tostring(aspect or "roster"),
        targetActorID = options.targetActorID,
        queryText = options.queryText,
        roster = options.roster,
        relationship = options.relationship,
        familiarity = tonumber(options.familiarity),
        approval = tonumber(options.approval),
        stance = options.stance,
        hostile = options.hostile,
        traits = options.traits,
        maxPeers = tonumber(options.maxPeers),
        allowSinglePeerFallback = options.allowSinglePeerFallback,
        nearbyActorIDs = options.nearbyActorIDs,
        suppressReply = options.suppressReply == true,
    }
    return dispatchToServer(Client.COMMAND_SOCIAL_INQUIRY, args, "HandleSocialInquiry")
end

local function mergeHostPeers(host, peers, activePeer)
    if not host or not host.spec or type(host.spec.context) ~= "table" then return end
    local ctx = host.spec.context
    if type(peers) == "table" and #peers > 0 then
        ctx.discoveredPeers = type(ctx.discoveredPeers) == "table" and ctx.discoveredPeers or {}
        local seen = {}
        for i = 1, #ctx.discoveredPeers do
            local p = ctx.discoveredPeers[i]
            if type(p) == "table" and p.actorID then seen[p.actorID] = i end
        end
        for i = 1, #peers do
            local p = peers[i]
            if type(p) == "table" and p.actorID then
                if seen[p.actorID] then
                    ctx.discoveredPeers[seen[p.actorID]] = p
                else
                    ctx.discoveredPeers[#ctx.discoveredPeers + 1] = p
                    seen[p.actorID] = #ctx.discoveredPeers
                end
            end
        end
    end
    if type(activePeer) == "table" and activePeer.actorID then
        ctx.activeInquiryPeer = activePeer
    end
end

local function deliverSocialInquiryResult(args)
    if type(args) ~= "table" then return end
    if type(args.snapshots) == "table" then
        for aid, snap in pairs(args.snapshots) do
            if type(snap) == "table" then
                Client.ApplySnapshot({
                    actorID = aid,
                    sourceActorID = aid,
                    knowledge = snap,
                })
            end
        end
    end
    local host = activeHostFor(args.actorID, args.sourceActorID)
    if host then
        mergeHostPeers(host, args.peers, args.activePeer)
    end
    deliverResponse(args)
    if args.suppressReply ~= true and host and host.session
        and type(args.interjection) == "table"
        and type(args.interjection.text) == "string"
        and args.interjection.text ~= ""
    then
        local it = args.interjection
        local line = (it.speakerName and it.speakerName ~= "")
            and (tostring(it.speakerName) .. ": " .. it.text) or it.text
        local msg = {
            speaker = it.speakerName,
            actorID = it.speakerActorID,
            text = line,
            fallback = line,
        }
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", msg)
        elseif type(host.session.append) == "function" then
            host.session:append("npc", msg)
        end
    end
end

local function onServerCommand(module, command, args)
    if module ~= commandModule() then return end
    if command == Client.COMMAND_SNAPSHOT then
        Client.ApplySnapshot(args)
    elseif command == Client.COMMAND_SOCIAL_INQUIRY_RESULT then
        deliverSocialInquiryResult(args)
    elseif command == Client.COMMAND_IDENTITY_RESULT
        or command == Client.COMMAND_DISCLOSE_RESULT
    then
        deliverResponse(args)
    end
end

if Events and Events.OnServerCommand and Events.OnServerCommand.Add
    and not Client._serverHook
then
    Client._serverHook = true
    Events.OnServerCommand.Add(onServerCommand)
end

return Client
