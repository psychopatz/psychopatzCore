-- Grievance-Grounded Apology Subsystem owned by PsychopatzCore.
-- Prevents "sorry" spam, enforces unforgivable kin-harm boundaries, rewards
-- offense-specific apologies, and tells the player when a peace offering or
-- positive action is required to reconcile.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
local existingActors = rawget(PsychopatzCore, "Actors")
local SocialApology = rawget(PsychopatzCore, "SocialApology") or {}
PsychopatzCore.SocialApology = SocialApology
if type(existingActors) == "table" then
    existingActors.SocialApology = SocialApology
end

SocialApology.VERSION = 1

local SEVERITY_RANK = {
    mild = 1,
    moderate = 2,
    severe = 3,
}

SocialApology._offenses = SocialApology._offenses or {}
SocialApology._memoryToOffense = SocialApology._memoryToOffense or {}

local function getPersonality()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if type(p) == "table" and type(p.Resolve) == "function" then return p end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
    return (ok and type(mod) == "table") and mod or nil
end

local function getConsequences()
    local c = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
    if type(c) == "table" then return c end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialConsequences")
    return (ok and type(mod) == "table") and mod or nil
end

function SocialApology.RegisterOffense(id, spec)
    id = string.lower(tostring(id or ""))
    if id == "" or type(spec) ~= "table" then return false end
    local entry = {
        id = id,
        severity = tostring(spec.severity or "moderate"),
        label = tostring(spec.label or ("Apologize for " .. id)),
        utterance = tostring(spec.utterance or "Look, I'm sorry about what happened."),
        topic = tostring(spec.topic or ("apology_" .. id)),
        memories = type(spec.memories) == "table" and spec.memories or {},
        keywords = type(spec.keywords) == "table" and spec.keywords or {},
    }
    SocialApology._offenses[id] = entry
    for i = 1, #entry.memories do
        local memKey = string.lower(tostring(entry.memories[i] or ""))
        if memKey ~= "" then
            SocialApology._memoryToOffense[memKey] = id
        end
    end
    return true
end

function SocialApology.GetOffense(id)
    id = string.lower(tostring(id or ""))
    return SocialApology._offenses[id]
end

local registerDefaultOffenses = require "PsychopatzCore/Actors/PsychopatzSocialApology_Offenses"
if type(registerDefaultOffenses) == "function" then
    registerDefaultOffenses(SocialApology)
end

function SocialApology.ExtractTopicFromText(rawText)
    local lower = string.lower(tostring(rawText or ""))
    if lower == "" then return "general" end
    local order = { "assault", "threat", "betrayal", "vile_harassment", "profanity", "time_waster", "ripoff" }
    for i = 1, #order do
        local def = SocialApology._offenses[order[i]]
        if def and type(def.keywords) == "table" then
            for j = 1, #def.keywords do
                if string.find(lower, def.keywords[j], 1, true) ~= nil then
                    return def.id
                end
            end
        end
    end
    return "general"
end

local function lookupRelationship(actorSocial, targetKey)
    if type(SocialApology._lookupRelationship) == "function" then
        return SocialApology._lookupRelationship(actorSocial, targetKey)
    end
    return nil
end

function SocialApology.ResolveTopGrievance(actorSocial, targetKey, actor)
    local social = actorSocial or (type(actor) == "table" and actor.social) or nil
    local unforgivable, unforgivReason = SocialApology.IsUnforgivable(social, targetKey, actor)
    if unforgivable then
        return {
            hasGrievance = true,
            offenseID = "kin_harm",
            severity = "unforgivable",
            unforgivable = true,
            memoryType = unforgivReason,
            label = "Unforgivable grievance",
            utterance = nil,
        }
    end

    local rel = lookupRelationship(social, targetKey)
    local bestOffense = nil
    local bestRank = 0
    local bestAt = -1
    local bestMemType = nil

    if rel and type(rel.memories) == "table" then
        for i = 1, #rel.memories do
            local m = rel.memories[i]
            if type(m) == "table" then
                local mType = string.lower(tostring(m.type or ""))
                local offID = SocialApology._memoryToOffense[mType]
                if offID then
                    local def = SocialApology._offenses[offID]
                    local rank = SEVERITY_RANK[def and def.severity or "mild"] or 1
                    local at = tonumber(m.createdAt) or i
                    if rank > bestRank or (rank == bestRank and at >= bestAt) then
                        bestOffense = def
                        bestRank = rank
                        bestAt = at
                        bestMemType = mType
                    end
                end
            end
        end
    end

    local gist = nil
    local actorID = type(actor) == "table" and (actor.actorID or actor.actorId or actor.id) or (type(actor) == "string" and actor or nil)
    local memMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SessionMemory or nil
    if actorID and memMod and type(memMod.GetGist) == "function" then
        gist = memMod.GetGist(actorID, targetKey)
    end
    if type(gist) == "table" and gist.unresolvedOffense then
        local gOff = SocialApology._offenses[string.lower(tostring(gist.unresolvedOffense))]
            or SocialApology._offenses[SocialApology._memoryToOffense["social_" .. string.lower(tostring(gist.unresolvedOffense))] or ""]
            or SocialApology._offenses.profanity
        local gRank = SEVERITY_RANK[gist.offenseSeverity or (gOff and gOff.severity) or "moderate"] or 2
        if gOff and gRank >= bestRank then
            bestOffense = gOff
            bestRank = gRank
            bestMemType = "social_" .. tostring(gist.unresolvedOffense)
        end
    end

    if bestOffense then
        return {
            hasGrievance = true,
            offenseID = bestOffense.id,
            severity = (type(gist) == "table" and gist.offenseSeverity) or bestOffense.severity,
            unforgivable = false,
            memoryType = bestMemType,
            label = bestOffense.label,
            utterance = bestOffense.utterance,
            offenseCount = (type(gist) == "table" and tonumber(gist.offenseCount)) or (rel and tonumber(rel.hostilityCount)) or 1,
            offenseRef = type(gist) == "table" and gist.offenseRef or nil,
        }
    end

    -- Fallback: active hostilityCount or negative approval below IRRITATED threshold
    local hostilityCount = rel and (tonumber(rel.hostilityCount) or 0) or 0
    local approval = rel and (tonumber(rel.approval) or 0) or 0
    local Cons = getConsequences()
    local irritatedThreshold = (Cons and tonumber(Cons.IRRITATED)) or -8
    if hostilityCount > 0 or approval <= irritatedThreshold then
        local prof = SocialApology._offenses.profanity
        local gen = SocialApology._offenses.general
        local pick = hostilityCount > 0 and prof or gen
        return {
            hasGrievance = true,
            offenseID = pick.id,
            severity = pick.severity,
            unforgivable = false,
            memoryType = hostilityCount > 0 and "social_insult" or nil,
            label = pick.label,
            utterance = pick.utterance,
        }
    end

    return {
        hasGrievance = false,
        offenseID = nil,
        severity = "none",
        unforgivable = false,
        label = nil,
        utterance = nil,
    }
end

-- Evaluates a player's spoken or clicked apology against real grievance state.
function SocialApology.Evaluate(actor, socialRel, spokenTopic, options)
    options = type(options) == "table" and options or {}
    local social = options.actorSocial or (type(actor) == "table" and actor.social) or nil
    local targetKey = tostring(options.targetKey or (socialRel and socialRel.targetKey) or "player:local")

    -- If caller passed a direct socialRel without a full actorSocial, synthesize a wrapper
    if not social and type(socialRel) == "table" then
        social = { relationships = { [targetKey] = socialRel } }
    end

    local top = SocialApology.ResolveTopGrievance(social, targetKey, actor)
    local baseApproval = tonumber(options.baseApproval) or 5
    local baseRespect = tonumber(options.baseRespect) or 2

    if top.unforgivable == true then
        return {
            outcome = "unforgivable", topic = "apology_unforgivable",
            approvalDelta = 0, respectDelta = 0,
            resetsHostility = false, canClearFedUp = false, canReconcile = false, needsGift = false,
            topGrievance = top,
        }
    end
    if top.hasGrievance ~= true then
        return {
            outcome = "no_grievance", topic = "apology_no_grievance",
            approvalDelta = 0, respectDelta = 0,
            resetsHostility = false, canClearFedUp = false, canReconcile = false, needsGift = false,
            topGrievance = top,
        }
    end

    local topic = string.lower(tostring(spokenTopic or ""))
    if topic == "" and type(options.rawText) == "string" and options.rawText ~= "" then
        topic = SocialApology.ExtractTopicFromText(options.rawText)
    end
    if topic == "" then topic = "general" end

    local persMod = getPersonality()
    local prof = (persMod and type(persMod.Resolve) == "function") and persMod.Resolve(actor) or nil
    local axes = (prof and type(prof.axes) == "table") and prof.axes or {}
    local forgiveness = tonumber(axes.forgiveness) or 50
    local isUnforgiving = forgiveness <= 35
    local isFedUp = options.fedUp == true

    local offenseCount = tonumber(top.offenseCount) or (socialRel and tonumber(socialRel.hostilityCount)) or 1
    local topicMatches = (topic == top.offenseID)
        or (top.offenseID == "vile_harassment" and topic == "profanity")

    if options.apologySpam == true and (topic == "general" or options.prevApologyEarned == true or not topicMatches) then
        return {
            outcome = "apology_spam", topic = "apology_spam",
            approvalDelta = 0, respectDelta = 0,
            resetsHostility = false, canClearFedUp = false, canReconcile = false, needsGift = false,
            topGrievance = top,
        }
    end

    -- 3. Generic casual "sorry" / "my bad" for a severe or repeated offense -> callout mismatch
    if (top.severity == "severe" or offenseCount >= 2) and topic == "general" then
        return {
            outcome = "generic_mismatch",
            topic = "apology_mismatch",
            approvalDelta = math.max(1, math.floor(baseApproval * 0.35 + 0.5)),
            respectDelta = 0,
            resetsHostility = false,
            canClearFedUp = false,
            canReconcile = false,
            needsGift = true,
            topGrievance = top,
        }
    end

    -- 4. Continuous forgiveness/bond/utility curve via DialogueFlow.ResolveUtilityOutcome
    if top.severity == "severe" or (isFedUp and isUnforgiving) then
        local chosen, utilDiag = SocialApology._resolveSevereViaUtility(axes, socialRel, top, topicMatches, isFedUp, options)
        if chosen == "forgive_verbal" then
            local def = SocialApology._offenses[top.offenseID]
            return {
                outcome = "matched_specific",
                topic = (def and def.topic) or ("apology_" .. top.offenseID),
                approvalDelta = math.floor(baseApproval * 1.5 + 0.5),
                respectDelta = math.floor(baseRespect * 1.5 + 0.5),
                resetsHostility = true,
                canClearFedUp = true,
                canReconcile = true,
                needsGift = false,
                specificMatch = true,
                utilityDiag = utilDiag,
                topGrievance = top,
            }
        end
        local mult = topicMatches and 0.80 or 0.50
        local def = SocialApology._offenses[top.offenseID]
        return {
            outcome = "needs_gift_or_deed",
            topic = (topicMatches and top.offenseID == "vile_harassment" and def and def.topic) or "apology_needs_gift",
            approvalDelta = math.max(2, math.floor(baseApproval * mult + 0.5)),
            respectDelta = math.max(1, math.floor(baseRespect * mult + 0.5)),
            resetsHostility = false,
            canClearFedUp = false,
            canReconcile = false,
            needsGift = true,
            specificMatch = topicMatches,
            utilityDiag = utilDiag,
            topGrievance = top,
        }
    end

    -- 5. Matched specific offense -> 1.5x recovery + offense-specific topic
    if topicMatches and topic ~= "general" then
        local def = SocialApology._offenses[top.offenseID]
        return {
            outcome = "matched_specific",
            topic = (def and def.topic) or ("apology_" .. top.offenseID),
            approvalDelta = math.floor(baseApproval * 1.5 + 0.5),
            respectDelta = math.floor(baseRespect * 1.5 + 0.5),
            resetsHostility = true,
            canClearFedUp = true,
            canReconcile = true,
            needsGift = false,
            topGrievance = top,
        }
    end

    -- 6. Standard apology for mild/moderate offense
    return {
        outcome = "accepted",
        topic = "apology_general",
        approvalDelta = baseApproval,
        respectDelta = baseRespect,
        resetsHostility = true,
        canClearFedUp = true,
        canReconcile = true,
        needsGift = false,
        topGrievance = top,
    }
end

return SocialApology
