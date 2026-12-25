-- Identity claim handling for PsychopatzActorKnowledgeServer.
local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"
local ActorIntro = require "PsychopatzCore/Actors/PsychopatzActorIntro"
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
    local nowHour = Internal.nowHour
    local recordFact = Internal.recordFact

    function Server.HandleIdentityClaim(player, args)
        args = type(args) == "table" and args or {}
        local actorID = tostring(args.actorID or "")
        local actor, registry = resolveActor(actorID)
        if not actor then
            local result = {
                actorID = actorID, requestID = args.requestID,
                accepted = false, reason = "actor_not_found",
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
            local composed = ActorIntro.Compose({
                actorID = actorID, kind = Exchange.EVENT_EVASION,
                socialStyle = args.socialStyle, trust = tonumber(args.trust) or 0,
                channelMedium = args.channelMedium, signalQuality = args.signalQuality,
                traits = actor.traits,
            })
            local result = {
                actorID = actorID, sourceActorID = args.sourceActorID,
                requestID = reqID, kind = kind, accepted = true,
                truthful = false, disclosed = false, responseText = composed.reply,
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
            local composed = ActorIntro.Compose({
                actorID = actorID, kind = "verify_error",
                socialStyle = args.socialStyle, channelMedium = args.channelMedium,
            })
            local result = {
                actorID = actorID, sourceActorID = args.sourceActorID,
                requestID = reqID, kind = kind, accepted = false,
                reason = verifyErr, responseText = composed.reply,
            }
            sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
            return false, verifyErr
        end

        if truthful ~= true then
            local composed = ActorIntro.Compose({
                actorID = actorID, kind = Exchange.EVENT_CLAIM, truthful = false,
                socialStyle = args.socialStyle, trust = tonumber(args.trust) or 0,
                channelMedium = args.channelMedium,
            })
            local result = {
                actorID = actorID, sourceActorID = args.sourceActorID,
                requestID = reqID, kind = kind, accepted = true,
                truthful = false, disclosed = false,
                trustLabel = Exchange.TRUST_UNTRUSTWORTHY, responseText = composed.reply,
            }
            if hook and type(hook.onIdentityClaim) == "function" then
                pcall(hook.onIdentityClaim, player, actor, result)
            end
            sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
            return true, result
        end

        local rawFamiliarity = actorFamiliarity(actor, playerKey)
        local familiarity = DisclosureTraits.EffectiveFamiliarity(rawFamiliarity, actor.traits)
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

        local playerFirst = Exchange.FirstName(verifiedName)
        local existingNameFact = Knowledge.Get(ensureKnowledgeState(actor), playerKey, "identity.name")
        local roleID, roleLabel = resolveActorRole(actor, args.provider or actor.provider)
        local personalityCtx = Dialogue.ProjectPersonalityContext(
            actor.personality or (actor.profile and actor.profile.personality)
        )
        local swAff = resolveSurvivorWorldAffiliation(actor.actorId or actor.id or actorID)
        local swReg = survivorWorldRegistry()
        local factionRec = (swAff and swAff.factionID and swReg and type(swReg.GetFaction) == "function")
            and swReg:GetFaction(tostring(swAff.factionID)) or nil

        local teammateInfo = nil
        local selfActorID = tostring(actor.actorId or actor.id or actorID)
        if swReg and type(swReg.ListGroups) == "function" then
            local groups = swReg:ListGroups() or {}
            for gi = 1, #groups do
                local members = groups[gi] and groups[gi].memberActorIDs or nil
                if type(members) == "table" then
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
        local composed = ActorIntro.Compose({
            actorID = selfActorID, kind = kind, truthful = true,
            playerFirst = playerFirst, disclosedName = disclosedName, nickname = parts.nickname,
            roleID = roleID, roleLabel = roleLabel,
            factionID = swAff and swAff.factionID or nil,
            factionName = swAff and swAff.factionName or nil,
            shortName = factionRec and factionRec.shortName or nil,
            archetypeID = (swAff and swAff.factionArchetypeID) or (factionRec and factionRec.archetypeID) or nil,
            teammate = teammateInfo, traits = actor.traits, familiarity = rawFamiliarity,
            trust = tonumber(args.trust) or 0, approval = tonumber(args.approval) or 0,
            socialStyle = args.socialStyle or personalityCtx.socialStyle,
            personalitySociability = personalityCtx.personalitySociability,
            personalityLoyalty = personalityCtx.personalityLoyalty,
            personalityAggression = personalityCtx.personalityAggression,
            channelMedium = args.channelMedium, signalQuality = args.signalQuality,
            foggy = envFlags.foggy, raining = envFlags.raining, cold = envFlags.cold,
            isNightOrDusk = envFlags.isNightOrDusk, injured = envFlags.injured, tired = envFlags.tired,
            alreadyDisclosed = (args.alreadyDisclosed == true) and (existingNameFact ~= nil),
            askCount = tonumber(args.askCount) or 1, turnIndex = tonumber(args.turnIndex) or 0,
        })

        if composed and type(composed.disclosedFacts) == "table" then
            if composed.disclosedFacts["identity.nickname"] and parts.nickname and parts.nickname ~= "" then
                recordFact(actor, playerKey, "identity.nickname", parts.nickname, "identity_exchange", reqID .. ":nick")
            end
            if composed.disclosedFacts["role.identity"] and roleID and roleID ~= "" then
                recordFact(actor, playerKey, "role.identity", {
                    roleID = tostring(roleID),
                    roleLabel = tostring(roleLabel or Exchange.FormatRoleLabel(roleID)),
                }, "identity_exchange", reqID .. ":role")
            end
            if composed.disclosedFacts["faction.identity"] and swAff and swAff.factionName and swAff.factionName ~= "" then
                recordFact(actor, playerKey, "faction.identity", {
                    factionID = tostring(swAff.factionID or ""),
                    factionName = tostring(swAff.factionName),
                    archetypeID = swAff.factionArchetypeID and tostring(swAff.factionArchetypeID) or nil,
                }, "identity_exchange", reqID .. ":faction")
            end
        end
        if composed and composed.teammateRef and composed.teammateRef.actorID then
            local refFacts = { ["identity.name"] = composed.teammateRef.name }
            if composed.teammateRef.roleID and composed.teammateRef.roleID ~= "" then
                refFacts["role.identity"] = {
                    roleID = tostring(composed.teammateRef.roleID),
                    roleLabel = tostring(composed.teammateRef.roleLabel or Exchange.FormatRoleLabel(composed.teammateRef.roleID)),
                }
            end
            Server.RecordThirdPartyFacts(player, composed.teammateRef.actorID, refFacts, selfActorID, {
                provider = args.provider or actor.provider,
                requestID = reqID .. ":tm", sourceType = "referral",
            })
        end
        persistActor(actor, registry)

        local snapshot = Internal.projectForPlayer(actor, playerKey)
        local reply = (composed and type(composed.reply) == "string" and composed.reply ~= "")
            and composed.reply
            or (playerFirst ~= ""
                and ("Okay " .. playerFirst .. ", nice to meet you. I'm " .. disclosedName .. ".")
                or ("I'm " .. disclosedName .. "."))
        local result = {
            actorID = actorID, sourceActorID = args.sourceActorID,
            requestID = reqID, kind = kind, accepted = true,
            truthful = true, disclosed = true, disclosedName = disclosedName,
            identityLevel = level, responseText = reply, knowledge = snapshot,
        }
        if hook and type(hook.onIdentityClaim) == "function" then
            pcall(hook.onIdentityClaim, player, actor, result)
        end
        sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
            actorID = actorID, sourceActorID = args.sourceActorID, knowledge = snapshot,
        })
        sendToPlayer(player, Server.COMMAND_IDENTITY_RESULT, result)
        return true, result
    end
end
