-- Topic disclosure handling for PsychopatzActorKnowledgeServer.
local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"
local FactionIntro = require "PsychopatzCore/Actors/PsychopatzFactionIntro"
local DisclosureTraits = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

return function(Server, Internal)
    local sendToPlayer = Internal.sendToPlayer
    local playerKeyFor = Internal.playerKeyFor
    local resolveActor = Internal.resolveActor
    local persistActor = Internal.persistActor
    local liveEnvFlags = Internal.liveEnvFlags
    local actorFamiliarity = Internal.actorFamiliarity
    local actorParts = Internal.actorParts
    local survivorWorldRegistry = Internal.survivorWorldRegistry
    local resolveSurvivorWorldAffiliation = Internal.resolveSurvivorWorldAffiliation
    local resolveActorRole = Internal.resolveActorRole
    local ensureKnowledgeState = Internal.ensureKnowledgeState
    local recordFact = Internal.recordFact

    function Server.HandleDiscloseTopic(player, args)
        args = type(args) == "table" and args or {}
        local actorID = tostring(args.actorID or "")
        local topicID = tostring(args.topicID or "")
        local actor, registry = resolveActor(actorID)
        if not actor or topicID == "" then return false, "invalid_disclosure_request" end
        local playerKey = playerKeyFor(player)
        local familiarity = actorFamiliarity(actor, playerKey)
        local parts = actorParts(actor)
        local reqID = tostring(args.requestID or ("disc:" .. actorID .. ":" .. topicID))
        local reply = nil
        local accepted = false
        local reason = nil

        if topicID == "identity_nickname" then
            accepted = true
            if parts.nickname and parts.nickname ~= "" then
                recordFact(actor, playerKey, "identity.nickname", parts.nickname, "conversation", reqID)
                reply = "Most people call me " .. parts.nickname .. "."
            else
                reply = "I don't really use a nickname."
            end
        elseif topicID == "identity_full_name" or topicID == "identity_surname" then
            local minFam = tonumber(Exchange.FAMILIARITY_THRESHOLDS.identity_surname) or 20
            local effectiveFam = DisclosureTraits.EffectiveFamiliarity(familiarity, actor.traits)
            if effectiveFam < minFam then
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
            local fname = actor.factionName
                or (actor.affiliation and actor.affiliation.factionName)
                or (actor.social and actor.social.factionName)
            local fid = actor.factionID
                or (actor.affiliation and actor.affiliation.factionID)
                or (actor.social and actor.social.factionID)
            local fArch, fPres, factionRec, homeCommunity = nil, nil, nil, nil
            local swReg = survivorWorldRegistry()
            if (not fname or tostring(fname) == "") then
                local swAff = resolveSurvivorWorldAffiliation(actor.actorId or actor.id)
                if swAff then
                    fid = fid or swAff.factionID
                    fname = swAff.factionName
                    fArch = swAff.factionArchetypeID
                    fPres = swAff.factionPresentation
                end
            end
            if swReg and fid and tostring(fid) ~= "" and type(swReg.GetFaction) == "function" then
                factionRec = swReg:GetFaction(tostring(fid))
                if type(factionRec) == "table" then
                    if (not fname or tostring(fname) == "") and factionRec.name and tostring(factionRec.name) ~= "" then
                        fname = tostring(factionRec.name)
                    end
                    fArch = fArch or factionRec.archetypeID
                end
            end
            if swReg and fid and tostring(fid) ~= "" and type(swReg.ListCommunities) == "function" then
                local comms = swReg:ListCommunities() or {}
                for ci = 1, #comms do
                    if comms[ci] and tostring(comms[ci].factionID or "") == tostring(fid) then
                        homeCommunity = comms[ci]; break
                    end
                end
            end

            local roleID, roleLabel = resolveActorRole(actor, args.provider or actor.provider)
            local personalityCtx = Dialogue.ProjectPersonalityContext(
                actor.personality or (actor.profile and actor.profile.personality)
            )
            local existingFacts = Knowledge.Get(ensureKnowledgeState(actor), playerKey, "faction.identity")
            local alreadyDisclosed = existingFacts ~= nil and existingFacts.status == "confirmed"

            local teammateInfo = nil
            local selfActorID = tostring(actor.actorId or actor.id or actorID)
            if swReg and type(swReg.ListGroups) == "function" then
                local groups = swReg:ListGroups() or {}
                for gi = 1, #groups do
                    local members = groups[gi] and type(groups[gi].memberActorIDs) == "table" and groups[gi].memberActorIDs or nil
                    if members then
                        local inGroup = false
                        for mi = 1, #members do
                            if tostring(members[mi]) == selfActorID then inGroup = true; break end
                        end
                        if inGroup then
                            for mi = 1, #members do
                                local mid = tostring(members[mi])
                                if mid ~= "" and mid ~= selfActorID then
                                    local mate = resolveActor(mid)
                                    if mate then
                                        local mp = actorParts(mate)
                                        local mrID, mrLabel = resolveActorRole(mate, args.provider or mate.provider)
                                        local mateFirst = mp.forename or (mp.fullName and Exchange.FirstName(mp.fullName)) or ""
                                        if mateFirst ~= "" then
                                            teammateInfo = {
                                                actorID = mid, firstName = mateFirst,
                                                roleID = mrID, roleLabel = mrLabel,
                                            }
                                            break
                                        end
                                    end
                                end
                            end
                        end
                    end
                    if teammateInfo then break end
                end
            end

            local envFlags = liveEnvFlags(args)
            local effectiveFam = DisclosureTraits.EffectiveFamiliarity(familiarity, actor.traits)
            local introCtx = {
                actorID = selfActorID, factionID = fid and tostring(fid) or nil,
                factionName = fname and tostring(fname) or nil,
                shortName = factionRec and factionRec.shortName or nil,
                leaderSurname = factionRec and factionRec.leaderSurname or nil,
                archetypeID = fArch or (factionRec and factionRec.archetypeID) or nil,
                banner = (factionRec and factionRec.banner) or (type(fPres) == "table" and fPres.banner) or nil,
                homeCommunity = homeCommunity, location = args.location,
                roleID = roleID, roleLabel = roleLabel,
                memberCount = factionRec and type(factionRec.memberActorIDs) == "table" and #factionRec.memberActorIDs or nil,
                traits = actor.traits, familiarity = familiarity,
                trust = tonumber(args.trust) or 0, approval = tonumber(args.approval) or 0,
                socialStyle = args.socialStyle or personalityCtx.socialStyle,
                personalitySociability = personalityCtx.personalitySociability,
                personalityLoyalty = personalityCtx.personalityLoyalty,
                personalityAggression = personalityCtx.personalityAggression,
                channelMedium = args.channelMedium, signalQuality = args.signalQuality,
                foggy = envFlags.foggy, raining = envFlags.raining, cold = envFlags.cold,
                isNightOrDusk = envFlags.isNightOrDusk, injured = envFlags.injured, tired = envFlags.tired,
                alreadyDisclosed = alreadyDisclosed, teammate = teammateInfo,
                turnIndex = tonumber(args.turnIndex) or 0, recentIDs = args.recentClauseIDs,
            }

            if effectiveFam < minFam then
                introCtx.refused = true
                introCtx.reason = "insufficient_familiarity"
                local composed = FactionIntro.Compose(introCtx)
                reason = "insufficient_familiarity"
                reply = composed.reply
            else
                local composed = FactionIntro.Compose(introCtx)
                accepted = true
                reply = composed.reply
                if fname and tostring(fname) ~= "" and composed.disclosedFacts.factionIdentity then
                    local factValue = { factionID = tostring(fid or ""), factionName = tostring(fname) }
                    if fArch then factValue.archetypeID = tostring(fArch) end
                    if type(fPres) == "table" then
                        if fPres.glyph then factValue.glyph = tostring(fPres.glyph) end
                        if fPres.symbolID then factValue.symbolID = tostring(fPres.symbolID) end
                    end
                    if composed.regionDisclosed and composed.regionName then
                        factValue.region = tostring(composed.regionName)
                    end
                    recordFact(actor, playerKey, "faction.identity", factValue, "conversation", reqID)
                end
                if composed.disclosedFacts.roleIdentity and roleID and roleID ~= "" then
                    recordFact(actor, playerKey, "role.identity", {
                        roleID = tostring(roleID),
                        roleLabel = tostring(roleLabel or Exchange.FormatRoleLabel(roleID)),
                    }, "conversation", reqID)
                end
                if composed.regionDisclosed and composed.regionName and fid and tostring(fid) ~= "" then
                    recordFact(actor, playerKey, "faction.region", {
                        factionID = tostring(fid), regionName = tostring(composed.regionName),
                    }, "conversation", reqID)
                end
                if composed.teammateRef and composed.teammateRef.actorID then
                    local refFacts = { ["identity.name"] = composed.teammateRef.name }
                    if composed.teammateRef.roleID and composed.teammateRef.roleID ~= "" then
                        refFacts["role.identity"] = {
                            roleID = composed.teammateRef.roleID,
                            roleLabel = tostring(composed.teammateRef.roleLabel or Exchange.FormatRoleLabel(composed.teammateRef.roleID)),
                        }
                    end
                    if fname and tostring(fname) ~= "" then
                        refFacts["faction.identity"] = {
                            factionID = tostring(fid or ""), factionName = tostring(fname),
                        }
                    end
                    Server.RecordThirdPartyFacts(player, composed.teammateRef.actorID, refFacts, selfActorID, {
                        provider = args.provider or actor.provider,
                        requestID = reqID .. ":tm", sourceType = "referral",
                    })
                end
            end
        elseif topicID == "companion" or topicID == "squad" then
            local selfActorID = tostring(actor.actorId or actor.id or actorID)
            local mateID = args.subjectActorID and tostring(args.subjectActorID) or nil
            local swReg = survivorWorldRegistry()
            if (not mateID or mateID == "") and type(args.roster) == "table" then
                for ri = 1, #args.roster do
                    local cand = tostring(args.roster[ri] or "")
                    if cand ~= "" and cand ~= selfActorID then mateID = cand; break end
                end
            end
            if (not mateID or mateID == "") and swReg and type(swReg.ListGroups) == "function" then
                local groups = swReg:ListGroups() or {}
                for gi = 1, #groups do
                    local members = groups[gi] and groups[gi].memberActorIDs or nil
                    if type(members) == "table" then
                        local foundSelf = false
                        for mi = 1, #members do
                            if tostring(members[mi]) == selfActorID then foundSelf = true; break end
                        end
                        if foundSelf then
                            for mi = 1, #members do
                                local cand = tostring(members[mi] or "")
                                if cand ~= "" and cand ~= selfActorID then mateID = cand; break end
                            end
                        end
                    end
                    if mateID and mateID ~= "" then break end
                end
            end
            accepted = true
            local selfStyle = args.socialStyle
            local trustVal = tonumber(args.trust) or 0
            if mateID and mateID ~= "" then
                local mate = resolveActor(mateID)
                local mp = mate and actorParts(mate) or {}
                local mateFirst = mp.forename or (mp.fullName and Exchange.FirstName(mp.fullName)) or ""
                local mrID, mrLabel = mate and resolveActorRole(mate, args.provider or mate.provider) or "guard", "Guard"
                local style = string.lower(tostring(selfStyle or ""))
                local hostile = style == "hostile" or style == "guarded" or trustVal <= -10
                if not hostile and mateFirst ~= "" then
                    local refFacts = {
                        ["identity.name"] = mateFirst,
                        ["role.identity"] = {
                            roleID = tostring(mrID or "guard"),
                            roleLabel = tostring(mrLabel or Exchange.FormatRoleLabel(mrID or "guard")),
                        },
                    }
                    local swAff = resolveSurvivorWorldAffiliation(selfActorID)
                    if swAff and swAff.factionName and swAff.factionName ~= "" then
                        refFacts["faction.identity"] = {
                            factionID = tostring(swAff.factionID or ""), factionName = tostring(swAff.factionName),
                        }
                    end
                    Server.RecordThirdPartyFacts(player, mateID, refFacts, selfActorID, {
                        provider = args.provider or actor.provider,
                        requestID = reqID .. ":ref", sourceType = "referral",
                    })
                end
                reply = FactionIntro.ComposeCompanion({
                    actorID = selfActorID, hasMate = true, teammateName = mateFirst,
                    teammateRoleID = mrID, teammateRoleLabel = mrLabel,
                    socialStyle = selfStyle, trust = trustVal, turnIndex = tonumber(args.turnIndex) or 0,
                }).reply
            else
                reply = FactionIntro.ComposeCompanion({
                    actorID = selfActorID, hasMate = false, socialStyle = selfStyle,
                    trust = trustVal, turnIndex = tonumber(args.turnIndex) or 0,
                }).reply
            end
        elseif topicID == "occupation" or topicID == "role" then
            local minFam = tonumber(Exchange.FAMILIARITY_THRESHOLDS.occupation) or 0
            if familiarity < minFam then
                reason = "insufficient_familiarity"
                reply = FactionIntro.ComposeRole({
                    actorID = actorID, refused = true,
                    socialStyle = args.socialStyle, trust = tonumber(args.trust) or 0,
                }).reply
            else
                local roleID, roleLabel = resolveActorRole(actor, args.provider or actor.provider)
                accepted = true
                if roleID and roleID ~= "" then
                    recordFact(actor, playerKey, "role.identity", {
                        roleID = tostring(roleID),
                        roleLabel = tostring(roleLabel or Exchange.FormatRoleLabel(roleID)),
                    }, "conversation", reqID)
                end
                reply = FactionIntro.ComposeRole({
                    actorID = actorID, roleID = roleID, roleLabel = roleLabel,
                    socialStyle = args.socialStyle, trust = tonumber(args.trust) or 0,
                    turnIndex = tonumber(args.turnIndex) or 0,
                }).reply
            end
        else
            reason = "unsupported_topic"
        end

        if accepted then persistActor(actor, registry) end
        local snapshot = Internal.projectForPlayer(actor, playerKey)
        local result = {
            actorID = actorID, sourceActorID = args.sourceActorID,
            requestID = reqID, topicID = topicID, accepted = accepted,
            reason = reason, responseText = reply,
            suppressReply = args.suppressReply == true, knowledge = snapshot,
        }
        local providerID = tostring(args.provider or actor.provider or "Core")
        local hook = Server.AuthorityHooks[providerID]
        if hook and type(hook.onDiscloseTopic) == "function" then
            pcall(hook.onDiscloseTopic, player, actor, result)
        end
        if accepted then
            sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
                actorID = actorID, sourceActorID = args.sourceActorID, knowledge = snapshot,
            })
        end
        sendToPlayer(player, Server.COMMAND_DISCLOSE_RESULT, result)
        return accepted, result
    end
end
