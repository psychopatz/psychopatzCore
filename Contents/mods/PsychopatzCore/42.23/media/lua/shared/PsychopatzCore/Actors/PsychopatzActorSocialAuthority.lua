local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
local SocialQuery = require "PsychopatzCore/Actors/PsychopatzSocialQuery"
local SocialProjections = require "PsychopatzCore/Actors/PsychopatzSocialProjections"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"

local Authority = {}

local function registryFor(core)
    local owner = core or PsychopatzCore
    local actors = owner and owner.Actors
    return actors and actors.DefaultRegistry or nil
end

local function requireServerAuthority()
    local runtimeRole = PsychopatzCore
        and PsychopatzCore.RuntimeRole or nil
    if runtimeRole and type(runtimeRole.AllowsServerCode) == "function"
        and not runtimeRole.AllowsServerCode()
    then
        return nil, "server_authority_required"
    end
    return true
end

local function requireActor(actorID, core)
    if type(actorID) ~= "string" or actorID == "" then
        return nil, "actor_id_required"
    end
    local registry = registryFor(core)
    if not registry then return nil, "core_registry_unavailable" end
    local actor, reason = registry:Get(actorID)
    if not actor then return nil, reason or "actor_not_found" end
    return actor, registry
end

local function peekActor(actorID, core)
    if type(actorID) ~= "string" or actorID == "" then
        return nil, "actor_id_required"
    end
    local registry = registryFor(core)
    if not registry then return nil, "core_registry_unavailable" end
    local actor, reason
    if type(registry.Peek) == "function" then
        actor, reason = registry:Peek(actorID)
    else
        actor, reason = registry:Get(actorID)
    end
    if not actor then return nil, reason or "actor_not_found" end
    return actor, registry
end

local function commitSocial(actorID, social, core, expectedRevision, options)
    local allowed, reason = requireServerAuthority()
    if not allowed then return nil, reason end

    local actor, registry = peekActor(actorID, core)
    if not actor then return nil, registry end

    if type(social) ~= "table" then
        local _, invalidReason = Social.NewState(social)
        return nil, invalidReason or "social_state_required"
    end

    if expectedRevision == nil then
        expectedRevision = actor.revision
    end
    -- Registry:Commit already clones, normalizes via Social.NewState, and
    -- validates patch.social, avoiding a redundant full-graph pass here.
    return registry:Commit(actorID, { social = social }, expectedRevision, options)
end

function Authority.Get(actorID, core)
    return requireActor(actorID, core)
end

function Authority.GetSocial(actorID, core)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end
    return Social.NewState(actor.social)
end

function Authority.CommitSocial(actorID, social, core, expectedRevision, options)
    return commitSocial(actorID, social, core, expectedRevision, options)
end

function Authority.MutateRelationship(actorID, target, mutatorFn, core,
    expectedActorRevision, expectedRelationshipRevision)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end

    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local relationship
    relationship, reason = Social.MutateRelationship(
        social,
        target,
        mutatorFn,
        "server",
        expectedRelationshipRevision
    )
    if not relationship then return nil, reason end

    return commitSocial(actorID, social, core, expectedActorRevision)
end

function Authority.RecordAuthorizedEvent(actorID, event, core,
    expectedActorRevision)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end

    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local updated
    updated, reason = Social.RecordAuthorizedEvent(social, event)
    if not updated then return nil, reason end

    return commitSocial(actorID, updated, core, expectedActorRevision)
end

function Authority.SetExtension(actorID, target, extensionID, payload, core,
    expectedActorRevision)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end

    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local updated
    updated, reason = Social.SetExtension(
        social,
        target,
        extensionID,
        payload,
        "server"
    )
    if not updated then return nil, reason end

    return commitSocial(actorID, updated, core, expectedActorRevision)
end

function Authority.SetPersonality(actorID, personality, core,
    expectedActorRevision)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end

    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local updated
    updated, reason = Social.SetPersonality(
        social,
        personality,
        "server"
    )
    if not updated then return nil, reason end

    return commitSocial(actorID, updated, core, expectedActorRevision)
end

function Authority.RecalculateRelationship(actorID, target, worldAgeHours,
    core, expectedActorRevision, options)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end

    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local updated
    updated, reason = Social.RecalculateRelationship(
        social,
        target,
        worldAgeHours,
        options
    )
    if not updated then return nil, reason end

    return commitSocial(actorID, social, core, expectedActorRevision)
end

function Authority.QueryCandidateProjection(actorID, target, options, core)
    local actor, reason = peekActor(actorID, core)
    if not actor then return nil, reason end
    local social = actor.social
    if not social then return nil, "social_state_invalid" end
    return Social.QueryCandidateProjection(social, target, options)
end

function Authority.GetHotRelationshipSnapshot(actorID, target, options, core)
    local actor, reason = peekActor(actorID, core)
    if not actor then return nil, reason end
    local social = actor.social
    if not social then return nil, "social_state_invalid" end
    local queryOpts = type(options) == "table" and options or {}
    if queryOpts.registry == nil then
        local copied = {}
        for k, v in pairs(queryOpts) do copied[k] = v end
        copied.registry = registryFor(core)
        queryOpts = copied
    end
    return Social.GetHotRelationshipSnapshot(social, target, queryOpts)
end

function Authority.OpenInteractionHotContext(actorID, target, options, core)
    local registry = registryFor(core)
    if not registry then return nil, "core_registry_unavailable" end
    return SocialQuery.OpenInteractionHotContext(registry, actorID, target, options)
end

function Authority.ExecuteSocialQueryPlan(actorID, plan, options, core)
    local registry = registryFor(core)
    if not registry then return nil, "core_registry_unavailable" end
    return SocialQuery.ExecutePlan(registry, actorID, plan, options)
end

function Authority.ValidateDecisionToken(token, options, core)
    local registry = registryFor(core)
    if not registry then return false, "core_registry_unavailable" end
    return SocialQuery.ValidateDecisionToken(registry, token, options)
end

function Authority.CompactHistoricalEdge(actorID, target, tombstoneOrInfo, core,
    expectedActorRevision)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end

    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local compacted
    compacted, reason = Social.CompactHistoricalEdge(social, target, tombstoneOrInfo)
    if not compacted then return nil, reason end

    return commitSocial(actorID, social, core, expectedActorRevision)
end

function Authority.RemoveMemory(actorID, memoryID, core, expectedActorRevision)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end

    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local ok
    ok, reason = Social.RemoveMemory(social, memoryID, "server")
    if not ok then return nil, reason end

    return commitSocial(actorID, social, core, expectedActorRevision)
end

-- Domain-neutral atomic social-act mutation primitive with duplicate-event
-- dedup, cooldowns, saturation caps, hostilityCount escalation tracking, and
-- optional direct-table fallback for lightweight/standalone actor stores.
function Authority.ApplySocialEventOnTable(socialState, targetKey, spec)
    spec = type(spec) == "table" and spec or {}
    local target = tostring(targetKey or "player:local")
    local eventID = tostring(spec.eventID or "")
    local at = math.max(0, tonumber(spec.worldAgeHours) or 0)
    local memoryType = tostring(spec.memoryType or "social_event")
    local satKey = tostring(spec.saturationKey or memoryType)

    socialState = type(socialState) == "table" and socialState or {}
    socialState.relationships = type(socialState.relationships) == "table" and socialState.relationships or {}
    socialState.recentEventIDs = type(socialState.recentEventIDs) == "table" and socialState.recentEventIDs or {}

    if eventID ~= "" then
        for i = 1, #socialState.recentEventIDs do
            if socialState.recentEventIDs[i] == eventID then
                return false, "duplicate_event", nil
            end
        end
    end

    local rel = type(socialState.relationships[target]) == "table" and socialState.relationships[target] or {}
    rel.approval = tonumber(rel.approval) or 0
    rel.respect = tonumber(rel.respect) or 0
    rel.familiarity = tonumber(rel.familiarity) or 0
    rel.hostilityCount = math.max(0, tonumber(rel.hostilityCount) or 0)
    rel.cooldowns = type(rel.cooldowns) == "table" and rel.cooldowns or {}
    rel.saturation = type(rel.saturation) == "table" and rel.saturation or {}
    socialState.relationships[target] = rel

    local cooldownUntil = tonumber(rel.cooldowns[satKey]) or 0
    local onCooldown = cooldownUntil > 0 and at < cooldownUntil
    local sat = type(rel.saturation[satKey]) == "table" and rel.saturation[satKey] or { approval = 0, respect = 0 }
    local satMax = math.max(0, tonumber(spec.saturationMax) or 100)

    local appDelta = onCooldown and 0 or (tonumber(spec.approvalDelta) or 0)
    local resDelta = onCooldown and 0 or (tonumber(spec.respectDelta) or 0)
    local famDelta = onCooldown and 0 or (tonumber(spec.familiarityDelta) or 0)
    local morDelta = onCooldown and 0 or (tonumber(spec.moraleDelta) or 0)

    if satMax > 0 and appDelta ~= 0 then
        local usedApp = math.abs(tonumber(sat.approval) or 0)
        local remApp = math.max(0, satMax - usedApp)
        if math.abs(appDelta) > remApp then
            appDelta = appDelta > 0 and remApp or -remApp
        end
    end
    if satMax > 0 and resDelta ~= 0 then
        local usedRes = math.abs(tonumber(sat.respect) or 0)
        local remRes = math.max(0, satMax - usedRes)
        if math.abs(resDelta) > remRes then
            resDelta = resDelta > 0 and remRes or -remRes
        end
    end

    rel.approval = math.max(-100, math.min(100, rel.approval + appDelta))
    rel.respect = math.max(-100, math.min(100, rel.respect + resDelta))
    rel.familiarity = math.max(0, math.min(100, rel.familiarity + famDelta))
    rel.lastInteractionAt = math.max(tonumber(rel.lastInteractionAt) or 0, at)

    local hostDelta = tonumber(spec.hostilityDelta) or 0
    if spec.resetsHostility == true then
        rel.hostilityCount = math.max(0, rel.hostilityCount + (hostDelta < 0 and hostDelta or -1))
    elseif hostDelta ~= 0 then
        rel.hostilityCount = math.max(0, rel.hostilityCount + hostDelta)
    end

    local cdHours = math.max(0, tonumber(spec.cooldownHours) or 0)
    if cdHours > 0 and not onCooldown then
        rel.cooldowns[satKey] = at + cdHours
    end
    sat.approval = (tonumber(sat.approval) or 0) + appDelta
    sat.respect = (tonumber(sat.respect) or 0) + resDelta
    rel.saturation[satKey] = sat

    if rel.approval <= -15 then
        rel.state = "enemy"
    elseif rel.approval <= -5 then
        rel.state = "rival"
    elseif rel.approval >= 25 then
        rel.state = "friend"
    else
        rel.state = rel.state or "neutral"
    end

    socialState.morale = math.max(-100, math.min(100, (tonumber(socialState.morale) or 0) + morDelta))

    if not onCooldown and memoryType ~= ""
        and (appDelta ~= 0 or resDelta ~= 0 or famDelta ~= 0 or hostDelta ~= 0)
    then
        rel.memories = type(rel.memories) == "table" and rel.memories or {}
        rel.memories[#rel.memories + 1] = {
            id = eventID ~= "" and eventID or ("mem:" .. memoryType .. ":" .. tostring(#rel.memories + 1)),
            type = memoryType,
            createdAt = at,
            approvalEffect = appDelta,
            respectEffect = resDelta,
            familiarityEffect = famDelta,
            sourceMode = "direct",
            retentionClass = spec.retentionClass or Social.RETENTION_SHORT,
            permanent = spec.permanent == true or spec.retentionClass == Social.RETENTION_ANCHOR,
        }
        while #rel.memories > 16 do
            table.remove(rel.memories, 1)
        end
    end

    if eventID ~= "" then
        socialState.recentEventIDs[#socialState.recentEventIDs + 1] = eventID
        local maxEvents = Social.MAX_RECENT_EVENTS or 128
        while #socialState.recentEventIDs > maxEvents do
            table.remove(socialState.recentEventIDs, 1)
        end
    end

    rel.revision = (tonumber(rel.revision) or 0) + 1
    socialState.revision = (tonumber(socialState.revision) or 0) + 1

    return true, onCooldown and "cooldown_suppressed" or "applied", {
        targetKey = target,
        approval = rel.approval,
        respect = rel.respect,
        familiarity = rel.familiarity,
        state = rel.state,
        hostilityCount = rel.hostilityCount,
        morale = socialState.morale,
        revision = rel.revision,
        appliedDelta = {
            approval = appDelta,
            respect = resDelta,
            familiarity = famDelta,
            morale = morDelta,
        },
        onCooldown = onCooldown,
    }
end

function Authority.BuildSocialSnapshotFromTable(socialState, targetKey, opts)
    opts = type(opts) == "table" and opts or {}
    local target = tostring(targetKey or "player:local")
    local rels = type(socialState) == "table" and type(socialState.relationships) == "table"
        and socialState.relationships or {}
    local rel = type(rels[target]) == "table" and rels[target] or nil
    if not rel and type(opts.fallbackKeys) == "table" then
        for i = 1, #opts.fallbackKeys do
            local fk = tostring(opts.fallbackKeys[i] or "")
            if fk ~= "" and type(rels[fk]) == "table" then
                target = fk
                rel = rels[fk]
                break
            end
        end
    end
    local bond = nil
    if rel and type(rel.bond) == "table" and SocialBonds.IsActive(rel.bond) then
        bond = SocialBonds.Normalize(rel.bond, { omitEmpty = true })
    end
    local rawMemories = rel and rel.memories or nil
    if (type(rawMemories) ~= "table" or #rawMemories == 0)
        and type(socialState) == "table" and type(socialState.memories) == "table"
    then
        rawMemories = {}
        for i = 1, #socialState.memories do
            local m = socialState.memories[i]
            if type(m) == "table" and (m.aboutKey == target or m.subjectKey == target) then
                rawMemories[#rawMemories + 1] = m
            end
        end
    end
    local topAnchorType, topAnchorTarget, topAnchorSalience = nil, nil, -1
    if type(rawMemories) == "table" then
        for i = 1, #rawMemories do
            local mem = rawMemories[i]
            if type(mem) == "table" and (mem.permanent == true or mem.retentionClass == "ANCHOR") then
                local sal = tonumber(mem.salience) or 100
                if sal > topAnchorSalience then
                    topAnchorSalience = sal
                    topAnchorType = mem.type
                    topAnchorTarget = mem.subjectKey or mem.aboutKey
                end
            end
        end
    end
    return {
        exists = rel ~= nil,
        targetKey = target,
        approval = rel and (tonumber(rel.approval) or 0) or 0,
        respect = rel and (tonumber(rel.respect) or 0) or 0,
        familiarity = rel and (tonumber(rel.familiarity) or 0) or 0,
        state = rel and tostring(rel.state or "neutral") or "unknown",
        hostilityCount = rel and (tonumber(rel.hostilityCount) or 0) or 0,
        bond = bond,
        topAnchorType = topAnchorType or (rel and rel.topAnchorType or nil),
        topAnchorTarget = topAnchorTarget or (rel and rel.topAnchorTarget or nil),
        memories = SocialProjections.ProjectMemories(rawMemories, { limit = opts.memoryLimit or 12 }),
        socialCircle = SocialProjections.ProjectSocialCircle(socialState, target, {
            limit = opts.circleLimit or 8,
            registry = opts.registry or registryFor(opts.core),
            resolveActor = opts.resolveActor,
        }),
        revision = rel and (tonumber(rel.revision) or 0) or (type(socialState) == "table" and tonumber(socialState.revision) or 0),
    }
end

function Authority.ApplySocialEvent(actorID, targetKey, spec, core, expectedActorRevision)
    local actor, reason = Authority.Get(actorID, core)
    if not actor then return nil, reason end
    local social = Social.NewState(actor.social)
    if not social then return nil, "social_state_invalid" end
    local ok, status, result = Authority.ApplySocialEventOnTable(social, targetKey, spec)
    if not ok then return nil, status end
    local committed, commitErr = commitSocial(actorID, social, core, expectedActorRevision)
    if not committed then return nil, commitErr end
    return committed, status, result
end

function Authority.ApplyConversationEffect(actorID, targetKey, effect, context, core)
    effect = type(effect) == "table" and effect or {}
    context = type(context) == "table" and context or {}
    return Authority.ApplySocialEvent(actorID, targetKey, {
        eventID = context.eventID,
        worldAgeHours = context.worldAgeHours,
        memoryType = effect.memoryType or "conversation_outcome",
        approvalDelta = effect.approval,
        respectDelta = effect.respect,
        familiarityDelta = effect.familiarity,
        moraleDelta = effect.morale,
        hostilityDelta = effect.hostility,
        cooldownHours = context.cooldownHours,
        saturationMax = effect.saturationMax or 100,
    }, core)
end

return Authority
