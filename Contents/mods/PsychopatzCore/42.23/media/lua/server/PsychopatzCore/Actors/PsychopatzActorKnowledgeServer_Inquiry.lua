-- Server-authoritative third-party social inquiry & warm-introduction vouching
-- attached to PsychopatzActorKnowledgeServer.
-- Kahlua2-safe Lua 5.1.

local SocialInquiry = require "PsychopatzCore/Actors/PsychopatzSocialInquiry"

return function(Server, Internal)
    local sendToPlayer = Internal.sendToPlayer
    local playerKeyFor = Internal.playerKeyFor
    local resolveActor = Internal.resolveActor
    local resolveRegistry = Internal.resolveRegistry
    local persistActor = Internal.persistActor
    local nowHour = Internal.nowHour
    local recordFact = Internal.recordFact

    local function getSocialModule()
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        if type(actors) == "table" and type(actors.Social) == "table" then
            return actors.Social
        end
        local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocial")
        return (ok and type(mod) == "table") and mod or nil
    end

    -- Applies a bounded one-time warm-introduction familiarity bonus on subjectActor
    -- toward playerKey when speakerActor vouches for the player.
    local function applyBoundedVouch(subjectActorID, speakerActorID, playerKey, reqID, registry)
        local subject, reg = resolveActor(subjectActorID)
        if type(subject) ~= "table" then return false end
        local markerFactID = "social.vouched_by." .. tostring(speakerActorID)
        local kState = type(subject.knowledge) == "table" and subject.knowledge or nil
        local pRec = kState and type(kState.byPlayer) == "table" and kState.byPlayer[playerKey] or nil
        local existing = pRec and type(pRec.facts) == "table" and pRec.facts[markerFactID] or nil
        if existing ~= nil then
            return false
        end

        recordFact(subject, playerKey, markerFactID, tostring(speakerActorID), "referral", reqID, speakerActorID, {
            status = "known",
            confidence = 0.9,
        })

        local Social = getSocialModule()
        if Social and type(Social.GetOrCreate) == "function" then
            if type(subject.social) ~= "table" and type(Social.NewState) == "function" then
                subject.social = Social.NewState()
            end
            if type(subject.social) == "table" then
                local rel = Social.GetOrCreate(subject.social, playerKey)
                if type(rel) == "table" then
                    local bonus = tonumber(SocialInquiry.VOUCH_FAMILIARITY_BONUS) or 6
                    local current = tonumber(rel.familiarity) or 0
                    rel.familiarity = math.min(Social.MAX_FAMILIARITY or 100, current + bonus)
                    rel.revision = (tonumber(rel.revision) or 0) + 1
                    subject.social.revision = (tonumber(subject.social.revision) or 0) + 1
                end
            end
        end
        persistActor(subject, reg or registry)
        return true
    end

    function Server.HandleSocialInquiry(player, args)
        args = type(args) == "table" and args or {}
        local speakerActorID = tostring(args.actorID or args.speakerActorID or "")
        if speakerActorID == "" then return false, "actor_required" end

        local speakerActor = resolveActor(speakerActorID)
        if not speakerActor then
            speakerActor = {
                actorId = speakerActorID,
                id = speakerActorID,
                provider = tostring(args.provider or "Core"),
                traits = args.traits,
            }
        end

        local playerKey = playerKeyFor(player)
        local reqID = tostring(args.requestID or ("socinq:" .. speakerActorID .. ":" .. tostring(nowHour())))
        local request = {
            aspect = args.aspect or "roster",
            targetActorID = args.targetActorID,
            queryText = args.queryText,
            roster = args.roster,
            playerKey = playerKey,
            relationship = args.relationship,
            familiarity = args.familiarity,
            approval = args.approval,
            stance = args.stance,
            hostile = args.hostile,
            traits = args.traits,
            maxPeers = args.maxPeers,
            allowSinglePeerFallback = args.allowSinglePeerFallback,
        }

        local reg = resolveRegistry and resolveRegistry() or nil
        local result = SocialInquiry.Evaluate(speakerActor, request, {
            resolveActor = resolveActor,
            registry = reg,
        })

        local snapshots = {}
        local vouchedIDs = {}
        if result and result.allowed == true and type(result.referrals) == "table" then
            for i = 1, #result.referrals do
                local ref = result.referrals[i]
                if type(ref) == "table" and ref.subjectActorID and type(ref.facts) == "table" then
                    local okRec, snap = Server.RecordThirdPartyFacts(player, ref.subjectActorID, ref.facts, speakerActorID, {
                        provider = args.provider or speakerActor.provider or "Core",
                        requestID = reqID .. ":" .. tostring(i),
                        sourceType = "referral",
                    })
                    if okRec and type(snap) == "table" then
                        snapshots[ref.subjectActorID] = snap
                    end
                    if ref.vouch == true then
                        if applyBoundedVouch(ref.subjectActorID, speakerActorID, playerKey, reqID .. ":vouch", reg) then
                            vouchedIDs[#vouchedIDs + 1] = ref.subjectActorID
                            local updatedSub = resolveActor(ref.subjectActorID)
                            if updatedSub then
                                snapshots[ref.subjectActorID] = Internal.projectForPlayer(updatedSub, playerKey)
                            end
                        end
                    end
                end
            end
        end

        local interjection = nil
        if result and result.allowed == true and type(args.nearbyActorIDs) == "table"
            and type(SocialInquiry.TryNearbyInterjection) == "function"
        then
            interjection = SocialInquiry.TryNearbyInterjection(
                speakerActor,
                result.activePeer,
                result.aspect or args.aspect,
                args.nearbyActorIDs,
                reqID
            )
        end

        local payload = {
            requestID = reqID,
            actorID = speakerActorID,
            sourceActorID = args.sourceActorID or speakerActorID,
            aspect = result and result.aspect or tostring(args.aspect or "roster"),
            allowed = result and result.allowed == true or false,
            reason = result and result.reason or "unknown",
            responseText = result and result.responseText or "",
            peers = result and result.peers or {},
            activePeer = result and result.activePeer or nil,
            interjection = interjection,
            snapshots = snapshots,
            vouchedIDs = vouchedIDs,
            suppressReply = args.suppressReply == true,
        }
        sendToPlayer(player, Server.COMMAND_SOCIAL_INQUIRY_RESULT, payload)
        return true, payload
    end
end
