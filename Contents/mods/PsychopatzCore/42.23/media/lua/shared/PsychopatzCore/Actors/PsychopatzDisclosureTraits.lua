-- Unified disclosure-gate math for PsychopatzCore, ProjectHoomans, and DynamicTrading.
-- Reads `def.effects.disclosure` (`familiarityBonus`, `gossipOpenness`, `topicModifiers`)
-- directly from PsychopatzCore.ActorTraits.PeekDefinition (zero allocations, zero closures).
-- Retains only a minimal legacy stub fallback for unregistered test-only IDs.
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

-- Minimal fallback strictly for unregistered stub IDs when trait catalogs aren't loaded.
local UNREGISTERED_STUB_FALLBACK = {
    forthcoming = { familiarityBonus = 20, gossipOpenness = 10 },
    pnc_forthcoming = { familiarityBonus = 20, gossipOpenness = 10 },
    dt_trusting = { familiarityBonus = 20, gossipOpenness = 10 },
    trusting = { familiarityBonus = 20, gossipOpenness = 10 },
    chatty = { gossipOpenness = 12 },
    gossip = { gossipOpenness = 15 },
    loose_lips = { gossipOpenness = 15 },
    guarded = { familiarityBonus = -10, gossipOpenness = -15 },
    withdrawn = { familiarityBonus = -10, gossipOpenness = -15 },
    pnc_withdrawn = { familiarityBonus = -10, gossipOpenness = -15 },
    dt_suspicious = { familiarityBonus = -10, gossipOpenness = -15 },
    suspicious = { familiarityBonus = -10, gossipOpenness = -15 },
    paranoid = { gossipOpenness = -20 },
    secretive = { gossipOpenness = -20 },
}

local function extractID(k, v)
    if type(k) == "number" and type(v) == "string" then
        return string.lower(v)
    elseif v == true and type(k) == "string" then
        return string.lower(k)
    elseif type(v) == "table" and type(v.id) == "string" then
        return string.lower(v.id)
    end
    return nil
end

local function lookupDisclosureEffect(actorTraits, id)
    local peek = actorTraits and (actorTraits.PeekDefinition or actorTraits.GetDefinition) or nil
    local def = peek and peek(id) or nil
    if type(def) == "table" and type(def.effects) == "table" and type(def.effects.disclosure) == "table" then
        return def.effects.disclosure, true
    end
    return UNREGISTERED_STUB_FALLBACK[id], false
end

-- Returns (effectiveFamiliarity, delta, hasForthcoming, hasGuarded).
function Disclosure.EffectiveFamiliarity(rawFamiliarity, traits)
    local base = math.max(0, tonumber(rawFamiliarity) or 0)
    local delta = 0
    local hasForthcoming = false
    local hasGuarded = false

    if type(traits) == "table" then
        local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
        local seen = {}
        for k, v in pairs(traits) do
            local id = extractID(k, v)
            if id and id ~= "" and not seen[id] then
                seen[id] = true
                local disc = lookupDisclosureEffect(actorTraits, id)
                local famBonus = type(disc) == "table" and tonumber(disc.familiarityBonus) or nil
                if famBonus ~= nil and famBonus ~= 0 then
                    delta = delta + famBonus
                    if famBonus > 0 then
                        hasForthcoming = true
                    elseif famBonus < 0 then
                        hasGuarded = true
                    end
                end
            end
        end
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
function Disclosure.GossipOpenness(traits, aspect)
    local gossip = 0
    local topicMod = 0
    if type(traits) ~= "table" then return gossip, topicMod end

    local aspectKey = type(aspect) == "string" and string.lower(aspect) or nil
    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    local seen = {}
    for k, v in pairs(traits) do
        local id = extractID(k, v)
        if id and id ~= "" and not seen[id] then
            seen[id] = true
            local disc = lookupDisclosureEffect(actorTraits, id)
            if type(disc) == "table" then
                if tonumber(disc.gossipOpenness) ~= nil then
                    gossip = gossip + tonumber(disc.gossipOpenness)
                elseif UNREGISTERED_STUB_FALLBACK[id] and UNREGISTERED_STUB_FALLBACK[id].gossipOpenness then
                    gossip = gossip + UNREGISTERED_STUB_FALLBACK[id].gossipOpenness
                end
                if aspectKey and type(disc.topicModifiers) == "table"
                    and tonumber(disc.topicModifiers[aspectKey]) ~= nil
                then
                    topicMod = topicMod + tonumber(disc.topicModifiers[aspectKey])
                end
            end
        end
    end

    return gossip, topicMod
end

-- Unified disclosure gate evaluator for both self and third-party ("peer") inquiries.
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
                if threshold > 5 then threshold = 5 end
            elseif aspectKey == "whereabouts" and (bondClass == "family" or bondClass == "lover") then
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

local _flowMod = nil
local function getFlow()
    if _flowMod ~= nil then return _flowMod or nil end
    local mod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _flowMod = mod
    return mod or nil
end

-- Emergent utility-weighted DISCLOSURE outcome (TELL_TRUTH | PARTIAL_HINT | EVADE_DEFLECT).
-- Driven by DisclosureTraits.EffectiveFamiliarity, sociability, loyalty, and PAD.v.
function Disclosure.ResolveOutcome(scope, aspect, relationship, traits, ctx, seed)
    local gate = Disclosure.EvaluateGate(scope, aspect, relationship, traits, type(ctx) == "table" and ctx.peerBond or nil)
    local flow = getFlow()
    if flow and type(flow.ResolveDisclosureOutcome) == "function" then
        local rel = type(relationship) == "table" and relationship or { familiarity = tonumber(relationship) or 0 }
        local uCtx = {}
        if type(ctx) == "table" then for k, v in pairs(ctx) do uCtx[k] = v end end
        uCtx.relationship = uCtx.relationship or rel
        uCtx.traits = uCtx.traits or traits
        uCtx.effectiveFamiliarity = gate.effectiveScore
        uCtx.threshold = gate.threshold
        uCtx.hostile = uCtx.hostile == true or gate.reason == "hostile_or_distrusted"
        local picked, diag = flow.ResolveDisclosureOutcome(uCtx, seed)
        if type(picked) == "table" then
            return {
                outcome = picked.id,
                allowed = picked.id == "TELL_TRUTH",
                partial = picked.id == "PARTIAL_HINT",
                gate = gate,
                diag = diag,
            }
        end
    end
    return {
        outcome = gate.allowed and "TELL_TRUTH" or "EVADE_DEFLECT",
        allowed = gate.allowed,
        partial = false,
        gate = gate,
    }
end

return Disclosure
