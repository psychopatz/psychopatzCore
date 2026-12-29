-- Listener-side pragmatic appraisal for borderline utterances (E5).
-- Uses DialogueFlow.ResolveUtilityOutcome so a warm friend interprets borderline
-- teasing ("you're crazy", "you're nuts", "you're wild") as JOKE/COMPLIMENT,
-- while a tense/suspicious guard or strained listener interprets it as HOSTILE_REMARK.
-- Kahlua2-safe Lua 5.1 (zero hot-path closures).

local Appraisal = {}
local _dialogueFlowMod = nil

local function getDialogueFlow()
    if _dialogueFlowMod ~= nil then return _dialogueFlowMod or nil end
    local flow = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow or nil
    if not flow then
        local okF, modF = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
        flow = (okF and type(modF) == "table") and modF or false
    end
    _dialogueFlowMod = flow
    return flow or nil
end

local BORDERLINE_TEASE_PHRASES = {
    ["you're crazy"] = true, ["youre crazy"] = true, ["you are crazy"] = true,
    ["you're nuts"] = true, ["youre nuts"] = true, ["you are nuts"] = true,
    ["you're wild"] = true, ["youre wild"] = true, ["you are wild"] = true,
    ["you're insane"] = true, ["youre insane"] = true, ["you are insane"] = true,
    ["you're unbelievable"] = true, ["youre unbelievable"] = true,
    ["you're ridiculous"] = true, ["youre ridiculous"] = true,
    ["you're a trip"] = true, ["youre a trip"] = true,
    ["you're too much"] = true, ["youre too much"] = true,
}

local HARD_HOSTILE_NEEDLES = {
    "fuck", "bitch", "bastard", "asshole", "shit", "dick", "cunt", "idiot", "moron", "stupid",
}

local function cleanPhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return "" end
    local s = string.gsub(rawLower, "[%!%?%.,]+$", "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "^man%s+", "")
    s = string.gsub(s, "^haha%s+", "")
    s = string.gsub(s, "^lol%s+", "")
    s = string.gsub(s, "%s+man$", "")
    s = string.gsub(s, "%s+dude$", "")
    return s
end

function Appraisal.IsBorderlineTeasing(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    for i = 1, #HARD_HOSTILE_NEEDLES do
        if string.find(rawLower, HARD_HOSTILE_NEEDLES[i], 1, true) ~= nil then
            return false
        end
    end
    local cleaned = cleanPhrase(rawLower)
    return BORDERLINE_TEASE_PHRASES[cleaned] == true
end

local TEASE_OUTCOMES = {
    {
        id = "playful_joke",
        intent = "JOKE",
        speechAct = "JOKE",
        subject = "HUMOR",
        topic = "humor",
        baseWeight = 10,
        axes = { sociability = 0.45, compassion = 0.25, forgiveness = 0.20, aggression = -0.35 },
        pad = { v = 0.60, a = -0.25 },
        standing = { approval = 0.85, familiarity = 0.25 },
        bond = { friend = 35, lover = 40, family = 30, estranged = -50, enmity = -60 },
        gist = { tension = -0.60, offenseCount = -35 },
        strategy = "COMFORT",
        strategyScale = 60,
    },
    {
        id = "hostile_remark",
        intent = "HOSTILE_REMARK",
        speechAct = "HOSTILE_REMARK",
        subject = "RECIPIENT",
        topic = "hostile_remark",
        baseWeight = 25,
        axes = { aggression = 0.50, sociability = -0.30, forgiveness = -0.25 },
        pad = { v = -0.70, a = 0.45 },
        standing = { approval = -0.80 },
        bond = { friend = -30, lover = -35, family = -25, estranged = 45, enmity = 60 },
        gist = { tension = 0.70, offenseCount = 35 },
        strategy = "CHALLENGE",
        strategyScale = 60,
    },
}

-- Evaluates listener-side pragmatic appraisal for borderline teasing when
-- listener affect/bond state is present in `dialogueState` or `options.context`.
function Appraisal.TryAppraise(result, rawText, rawLower, state, options, Reranker)
    if not Appraisal.IsBorderlineTeasing(rawLower) then return nil end
    local ctx = (type(options) == "table" and type(options.context) == "table") and options.context or nil
    if type(state) ~= "table" and type(ctx) ~= "table" then return nil end
    local s = type(state) == "table" and state or {}
    local c = type(ctx) == "table" and ctx or {}

    local hasSignal = (s.approval ~= nil or c.approval ~= nil
        or s.bondClass ~= nil or c.bondClass ~= nil
        or s.feeling ~= nil or c.feeling ~= nil
        or s.pad ~= nil or c.pad ~= nil
        or s.padV ~= nil or c.padV ~= nil
        or s.stance ~= nil or c.stance ~= nil
        or s.actor ~= nil or c.speakerActor ~= nil)
    if not hasSignal then return nil end

    local flow = getDialogueFlow()
    if not (flow and type(flow.ResolveUtilityOutcome) == "function") then return nil end

    local feeling = string.lower(tostring(s.feeling or c.feeling or ""))
    local feelingFam = string.lower(tostring(s.feelingFamily or c.feelingFamily or ""))
    local padV = tonumber(s.padV ~= nil and s.padV or (type(s.pad) == "table" and s.pad.v) or c.padV or (type(c.pad) == "table" and c.pad.v)) or 0
    local padA = tonumber(s.padA ~= nil and s.padA or (type(s.pad) == "table" and s.pad.a) or c.padA or (type(c.pad) == "table" and c.pad.a)) or 18
    if feeling == "suspicious" or feeling == "annoyed" or feeling == "angry" or feelingFam == "aversive" then
        padV = math.min(padV, -18)
        padA = math.max(padA, 45)
    elseif feeling == "happy" or feeling == "grateful" or feeling == "flirty" or feelingFam == "positive" then
        padV = math.max(padV, 18)
    end

    local utilCtx = {
        actor = s.actor or c.speakerActor or c.actor,
        axes = s.axes or c.axes,
        personality = s.personality or c.personality,
        role = s.actorRole or s.role or c.role,
        approval = s.approval ~= nil and s.approval or c.approval,
        respect = s.respect ~= nil and s.respect or c.respect,
        familiarity = s.familiarity ~= nil and s.familiarity or c.familiarity,
        relationship = s.relationship or c.relationship,
        bond = s.bond or c.bond,
        bondClass = s.bondClass or c.bondClass,
        isEstranged = s.isEstranged == true or c.isEstranged == true,
        gist = s.gist or c.gist,
        padV = padV,
        padA = padA,
        deterministicMax = true,
    }
    local picked, diag = flow.ResolveUtilityOutcome(TEASE_OUTCOMES, utilCtx, nil)
    if not picked then return nil end
    local cand = Reranker.MakePromotedCandidate(
        rawText,
        "core.reranker.listener_appraisal." .. tostring(picked.id),
        picked.intent, picked.speechAct, nil, picked.subject, picked.topic, 0.90
    )
    local out = Reranker.PromoteCandidate(result, cand)
    out.diagnostics = type(out.diagnostics) == "table" and out.diagnostics or {}
    out.diagnostics.listenerAppraisal = { outcome = picked.id, scores = diag and diag.scores or nil }
    return out
end

return Appraisal
