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

local UNFORGIVABLE_MEMORIES = {
    killed_bonded_kin = true,
    killed_family = true,
    killed_lover = true,
    killed_friend = true,
    kin_killed = true,
    murdered_bond = true,
    player_killed_kin = true,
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

-- Register canonical built-in offenses
SocialApology.RegisterOffense("assault", {
    severity = "severe",
    label = "Apologize for hurting them",
    utterance = "I'm sorry I hit you earlier - that was out of line.",
    topic = "apology_assault",
    memories = { "assault", "friendly_fire", "player_hit_npc" },
    keywords = { "hit you", "shot you", "shooting you", "hurt you", "attacked you", "swung at you", "punched you" },
})

SocialApology.RegisterOffense("threat", {
    severity = "severe",
    label = "Apologize for threatening them",
    utterance = "I'm sorry for threatening you - I crossed the line.",
    topic = "apology_threat",
    memories = { "social_threat", "threat" },
    keywords = { "threatened you", "threatening you", "threat", "pointed my", "pulled a gun" },
})

SocialApology.RegisterOffense("betrayal", {
    severity = "severe",
    label = "Apologize for letting them down",
    utterance = "I'm sorry I let you down back there - I shouldn't have done that.",
    topic = "apology_betrayal",
    memories = { "abandoned_in_combat", "lie_caught", "betrayal" },
    keywords = { "abandoned", "left you", "lied", "betrayed", "ran off" },
})

SocialApology.RegisterOffense("profanity", {
    severity = "moderate",
    label = "Apologize for snapping at them",
    utterance = "Sorry about my mouth earlier - I shouldn't have snapped at you.",
    topic = "apology_profanity",
    memories = { "social_insult", "social_hostile_remark", "social_mock", "insult" },
    keywords = { "my mouth", "snapped", "insulted", "cursing", "swearing", "what i said", "rude", "being a jerk", "yelling" },
})

SocialApology.RegisterOffense("time_waster", {
    severity = "moderate",
    label = "Apologize for wasting their time",
    utterance = "Sorry for wasting your time earlier.",
    topic = "apology_time_waster",
    memories = { "dt.player.time_waster", "rendezvous_wasted", "time_waster" },
    keywords = { "wasting your time", "wasted your time", "kept you waiting", "standing you up", "no show" },
})

SocialApology.RegisterOffense("ripoff", {
    severity = "moderate",
    label = "Apologize for the bad deal",
    utterance = "Sorry about shorting you on that deal earlier.",
    topic = "apology_ripoff",
    memories = { "ripoff", "fee_reneged" },
    keywords = { "ripping you off", "ripped you off", "shorted you", "bad deal", "cheated you", "fee" },
})

SocialApology.RegisterOffense("general", {
    severity = "mild",
    label = "Apologize",
    utterance = "Look, I'm sorry about earlier.",
    topic = "apology_general",
    memories = {},
    keywords = {},
})

function SocialApology.ExtractTopicFromText(rawText)
    local lower = string.lower(tostring(rawText or ""))
    if lower == "" then return "general" end
    local order = { "assault", "threat", "betrayal", "profanity", "time_waster", "ripoff" }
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
    if type(actorSocial) ~= "table" then return nil end
    local rels = type(actorSocial.relationships) == "table" and actorSocial.relationships or nil
    if not rels then return nil end
    local key = tostring(targetKey or "player:local")
    if type(rels[key]) == "table" then return rels[key] end
    local alt = string.gsub(key, "^player:", "")
    if type(rels[alt]) == "table" then return rels[alt] end
    return nil
end

local function matchesTargetKey(candidate, targetKey)
    local c = tostring(candidate or "")
    local t = tostring(targetKey or "")
    if c == "" or t == "" then return false end
    if c == t then return true end
    local cStrip = string.gsub(c, "^player:", "")
    local tStrip = string.gsub(t, "^player:", "")
    return cStrip == tStrip
end

-- Checks permanent kin-harm memories AND SocialBonds deceased-bond killer markers.
function SocialApology.IsUnforgivable(actorSocial, targetKey, actor)
    local social = actorSocial or (type(actor) == "table" and actor.social) or nil
    local rel = lookupRelationship(social, targetKey)
    local checkLists = {}
    if rel and type(rel.memories) == "table" then
        checkLists[#checkLists + 1] = rel.memories
    end
    if type(social) == "table" and type(social.memories) == "table" then
        checkLists[#checkLists + 1] = social.memories
    end
    for li = 1, #checkLists do
        local list = checkLists[li]
        for i = 1, #list do
            local m = list[i]
            if type(m) == "table" then
                local mType = string.lower(tostring(m.type or ""))
                if UNFORGIVABLE_MEMORIES[mType] then
                    if not m.aboutKey and not m.subjectKey
                        or matchesTargetKey(m.aboutKey or m.subjectKey, targetKey)
                    then
                        return true, mType
                    end
                end
            end
        end
    end

    -- Check SocialBonds edges on actorSocial for bonded family/lover/friend killed by targetKey
    if type(social) == "table" and type(social.relationships) == "table" then
        for _, edge in pairs(social.relationships) do
            if type(edge) == "table" and type(edge.bond) == "table" then
                local cls = string.lower(tostring(edge.bond.class or ""))
                if cls == "family" or cls == "lover" or cls == "friend" then
                    local meta = type(edge.bond.meta) == "table" and edge.bond.meta or nil
                    local killer = (meta and (meta.killedBy or meta.killerKey))
                        or edge.killedBy or edge.killerKey
                    if killer and matchesTargetKey(killer, targetKey) then
                        return true, "killed_bonded_kin"
                    end
                end
            end
        end
    end

    return false, nil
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

    if bestOffense then
        return {
            hasGrievance = true,
            offenseID = bestOffense.id,
            severity = bestOffense.severity,
            unforgivable = false,
            memoryType = bestMemType,
            label = bestOffense.label,
            utterance = bestOffense.utterance,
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

    -- 1. Unforgivable kin-harm boundary
    if top.unforgivable == true then
        return {
            outcome = "unforgivable",
            topic = "apology_unforgivable",
            approvalDelta = 0,
            respectDelta = 0,
            resetsHostility = false,
            canClearFedUp = false,
            canReconcile = false,
            needsGift = false,
            topGrievance = top,
        }
    end

    -- 2. No active grievance -> anti-"sorry"-spam (0 gain)
    if top.hasGrievance ~= true then
        return {
            outcome = "no_grievance",
            topic = "apology_no_grievance",
            approvalDelta = 0,
            respectDelta = 0,
            resetsHostility = false,
            canClearFedUp = false,
            canReconcile = false,
            needsGift = false,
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

    -- 3. Generic casual "sorry" / "my bad" for a severe offense -> callout mismatch
    if top.severity == "severe" and topic == "general" then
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

    -- 4. Severe offense or fedUp on an unforgiving actor -> words alone aren't enough
    if top.severity == "severe" or (isFedUp and isUnforgiving) then
        local mult = (topic == top.offenseID) and 0.65 or 0.50
        return {
            outcome = "needs_gift_or_deed",
            topic = "apology_needs_gift",
            approvalDelta = math.max(2, math.floor(baseApproval * mult + 0.5)),
            respectDelta = math.max(1, math.floor(baseRespect * mult + 0.5)),
            resetsHostility = false,
            canClearFedUp = false,
            canReconcile = false,
            needsGift = true,
            topGrievance = top,
        }
    end

    -- 5. Matched specific offense -> 1.5x recovery + offense-specific topic
    if topic == top.offenseID and topic ~= "general" then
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
