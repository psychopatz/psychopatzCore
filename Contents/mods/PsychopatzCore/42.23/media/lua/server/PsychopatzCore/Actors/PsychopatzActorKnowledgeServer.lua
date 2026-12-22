-- Server-authoritative per-player actor knowledge and identity exchange.
-- Shared by ProjectHoomans and DynamicTrading (DTAbstract & DTLive).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"
local ActorNames = require "PsychopatzCore/Actors/PsychopatzActorNames"

PsychopatzCore.ActorKnowledgeServer = PsychopatzCore.ActorKnowledgeServer or {}
local Server = PsychopatzCore.ActorKnowledgeServer

Server.COMMAND_REQUEST = "ActorKnowledgeRequest"
Server.COMMAND_SNAPSHOT = "ActorKnowledgeSnapshot"
Server.COMMAND_IDENTITY_CLAIM = "ActorIdentityClaimRequest"
Server.COMMAND_IDENTITY_RESULT = "ActorIdentityClaimResult"
Server.COMMAND_DISCLOSE = "ActorKnowledgeDiscloseRequest"
Server.COMMAND_DISCLOSE_RESULT = "ActorKnowledgeDisclosureResult"
Server.COMMAND_REFERRAL = "ActorKnowledgeReferralRequest"
Server.AuthorityHooks = Server.AuthorityHooks or {}
Server.FallbackActors = Server.FallbackActors or {}

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function sendToPlayer(player, command, payload)
    local ok = Transport.SendToClient(player, commandModule(), command, payload, {
        immediate = not Transport.HasTickLoop(),
    })
    return ok == true
end

local function playerKeyFor(player)
    if type(player) == "table" and type(player.characterUUID) == "string"
        and player.characterUUID ~= ""
    then
        return Knowledge.NormalizePlayerKey(player.characterUUID)
    end
    local pID = PsychopatzCore and PsychopatzCore.PlayerIdentity or nil
    if pID then
        if type(pID.GetCharacterUUID) == "function" then
            local ok, uuid = pcall(pID.GetCharacterUUID, player)
            if ok and type(uuid) == "string" and uuid ~= "" then
                return Knowledge.NormalizePlayerKey(uuid)
            end
        end
        if type(pID.GetKey) == "function" then
            local ok, key = pcall(pID.GetKey, player)
            if ok and type(key) == "string" and key ~= "" then
                return Knowledge.NormalizePlayerKey(key)
            end
        end
    end
    if player then
        if type(player.getOnlineID) == "function" then
            local ok, oid = pcall(player.getOnlineID, player)
            if ok and tonumber(oid) ~= nil and tonumber(oid) >= 0 then
                return Knowledge.NormalizePlayerKey("online_" .. tostring(math.floor(tonumber(oid))))
            end
        end
        if type(player.getUsername) == "function" then
            local ok, uname = pcall(player.getUsername, player)
            if ok and type(uname) == "string" and uname ~= "" then
                return Knowledge.NormalizePlayerKey(uname)
            end
        end
    end
    return "player:local"
end

local FALLBACK_MODDATA_KEY = "PsychopatzCore.ActorKnowledgeFallback"

local function loadFallbackStore()
    if type(ModData) == "table" and type(ModData.getOrCreate) == "function" then
        local ok, data = pcall(ModData.getOrCreate, FALLBACK_MODDATA_KEY)
        if ok and type(data) == "table" then
            data.actors = type(data.actors) == "table" and data.actors or {}
            return data.actors
        end
    end
    return Server.FallbackActors
end

local function syncFallbackStore()
    local persisted = loadFallbackStore()
    if persisted == Server.FallbackActors then return end
    for id, rec in pairs(persisted) do
        if Server.FallbackActors[id] == nil then
            Server.FallbackActors[id] = rec
        end
    end
    for id, rec in pairs(Server.FallbackActors) do
        persisted[id] = rec
    end
end

if Events and Events.OnInitGlobalModData and Events.OnInitGlobalModData.Add
    and not Server._fallbackModDataHook
then
    Server._fallbackModDataHook = true
    Events.OnInitGlobalModData.Add(function()
        syncFallbackStore()
    end)
end

local function resolveRegistry()
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if actors and actors.DefaultRegistry then
        return actors.DefaultRegistry
    end
    return nil
end

local function resolveActor(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, nil end
    local registry = resolveRegistry()
    if registry then
        local actor = nil
        if type(registry.Peek) == "function" then
            actor = registry:Peek(actorID)
        elseif type(registry.Get) == "function" then
            actor = registry:Get(actorID)
        end
        if not actor and type(registry.Resolve) == "function" then
            local resolved = registry:Resolve(actorID)
            local resolvedID = type(resolved) == "table" and (resolved.canonicalActorId or resolved.actorId or resolved.id)
                or (type(resolved) == "string" and resolved or nil)
            if resolvedID and resolvedID ~= "" then
                if type(registry.Peek) == "function" then
                    actor = registry:Peek(resolvedID)
                elseif type(registry.Get) == "function" then
                    actor = registry:Get(resolvedID)
                end
            elseif type(resolved) == "table" and (resolved.actorId or resolved.id) then
                actor = resolved
            end
        end
        if type(actor) == "table" then
            return actor, registry
        end
    end
    syncFallbackStore()
    local fallback = Server.FallbackActors[actorID]
    if type(fallback) == "table" then
        return fallback, nil
    end
    return nil, nil
end

local function persistActor(actor, registry)
    if not actor then return end
    local id = tostring(actor.actorId or actor.id or "")
    if id == "" then return end
    if registry then
        if type(registry.GetRecordsMap) == "function" then
            local map = registry:GetRecordsMap()
            local live = type(map) == "table" and map[id] or nil
            if type(live) == "table" then
                live.knowledge = actor.knowledge
                live.revision = (tonumber(live.revision) or 1) + 1
            end
        elseif type(registry.Put) == "function" then
            pcall(registry.Put, actor)
        end
        if type(registry._mutationListener) == "function" then
            pcall(registry._mutationListener, "commit", id, { knowledge = actor.knowledge })
        end
        if type(registry.MarkDirty) == "function" then
            pcall(registry.MarkDirty, registry, id, { knowledge = actor.knowledge })
        end
        local persistence = PsychopatzCore and PsychopatzCore.ActorPersistence or nil
        if persistence and type(persistence.MarkDirty) == "function" then
            pcall(persistence.MarkDirty, id)
        end
        local okStore, runtimeStore = pcall(require, "PsychopatzCore/Actors/PsychopatzActorRuntimeStore")
        if okStore and type(runtimeStore) == "table" and type(runtimeStore.Save) == "function" then
            local okCall, saved, saveErr = pcall(runtimeStore.Save)
            if not okCall then
                print("[ActorKnowledgeServer][WARN] runtime_store_save_error id=" .. id .. " err=" .. tostring(saved))
            elseif saved == false then
                print("[ActorKnowledgeServer][WARN] runtime_store_save_rejected id=" .. id .. " reason=" .. tostring(saveErr))
            end
        elseif type(registry.Save) == "function" then
            pcall(registry.Save, registry)
        end
    else
        Server.FallbackActors[id] = actor
        local persisted = loadFallbackStore()
        if persisted ~= Server.FallbackActors then
            persisted[id] = actor
        end
    end
end

local function actorFamiliarity(actor, playerKey)
    local social = type(actor) == "table" and actor.social or nil
    local rels = type(social) == "table" and social.relationships or nil
    local rel = type(rels) == "table" and (rels[playerKey] or rels[string.gsub(playerKey, "^player:", "")]) or nil
    if type(rel) ~= "table" then return 0 end
    return math.max(0, tonumber(rel.familiarity) or tonumber(rel.trust) or tonumber(rel.affinity) or 0)
end

local function actorParts(actor)
    if type(actor) ~= "table" then return {} end
    local identity = type(actor.identity) == "table" and actor.identity or {}
    return ActorNames.ResolveParts({
        identity = identity,
        displayName = identity.displayName or actor.displayName or actor.name,
        identitySeed = actor.identitySeed or actor.actorId or actor.id,
        isFemale = actor.isFemale,
    }, { resolveNickname = true, includeNickname = true }) or {}
end

local function survivorWorldRegistry()
    local ok, sw = pcall(require, "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld")
    if ok and type(sw) == "table" and type(sw.GetRuntimeRegistry) == "function" then
        local okR, reg = pcall(sw.GetRuntimeRegistry)
        if okR and type(reg) == "table" then return reg end
    end
    local ok2, sw2 = pcall(require, "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld")
    if ok2 and type(sw2) == "table" and type(sw2.GetRuntimeRegistry) == "function" then
        local okR, reg = pcall(sw2.GetRuntimeRegistry)
        if okR and type(reg) == "table" then return reg end
    end
    local coreSW = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if coreSW and type(coreSW.GetRuntimeRegistry) == "function" then
        local okR, reg = pcall(coreSW.GetRuntimeRegistry)
        if okR and type(reg) == "table" then return reg end
    end
    return nil
end

local function resolveSurvivorWorldAffiliation(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil end
    local sw = survivorWorldRegistry()
    if not sw or type(sw.ListGroups) ~= "function" then return nil end
    local okG, groups = pcall(sw.ListGroups, sw)
    if not okG or type(groups) ~= "table" then return nil end
    for i = 1, #groups do
        local group = groups[i]
        if type(group) == "table" then
            local isLeader = tostring(group.leaderActorID or "") == actorID
            local isMember = isLeader
            if not isMember and type(group.memberActorIDs) == "table" then
                for m = 1, #group.memberActorIDs do
                    if tostring(group.memberActorIDs[m] or "") == actorID then
                        isMember = true
                        break
                    end
                end
            end
            if isMember then
                local faction = nil
                if group.factionID and type(sw.GetFaction) == "function" then
                    local okF, f = pcall(sw.GetFaction, sw, group.factionID)
                    if okF and type(f) == "table" then faction = f end
                end
                local gType = string.upper(tostring(group.groupType or ""))
                local arch = string.lower(tostring(faction and faction.archetypeID or ""))
                local isTraderGroup = (gType == "CARAVAN" or gType == "TRADER"
                    or string.find(arch, "trader", 1, true) ~= nil
                    or string.find(arch, "merchant", 1, true) ~= nil)
                local roleID = nil
                if type(group.roles) == "table" and group.roles[actorID] then
                    roleID = string.lower(tostring(group.roles[actorID]))
                elseif isTraderGroup then
                    roleID = isLeader and "merchant" or "guard"
                end
                local presentation = nil
                if faction and faction.id then
                    local okP, presMod = pcall(require, "PsychopatzCore/Actors/PsychopatzActorFactionPresentation")
                    if okP and type(presMod) == "table" and type(presMod.Build) == "function" then
                        local okB, built = pcall(presMod.Build, {
                            factionID = faction.id,
                            factionName = faction.name,
                            factionArchetypeID = faction.archetypeID,
                            factionEmblem = faction.emblem,
                            presentation = faction.presentation or faction.banner,
                        })
                        if okB and type(built) == "table" then presentation = built end
                    end
                end
                return {
                    groupID = group.id,
                    groupType = group.groupType,
                    isLeader = isLeader,
                    roleID = roleID,
                    factionID = faction and faction.id or group.factionID,
                    factionName = faction and faction.name or nil,
                    factionArchetypeID = faction and faction.archetypeID or nil,
                    factionPresentation = presentation,
                }
            end
        end
    end
    return nil
end

local function resolveActorRole(actor, providerID)
    if type(actor) ~= "table" then return nil, nil end
    local hook = Server.AuthorityHooks[tostring(providerID or actor.provider or "Core")]
    if hook and type(hook.getOccupation) == "function" then
        local ok, roleID, roleLabel = pcall(hook.getOccupation, actor)
        if ok and roleID and tostring(roleID) ~= "" then
            local id = string.lower(tostring(roleID))
            local label = (roleLabel and tostring(roleLabel) ~= "")
                and tostring(roleLabel)
                or Exchange.FormatRoleLabel(id)
            return id, label
        end
    end
    local rawRole = actor.occupation
        or (type(actor.identity) == "table" and actor.identity.occupation)
        or actor.role
        or actor.providerRole
        or (type(actor.extensions) == "table" and type(actor.extensions["DT.trader"]) == "table" and actor.extensions["DT.trader"].role)
        or nil
    if type(rawRole) == "table" then
        local id = rawRole.roleID or rawRole.id
        local label = rawRole.roleLabel or rawRole.label
        if id and tostring(id) ~= "" then
            id = string.lower(tostring(id))
            return id, (label and tostring(label) ~= "") and tostring(label) or Exchange.FormatRoleLabel(id)
        end
        return nil, nil
    end
    if type(rawRole) == "string" and rawRole ~= "" then
        local id = string.lower(rawRole)
        return id, Exchange.FormatRoleLabel(id)
    end
    local swAff = resolveSurvivorWorldAffiliation(actor.actorId or actor.id)
    if swAff and swAff.roleID and swAff.roleID ~= "" then
        return swAff.roleID, Exchange.FormatRoleLabel(swAff.roleID)
    end
    return nil, nil
end

local function projectForPlayer(actor, playerKey)
    local actorID = tostring(actor.actorId or actor.id or "")
    local state = type(actor.knowledge) == "table" and actor.knowledge or nil
    local playerRec = state and type(state.byPlayer) == "table"
        and state.byPlayer[playerKey] or nil
    local facts = playerRec and type(playerRec.facts) == "table"
        and playerRec.facts or {}
    local nameFact = facts["identity.name"]
    local nickFact = facts["identity.nickname"]
    local fullFact = facts["identity.full_name"]
    local factionFact = facts["faction.identity"]
    local roleFact = facts["role.identity"]
    local nameKnown = (nameFact ~= nil) or (nickFact ~= nil) or (fullFact ~= nil)
    local knownName = (fullFact and tostring(fullFact.value))
        or (nameFact and tostring(nameFact.value))
        or (nickFact and tostring(nickFact.value))
        or nil
    local knownNickname = nickFact and tostring(nickFact.value) or nil
    local knownSurname = nil
    if fullFact and type(fullFact.value) == "string" then
        local _, sur = ActorNames.Split(fullFact.value)
        knownSurname = sur
    end
    local factionVal = factionFact and factionFact.value or nil
    local factionName = type(factionVal) == "table" and factionVal.factionName
        or (type(factionVal) == "string" and factionVal or nil)
    local factionID = type(factionVal) == "table" and factionVal.factionID or nil
    local factionGlyph = type(factionVal) == "table" and factionVal.glyph or nil
    local factionSymbolID = type(factionVal) == "table" and factionVal.symbolID or nil
    local factionArchetypeID = type(factionVal) == "table" and factionVal.archetypeID or nil
    local factionEmblem = nil
    if factionID and factionID ~= "" then
        local swReg = survivorWorldRegistry()
        local factionRec = swReg and type(swReg.GetFaction) == "function"
            and swReg:GetFaction(tostring(factionID)) or nil
        if type(factionRec) == "table" and type(factionRec.emblem) == "table" then
            factionEmblem = factionRec.emblem
        end
    end
    local factionPresentation = nil
    if factionName and factionName ~= "" and factionID and factionID ~= "" then
        local okP, presMod = pcall(require, "PsychopatzCore/Actors/PsychopatzActorFactionPresentation")
        if okP and type(presMod) == "table" and type(presMod.Build) == "function" then
            local okB, built = pcall(presMod.Build, {
                factionID = factionID,
                factionName = factionName,
                factionArchetypeID = factionArchetypeID,
                factionEmblem = factionEmblem,
                presentation = {
                    glyph = factionGlyph,
                    symbolID = factionSymbolID,
                },
            })
            if okB and type(built) == "table" then factionPresentation = built end
        end
    end
    local roleVal = roleFact and roleFact.value or nil
    local knownRoleID = type(roleVal) == "table" and roleVal.roleID
        or (type(roleVal) == "string" and roleVal or nil)
    local knownRoleLabel = type(roleVal) == "table" and roleVal.roleLabel
        or (knownRoleID and Exchange.FormatRoleLabel(knownRoleID) or nil)
    if knownRoleID ~= nil then
        knownRoleID = string.lower(tostring(knownRoleID))
        if knownRoleID == "" then knownRoleID = nil end
    end
    if knownRoleLabel ~= nil and tostring(knownRoleLabel) == "" then
        knownRoleLabel = nil
    end
    local roleKnown = knownRoleID ~= nil
    return {
        actorID = actorID,
        provider = actor.provider or "Core",
        state = nameKnown and "known" or "unknown",
        nameKnown = nameKnown,
        knownName = knownName,
        nicknameKnown = knownNickname ~= nil,
        knownNickname = knownNickname,
        surnameKnown = knownSurname ~= nil,
        knownSurname = knownSurname,
        factionKnown = factionName ~= nil and factionName ~= "",
        factionID = factionID,
        factionName = factionName,
        factionPresentation = factionPresentation,
        roleKnown = roleKnown,
        knownRoleID = knownRoleID,
        knownRoleLabel = knownRoleLabel,
        revision = playerRec and tonumber(playerRec.revision) or 0,
    }
end

local function ensureKnowledgeState(actor)
    if type(actor.knowledge) ~= "table"
        or type(actor.knowledge.byPlayer) ~= "table"
    then
        actor.knowledge = Knowledge.NewState()
    end
    return actor.knowledge
end

local function nowHour()
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            return tonumber(gt:getWorldAgeHours()) or 0
        end
    end
    return 0
end

local function recordFact(actor, playerKey, factID, value, sourceType, reqID, sourceEntityKey)
    local state = ensureKnowledgeState(actor)
    local evidence = {
        id = tostring(reqID or factID) .. ":" .. tostring(factID),
        sourceType = sourceType or "conversation",
    }
    if sourceEntityKey ~= nil and tostring(sourceEntityKey) ~= "" then
        evidence.sourceEntityKey = tostring(sourceEntityKey)
    end
    local updated, err = Knowledge.Record(state, {
        playerKey = playerKey,
        factID = factID,
        status = "confirmed",
        value = value,
        confidence = 1.0,
        discoveredAt = nowHour(),
        evidence = evidence,
    }, "server")
    if updated then
        actor.knowledge = updated
        return true
    end
    return false, err
end

function Server.RegisterAuthorityHook(providerID, hooks)
    providerID = tostring(providerID or "")
    if providerID == "" or type(hooks) ~= "table" then return false end
    Server.AuthorityHooks[providerID] = hooks
    return true
end

function Server.HandleKnowledgeRequest(player, args)
    args = type(args) == "table" and args or {}
    local playerKey = playerKeyFor(player)
    local actorID = tostring(args.actorID or "")
    if actorID ~= "" then
        local actor = resolveActor(actorID)
        if not actor then return false, "actor_not_found" end
        local snapshot = projectForPlayer(actor, playerKey)
        sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
            actorID = actorID,
            knowledge = snapshot,
        })
        return true, snapshot
    end
    return false, "actor_required"
end

function Server.HandleIdentityClaim(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    local actor, registry = resolveActor(actorID)
    if not actor then
        local result = {
            actorID = actorID,
            requestID = args.requestID,
            accepted = false,
            reason = "actor_not_found",
        }
        sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
        return false, "actor_not_found"
    end
    local playerKey = playerKeyFor(player)
    local kind = tostring(args.kind or Exchange.EVENT_CLAIM)
    local providerID = tostring(args.provider or actor.provider or "Core")
    local hook = Server.AuthorityHooks[providerID]
    local reqID = tostring(args.requestID or ("claim:" .. actorID .. ":" .. tostring(nowHour())))

    if kind == Exchange.EVENT_EVASION then
        local result = {
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            requestID = reqID,
            kind = kind,
            accepted = true,
            truthful = false,
            disclosed = false,
            responseText = "Fair enough. Then I'll keep mine to myself too.",
        }
        if hook and type(hook.onIdentityClaim) == "function" then
            pcall(hook.onIdentityClaim, player, actor, result)
        end
        sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
        return true, result
    end

    local canonicalPlayerName = Exchange.ResolvePlayerName(player)
    local truthful, verifiedName, verifyErr = Exchange.VerifyClaim(
        args.claimedName, canonicalPlayerName, args.claimMode
    )
    if verifyErr == "identity_claim_missing" or verifyErr == "identity_alias_conflict" then
        local result = {
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            requestID = reqID,
            kind = kind,
            accepted = false,
            reason = verifyErr,
            responseText = "I couldn't verify your name just now. Could you tell me again?",
        }
        sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
        return false, verifyErr
    end

    if truthful ~= true then
        -- Lie detected: never persist the fake alias and do not reveal NPC name.
        local result = {
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            requestID = reqID,
            kind = kind,
            accepted = true,
            truthful = false,
            disclosed = false,
            trustLabel = Exchange.TRUST_UNTRUSTWORTHY,
            responseText = "That isn't your exact name. Don't lie to me.",
        }
        if hook and type(hook.onIdentityClaim) == "function" then
            pcall(hook.onIdentityClaim, player, actor, result)
        end
        sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
        return true, result
    end

    local familiarity = actorFamiliarity(actor, playerKey)
    local parts = actorParts(actor)
    local disclosedName, level = Exchange.ResolveInitialDisclosedName(parts, familiarity)
    if disclosedName == "" then disclosedName = tostring(actor.displayName or actor.name or "the trader") end

    recordFact(actor, playerKey, "identity.name", disclosedName, "identity_exchange", reqID)
    if level == "nickname" then
        recordFact(actor, playerKey, "identity.nickname", disclosedName, "identity_exchange", reqID)
    elseif level == "full_name" then
        recordFact(actor, playerKey, "identity.full_name", parts.fullName or disclosedName, "identity_exchange", reqID)
        if parts.nickname and parts.nickname ~= "" then
            recordFact(actor, playerKey, "identity.nickname", parts.nickname, "identity_exchange", reqID)
        end
    end
    persistActor(actor, registry)

    local snapshot = projectForPlayer(actor, playerKey)
    local playerFirst = Exchange.FirstName(verifiedName)
    local reply = playerFirst ~= ""
        and ("Okay " .. playerFirst .. ", nice to meet you. I'm " .. disclosedName .. ".")
        or ("I'm " .. disclosedName .. ".")
    local result = {
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        requestID = reqID,
        kind = kind,
        accepted = true,
        truthful = true,
        disclosed = true,
        disclosedName = disclosedName,
        identityLevel = level,
        responseText = reply,
        knowledge = snapshot,
    }
    if hook and type(hook.onIdentityClaim) == "function" then
        pcall(hook.onIdentityClaim, player, actor, result)
    end
    sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        knowledge = snapshot,
    })
    sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
    return true, result
end

function Server.HandleDiscloseTopic(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    local topicID = tostring(args.topicID or "")
    local actor, registry = resolveActor(actorID)
    if not actor or topicID == "" then
        return false, "invalid_disclosure_request"
    end
    local playerKey = playerKeyFor(player)
    local familiarity = actorFamiliarity(actor, playerKey)
    local parts = actorParts(actor)
    local reqID = tostring(args.requestID or ("disc:" .. actorID .. ":" .. topicID))
    local reply = nil
    local accepted = false
    local reason = nil

    if topicID == "identity_nickname" then
        if parts.nickname and parts.nickname ~= "" then
            recordFact(actor, playerKey, "identity.nickname", parts.nickname, "conversation", reqID)
            accepted = true
            reply = "Most people call me " .. parts.nickname .. "."
        else
            accepted = true
            reply = "I don't really use a nickname."
        end
    elseif topicID == "identity_full_name" or topicID == "identity_surname" then
        local minFam = Exchange.FAMILIARITY_THRESHOLDS.identity_surname or 20
        if familiarity < minFam then
            reason = "insufficient_familiarity"
            reply = "Let's stick to first names until we know each other a bit better."
        elseif parts.fullName and parts.fullName ~= "" then
            recordFact(actor, playerKey, "identity.full_name", parts.fullName, "conversation", reqID)
            accepted = true
            reply = parts.surname and parts.surname ~= ""
                and ("My surname is " .. parts.surname .. ".")
                or ("My full name is " .. parts.fullName .. ".")
        else
            reason = "not_available"
            reply = "I don't have much more to add to my name."
        end
    elseif topicID == "faction" then
        local minFam = tonumber(Exchange.FAMILIARITY_THRESHOLDS.faction) or 0
        if familiarity < minFam then
            reason = "insufficient_familiarity"
            reply = "We haven't known each other long enough for me to get into who I'm with."
        else
            local fname = actor.factionName
                or (actor.affiliation and actor.affiliation.factionName)
                or (actor.social and actor.social.factionName)
            local fid = actor.factionID
                or (actor.affiliation and actor.affiliation.factionID)
                or (actor.social and actor.social.factionID)
            local fArch = nil
            local fPres = nil
            if (not fname or tostring(fname) == "") then
                local swAff = resolveSurvivorWorldAffiliation(actor.actorId or actor.id)
                if swAff then
                    fid = fid or swAff.factionID
                    fname = swAff.factionName
                    fArch = swAff.factionArchetypeID
                    fPres = swAff.factionPresentation
                end
            end
            if (not fname or tostring(fname) == "") and fid and tostring(fid) ~= "" then
                local swReg = survivorWorldRegistry()
                local factionRec = swReg and type(swReg.GetFaction) == "function"
                    and swReg:GetFaction(tostring(fid)) or nil
                if type(factionRec) == "table" and factionRec.name and tostring(factionRec.name) ~= "" then
                    fname = tostring(factionRec.name)
                    fArch = fArch or factionRec.archetypeID
                end
            end
            if fname and tostring(fname) ~= "" then
                local factValue = {
                    factionID = tostring(fid or ""),
                    factionName = tostring(fname),
                }
                if fArch then factValue.archetypeID = tostring(fArch) end
                if type(fPres) == "table" then
                    if fPres.glyph then factValue.glyph = tostring(fPres.glyph) end
                    if fPres.symbolID then factValue.symbolID = tostring(fPres.symbolID) end
                end
                recordFact(actor, playerKey, "faction.identity", factValue, "conversation", reqID)
                accepted = true
                reply = "I'm with " .. tostring(fname) .. "."
            else
                accepted = true
                reply = "I don't belong to any group I can name."
            end
        end
    elseif topicID == "occupation" or topicID == "role" then
        local minFam = tonumber(Exchange.FAMILIARITY_THRESHOLDS.occupation) or 0
        if familiarity < minFam then
            reason = "insufficient_familiarity"
            reply = "That's my business, not yours."
        else
            local roleID, roleLabel = resolveActorRole(actor, args.provider or actor.provider)
            if roleID and roleID ~= "" then
                recordFact(actor, playerKey, "role.identity", {
                    roleID = tostring(roleID),
                    roleLabel = tostring(roleLabel or Exchange.FormatRoleLabel(roleID)),
                }, "conversation", reqID)
                accepted = true
                if roleID == "guard" or roleID == "caravan_guard" then
                    reply = "I'm a guard. I keep watch so nobody gets cute."
                elseif roleID == "merchant" or roleID == "trader" or roleID == "merchant_trader" then
                    reply = "I'm the merchant - I handle the buying and selling."
                else
                    reply = "I'm a " .. string.lower(tostring(roleLabel or roleID)) .. "."
                end
            else
                accepted = true
                reply = "Just getting by out here, same as everyone else."
            end
        end
    else
        reason = "unsupported_topic"
    end

    if accepted then persistActor(actor, registry) end
    local snapshot = projectForPlayer(actor, playerKey)
    local result = {
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        requestID = reqID,
        topicID = topicID,
        accepted = accepted,
        reason = reason,
        responseText = reply,
        suppressReply = args.suppressReply == true,
        knowledge = snapshot,
    }
    local providerID = tostring(args.provider or actor.provider or "Core")
    local hook = Server.AuthorityHooks[providerID]
    if hook and type(hook.onDiscloseTopic) == "function" then
        pcall(hook.onDiscloseTopic, player, actor, result)
    end
    if accepted then
        sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            knowledge = snapshot,
        })
    end
    sendToPlayer(player, Server.COMMAND_DISCLOSE_RESULT, result)
    return accepted, result
end

-- Records facts about a subject actor introduced or vouched for by another
-- actor (e.g., guard introducing merchant, merchant introducing guard, or
-- friends/refugees introducing each other in ProjectHoomans).
function Server.RecordThirdPartyFacts(player, subjectActorID, facts, sourceActorID, options)
    subjectActorID = tostring(subjectActorID or "")
    if subjectActorID == "" or type(facts) ~= "table" then
        return false, "invalid_referral"
    end
    options = type(options) == "table" and options or {}
    local actor, registry = resolveActor(subjectActorID)
    if not actor then
        actor = {
            actorId = subjectActorID,
            id = subjectActorID,
            provider = tostring(options.provider or "Core"),
        }
        Server.FallbackActors[subjectActorID] = actor
    end
    local playerKey = playerKeyFor(player)
    local srcKey = (sourceActorID and tostring(sourceActorID) ~= "")
        and tostring(sourceActorID) or nil
    local reqID = tostring(options.requestID or ("ref:" .. subjectActorID .. ":" .. tostring(nowHour())))
    local sourceType = tostring(options.sourceType or "referral")
    local changed = false
    for factID, value in pairs(facts) do
        if type(factID) == "string" and factID ~= "" and value ~= nil then
            local ok = recordFact(actor, playerKey, factID, value, sourceType, reqID, srcKey)
            if ok then changed = true end
        end
    end
    if not changed then return false, "no_facts_recorded" end
    persistActor(actor, registry)
    local snapshot = projectForPlayer(actor, playerKey)
    sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
        actorID = subjectActorID,
        sourceActorID = options.subjectSourceActorID or subjectActorID,
        knowledge = snapshot,
    })
    return true, snapshot
end

function Server.HandleReferral(player, args)
    args = type(args) == "table" and args or {}
    local subjectActorID = tostring(args.subjectActorID or "")
    local sourceActorID = args.sourceActorID and tostring(args.sourceActorID) or nil
    local facts = type(args.facts) == "table" and args.facts or nil
    if subjectActorID == "" or not facts then
        return false, "invalid_referral"
    end
    return Server.RecordThirdPartyFacts(player, subjectActorID, facts, sourceActorID, {
        provider = args.provider,
        requestID = args.requestID,
        sourceType = args.sourceType or "referral",
        subjectSourceActorID = args.subjectSourceActorID,
    })
end

-- Mirrors authoritative disclosures from provider mods (e.g. ProjectHoomans)
-- back into the unified Core actor knowledge store and pushes a fresh Core
-- snapshot so DynamicTrading and all other consumers stay in sync.
function Server.SyncDisclosedFacts(player, actorID, snapshot, options)
    actorID = tostring(actorID or "")
    if actorID == "" or type(snapshot) ~= "table" then return false end
    options = type(options) == "table" and options or {}
    local actor, registry = resolveActor(actorID)
    if not actor then
        actor = {
            actorId = actorID,
            id = actorID,
            provider = tostring(options.provider or "Core"),
        }
        Server.FallbackActors[actorID] = actor
    end
    local playerKey = playerKeyFor(player)
    local reqID = tostring(options.requestID or ("sync:" .. actorID))
    local identity = type(snapshot.identity) == "table" and snapshot.identity or {}
    local changed = false
    if type(identity.displayName) == "string" and identity.displayName ~= "" then
        recordFact(actor, playerKey, "identity.name", identity.displayName, "provider_sync", reqID)
        if string.find(identity.displayName, "%s") then
            recordFact(actor, playerKey, "identity.full_name", identity.displayName, "provider_sync", reqID)
        end
        changed = true
    end
    if type(identity.nickname) == "string" and identity.nickname ~= "" then
        recordFact(actor, playerKey, "identity.nickname", identity.nickname, "provider_sync", reqID)
        changed = true
    end
    if type(identity.forename) == "string" and identity.forename ~= ""
        and type(identity.surname) == "string" and identity.surname ~= ""
    then
        recordFact(
            actor,
            playerKey,
            "identity.full_name",
            identity.forename .. " " .. identity.surname,
            "provider_sync",
            reqID
        )
        changed = true
    end
    if type(identity.factionName) == "string" and identity.factionName ~= "" then
        recordFact(actor, playerKey, "faction.identity", {
            factionID = tostring(identity.factionID or ""),
            factionName = identity.factionName,
        }, "provider_sync", reqID)
        changed = true
    end
    local syncRole = identity.occupation or identity.role or snapshot.role
    if type(syncRole) == "table" and syncRole.roleID and tostring(syncRole.roleID) ~= "" then
        local rID = string.lower(tostring(syncRole.roleID))
        local rLabel = (syncRole.roleLabel and tostring(syncRole.roleLabel) ~= "")
            and tostring(syncRole.roleLabel)
            or Exchange.FormatRoleLabel(rID)
        recordFact(actor, playerKey, "role.identity", {
            roleID = rID,
            roleLabel = rLabel,
        }, "provider_sync", reqID)
        changed = true
    elseif type(syncRole) == "string" and syncRole ~= "" then
        local rID = string.lower(syncRole)
        recordFact(actor, playerKey, "role.identity", {
            roleID = rID,
            roleLabel = Exchange.FormatRoleLabel(rID),
        }, "provider_sync", reqID)
        changed = true
    end
    if not changed then return false end
    persistActor(actor, registry)
    local coreSnapshot = projectForPlayer(actor, playerKey)
    sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
        actorID = actorID,
        sourceActorID = options.sourceActorID or actorID,
        knowledge = coreSnapshot,
    })
    return true, coreSnapshot
end

local function onClientCommand(module, command, player, args)
    if module ~= commandModule() then return end
    if command == Server.COMMAND_REQUEST then
        Server.HandleKnowledgeRequest(player, args)
    elseif command == Server.COMMAND_IDENTITY_CLAIM then
        Server.HandleIdentityClaim(player, args)
    elseif command == Server.COMMAND_DISCLOSE then
        Server.HandleDiscloseTopic(player, args)
    elseif command == Server.COMMAND_REFERRAL then
        Server.HandleReferral(player, args)
    end
end

if Events and Events.OnClientCommand and Events.OnClientCommand.Add
    and not Server._clientCommandHook
then
    Server._clientCommandHook = true
    Events.OnClientCommand.Add(onClientCommand)
end

return Server
