-- Third-party referral facts and provider disclosure sync for PsychopatzActorKnowledgeServer.
local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"

return function(Server, Internal)
    local sendToPlayer = Internal.sendToPlayer
    local playerKeyFor = Internal.playerKeyFor
    local resolveActor = Internal.resolveActor
    local persistActor = Internal.persistActor
    local actorParts = Internal.actorParts
    local nowHour = Internal.nowHour
    local recordFact = Internal.recordFact

    function Server.RecordThirdPartyFacts(player, subjectActorID, facts, sourceActorID, options)
        subjectActorID = tostring(subjectActorID or "")
        if subjectActorID == "" or type(facts) ~= "table" then return false, "invalid_referral" end
        options = type(options) == "table" and options or {}
        local actor, registry = resolveActor(subjectActorID)
        if not actor then
            actor = {
                actorId = subjectActorID, id = subjectActorID,
                provider = tostring(options.provider or "Core"),
            }
            Server.FallbackActors[subjectActorID] = actor
        end
        local playerKey = playerKeyFor(player)
        local srcKey = (sourceActorID and tostring(sourceActorID) ~= "") and tostring(sourceActorID) or nil
        local reqID = tostring(options.requestID or ("ref:" .. subjectActorID .. ":" .. tostring(nowHour())))
        local sourceType = tostring(options.sourceType or "referral")
        local changed = false
        for factID, rawVal in pairs(facts) do
            if type(factID) == "string" and factID ~= "" and rawVal ~= nil then
                local value = rawVal
                local factOpts = nil
                if type(rawVal) == "table" and rawVal.value ~= nil and type(rawVal.status) == "string" then
                    value = rawVal.value
                    factOpts = {
                        status = rawVal.status,
                        confidence = tonumber(rawVal.confidence),
                    }
                end
                if recordFact(actor, playerKey, factID, value, sourceType, reqID, srcKey, factOpts) then
                    changed = true
                end
            end
        end
        if not changed then return false, "no_facts_recorded" end
        persistActor(actor, registry)
        local snapshot = Internal.projectForPlayer(actor, playerKey)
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
        if subjectActorID == "" or not facts then return false, "invalid_referral" end
        if args.revealNameFromAuthority == true
            and (type(facts["identity.name"]) ~= "string" or facts["identity.name"] == "")
        then
            local subject = resolveActor(subjectActorID)
            if subject then
                local parts = actorParts(subject)
                local first = parts.forename or (parts.fullName and Exchange.FirstName(parts.fullName)) or ""
                if first ~= "" then facts["identity.name"] = first end
            end
        end
        return Server.RecordThirdPartyFacts(player, subjectActorID, facts, sourceActorID, {
            provider = args.provider, requestID = args.requestID,
            sourceType = args.sourceType or "referral",
            subjectSourceActorID = args.subjectSourceActorID,
        })
    end

    function Server.SyncDisclosedFacts(player, actorID, snapshot, options)
        actorID = tostring(actorID or "")
        if actorID == "" or type(snapshot) ~= "table" then return false end
        options = type(options) == "table" and options or {}
        local actor, registry = resolveActor(actorID)
        if not actor then
            actor = {
                actorId = actorID, id = actorID,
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
            recordFact(actor, playerKey, "identity.full_name",
                identity.forename .. " " .. identity.surname, "provider_sync", reqID)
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
                and tostring(syncRole.roleLabel) or Exchange.FormatRoleLabel(rID)
            recordFact(actor, playerKey, "role.identity", { roleID = rID, roleLabel = rLabel }, "provider_sync", reqID)
            changed = true
        elseif type(syncRole) == "string" and syncRole ~= "" then
            local rID = string.lower(syncRole)
            recordFact(actor, playerKey, "role.identity", { roleID = rID, roleLabel = Exchange.FormatRoleLabel(rID) }, "provider_sync", reqID)
            changed = true
        end
        if not changed then return false end
        persistActor(actor, registry)
        local coreSnapshot = Internal.projectForPlayer(actor, playerKey)
        sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
            actorID = actorID, sourceActorID = options.sourceActorID or actorID,
            knowledge = coreSnapshot,
        })
        return true, coreSnapshot
    end
end
