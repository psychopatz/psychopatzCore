-- Reusable Word-of-Mouth / Third-Party Social Inquiry Primitive for PsychopatzCore.
-- Shared by DynamicTrading (DT_STANDALONE + DT_EXPANDED) and ProjectHoomans.
-- Composes grounded 1993 Knox Country answers about peers (roster, role, stat-driven
-- 2-axis personality impressions, bond-colored opinions, whereabouts) plus hearsay
-- referral facts and warm-introduction vouching.
-- Kahlua2-safe Lua 5.1: zero bare table.sort, zero next(), zero circular top-level requires.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialInquiry = PsychopatzCore.SocialInquiry or {}

local Inquiry = PsychopatzCore.SocialInquiry
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.SocialInquiry = Inquiry
end

Inquiry.SCHEMA_VERSION = 1
Inquiry.DEFAULT_MAX_PEERS = 4
Inquiry.VOUCH_MIN_APPROVAL = 15
Inquiry.VOUCH_FAMILIARITY_BONUS = 6
Inquiry.ASPECTS = { "roster", "role", "personality", "opinion", "whereabouts" }

Inquiry._customAspects = Inquiry._customAspects or {}
Inquiry._contextProviders = Inquiry._contextProviders or {}
Inquiry._providerOrder = Inquiry._providerOrder or {}
Inquiry.Internal = Inquiry.Internal or {}

require "PsychopatzCore/Actors/PsychopatzSocialInquiry_Catalog"
require "PsychopatzCore/Actors/PsychopatzSocialInquiry_Peers"
require "PsychopatzCore/Actors/PsychopatzSocialInquiry_Evaluators"

local I = Inquiry.Internal

function Inquiry.Evaluate(speakerActor, request, env)
    if type(speakerActor) ~= "table" then
        return { ok = false, allowed = false, reason = "speaker_required", responseText = "", peers = {}, referrals = {} }
    end
    request = type(request) == "table" and request or {}
    local aspect = I.lowerTrim(request.aspect or "roster")
    local speakerID = I.extractActorID(speakerActor)
    local speakerRel = I.extractPlayerRelationship(speakerActor, request)
    local speakerTraits = request.traits or I.extractTraits(speakerActor)
    local peers = Inquiry.ResolvePeers(speakerActor, request, env)

    local targetPeer = nil
    if aspect ~= "roster" then
        if request.targetActorID and tostring(request.targetActorID) ~= "" then
            local tid = I.trim(tostring(request.targetActorID))
            for i = 1, #peers do
                if peers[i].actorID == tid then targetPeer = peers[i]; break end
            end
        end
        if not targetPeer and type(request.queryText) == "string" and request.queryText ~= "" then
            targetPeer = Inquiry.MatchPeerByName(peers, request.queryText)
        end
        if not targetPeer and #peers == 1 and request.allowSinglePeerFallback ~= false then
            targetPeer = peers[1]
        end
    end

    local peerBond = targetPeer and I.describePeerBond(speakerActor, targetPeer.actor) or nil
    local disc = I.getDisclosure()
    local gate = (disc and type(disc.EvaluateGate) == "function")
        and disc.EvaluateGate("peer", aspect, speakerRel, speakerTraits, peerBond)
        or { allowed = true, effectiveScore = 0, threshold = 0, reason = "allowed" }

    if not gate.allowed then
        local text = I.pickPoolOrFallback("core.social_inquiry.guarded", {
            stance = speakerRel.stance or "neutral",
            socialStyle = speakerActor.socialStyle or "guarded",
        }, "I don't talk about my people with folks I barely know.")
        return {
            ok = true,
            allowed = false,
            reason = gate.reason,
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = {},
            referrals = {},
        }
    end

    if aspect == "roster" then
        local text, summaries, referrals = I.evaluateRoster(speakerActor, peers, speakerRel, env)
        return {
            ok = true,
            allowed = true,
            reason = "allowed",
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = summaries,
            referrals = referrals,
        }
    end

    if aspect == "group_checkin" then
        local text, summaries, referrals = I.evaluateGroupCheckIn(speakerActor, peers, speakerRel)
        return {
            ok = true,
            allowed = true,
            reason = "allowed",
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = summaries,
            referrals = referrals,
        }
    end

    if not targetPeer then
        local text = I.pickPoolOrFallback("core.social_inquiry.unknown_peer", {
            stance = speakerRel.stance or "neutral",
        }, "Can't say I know who you're talking about.")
        return {
            ok = true,
            allowed = true,
            reason = "peer_not_found",
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = I.sanitizePeerSummaries(peers),
            referrals = {},
        }
    end

    local custom = Inquiry._customAspects[aspect]
    if custom then
        local okC, text, extraFacts = pcall(custom.evaluate, speakerActor, targetPeer, speakerRel, peerBond, env)
        if okC and type(text) == "string" and text ~= "" then
            return {
                ok = true,
                allowed = true,
                reason = "allowed",
                gate = gate,
                aspect = aspect,
                activePeer = I.sanitizePeerSummaries({ targetPeer })[1],
                responseText = text,
                peers = I.sanitizePeerSummaries(peers),
                referrals = { I.buildPeerReferral(targetPeer, speakerRel, peerBond, extraFacts) },
            }
        end
    end

    local text, summaries, referrals
    if aspect == "role" then
        text, summaries, referrals = I.evaluateRole(speakerActor, targetPeer, speakerRel)
    elseif aspect == "personality" then
        text, summaries, referrals = I.evaluatePersonality(speakerActor, targetPeer, speakerRel, speakerID)
    elseif aspect == "opinion" then
        text, summaries, referrals = I.evaluateOpinion(speakerActor, targetPeer, speakerRel, speakerID)
    elseif aspect == "whereabouts" then
        text, summaries, referrals = I.evaluateWhereabouts(speakerActor, targetPeer, speakerRel)
    else
        text, summaries, referrals = I.evaluatePersonality(speakerActor, targetPeer, speakerRel, speakerID)
    end

    return {
        ok = true,
        allowed = true,
        reason = "allowed",
        gate = gate,
        aspect = aspect,
        activePeer = summaries[1],
        responseText = text,
        peers = I.sanitizePeerSummaries(peers),
        referrals = referrals,
    }
end

return Inquiry
