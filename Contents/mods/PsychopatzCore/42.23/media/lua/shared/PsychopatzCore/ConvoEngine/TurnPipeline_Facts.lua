-- Grounded live world-truth fact responder registry & resolver for TurnPipeline.
-- Replaces hardcoded if/elseif chains with PC_Registry-backed self-registering
-- fact responders (Core: world-events/tactical/share/radio; PH: ammo/weapon/needs/plan; DT: haggle/market).
-- Kahlua2-safe Lua 5.1; <= 275 LOC.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
local DialogueFlow = require "PsychopatzCore/ConvoEngine/DialogueFlow"

local TurnFacts = {}

local RESPONDER_REG = PC_Registry.New("ConvoEngine.TurnFactResponders", {
    keyField = "id",
    ownerField = "owner",
    priorityField = "priority",
    orderBy = "priority_desc",
    defaultPriority = 50,
})
TurnFacts._registry = RESPONDER_REG

function TurnFacts.RegisterFactResponder(id, spec)
    if type(id) ~= "string" or id == "" or type(spec) ~= "table" then return false end
    local resolveFn = type(spec.respond) == "function" and spec.respond
        or (type(spec.resolve) == "function" and spec.resolve or nil)
    if not resolveFn then return false end
    return RESPONDER_REG:Register(id, {
        id = id,
        owner = spec.owner or "PsychopatzCore",
        priority = tonumber(spec.priority) or 50,
        matches = type(spec.matches) == "function" and spec.matches or nil,
        respond = resolveFn,
        _runTag = "fact_responder.run." .. id,
    }, {
        owner = spec.owner or "PsychopatzCore",
        priority = tonumber(spec.priority) or 50,
    })
end

function TurnFacts.UnregisterFactResponder(id)
    if type(id) ~= "string" or id == "" then return false end
    return RESPONDER_REG:Unregister(id)
end

function TurnFacts.ListFactResponders()
    local out, all = {}, RESPONDER_REG:List()
    for i = 1, #all do
        out[#out + 1] = { id = all[i].id, owner = all[i].owner, priority = all[i].priority }
    end
    return out
end

local function isBroadcastOrNewsQuery(ir, rawLower)
    local subj = string.upper(tostring(ir.subject or ""))
    local topic = string.lower(tostring(ir.topic or ""))
    if subj == "WORLD_EVENT" or subj == "NEWS"
        or topic == "broadcast" or topic == "tv_news" or topic == "radio_news"
    then
        return true
    end
    if string.find(rawLower, "triple-n", 1, true)
        or string.find(rawLower, "hear what they", 1, true)
        or string.find(rawLower, "did you hear", 1, true)
        or string.find(rawLower, "what did they say", 1, true)
        or string.find(rawLower, "heard on the tv", 1, true)
        or string.find(rawLower, "heard on the radio", 1, true)
        or ((string.find(rawLower, "on the tv", 1, true) or string.find(rawLower, "on tv", 1, true)
            or string.find(rawLower, "on the radio", 1, true) or string.find(rawLower, "broadcast", 1, true))
            and (string.find(rawLower, "hear", 1, true) or string.find(rawLower, "said", 1, true)
                or string.find(rawLower, "say", 1, true) or string.find(rawLower, "catch", 1, true)
                or string.find(rawLower, "report", 1, true)))
    then
        return true
    end
    return false
end

local function isPlayerTellingBroadcast(_ir, rawLower)
    if string.find(rawLower, "?", 1, true) ~= nil then return false end
    local firstWord = string.match(rawLower, "^%s*(%a+)")
    if firstWord == "did" or firstWord == "do" or firstWord == "have" or firstWord == "has"
        or firstWord == "what" or firstWord == "who" or firstWord == "where" or firstWord == "when"
        or firstWord == "why" or firstWord == "how" or firstWord == "hear"
    then
        return false
    end
    return string.find(rawLower, "tv just said", 1, true) ~= nil
        or string.find(rawLower, "radio just said", 1, true) ~= nil
        or string.find(rawLower, "news said", 1, true) ~= nil
        or string.find(rawLower, "they just said on", 1, true) ~= nil
        or string.find(rawLower, "triple-n just said", 1, true) ~= nil
        or string.find(rawLower, "triple-n said", 1, true) ~= nil
        or string.find(rawLower, "heard on the radio", 1, true) ~= nil
        or string.find(rawLower, "heard on tv", 1, true) ~= nil
        or (string.find(rawLower, "just said", 1, true) ~= nil and (string.find(rawLower, "tv", 1, true) ~= nil
            or string.find(rawLower, "radio", 1, true) ~= nil or string.find(rawLower, "broadcast", 1, true) ~= nil))
        or (string.find(rawLower, "perimeter", 1, true) ~= nil and string.find(rawLower, "collaps", 1, true) ~= nil)
end

local function formatBroadcastReply(intel, ctx)
    local ch = tostring(intel.channel or "the broadcast")
    local claim = tostring(intel.claim or intel.summary or "bad news")
    local place = (type(intel.place) == "string" and intel.place ~= "") and intel.place or nil
    local excerpt = (type(intel.excerpt) == "string" and intel.excerpt ~= "") and intel.excerpt or nil
    local feeling = string.lower(tostring(ctx.feeling or ""))
    local bra = tonumber(ctx.personalityBraveryNum)
    if bra == nil then
        local pers = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        local prof = (pers and ctx.actor) and pers.Resolve(ctx.actor) or nil
        bra = (prof and prof.axes and tonumber(prof.axes.bravery)) or 50
    end
    local fresh = (intel.recency == "fresh_shock")
    local prov = tostring(intel.provenance or "radio")
    if prov == "told" then return "Only what you told me about " .. claim .. "." end
    if prov == "witnessed" then return "Saw it myself: " .. tostring(intel.summary) end
    if (tonumber(intel.valence) or 0) <= -0.25 then
        if feeling == "afraid" or (feeling ~= "angry" and feeling ~= "suspicious" and bra <= 42) then
            return (fresh and "Yeah, I just heard " or "Yeah, I heard ") .. ch .. " - "
                .. (excerpt or claim) .. " God, if " .. (place or "the line") .. " fell, nowhere's safe."
        elseif feeling == "angry" or feeling == "suspicious" or bra >= 60 then
            return (fresh and "Caught it on " or "Heard it on ") .. ch .. " - "
                .. (excerpt or claim) .. " Means we lock down our own perimeter and don't wait on cavalry."
        end
        return "Yeah, caught " .. ch .. " - " .. (excerpt or claim) .. " Doesn't sound good."
    end
    return "Yeah, caught " .. ch .. " talking about " .. claim .. "."
end

function TurnFacts.ResolveBroadcastOrEventReply(ir, ctx, _wm, rawText)
    local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if not (wkg and wkg.lastBroadcastFactID ~= nil) then return nil end
    local irTbl = type(ir) == "table" and ir or {}
    ctx = type(ctx) == "table" and ctx or {}
    local rawStr = tostring(rawText or irTbl.rawText or irTbl.normalizedText or "")
    local rawLower = string.lower(rawStr)
    if rawLower == "" and type(ir) ~= "table" then return nil end
    local digest = PsychopatzCore and PsychopatzCore.BroadcastDigest or nil

    if isPlayerTellingBroadcast(irTbl, rawLower) and digest and type(digest.PropagatePlayerTold) == "function" and type(ctx.actor) == "table" then
        local prop = digest.PropagatePlayerTold(ctx.actor, nil, {
            actorID = ctx.actorID or ctx.npcID,
            targetKey = ctx.targetKey or ctx.playerKey or "player:local",
            playerKey = ctx.playerKey or ctx.targetKey or "player:local",
            relationship = ctx.relationship, approval = ctx.approval,
            respect = ctx.respect, trust = ctx.trust, worldAgeHours = ctx.worldAgeHours,
        })
        if type(prop) == "table" then
            ctx.lastBroadcastPropagation = prop
            if prop.appraisal == "BELIEVE" then
                return "Damn... if that's really what came over the air, we need to be ready. Thanks for telling me."
            elseif prop.appraisal == "SKEPTICAL" then
                return "Hard to tell what's real on the airwaves anymore, though I'll keep an ear out."
            end
            return "Yeah, sure. People spread rumors all day - I'll believe it when I see it."
        end
    end

    if isBroadcastOrNewsQuery(irTbl, rawLower) then
        local intel = Facts.Query("core.world_events_intel", ctx, { rawText = rawStr, topic = irTbl.topic, subject = irTbl.subject })
        if type(intel) == "table" then
            if intel.available and intel.exposed ~= false then return formatBroadcastReply(intel, ctx)
            elseif intel.missedBroadcast == true then return "Missed it - wasn't near a set. What did they say?" end
        end
    end
    return nil
end

-- Built-in Core fact responders (self-registered on PC_Registry).
TurnFacts.RegisterFactResponder("core.world_events_intel", {
    owner = "PsychopatzCore", priority = 90,
    respond = function(ir, ctx, wm, rawText)
        local bcast = TurnFacts.ResolveBroadcastOrEventReply(ir, ctx, wm, rawText)
        if bcast then return bcast end
        local subject = string.upper(tostring(ir.subject or ""))
        local topic = string.lower(tostring(ir.topic or ""))
        if subject == "THREAT" or topic == "road_danger" then
            local intel = Facts.Query("core.world_events_intel", ctx, ir)
            if intel and intel.available then return formatBroadcastReply(intel, ctx) end
        end
        return nil
    end,
})

TurnFacts.RegisterFactResponder("core.tactical_assess", {
    owner = "PsychopatzCore", priority = 80,
    matches = function(ir)
        return string.upper(tostring(ir.action or "")) == "TACTICAL_ASSESS"
            or string.upper(tostring(ir.subject or "")) == "TACTICS"
    end,
    respond = function(ir, ctx, wm)
        local threat = Facts.Query("core.perception_threat", ctx, { ir = ir, workingMemory = wm })
        if threat and threat.available then
            local count = tonumber(threat.threatCount) or 0
            local bearing = (type(threat.bearing) == "string" and threat.bearing ~= "") and (" " .. threat.bearing) or ""
            if threat.recommendation == "clear" or count <= 0 then
                return "Looks clear for now - keep your eyes open."
            end
            local picked = DialogueFlow and type(DialogueFlow.ResolveTacticalAssessOutcome) == "function"
                and DialogueFlow.ResolveTacticalAssessOutcome(ctx, threat, ctx.seed) or nil
            local oid = type(picked) == "table" and picked.id or nil
            ctx.lastUtilityOutcome = oid
            local noun = (count == 1) and "walker" or "walkers"
            if oid == "PUSH_ATTACK" then
                return "Counted " .. tostring(count) .. " " .. noun .. bearing .. " - we can push in and clear them fast!"
            elseif oid == "HOLD_CHOKE" then
                return "Counted " .. tostring(count) .. " " .. noun .. bearing .. " - hold the choke and we can take them if we stay sharp."
            elseif oid == "PANIC_BOLT" then
                return "No way - there's " .. tostring(count) .. bearing .. "! Forget fighting, we need to run right now!"
            elseif oid == "FALL_BACK" or threat.recommendation == "retreat" then
                return "Too many out there (" .. tostring(count) .. bearing .. ") - we should fall back."
            end
            return "Counted " .. tostring(count) .. " nearby" .. bearing .. ". We can take them if we stay sharp."
        end
        return "Quiet from where I'm standing - stay sharp and keep your eyes on the corners."
    end,
})

TurnFacts.RegisterFactResponder("core.share_favor", {
    owner = "PsychopatzCore", priority = 75,
    matches = function(ir)
        local a = string.upper(tostring(ir.action or ""))
        return a == "SHARE" or a == "FAVOR"
            or string.upper(tostring(ir.subject or "")) == "FAVOR"
            or string.lower(tostring(ir.topic or "")) == "share_supplies"
    end,
    respond = function(_ir, ctx)
        local picked = DialogueFlow and type(DialogueFlow.ResolveShareFavorOutcome) == "function"
            and DialogueFlow.ResolveShareFavorOutcome(ctx, ctx.seed) or nil
        local oid = type(picked) == "table" and picked.id or nil
        ctx.lastUtilityOutcome = oid
        if oid == "SHARE_FREELY" then return "Here, take what you need - we look out for each other out here."
        elseif oid == "ASK_FOR_SWAP" then return "Nothing's free out here - what do you have to swap for it?"
        elseif oid == "HESITATE_LOW_STOCK" then return "I'm running pretty thin myself right now... let me check what I can spare."
        elseif oid == "REFUSE_SELFISH" then return "Find your own supplies - I'm keeping what I hauled." end
        return nil
    end,
})

TurnFacts.RegisterFactResponder("core.causal_survival_advice", {
    owner = "PsychopatzCore", priority = 70,
    matches = function(ir)
        if type(ir) ~= "table" or (ir.action ~= nil and tostring(ir.action) ~= "") then return false end
        local intent = string.upper(tostring(ir.intent or ""))
        return intent == "INFORM" or intent == "COMPLAIN" or intent == "QUESTION"
    end,
    respond = function(ir, ctx, _wm, rawText)
        local text = tostring(rawText or (type(ir) == "table" and (ir.rawText or ir.normalizedText)) or "")
        if text == "" then return nil end
        local okS, Scorer = pcall(require, "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer")
        if not okS or type(Scorer) ~= "table" or type(Scorer.MatchSurvivalAffordance) ~= "function" then return nil end
        local aff = Scorer.MatchSurvivalAffordance(text, ir, { allowQuestions = true })
        if not aff then return nil end
        local reply, coherence = Scorer.ComposeCausalAdvice(aff, ctx)
        if type(reply) == "string" and reply ~= "" then
            if type(ctx) == "table" then
                ctx.lastSurvivalAffordance = aff
                ctx.lastWorldCoherence = coherence
            end
            return reply
        end
        return nil
    end,
})

TurnFacts.RegisterFactResponder("core.radio_freq", {
    owner = "PsychopatzCore", priority = 65,
    matches = function(ir)
        return string.upper(tostring(ir.action or "")) == "RADIO_FREQ_REQUEST"
            or string.lower(tostring(ir.topic or "")) == "radio"
            or string.upper(tostring(ir.subject or "")) == "RADIO"
    end,
    respond = function(_ir, ctx)
        local freq = tostring(ctx.radioFrequency or ctx.frequency or "")
        if freq ~= "" then return "Tune to " .. freq .. " MHz - keep chatter short on the air." end
        return "Catch me on 91.4 MHz - keep transmissions brief so we don't draw company."
    end,
})

TurnFacts.RegisterFactResponder("core.readiness_fallback", {
    owner = "PsychopatzCore", priority = 10,
    matches = function(ir)
        local a, s = string.upper(tostring(ir.action or "")), string.upper(tostring(ir.subject or ""))
        return a == "AMMO_CHECK" or s == "AMMO" or a == "WEAPON_CHECK" or s == "WEAPON"
    end,
    respond = function(ir)
        local a, s = string.upper(tostring(ir.action or "")), string.upper(tostring(ir.subject or ""))
        if a == "WEAPON_CHECK" or s == "WEAPON" then
            return "Just whatever I can swing if trouble gets close."
        end
        return "Haven't counted my spare rounds - assume I'm running light and save your shots."
    end,
})

function TurnFacts.ResolveGroundedFactReply(ir, ctx, wm, rawText)
    if type(ir) ~= "table" then return nil end
    ctx = type(ctx) == "table" and ctx or {}
    local responders = RESPONDER_REG:List()
    for i = 1, #responders do
        local entry = responders[i]
        local matched = true
        if type(entry.matches) == "function" then
            local okM, m = pcall(entry.matches, ir, ctx, wm, rawText)
            matched = (okM and m == true)
        end
        if matched then
            local okR, reply = PC_Util.safeBoundary(entry._runTag or "fact_responder.run", entry.respond, ir, ctx, wm, rawText)
            if okR and type(reply) == "string" and reply ~= "" then
                return reply
            end
        end
    end
    return nil
end

return TurnFacts
