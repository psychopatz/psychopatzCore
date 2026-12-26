-- Actor lookup, persistence, player key, affiliation, role, and fact helpers for ActorKnowledgeServer.
local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"
local ActorNames = require "PsychopatzCore/Actors/PsychopatzActorNames"

return function(Server, Internal)
    local FALLBACK_MODDATA_KEY = "PsychopatzCore.ActorKnowledgeFallback"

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
        if type(player) == "table" and type(player.characterUUID) == "string" and player.characterUUID ~= "" then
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
            if Server.FallbackActors[id] == nil then Server.FallbackActors[id] = rec end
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
        return (actors and actors.DefaultRegistry) or nil
    end

    local function resolveActor(actorID)
        actorID = tostring(actorID or "")
        if actorID == "" then return nil, nil end
        local registry = resolveRegistry()
        if registry then
            local actor = nil
            if type(registry.Peek) == "function" then actor = registry:Peek(actorID)
            elseif type(registry.Get) == "function" then actor = registry:Get(actorID) end
            if not actor and type(registry.Resolve) == "function" then
                local resolved = registry:Resolve(actorID)
                local resolvedID = type(resolved) == "table" and (resolved.canonicalActorId or resolved.actorId or resolved.id)
                    or (type(resolved) == "string" and resolved or nil)
                if resolvedID and resolvedID ~= "" then
                    if type(registry.Peek) == "function" then actor = registry:Peek(resolvedID)
                    elseif type(registry.Get) == "function" then actor = registry:Get(resolvedID) end
                elseif type(resolved) == "table" and (resolved.actorId or resolved.id) then
                    actor = resolved
                end
            end
            if type(actor) == "table" then return actor, registry end
        end
        syncFallbackStore()
        local fallback = Server.FallbackActors[actorID]
        if type(fallback) == "table" then return fallback, nil end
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
            if persisted ~= Server.FallbackActors then persisted[id] = actor end
        end
    end

    local function liveEnvFlags(args)
        local envSvc = PsychopatzCore and PsychopatzCore.Environment or nil
        local snap = (envSvc and type(envSvc.Get) == "function") and envSvc.Get(false) or nil
        local function pickFlag(key, snapVal)
            if args[key] ~= nil then return args[key] == true end
            return snapVal == true
        end
        local temp = snap and tonumber(snap.temperatureC) or nil
        local timeBand = snap and tostring(snap.timeBand or "") or ""
        return {
            foggy = pickFlag("foggy", snap and snap.isFoggy),
            raining = pickFlag("raining", snap and (snap.isRaining or snap.isStorm)),
            cold = pickFlag("cold", temp ~= nil and temp <= 4),
            isNightOrDusk = pickFlag("isNightOrDusk", snap and (snap.isNight or timeBand == "dusk" or timeBand == "night")),
            injured = args.injured == true,
            tired = args.tired == true,
        }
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
        local ok, sw = pcall(require, "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld")
        if ok and type(sw) == "table" and type(sw.GetRuntimeRegistry) == "function" then
            local okR, reg = pcall(sw.GetRuntimeRegistry)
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
                                factionID = faction.id, factionName = faction.name,
                                factionArchetypeID = faction.archetypeID,
                                factionBanner = faction.banner,
                                presentation = faction.presentation or faction.banner,
                            })
                            if okB and type(built) == "table" then presentation = built end
                        end
                    end
                    return {
                        groupID = group.id, groupType = group.groupType, isLeader = isLeader,
                        roleID = roleID, factionID = faction and faction.id or group.factionID,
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
                return id, (roleLabel and tostring(roleLabel) ~= "") and tostring(roleLabel) or Exchange.FormatRoleLabel(id)
            end
        end
        local rawRole = actor.occupation
            or (type(actor.identity) == "table" and actor.identity.occupation)
            or actor.role or actor.providerRole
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

    local function ensureKnowledgeState(actor)
        if type(actor.knowledge) ~= "table" or type(actor.knowledge.byPlayer) ~= "table" then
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

    local function recordFact(actor, playerKey, factID, value, sourceType, reqID, sourceEntityKey, opts)
        local state = ensureKnowledgeState(actor)
        opts = type(opts) == "table" and opts or nil
        local status = (opts and type(opts.status) == "string" and opts.status ~= "")
            and opts.status or "confirmed"
        local confidence = (opts and tonumber(opts.confidence) ~= nil)
            and tonumber(opts.confidence)
            or (status == "suspected" and 0.65 or (status == "known" and 0.9 or 1.0))
        local evidence = {
            id = tostring(reqID or factID) .. ":" .. tostring(factID),
            sourceType = sourceType or "conversation",
            reliability = status == "suspected" and 0.65 or 1.0,
        }
        if sourceEntityKey ~= nil and tostring(sourceEntityKey) ~= "" then
            evidence.sourceEntityKey = tostring(sourceEntityKey)
        end
        local updated, err = Knowledge.Record(state, {
            playerKey = playerKey, factID = factID, status = status,
            value = value, confidence = confidence, discoveredAt = nowHour(), evidence = evidence,
        }, "server")
        if updated then actor.knowledge = updated; return true end
        return false, err
    end

    Internal.commandModule = commandModule
    Internal.sendToPlayer = sendToPlayer
    Internal.playerKeyFor = playerKeyFor
    Internal.resolveRegistry = resolveRegistry
    Internal.resolveActor = resolveActor
    Internal.persistActor = persistActor
    Internal.liveEnvFlags = liveEnvFlags
    Internal.actorFamiliarity = actorFamiliarity
    Internal.actorParts = actorParts
    Internal.survivorWorldRegistry = survivorWorldRegistry
    Internal.resolveSurvivorWorldAffiliation = resolveSurvivorWorldAffiliation
    Internal.resolveActorRole = resolveActorRole
    Internal.ensureKnowledgeState = ensureKnowledgeState
    Internal.nowHour = nowHour
    Internal.recordFact = recordFact
end
