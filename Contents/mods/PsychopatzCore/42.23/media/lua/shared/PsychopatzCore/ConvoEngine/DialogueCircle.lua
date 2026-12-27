-- Unified multi-actor emergent conversation coordinator for PsychopatzCore.
-- Supports Player <-> NPC, NPC <-> NPC, and 3+ actor group circles using the
-- exact same Dialogue chains, ConversationDirector pacing, and
-- EpistemicReference name-honesty checks.
--
-- Zero OnTick polling, zero ModData bloat, hard MP-safe caps.
-- Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Director = require "PsychopatzCore/ConvoEngine/ConversationDirector"
local Epistemic = require "PsychopatzCore/ConvoEngine/EpistemicReference"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
require "PsychopatzCore/Dialogue/Social/env_hooks"
require "PsychopatzCore/Dialogue/Social/opening"
require "PsychopatzCore/Dialogue/Social/farewell"
require "PsychopatzCore/Dialogue/Social/interjections"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.DialogueCircle = PsychopatzCore.ConvoEngine.DialogueCircle or {}

local Circle = PsychopatzCore.ConvoEngine.DialogueCircle

Circle.SCHEMA_VERSION = 1
Circle.MAX_PARTICIPANTS = 6
Circle.DEFAULT_MAX_TURNS = 8
Circle.HARD_MAX_TURNS = 12
Circle.DEFAULT_SILENCE_THRESHOLD = 18

local function hashPick(seed, mod)
    local h = 5381
    local s = tostring(seed or "")
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    return (h % mod) + 1
end

local function relBetween(speaker, target)
    if not speaker or not target then return {} end
    local rels = type(speaker.relationships) == "table" and speaker.relationships or nil
    if not rels then return {} end
    local tid = tostring(target.id or "")
    return type(rels[tid]) == "table" and rels[tid] or {}
end

local function personalityOf(actor)
    return (type(actor) == "table" and type(actor.personality) == "table") and actor.personality or {}
end

local function hasTrait(actor, target)
    local traits = actor and actor.traits or nil
    if type(traits) ~= "table" then return false end
    local lower = string.lower(tostring(target))
    for k, v in pairs(traits) do
        if type(k) == "number" and type(v) == "string" and string.lower(v) == lower then return true end
        if v == true and type(k) == "string" and string.lower(k) == lower then return true end
    end
    return false
end

local function isHigh(val)
    if val == "high" then return true end
    local n = tonumber(val)
    return n ~= nil and n >= 0.65
end

local function buildStance(speaker, listener, frame)
    local rel = relBetween(speaker, listener)
    local trust = tonumber(rel.trust) or 0
    local approval = tonumber(rel.approval) or 0
    if frame and frame.lastHeat and frame.lastHeat >= 35 then
        if trust <= 0 and approval <= 0 then return "negative" end
    end
    return Dialogue.ResolveStance({
        trust = trust,
        approval = approval,
        familiarity = tonumber(rel.familiarity) or 0,
        socialStyle = speaker and speaker.socialStyle or nil,
        personalityAggression = isHigh(personalityOf(speaker).aggression) and "high" or nil,
        personalitySociability = isHigh(personalityOf(speaker).sociability) and "high" or nil,
    })
end

local function scoreCandidate(circle, actor)
    local f = circle.frame
    if f.turnCount > 0 and tostring(actor.id) == tostring(f.lastSpeakerID) and #circle.participants > 1 then
        return -1, nil
    end
    local _, _, isForth, isGuard = Disclosure.EffectiveFamiliarity(0, actor.traits)
    local pers = personalityOf(actor)
    local urge = 0
    local chainID = "actor.chatter.react"

    local isAddressed = (f.lastListenerID ~= nil and tostring(actor.id) == tostring(f.lastListenerID))
    local listenerObj = f.lastListenerID and circle.byID[tostring(f.lastListenerID)] or nil
    local speakerObj = f.lastSpeakerID and circle.byID[tostring(f.lastSpeakerID)] or nil

    if f.turnCount == 0 then
        urge = 40
        chainID = "actor.opening"
        if isForth or isHigh(pers.sociability) then urge = urge + 18 end
        if isGuard then urge = urge - 10 end
    elseif isAddressed then
        urge = 50
        if f.lastSpeechAct == "insult" or f.lastSpeechAct == "threat" then
            chainID = "actor.interject.back_up"
        elseif f.lastSpeechAct == "greeting" then
            chainID = "actor.opening"
        elseif f.lastSpeechAct == "farewell" then
            chainID = "actor.farewell"
        else
            chainID = "actor.chatter.react"
        end
    else
        -- 3rd+ actor bystander interjection scoring
        local relToListener = relBetween(actor, listenerObj)
        local relToSpeaker = relBetween(actor, speakerObj)
        local function bondPriority(rel)
            if type(rel) ~= "table" then return 0, false end
            if type(rel.bond) == "table" and SocialBonds.Describe then
                local d = SocialBonds.Describe(rel.bond, nil, rel)
                if d.bondClass == "family" and not d.isEstranged then return 3, true end
                if d.bondClass == "lover" and d.relBond ~= "ex_lover" then return 3, true end
                if d.bondClass == "friend" then return 2, true end
                if d.bondClass == "enmity" then return -2, false end
            else
                local b = string.lower(tostring(rel.bond or ""))
                if b == "family" or b == "lover" or b == "spouse" then return 3, true end
                if b == "friend" then return 2, true end
                if b == "rival" or b == "nemesis" or b == "enmity" then return -2, false end
            end
            return 0, false
        end
        local function isAllied(target, rel)
            if not target then return false, 0 end
            local bp, bondedAlly = bondPriority(rel)
            if bondedAlly then return true, bp end
            local allied = (tonumber(rel.trust) or 0) >= 20
                or (tonumber(rel.approval) or 0) >= 20
                or (actor.factionID ~= nil and actor.factionID == target.factionID)
            return allied, allied and 1 or bp
        end
        local listenerAllied, listenerBondPri = isAllied(listenerObj, relToListener)
        local speakerAllied, speakerBondPri = isAllied(speakerObj, relToSpeaker)
        local friendInvolved = listenerAllied or (f.lastSpeechAct == "back_up" and speakerAllied)
        local kinDefend = (listenerBondPri >= 3) or (f.lastSpeechAct == "back_up" and speakerBondPri >= 3)

        if f.lastHeat >= 20 and kinDefend then
            urge = 60
            chainID = "actor.interject.back_up"
        elseif f.lastHeat >= 20 and friendInvolved
            and (isHigh(pers.loyalty) or isHigh(pers.bravery) or hasTrait(actor, "protective"))
        then
            urge = 45
            chainID = "actor.interject.back_up"
        elseif f.lastHeat >= 15 and isHigh(pers.compassion) then
            urge = 35
            chainID = "actor.interject.calm_down"
        elseif f.lastHeat >= 10 and (speakerBondPri <= -2 or isHigh(pers.aggression) or (tonumber(relToSpeaker.approval) or 0) <= -15) then
            urge = 34
            chainID = "actor.interject.disagree"
        elseif isForth or isHigh(pers.sociability) then
            urge = 28
            chainID = "actor.interject.chime_in"
        else
            urge = 10
            chainID = "actor.interject.chime_in"
        end
    end

    if isGuard and not isAddressed then urge = urge - 25 end
    local spokeCount = (f.spokeCounts and f.spokeCounts[tostring(actor.id)]) or 0
    if spokeCount > 0 and #circle.participants > 2 then
        urge = urge - (spokeCount * 18)
    end
    -- Modulate bystander urge subtly by canonical Core Feeling
    if Feeling and type(Feeling.Resolve) == "function" then
        local fRes = Feeling.Resolve(actor, {
            actorID = tostring(actor.id or ""),
            injured = actor.injured == true,
            tired = actor.tired == true,
            panicked = actor.panicked == true,
        })
        if fRes.feeling == "angry" or fRes.feeling == "proud" then
            urge = urge + 6
        elseif fRes.feeling == "afraid" or fRes.feeling == "sad" then
            urge = urge - 6
        elseif fRes.feeling == "happy" or fRes.feeling == "grateful" then
            urge = urge + 4
        end
    end
    if actor.isPlayer == true then return -1, nil end
    if urge < (circle.silenceThreshold or Circle.DEFAULT_SILENCE_THRESHOLD) then
        return -1, nil
    end
    return urge, chainID
end

function Circle.New(spec)
    spec = type(spec) == "table" and spec or {}
    local rawParticipants = type(spec.participants) == "table" and spec.participants or {}
    local participants = {}
    local byID = {}
    for i = 1, #rawParticipants do
        if #participants >= Circle.MAX_PARTICIPANTS then break end
        local p = rawParticipants[i]
        if type(p) == "table" and p.id ~= nil then
            local pid = tostring(p.id)
            if not byID[pid] then
                byID[pid] = p
                participants[#participants + 1] = p
            end
        end
    end
    local maxTurns = math.max(1, math.min(Circle.HARD_MAX_TURNS, tonumber(spec.maxTurns) or Circle.DEFAULT_MAX_TURNS))
    local circle = {
        id = tostring(spec.id or ("circle:" .. tostring(spec.topic or "general"))),
        scopeKey = tostring(spec.scopeKey or "world:circle"),
        topic = tostring(spec.topic or "road_talk"),
        channelMedium = tostring(spec.channelMedium or "in_person"),
        env = type(spec.env) == "table" and spec.env or {},
        participants = participants,
        byID = byID,
        maxTurns = maxTurns,
        silenceThreshold = tonumber(spec.silenceThreshold) or Circle.DEFAULT_SILENCE_THRESHOLD,
        closed = (#participants < 2),
        frame = {
            turnCount = 0,
            lastSpeakerID = nil,
            lastListenerID = nil,
            lastSubjectID = nil,
            lastSpeechAct = "none",
            lastHeat = 0,
            sharedFacts = {},
            spokeCounts = {},
        },
        transcript = {},
    }
    return setmetatable(circle, { __index = Circle })
end

function Circle:RecordExternalTurn(speakerID, listenerID, speechAct, text, opts)
    opts = type(opts) == "table" and opts or {}
    local f = self.frame
    f.turnCount = f.turnCount + 1
    f.lastSpeakerID = speakerID and tostring(speakerID) or nil
    f.lastListenerID = listenerID and tostring(listenerID) or nil
    f.lastSubjectID = opts.subjectID and tostring(opts.subjectID) or f.lastSubjectID
    f.lastSpeechAct = tostring(speechAct or "statement")
    f.lastHeat = math.max(0, math.min(100, tonumber(opts.heat) or ((f.lastSpeechAct == "insult" or f.lastSpeechAct == "threat") and 35 or math.max(0, f.lastHeat - 10))))
    local entry = {
        turn = f.turnCount,
        speakerID = f.lastSpeakerID,
        listenerID = f.lastListenerID,
        speechAct = f.lastSpeechAct,
        text = tostring(text or ""),
        heat = f.lastHeat,
    }
    self.transcript[#self.transcript + 1] = entry
    if f.turnCount >= self.maxTurns then self.closed = true end
    return entry
end

function Circle:Step(opts)
    if self.closed or #self.participants < 2 then return nil, "circle_closed" end
    opts = type(opts) == "table" and opts or {}
    local f = self.frame

    -- Check saturation only when opening a brand-new ambient circle.
    if f.turnCount == 0 and opts.ignoreSaturation ~= true then
        local sat = Director.IsSaturated(self.scopeKey, self.topic, tonumber(opts.now) or 0)
        if sat then
            self.closed = true
            return nil, "topic_saturated"
        end
    end

    local isClosing = (f.turnCount >= self.maxTurns - 1) or (opts.closing == true)
    local bestActor, bestChain, bestUrge = nil, nil, -1
    local tied = {}

    for i = 1, #self.participants do
        local actor = self.participants[i]
        local urge, chainID = scoreCandidate(self, actor)
        if urge >= 0 then
            if urge > bestUrge then
                bestUrge = urge
                bestActor = actor
                bestChain = chainID
                tied = { { actor = actor, chain = chainID } }
            elseif urge == bestUrge then
                tied[#tied + 1] = { actor = actor, chain = chainID }
            end
        end
    end
    if not bestActor then
        self.closed = true
        return nil, "no_eligible_speaker"
    end
    if #tied > 1 then
        local pick = tied[hashPick(self.id .. ":" .. tostring(f.turnCount), #tied)]
        bestActor = pick.actor
        bestChain = pick.chain
    end
    if isClosing then bestChain = "actor.farewell" end

    -- Pick listener (prefer previous speaker, otherwise another participant).
    local listener = (f.lastSpeakerID and tostring(f.lastSpeakerID) ~= tostring(bestActor.id))
        and self.byID[tostring(f.lastSpeakerID)] or nil
    if not listener then
        for i = 1, #self.participants do
            local cand = self.participants[i]
            if tostring(cand.id) ~= tostring(bestActor.id) then listener = cand; break end
        end
    end

    local targetName, targetKnown = Epistemic.NameFor(bestActor, listener, { unknownAddress = "friend" })
    local rel = relBetween(bestActor, listener)
    local pers = personalityOf(bestActor)
    local stance = buildStance(bestActor, listener, f)
    local ctx, tokens = SocialBonds.BuildDialogueContext({
        actorID = tostring(bestActor.id),
        actor = bestActor,
        listener = listener,
        relationship = rel,
        bond = rel.bond,
        role = bestActor.roleID or bestActor.role,
        traits = bestActor.traits,
        stance = stance,
        channel = self.channelMedium,
        env = self.env,
        injured = bestActor.injured == true,
        tired = bestActor.tired == true,
        turnIndex = f.turnCount + 1,
        tokens = {
            target = targetKnown and targetName or "",
            speaker = bestActor.name or "",
        },
    })
    ctx.personalitySociability = isHigh(pers.sociability) and "high" or nil
    ctx.personalityLoyalty = isHigh(pers.loyalty) and "high" or nil
    ctx.personalityAggression = isHigh(pers.aggression) and "high" or nil
    ctx.personalityCompassion = isHigh(pers.compassion) and "high" or nil
    ctx.lastSpeechAct = f.lastSpeechAct
    ctx.tokens = tokens
    local resolvedFeeling = nil
    if Feeling and type(Feeling.Resolve) == "function" then
        resolvedFeeling = Feeling.Resolve(bestActor, ctx)
        Feeling.ApplyToDialogueContext(ctx, resolvedFeeling)
    end

    local composed = Dialogue.Compose(bestChain, ctx)
    local reply = (composed and type(composed.reply) == "string" and composed.reply ~= "")
        and composed.reply or nil
    if not reply then
        self.closed = true
        return nil, "empty_composition"
    end

    local nextAct = (bestChain == "actor.opening" and "greeting")
        or (bestChain == "actor.farewell" and "farewell")
        or (bestChain == "actor.interject.back_up" and "back_up")
        or (bestChain == "actor.interject.calm_down" and "calm_down")
        or (bestChain == "actor.interject.disagree" and "disagree")
        or (bestChain == "actor.interject.chime_in" and "chime_in")
        or "statement"

    local nextHeat = f.lastHeat
    if nextAct == "calm_down" then nextHeat = math.max(0, nextHeat - 25)
    elseif nextAct == "disagree" then nextHeat = math.min(100, nextHeat + 15)
    elseif nextAct == "back_up" then nextHeat = math.min(100, nextHeat + 5)
    else nextHeat = math.max(0, nextHeat - 8) end

    f.turnCount = f.turnCount + 1
    f.lastSpeakerID = tostring(bestActor.id)
    f.lastListenerID = listener and tostring(listener.id) or nil
    f.lastSpeechAct = nextAct
    f.lastHeat = nextHeat
    f.spokeCounts[f.lastSpeakerID] = (f.spokeCounts[f.lastSpeakerID] or 0) + 1
    for fk, fv in pairs(composed.disclosedFacts or {}) do
        if fv then f.sharedFacts[fk] = true end
    end

    local entry = {
        turn = f.turnCount,
        speakerID = f.lastSpeakerID,
        listenerID = f.lastListenerID,
        chainID = bestChain,
        speechAct = nextAct,
        stance = stance,
        text = reply,
        heat = nextHeat,
        usedClauseIDs = composed.usedClauseIDs,
    }
    self.transcript[#self.transcript + 1] = entry
    if f.turnCount == 1 then
        Director.MarkSpoken(self.scopeKey, self.topic, tonumber(opts.now) or 0, opts.saturationWindowMs)
    end
    if isClosing or f.turnCount >= self.maxTurns then
        self.closed = true
    end
    return entry
end

return Circle
