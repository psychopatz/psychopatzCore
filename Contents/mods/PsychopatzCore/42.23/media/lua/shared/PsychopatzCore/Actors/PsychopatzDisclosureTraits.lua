-- Unified disclosure-gate math for PsychopatzCore, ProjectHoomans, and DynamicTrading.
-- Computes effective familiarity for personal disclosure gates (surname, full name,
-- base region, etc.) so open traits like Forthcoming (+20) unlock gates honestly
-- without bypassing the gate contract.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.DisclosureTraits = PsychopatzCore.DisclosureTraits or {}

local Disclosure = PsychopatzCore.DisclosureTraits

Disclosure.FORTHCOMING_BONUS = 20
Disclosure.GUARDED_PENALTY = 10

Disclosure.BASE_PEER_GATES = {
    roster = 0,
    role = 0,
    personality = 10,
    opinion = 20,
    whereabouts = 25,
}

local FORTHCOMING_IDS = {
    forthcoming = true,
    pnc_forthcoming = true,
    dt_trusting = true,
    core_trusting = true,
    core_forthcoming = true,
    trusting = true,
}

local GUARDED_IDS = {
    guarded = true,
    withdrawn = true,
    pnc_withdrawn = true,
    dt_suspicious = true,
    core_suspicious = true,
    suspicious = true,
}

local DEFAULT_GOSSIP_OPENNESS = {
    forthcoming = 10,
    pnc_forthcoming = 10,
    dt_trusting = 10,
    core_trusting = 10,
    core_forthcoming = 10,
    trusting = 10,
    chatty = 12,
    gossip = 15,
    loose_lips = 15,
    guarded = -15,
    withdrawn = -15,
    pnc_withdrawn = -15,
    dt_suspicious = -15,
    core_suspicious = -15,
    suspicious = -15,
    paranoid = -20,
    secretive = -20,
}

local function iterTraits(traits, fn)
    if type(traits) ~= "table" then return end
    for k, v in pairs(traits) do
        local id = nil
        if type(k) == "number" and type(v) == "string" then
            id = string.lower(v)
        elseif v == true and type(k) == "string" then
            id = string.lower(k)
        elseif type(v) == "table" and type(v.id) == "string" then
            id = string.lower(v.id)
        end
        if id and id ~= "" then fn(id) end
    end
end

-- Returns (effectiveFamiliarity, delta, hasForthcoming, hasGuarded).
function Disclosure.EffectiveFamiliarity(rawFamiliarity, traits)
    local base = math.max(0, tonumber(rawFamiliarity) or 0)
    local delta = 0
    local hasForthcoming = false
    local hasGuarded = false

    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    local usedCatalogBonus = false

    iterTraits(traits, function(id)
        local def = actorTraits and type(actorTraits.GetDefinition) == "function"
            and actorTraits.GetDefinition(id) or nil
        if type(def) == "table" and type(def.effects) == "table"
            and type(def.effects.disclosure) == "table"
            and tonumber(def.effects.disclosure.familiarityBonus) ~= nil
        then
            delta = delta + tonumber(def.effects.disclosure.familiarityBonus)
            usedCatalogBonus = true
            if tonumber(def.effects.disclosure.familiarityBonus) > 0 then
                hasForthcoming = true
            elseif tonumber(def.effects.disclosure.familiarityBonus) < 0 then
                hasGuarded = true
            end
        elseif FORTHCOMING_IDS[id] then
            if not hasForthcoming then
                hasForthcoming = true
                delta = delta + Disclosure.FORTHCOMING_BONUS
            end
        elseif GUARDED_IDS[id] then
            if not hasGuarded then
                hasGuarded = true
                delta = delta - Disclosure.GUARDED_PENALTY
            end
        end
    end)

    -- Guarded/withdrawn penalty still applies if Forthcoming wasn't triggered via catalog.
    if usedCatalogBonus and hasForthcoming and not hasGuarded then
        iterTraits(traits, function(id)
            if GUARDED_IDS[id] and not hasGuarded then
                hasGuarded = true
                delta = delta - Disclosure.GUARDED_PENALTY
            end
        end)
    end

    local effective = math.max(0, base + delta)
    return effective, delta, hasForthcoming, hasGuarded
end

-- Returns multiplier for opportunistic bonus-fact volunteering on first meeting.
function Disclosure.VolunteerChanceBonus(traits)
    local _, _, hasForthcoming, hasGuarded = Disclosure.EffectiveFamiliarity(0, traits)
    if hasForthcoming and not hasGuarded then return 25 end
    if hasGuarded and not hasForthcoming then return -15 end
    return 0
end

-- Computes how openly an actor talks about peers/others (`gossipOpenness`) plus
-- any per-aspect `topicModifiers[aspect]` declared under ActorTraits `effects.disclosure`.
-- Returns (gossipOpenness, topicModifier).
function Disclosure.GossipOpenness(traits, aspect)
    local gossip = 0
    local topicMod = 0
    local aspectKey = type(aspect) == "string" and string.lower(aspect) or nil
    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    local seen = {}

    iterTraits(traits, function(id)
        if seen[id] then return end
        seen[id] = true
        local def = actorTraits and type(actorTraits.GetDefinition) == "function"
            and actorTraits.GetDefinition(id) or nil
        local disc = type(def) == "table" and type(def.effects) == "table"
            and type(def.effects.disclosure) == "table" and def.effects.disclosure or nil
        if disc then
            if tonumber(disc.gossipOpenness) ~= nil then
                gossip = gossip + tonumber(disc.gossipOpenness)
            elseif DEFAULT_GOSSIP_OPENNESS[id] ~= nil then
                gossip = gossip + DEFAULT_GOSSIP_OPENNESS[id]
            end
            if aspectKey and type(disc.topicModifiers) == "table"
                and tonumber(disc.topicModifiers[aspectKey]) ~= nil
            then
                topicMod = topicMod + tonumber(disc.topicModifiers[aspectKey])
            end
        elseif DEFAULT_GOSSIP_OPENNESS[id] ~= nil then
            gossip = gossip + DEFAULT_GOSSIP_OPENNESS[id]
        end
    end)

    return gossip, topicMod
end

-- Unified disclosure gate evaluator for both self and third-party ("peer") inquiries.
-- `relationship`: { familiarity, approval, hostile, trust } (or number for familiarity).
-- `peerBond`: optional speaker->target bond description `{ bondClass, relationQuadrant, isEstranged, approval }`.
function Disclosure.EvaluateGate(scope, aspect, relationship, traits, peerBond)
    local scopeKey = string.lower(tostring(scope or "peer"))
    local aspectKey = string.lower(tostring(aspect or "roster"))
    local rel = type(relationship) == "table" and relationship or { familiarity = tonumber(relationship) or 0 }
    local rawFam = math.max(0, tonumber(rel.familiarity) or tonumber(rel.trust) or 0)
    local approval = tonumber(rel.approval) or 0
    local hostile = rel.hostile == true or string.lower(tostring(rel.stance or "")) == "hostile"

    local effFam = Disclosure.EffectiveFamiliarity(rawFam, traits)
    local gossipOpenness, topicModifier = Disclosure.GossipOpenness(traits, aspectKey)

    if hostile or approval <= -15 then
        return {
            allowed = false,
            effectiveScore = effFam,
            threshold = 0,
            gossipOpenness = gossipOpenness,
            topicModifier = topicModifier,
            reason = "hostile_or_distrusted",
        }
    end

    local threshold = 0
    local effectiveScore = effFam + topicModifier
    if scopeKey == "peer" then
        threshold = tonumber(Disclosure.BASE_PEER_GATES[aspectKey])
        if threshold == nil then threshold = 15 end
        effectiveScore = effFam + gossipOpenness + topicModifier

        if type(peerBond) == "table" then
            local bondClass = string.lower(tostring(peerBond.bondClass or peerBond.class or ""))
            local quad = string.lower(tostring(peerBond.relationQuadrant or ""))
            local bondApproval = tonumber(peerBond.approval) or 0
            local isEstranged = peerBond.isEstranged == true
            if aspectKey == "opinion" and (quad == "despise" or isEstranged or bondApproval <= -25) then
                -- Resentful or estranged speakers vent about peers much earlier.
                if threshold > 5 then threshold = 5 end
            elseif aspectKey == "whereabouts" and (bondClass == "family" or bondClass == "lover") then
                -- Protective speakers guard family/lover whereabouts more tightly.
                threshold = threshold + 15
            end
        end
    else
        threshold = tonumber(aspect) or 0
    end

    local allowed = effectiveScore >= threshold
    return {
        allowed = allowed,
        effectiveScore = effectiveScore,
        threshold = threshold,
        gossipOpenness = gossipOpenness,
        topicModifier = topicModifier,
        reason = allowed and "allowed" or "insufficient_trust",
    }
end

return Disclosure
