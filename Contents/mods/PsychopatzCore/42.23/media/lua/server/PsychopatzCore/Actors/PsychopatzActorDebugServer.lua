-- Server-authoritative portable actor debug & relationship inspector service.
-- Shared by ProjectHoomans and DynamicTrading (DT_STANDALONE & DT_EXPANDED)
-- over PsychopatzCore.Transport. Strictly gated by PsychopatzCore.Debug.CanUse.
-- Zero hardcoded role strings; domain mods attach extra fields via
-- RegisterRosterProvider / RegisterSnapshotProvider.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local SocialAuthority = require "PsychopatzCore/Actors/PsychopatzActorSocialAuthority"
local Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore.ActorDebugServer = PsychopatzCore.ActorDebugServer or {}
local Server = PsychopatzCore.ActorDebugServer

Server.COMMAND_ROSTER_REQ = "ActorDebugRosterRequest"
Server.COMMAND_ROSTER_RES = "ActorDebugRosterResult"
Server.COMMAND_REL_REQ = "ActorRelationshipDebugRequest"
Server.COMMAND_REL_RES = "ActorRelationshipDebugResult"
Server.COMMAND_REL_MUTATE = "ActorRelationshipDebugMutate"

Server.MAX_ROSTER_ROWS = 200
Server._rosterProviders = Server._rosterProviders or {}
Server._snapshotProviders = Server._snapshotProviders or {}

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function canUseDebug(player)
    if not player then return true end
    local dbg = PsychopatzCore and PsychopatzCore.Debug or nil
    if dbg and type(dbg.CanUse) == "function" then
        return dbg.CanUse(player) == true
    end
    return false
end

local function worldAgeHours()
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then
        return tonumber(signals.GetWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function playerKeyFor(player)
    local socialSrv = PsychopatzCore and PsychopatzCore.ActorSocialServer or nil
    if socialSrv and type(socialSrv.ResolvePlayerKey) == "function" then
        return socialSrv.ResolvePlayerKey(player)
    end
    if type(player) == "table" and type(player.characterUUID) == "string" and player.characterUUID ~= "" then
        return "player:" .. player.characterUUID
    end
    if player then
        if type(player.getOnlineID) == "function" then
            local ok, oid = pcall(player.getOnlineID, player)
            if ok and tonumber(oid) ~= nil and tonumber(oid) >= 0 then
                return "player:online_" .. tostring(math.floor(tonumber(oid)))
            end
        end
        if type(player.getUsername) == "function" then
            local ok, uname = pcall(player.getUsername, player)
            if ok and type(uname) == "string" and uname ~= "" then
                return "player:" .. uname
            end
        end
    end
    return "player:local"
end

local function sendResult(player, command, payload)
    return Transport.SendToClient(player, commandModule(), command, payload, {
        immediate = not Transport.HasTickLoop(),
    }) == true
end

function Server.RegisterRosterProvider(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    Server._rosterProviders[id] = fn
    return true
end

function Server.RegisterSnapshotProvider(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    Server._snapshotProviders[id] = fn
    return true
end

local function resolveSocialTable(actorID)
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    local actor = registry and type(registry.Get) == "function" and registry:Get(actorID) or nil
    if type(actor) == "table" then
        actor.social = type(actor.social) == "table" and actor.social or {}
        return actor.social, actor
    end
    local knowledgeSrv = PsychopatzCore.ActorKnowledgeServer
    local fbActor = knowledgeSrv and knowledgeSrv.FallbackActors and knowledgeSrv.FallbackActors[actorID] or nil
    if type(fbActor) == "table" then
        fbActor.social = type(fbActor.social) == "table" and fbActor.social or {}
        return fbActor.social, fbActor
    end
    local socialSrv = PsychopatzCore.ActorSocialServer
    if socialSrv then
        socialSrv.FallbackSocial = type(socialSrv.FallbackSocial) == "table" and socialSrv.FallbackSocial or {}
        socialSrv.FallbackSocial[actorID] = type(socialSrv.FallbackSocial[actorID]) == "table"
            and socialSrv.FallbackSocial[actorID] or {}
        return socialSrv.FallbackSocial[actorID], nil
    end
    return nil, nil
end

local function actorDisplayName(actor, actorID)
    if type(actor) ~= "table" then return tostring(actorID or "") end
    local idBlock = actor.identity
    if type(idBlock) == "table" and type(idBlock.displayName) == "string" and idBlock.displayName ~= "" then
        return idBlock.displayName
    end
    if type(actor.displayName) == "string" and actor.displayName ~= "" then
        return actor.displayName
    end
    if type(actor.name) == "string" and actor.name ~= "" then
        return actor.name
    end
    return tostring(actorID or "")
end

local function actorPresenceState(actor)
    if type(actor) ~= "table" then return "abstract" end
    local lease = actor.providerLease
    if type(lease) == "table" and type(lease.state) == "string" and lease.state ~= "" then
        return string.lower(lease.state)
    end
    local world = actor.world
    if type(world) == "table" and world.live == true then
        return "live"
    end
    return "abstract"
end

local function relationshipSummary(social, targetKey)
    local rels = type(social) == "table" and social.relationships or nil
    local rel = type(rels) == "table" and rels[targetKey] or nil
    if type(rel) ~= "table" then
        return { approval = 0, respect = 0, familiarity = 0, state = "neutral", hostilityCount = 0 }
    end
    return {
        approval = tonumber(rel.approval) or 0,
        respect = tonumber(rel.respect) or 0,
        familiarity = tonumber(rel.familiarity) or 0,
        state = tostring(rel.state or "neutral"),
        hostilityCount = math.max(0, tonumber(rel.hostilityCount) or 0),
        lastInteractionAt = tonumber(rel.lastInteractionAt) or 0,
        cooldowns = rel.cooldowns,
        saturation = rel.saturation,
    }
end

local function buildRosterRow(actorID, actor, social, targetKey)
    local rel = relationshipSummary(social, targetKey)
    local world = type(actor) == "table" and type(actor.world) == "table" and actor.world or nil
    local pos = world and type(world.position) == "table" and world.position or nil
    local lease = type(actor) == "table" and type(actor.providerLease) == "table" and actor.providerLease or nil
    return {
        id = tostring(actorID),
        name = actorDisplayName(actor, actorID),
        role = type(actor) == "table" and tostring(actor.role or actor.archetype or "") or "",
        provider = lease and tostring(lease.provider or "") or "",
        presenceState = actorPresenceState(actor),
        x = pos and tonumber(pos.x) or nil,
        y = pos and tonumber(pos.y) or nil,
        z = pos and tonumber(pos.z) or 0,
        approval = rel.approval,
        respect = rel.respect,
        familiarity = rel.familiarity,
        state = rel.state,
        hostilityCount = rel.hostilityCount,
    }
end

local function sortRoster(rows)
    local cmp = function(a, b)
        local na = tostring(a.name or a.id or "")
        local nb = tostring(b.name or b.id or "")
        if na ~= nb then return na < nb end
        return tostring(a.id or "") < tostring(b.id or "")
    end
    if Util and type(Util.sort) == "function" then
        Util.sort(rows, cmp)
    else
        for i = 2, #rows do
            local item = rows[i]
            local j = i - 1
            while j >= 1 and cmp(item, rows[j]) do
                rows[j + 1] = rows[j]
                j = j - 1
            end
            rows[j + 1] = item
        end
    end
    return rows
end

local function collectProviderRows(rows, byID, targetKey)
    for _, fn in pairs(Server._rosterProviders) do
        local ok, extra = pcall(fn, targetKey)
        if ok and type(extra) == "table" then
            for i = 1, #extra do
                local item = extra[i]
                if type(item) == "table" and item.id then
                    local id = tostring(item.id)
                    if byID[id] then
                        for k, v in pairs(item) do
                            if byID[id][k] == nil or byID[id][k] == "" then
                                byID[id][k] = v
                            end
                        end
                    elseif #rows < Server.MAX_ROSTER_ROWS then
                        byID[id] = item
                        rows[#rows + 1] = item
                    end
                end
            end
        end
    end
end

function Server.BuildRoster(player)
    local targetKey = playerKeyFor(player)
    local rows = {}
    local byID = {}
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    if registry and type(registry.ForEach) == "function" then
        registry:ForEach(function(actorID, actor)
            if #rows >= Server.MAX_ROSTER_ROWS then return end
            local id = tostring(actorID)
            local row = buildRosterRow(id, actor, actor and actor.social, targetKey)
            byID[id] = row
            rows[#rows + 1] = row
        end)
    end
    local socialSrv = PsychopatzCore.ActorSocialServer
    if socialSrv and type(socialSrv.FallbackSocial) == "table" then
        for actorID, social in pairs(socialSrv.FallbackSocial) do
            local id = tostring(actorID)
            if not byID[id] and #rows < Server.MAX_ROSTER_ROWS then
                local row = buildRosterRow(id, nil, social, targetKey)
                byID[id] = row
                rows[#rows + 1] = row
            end
        end
    end
    collectProviderRows(rows, byID, targetKey)
    sortRoster(rows)
    return {
        authorized = true,
        targetKey = targetKey,
        rows = rows,
        worldAgeHours = worldAgeHours(),
    }
end

function Server.BuildRelationshipSnapshot(player, actorID, targetKey)
    actorID = tostring(actorID or "")
    targetKey = (type(targetKey) == "string" and targetKey ~= "") and targetKey or playerKeyFor(player)
    if actorID == "" then
        return nil, "actor_id_required"
    end
    local social, actor = resolveSocialTable(actorID)
    local rel = relationshipSummary(social, targetKey)
    local recentCount = (social and type(social.recentEventIDs) == "table") and #social.recentEventIDs or 0
    local personality = (social and type(social.personality) == "table") and social.personality
        or (actor and type(actor.personality) == "table" and actor.personality) or nil

    local extraRows = {}
    for _, fn in pairs(Server._snapshotProviders) do
        local ok, sectionRows = pcall(fn, actorID, targetKey, actor, social)
        if ok and type(sectionRows) == "table" then
            for i = 1, #sectionRows do
                extraRows[#extraRows + 1] = sectionRows[i]
            end
        end
    end

    return {
        authorized = true,
        actorID = actorID,
        actorName = actorDisplayName(actor, actorID),
        targetKey = targetKey,
        relationship = rel,
        morale = social and (tonumber(social.morale) or 0) or 0,
        personality = personality,
        recentEventCount = recentCount,
        providerRows = extraRows,
        worldAgeHours = worldAgeHours(),
    }
end

function Server.HandleRosterRequest(player)
    if not canUseDebug(player) then
        sendResult(player, Server.COMMAND_ROSTER_RES, { authorized = false, reason = "not_authorized", rows = {} })
        return false, "not_authorized"
    end
    local payload = Server.BuildRoster(player)
    sendResult(player, Server.COMMAND_ROSTER_RES, payload)
    return true, payload
end

function Server.HandleRelationshipRequest(player, args)
    args = type(args) == "table" and args or {}
    if not canUseDebug(player) then
        sendResult(player, Server.COMMAND_REL_RES, { authorized = false, reason = "not_authorized" })
        return false, "not_authorized"
    end
    local snap, err = Server.BuildRelationshipSnapshot(player, args.actorID, args.targetKey)
    if not snap then
        sendResult(player, Server.COMMAND_REL_RES, { authorized = true, error = err })
        return false, err
    end
    sendResult(player, Server.COMMAND_REL_RES, snap)
    return true, snap
end

function Server.HandleRelationshipMutate(player, args)
    args = type(args) == "table" and args or {}
    if not canUseDebug(player) then
        sendResult(player, Server.COMMAND_REL_RES, { authorized = false, reason = "not_authorized" })
        return false, "not_authorized"
    end
    local actorID = tostring(args.actorID or "")
    local op = tostring(args.op or "")
    local targetKey = (type(args.targetKey) == "string" and args.targetKey ~= "")
        and args.targetKey or playerKeyFor(player)
    if actorID == "" then return false, "actor_id_required" end

    if op == "fire_social_act" then
        local socialSrv = PsychopatzCore.ActorSocialServer
        if socialSrv and type(socialSrv.HandleSocialAct) == "function" then
            socialSrv.HandleSocialAct(player, {
                actorID = actorID,
                actID = args.actID,
                mode = args.mode or "in_person",
                medium = args.medium or args.mode or "in_person",
                signalQuality = args.signalQuality,
            })
        end
    else
        local social = resolveSocialTable(actorID)
        if not social then return false, "social_state_unavailable" end
        social.relationships = type(social.relationships) == "table" and social.relationships or {}
        if op == "reset_edge" then
            social.relationships[targetKey] = nil
        elseif op == "set_values" then
            local rel = type(social.relationships[targetKey]) == "table" and social.relationships[targetKey] or {}
            if args.approval ~= nil then
                rel.approval = math.max(-100, math.min(100, tonumber(args.approval) or 0))
            end
            if args.respect ~= nil then
                rel.respect = math.max(-100, math.min(100, tonumber(args.respect) or 0))
            end
            if args.familiarity ~= nil then
                rel.familiarity = math.max(0, math.min(100, tonumber(args.familiarity) or 0))
            end
            if args.hostilityCount ~= nil then
                rel.hostilityCount = math.max(0, math.floor(tonumber(args.hostilityCount) or 0))
            end
            if rel.approval <= -15 then rel.state = "enemy"
            elseif rel.approval <= -5 then rel.state = "rival"
            elseif rel.approval >= 25 then rel.state = "friend"
            else rel.state = "neutral" end
            social.relationships[targetKey] = rel
        elseif op == "apply_delta" then
            SocialAuthority.ApplySocialEventOnTable(social, targetKey, {
                eventID = args.eventID,
                worldAgeHours = worldAgeHours(),
                memoryType = "debug_mutation",
                approvalDelta = tonumber(args.approvalDelta) or 0,
                respectDelta = tonumber(args.respectDelta) or 0,
                familiarityDelta = tonumber(args.familiarityDelta) or 0,
                moraleDelta = tonumber(args.moraleDelta) or 0,
                hostilityDelta = tonumber(args.hostilityDelta) or 0,
                resetsHostility = args.resetsHostility == true,
                cooldownHours = 0,
                saturationMax = 100,
            })
        end
    end

    local snap = Server.BuildRelationshipSnapshot(player, actorID, targetKey)
    if snap then
        sendResult(player, Server.COMMAND_REL_RES, snap)
    end
    return true, snap
end

local function onClientCommand(module, command, player, args)
    if module ~= commandModule() then return end
    if command == Server.COMMAND_ROSTER_REQ then
        Server.HandleRosterRequest(player)
    elseif command == Server.COMMAND_REL_REQ then
        Server.HandleRelationshipRequest(player, args)
    elseif command == Server.COMMAND_REL_MUTATE then
        Server.HandleRelationshipMutate(player, args)
    end
end

if Events and Events.OnClientCommand and Events.OnClientCommand.Add and not Server._hooked then
    Server._hooked = true
    Events.OnClientCommand.Add(onClientCommand)
end

return Server
