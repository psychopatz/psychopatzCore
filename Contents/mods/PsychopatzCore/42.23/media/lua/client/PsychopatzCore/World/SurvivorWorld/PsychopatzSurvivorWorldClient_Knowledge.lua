-- Actor knowledge providers, identity claims, aliases, and portrait spec for SurvivorWorldClient.
local Role = {}

function Role.attach(Client)
    local I = Client.Internal
    local ActorNames = I.ActorNames

    function Client.RegisterActorKnowledgeProvider(providerID, adapter)
        providerID = tostring(providerID or "")
        if providerID == "" or type(adapter) ~= "table"
            or (type(adapter.get) ~= "function" and type(adapter.request) ~= "function")
        then
            return false, "actor_knowledge_provider_invalid"
        end
        Client.ActorKnowledgeProviders[providerID] = adapter
        return true, providerID
    end

    local function knowledgeProvider(providerID)
        return Client.ActorKnowledgeProviders[tostring(providerID or "")]
    end

    local function discoveryFor(projection)
        if type(Client.FindDiscovery) ~= "function" or type(projection) ~= "table" then return nil end
        local groupID = tostring(projection.groupID or "")
        if groupID ~= "" then
            local group = Client.FindDiscovery("group", groupID)
            if group then return group end
        end
        local communityID = tostring(projection.communityID or "")
        if communityID ~= "" then return Client.FindDiscovery("community", communityID) end
        return nil
    end

    function Client.GetActorKnowledge(actorID, options)
        options = type(options) == "table" and options or {}
        actorID = tostring(actorID or "")
        if actorID == "" then return nil, "actor_required" end
        local projection = Client.GetActor(actorID)
        local providerID = tostring(options.provider or projection and projection.provider or "Core")
        local provider = knowledgeProvider(providerID)
        if provider and type(provider.get) == "function" then
            local ok, value = pcall(provider.get, actorID, options)
            if ok and type(value) == "table" then
                value.actorID = actorID
                value.provider = value.provider or providerID
                return value
            end
            return nil, "actor_knowledge_unavailable"
        end
        local coreKC = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if coreKC and type(coreKC.Get) == "function" then
            local cached = coreKC.Get(actorID)
            if type(cached) == "table" then
                cached.actorID = actorID
                cached.provider = cached.provider or providerID
                return cached
            end
        end
        if not projection then return nil, "actor_projection_unavailable" end
        local knownName = projection.displayName or projection.label
            or projection.identity and projection.identity.displayName
        local identity = ActorNames.ResolveParts(projection, {
            resolveNickname = true, includeNickname = true,
        })
        local knownDisplayName = identity.displayName or knownName
        local discovery = discoveryFor(projection)
        if discovery or tostring(projection.groupID or "") ~= ""
            or tostring(projection.communityID or "") ~= ""
        then
            local phase = discovery and tonumber(discovery.phase) or 0
            local contacted = phase >= 3
            return {
                actorID = actorID, provider = providerID,
                state = contacted and "known" or "unknown",
                nameKnown = contacted and knownDisplayName ~= nil and knownDisplayName ~= "" or false,
                knownName = contacted and knownDisplayName or nil,
                identity = contacted and identity or nil,
                knownIdentity = contacted and identity or nil,
                knownNickname = contacted and identity.nickname or nil,
                nicknameKnown = contacted and identity.nickname ~= nil or false,
                knownSurname = contacted and identity.surname or nil,
                surnameKnown = contacted and identity.surname ~= nil or false,
                factionKnown = contacted and projection.factionID ~= nil or false,
                factionID = contacted and projection.factionID or nil,
                factionName = contacted and projection.factionName or nil,
                factionPresentation = contacted and projection.factionPresentation or nil,
                discoveryPhase = phase, revision = tonumber(projection.revision) or 0,
            }
        end
        return {
            actorID = actorID, provider = providerID, state = "known",
            nameKnown = knownDisplayName ~= nil and knownDisplayName ~= "",
            knownName = knownDisplayName, identity = identity, knownIdentity = identity,
            knownNickname = identity.nickname, nicknameKnown = identity.nickname ~= nil,
            knownSurname = identity.surname, surnameKnown = identity.surname ~= nil,
            factionKnown = projection.factionID ~= nil,
            factionID = projection.factionID, factionName = projection.factionName,
            factionPresentation = projection.factionPresentation,
            rawFallback = true, revision = tonumber(projection.revision) or 0,
        }
    end

    function Client.RequestActorKnowledge(actorID, options)
        options = type(options) == "table" and options or {}
        actorID = tostring(actorID or "")
        if actorID == "" then return false, "actor_required" end
        local projection = Client.GetActor(actorID)
        local providerID = tostring(options.provider or projection and projection.provider or "Core")
        local provider = knowledgeProvider(providerID)
        local current = Client.GetActorKnowledge(actorID, { provider = providerID })
        if current and (current.pending == true or current.knowledgePending == true or current.state == "loading") then
            return false, "actor_knowledge_pending"
        end
        if current and current.state == "known" and current.nameKnown ~= false then
            return true, "actor_knowledge_known"
        end
        if not provider or type(provider.request) ~= "function" then
            return true, "core_projection_used"
        end
        local now = I.nowMs()
        local last = tonumber(Client.ActorKnowledgeRequestAt[actorID])
        if now ~= nil and last ~= nil and now - last < Client.ACTOR_KNOWLEDGE_REQUEST_MS then
            return false, "actor_knowledge_request_throttled"
        end
        local ok, accepted, reason = pcall(provider.request, actorID, options)
        if not ok then return false, "actor_knowledge_request_failed" end
        if accepted == false then return false, reason end
        Client.ActorKnowledgeRequestAt[actorID] = now or 0
        return true, reason or "actor_knowledge_requested"
    end

    function Client.SubmitActorIdentityClaim(actorID, options)
        options = type(options) == "table" and options or {}
        actorID = tostring(actorID or "")
        if actorID == "" then return false, "actor_required" end
        local projection = Client.GetActor(actorID)
        local providerID = tostring(options.provider or projection and projection.provider or "Core")
        local provider = knowledgeProvider(providerID)
        if provider and type(provider.submitIdentityClaim) == "function" then
            local ok, accepted, reason, requestID = pcall(provider.submitIdentityClaim, actorID, options)
            if ok and accepted == true then return true, reason, requestID end
        end
        local coreKC = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if coreKC and type(coreKC.SubmitIdentityClaim) == "function" then
            return coreKC.SubmitIdentityClaim(actorID, options)
        end
        return false, "identity_claim_provider_unavailable"
    end

    function Client.RequestActorKnowledgeTopic(actorID, topicID, options)
        options = type(options) == "table" and options or {}
        actorID, topicID = tostring(actorID or ""), tostring(topicID or "")
        if actorID == "" or topicID == "" then return false, "actor_knowledge_topic_invalid" end
        local projection = Client.GetActor(actorID)
        local providerID = tostring(options.provider or projection and projection.provider or "Core")
        local provider = knowledgeProvider(providerID)
        if provider and type(provider.requestDisclosure) == "function" then
            local ok, accepted, reason, requestID = pcall(provider.requestDisclosure, actorID, topicID, options)
            if ok and accepted == true then return true, reason, requestID end
        end
        local coreKC = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if coreKC and type(coreKC.RequestDisclosure) == "function" then
            return coreKC.RequestDisclosure(actorID, topicID, options)
        end
        return false, "knowledge_disclosure_provider_unavailable"
    end

    function Client.GeneratePlayerIdentityAlias(source, options)
        options = type(options) == "table" and options or {}
        local providerID = tostring(options.provider or "ProjectHoomans")
        local provider = knowledgeProvider(providerID) or knowledgeProvider("ProjectHoomans")
        if provider and type(provider.generateAlias) == "function" then
            local ok, alias = pcall(provider.generateAlias, source)
            if ok and type(alias) == "string" and alias ~= "" then return alias end
        end
        local exchange = PsychopatzCore and PsychopatzCore.ActorIdentityExchange or nil
        if exchange and type(exchange.GenerateAlias) == "function" then
            local ok, alias = pcall(exchange.GenerateAlias, source, options)
            if ok and type(alias) == "string" and alias ~= "" then return alias end
        end
        return nil
    end

    function Client.GetPortraitSpec(actorOrID)
        local entry = type(actorOrID) == "table" and actorOrID or Client.GetActor(actorOrID)
        local portrait = entry and entry.portrait or nil
        if type(portrait) ~= "table" or type(portrait.face) ~= "table" then return nil end
        local face = portrait.face
        local gender = tostring(portrait.gender or face.gender or ""):lower()
        local appearance = {}
        if type(portrait.appearance) == "table" then
            for key, value in pairs(portrait.appearance) do appearance[key] = value end
        end
        local defaults = {
            "skinTexture", "skinColor", "skinTone", "hairModel", "hairColor",
            "beardModel", "hairStubble", "beardStubble", "chestHair",
        }
        for i = 1, #defaults do
            local k = defaults[i]
            if appearance[k] == nil then appearance[k] = face[k] end
        end
        local resolvedID = portrait.actorID or entry.actorID
        return {
            id = resolvedID, actorID = resolvedID,
            revision = portrait.revision or entry.revision,
            identitySeed = portrait.identitySeed or entry.identitySeed or resolvedID,
            isFemale = gender == "female" or gender == "f",
            preferDescriptor = true, faceOnly = true,
            includeCurrentClothing = true, clothingMode = "current",
            appearance = appearance,
            equipment = type(portrait.equipment) == "table" and portrait.equipment or { worn = {} },
        }
    end
end

return Role
