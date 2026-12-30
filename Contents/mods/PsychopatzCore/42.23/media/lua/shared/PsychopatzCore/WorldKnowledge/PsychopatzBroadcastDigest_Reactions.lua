-- Broadcast listening PAD reactions, player-told event propagation, and
-- read-only ZomboidRadio aired-broadcast queries for PsychopatzBroadcastDigest (E7A).
-- Cohesive <= 200 LOC slice; Kahlua2-safe Lua 5.1, zero hot-path closures.

local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

local Reactions = {}

local _feelingMod, _personalityMod, _dialogueFlowMod
local function getFeeling()
    if _feelingMod ~= nil then return _feelingMod or nil end
    local m = PsychopatzCore and PsychopatzCore.Feeling
    if not m then
        local ok, l = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
        m = (ok and type(l) == "table") and l or false
    end
    _feelingMod = m
    return m or nil
end

local function getPersonality()
    if _personalityMod ~= nil then return _personalityMod or nil end
    local m = PsychopatzCore and PsychopatzCore.ActorPersonality
    if not m then
        local ok, l = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
        m = (ok and type(l) == "table") and l or false
    end
    _personalityMod = m
    return m or nil
end

local function getDialogueFlow()
    if _dialogueFlowMod ~= nil then return _dialogueFlowMod or nil end
    local m = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow
    if not m then
        local ok, l = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
        m = (ok and type(l) == "table") and l or false
    end
    _dialogueFlowMod = m
    return m or nil
end

local function safeCall(obj, method, ...)
    if obj == nil or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

function Reactions.attach(Digest)
    function Digest.ClassifyRecency(factOrAge, nowHours)
        local age
        if type(factOrAge) == "table" then
            local occ = tonumber(factOrAge.occurredAt or factOrAge.observedAt) or 0
            age = math.max(0, (tonumber(nowHours) or occ) - occ)
        else
            age = math.max(0, tonumber(factOrAge) or 0)
        end
        if age < Digest.FRESH_SHOCK_HOURS then return "fresh_shock", 1.0 end
        if age <= 24.0 then return "settled_news", 0.55 end
        return "old_news", 0.25
    end

    -- Applies a personality-scaled PAD impulse + 1-string factID acquisition to a listening NPC.
    function Digest.ApplyListeningReaction(actor, digest, opts)
        if type(actor) ~= "table" or type(digest) ~= "table" then return nil end
        opts = type(opts) == "table" and opts or {}
        local actorID = tostring(opts.actorID or actor.actorID or actor.actorId or actor.id or "")
        if actorID == "" then return nil end
        local factID = digest.factID or (type(digest.fact) == "table" and digest.fact.factID) or nil
        local nowHours = tonumber(opts.worldAgeHours or opts.nowHours or digest.worldAgeHours) or 0
        local provenance = tostring(opts.provenance or "radio")

        if factID then
            local reactKey = actorID .. "|" .. factID .. "|" .. provenance
            if opts.force ~= true and Digest._reactedActors:Has(reactKey) then return nil, "already_reacted" end
            Digest._reactedActors:Put(reactKey, nowHours)
            WorldKnowledge.Acquire(actorID, factID, {
                authorized = true, provenance = provenance, sourceActorID = opts.sourceActorID,
                source = digest.channel or digest.channelName or provenance,
                acquisitionPath = provenance,
                confidence = tonumber(opts.confidence) or (provenance == "radio" and 0.85 or 0.65),
                learnedAt = nowHours,
            })
        end

        local prof = WorldKnowledge.ResolveEventProfile(digest.theme, {
            text = digest.excerpt or digest.claim, valence = digest.valence, emotion = digest.emotion,
        })
        local persMod = getPersonality()
        local pProf = persMod and persMod.Resolve(actor) or nil
        local axes = (type(pProf) == "table" and type(pProf.axes) == "table") and pProf.axes or {}
        local bra, agg = tonumber(axes.bravery) or 50, tonumber(axes.aggression) or 50
        local _, recScale = Digest.ClassifyRecency(digest.fact or 0, nowHours)
        local scale = (tonumber(opts.impulseScale) or 1.0) * recScale

        local dV, dA, dD, hint = prof.baseDV * scale, prof.baseDA * scale, prof.baseDD * scale, nil
        if type(digest.padDelta) == "table" then
            if tonumber(digest.arousal) ~= nil then
                dA = ((tonumber(digest.arousal) - 0.35) * 48.0) * scale
            end
            if tonumber(digest.dominance) ~= nil then
                dD = (tonumber(digest.dominance) * 34.0) * scale
            end
        end
        if digest.vadQuadrant == "defiance" or digest.emotion == "defiance" then
            dV = math.max(dV, 4.0 * scale)
            dA = math.max(dA, 22.0 * scale)
            dD = math.max(dD, 24.0 * scale)
            hint = "proud"
        elseif (tonumber(digest.valence) or prof.valence or 0) <= -0.25 then
            if bra <= 42 and agg < 55 then
                local negD = math.abs(prof.baseDD ~= 0 and prof.baseDD or 22)
                dV, dA, dD, hint = dV * 1.25, math.max(dA * 1.20, 18 * scale), -negD * 1.25 * scale, "afraid"
            elseif bra >= 60 or agg >= 60 then
                local posD = math.abs(prof.braveDD ~= 0 and prof.braveDD or 18)
                dV, dA, dD, hint = dV * 0.85, math.max(dA * 1.10, 14 * scale), posD * scale, (agg >= 60 and "angry" or "suspicious")
            elseif digest.vadQuadrant == "grief" or (tonumber(digest.arousal) ~= nil and tonumber(digest.arousal) <= 0.35) then
                dA = math.min(dA, 6.0 * scale)
                hint = "sad"
            else
                hint = (prof.emotion == "disgust") and "disgust" or "sad"
            end
        elseif (tonumber(digest.valence) or prof.valence or 0) >= 0.25 then
            hint = "happy"
        end

        local feel = getFeeling()
        local padRes = nil
        if feel and type(feel.PushImpulse) == "function" then
            padRes = feel.PushImpulse(actor, opts.targetKey or "*", {
                actor = actor, actorID = actorID, dV = dV, dA = dA, dD = dD,
                hintFeeling = hint, reason = "broadcast:" .. tostring(digest.theme or "news"),
                worldAgeHours = nowHours,
            })
        end
        return {
            actorID = actorID, factID = factID, provenance = provenance,
            dV = dV, dA = dA, dD = dD, hintFeeling = hint, pad = padRes,
        }
    end

    -- Player-told event propagation (`provenance = "told"` weighted by trust/respect + utility appraisal).
    function Digest.PropagatePlayerTold(actor, factIDOrSpec, opts)
        if type(actor) ~= "table" then return nil, "actor_required" end
        opts = type(opts) == "table" and opts or {}
        local fact = type(factIDOrSpec) == "string" and WorldKnowledge.Peek(factIDOrSpec)
            or (type(factIDOrSpec) == "table" and factIDOrSpec.factID and factIDOrSpec)
            or WorldKnowledge.PeekLastBroadcast()
        if type(fact) ~= "table" then return nil, "fact_not_found" end

        local rel = type(opts.relationship) == "table" and opts.relationship or {}
        local app = tonumber(opts.approval ~= nil and opts.approval or rel.approval) or 0
        local resp = tonumber(opts.respect ~= nil and opts.respect or rel.respect) or 0
        local trust = tonumber(opts.trust ~= nil and opts.trust or rel.trust) or ((app + resp) * 0.5)
        local flow = getDialogueFlow()
        local appraisal = "BELIEVE"
        if flow and type(flow.ResolveUtilityOutcome) == "function" then
            local picked = flow.ResolveUtilityOutcome({
                { id = "BELIEVE", baseWeight = 22 + trust * 0.45, axes = { sociability = 0.35, compassion = 0.25 }, standing = { approval = 0.55, respect = 0.45 }, bond = { family = 35, lover = 35, friend = 25 } },
                { id = "SKEPTICAL", baseWeight = 18, axes = { loyalty = 0.20, sociability = -0.25 }, standing = { approval = -0.15 } },
                { id = "DISMISS", baseWeight = -10 - trust * 0.40, axes = { aggression = 0.40, sociability = -0.40 }, standing = { approval = -0.65, respect = -0.45 }, bond = { enmity = 50, estranged = 35 } },
            }, { actor = actor, relationship = rel, approval = app, respect = resp, bond = rel.bond or opts.bond }, opts.seed or fact.factID)
            if type(picked) == "table" and picked.id then appraisal = picked.id end
        end

        local conf = (appraisal == "BELIEVE") and math.max(0.55, math.min(0.90, 0.65 + (trust / 250)))
            or ((appraisal == "SKEPTICAL") and 0.40 or 0.15)
        local p = type(fact.payload) == "table" and fact.payload or {}
        local digest = {
            factID = fact.factID, fact = fact, theme = p.theme or fact.kind,
            channel = p.channel, place = p.place, claim = p.claim, excerpt = p.excerpt,
            valence = p.valence, emotion = p.emotion,
            worldAgeHours = tonumber(opts.worldAgeHours) or fact.observedAt or 0,
        }
        local scale = (appraisal == "BELIEVE") and 0.70 or ((appraisal == "SKEPTICAL") and 0.25 or 0.0)
        local react = Digest.ApplyListeningReaction(actor, digest, {
            actorID = opts.actorID, targetKey = opts.targetKey or opts.playerKey or "*",
            provenance = "told", sourceActorID = opts.playerKey or "player:local",
            confidence = conf, impulseScale = scale, worldAgeHours = opts.worldAgeHours, force = opts.force,
        })
        return {
            factID = fact.factID, appraisal = appraisal, provenance = "told",
            confidence = conf, reaction = react,
        }
    end

    function Digest.QueryAiredBroadcasts()
        local out = {}
        if not ZomboidRadio or type(ZomboidRadio.getInstance) ~= "function" then return out end
        local radio = safeCall(ZomboidRadio, "getInstance")
        local mgr = radio and safeCall(radio, "getScriptManager") or nil
        local channels = mgr and safeCall(mgr, "getChannels") or nil
        if not channels then return out end
        local function inspectChannel(ch)
            if not ch then return end
            local lastLine = safeCall(ch, "getLastAiredLine")
            if type(lastLine) ~= "string" or Digest.IsStaticLine(lastLine) then return end
            local freq = tonumber(safeCall(ch, "GetFrequency")) or tonumber(safeCall(ch, "getFrequency"))
            local name = safeCall(ch, "GetName") or safeCall(ch, "getName")
            local isTV = safeCall(ch, "IsTv") == true or safeCall(ch, "isTv") == true
            local info = Digest.Classify(nil, "", lastLine, nil, {
                frequency = freq, channelName = name, isTV = isTV,
                isEmergency = string.find(string.lower(tostring(name or "")), "emergency", 1, true) ~= nil,
            })
            if info and info.isStatic ~= true then info.lastAiredLine = lastLine; out[#out + 1] = info end
        end
        if type(channels) == "table" then
            for _, ch in pairs(channels) do inspectChannel(ch) end
        elseif type(channels.size) == "function" and type(channels.get) == "function" then
            for i = 0, (tonumber(safeCall(channels, "size")) or 0) - 1 do inspectChannel(safeCall(channels, "get", i)) end
        elseif type(channels.values) == "function" then
            local vals = safeCall(channels, "values")
            local iter = vals and safeCall(vals, "iterator")
            while iter and safeCall(iter, "hasNext") == true do inspectChannel(safeCall(iter, "next")) end
        end
        return out
    end

    function Digest.HasBroadcastAired(freqOrTheme)
        local aired = Digest.QueryAiredBroadcasts()
        for i = 1, #aired do
            local a = aired[i]
            if a.frequency == freqOrTheme or a.theme == freqOrTheme or a.channelName == freqOrTheme then return true, a end
        end
        return false, nil
    end
end

return Reactions
